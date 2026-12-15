-- Media cleanup job RPCs: service_role only, expired upload slots are queued, referenced or fresh
-- paths are never handed out, and done removes exactly the given rows.
begin;
select no_plan();

-- ---------------------------------------------------------------- fixtures (as postgres)
insert into auth.users (id, email, aud, role) values
  ('aaaaaaaa-6000-4000-8000-00000000000a', 'ca@test.local', 'authenticated', 'authenticated');
insert into public.profiles (id, display_name) values ('aaaaaaaa-6000-4000-8000-00000000000a', 'A');
insert into public.couples (id, status, started_on, timezone, created_by) values
  ('bbbbbbbb-6000-4000-8000-0000000000ab', 'active', '2026-01-01', 'UTC', 'aaaaaaaa-6000-4000-8000-00000000000a');
insert into public.couple_members (couple_id, user_id) values
  ('bbbbbbbb-6000-4000-8000-0000000000ab', 'aaaaaaaa-6000-4000-8000-00000000000a');
insert into public.diary_entries (id, couple_id, author_id, content, memory_date) values
  ('cccccccc-6000-4000-8000-000000000001', 'bbbbbbbb-6000-4000-8000-0000000000ab', 'aaaaaaaa-6000-4000-8000-00000000000a', 'one', '2026-02-01');

-- A published photo that is (wrongly) also queued: must never be handed out while referenced.
insert into public.diary_media (id, entry_id, object_path, sort_order, width, height, byte_size, mime_type) values
  ('dddddddd-6000-4000-8000-000000000001', 'cccccccc-6000-4000-8000-000000000001', 'c/e/live', 0, 10, 10, 100, 'image/jpeg');
-- Upload slots: one expired (abandoned), one still valid.
insert into private.pending_media (id, entry_id, couple_id, author_id, object_path, width, height, byte_size, mime_type, created_at, expires_at) values
  ('dddddddd-6000-4000-8000-000000000002', 'cccccccc-6000-4000-8000-000000000009', 'bbbbbbbb-6000-4000-8000-0000000000ab',
   'aaaaaaaa-6000-4000-8000-00000000000a', 'c/e/abandoned', 10, 10, 100, 'image/jpeg', now() - interval '2 days', now() - interval '1 day'),
  ('dddddddd-6000-4000-8000-000000000003', 'cccccccc-6000-4000-8000-000000000009', 'bbbbbbbb-6000-4000-8000-0000000000ab',
   'aaaaaaaa-6000-4000-8000-00000000000a', 'c/e/uploading', 10, 10, 100, 'image/jpeg', now(), now() + interval '1 day');
insert into private.media_cleanup (object_path, requested_by, reason, queued_at) values
  ('c/e/old-removed', 'aaaaaaaa-6000-4000-8000-00000000000a', 'media_removed', now() - interval '1 hour'),
  ('c/e/old-account', null, 'account_deleted', now() - interval '2 hours'),
  ('c/e/fresh', 'aaaaaaaa-6000-4000-8000-00000000000a', 'entry_deleted', now()),
  ('c/e/live', 'aaaaaaaa-6000-4000-8000-00000000000a', 'media_removed', now() - interval '1 hour'),
  ('c/e/uploading', 'aaaaaaaa-6000-4000-8000-00000000000a', 'media_removed', now() - interval '1 hour');

-- ---------------------------------------------------------------- privileges
-- Asserted with has_function_privilege: the local image segfaults when a role calls a function it may
-- not execute (see 010).
select is(has_function_privilege('anon', 'public.media_cleanup_claim(integer)', 'execute'), false, 'anon cannot claim');
select is(has_function_privilege('authenticated', 'public.media_cleanup_claim(integer)', 'execute'), false, 'clients cannot claim');
select is(has_function_privilege('authenticated', 'public.media_cleanup_done(text[])', 'execute'), false, 'clients cannot mark done');
select is(has_function_privilege('service_role', 'public.media_cleanup_claim(integer)', 'execute'), true, 'service_role can claim');
select is(has_function_privilege('service_role', 'public.media_cleanup_done(text[])', 'execute'), true, 'service_role can mark done');

-- ---------------------------------------------------------------- claim (as service_role)
set local role service_role;

select is(
  (select array_agg(object_path order by object_path) from public.media_cleanup_claim(100)),
  array['c/e/abandoned', 'c/e/old-account', 'c/e/old-removed'],
  'hands out old queued paths, skips fresh and still-referenced ones');

reset role;
select is((select reason from private.media_cleanup where object_path = 'c/e/abandoned'), 'pending_expired',
  'an expired upload slot is queued as pending_expired');
select is((select count(*)::int from private.pending_media where object_path = 'c/e/abandoned'), 0,
  'the expired slot is removed');
select is((select count(*)::int from private.pending_media where object_path = 'c/e/uploading'), 1,
  'a valid slot stays');
set local role service_role;

select is((select count(*)::int from public.media_cleanup_claim(1)), 1, 'the limit is respected');
select is((select count(*)::int from public.media_cleanup_claim(0)), 1, 'a limit below 1 still claims one');

-- ---------------------------------------------------------------- done
select is(public.media_cleanup_done(array['c/e/old-removed', 'c/e/old-account', 'c/e/not-queued']), 2,
  'done removes exactly the queued rows it is given');
select is(public.media_cleanup_done(null), 0, 'done with no paths is a no-op');

reset role;
select is(
  (select array_agg(object_path order by object_path) from private.media_cleanup),
  array['c/e/abandoned', 'c/e/fresh', 'c/e/live', 'c/e/uploading'],
  'other queue rows are untouched');

select * from finish();
rollback;
