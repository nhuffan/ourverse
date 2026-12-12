-- P1 · Diary reactions (spec §4: diary_reactions(entry_id, user_id, created_at)).
-- A reaction is a single "heart" a partner leaves on the other person's entry (D-012). Clients never
-- touch the table: they toggle through set_diary_reaction and read `reacted_by` from list_diary.

create table public.diary_reactions (
  entry_id   uuid not null references public.diary_entries (id) on delete cascade,
  user_id    uuid not null references auth.users (id) on delete cascade,
  created_at timestamptz not null default now(),
  primary key (entry_id, user_id)
);
create index diary_reactions_user on public.diary_reactions (user_id);

alter table public.diary_reactions enable row level security;
-- No policies: RPC-only access, like the other diary tables.
revoke all on public.diary_reactions from public, anon, authenticated;

-- ---------------------------------------------------------------------------
-- Entry JSON now carries who reacted (user ids only; no extra personal data).
-- ---------------------------------------------------------------------------
create or replace function private.diary_entry_json(p_entry_id uuid)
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
      from public.diary_media m where m.entry_id = e.id), '[]'::jsonb),
    'reacted_by', coalesce((
      select jsonb_agg(r.user_id order by r.created_at, r.user_id)
      from public.diary_reactions r where r.entry_id = e.id), '[]'::jsonb)
  )
  from public.diary_entries e
  where e.id = p_entry_id;
$$;

-- ---------------------------------------------------------------------------
-- RPC: set_diary_reaction — idempotent toggle, so retries and double taps are safe.
-- ---------------------------------------------------------------------------
create function public.set_diary_reaction(p_entry_id uuid, p_reacted boolean)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_uid uuid := private.require_uid();
  v_couple public.couples;
  v_entry public.diary_entries;
begin
  v_couple := private.require_active_couple();
  if p_entry_id is null or p_reacted is null then
    perform private.fail('INVALID_INPUT', 'REACTION');
  end if;
  -- Share-lock the entry so a concurrent delete cannot leave a reaction on a deleted entry.
  select * into v_entry from public.diary_entries where id = p_entry_id for share;
  if not found or v_entry.couple_id <> v_couple.id then
    perform private.fail('FORBIDDEN');
  end if;
  if v_entry.deleted_at is not null then
    perform private.fail('CONFLICT', 'DELETED');
  end if;
  if v_entry.author_id = v_uid then
    perform private.fail('FORBIDDEN', 'OWN_ENTRY');
  end if;

  if p_reacted then
    insert into public.diary_reactions (entry_id, user_id) values (p_entry_id, v_uid)
    on conflict (entry_id, user_id) do nothing;
  else
    delete from public.diary_reactions where entry_id = p_entry_id and user_id = v_uid;
  end if;
  return jsonb_build_object('entry_id', p_entry_id, 'reacted', p_reacted);
end;
$$;

-- ---------------------------------------------------------------------------
-- Deleting an entry (soft delete) drops its reactions with the content.
-- ---------------------------------------------------------------------------
create function private.clear_deleted_entry_reactions()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  delete from public.diary_reactions where entry_id = new.id;
  return null;
end;
$$;
create trigger diary_entries_clear_reactions after update of deleted_at on public.diary_entries
  for each row when (old.deleted_at is null and new.deleted_at is not null)
  execute function private.clear_deleted_entry_reactions();

-- ---------------------------------------------------------------------------
-- Realtime: the partner's timeline refreshes when a heart is added or removed (no content sent).
-- ---------------------------------------------------------------------------
create function private.signal_reaction()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  perform private.signal(
    (select e.couple_id from public.diary_entries e where e.id = coalesce(new.entry_id, old.entry_id)),
    'diary');
  return null;
end;
$$;
create trigger diary_reactions_signal after insert or delete on public.diary_reactions
  for each row execute function private.signal_reaction();

-- ---------------------------------------------------------------------------
-- Grants
-- ---------------------------------------------------------------------------
revoke execute on function private.clear_deleted_entry_reactions(), private.signal_reaction()
  from public, anon, authenticated;
revoke execute on function public.set_diary_reaction(uuid, boolean) from public, anon;
grant execute on function public.set_diary_reaction(uuid, boolean) to authenticated;
