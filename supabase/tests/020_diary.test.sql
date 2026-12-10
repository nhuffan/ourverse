-- Stage 4 diary + private media tests (spec §10): A/B same couple, C outsider, anonymous,
-- direct table access vs RPC, storage path access, validation, versions, idempotency, pagination, delete.
begin;
select no_plan();
-- PostgREST sessions load pg_safeupdate (DELETE/UPDATE need a WHERE); pgTAP can't load it, so check sources.
select is_empty($$
  select n.nspname || '.' || p.proname from pg_proc p join pg_namespace n on n.oid = p.pronamespace
  where n.nspname in ('public', 'private')
    and p.prosrc ~* 'delete\s+from\s+[a-z_."]+\s*;'
$$, 'no function runs an unguarded DELETE (pg_safeupdate)');

-- ---------------------------------------------------------------- fixtures (as postgres)
insert into auth.users (id, email, aud, role) values
  ('bbbbbbbb-0000-4000-8000-00000000000a', 'da@test.local', 'authenticated', 'authenticated'),
  ('bbbbbbbb-0000-4000-8000-00000000000b', 'db@test.local', 'authenticated', 'authenticated'),
  ('bbbbbbbb-0000-4000-8000-00000000000c', 'dc@test.local', 'authenticated', 'authenticated'),
  ('bbbbbbbb-0000-4000-8000-00000000000d', 'dd@test.local', 'authenticated', 'authenticated');
insert into public.profiles (id, display_name) values
  ('bbbbbbbb-0000-4000-8000-00000000000a', 'A'), ('bbbbbbbb-0000-4000-8000-00000000000b', 'B'),
  ('bbbbbbbb-0000-4000-8000-00000000000c', 'C'), ('bbbbbbbb-0000-4000-8000-00000000000d', 'D');
insert into public.couples (id, status, started_on, timezone, created_by) values
  ('cccccccc-0000-4000-8000-0000000000ab', 'active', '2026-01-01', 'Asia/Ho_Chi_Minh', 'bbbbbbbb-0000-4000-8000-00000000000a'),
  ('cccccccc-0000-4000-8000-0000000000cd', 'active', '2026-01-01', 'UTC', 'bbbbbbbb-0000-4000-8000-00000000000c');
insert into public.couple_members (couple_id, user_id) values
  ('cccccccc-0000-4000-8000-0000000000ab', 'bbbbbbbb-0000-4000-8000-00000000000a'),
  ('cccccccc-0000-4000-8000-0000000000ab', 'bbbbbbbb-0000-4000-8000-00000000000b'),
  ('cccccccc-0000-4000-8000-0000000000cd', 'bbbbbbbb-0000-4000-8000-00000000000c'),
  ('cccccccc-0000-4000-8000-0000000000cd', 'bbbbbbbb-0000-4000-8000-00000000000d');

create function pg_temp.login(p_uid uuid) returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', p_uid, 'role', 'authenticated')::text, true);
  select set_config('role', 'authenticated', true);
$$;
-- Returns "CODE:DETAIL" of the raised error (or 'OK').
create function pg_temp.err(p_sql text) returns text language plpgsql as $$
declare v_msg text; v_detail text;
begin
  execute p_sql;
  return 'OK';
exception when others then
  get stacked diagnostics v_msg = message_text, v_detail = pg_exception_detail;
  return v_msg || coalesce(':' || nullif(v_detail, ''), '');
