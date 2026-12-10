-- Stage 4 · Shared diary + private media (DIA-01/02/03). Spec §5–8.
-- Clients never read or write the diary tables directly: reads go through list_diary, writes through
-- SECURITY DEFINER RPCs. Photos live in the private `diary-media` bucket at couple_id/entry_id/media_id.

-- ---------------------------------------------------------------------------
-- Tables
-- ---------------------------------------------------------------------------
create type public.diary_status as enum ('published', 'deleted');

create table public.diary_entries (
  id          uuid primary key,               -- client-generated so publish retries reuse it
  couple_id   uuid not null references public.couples (id),
  author_id   uuid not null references auth.users (id),
  title       text check (title is null or (char_length(title) between 1 and 120 and title = btrim(title))),
  content     text not null default '' check (char_length(content) <= 5000),
  memory_date date not null,
  status      public.diary_status not null default 'published',
  version     integer not null default 1,
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now(),
  deleted_at  timestamptz,
  constraint diary_entries_deleted_matches_status check ((status = 'deleted') = (deleted_at is not null))
);
-- Timeline order from spec §5 (DIA-03): memory_date, created_at, id descending.
create index diary_entries_timeline
  on public.diary_entries (couple_id, memory_date desc, created_at desc, id desc)
  where deleted_at is null;

create table public.diary_media (
  id          uuid primary key,
  entry_id    uuid not null references public.diary_entries (id),
  object_path text not null unique,
  sort_order  smallint not null check (sort_order between 0 and 8),
  width       integer not null check (width between 1 and 1600),
  height      integer not null check (height between 1 and 1600),
  byte_size   integer not null check (byte_size between 1 and 2097152),
  mime_type   text not null check (mime_type in ('image/jpeg', 'image/png')),
  unique (entry_id, sort_order)
);

-- Upload slots handed out by prepare_diary_media; consumed by publish/update, expire after 24 h.
create table private.pending_media (
  id          uuid primary key,
  entry_id    uuid not null,
  couple_id   uuid not null references public.couples (id),
  author_id   uuid not null references auth.users (id) on delete cascade,
  object_path text not null unique,
  width       integer not null check (width between 1 and 1600),
  height      integer not null check (height between 1 and 1600),
  byte_size   integer not null check (byte_size between 1 and 2097152),
  mime_type   text not null check (mime_type in ('image/jpeg', 'image/png')),
  created_at  timestamptz not null default now(),
  expires_at  timestamptz not null
);
create index pending_media_by_entry on private.pending_media (entry_id, author_id);

-- Storage objects that should be removed. The requesting member may delete them through the
-- Storage API (policy below); an operator job can drain the rest. No DB/Storage atomicity is claimed.
create table private.media_cleanup (
  object_path  text primary key,
  requested_by uuid not null references auth.users (id) on delete cascade,
  reason       text not null check (reason in ('entry_deleted', 'media_removed', 'pending_expired')),
  queued_at    timestamptz not null default now()
);

alter table public.diary_entries enable row level security;
alter table public.diary_media enable row level security;
revoke all on public.diary_entries, public.diary_media from anon, authenticated;

-- ---------------------------------------------------------------------------
-- Private bucket: 2 MB hard cap, JPEG/PNG only (spec §8)
-- ---------------------------------------------------------------------------
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('diary-media', 'diary-media', false, 2097152, array['image/jpeg', 'image/png'])
on conflict (id) do update
  set public = false,
      file_size_limit = excluded.file_size_limit,
      allowed_mime_types = excluded.allowed_mime_types;

-- ---------------------------------------------------------------------------
-- Storage policy helpers (SECURITY DEFINER: they read private tables)
-- ---------------------------------------------------------------------------
create function private.can_upload_media(p_bucket text, p_name text)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select p_bucket = 'diary-media' and exists (
    select 1 from private.pending_media pm
    where pm.object_path = p_name
      and pm.author_id = auth.uid()
      and pm.expires_at > now()
      and pm.couple_id = private.my_couple_id()
  );
$$;

