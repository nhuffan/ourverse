-- Stage 5: daily questions (Q-01/02/03, spec §5–§7).
--
-- * Catalog: public.questions + public.question_translations (versioned, seeded by a separate
--   generated migration from supabase/catalog/questions_v1.tsv). No client access; prompts are frozen
--   into daily_questions.prompt_snapshot at assignment.
-- * Assignment: one row per couple and local date, created lazily (missed days in date order, never
--   future) under a per-couple lock, so both members always get the same id.
-- * Answers live in schema private: clients have no table access at all. Every read goes through the
--   sanitized RPCs, which return the partner's body only after reveal. The second answer reveals both
--   atomically and locks them (QUESTION_LOCKED).
-- * Question clock: the couple's timezone decides "today"; a timezone change takes effect on the next
--   local day (spec §6 update_relationship), and "today" never moves backwards.

-- ---------------------------------------------------------------------------
-- Tables
-- ---------------------------------------------------------------------------
create table public.questions (
  id              uuid primary key default gen_random_uuid(),
  stable_key      text not null unique check (stable_key ~ '^[a-z0-9_]{3,64}$'),
  category        text not null check (category ~ '^[a-z_]{2,32}$'),
  active          boolean not null default true,
  catalog_order   integer not null unique,
  catalog_version integer not null default 1
);

create table public.question_translations (
  question_id uuid not null references public.questions (id) on delete cascade,
  locale      text not null check (locale in ('vi', 'en')),
  text        text not null check (char_length(btrim(text)) between 5 and 300),
  primary key (question_id, locale)
);

create table public.daily_questions (
  id              uuid primary key default gen_random_uuid(),
  couple_id       uuid not null references public.couples (id),
  local_date      date not null,
  question_id     uuid not null references public.questions (id),
  prompt_snapshot jsonb not null,
  revealed_at     timestamptz,
  created_at      timestamptz not null default now(),
  unique (couple_id, local_date)
);
create index daily_questions_by_question on public.daily_questions (couple_id, question_id);

create table private.question_answers (
  id                uuid primary key default gen_random_uuid(),
  daily_question_id uuid not null references public.daily_questions (id),
  author_id         uuid not null references auth.users (id),
  body              text not null check (char_length(body) between 1 and 2000),
  version           integer not null default 1,
  created_at        timestamptz not null default now(),
  updated_at        timestamptz not null default now(),
  unique (daily_question_id, author_id)
);

-- Per-couple question clock. history_start = couple-local date when the couple became active with a
-- start date and timezone. next_timezone applies from next_from (a couple-local date in the old zone).
create table private.question_clock (
  couple_id     uuid primary key references public.couples (id),
  history_start date not null,
  timezone      text not null,
  next_timezone text,
  next_from     date,
  check ((next_timezone is null) = (next_from is null))
);

alter table public.questions enable row level security;
alter table public.question_translations enable row level security;
alter table public.daily_questions enable row level security;
revoke all on public.questions, public.question_translations, public.daily_questions from anon, authenticated;

-- ---------------------------------------------------------------------------
-- Clock maintenance (trigger on couples)
-- ---------------------------------------------------------------------------
create function private.sync_question_clock()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_clock private.question_clock;
  v_old_today date;
begin
  if new.status <> 'active' or new.started_on is null or new.timezone is null then
    return new;
  end if;
  select * into v_clock from private.question_clock where couple_id = new.id for update;
  if not found then
    insert into private.question_clock (couple_id, history_start, timezone)
    values (new.id, (now() at time zone new.timezone)::date, new.timezone);
  elsif new.timezone is distinct from v_clock.timezone or v_clock.next_timezone is not null then
    -- Fold a pending change that already took effect, then schedule this one for tomorrow (old zone).
    if v_clock.next_timezone is not null
       and (now() at time zone v_clock.timezone)::date >= v_clock.next_from then
      v_clock.timezone := v_clock.next_timezone;
    end if;
    v_old_today := (now() at time zone v_clock.timezone)::date;
    if new.timezone = v_clock.timezone then
      update private.question_clock set timezone = v_clock.timezone, next_timezone = null, next_from = null
      where couple_id = new.id;
    else
      update private.question_clock
      set timezone = v_clock.timezone, next_timezone = new.timezone, next_from = v_old_today + 1
      where couple_id = new.id;
    end if;
  end if;
  return new;
end;
$$;

create trigger couples_question_clock
after insert or update of status, started_on, timezone on public.couples
for each row execute function private.sync_question_clock();

-- Existing active couples (created before this migration) start their history today.
insert into private.question_clock (couple_id, history_start, timezone)
select c.id, (now() at time zone c.timezone)::date, c.timezone
from public.couples c
where c.status = 'active' and c.started_on is not null and c.timezone is not null
on conflict (couple_id) do nothing;