end;
$$;
grant execute on all functions in schema pg_temp to authenticated;
-- Simulates a Storage API upload (an INSERT into storage.objects under the caller's RLS).
create function pg_temp.upload(p_path text, p_size integer default 1000, p_mime text default 'image/jpeg')
returns void language sql as $$
  insert into storage.objects (bucket_id, name, owner, metadata)
  values ('diary-media', p_path, auth.uid(), jsonb_build_object('size', p_size, 'mimetype', p_mime));
$$;

-- ---------------------------------------------------------------- privileges
select is(
  (select count(*)::int from pg_proc p join pg_namespace n on n.oid = p.pronamespace
   where n.nspname = 'public'
     and p.proname in ('list_diary', 'prepare_diary_media', 'publish_diary', 'update_diary', 'delete_diary')
     and has_function_privilege('anon', p.oid, 'execute')),
  0, 'anon cannot execute any diary RPC');
select is(
  (select count(*)::int from pg_proc p join pg_namespace n on n.oid = p.pronamespace
   where n.nspname = 'public'
     and p.proname in ('list_diary', 'prepare_diary_media', 'publish_diary', 'update_diary', 'delete_diary')
     and has_function_privilege('authenticated', p.oid, 'execute')),
  5, 'authenticated can execute the 5 diary RPCs');
select is((select public from storage.buckets where id = 'diary-media'), false, 'diary-media bucket is private');
select is((select file_size_limit from storage.buckets where id = 'diary-media'), 2097152::bigint, '2 MB hard cap');

set local role anon;
set local request.jwt.claims = '{"role":"anon"}';
select throws_ok('select count(*) from public.diary_entries', '42501', null, 'anon cannot read diary entries');
reset role;

select pg_temp.login('bbbbbbbb-0000-4000-8000-00000000000a');
select throws_ok('select count(*) from public.diary_entries', '42501', null, 'members cannot read the table directly');
select throws_ok('select count(*) from public.diary_media', '42501', null, 'members cannot read media rows directly');
select throws_ok($$insert into public.diary_entries (id, couple_id, author_id, memory_date)
  values (gen_random_uuid(), 'cccccccc-0000-4000-8000-0000000000ab', 'bbbbbbbb-0000-4000-8000-00000000000a', '2026-02-01')$$,
  '42501', null, 'no direct inserts');

-- ---------------------------------------------------------------- A: prepare + upload
select is(pg_temp.err($$select public.prepare_diary_media('eeeeeeee-0000-4000-8000-000000000001',
  '[{"mime_type":"image/gif","byte_size":10,"width":10,"height":10}]', gen_random_uuid())$$),
  'INVALID_INPUT:MEDIA_TYPE', 'gif rejected');
select is(pg_temp.err($$select public.prepare_diary_media('eeeeeeee-0000-4000-8000-000000000001',
  '[{"mime_type":"image/jpeg","byte_size":10,"width":1601,"height":10}]', gen_random_uuid())$$),
  'INVALID_INPUT:MEDIA_DIMENSIONS', 'longest edge above 1600 rejected');
select is(pg_temp.err($$select public.prepare_diary_media('eeeeeeee-0000-4000-8000-000000000001',
  '[{"mime_type":"image/jpeg","byte_size":2097153,"width":10,"height":10}]', gen_random_uuid())$$),
  'INVALID_INPUT:MEDIA_SIZE', 'above 2 MB rejected');
select is(pg_temp.err($$select public.prepare_diary_media('eeeeeeee-0000-4000-8000-000000000001',
  (select jsonb_agg('{"mime_type":"image/jpeg","byte_size":10,"width":10,"height":10}'::jsonb) from generate_series(1, 10)),
  gen_random_uuid())$$), 'INVALID_INPUT:TOO_MANY_MEDIA', 'ten photos rejected');

select set_config('test.prep', public.prepare_diary_media('eeeeeeee-0000-4000-8000-000000000001',
  '[{"mime_type":"image/jpeg","byte_size":900,"width":1600,"height":1200},
    {"mime_type":"image/png","byte_size":800,"width":800,"height":800}]',
  'a1000000-0000-4000-8000-000000000001')::text, true);
select set_config('test.m1', current_setting('test.prep')::jsonb -> 'media' -> 0 ->> 'id', true);
select set_config('test.m2', current_setting('test.prep')::jsonb -> 'media' -> 1 ->> 'id', true);
select set_config('test.p1', current_setting('test.prep')::jsonb -> 'media' -> 0 ->> 'path', true);
select set_config('test.p2', current_setting('test.prep')::jsonb -> 'media' -> 1 ->> 'path', true);
select matches(current_setting('test.p1'),
  '^cccccccc-0000-4000-8000-0000000000ab/eeeeeeee-0000-4000-8000-000000000001/[0-9a-f-]{36}$',
  'upload path is couple_id/entry_id/media_id');
select is(public.prepare_diary_media('eeeeeeee-0000-4000-8000-000000000001',
  '[{"mime_type":"image/jpeg","byte_size":900,"width":1600,"height":1200},
    {"mime_type":"image/png","byte_size":800,"width":800,"height":800}]',
  'a1000000-0000-4000-8000-000000000001'), current_setting('test.prep')::jsonb, 'prepare replay returns the same slots');

select lives_ok(format('select pg_temp.upload(%L)', current_setting('test.p1')), 'A uploads to its own slot');
select throws_ok(format('select pg_temp.upload(%L)', 'cccccccc-0000-4000-8000-0000000000ab/eeeeeeee-0000-4000-8000-000000000001/x'),
  '42501', null, 'A cannot upload to an unprepared path');