create function private.can_read_media(p_bucket text, p_name text)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select p_bucket = 'diary-media' and (
    exists (
      select 1
      from public.diary_media dm
      join public.diary_entries e on e.id = dm.entry_id
      join public.couples c on c.id = e.couple_id
      where dm.object_path = p_name
        and e.deleted_at is null
        and c.status = 'active'
        and e.couple_id = private.my_couple_id()
    )
    or exists (
      select 1 from private.pending_media pm
      where pm.object_path = p_name and pm.author_id = auth.uid() and pm.couple_id = private.my_couple_id()
    )
    -- Storage selects rows before deleting them: a queued object stays visible to whoever must remove it.
    or exists (
      select 1 from private.media_cleanup mc where mc.object_path = p_name and mc.requested_by = auth.uid()
    )
  );
$$;

create function private.can_delete_media(p_bucket text, p_name text)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select p_bucket = 'diary-media' and (
    exists (select 1 from private.media_cleanup mc where mc.object_path = p_name and mc.requested_by = auth.uid())
    or exists (select 1 from private.pending_media pm where pm.object_path = p_name and pm.author_id = auth.uid())
  );
$$;

-- No UPDATE policy: an uploaded object can never be overwritten.
create policy diary_media_insert on storage.objects
  for insert to authenticated with check (private.can_upload_media(bucket_id, name));
create policy diary_media_select on storage.objects
  for select to authenticated using (private.can_read_media(bucket_id, name));
create policy diary_media_delete on storage.objects
  for delete to authenticated using (private.can_delete_media(bucket_id, name));

-- ---------------------------------------------------------------------------
-- Diary helpers
-- ---------------------------------------------------------------------------
create function private.require_active_couple()
returns public.couples
language plpgsql
stable
set search_path = ''
as $$
declare
  v_couple public.couples;
begin
  select c.* into v_couple from public.couples c where c.id = private.my_couple_id();
  if v_couple.id is null or v_couple.status <> 'active' then
    perform private.fail('FORBIDDEN');
  end if;
  return v_couple;
end;
$$;

create function private.diary_entry_json(p_entry_id uuid)
returns jsonb
language sql
stable
set search_path = ''
as $$
  select jsonb_build_object(
    'id', e.id,
    'author_id', e.author_id,
    'title', e.title,
    'content', e.content,
    'memory_date', e.memory_date,
    'version', e.version,
    'created_at', e.created_at,
    'updated_at', e.updated_at,
    'media', coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', m.id, 'path', m.object_path, 'sort_order', m.sort_order, 'width', m.width,
        'height', m.height, 'byte_size', m.byte_size, 'mime_type', m.mime_type) order by m.sort_order)
      from public.diary_media m where m.entry_id = e.id), '[]'::jsonb)
  )
  from public.diary_entries e
  where e.id = p_entry_id;
$$;

create function private.validate_diary(
  p_title text, p_content text, p_memory_date date, p_media_count integer, p_couple public.couples
)
returns void
language plpgsql
stable
set search_path = ''
as $$
begin
  if p_title is not null and char_length(p_title) > 120 then
    perform private.fail('INVALID_INPUT', 'TITLE_LENGTH');
  end if;
  if char_length(p_content) > 5000 then
    perform private.fail('INVALID_INPUT', 'CONTENT_LENGTH');
  end if;
  if p_media_count > 9 then
    perform private.fail('INVALID_INPUT', 'TOO_MANY_MEDIA');
  end if;
  if p_content = '' and p_media_count = 0 then
    perform private.fail('INVALID_INPUT', 'EMPTY_ENTRY');
  end if;
  if p_memory_date is null or p_memory_date < date '1900-01-01' then
    perform private.fail('INVALID_INPUT', 'DATE');
  end if;
  if p_memory_date > (now() at time zone coalesce(p_couple.timezone, 'UTC'))::date then
    perform private.fail('INVALID_INPUT', 'FUTURE_DATE');
  end if;
end;
$$;

-- Replaces the entry's media with p_media_ids (in order). Each id is either already attached to the
-- entry or an unexpired upload slot of the caller whose object exists in Storage. Removed media are
-- queued for cleanup; returns their paths.
create function private.attach_media(p_entry_id uuid, p_uid uuid, p_couple_id uuid, p_media_ids uuid[])
returns text[]
language plpgsql
set search_path = ''
as $$
declare
  v_ids uuid[] := coalesce(p_media_ids, '{}');
  v_id uuid;
  v_pos integer := 0;
  v_existing public.diary_media;
  v_pending private.pending_media;
  v_object storage.objects;
  v_removed text[];
