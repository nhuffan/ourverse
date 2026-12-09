-- Stage 2 · Auth, profile, pairing (AUTH-01/02, PAIR-01/02, LOVE-01 setup)
-- Spec §5–7. All writes go through SECURITY DEFINER RPCs; clients have no direct write grants.

create extension if not exists pgcrypto with schema extensions;

-- ---------------------------------------------------------------------------
-- private schema: server-only state (never exposed through the API)
-- ---------------------------------------------------------------------------
create schema if not exists private;
revoke all on schema private from public;
alter default privileges in schema private revoke execute on functions from public;
-- Only needed so RLS policies can call private.my_couple_id(); no table grants are given.
grant usage on schema private to authenticated;

create table private.app_secrets (
  name  text primary key,
  value bytea not null
);
insert into private.app_secrets (name, value)
values ('invite_hmac_key', extensions.gen_random_bytes(32));

-- ---------------------------------------------------------------------------
-- Error helper: errors are raised as SQLSTATE P0001 with the typed code as message.
-- ---------------------------------------------------------------------------
create function private.fail(p_code text, p_detail text default null)
returns void
language plpgsql
set search_path = ''
as $$
begin
  raise exception using errcode = 'P0001', message = p_code, detail = coalesce(p_detail, '');
end;
$$;

create function private.require_uid()
returns uuid
language plpgsql
stable
set search_path = ''
as $$
declare
  v_uid uuid := auth.uid();
begin
  if v_uid is null then
    perform private.fail('UNAUTHENTICATED');
  end if;
  return v_uid;
end;
$$;

-- ---------------------------------------------------------------------------
-- Tables
-- ---------------------------------------------------------------------------
create table public.profiles (
  id           uuid primary key references auth.users (id) on delete cascade,
  display_name text not null
    check (char_length(display_name) between 1 and 50 and display_name = btrim(display_name)),
  avatar_path  text check (avatar_path is null or avatar_path like (id::text || '/%')),
  locale       text not null default 'vi' check (locale in ('vi', 'en')),
  created_at   timestamptz not null default now(),
  updated_at   timestamptz not null default now()
);

create type public.couple_status as enum ('pending', 'active', 'disconnected');

create table public.couples (
  id              uuid primary key default gen_random_uuid(),
  status          public.couple_status not null default 'pending',
  started_on      date,
  timezone        text,
  version         integer not null default 1,
  created_by      uuid not null references auth.users (id),
  created_at      timestamptz not null default now(),
  disconnected_at timestamptz,
  constraint couples_disconnected_at_matches_status
    check ((status = 'disconnected') = (disconnected_at is not null))
);

create table public.couple_members (
  couple_id uuid not null references public.couples (id),
  user_id   uuid not null references auth.users (id),
  joined_at timestamptz not null default now(),
  ended_at  timestamptz,
  primary key (couple_id, user_id)
);
-- PAIR-01: at most one pending/active membership per user.
create unique index couple_members_one_live_per_user
  on public.couple_members (user_id) where ended_at is null;
create index couple_members_live_by_couple
  on public.couple_members (couple_id) where ended_at is null;

create table private.couple_invites (
  id          uuid primary key default gen_random_uuid(),
  couple_id   uuid not null references public.couples (id),
  code_digest bytea not null unique,
  created_by  uuid not null references auth.users (id),
  created_at  timestamptz not null default now(),
  expires_at  timestamptz not null,
  consumed_at timestamptz,
  consumed_by uuid references auth.users (id),
  revoked_at  timestamptz
);
create unique index couple_invites_one_live_per_couple
  on private.couple_invites (couple_id) where consumed_at is null and revoked_at is null;

create table private.invite_failures (
  user_id      uuid not null references auth.users (id) on delete cascade,
  attempted_at timestamptz not null default now()
);
create index invite_failures_recent on private.invite_failures (user_id, attempted_at desc);

create table private.mutation_receipts (
  user_id      uuid not null references auth.users (id) on delete cascade,
  operation_id uuid not null,
  operation    text not null,
  request_hash text not null,
  result       jsonb not null,
  created_at   timestamptz not null default now(),
  primary key (user_id, operation_id)
);

-- ---------------------------------------------------------------------------
-- Membership helper used by RLS (SECURITY DEFINER avoids policy recursion)
-- ---------------------------------------------------------------------------
create function private.my_couple_id()
returns uuid
language sql
stable
security definer
set search_path = ''
as $$
  select m.couple_id
  from public.couple_members m
  join public.couples c on c.id = m.couple_id
  where m.user_id = auth.uid()
    and m.ended_at is null
    and c.status <> 'disconnected'
  limit 1;