select pg_temp.login('bbbbbbbb-0000-4000-8000-00000000000c');
select throws_ok(format('select pg_temp.upload(%L, 1000, %L)', current_setting('test.p2'), 'image/png'),
  '42501', null, 'outsider C cannot upload into A''s slot');
select is(pg_temp.err($$select public.prepare_diary_media('eeeeeeee-0000-4000-8000-000000000001',
  '[{"mime_type":"image/jpeg","byte_size":10,"width":10,"height":10}]', gen_random_uuid())$$),
  'FORBIDDEN', 'C cannot reserve slots on A''s entry id');

-- ---------------------------------------------------------------- A: publish
select pg_temp.login('bbbbbbbb-0000-4000-8000-00000000000a');
select is(pg_temp.err(format($$select public.publish_diary('eeeeeeee-0000-4000-8000-000000000001', 'T', 'x',
  '2026-02-01', array[%L, %L]::uuid[], gen_random_uuid())$$, current_setting('test.m1'), current_setting('test.m2'))),
  'INVALID_INPUT:MEDIA_MISSING', 'publish fails until every photo is uploaded');
select lives_ok(format('select pg_temp.upload(%L, 800, %L)', current_setting('test.p2'), 'image/png'), 'A uploads photo 2');

select is(pg_temp.err($$select public.publish_diary(gen_random_uuid(), null, '   ', '2026-02-01', '{}', gen_random_uuid())$$),
  'INVALID_INPUT:EMPTY_ENTRY', 'text or image required');
select is(pg_temp.err($$select public.publish_diary(gen_random_uuid(), null, repeat('a', 5001), '2026-02-01', '{}', gen_random_uuid())$$),
  'INVALID_INPUT:CONTENT_LENGTH', 'content above 5000 rejected');
select is(pg_temp.err($$select public.publish_diary(gen_random_uuid(), repeat('a', 121), 'x', '2026-02-01', '{}', gen_random_uuid())$$),
  'INVALID_INPUT:TITLE_LENGTH', 'title above 120 rejected');
select is(pg_temp.err($$select public.publish_diary(gen_random_uuid(), null, 'x',
  ((now() at time zone 'Asia/Ho_Chi_Minh')::date + 1), '{}', gen_random_uuid())$$),
  'INVALID_INPUT:FUTURE_DATE', 'future memory date rejected (couple timezone)');
select is(pg_temp.err($$select public.publish_diary(gen_random_uuid(), null, 'x', '2026-02-01',
  array[gen_random_uuid()], gen_random_uuid())$$), 'INVALID_INPUT:MEDIA_INVALID', 'unknown media id rejected');

select set_config('test.pub', public.publish_diary('eeeeeeee-0000-4000-8000-000000000001', '  Đà Lạt  ',
  ' Chuyến đi đầu tiên ', '2026-02-01',
  array[current_setting('test.m2'), current_setting('test.m1')]::uuid[], 'a1000000-0000-4000-8000-000000000002')::text, true);
select is(current_setting('test.pub')::jsonb -> 'entry' ->> 'title', 'Đà Lạt', 'title trimmed');
select is(current_setting('test.pub')::jsonb -> 'entry' ->> 'content', 'Chuyến đi đầu tiên', 'content trimmed');
select is(current_setting('test.pub')::jsonb -> 'entry' ->> 'author_id', 'bbbbbbbb-0000-4000-8000-00000000000a', 'server derives author');
select is(current_setting('test.pub')::jsonb -> 'entry' -> 'media' -> 0 ->> 'id', current_setting('test.m2'), 'media keep the requested order');
select is(jsonb_array_length(current_setting('test.pub')::jsonb -> 'entry' -> 'media'), 2, 'two photos attached');
select is(public.publish_diary('eeeeeeee-0000-4000-8000-000000000001', '  Đà Lạt  ', ' Chuyến đi đầu tiên ', '2026-02-01',
  array[current_setting('test.m2'), current_setting('test.m1')]::uuid[], 'a1000000-0000-4000-8000-000000000002'),
  current_setting('test.pub')::jsonb, 'publish replay returns the same entry (no duplicate)');
select is(pg_temp.err($$select public.publish_diary('eeeeeeee-0000-4000-8000-000000000001', null, 'x', '2026-02-01', '{}', gen_random_uuid())$$),
  'CONFLICT:ALREADY_EXISTS', 'an entry id cannot be published twice');

-- ---------------------------------------------------------------- B sees it, C does not
select pg_temp.login('bbbbbbbb-0000-4000-8000-00000000000b');
select is(public.list_diary() -> 'entries' -> 0 ->> 'id', 'eeeeeeee-0000-4000-8000-000000000001', 'partner B sees the entry');
select is((select count(*)::int from storage.objects where name in (current_setting('test.p1'), current_setting('test.p2'))),
  2, 'B can read (sign) both photos');