begin
  if (select count(distinct x) from unnest(v_ids) x) <> cardinality(v_ids)
     or array_position(v_ids, null) is not null then
    perform private.fail('INVALID_INPUT', 'MEDIA_INVALID');
  end if;

  create temporary table if not exists pg_temp.next_media (like public.diary_media) on commit drop;
  delete from pg_temp.next_media where true;  -- PostgREST loads pg_safeupdate

  foreach v_id in array v_ids loop
    select * into v_existing from public.diary_media where id = v_id and entry_id = p_entry_id;
    if found then
      insert into pg_temp.next_media
      values (v_existing.id, p_entry_id, v_existing.object_path, v_pos, v_existing.width,
              v_existing.height, v_existing.byte_size, v_existing.mime_type);
    else
      select * into v_pending from private.pending_media
      where id = v_id and entry_id = p_entry_id and author_id = p_uid and couple_id = p_couple_id;
      if not found then
        perform private.fail('INVALID_INPUT', 'MEDIA_INVALID');
      end if;
      if v_pending.expires_at <= now() then
        perform private.fail('INVALID_INPUT', 'MEDIA_EXPIRED');
      end if;
      select * into v_object from storage.objects
      where bucket_id = 'diary-media' and name = v_pending.object_path;
      if not found then
        perform private.fail('INVALID_INPUT', 'MEDIA_MISSING');
      end if;
      if coalesce((v_object.metadata ->> 'size')::bigint, 0) > 2097152
         or coalesce(v_object.metadata ->> 'mimetype', '') <> v_pending.mime_type then
        perform private.fail('INVALID_INPUT', 'MEDIA_TYPE');
      end if;
      insert into pg_temp.next_media
      values (v_pending.id, p_entry_id, v_pending.object_path, v_pos, v_pending.width,
              v_pending.height, (v_object.metadata ->> 'size')::integer, v_pending.mime_type);
    end if;
    v_pos := v_pos + 1;
  end loop;

  select coalesce(array_agg(m.object_path), '{}') into v_removed
  from public.diary_media m
  where m.entry_id = p_entry_id and m.id <> all (v_ids);

  insert into private.media_cleanup (object_path, requested_by, reason)
  select unnest(v_removed), p_uid, 'media_removed'
  on conflict (object_path) do nothing;

  delete from public.diary_media where entry_id = p_entry_id;
  insert into public.diary_media select * from pg_temp.next_media;
  delete from private.pending_media where id = any (v_ids);
  return v_removed;
end;
$$;

-- ---------------------------------------------------------------------------
-- RPC: list_diary (DIA-03) — cursor "memory_date|created_at|id", newest first
-- ---------------------------------------------------------------------------
create function public.list_diary(p_cursor text default null, p_limit integer default 20)
returns jsonb
language plpgsql
stable
security definer
set search_path = ''
as $$
declare
  v_couple public.couples;
  v_date date;
  v_created timestamptz;
  v_id uuid;
  v_rows jsonb;
  v_count integer;
  v_last record;