$$;
grant execute on function private.my_couple_id() to authenticated;

-- ---------------------------------------------------------------------------
-- RLS + grants: read-only, own/space-scoped; no anonymous access
-- ---------------------------------------------------------------------------
alter table public.profiles enable row level security;
alter table public.couples enable row level security;
alter table public.couple_members enable row level security;

revoke all on public.profiles, public.couples, public.couple_members from anon, authenticated;
grant select on public.profiles, public.couples, public.couple_members to authenticated;

create policy profiles_select_own on public.profiles
  for select to authenticated using (id = (select auth.uid()));

create policy couples_select_member on public.couples
  for select to authenticated using (id = (select private.my_couple_id()));

create policy couple_members_select_member on public.couple_members
  for select to authenticated using (couple_id = (select private.my_couple_id()));

-- ---------------------------------------------------------------------------
-- Idempotency: replay returns the stored result; a reused id with another payload is rejected
-- ---------------------------------------------------------------------------
create function private.receipt_begin(p_operation text, p_operation_id uuid, p_payload jsonb)
returns jsonb
language plpgsql
set search_path = ''
as $$
declare
  v_uid uuid := private.require_uid();
  v_receipt private.mutation_receipts;
begin
  if p_operation_id is null then
    perform private.fail('INVALID_INPUT', 'operation_id is required');
  end if;
  perform pg_advisory_xact_lock(hashtextextended(v_uid::text || ':' || p_operation_id::text, 0));

  select * into v_receipt
  from private.mutation_receipts
  where user_id = v_uid and operation_id = p_operation_id;

  if not found then
    return null;
  end if;
  if v_receipt.operation <> p_operation or v_receipt.request_hash <> md5(p_payload::text) then
    perform private.fail('INVALID_INPUT', 'OPERATION_ID_REUSED');
  end if;
  return v_receipt.result;
end;
$$;

create function private.receipt_commit(
  p_operation text, p_operation_id uuid, p_payload jsonb, p_result jsonb
)
returns jsonb
language plpgsql
set search_path = ''
as $$
begin
  insert into private.mutation_receipts (user_id, operation_id, operation, request_hash, result)
  values (auth.uid(), p_operation_id, p_operation, md5(p_payload::text), p_result);
  return p_result;
end;
$$;

-- ---------------------------------------------------------------------------
-- Invite codes: 6 chars from an unambiguous alphabet, stored only as a keyed digest
-- ---------------------------------------------------------------------------
create function private.random_invite_code()
returns text
language plpgsql
volatile
set search_path = ''
as $$
declare
  v_alphabet constant text := 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789'; -- 32 symbols, no 0/O/1/I
  v_bytes bytea := extensions.gen_random_bytes(6);
  v_code text := '';
begin
  for i in 0..5 loop
    v_code := v_code || substr(v_alphabet, (get_byte(v_bytes, i) % 32) + 1, 1);
  end loop;
  return v_code;
end;
$$;

create function private.invite_digest(p_code text)
returns bytea
language sql
stable
set search_path = ''
as $$
  select extensions.hmac(
    convert_to(p_code, 'UTF8'),
    (select s.value from private.app_secrets s where s.name = 'invite_hmac_key'),
    'sha256'
  );
$$;

create function private.forget_invite_receipts(p_couple_id uuid)
returns void
language sql
set search_path = ''
as $$
  -- Receipts of create/rotate hold the plaintext code for replay; drop them once it is unusable.
  delete from private.mutation_receipts
  where operation in ('create_couple', 'rotate_invite')
    and result ->> 'couple_id' = p_couple_id::text;
$$;

create function private.issue_invite(p_couple_id uuid, p_created_by uuid)
returns jsonb
language plpgsql
set search_path = ''
as $$
declare
  v_code text;
  v_id uuid;
  v_expires timestamptz;
begin
  update private.couple_invites
  set revoked_at = now()
  where couple_id = p_couple_id and consumed_at is null and revoked_at is null;

  for attempt in 1..5 loop
    v_code := private.random_invite_code();
    begin
      insert into private.couple_invites (couple_id, code_digest, created_by, expires_at)
      values (p_couple_id, private.invite_digest(v_code), p_created_by, now() + interval '24 hours')
      returning id, expires_at into v_id, v_expires;
      return jsonb_build_object('invite_id', v_id, 'code', v_code, 'expires_at', v_expires);
    exception when unique_violation then
      -- digest collision with an old code; try another
    end;
  end loop;
  perform private.fail('UNKNOWN', 'could not allocate invite code');
  return null;
end;
$$;

