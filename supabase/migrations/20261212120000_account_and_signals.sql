-- Stage 6 (SET-01, PAIR-02, spec §7/§8): account deletion and realtime invalidation signals.
--
-- 1. delete_account: archives the live space exactly like disconnect (the partner loses access too and
--    nothing is restored automatically), permanently deletes the caller's own diary entries, photos
--    (queued for Storage cleanup), answers, profile and auth identity. The partner's own entries and
--    answers stay in the archived space, which nobody can read anymore.
-- 2. Signals: writes that change what a member sees send a content-free broadcast
--    {"kind": "diary" | "questions" | "couple"} to the private topic `couple:<couple_id>`. Only live
--    members (pending or active) may subscribe. Clients only refetch through the normal RPCs, so a
--    signal never carries diary text, answers or invite codes (Realtime is invalidation, not delivery).

-- ---------------------------------------------------------------------------
-- Foreign keys: let the auth user row go away
-- ---------------------------------------------------------------------------
alter table public.couples alter column created_by drop not null;
alter table public.couples drop constraint couples_created_by_fkey,
  add constraint couples_created_by_fkey foreign key (created_by) references auth.users (id) on delete set null;

alter table public.couple_members drop constraint couple_members_user_id_fkey,
  add constraint couple_members_user_id_fkey foreign key (user_id) references auth.users (id) on delete cascade;

alter table private.couple_invites alter column created_by drop not null;
alter table private.couple_invites drop constraint couple_invites_created_by_fkey,
  add constraint couple_invites_created_by_fkey foreign key (created_by) references auth.users (id) on delete set null;
alter table private.couple_invites drop constraint couple_invites_consumed_by_fkey,
  add constraint couple_invites_consumed_by_fkey foreign key (consumed_by) references auth.users (id) on delete set null;

alter table private.question_answers drop constraint question_answers_author_id_fkey,
  add constraint question_answers_author_id_fkey foreign key (author_id) references auth.users (id) on delete cascade;

-- Diary rows are deleted explicitly by delete_account (media must be queued first); the FK stays strict
-- so nothing else can orphan them.

-- Queued objects of a deleted account have no requester left; an operator job drains them.
alter table private.media_cleanup alter column requested_by drop not null;
alter table private.media_cleanup drop constraint media_cleanup_requested_by_fkey,
  add constraint media_cleanup_requested_by_fkey foreign key (requested_by) references auth.users (id) on delete set null;
alter table private.media_cleanup drop constraint media_cleanup_reason_check,
  add constraint media_cleanup_reason_check
    check (reason in ('entry_deleted', 'media_removed', 'pending_expired', 'account_deleted'));

-- ---------------------------------------------------------------------------
-- Signals
-- ---------------------------------------------------------------------------
create function private.signal(p_couple_id uuid, p_kind text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  if p_couple_id is null then
    return;
  end if;
  perform realtime.send(jsonb_build_object('kind', p_kind), 'changed', 'couple:' || p_couple_id::text, true);
exception when others then
  -- A missing/unavailable Realtime must never fail the write itself; clients still refresh on
  -- foreground and on a timer.
  null;
end;
$$;

create function private.signal_diary()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  perform private.signal(coalesce(new.couple_id, old.couple_id), 'diary');
  return null;
end;
$$;

create function private.signal_answer()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  perform private.signal(
    (select d.couple_id from public.daily_questions d where d.id = coalesce(new.daily_question_id, old.daily_question_id)),
    'questions');
  return null;
end;
$$;

create function private.signal_reveal()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  perform private.signal(new.couple_id, 'questions');
  return null;
end;
$$;

create function private.signal_couple()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  perform private.signal(coalesce(new.id, old.id), 'couple');
  return null;
end;
$$;

create function private.signal_member()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  perform private.signal(coalesce(new.couple_id, old.couple_id), 'couple');
  return null;
end;
$$;

create trigger diary_entries_signal after insert or update or delete on public.diary_entries
  for each row execute function private.signal_diary();
create trigger question_answers_signal after insert or update on private.question_answers
  for each row execute function private.signal_answer();
create trigger daily_questions_reveal_signal after update of revealed_at on public.daily_questions
  for each row when (old.revealed_at is distinct from new.revealed_at) execute function private.signal_reveal();
create trigger couples_signal after update on public.couples
  for each row execute function private.signal_couple();
create trigger couple_members_signal after insert or update on public.couple_members
  for each row execute function private.signal_member();

-- Subscribing to `couple:<id>` requires live membership of that couple (pending or active). Only the
-- broadcast extension is allowed; presence and client-sent broadcasts are not granted.
create policy couple_signal_receive on realtime.messages
  for select to authenticated
  using (
    realtime.messages.extension = 'broadcast'
    and (select realtime.topic()) = 'couple:' || (select private.my_couple_id())::text
  );

-- ---------------------------------------------------------------------------
-- delete_account
-- ---------------------------------------------------------------------------
create function public.delete_account(p_confirmation text)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid uuid := private.require_uid();
  v_couple uuid;
begin
  -- A fixed phrase guards against a client bug calling this by accident; the UI asks the user first.
  if p_confirmation is distinct from 'DELETE_MY_ACCOUNT' then
    perform private.fail('INVALID_INPUT', 'CONFIRMATION');
  end if;

  -- 1. Archive the live space (same effect as disconnect; the partner is signalled by the triggers).
  v_couple := private.my_couple_id();
  if v_couple is not null then
    perform 1 from public.couples where id = v_couple for update;
    update public.couple_members set ended_at = now() where couple_id = v_couple and ended_at is null;
    update public.couples
    set status = 'disconnected', disconnected_at = now(), version = version + 1
    where id = v_couple;
    update private.couple_invites set revoked_at = now()
    where couple_id = v_couple and consumed_at is null and revoked_at is null;
    perform private.forget_invite_receipts(v_couple);
  end if;

  -- 2. Own photos (published and still pending) go to the cleanup queue before their rows disappear.
  insert into private.media_cleanup (object_path, requested_by, reason)
  select m.object_path, null, 'account_deleted'
  from public.diary_media m
  join public.diary_entries e on e.id = m.entry_id
  where e.author_id = v_uid
  on conflict (object_path) do update set requested_by = null, reason = 'account_deleted';

  insert into private.media_cleanup (object_path, requested_by, reason)
  select p.object_path, null, 'account_deleted'
  from private.pending_media p
  where p.author_id = v_uid
  on conflict (object_path) do update set requested_by = null, reason = 'account_deleted';

  -- 3. Own content.
  delete from public.diary_media m using public.diary_entries e
  where m.entry_id = e.id and e.author_id = v_uid;
  delete from public.diary_entries where author_id = v_uid;
  delete from private.question_answers where author_id = v_uid;

  -- 4. Identity: cascades profile, memberships, answers, receipts, pending uploads, rate-limit rows;
  --    couples/invites keep the row with created_by/consumed_by set to null.
  delete from auth.users where id = v_uid;

  return jsonb_build_object('deleted', true);
end;
$$;

-- ---------------------------------------------------------------------------
-- Grants: only this migration's functions (helpers needed by RLS/Storage keep their grants)
-- ---------------------------------------------------------------------------
revoke execute on function
  private.signal(uuid, text),
  private.signal_diary(),
  private.signal_answer(),
  private.signal_reveal(),
  private.signal_couple(),
  private.signal_member()
from public, anon, authenticated;

revoke execute on function public.delete_account(text) from public, anon;
grant execute on function public.delete_account(text) to authenticated;