begin
  perform private.require_uid();
  v_couple := private.require_active_couple();
  if p_limit is null or p_limit not between 1 and 30 then
    perform private.fail('INVALID_INPUT', 'LIMIT');
  end if;
  if p_cursor is not null then
    begin
      v_date := split_part(p_cursor, '|', 1)::date;
      v_created := split_part(p_cursor, '|', 2)::timestamptz;
      v_id := split_part(p_cursor, '|', 3)::uuid;
    exception when others then
      perform private.fail('INVALID_INPUT', 'CURSOR');
    end;
  end if;

  with page as (
    select e.id, e.memory_date, e.created_at
    from public.diary_entries e
    where e.couple_id = v_couple.id
      and e.deleted_at is null
      and (p_cursor is null or (e.memory_date, e.created_at, e.id) < (v_date, v_created, v_id))
    order by e.memory_date desc, e.created_at desc, e.id desc
    limit p_limit + 1
  ), numbered as (
    select page.*, row_number() over (order by memory_date desc, created_at desc, id desc) as n from page
  )
  select coalesce(jsonb_agg(private.diary_entry_json(id) order by n) filter (where n <= p_limit), '[]'),
         count(*)
  into v_rows, v_count
  from numbered;

  if v_count > p_limit then
    select e.memory_date, e.created_at, e.id into v_last
    from public.diary_entries e
    where e.id = (v_rows -> (p_limit - 1) ->> 'id')::uuid;
    return jsonb_build_object('entries', v_rows, 'next_cursor',
      v_last.memory_date::text || '|' ||
      to_char(v_last.created_at at time zone 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS.US"Z"') || '|' || v_last.id::text);
  end if;
  return jsonb_build_object('entries', v_rows, 'next_cursor', null);
end;
$$;

-- ---------------------------------------------------------------------------
-- RPC: prepare_diary_media — authorised private upload paths for a (new or own) entry
-- p_files: [{"mime_type": "image/jpeg", "byte_size": 123, "width": 1600, "height": 1200}, ...]
-- ---------------------------------------------------------------------------
create function public.prepare_diary_media(p_entry_id uuid, p_files jsonb, p_operation_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid uuid := private.require_uid();
  v_payload jsonb := jsonb_build_object('entry_id', p_entry_id, 'files', p_files);
  v_existing jsonb;
  v_couple public.couples;
  v_entry public.diary_entries;
  v_file jsonb;
  v_media_id uuid;
  v_path text;
  v_result jsonb := '[]'::jsonb;
  v_attached integer := 0;
begin
  v_existing := private.receipt_begin('prepare_diary_media', p_operation_id, v_payload);
  if v_existing is not null then
    return v_existing;
  end if;
  v_couple := private.require_active_couple();

  if p_entry_id is null then
    perform private.fail('INVALID_INPUT', 'ENTRY_ID');
  end if;
  select * into v_entry from public.diary_entries where id = p_entry_id;
  if found then
    if v_entry.couple_id <> v_couple.id or v_entry.author_id <> v_uid then
      perform private.fail('FORBIDDEN');
    end if;
    if v_entry.deleted_at is not null then
      perform private.fail('CONFLICT', 'DELETED');
    end if;
    select count(*) into v_attached from public.diary_media where entry_id = p_entry_id;
  elsif exists (select 1 from private.pending_media where entry_id = p_entry_id and author_id <> v_uid) then
    perform private.fail('FORBIDDEN');
  end if;

  if jsonb_typeof(p_files) is distinct from 'array'
     or jsonb_array_length(p_files) not between 1 and 9 then
    perform private.fail('INVALID_INPUT', 'TOO_MANY_MEDIA');
  end if;
  if v_attached + jsonb_array_length(p_files) > 9 then
    perform private.fail('INVALID_INPUT', 'TOO_MANY_MEDIA');
  end if;

  -- Lazy cleanup: the caller's expired slots become deletable objects.
  with expired as (
    delete from private.pending_media
    where author_id = v_uid and expires_at <= now()
    returning object_path
  )
  insert into private.media_cleanup (object_path, requested_by, reason)
  select object_path, v_uid, 'pending_expired' from expired
  on conflict (object_path) do nothing;

  -- Abuse guard: bounded number of live slots per user.
  if (select count(*) from private.pending_media where author_id = v_uid) + jsonb_array_length(p_files) > 45 then
    perform private.fail('RATE_LIMITED');
  end if;

  for v_file in select * from jsonb_array_elements(p_files) loop
    if coalesce(v_file ->> 'mime_type', '') not in ('image/jpeg', 'image/png') then
      perform private.fail('INVALID_INPUT', 'MEDIA_TYPE');
    end if;
    begin
      if (v_file ->> 'byte_size')::integer not between 1 and 2097152 then
        perform private.fail('INVALID_INPUT', 'MEDIA_SIZE');
      end if;
      if (v_file ->> 'width')::integer not between 1 and 1600
         or (v_file ->> 'height')::integer not between 1 and 1600 then
        perform private.fail('INVALID_INPUT', 'MEDIA_DIMENSIONS');
      end if;
    exception when invalid_text_representation or numeric_value_out_of_range then
      perform private.fail('INVALID_INPUT', 'MEDIA_INVALID');
    end;

    v_media_id := gen_random_uuid();
    v_path := v_couple.id::text || '/' || p_entry_id::text || '/' || v_media_id::text;
    insert into private.pending_media
      (id, entry_id, couple_id, author_id, object_path, width, height, byte_size, mime_type, expires_at)
    values (v_media_id, p_entry_id, v_couple.id, v_uid, v_path, (v_file ->> 'width')::integer,
            (v_file ->> 'height')::integer, (v_file ->> 'byte_size')::integer, v_file ->> 'mime_type',
            now() + interval '24 hours');
    v_result := v_result || jsonb_build_array(jsonb_build_object('id', v_media_id, 'path', v_path));
  end loop;

  return private.receipt_commit('prepare_diary_media', p_operation_id, v_payload,
    jsonb_build_object('entry_id', p_entry_id, 'media', v_result));
end;
$$;

-- ---------------------------------------------------------------------------
-- RPC: publish_diary (DIA-01) — server derives author and couple
-- ---------------------------------------------------------------------------
create function public.publish_diary(
  p_entry_id uuid, p_title text, p_content text, p_memory_date date, p_media_ids uuid[], p_operation_id uuid
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid uuid := private.require_uid();
  v_title text := nullif(btrim(coalesce(p_title, '')), '');
  v_content text := btrim(coalesce(p_content, ''));
  v_payload jsonb := jsonb_build_object('entry_id', p_entry_id, 'title', p_title, 'content', p_content,
                                        'memory_date', p_memory_date, 'media_ids', p_media_ids);
  v_existing jsonb;
  v_couple public.couples;
begin
  v_existing := private.receipt_begin('publish_diary', p_operation_id, v_payload);
  if v_existing is not null then
    return v_existing;
  end if;
  v_couple := private.require_active_couple();

  if p_entry_id is null then
    perform private.fail('INVALID_INPUT', 'ENTRY_ID');
  end if;
  if exists (select 1 from public.diary_entries where id = p_entry_id) then
    perform private.fail('CONFLICT', 'ALREADY_EXISTS');
  end if;
  perform private.validate_diary(v_title, v_content, p_memory_date,
                                 cardinality(coalesce(p_media_ids, '{}')), v_couple);

  insert into public.diary_entries (id, couple_id, author_id, title, content, memory_date)
  values (p_entry_id, v_couple.id, v_uid, v_title, v_content, p_memory_date);
  perform private.attach_media(p_entry_id, v_uid, v_couple.id, p_media_ids);

  return private.receipt_commit('publish_diary', p_operation_id, v_payload,
    jsonb_build_object('entry', private.diary_entry_json(p_entry_id)));
end;
$$;

-- ---------------------------------------------------------------------------
-- RPC: update_diary (DIA-02) — author only, optimistic version
-- ---------------------------------------------------------------------------
create function private.lock_own_entry(p_entry_id uuid, p_uid uuid, p_couple_id uuid, p_expected_version integer)
returns public.diary_entries
language plpgsql
set search_path = ''
as $$
declare
  v_entry public.diary_entries;
begin
  select * into v_entry from public.diary_entries where id = p_entry_id for update;
  if not found or v_entry.couple_id <> p_couple_id then
    perform private.fail('FORBIDDEN');
  end if;
  if v_entry.author_id <> p_uid then
    perform private.fail('FORBIDDEN', 'NOT_AUTHOR');
  end if;
  if v_entry.deleted_at is not null then
    perform private.fail('CONFLICT', 'DELETED');
  end if;
  if p_expected_version is null or v_entry.version <> p_expected_version then
    perform private.fail('CONFLICT', 'VERSION');
  end if;
  return v_entry;
end;
$$;

create function public.update_diary(
  p_entry_id uuid, p_title text, p_content text, p_memory_date date, p_media_ids uuid[],
  p_expected_version integer, p_operation_id uuid
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid uuid := private.require_uid();
  v_title text := nullif(btrim(coalesce(p_title, '')), '');
  v_content text := btrim(coalesce(p_content, ''));
  v_payload jsonb := jsonb_build_object('entry_id', p_entry_id, 'title', p_title, 'content', p_content,
                                        'memory_date', p_memory_date, 'media_ids', p_media_ids,
                                        'expected_version', p_expected_version);
  v_existing jsonb;
  v_couple public.couples;
  v_removed text[];
begin
  v_existing := private.receipt_begin('update_diary', p_operation_id, v_payload);
  if v_existing is not null then
    return v_existing;
  end if;
  v_couple := private.require_active_couple();
  perform private.lock_own_entry(p_entry_id, v_uid, v_couple.id, p_expected_version);
  perform private.validate_diary(v_title, v_content, p_memory_date,
                                 cardinality(coalesce(p_media_ids, '{}')), v_couple);

  update public.diary_entries
  set title = v_title, content = v_content, memory_date = p_memory_date,
      version = version + 1, updated_at = now()
  where id = p_entry_id;
  v_removed := private.attach_media(p_entry_id, v_uid, v_couple.id, p_media_ids);

  return private.receipt_commit('update_diary', p_operation_id, v_payload,
    jsonb_build_object('entry', private.diary_entry_json(p_entry_id), 'cleanup_paths', to_jsonb(v_removed)));
end;
$$;

-- ---------------------------------------------------------------------------
-- RPC: delete_diary (DIA-02) — tombstone (content wiped), media queued for cleanup
-- ---------------------------------------------------------------------------
create function public.delete_diary(p_entry_id uuid, p_expected_version integer, p_operation_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid uuid := private.require_uid();
  v_payload jsonb := jsonb_build_object('entry_id', p_entry_id, 'expected_version', p_expected_version);
  v_existing jsonb;
  v_couple public.couples;
  v_paths text[];
begin
  v_existing := private.receipt_begin('delete_diary', p_operation_id, v_payload);
  if v_existing is not null then
    return v_existing;
  end if;
  v_couple := private.require_active_couple();
  perform private.lock_own_entry(p_entry_id, v_uid, v_couple.id, p_expected_version);

  select coalesce(array_agg(object_path), '{}') into v_paths
  from (
    select object_path from public.diary_media where entry_id = p_entry_id
    union all
    select object_path from private.pending_media where entry_id = p_entry_id and author_id = v_uid
  ) p;
  insert into private.media_cleanup (object_path, requested_by, reason)
  select unnest(v_paths), v_uid, 'entry_deleted'
  on conflict (object_path) do nothing;
  delete from public.diary_media where entry_id = p_entry_id;
  delete from private.pending_media where entry_id = p_entry_id and author_id = v_uid;

  update public.diary_entries
  set status = 'deleted', deleted_at = now(), title = null, content = '',
      version = version + 1, updated_at = now()
  where id = p_entry_id;

  return private.receipt_commit('delete_diary', p_operation_id, v_payload,
    jsonb_build_object('entry_id', p_entry_id, 'deleted', true, 'cleanup_paths', to_jsonb(v_paths)));
end;
$$;

-- ---------------------------------------------------------------------------
-- Grants (same lock-down as Stage 2)
-- ---------------------------------------------------------------------------
revoke execute on all functions in schema private from public, anon, authenticated;
revoke all on all tables in schema private from public, anon, authenticated;
grant execute on function
  private.my_couple_id(),
  private.can_upload_media(text, text),
  private.can_read_media(text, text),
  private.can_delete_media(text, text)
to authenticated;

revoke execute on function
  public.list_diary(text, integer),
  public.prepare_diary_media(uuid, jsonb, uuid),
  public.publish_diary(uuid, text, text, date, uuid[], uuid),
  public.update_diary(uuid, text, text, date, uuid[], integer, uuid),
  public.delete_diary(uuid, integer, uuid)
from public, anon;

grant execute on function
  public.list_diary(text, integer),
  public.prepare_diary_media(uuid, jsonb, uuid),
  public.publish_diary(uuid, text, text, date, uuid[], uuid),
  public.update_diary(uuid, text, text, date, uuid[], integer, uuid),
  public.delete_diary(uuid, integer, uuid)
to authenticated;
