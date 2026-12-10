-- Stage 5 daily question tests (spec §10): A/B same couple, C outsider, anonymous, direct table access,
-- identical assignment, lazy missed days, no future, private answers before reveal, atomic reveal + lock,
-- versions, idempotency, history, no repeat until the catalog is exhausted, timezone change, disconnect.
begin;
select no_plan();

-- ---------------------------------------------------------------- fixtures (as postgres)
insert into auth.users (id, email, aud, role) values
  ('dddddddd-0000-4000-8000-00000000000a', 'qa@test.local', 'authenticated', 'authenticated'),
  ('dddddddd-0000-4000-8000-00000000000b', 'qb@test.local', 'authenticated', 'authenticated'),
  ('dddddddd-0000-4000-8000-00000000000c', 'qc@test.local', 'authenticated', 'authenticated'),
  ('dddddddd-0000-4000-8000-00000000000d', 'qd@test.local', 'authenticated', 'authenticated'),
  ('dddddddd-0000-4000-8000-00000000000e', 'qe@test.local', 'authenticated', 'authenticated');
insert into public.profiles (id, display_name) values
  ('dddddddd-0000-4000-8000-00000000000a', 'A'), ('dddddddd-0000-4000-8000-00000000000b', 'B'),
  ('dddddddd-0000-4000-8000-00000000000c', 'C'), ('dddddddd-0000-4000-8000-00000000000d', 'D'),
  ('dddddddd-0000-4000-8000-00000000000e', 'E');
insert into public.couples (id, status, started_on, timezone, created_by) values
  ('eeeeeeee-0000-4000-8000-0000000000ab', 'active', '2026-01-01', 'Asia/Ho_Chi_Minh', 'dddddddd-0000-4000-8000-00000000000a'),
  ('eeeeeeee-0000-4000-8000-0000000000cd', 'active', '2026-01-01', 'UTC', 'dddddddd-0000-4000-8000-00000000000c'),
  ('eeeeeeee-0000-4000-8000-00000000000e', 'pending', null, null, 'dddddddd-0000-4000-8000-00000000000e');
insert into public.couple_members (couple_id, user_id) values
  ('eeeeeeee-0000-4000-8000-0000000000ab', 'dddddddd-0000-4000-8000-00000000000a'),
  ('eeeeeeee-0000-4000-8000-0000000000ab', 'dddddddd-0000-4000-8000-00000000000b'),
  ('eeeeeeee-0000-4000-8000-0000000000cd', 'dddddddd-0000-4000-8000-00000000000c'),
  ('eeeeeeee-0000-4000-8000-0000000000cd', 'dddddddd-0000-4000-8000-00000000000d'),
  ('eeeeeeee-0000-4000-8000-00000000000e', 'dddddddd-0000-4000-8000-00000000000e');

create function pg_temp.login(p_uid uuid) returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', p_uid, 'role', 'authenticated')::text, true);
  select set_config('role', 'authenticated', true);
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
grant execute on all functions in schema pg_temp to authenticated;

-- ---------------------------------------------------------------- catalog, clock, privileges
select is((select count(*)::int from public.questions where active), 365, 'catalog v1 has 365 active questions');
select is((select count(*)::int from public.questions q
           where (select count(*) from public.question_translations t where t.question_id = q.id) <> 2),
          0, 'every question has vi + en');
select is((select count(*)::int from private.question_clock
           where couple_id in ('eeeeeeee-0000-4000-8000-0000000000ab', 'eeeeeeee-0000-4000-8000-0000000000cd')),
          2, 'active couples with a start date get a question clock');
select is((select count(*)::int from private.question_clock where couple_id = 'eeeeeeee-0000-4000-8000-00000000000e'),
          0, 'pending couple has no clock');
select is((select history_start from private.question_clock where couple_id = 'eeeeeeee-0000-4000-8000-0000000000ab'),
          (now() at time zone 'Asia/Ho_Chi_Minh')::date, 'history starts on the couple-local setup day');
select is(
  (select count(*)::int from pg_proc p where p.pronamespace = 'public'::regnamespace
     and p.proname in ('get_daily_question', 'submit_answer', 'list_question_history')
     and has_function_privilege('anon', p.oid, 'execute')), 0, 'anon cannot execute question RPCs');
select is(
  (select count(*)::int from pg_proc p where p.pronamespace = 'public'::regnamespace
     and p.proname in ('get_daily_question', 'submit_answer', 'list_question_history')
     and has_function_privilege('authenticated', p.oid, 'execute')), 3, 'authenticated can execute the 3 question RPCs');
