-- Private avatar (AUTH-02 "optional private avatar", D-017).
--
-- Avatars live in the private `diary-media` bucket under avatars/<user_id>/<uuid>.jpg, so the existing
-- cleanup queue and `media-cleanup` job remove replaced, removed and abandoned images unchanged.
-- Flow: prepare_avatar hands out an upload slot, the client uploads a square JPEG through the Storage
-- API, set_avatar checks the object and points the profile at it. Only the owner and a live partner can
-- read it; the old image is queued for removal.

-- ---------------------------------------------------------------------------
-- Profile column: only paths this flow creates
-- ---------------------------------------------------------------------------
alter table public.profiles drop constraint profiles_check, -- the unnamed P0 check (avatar_path like id || '/%')
  add constraint profiles_avatar_path_check check (
    avatar_path is null
    or avatar_path ~ ('^avatars/' || id::text || '/[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\.jpg$')
  );

-- ---------------------------------------------------------------------------
-- Upload slots
-- ---------------------------------------------------------------------------
create table private.pending_avatars (
  object_path text primary key,
  user_id     uuid not null references public.profiles (id) on delete cascade,
  created_at  timestamptz not null default now(),
  expires_at  timestamptz not null
);
create index pending_avatars_by_user on private.pending_avatars (user_id);

alter table private.media_cleanup drop constraint media_cleanup_reason_check,
  add constraint media_cleanup_reason_check
    check (reason in ('entry_deleted', 'media_removed', 'pending_expired', 'account_deleted',
                      'avatar_replaced', 'avatar_removed'));

-- ---------------------------------------------------------------------------
-- Storage policies (permissive: OR-ed with the diary photo policies)
-- ---------------------------------------------------------------------------
create function private.can_upload_avatar(p_bucket text, p_name text)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select p_bucket = 'diary-media' and exists (
    select 1 from private.pending_avatars pa
    where pa.object_path = p_name and pa.user_id = auth.uid() and pa.expires_at > now()
  );
$$;

create function private.can_read_avatar(p_bucket text, p_name text)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select p_bucket = 'diary-media' and p_name like 'avatars/%' and (
    exists (
      select 1 from public.profiles p
      where p.avatar_path = p_name
        and (
          p.id = auth.uid()
          or exists (
            select 1 from public.couple_members m
            where m.user_id = p.id and m.ended_at is null and m.couple_id = private.my_couple_id()
          )
        )
    )
    or exists (select 1 from private.pending_avatars pa where pa.object_path = p_name and pa.user_id = auth.uid())
  );
$$;

create function private.can_delete_avatar(p_bucket text, p_name text)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select p_bucket = 'diary-media'
    and exists (select 1 from private.pending_avatars pa where pa.object_path = p_name and pa.user_id = auth.uid());
$$;

-- No UPDATE policy: an uploaded avatar is never overwritten; a new one gets a new path.
create policy avatar_insert on storage.objects
  for insert to authenticated with check (private.can_upload_avatar(bucket_id, name));
create policy avatar_select on storage.objects
  for select to authenticated using (private.can_read_avatar(bucket_id, name));
create policy avatar_delete on storage.objects
  for delete to authenticated using (private.can_delete_avatar(bucket_id, name));

-- ---------------------------------------------------------------------------
-- Helpers
-- ---------------------------------------------------------------------------
create function private.profile_json(p_uid uuid)
returns jsonb
language sql
stable
set search_path = ''
as $$
  select jsonb_build_object('id', p.id, 'display_name', p.display_name,
                            'avatar_path', p.avatar_path, 'locale', p.locale)
  from public.profiles p where p.id = p_uid;
$$;

-- The partner refreshes on the existing "couple" signal and picks up the new avatar.
create function private.signal_avatar()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  perform private.signal(m.couple_id, 'couple')
  from public.couple_members m
  join public.couples c on c.id = m.couple_id
  where m.user_id = new.id and m.ended_at is null and c.status <> 'disconnected';
  return null;