create function private.couple_json(p_couple public.couples)
returns jsonb
language sql
stable
set search_path = ''
as $$
  select jsonb_build_object(
    'id', p_couple.id,
    'status', p_couple.status,
    'started_on', p_couple.started_on,
    'timezone', p_couple.timezone,
    'version', p_couple.version,
    'created_at', p_couple.created_at
  );
$$;

create function private.require_profile(p_uid uuid)
returns void
language plpgsql
stable
set search_path = ''
as $$
begin
  if not exists (select 1 from public.profiles where id = p_uid) then
    perform private.fail('INVALID_INPUT', 'PROFILE_REQUIRED');
  end if;
end;
$$;

-- ---------------------------------------------------------------------------
-- RPC: get_bootstrap
-- ---------------------------------------------------------------------------
create function public.get_bootstrap()
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_uid uuid := private.require_uid();
  v_profile jsonb;
  v_couple public.couples;
  v_partner jsonb;
  v_invite jsonb;
  v_state text;
begin
  select jsonb_build_object('id', p.id, 'display_name', p.display_name,
                            'avatar_path', p.avatar_path, 'locale', p.locale)
  into v_profile
  from public.profiles p where p.id = v_uid;

  select c.* into v_couple
  from public.couples c
  join public.couple_members m on m.couple_id = c.id
  where m.user_id = v_uid and m.ended_at is null and c.status <> 'disconnected';

  if v_couple.id is not null then
    -- Partner "safe profile": no email, no auth metadata.
    select jsonb_build_object('id', p.id, 'display_name', p.display_name, 'avatar_path', p.avatar_path)
    into v_partner
    from public.couple_members m
    join public.profiles p on p.id = m.user_id
    where m.couple_id = v_couple.id and m.ended_at is null and m.user_id <> v_uid;

    select jsonb_build_object('expires_at', i.expires_at)
    into v_invite
    from private.couple_invites i
    where i.couple_id = v_couple.id and i.consumed_at is null and i.revoked_at is null
      and i.expires_at > now();
  end if;

  v_state := case
    when v_profile is null then 'NeedsProfile'
    when v_couple.id is null then 'Unpaired'
    when v_couple.status = 'pending' then 'WaitingPartner'
    when v_couple.started_on is null or v_couple.timezone is null then 'NeedsRelationshipSetup'
    else 'Ready'
  end;

  return jsonb_build_object(
    'state', v_state,
    'profile', v_profile,
    'couple', case when v_couple.id is null then null else private.couple_json(v_couple) end,
    'partner', v_partner,
    'invite', v_invite
  );
end;
$$;