select is(
  (select count(*)::int from pg_proc p where p.pronamespace = 'private'::regnamespace
     and p.proname in ('sync_question_clock', 'question_today', 'assign_questions_until', 'daily_question_json')
     and (has_function_privilege('anon', p.oid, 'execute') or has_function_privilege('authenticated', p.oid, 'execute'))),
  0, 'question helpers are not executable by clients');
select ok(has_function_privilege('authenticated', 'private.my_couple_id()', 'execute'),
          'earlier helper grants survive this migration (RLS/Storage depend on them)');
select ok(has_function_privilege('authenticated', 'private.can_read_media(text, text)', 'execute'),
          'storage read helper still granted');

-- Backdate couple AB's history by 3 days to exercise lazy assignment of missed days.
update private.question_clock set history_start = history_start - 3
where couple_id = 'eeeeeeee-0000-4000-8000-0000000000ab';

-- (Calling an RPC without EXECUTE crashes the local Postgres image; privileges are checked above.)
set local role anon;
set local request.jwt.claims = '{"role":"anon"}';
select throws_ok('select count(*) from public.daily_questions', '42501', null, 'anon cannot read daily questions');
reset role;

-- ---------------------------------------------------------------- Q-01 assignment
select pg_temp.login('dddddddd-0000-4000-8000-00000000000a');
select throws_ok('select count(*) from public.daily_questions', '42501', null, 'members cannot read daily_questions directly');
select throws_ok('select count(*) from public.questions', '42501', null, 'members cannot read the catalog directly');
select throws_ok('select count(*) from private.question_answers', '42501', null, 'members cannot read raw answers');
select throws_ok($$insert into public.daily_questions (couple_id, local_date, question_id, prompt_snapshot)
  values ('eeeeeeee-0000-4000-8000-0000000000ab', current_date, gen_random_uuid(), '{}')$$,
  '42501', null, 'no direct assignment');

select set_config('test.qa', public.get_daily_question()::text, true);
select set_config('test.today', current_setting('test.qa')::jsonb ->> 'today', true);
select set_config('test.dq', current_setting('test.qa')::jsonb -> 'question' ->> 'id', true);
select is(current_setting('test.today')::date, (now() at time zone 'Asia/Ho_Chi_Minh')::date, 'today is couple-local');
select ok((current_setting('test.qa')::jsonb -> 'question' -> 'prompt') ?& array['vi', 'en'], 'prompt snapshot has vi + en');
select is(current_setting('test.qa')::jsonb -> 'question' -> 'my_answer', 'null'::jsonb, 'no answer yet');
select is(current_setting('test.qa')::jsonb -> 'question' ->> 'partner_answered', 'false', 'partner has not answered');
select is(pg_temp.err(format('select public.get_daily_question(%L)', current_setting('test.today')::date + 1)),
          'INVALID_INPUT:FUTURE_DATE', 'no future questions');
select is(pg_temp.err(format('select public.get_daily_question(%L)', current_setting('test.today')::date - 4)),
          'INVALID_INPUT:DATE', 'nothing before history start');
reset role;

select is((select count(*)::int from public.daily_questions where couple_id = 'eeeeeeee-0000-4000-8000-0000000000ab'),
          4, 'missed days assigned lazily up to today (3 missed + today)');
select is((select count(distinct question_id)::int from public.daily_questions where couple_id = 'eeeeeeee-0000-4000-8000-0000000000ab'),
          4, 'no repeated question');
select is((select array_agg(q.catalog_order order by d.local_date) from public.daily_questions d
           join public.questions q on q.id = d.question_id where d.couple_id = 'eeeeeeee-0000-4000-8000-0000000000ab'),
          array[1, 2, 3, 4], 'assigned in date order following the catalog');

select pg_temp.login('dddddddd-0000-4000-8000-00000000000b');
select is(public.get_daily_question() -> 'question' ->> 'id', current_setting('test.dq'), 'both members get the identical daily question');
select set_config('test.missed', public.get_daily_question((current_setting('test.today')::date - 2)::text::date) -> 'question' ->> 'id', true);
select isnt(current_setting('test.missed'), current_setting('test.dq'), 'a missed day has its own question');

select pg_temp.login('dddddddd-0000-4000-8000-00000000000c');
select isnt(public.get_daily_question() -> 'question' ->> 'id', current_setting('test.dq'), 'other couple gets its own row');
select is(pg_temp.err(format('select public.submit_answer(%L, %L, null, gen_random_uuid())', current_setting('test.dq'), 'hi')),
          'FORBIDDEN', 'outsider cannot answer another couple''s question');

