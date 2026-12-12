-- P1 diary reactions: privileges, partner-only hearts, idempotency, outsiders, deleted entries,
-- list_diary payload and account deletion cascade.
begin;
select no_plan();

-- ---------------------------------------------------------------- fixtures (as postgres)
insert into auth.users (id, email, aud, role) values
  ('eeeeeeee-0000-4000-8000-00000000000a', 'ra@test.local', 'authenticated', 'authenticated'),
  ('eeeeeeee-0000-4000-8000-00000000000b', 'rb@test.local', 'authenticated', 'authenticated'),
  ('eeeeeeee-0000-4000-8000-00000000000c', 'rc@test.local', 'authenticated', 'authenticated'),
  ('eeeeeeee-0000-4000-8000-00000000000d', 'rd@test.local', 'authenticated', 'authenticated');
insert into public.profiles (id, display_name) values
  ('eeeeeeee-0000-4000-8000-00000000000a', 'A'), ('eeeeeeee-0000-4000-8000-00000000000b', 'B'),
  ('eeeeeeee-0000-4000-8000-00000000000c', 'C'), ('eeeeeeee-0000-4000-8000-00000000000d', 'D');
insert into public.couples (id, status, started_on, timezone, created_by) values
  ('ffffffff-0000-4000-8000-0000000000ab', 'active', '2026-01-01', 'UTC', 'eeeeeeee-0000-4000-8000-00000000000a'),
  ('ffffffff-0000-4000-8000-0000000000cd', 'active', '2026-01-01', 'UTC', 'eeeeeeee-0000-4000-8000-00000000000c');
insert into public.couple_members (couple_id, user_id) values
  ('ffffffff-0000-4000-8000-0000000000ab', 'eeeeeeee-0000-4000-8000-00000000000a'),
  ('ffffffff-0000-4000-8000-0000000000ab', 'eeeeeeee-0000-4000-8000-00000000000b'),
  ('ffffffff-0000-4000-8000-0000000000cd', 'eeeeeeee-0000-4000-8000-00000000000c'),
  ('ffffffff-0000-4000-8000-0000000000cd', 'eeeeeeee-0000-4000-8000-00000000000d');
-- e1 by A, e2 by B, e3 by A (deleted later), e4 in the other couple (by C).
insert into public.diary_entries (id, couple_id, author_id, content, memory_date) values
  ('dddddddd-0000-4000-8000-000000000001', 'ffffffff-0000-4000-8000-0000000000ab', 'eeeeeeee-0000-4000-8000-00000000000a', 'one', '2026-02-01'),
  ('dddddddd-0000-4000-8000-000000000002', 'ffffffff-0000-4000-8000-0000000000ab', 'eeeeeeee-0000-4000-8000-00000000000b', 'two', '2026-02-02'),
  ('dddddddd-0000-4000-8000-000000000003', 'ffffffff-0000-4000-8000-0000000000ab', 'eeeeeeee-0000-4000-8000-00000000000a', 'three', '2026-02-03'),
  ('dddddddd-0000-4000-8000-000000000004', 'ffffffff-0000-4000-8000-0000000000cd', 'eeeeeeee-0000-4000-8000-00000000000c', 'four', '2026-02-04');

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
create function pg_temp.reacted_by(p_entry uuid) returns jsonb language sql as $$
  select e -> 'reacted_by' from jsonb_array_elements(public.list_diary() -> 'entries') e
  where (e ->> 'id')::uuid = p_entry;
$$;
grant execute on all functions in schema pg_temp to authenticated;

-- ---------------------------------------------------------------- privileges
select is(has_function_privilege('anon', 'public.set_diary_reaction(uuid, boolean)', 'execute'), false,
  'anon cannot react');
select is(has_function_privilege('authenticated', 'public.set_diary_reaction(uuid, boolean)', 'execute'), true,
  'members can call set_diary_reaction');
select is(has_function_privilege('authenticated', 'private.signal_reaction()', 'execute'), false,
  'signal helper is not callable by clients');

select pg_temp.login('eeeeeeee-0000-4000-8000-00000000000b');
select throws_ok('select count(*) from public.diary_reactions', '42501', null, 'members cannot read reactions directly');
select throws_ok($$insert into public.diary_reactions (entry_id, user_id)
  values ('dddddddd-0000-4000-8000-000000000001', 'eeeeeeee-0000-4000-8000-00000000000b')$$,
  '42501', null, 'no direct inserts');

-- ---------------------------------------------------------------- partner hearts
select is(public.set_diary_reaction('dddddddd-0000-4000-8000-000000000001', true),
  '{"entry_id": "dddddddd-0000-4000-8000-000000000001", "reacted": true}'::jsonb, 'B hearts A''s entry');
select is(pg_temp.err($$select public.set_diary_reaction('dddddddd-0000-4000-8000-000000000001', true)$$), 'OK',
  'a repeated heart is a no-op (idempotent)');