-- Couple-local "today" for questions: old zone until next_from, then the new zone, never before the
-- latest assigned date (so a westward move cannot reopen yesterday as "today").
create function private.question_today(p_couple_id uuid)
returns date
language plpgsql
stable
set search_path = ''
as $$
declare
  v_clock private.question_clock;
  v_today date;
begin
  select * into v_clock from private.question_clock where couple_id = p_couple_id;
  if not found then
    return null;
  end if;
  v_today := (now() at time zone v_clock.timezone)::date;
  if v_clock.next_timezone is not null and v_today >= v_clock.next_from then
    v_today := greatest((now() at time zone v_clock.next_timezone)::date, v_clock.next_from);
  end if;
  return greatest(v_today, coalesce(
    (select max(d.local_date) from public.daily_questions d where d.couple_id = p_couple_id), v_today));
end;
$$;

-- ---------------------------------------------------------------------------
-- Assignment
-- ---------------------------------------------------------------------------
-- Assigns every missing date from the last assigned date (or history start) up to p_until, in order.
-- Caller must hold the clock row lock. Least-used question first, then catalog order: no repeat until
-- the active catalog is exhausted.
create function private.assign_questions_until(p_couple_id uuid, p_until date)
returns void
language plpgsql
set search_path = ''
as $$
declare
  v_start date;
  v_day date;
  v_question uuid;
begin
  select greatest(
           c.history_start,
           coalesce((select max(d.local_date) + 1 from public.daily_questions d where d.couple_id = p_couple_id), c.history_start))
  into v_start
  from private.question_clock c where c.couple_id = p_couple_id;

  v_day := v_start;
  while v_day <= p_until loop
    select q.id into v_question
    from public.questions q
    left join public.daily_questions d on d.couple_id = p_couple_id and d.question_id = q.id
    where q.active
      and exists (select 1 from public.question_translations t where t.question_id = q.id and t.locale = 'vi')
      and exists (select 1 from public.question_translations t where t.question_id = q.id and t.locale = 'en')
    group by q.id, q.catalog_order
    order by count(d.id), q.catalog_order
    limit 1;
    if v_question is null then
      perform private.fail('UNKNOWN', 'CATALOG_EMPTY');
    end if;

    insert into public.daily_questions (couple_id, local_date, question_id, prompt_snapshot)
    select p_couple_id, v_day, v_question, jsonb_object_agg(t.locale, t.text)
    from public.question_translations t where t.question_id = v_question
    on conflict (couple_id, local_date) do nothing;
    v_day := v_day + 1;
  end loop;
end;
$$;

-- Sanitized view of one daily question for the caller: the partner's body only after reveal.
create function private.daily_question_json(p_daily_id uuid, p_uid uuid)
returns jsonb
language sql
stable
set search_path = ''
as $$
  select jsonb_build_object(
    'id', d.id,
    'local_date', d.local_date,
    'prompt', d.prompt_snapshot,
    'revealed', d.revealed_at is not null,
    'revealed_at', d.revealed_at,
    'my_answer', (
      select jsonb_build_object('body', a.body, 'version', a.version, 'updated_at', a.updated_at)
      from private.question_answers a where a.daily_question_id = d.id and a.author_id = p_uid),
    'partner_answered', exists (
      select 1 from private.question_answers a where a.daily_question_id = d.id and a.author_id <> p_uid),
    'partner_answer', case when d.revealed_at is not null then (
      select jsonb_build_object('body', a.body, 'updated_at', a.updated_at)
      from private.question_answers a where a.daily_question_id = d.id and a.author_id <> p_uid) end
  )
  from public.daily_questions d
  where d.id = p_daily_id;
$$;

-- ---------------------------------------------------------------------------
-- RPC: get_daily_question (Q-01) — today, or a past date within history (assigns lazily)
-- ---------------------------------------------------------------------------
create function public.get_daily_question(p_local_date date default null)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid uuid := private.require_uid();
  v_couple public.couples;
  v_clock private.question_clock;
  v_today date;
  v_target date;
  v_id uuid;
begin
  v_couple := private.require_active_couple();
  select * into v_clock from private.question_clock where couple_id = v_couple.id for update;
  if not found then
    perform private.fail('FORBIDDEN', 'SETUP_REQUIRED');
  end if;
  v_today := private.question_today(v_couple.id);
  v_target := coalesce(p_local_date, v_today);
  if v_target > v_today then
    perform private.fail('INVALID_INPUT', 'FUTURE_DATE');
  end if;
  if v_target < v_clock.history_start then
    perform private.fail('INVALID_INPUT', 'DATE');
  end if;

  perform private.assign_questions_until(v_couple.id, v_today);
  select d.id into v_id from public.daily_questions d where d.couple_id = v_couple.id and d.local_date = v_target;
  return jsonb_build_object('today', v_today, 'question', private.daily_question_json(v_id, v_uid));
