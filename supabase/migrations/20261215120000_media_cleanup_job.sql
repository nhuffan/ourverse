-- Media cleanup job (release checklist "operator job for private.media_cleanup").
--
-- Storage objects of deleted entries, removed photos, deleted accounts and abandoned uploads are
-- queued in private.media_cleanup, but nothing removed them: Storage refuses SQL deletes, so the
-- objects must go through the Storage API. The `media-cleanup` Edge Function (service role, run on a
-- schedule) claims a batch here, removes the objects, then marks the batch done. Both RPCs are for
-- service_role only; clients cannot call them.

-- Returns up to p_limit queued paths that are safe to remove. Also queues upload slots that expired
-- without being published, so abandoned uploads do not live forever. A path is never returned while a
-- published photo or an upload slot still points at it, and a fresh queue entry waits 10 minutes so the
-- requesting device can remove its own object first.
create function public.media_cleanup_claim(p_limit integer default 100)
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

  return query
  select mc.object_path
  from private.media_cleanup mc
  where mc.queued_at <= now() - interval '10 minutes'
    and not exists (select 1 from public.diary_media dm where dm.object_path = mc.object_path)
    and not exists (select 1 from private.pending_media pm where pm.object_path = mc.object_path)
  order by mc.queued_at, mc.object_path
  limit least(greatest(coalesce(p_limit, 100), 1), 1000);
end;
$$;

-- Removes queue rows for objects the Storage API removed (or that were already gone).
create function public.media_cleanup_done(p_paths text[])
returns integer
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_count integer;
begin
  delete from private.media_cleanup where object_path = any (coalesce(p_paths, '{}'));
  get diagnostics v_count = row_count;
  return v_count;
end;
$$;

revoke execute on function public.media_cleanup_claim(integer), public.media_cleanup_done(text[])
  from public, anon, authenticated;
grant execute on function public.media_cleanup_claim(integer), public.media_cleanup_done(text[])
  to service_role;