select is(pg_temp.reacted_by('dddddddd-0000-4000-8000-000000000001'),
  '["eeeeeeee-0000-4000-8000-00000000000b"]'::jsonb, 'list_diary shows one heart from B');
select is(pg_temp.reacted_by('dddddddd-0000-4000-8000-000000000002'), '[]'::jsonb, 'entries without hearts list []');
select is(pg_temp.err($$select public.set_diary_reaction('dddddddd-0000-4000-8000-000000000002', true)$$),
  'FORBIDDEN:OWN_ENTRY', 'cannot heart your own entry');
select is(pg_temp.err($$select public.set_diary_reaction('dddddddd-0000-4000-8000-000000000004', true)$$),
  'FORBIDDEN', 'cannot heart another couple''s entry');
select is(pg_temp.err($$select public.set_diary_reaction('dddddddd-0000-4000-8000-0000000000ff', true)$$),
  'FORBIDDEN', 'unknown entry is indistinguishable from a foreign one');
select is(pg_temp.err($$select public.set_diary_reaction(null, true)$$), 'INVALID_INPUT:REACTION', 'null entry rejected');
select is(pg_temp.err($$select public.set_diary_reaction('dddddddd-0000-4000-8000-000000000001', null)$$),
  'INVALID_INPUT:REACTION', 'null state rejected');

select pg_temp.login('eeeeeeee-0000-4000-8000-00000000000a');
select is(pg_temp.reacted_by('dddddddd-0000-4000-8000-000000000001'),
  '["eeeeeeee-0000-4000-8000-00000000000b"]'::jsonb, 'the author sees the partner''s heart');
select is(pg_temp.err($$select public.set_diary_reaction('dddddddd-0000-4000-8000-000000000002', true)$$), 'OK',
  'A hearts B''s entry');

select pg_temp.login('eeeeeeee-0000-4000-8000-00000000000c');
select is(pg_temp.err($$select public.set_diary_reaction('dddddddd-0000-4000-8000-000000000001', true)$$),
  'FORBIDDEN', 'outsider cannot heart');
select is(pg_temp.err($$select public.set_diary_reaction('dddddddd-0000-4000-8000-000000000001', false)$$),
  'FORBIDDEN', 'outsider cannot remove a heart');

-- ---------------------------------------------------------------- removing
select pg_temp.login('eeeeeeee-0000-4000-8000-00000000000b');
select is(pg_temp.err($$select public.set_diary_reaction('dddddddd-0000-4000-8000-000000000001', false)$$), 'OK', 'B removes the heart');
select is(pg_temp.err($$select public.set_diary_reaction('dddddddd-0000-4000-8000-000000000001', false)$$), 'OK',
  'removing again is a no-op');
select is(pg_temp.reacted_by('dddddddd-0000-4000-8000-000000000001'), '[]'::jsonb, 'heart is gone');

-- ---------------------------------------------------------------- deleted entries
select is(pg_temp.err($$select public.set_diary_reaction('dddddddd-0000-4000-8000-000000000003', true)$$), 'OK', 'B hearts e3');
select pg_temp.login('eeeeeeee-0000-4000-8000-00000000000a');
select is(pg_temp.err($$select public.delete_diary('dddddddd-0000-4000-8000-000000000003', 1, gen_random_uuid())$$), 'OK',
  'A deletes e3');
reset role;
select is((select count(*)::int from public.diary_reactions where entry_id = 'dddddddd-0000-4000-8000-000000000003'), 0,
  'deleting an entry clears its hearts');
select pg_temp.login('eeeeeeee-0000-4000-8000-00000000000b');
select is(pg_temp.err($$select public.set_diary_reaction('dddddddd-0000-4000-8000-000000000003', true)$$),
  'CONFLICT:DELETED', 'cannot heart a deleted entry');

-- ---------------------------------------------------------------- disconnected space
select pg_temp.login('eeeeeeee-0000-4000-8000-00000000000d');
select is(pg_temp.err($$select public.set_diary_reaction('dddddddd-0000-4000-8000-000000000004', true)$$), 'OK',
  'D hearts C''s entry');
reset role;
update public.couples set status = 'disconnected', disconnected_at = now() where id = 'ffffffff-0000-4000-8000-0000000000cd';
select pg_temp.login('eeeeeeee-0000-4000-8000-00000000000d');
select is(pg_temp.err($$select public.set_diary_reaction('dddddddd-0000-4000-8000-000000000004', false)$$),
  'FORBIDDEN', 'no reaction changes once the space is disconnected');

-- ---------------------------------------------------------------- account deletion cascade
reset role;
delete from auth.users where id = 'eeeeeeee-0000-4000-8000-00000000000d';
select is((select count(*)::int from public.diary_reactions where user_id = 'eeeeeeee-0000-4000-8000-00000000000d'), 0,
  'hearts go with the account');

select * from finish();
rollback;