select pg_temp.login('dddddddd-0000-4000-8000-00000000000e');
select is(pg_temp.err('select public.get_daily_question()'), 'FORBIDDEN', 'pending (unpaired) user has no question');

-- ---------------------------------------------------------------- Q-02 private answers
select pg_temp.login('dddddddd-0000-4000-8000-00000000000a');
select is(pg_temp.err(format('select public.submit_answer(%L, %L, null, gen_random_uuid())', current_setting('test.dq'), '   ')),
          'INVALID_INPUT:ANSWER_LENGTH', 'blank answer rejected');
select is(pg_temp.err(format('select public.submit_answer(%L, %L, null, gen_random_uuid())', current_setting('test.dq'), repeat('x', 2001))),
          'INVALID_INPUT:ANSWER_LENGTH', 'answer over 2000 chars rejected');
select is(pg_temp.err(format('select public.submit_answer(%L, %L, 1, gen_random_uuid())', current_setting('test.dq'), 'x')),
          'CONFLICT:VERSION', 'first answer must not claim a version');

select set_config('test.op1', gen_random_uuid()::text, true);
select set_config('test.a1', public.submit_answer(current_setting('test.dq')::uuid, '  Lần đầu gặp  ', null, current_setting('test.op1')::uuid)::text, true);
select is(current_setting('test.a1')::jsonb -> 'question' -> 'my_answer' ->> 'body', 'Lần đầu gặp', 'answer is trimmed');
select is(current_setting('test.a1')::jsonb -> 'question' -> 'my_answer' ->> 'version', '1', 'version 1');
select is(current_setting('test.a1')::jsonb -> 'question' ->> 'revealed', 'false', 'one answer does not reveal');
select is(public.submit_answer(current_setting('test.dq')::uuid, '  Lần đầu gặp  ', null, current_setting('test.op1')::uuid)::text,
          current_setting('test.a1'), 'replay with the same operation id returns the same result');
select is(pg_temp.err(format('select public.submit_answer(%L, %L, null, %L)', current_setting('test.dq'), 'khác', current_setting('test.op1'))),
          'INVALID_INPUT:OPERATION_ID_REUSED', 'reused operation id with another payload is rejected');
select is(public.submit_answer(current_setting('test.dq')::uuid, 'Lần đầu gặp ở quán cà phê', 1, gen_random_uuid()) -> 'question' -> 'my_answer' ->> 'version',
          '2', 'can edit before reveal');
select is(pg_temp.err(format('select public.submit_answer(%L, %L, 1, gen_random_uuid())', current_setting('test.dq'), 'cũ')),
          'CONFLICT:VERSION', 'stale version rejected');

select pg_temp.login('dddddddd-0000-4000-8000-00000000000b');
select set_config('test.b0', public.get_daily_question()::text, true);
select is(current_setting('test.b0')::jsonb -> 'question' ->> 'partner_answered', 'true', 'partner sees the answered flag');
select is(current_setting('test.b0')::jsonb -> 'question' -> 'partner_answer', 'null'::jsonb, 'partner body hidden before reveal');
select ok(position('quán cà phê' in current_setting('test.b0')) = 0, 'no trace of the partner answer anywhere in the payload');
select ok(position('quán cà phê' in public.list_question_history()::text) = 0, 'history does not leak it either');

-- ---------------------------------------------------------------- Q-03 reveal + lock
select set_config('test.b1', public.submit_answer(current_setting('test.dq')::uuid, 'Hôm trời mưa', null, gen_random_uuid())::text, true);
select is(current_setting('test.b1')::jsonb -> 'question' ->> 'revealed', 'true', 'second answer reveals atomically');
select is(current_setting('test.b1')::jsonb -> 'question' -> 'partner_answer' ->> 'body', 'Lần đầu gặp ở quán cà phê', 'B sees A''s answer after reveal');
select is(pg_temp.err(format('select public.submit_answer(%L, %L, 1, gen_random_uuid())', current_setting('test.dq'), 'đổi ý')),
          'QUESTION_LOCKED', 'answers are locked after reveal');

select pg_temp.login('dddddddd-0000-4000-8000-00000000000a');
select is(public.get_daily_question() -> 'question' -> 'partner_answer' ->> 'body', 'Hôm trời mưa', 'A sees B''s answer after reveal');
select is(pg_temp.err(format('select public.submit_answer(%L, %L, 2, gen_random_uuid())', current_setting('test.dq'), 'đổi ý')),
          'QUESTION_LOCKED', 'A is locked too');