end;
$$;

-- ---------------------------------------------------------------------------
-- RPC: submit_answer (Q-02/03) — editable until reveal; second answer reveals atomically
-- ---------------------------------------------------------------------------
create function public.submit_answer(
  p_daily_question_id uuid, p_body text, p_expected_version integer, p_operation_id uuid
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid uuid := private.require_uid();
  v_body text := btrim(coalesce(p_body, ''));
  v_payload jsonb := jsonb_build_object('daily_question_id', p_daily_question_id, 'body', p_body,
                                        'expected_version', p_expected_version);
  v_existing jsonb;
  v_couple public.couples;
  v_daily public.daily_questions;
  v_answer private.question_answers;
begin
  v_existing := private.receipt_begin('submit_answer', p_operation_id, v_payload);
  if v_existing is not null then
    return v_existing;
  end if;
  v_couple := private.require_active_couple();

  select * into v_daily from public.daily_questions where id = p_daily_question_id for update;
  if not found or v_daily.couple_id <> v_couple.id then
    perform private.fail('FORBIDDEN');
  end if;
  if v_daily.revealed_at is not null then
    perform private.fail('QUESTION_LOCKED');
  end if;
  if char_length(v_body) < 1 or char_length(v_body) > 2000 then
    perform private.fail('INVALID_INPUT', 'ANSWER_LENGTH');
  end if;

  select * into v_answer from private.question_answers
  where daily_question_id = v_daily.id and author_id = v_uid;
  if found then
    if p_expected_version is distinct from v_answer.version then
      perform private.fail('CONFLICT', 'VERSION');
    end if;
    update private.question_answers
    set body = v_body, version = version + 1, updated_at = now()
    where id = v_answer.id;
  else
    if p_expected_version is not null then
      perform private.fail('CONFLICT', 'VERSION');
    end if;
    insert into private.question_answers (daily_question_id, author_id, body)
    values (v_daily.id, v_uid, v_body);
  end if;

  if (select count(*) from private.question_answers where daily_question_id = v_daily.id) >= 2 then
    update public.daily_questions set revealed_at = now() where id = v_daily.id;
  end if;

  return private.receipt_commit('submit_answer', p_operation_id, v_payload,
    jsonb_build_object('question', private.daily_question_json(v_daily.id, v_uid)));
end;
$$;

-- ---------------------------------------------------------------------------
-- RPC: list_question_history (Q-03) — assigned days, newest first; cursor = local_date (exclusive)
-- ---------------------------------------------------------------------------
create function public.list_question_history(p_cursor date default null, p_limit integer default 30)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid uuid := private.require_uid();
  v_couple public.couples;
  v_limit integer := least(greatest(coalesce(p_limit, 30), 1), 60);
  v_items jsonb;
  v_count integer;
  v_last date;
begin
  v_couple := private.require_active_couple();
  -- Read one extra row so the last page carries no cursor.
  select coalesce(jsonb_agg(private.daily_question_json(x.id, v_uid) order by x.local_date desc)
                    filter (where x.n <= v_limit), '[]'::jsonb),
         count(*), min(x.local_date) filter (where x.n <= v_limit)
  into v_items, v_count, v_last
  from (
    select d.id, d.local_date, row_number() over (order by d.local_date desc) n
    from public.daily_questions d
    where d.couple_id = v_couple.id and (p_cursor is null or d.local_date < p_cursor)
    order by d.local_date desc
    limit v_limit + 1
  ) x;
  return jsonb_build_object('items', v_items,
                            'next_cursor', case when v_count > v_limit then v_last end);
end;
$$;

-- ---------------------------------------------------------------------------
-- Grants (same lock-down as earlier stages)
-- ---------------------------------------------------------------------------
-- Only this migration's private objects: a blanket revoke would drop the helper grants that RLS and
-- Storage policies rely on (private.my_couple_id, private.can_*_media).
revoke execute on function private.sync_question_clock(), private.question_today(uuid),
  private.assign_questions_until(uuid, date), private.daily_question_json(uuid, uuid)
  from public, anon, authenticated;
revoke all on private.question_answers, private.question_clock from public, anon, authenticated;
revoke execute on function public.get_daily_question(date), public.submit_answer(uuid, text, integer, uuid),
  public.list_question_history(date, integer) from public, anon;
grant execute on function public.get_daily_question(date), public.submit_answer(uuid, text, integer, uuid),
  public.list_question_history(date, integer) to authenticated;