-- ---------------------------------------------------------------------------
-- RPC: upsert_profile (AUTH-02)
-- ---------------------------------------------------------------------------
create function public.upsert_profile(p_display_name text, p_locale text, p_operation_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid uuid := private.require_uid();
  v_name text := btrim(coalesce(p_display_name, ''));
  v_payload jsonb := jsonb_build_object('display_name', p_display_name, 'locale', p_locale);
  v_existing jsonb;
  v_result jsonb;
begin
  v_existing := private.receipt_begin('upsert_profile', p_operation_id, v_payload);
  if v_existing is not null then
    return v_existing;
  end if;

  if char_length(v_name) not between 1 and 50 then
    perform private.fail('INVALID_INPUT', 'DISPLAY_NAME_LENGTH');
  end if;
  if coalesce(p_locale, '') not in ('vi', 'en') then
    perform private.fail('INVALID_INPUT', 'LOCALE');
  end if;

  insert into public.profiles (id, display_name, locale)
  values (v_uid, v_name, p_locale)
  on conflict (id) do update
    set display_name = excluded.display_name, locale = excluded.locale, updated_at = now();

  select jsonb_build_object('id', p.id, 'display_name', p.display_name,
                            'avatar_path', p.avatar_path, 'locale', p.locale)
  into v_result
  from public.profiles p where p.id = v_uid;

  return private.receipt_commit('upsert_profile', p_operation_id, v_payload, v_result);
end;
$$;

-- ---------------------------------------------------------------------------
-- RPC: create_couple (PAIR-01)
-- ---------------------------------------------------------------------------
create function public.create_couple(p_operation_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid uuid := private.require_uid();
  v_payload constant jsonb := '{}'::jsonb;
  v_existing jsonb;
  v_couple_id uuid;
  v_invite jsonb;
begin
  v_existing := private.receipt_begin('create_couple', p_operation_id, v_payload);
  if v_existing is not null then
    return v_existing;
  end if;

  perform private.require_profile(v_uid);
  perform pg_advisory_xact_lock(hashtextextended('membership:' || v_uid::text, 0));
  if private.my_couple_id() is not null then
    perform private.fail('ALREADY_PAIRED');
  end if;

  insert into public.couples (created_by) values (v_uid) returning id into v_couple_id;
  insert into public.couple_members (couple_id, user_id) values (v_couple_id, v_uid);
  v_invite := private.issue_invite(v_couple_id, v_uid);

  return private.receipt_commit('create_couple', p_operation_id, v_payload,
    jsonb_build_object('couple_id', v_couple_id) || v_invite);
end;
$$;

-- ---------------------------------------------------------------------------
-- RPC: rotate_invite (PAIR-01)
-- ---------------------------------------------------------------------------
create function public.rotate_invite(p_couple_id uuid, p_operation_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid uuid := private.require_uid();
  v_payload jsonb := jsonb_build_object('couple_id', p_couple_id);
  v_existing jsonb;
  v_couple public.couples;
  v_invite jsonb;
begin
  v_existing := private.receipt_begin('rotate_invite', p_operation_id, v_payload);
  if v_existing is not null then
    return v_existing;
  end if;

  if p_couple_id is null or private.my_couple_id() is distinct from p_couple_id then
    perform private.fail('FORBIDDEN');
  end if;
  select * into v_couple from public.couples where id = p_couple_id for update;
  if v_couple.status <> 'pending' then
    perform private.fail('CONFLICT', 'COUPLE_NOT_PENDING');
  end if;

  perform private.forget_invite_receipts(p_couple_id);
  v_invite := private.issue_invite(p_couple_id, v_uid);

  return private.receipt_commit('rotate_invite', p_operation_id, v_payload,
    jsonb_build_object('couple_id', p_couple_id) || v_invite);
end;
$$;

-- ---------------------------------------------------------------------------
-- RPC: join_couple (PAIR-01)
-- Invalid / expired codes RETURN {"error": ...} instead of raising, so the failed attempt
-- is committed and counts toward the rate limit (5 failures / 15 min / user).
-- ---------------------------------------------------------------------------
create function private.join_failure(p_uid uuid, p_code text)
returns jsonb
language plpgsql
set search_path = ''
as $$
begin
  insert into private.invite_failures (user_id) values (p_uid);
  return jsonb_build_object('error', p_code);
end;
$$;

create function public.join_couple(p_code text, p_operation_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid uuid := private.require_uid();
  v_code text := upper(regexp_replace(coalesce(p_code, ''), '[\s-]', '', 'g'));
  v_payload jsonb := jsonb_build_object('code', v_code);
  v_existing jsonb;
  v_invite private.couple_invites;
  v_couple public.couples;
  v_live_members integer;
begin
  v_existing := private.receipt_begin('join_couple', p_operation_id, v_payload);
  if v_existing is not null then
    return v_existing;
  end if;

  perform private.require_profile(v_uid);
  perform pg_advisory_xact_lock(hashtextextended('membership:' || v_uid::text, 0));
  if private.my_couple_id() is not null then
    perform private.fail('ALREADY_PAIRED');
  end if;

  if (select count(*) from private.invite_failures f
      where f.user_id = v_uid and f.attempted_at > now() - interval '15 minutes') >= 5 then
    perform private.fail('RATE_LIMITED');
  end if;

  if v_code !~ '^[A-Z0-9]{6}$' then
    return private.join_failure(v_uid, 'INVITE_INVALID');
  end if;

  select * into v_invite
  from private.couple_invites
  where code_digest = private.invite_digest(v_code)
  for update;

  if not found or v_invite.revoked_at is not null or v_invite.consumed_at is not null then
    return private.join_failure(v_uid, 'INVITE_INVALID');
  end if;
  if v_invite.expires_at <= now() then
    return private.join_failure(v_uid, 'INVITE_EXPIRED');
  end if;

  select * into v_couple from public.couples where id = v_invite.couple_id for update;
  select count(*) into v_live_members
  from public.couple_members where couple_id = v_couple.id and ended_at is null;
  if v_couple.status <> 'pending' or v_live_members >= 2 then
    perform private.fail('COUPLE_FULL');
  end if;

  insert into public.couple_members (couple_id, user_id) values (v_couple.id, v_uid);
  update public.couples set status = 'active', version = version + 1
  where id = v_couple.id returning * into v_couple;
  update private.couple_invites set consumed_at = now(), consumed_by = v_uid where id = v_invite.id;
  perform private.forget_invite_receipts(v_couple.id);

  return private.receipt_commit('join_couple', p_operation_id, v_payload,
    jsonb_build_object('couple_id', v_couple.id, 'couple', private.couple_json(v_couple)));
end;
$$;

-- ---------------------------------------------------------------------------
-- RPC: update_relationship (LOVE-01)
-- ---------------------------------------------------------------------------
create function public.update_relationship(
  p_couple_id uuid, p_started_on date, p_timezone text, p_expected_version integer, p_operation_id uuid
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_payload jsonb := jsonb_build_object('couple_id', p_couple_id, 'started_on', p_started_on,
                                        'timezone', p_timezone, 'expected_version', p_expected_version);
  v_existing jsonb;
  v_couple public.couples;
begin
  perform private.require_uid();
  v_existing := private.receipt_begin('update_relationship', p_operation_id, v_payload);
  if v_existing is not null then
    return v_existing;
  end if;

  if p_couple_id is null or private.my_couple_id() is distinct from p_couple_id then
    perform private.fail('FORBIDDEN');
  end if;
  if p_timezone is null
     or not (p_timezone = 'UTC' or p_timezone ~ '^[A-Za-z_]+(/[A-Za-z0-9_+-]+)+$')
     or not exists (select 1 from pg_catalog.pg_timezone_names where name = p_timezone) then
    perform private.fail('INVALID_INPUT', 'TIMEZONE');
  end if;
  if p_started_on is null or p_started_on > (now() at time zone p_timezone)::date then
    perform private.fail('INVALID_INPUT', 'FUTURE_DATE');
  end if;

  select * into v_couple from public.couples where id = p_couple_id for update;
  if v_couple.status <> 'active' then
    perform private.fail('CONFLICT', 'COUPLE_NOT_ACTIVE');
  end if;
  if v_couple.version <> p_expected_version then
    perform private.fail('CONFLICT', 'VERSION');
  end if;

  update public.couples
  set started_on = p_started_on, timezone = p_timezone, version = version + 1
  where id = p_couple_id
  returning * into v_couple;

  return private.receipt_commit('update_relationship', p_operation_id, v_payload,
    jsonb_build_object('couple', private.couple_json(v_couple)));
end;
$$;

-- ---------------------------------------------------------------------------
-- RPC: disconnect (PAIR-02) — archive, end both memberships, revoke invites, no reuse
-- ---------------------------------------------------------------------------
create function public.disconnect(p_couple_id uuid, p_operation_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_payload jsonb := jsonb_build_object('couple_id', p_couple_id);
  v_existing jsonb;
begin
  perform private.require_uid();
  v_existing := private.receipt_begin('disconnect', p_operation_id, v_payload);
  if v_existing is not null then
    return v_existing;
  end if;

  if p_couple_id is null or private.my_couple_id() is distinct from p_couple_id then
    perform private.fail('FORBIDDEN');
  end if;

  perform 1 from public.couples where id = p_couple_id for update;
  update public.couple_members set ended_at = now() where couple_id = p_couple_id and ended_at is null;
  update public.couples
  set status = 'disconnected', disconnected_at = now(), version = version + 1
  where id = p_couple_id;
  update private.couple_invites set revoked_at = now()
  where couple_id = p_couple_id and consumed_at is null and revoked_at is null;
  perform private.forget_invite_receipts(p_couple_id);

  return private.receipt_commit('disconnect', p_operation_id, v_payload,
    jsonb_build_object('couple_id', p_couple_id, 'status', 'disconnected'));
end;
$$;

-- ---------------------------------------------------------------------------
-- Lock down private: Supabase's default privileges grant EXECUTE on new functions to
-- anon/authenticated in every schema, so revoke explicitly and re-grant only the RLS helper.
-- (Caught by supabase/tests/010_pairing_security.test.sql.)
-- ---------------------------------------------------------------------------
revoke execute on all functions in schema private from public, anon, authenticated;
revoke all on all tables in schema private from public, anon, authenticated;
grant execute on function private.my_couple_id() to authenticated;

-- ---------------------------------------------------------------------------
-- Function grants: authenticated only (Supabase grants new public functions to anon by default)
-- ---------------------------------------------------------------------------
revoke execute on function
  public.get_bootstrap(),
  public.upsert_profile(text, text, uuid),
  public.create_couple(uuid),
  public.rotate_invite(uuid, uuid),
  public.join_couple(text, uuid),
  public.update_relationship(uuid, date, text, integer, uuid),
  public.disconnect(uuid, uuid)
from public, anon;

grant execute on function
  public.get_bootstrap(),
  public.upsert_profile(text, text, uuid),
  public.create_couple(uuid),
  public.rotate_invite(uuid, uuid),
  public.join_couple(text, uuid),
  public.update_relationship(uuid, date, text, integer, uuid),
  public.disconnect(uuid, uuid)
to authenticated;