select is(pg_temp.err($$select public.update_diary('eeeeeeee-0000-4000-8000-000000000001', null, 'hack', '2026-02-01', '{}', 1, gen_random_uuid())$$),
  'FORBIDDEN:NOT_AUTHOR', 'only the author can edit');
select is(pg_temp.err($$select public.delete_diary('eeeeeeee-0000-4000-8000-000000000001', 1, gen_random_uuid())$$),
  'FORBIDDEN:NOT_AUTHOR', 'only the author can delete');

select pg_temp.login('bbbbbbbb-0000-4000-8000-00000000000c');
select is(jsonb_array_length(public.list_diary() -> 'entries'), 0, 'outsider C sees nothing in its own space');
select is((select count(*)::int from storage.objects where bucket_id = 'diary-media'), 0, 'C cannot read any photo');
select is(pg_temp.err($$select public.update_diary('eeeeeeee-0000-4000-8000-000000000001', null, 'x', '2026-02-01', '{}', 1, gen_random_uuid())$$),
  'FORBIDDEN', 'C cannot edit across couples');

-- ---------------------------------------------------------------- A: edit (version + media removal)
select pg_temp.login('bbbbbbbb-0000-4000-8000-00000000000a');
select is(pg_temp.err(format($$select public.update_diary('eeeeeeee-0000-4000-8000-000000000001', 'x', 'y', '2026-02-01',
  array[%L]::uuid[], 7, gen_random_uuid())$$, current_setting('test.m1'))), 'CONFLICT:VERSION', 'stale version is a conflict');
select set_config('test.upd', public.update_diary('eeeeeeee-0000-4000-8000-000000000001', 'Đà Lạt 2026', 'Sửa lại', '2026-02-02',
  array[current_setting('test.m1')]::uuid[], 1, 'a1000000-0000-4000-8000-000000000003')::text, true);
select is((current_setting('test.upd')::jsonb -> 'entry' ->> 'version')::int, 2, 'edit bumps the version');
select is(jsonb_array_length(current_setting('test.upd')::jsonb -> 'entry' -> 'media'), 1, 'removed photo detached');
select is(current_setting('test.upd')::jsonb -> 'cleanup_paths' ->> 0, current_setting('test.p2'), 'removed photo queued for cleanup');
select ok(private.can_delete_media('diary-media', current_setting('test.p2')), 'author may delete the removed object');
select ok(not private.can_delete_media('diary-media', current_setting('test.p1')), 'attached photo is not deletable');
-- Storage selects the rows before deleting them, so the queued object must stay visible to its requester.
select is((select count(*)::int from storage.objects where name = current_setting('test.p2')), 1, 'author still sees the queued object');
select is((select count(*)::int from storage.objects where name = current_setting('test.p1')), 1, 'attached photo stays readable');
select pg_temp.login('bbbbbbbb-0000-4000-8000-00000000000b');
select is((select count(*)::int from storage.objects where name = current_setting('test.p2')), 0, 'removed photo no longer readable');
select ok(not private.can_delete_media('diary-media', current_setting('test.p2')), 'partner cannot delete A''s objects');

-- ---------------------------------------------------------------- pagination
reset role;
insert into public.diary_entries (id, couple_id, author_id, content, memory_date, created_at)
select ('eeeeeeee-0000-4000-8000-' || lpad(g::text, 12, '0'))::uuid, 'cccccccc-0000-4000-8000-0000000000ab',
       'bbbbbbbb-0000-4000-8000-00000000000b', 'entry ' || g, date '2026-03-01' + (g % 5),
       timestamptz '2026-03-10 00:00:00+00' + (g % 3) * interval '1 hour'
from generate_series(100, 124) g;
select pg_temp.login('bbbbbbbb-0000-4000-8000-00000000000b');
select is(pg_temp.err('select public.list_diary(null, 31)'), 'INVALID_INPUT:LIMIT', 'limit above 30 rejected');
select is(pg_temp.err($$select public.list_diary('garbage', 10)$$), 'INVALID_INPUT:CURSOR', 'malformed cursor rejected');
select set_config('test.page1', public.list_diary(null, 10)::text, true);
select set_config('test.page2', public.list_diary(current_setting('test.page1')::jsonb ->> 'next_cursor', 10)::text, true);
select set_config('test.page3', public.list_diary(current_setting('test.page2')::jsonb ->> 'next_cursor', 10)::text, true);
select is(current_setting('test.page3')::jsonb -> 'next_cursor', 'null'::jsonb, 'last page has no cursor');
select is(jsonb_array_length((current_setting('test.page1')::jsonb -> 'entries') || (current_setting('test.page2')::jsonb -> 'entries')
  || (current_setting('test.page3')::jsonb -> 'entries')), 26, 'three pages return all 26 entries');