-- Missed day answered from history: still private until both answer.
select pg_temp.login('dddddddd-0000-4000-8000-00000000000b');
select is(public.submit_answer(current_setting('test.missed')::uuid, 'Bù hôm qua', null, gen_random_uuid()) -> 'question' ->> 'revealed',
          'false', 'missed day is answerable from history');
select pg_temp.login('dddddddd-0000-4000-8000-00000000000a');
select set_config('test.h1', public.list_question_history(null, 2)::text, true);
select is(jsonb_array_length(current_setting('test.h1')::jsonb -> 'items'), 2, 'history page size');
select is(current_setting('test.h1')::jsonb -> 'items' -> 0 ->> 'id', current_setting('test.dq'), 'history newest first');
select is((current_setting('test.h1')::jsonb ->> 'next_cursor')::date, current_setting('test.today')::date - 1, 'cursor = last local date');
select set_config('test.h2', public.list_question_history((current_setting('test.h1')::jsonb ->> 'next_cursor')::date, 2)::text, true);
select is(current_setting('test.h2')::jsonb -> 'items' -> 0 ->> 'id', current_setting('test.missed'), 'second page continues');
select is(current_setting('test.h2')::jsonb -> 'items' -> 0 ->> 'partner_answered', 'true', 'A sees B answered the missed day');
select ok(position('Bù hôm qua' in current_setting('test.h2')) = 0, 'but not the body');
select is(current_setting('test.h2')::jsonb ->> 'next_cursor', null, 'last page has no cursor');
reset role;

-- ---------------------------------------------------------------- no repeat until exhausted
update public.questions set active = (catalog_order <= 3);
update private.question_clock set history_start = history_start - 9
where couple_id = 'eeeeeeee-0000-4000-8000-0000000000cd';
delete from public.daily_questions where couple_id = 'eeeeeeee-0000-4000-8000-0000000000cd';
select pg_temp.login('dddddddd-0000-4000-8000-00000000000d');
select ok(public.get_daily_question() is not null, 'D gets a question with a 3-question catalog');
reset role;
select is((select count(*)::int from public.daily_questions where couple_id = 'eeeeeeee-0000-4000-8000-0000000000cd'), 10, '10 days assigned');
select is((select count(distinct question_id)::int from (
             select question_id from public.daily_questions where couple_id = 'eeeeeeee-0000-4000-8000-0000000000cd'
             order by local_date limit 3) x), 3, 'first cycle uses every question once');
select ok((select max(c) - min(c) <= 1 from (
             select count(*) c from public.daily_questions where couple_id = 'eeeeeeee-0000-4000-8000-0000000000cd'
             group by question_id) x), 'repeats are balanced once the catalog is exhausted');
update public.questions set active = true;

-- ---------------------------------------------------------------- timezone change: next local day
update public.couples set timezone = 'Pacific/Kiritimati', version = version + 1
where id = 'eeeeeeee-0000-4000-8000-0000000000ab';
select is((select next_timezone from private.question_clock where couple_id = 'eeeeeeee-0000-4000-8000-0000000000ab'),
          'Pacific/Kiritimati', 'timezone change is scheduled');
select is((select next_from from private.question_clock where couple_id = 'eeeeeeee-0000-4000-8000-0000000000ab'),
          current_setting('test.today')::date + 1, '... from the next couple-local day');
select is(private.question_today('eeeeeeee-0000-4000-8000-0000000000ab'), current_setting('test.today')::date,
          'today does not jump ahead immediately');
update public.couples set timezone = 'Asia/Ho_Chi_Minh', version = version + 1
where id = 'eeeeeeee-0000-4000-8000-0000000000ab';
select is((select next_timezone from private.question_clock where couple_id = 'eeeeeeee-0000-4000-8000-0000000000ab'),
          null, 'changing back cancels the pending change');

-- ---------------------------------------------------------------- disconnect
update public.couples set status = 'disconnected', disconnected_at = now()
where id = 'eeeeeeee-0000-4000-8000-0000000000ab';
select pg_temp.login('dddddddd-0000-4000-8000-00000000000a');
select is(pg_temp.err('select public.get_daily_question()'), 'FORBIDDEN', 'disconnected couple loses access');
select is(pg_temp.err('select public.list_question_history()'), 'FORBIDDEN', 'history too');
select is(pg_temp.err(format('select public.submit_answer(%L, %L, null, gen_random_uuid())', current_setting('test.missed'), 'x')),
          'FORBIDDEN', 'and answering');

select * from finish();
rollback;