end;
$$;

create trigger profiles_avatar_signal after update of avatar_path on public.profiles
  for each row when (old.avatar_path is distinct from new.avatar_path) execute function private.signal_avatar();

-- Account deletion cascades the profile: queue its images before the rows go.
create function private.queue_deleted_avatar()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  insert into private.media_cleanup (object_path, requested_by, reason)
  select x.path, null, 'account_deleted'
  from (
    select old.avatar_path as path where old.avatar_path is not null
    union
    select pa.object_path from private.pending_avatars pa where pa.user_id = old.id
  ) x
  on conflict (object_path) do update set requested_by = null, reason = 'account_deleted';
  return old;
end;
$$;

create trigger profiles_queue_avatar before delete on public.profiles
  for each row execute function private.queue_deleted_avatar();

-- ---------------------------------------------------------------------------
-- RPC: prepare_avatar
-- ---------------------------------------------------------------------------
create function public.prepare_avatar(p_operation_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid uuid := private.require_uid();
  v_payload jsonb := '{}'::jsonb;
  v_existing jsonb;
  v_path text;
  v_result jsonb;
begin
  v_existing := private.receipt_begin('prepare_avatar', p_operation_id, v_payload);
  if v_existing is not null then
    return v_existing;
  end if;
  perform private.require_profile(v_uid);

  -- Expired slots go to the cleanup queue (their upload, if any, is abandoned).
  with expired as (
    delete from private.pending_avatars
    where user_id = v_uid and expires_at <= now()
    returning object_path
  )
  insert into private.media_cleanup (object_path, requested_by, reason)
  select object_path, v_uid, 'pending_expired' from expired
  on conflict (object_path) do nothing;

  if (select count(*) from private.pending_avatars where user_id = v_uid) >= 3 then
    perform private.fail('RATE_LIMITED', 'AVATAR_SLOTS');
  end if;

  v_path := 'avatars/' || v_uid::text || '/' || gen_random_uuid()::text || '.jpg';
  insert into private.pending_avatars (object_path, user_id, expires_at)
  values (v_path, v_uid, now() + interval '1 hour');

  v_result := jsonb_build_object('path', v_path);
  return private.receipt_commit('prepare_avatar', p_operation_id, v_payload, v_result);
end;
$$;

-- ---------------------------------------------------------------------------
-- RPC: set_avatar
-- ---------------------------------------------------------------------------
create function public.set_avatar(p_path text, p_operation_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid uuid := private.require_uid();
  v_payload jsonb := jsonb_build_object('path', p_path);
  v_existing jsonb;
  v_slot private.pending_avatars;
  v_object storage.objects;
  v_old text;
begin
  v_existing := private.receipt_begin('set_avatar', p_operation_id, v_payload);
  if v_existing is not null then
    return v_existing;
  end if;
  perform private.require_profile(v_uid);

  select * into v_slot from private.pending_avatars where object_path = p_path and user_id = v_uid;
  if not found then
    perform private.fail('INVALID_INPUT', 'AVATAR_INVALID');
  end if;
  if v_slot.expires_at <= now() then
    perform private.fail('INVALID_INPUT', 'AVATAR_EXPIRED');
  end if;
  select * into v_object from storage.objects where bucket_id = 'diary-media' and name = p_path;
  if not found then
    perform private.fail('INVALID_INPUT', 'AVATAR_MISSING');
  end if;
  if coalesce((v_object.metadata ->> 'size')::bigint, 0) > 1048576
     or coalesce(v_object.metadata ->> 'mimetype', '') <> 'image/jpeg' then
    perform private.fail('INVALID_INPUT', 'AVATAR_TYPE');
  end if;

  select avatar_path into v_old from public.profiles where id = v_uid for update;
  update public.profiles set avatar_path = p_path, updated_at = now() where id = v_uid;
  delete from private.pending_avatars where object_path = p_path;
  if v_old is not null then
    insert into private.media_cleanup (object_path, requested_by, reason)
    values (v_old, v_uid, 'avatar_replaced')
    on conflict (object_path) do nothing;
  end if;

  return private.receipt_commit('set_avatar', p_operation_id, v_payload, private.profile_json(v_uid));
end;
$$;

-- ---------------------------------------------------------------------------
-- RPC: remove_avatar
-- ---------------------------------------------------------------------------
create function public.remove_avatar(p_operation_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid uuid := private.require_uid();
  v_payload jsonb := '{}'::jsonb;
  v_existing jsonb;
  v_old text;
begin
  v_existing := private.receipt_begin('remove_avatar', p_operation_id, v_payload);
  if v_existing is not null then
    return v_existing;
  end if;
  perform private.require_profile(v_uid);

  select avatar_path into v_old from public.profiles where id = v_uid for update;
  if v_old is not null then
    update public.profiles set avatar_path = null, updated_at = now() where id = v_uid;
    insert into private.media_cleanup (object_path, requested_by, reason)
    values (v_old, v_uid, 'avatar_removed')
    on conflict (object_path) do nothing;
  end if;

  return private.receipt_commit('remove_avatar', p_operation_id, v_payload, private.profile_json(v_uid));
end;
$$;

-- ---------------------------------------------------------------------------
-- Cleanup job: also expire avatar slots, and never hand out a path still in use
-- ---------------------------------------------------------------------------
create or replace function public.media_cleanup_claim(p_limit integer default 100)
returns table (object_path text)
language plpgsql
security definer
set search_path = ''
as $$
begin
  with expired as (
    delete from private.pending_media where expires_at <= now()
    returning private.pending_media.object_path, private.pending_media.expires_at
  )
  -- Queued as of its expiry: no device is still about to remove it, so it needs no grace period.
  insert into private.media_cleanup (object_path, requested_by, reason, queued_at)
  select e.object_path, null, 'pending_expired', e.expires_at from expired e
  on conflict on constraint media_cleanup_pkey do nothing;

  with expired as (
    delete from private.pending_avatars where expires_at <= now()
    returning private.pending_avatars.object_path, private.pending_avatars.expires_at
  )
  insert into private.media_cleanup (object_path, requested_by, reason, queued_at)
  select e.object_path, null, 'pending_expired', e.expires_at from expired e
  on conflict on constraint media_cleanup_pkey do nothing;

  return query
  select mc.object_path
  from private.media_cleanup mc
  where mc.queued_at <= now() - interval '10 minutes'
    and not exists (select 1 from public.diary_media dm where dm.object_path = mc.object_path)
    and not exists (select 1 from private.pending_media pm where pm.object_path = mc.object_path)
    and not exists (select 1 from public.profiles p where p.avatar_path = mc.object_path)
    and not exists (select 1 from private.pending_avatars pa where pa.object_path = mc.object_path)
  order by mc.queued_at, mc.object_path
  limit least(greatest(coalesce(p_limit, 100), 1), 1000);
end;
$$;

-- ---------------------------------------------------------------------------
-- Grants
-- ---------------------------------------------------------------------------
revoke all on private.pending_avatars from public, anon, authenticated;
revoke execute on function
  private.can_upload_avatar(text, text),
  private.can_read_avatar(text, text),
  private.can_delete_avatar(text, text),
  private.profile_json(uuid),
  private.signal_avatar(),
  private.queue_deleted_avatar()
from public, anon, authenticated;
grant execute on function
  private.can_upload_avatar(text, text),
  private.can_read_avatar(text, text),
  private.can_delete_avatar(text, text)
to authenticated;

revoke execute on function
  public.prepare_avatar(uuid),
  public.set_avatar(text, uuid),
  public.remove_avatar(uuid)
from public, anon;
grant execute on function
  public.prepare_avatar(uuid),
  public.set_avatar(text, uuid),
  public.remove_avatar(uuid)
to authenticated;
