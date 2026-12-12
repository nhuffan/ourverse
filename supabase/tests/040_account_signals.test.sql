-- Stage 6 tests: realtime invalidation signals (content-free, members-only subscription) and account
-- deletion (archives the space, removes only the caller's content and identity, queues their photos).
begin;
select no_plan();

-- ---------------------------------------------------------------- fixtures (as postgres)
insert into auth.users (id, email, aud, role) values
  ('ffffffff-0000-4000-8000-00000000000a', 'sa@test.local', 'authenticated', 'authenticated'),
  ('ffffffff-0000-4000-8000-00000000000b', 'sb@test.local', 'authenticated', 'authenticated'),
  ('ffffffff-0000-4000-8000-00000000000c', 'sc@test.local', 'authenticated', 'authenticated'),
  ('ffffffff-0000-4000-8000-00000000000d', 'sd@test.local', 'authenticated', 'authenticated'),
  ('ffffffff-0000-4000-8000-00000000000e', 'se@test.local', 'authenticated', 'authenticated');
insert into public.profiles (id, display_name) values
  ('ffffffff-0000-4000-8000-00000000000a', 'A'), ('ffffffff-0000-4000-8000-00000000000b', 'B'),
  ('ffffffff-0000-4000-8000-00000000000c', 'C'), ('ffffffff-0000-4000-8000-00000000000d', 'D'),
  ('ffffffff-0000-4000-8000-00000000000e', 'E');
insert into public.couples (id, status, started_on, timezone, created_by) values
  ('abababab-0000-4000-8000-0000000000ab', 'active', '2026-01-01', 'Asia/Ho_Chi_Minh', 'ffffffff-0000-4000-8000-00000000000a'),
  ('abababab-0000-4000-8000-0000000000cd', 'active', '2026-01-01', 'UTC', 'ffffffff-0000-4000-8000-00000000000c'),
  ('abababab-0000-4000-8000-00000000000e', 'pending', null, null, 'ffffffff-0000-4000-8000-00000000000e');
insert into public.couple_members (couple_id, user_id) values
  ('abababab-0000-4000-8000-0000000000ab', 'ffffffff-0000-4000-8000-00000000000a'),
  ('abababab-0000-4000-8000-0000000000ab', 'ffffffff-0000-4000-8000-00000000000b'),
  ('abababab-0000-4000-8000-0000000000cd', 'ffffffff-0000-4000-8000-00000000000c'),
  ('abababab-0000-4000-8000-0000000000cd', 'ffffffff-0000-4000-8000-00000000000d'),
  ('abababab-0000-4000-8000-00000000000e', 'ffffffff-0000-4000-8000-00000000000e');

create function pg_temp.login(p_uid uuid) returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', p_uid, 'role', 'authenticated')::text, true);
  select set_config('role', 'authenticated', true);
$$;
create function pg_temp.logout() returns void language sql as $$
  select set_config('role', 'postgres', true);
$$;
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
-- Signals sent to a topic so far (read as postgres; RLS is tested separately below).
create function pg_temp.signals(p_couple uuid, p_kind text) returns int language sql as $$
  select count(*)::int from realtime.messages
  where topic = 'couple:' || p_couple::text and payload ->> 'kind' = p_kind;
$$;
-- What a subscriber may read for a topic (the Realtime server sets realtime.topic per channel).
create function pg_temp.visible(p_topic text) returns int language plpgsql as $$
declare v int;
begin
  perform set_config('realtime.topic', p_topic, true);
  select count(*)::int into v from realtime.messages where topic = p_topic;
  return v;
end;
$$;
grant execute on all functions in schema pg_temp to authenticated;

-- ---------------------------------------------------------------- privileges
select ok(not has_function_privilege('anon', 'public.delete_account(text)', 'execute'), 'anon cannot delete accounts');
select ok(has_function_privilege('authenticated', 'public.delete_account(text)', 'execute'), 'authenticated can call delete_account');
select is(
  (select count(*)::int from pg_proc p where p.pronamespace = 'private'::regnamespace and p.proname like 'signal%'
     and (has_function_privilege('anon', p.oid, 'execute') or has_function_privilege('authenticated', p.oid, 'execute'))),
  0, 'signal helpers are not executable by clients');
select ok(has_function_privilege('authenticated', 'private.my_couple_id()', 'execute'), 'RLS helper grant intact');
select ok(has_function_privilege('authenticated', 'private.can_read_media(text, text)', 'execute'), 'storage helper grant intact');
select ok(not has_table_privilege('authenticated', 'realtime.messages', 'insert')
          or exists (select 1 from pg_policies where schemaname = 'realtime' and tablename = 'messages' and cmd = 'SELECT'),
          'realtime.messages readable only through policies');
select is((select count(*)::int from pg_policies where schemaname = 'realtime' and tablename = 'messages' and cmd <> 'SELECT'
           and policyname = 'couple_signal_receive'), 0, 'our policy grants receive only (no client broadcast)');

-- ---------------------------------------------------------------- signals
insert into public.diary_entries (id, couple_id, author_id, title, content, memory_date) values
  ('a1a1a1a1-0000-4000-8000-000000000001', 'abababab-0000-4000-8000-0000000000ab', 'ffffffff-0000-4000-8000-00000000000a',
   'A title', 'secret diary text of A', '2026-02-01'),
  ('b1b1b1b1-0000-4000-8000-000000000001', 'abababab-0000-4000-8000-0000000000ab', 'ffffffff-0000-4000-8000-00000000000b',
   null, 'diary text of B', '2026-02-02');
insert into public.diary_media (id, entry_id, object_path, sort_order, width, height, byte_size, mime_type) values
  ('a2a2a2a2-0000-4000-8000-000000000001', 'a1a1a1a1-0000-4000-8000-000000000001',
   'abababab-0000-4000-8000-0000000000ab/a1a1a1a1-0000-4000-8000-000000000001/a2a2a2a2-0000-4000-8000-000000000001',
   0, 100, 100, 1000, 'image/jpeg'),
  ('b2b2b2b2-0000-4000-8000-000000000001', 'b1b1b1b1-0000-4000-8000-000000000001',
   'abababab-0000-4000-8000-0000000000ab/b1b1b1b1-0000-4000-8000-000000000001/b2b2b2b2-0000-4000-8000-000000000001',
   0, 100, 100, 1000, 'image/jpeg');
insert into private.pending_media (id, entry_id, couple_id, author_id, object_path, width, height, byte_size, mime_type, expires_at)
values ('a3a3a3a3-0000-4000-8000-000000000001', 'a4a4a4a4-0000-4000-8000-000000000001', 'abababab-0000-4000-8000-0000000000ab',
        'ffffffff-0000-4000-8000-00000000000a', 'abababab-0000-4000-8000-0000000000ab/a4a4a4a4-0000-4000-8000-000000000001/pending',
        100, 100, 1000, 'image/jpeg', now() + interval '1 day');
select is(pg_temp.signals('abababab-0000-4000-8000-0000000000ab', 'diary'), 2, 'each diary write signals its couple');
select is(pg_temp.signals('abababab-0000-4000-8000-0000000000cd', 'diary'), 0, 'other couples get no diary signal');

select pg_temp.login('ffffffff-0000-4000-8000-00000000000a');
select public.get_daily_question();
select public.submit_answer((public.get_daily_question() -> 'question' ->> 'id')::uuid, 'secret answer of A', null, gen_random_uuid());
select pg_temp.logout();
select is(pg_temp.signals('abababab-0000-4000-8000-0000000000ab', 'questions'), 1, 'an answer signals "questions"');

select pg_temp.login('ffffffff-0000-4000-8000-00000000000b');
select public.submit_answer((public.get_daily_question() -> 'question' ->> 'id')::uuid, 'secret answer of B', null, gen_random_uuid());
select pg_temp.logout();
select is(pg_temp.signals('abababab-0000-4000-8000-0000000000ab', 'questions'), 3, 'second answer + reveal both signal');

select is(pg_temp.signals('abababab-0000-4000-8000-0000000000ab', 'couple'), 2, 'each member joining signals "couple"');
update public.couples set started_on = '2026-01-02', version = version + 1 where id = 'abababab-0000-4000-8000-0000000000ab';
select is(pg_temp.signals('abababab-0000-4000-8000-0000000000ab', 'couple'), 3, 'couple change signals "couple"');

select is((select count(*)::int from realtime.messages
           where topic like 'couple:%' and (payload::text like '%secret%' or payload::text like '%diary text%'
                 or jsonb_typeof(payload -> 'kind') <> 'string')),
          0, 'signals never carry diary text or answers');
select ok((select bool_and(private) from realtime.messages where topic like 'couple:%'), 'signals are private broadcasts');

-- Who may receive them
select pg_temp.login('ffffffff-0000-4000-8000-00000000000a');
select ok(pg_temp.visible('couple:abababab-0000-4000-8000-0000000000ab') > 0, 'member receives own couple signals');
select is(pg_temp.visible('couple:abababab-0000-4000-8000-0000000000cd'), 0, 'member cannot subscribe to another couple');
select pg_temp.login('ffffffff-0000-4000-8000-00000000000c');
select is(pg_temp.visible('couple:abababab-0000-4000-8000-0000000000ab'), 0, 'outsider receives nothing');
select pg_temp.logout();
set local role anon;
select is(pg_temp.visible('couple:abababab-0000-4000-8000-0000000000ab'), 0, 'anon receives nothing');
reset role;

-- ---------------------------------------------------------------- delete_account
select pg_temp.login('ffffffff-0000-4000-8000-00000000000a');
select is(pg_temp.err($$select public.delete_account('yes')$$), 'INVALID_INPUT:CONFIRMATION', 'wrong confirmation phrase is rejected');
select is(pg_temp.err($$select public.delete_account(null)$$), 'INVALID_INPUT:CONFIRMATION', 'missing confirmation is rejected');
select is(public.delete_account('DELETE_MY_ACCOUNT') ->> 'deleted', 'true', 'A deletes their account');
select pg_temp.logout();

select is((select count(*)::int from auth.users where id = 'ffffffff-0000-4000-8000-00000000000a'), 0, 'auth identity removed');
select is((select count(*)::int from public.profiles where id = 'ffffffff-0000-4000-8000-00000000000a'), 0, 'profile removed');
select is((select status::text from public.couples where id = 'abababab-0000-4000-8000-0000000000ab'), 'disconnected', 'space archived');
select is((select created_by from public.couples where id = 'abababab-0000-4000-8000-0000000000ab'), null::uuid, 'creator reference cleared');
select is((select count(*)::int from public.couple_members where couple_id = 'abababab-0000-4000-8000-0000000000ab' and ended_at is null),
          0, 'no live membership remains (partner loses access too)');
select is((select count(*)::int from public.couple_members where user_id = 'ffffffff-0000-4000-8000-00000000000a'), 0, 'own membership rows removed');
select is((select count(*)::int from public.diary_entries where author_id = 'ffffffff-0000-4000-8000-00000000000a'), 0, 'own diary entries removed');
select is((select count(*)::int from public.diary_media where entry_id = 'a1a1a1a1-0000-4000-8000-000000000001'), 0, 'own media rows removed');
select is((select count(*)::int from public.diary_entries where author_id = 'ffffffff-0000-4000-8000-00000000000b'), 1, 'partner''s entry kept (archived)');
select is((select count(*)::int from private.media_cleanup where reason = 'account_deleted' and requested_by is null),
          2, 'own published + pending photos queued for Storage cleanup');
select is((select count(*)::int from private.media_cleanup
           where object_path like '%b2b2b2b2-0000-4000-8000-000000000001'), 0, 'partner''s photo not queued');
select is((select count(*)::int from private.pending_media where author_id = 'ffffffff-0000-4000-8000-00000000000a'), 0, 'pending uploads removed');
select is((select count(*)::int from private.question_answers where author_id = 'ffffffff-0000-4000-8000-00000000000a'), 0, 'own answers removed');
select is((select count(*)::int from private.question_answers where author_id = 'ffffffff-0000-4000-8000-00000000000b'), 1, 'partner''s answer kept (archived)');
select is((select count(*)::int from private.mutation_receipts where user_id = 'ffffffff-0000-4000-8000-00000000000a'), 0, 'receipts removed');
select ok(pg_temp.signals('abababab-0000-4000-8000-0000000000ab', 'couple') >= 2, 'partner is signalled about the archive');

select pg_temp.login('ffffffff-0000-4000-8000-00000000000b');
select is(public.get_bootstrap() ->> 'couple', null, 'partner is back to unpaired');
select is(pg_temp.err($$select public.get_daily_question()$$), 'FORBIDDEN', 'partner cannot read the archived questions');
select is(pg_temp.visible('couple:abababab-0000-4000-8000-0000000000ab'), 0, 'partner no longer receives the old couple signals');
select pg_temp.logout();

-- Pending creator (no partner yet) can delete too; the pending space is archived.
select pg_temp.login('ffffffff-0000-4000-8000-00000000000e');
select is(public.delete_account('DELETE_MY_ACCOUNT') ->> 'deleted', 'true', 'pending user deletes their account');
select pg_temp.logout();
select is((select status::text from public.couples where id = 'abababab-0000-4000-8000-00000000000e'), 'disconnected', 'pending space archived');

-- Other couples untouched.
select is((select status::text from public.couples where id = 'abababab-0000-4000-8000-0000000000cd'), 'active', 'unrelated couple untouched');

select * from finish();
rollback;