select is((select count(distinct e ->> 'id')::int from jsonb_array_elements((current_setting('test.page1')::jsonb -> 'entries')
  || (current_setting('test.page2')::jsonb -> 'entries') || (current_setting('test.page3')::jsonb -> 'entries')) e), 26, 'no duplicates across pages');
select ok((
  with rows as (
    select (e ->> 'memory_date')::date d, (e ->> 'created_at')::timestamptz c, (e ->> 'id')::uuid i, n
    from jsonb_array_elements((current_setting('test.page1')::jsonb -> 'entries') || (current_setting('test.page2')::jsonb -> 'entries')
      || (current_setting('test.page3')::jsonb -> 'entries')) with ordinality t(e, n)
  )
  select bool_and((a.d, a.c, a.i) > (b.d, b.c, b.i)) from rows a join rows b on b.n = a.n + 1
), 'ordered by memory_date, created_at, id descending');

-- ---------------------------------------------------------------- A: delete
select pg_temp.login('bbbbbbbb-0000-4000-8000-00000000000a');
select is(pg_temp.err($$select public.delete_diary('eeeeeeee-0000-4000-8000-000000000001', 1, gen_random_uuid())$$),
  'CONFLICT:VERSION', 'delete needs the current version');
select set_config('test.del', public.delete_diary('eeeeeeee-0000-4000-8000-000000000001', 2, 'a1000000-0000-4000-8000-000000000004')::text, true);
select is(current_setting('test.del')::jsonb -> 'cleanup_paths' ->> 0, current_setting('test.p1'), 'remaining photo queued');
select is(public.delete_diary('eeeeeeee-0000-4000-8000-000000000001', 2, 'a1000000-0000-4000-8000-000000000004'),
  current_setting('test.del')::jsonb, 'delete replay returns the same result');
select is(pg_temp.err($$select public.update_diary('eeeeeeee-0000-4000-8000-000000000001', null, 'x', '2026-02-01', '{}', 3, gen_random_uuid())$$),
  'CONFLICT:DELETED', 'deleted entry cannot be edited');
select pg_temp.login('bbbbbbbb-0000-4000-8000-00000000000b');
select ok(not (public.list_diary(null, 30)::text like '%eeeeeeee-0000-4000-8000-000000000001%'), 'deleted entry absent for partner');
select is((select count(*)::int from storage.objects where bucket_id = 'diary-media'), 0, 'deleted entry photos unreadable');
reset role;
select is((select content from public.diary_entries where id = 'eeeeeeee-0000-4000-8000-000000000001'), '', 'tombstone wipes content');

-- ---------------------------------------------------------------- expired slots
select pg_temp.login('bbbbbbbb-0000-4000-8000-00000000000a');
select set_config('test.prep2', public.prepare_diary_media('eeeeeeee-0000-4000-8000-000000000002',
  '[{"mime_type":"image/jpeg","byte_size":500,"width":100,"height":100}]', gen_random_uuid())::text, true);
select lives_ok(format('select pg_temp.upload(%L, 500)', current_setting('test.prep2')::jsonb -> 'media' -> 0 ->> 'path'), 'upload slot 3');
reset role;
update private.pending_media set expires_at = now() - interval '1 minute' where entry_id = 'eeeeeeee-0000-4000-8000-000000000002';
select pg_temp.login('bbbbbbbb-0000-4000-8000-00000000000a');
select is(pg_temp.err(format($$select public.publish_diary('eeeeeeee-0000-4000-8000-000000000002', null, '', '2026-02-01',
  array[%L]::uuid[], gen_random_uuid())$$, current_setting('test.prep2')::jsonb -> 'media' -> 0 ->> 'id')),
  'INVALID_INPUT:MEDIA_EXPIRED', 'expired upload slot rejected');

-- ---------------------------------------------------------------- disconnect revokes access
select public.disconnect('cccccccc-0000-4000-8000-0000000000ab', gen_random_uuid());
select is(pg_temp.err('select public.list_diary()'), 'FORBIDDEN', 'after disconnect the diary is unreachable');
select pg_temp.login('bbbbbbbb-0000-4000-8000-00000000000b');
select is(pg_temp.err('select public.list_diary()'), 'FORBIDDEN', 'partner also loses access');

select * from finish();
rollback;
