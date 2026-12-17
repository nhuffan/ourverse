-- Stage 2 security & behaviour tests (spec §10): A/B same couple, C/D outsiders, E/F expiry + rate limit,
-- anonymous access, direct table access vs RPC, idempotent replay, disconnect.
begin;
select no_plan();

-- ---------------------------------------------------------------- fixtures
insert into auth.users (id, email, aud, role) values
  ('aaaaaaaa-0000-4000-8000-00000000000a', 'a@test.local', 'authenticated', 'authenticated'),
  ('aaaaaaaa-0000-4000-8000-00000000000b', 'b@test.local', 'authenticated', 'authenticated'),
  ('aaaaaaaa-0000-4000-8000-00000000000c', 'c@test.local', 'authenticated', 'authenticated'),
  ('aaaaaaaa-0000-4000-8000-00000000000d', 'd@test.local', 'authenticated', 'authenticated'),
  ('aaaaaaaa-0000-4000-8000-00000000000e', 'e@test.local', 'authenticated', 'authenticated'),
  ('aaaaaaaa-0000-4000-8000-00000000000f', 'f@test.local', 'authenticated', 'authenticated');

create function pg_temp.login(p_uid uuid) returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', p_uid, 'role', 'authenticated')::text, true);
  select set_config('role', 'authenticated', true);
$$;

-- ---------------------------------------------------------------- anonymous
set local role anon;
set local request.jwt.claims = '{"role":"anon"}';
select throws_ok('select count(*) from public.couples', '42501', null, 'anon cannot read couples');
select throws_ok('select count(*) from public.profiles', '42501', null, 'anon cannot read profiles');
reset role;

-- Function privileges are asserted with has_function_privilege: the local Supabase Postgres image
-- (CLI 2.95.4) segfaults when any role calls a function it may not execute.
select is(
  (select count(*)::int from pg_proc p join pg_namespace n on n.oid = p.pronamespace
   where n.nspname = 'public'
     and p.proname in ('get_bootstrap', 'upsert_profile', 'create_couple', 'rotate_invite',
                       'join_couple', 'update_relationship', 'disconnect')
     and has_function_privilege('anon', p.oid, 'execute')),
  0, 'anon cannot execute any Ourverse RPC');
select is(
  (select count(*)::int from pg_proc p join pg_namespace n on n.oid = p.pronamespace
   where n.nspname = 'public'
     and p.proname in ('get_bootstrap', 'upsert_profile', 'create_couple', 'rotate_invite',
                       'join_couple', 'update_relationship', 'disconnect')
     and has_function_privilege('authenticated', p.oid, 'execute')),
  7, 'authenticated can execute the 7 RPCs');
select is(
  (select array_agg(p.proname::text order by p.proname) from pg_proc p join pg_namespace n on n.oid = p.pronamespace
   where n.nspname = 'private'
     and (has_function_privilege('authenticated', p.oid, 'execute') or has_function_privilege('anon', p.oid, 'execute'))),
  array['can_delete_avatar', 'can_delete_media', 'can_read_avatar', 'can_read_media', 'can_upload_avatar', 'can_upload_media', 'my_couple_id'],
  'only the RLS / storage-policy helpers are executable by clients');

-- ---------------------------------------------------------------- A: profile + create space
select pg_temp.login('aaaaaaaa-0000-4000-8000-00000000000a');
select is(public.get_bootstrap() ->> 'state', 'NeedsProfile', 'new user needs a profile');
select throws_ok($$select public.create_couple('a0000000-0000-4000-8000-000000000001')$$,
  'P0001', 'INVALID_INPUT', 'cannot create a space without a profile');
select throws_ok($$select public.upsert_profile('   ', 'vi', 'a0000000-0000-4000-8000-000000000002')$$,
  'P0001', 'INVALID_INPUT', 'blank display name rejected');
select throws_ok($$select public.upsert_profile(repeat('a', 51), 'vi', 'a0000000-0000-4000-8000-000000000003')$$,
  'P0001', 'INVALID_INPUT', '51-character display name rejected');
select is(public.upsert_profile(' Minh ', 'vi', 'a0000000-0000-4000-8000-000000000004') ->> 'display_name',
  'Minh', 'display name is trimmed');
select is(public.get_bootstrap() ->> 'state', 'Unpaired', 'profile done -> Unpaired');

select throws_ok($$update public.profiles set display_name = 'Hacked'$$, '42501', null,
  'no direct profile writes');
select throws_ok($$insert into public.couples (created_by) values ('aaaaaaaa-0000-4000-8000-00000000000a')$$,
  '42501', null, 'no direct insert into couples');
select throws_ok($$insert into public.couple_members (couple_id, user_id)
  values (gen_random_uuid(), 'aaaaaaaa-0000-4000-8000-00000000000a')$$, '42501', null,
  'no direct insert into couple_members');
select throws_ok('select * from private.couple_invites', '42501', null, 'invite table is not readable');

select set_config('test.a_create', public.create_couple('a0000000-0000-4000-8000-000000000005')::text, true);
select set_config('test.a_code', current_setting('test.a_create')::jsonb ->> 'code', true);
select set_config('test.couple', current_setting('test.a_create')::jsonb ->> 'couple_id', true);
select is(public.get_bootstrap() ->> 'state', 'WaitingPartner', 'creator waits for partner');
select ok(public.get_bootstrap() -> 'invite' ->> 'expires_at' is not null, 'bootstrap exposes invite expiry');
select ok(not (public.get_bootstrap() -> 'invite' ? 'code'), 'bootstrap never exposes the invite code');
select matches(current_setting('test.a_code'), '^[A-HJ-NP-Z2-9]{6}$', 'code uses the unambiguous alphabet');
select is(public.create_couple('a0000000-0000-4000-8000-000000000005'),
  current_setting('test.a_create')::jsonb, 'replaying an operation id returns the same result');
select throws_ok($$select public.rotate_invite(gen_random_uuid(), 'a0000000-0000-4000-8000-000000000005')$$,
  'P0001', 'INVALID_INPUT', 'reusing an operation id for another payload is rejected');
select throws_ok($$select public.create_couple('a0000000-0000-4000-8000-000000000006')$$,
  'P0001', 'ALREADY_PAIRED', 'only one live membership per user');
select throws_ok($$select public.join_couple(current_setting('test.a_code'), 'a0000000-0000-4000-8000-000000000007')$$,
  'P0001', 'ALREADY_PAIRED', 'no self-join');
reset role;

-- ---------------------------------------------------------------- B: join
select pg_temp.login('aaaaaaaa-0000-4000-8000-00000000000b');
select throws_ok($$select public.join_couple(current_setting('test.a_code'), 'b0000000-0000-4000-8000-000000000001')$$,
  'P0001', 'INVALID_INPUT', 'joining requires a profile');
select lives_ok($$select public.upsert_profile('An', 'vi', 'b0000000-0000-4000-8000-000000000002')$$, 'B creates profile');
select is(public.join_couple('ZZZZZZ', 'b0000000-0000-4000-8000-000000000003') ->> 'error',
  'INVITE_INVALID', 'unknown code is rejected');
select is(
  public.join_couple(lower(substr(current_setting('test.a_code'), 1, 3)) || '-' ||
                     lower(substr(current_setting('test.a_code'), 4, 3)),
                     'b0000000-0000-4000-8000-000000000004') ->> 'couple_id',
  current_setting('test.couple'), 'join accepts lowercase and a separator');
select is(public.get_bootstrap() ->> 'state', 'NeedsRelationshipSetup', 'joined couple needs setup');
select is(public.get_bootstrap() -> 'partner' ->> 'display_name', 'Minh', 'partner safe profile visible');
select ok(not (public.get_bootstrap() -> 'partner' ? 'email'), 'partner profile has no email');
select is((select count(*)::int from public.couple_members), 2, 'B sees both memberships of own space');
select is((select count(*)::int from public.profiles), 1, 'B reads only its own profile row directly');
reset role;

select pg_temp.login('aaaaaaaa-0000-4000-8000-00000000000a');
select is(public.get_bootstrap() -> 'partner' ->> 'display_name', 'An', 'A sees partner B');
select throws_ok($$select public.rotate_invite(current_setting('test.couple')::uuid, 'a0000000-0000-4000-8000-000000000008')$$,
  'P0001', 'CONFLICT', 'cannot rotate the invite of an active couple');
reset role;

-- ---------------------------------------------------------------- C: outsider
select pg_temp.login('aaaaaaaa-0000-4000-8000-00000000000c');
select lives_ok($$select public.upsert_profile('Chi', 'vi', 'c0000000-0000-4000-8000-000000000001')$$, 'C creates profile');
select is(public.join_couple(current_setting('test.a_code'), 'c0000000-0000-4000-8000-000000000002') ->> 'error',
  'INVITE_INVALID', 'a consumed code cannot be reused');
select is((select count(*)::int from public.couples), 0, 'outsider sees no couples');
select is((select count(*)::int from public.couple_members), 0, 'outsider sees no memberships');
select is((select count(*)::int from public.profiles where id <> 'aaaaaaaa-0000-4000-8000-00000000000c'), 0,
  'outsider cannot read other profiles');
select throws_ok($$select public.update_relationship(current_setting('test.couple')::uuid, '2023-01-01',
  'Asia/Ho_Chi_Minh', 2, 'c0000000-0000-4000-8000-000000000003')$$, 'P0001', 'FORBIDDEN',
  'outsider cannot update the relationship');
select throws_ok($$select public.disconnect(current_setting('test.couple')::uuid, 'c0000000-0000-4000-8000-000000000004')$$,
  'P0001', 'FORBIDDEN', 'outsider cannot disconnect a couple');
reset role;

-- ---------------------------------------------------------------- D: couple full (defence in depth)
insert into private.couple_invites (couple_id, code_digest, created_by, expires_at)
values (current_setting('test.couple')::uuid, private.invite_digest('FULL22'),
        'aaaaaaaa-0000-4000-8000-00000000000a', now() + interval '1 hour');
select pg_temp.login('aaaaaaaa-0000-4000-8000-00000000000d');
select lives_ok($$select public.upsert_profile('Dung', 'vi', 'd0000000-0000-4000-8000-000000000001')$$, 'D creates profile');
select throws_ok($$select public.join_couple('FULL22', 'd0000000-0000-4000-8000-000000000002')$$,
  'P0001', 'COUPLE_FULL', 'a couple never gets a third member');
reset role;

-- ---------------------------------------------------------------- E/F: expiry + rate limit
select pg_temp.login('aaaaaaaa-0000-4000-8000-00000000000e');
select lives_ok($$select public.upsert_profile('Em', 'en', 'e0000000-0000-4000-8000-000000000001')$$, 'E creates profile');
select set_config('test.e_code', public.create_couple('e0000000-0000-4000-8000-000000000002') ->> 'code', true);
reset role;
update private.couple_invites set expires_at = now() - interval '1 minute'
where couple_id = (select couple_id from public.couple_members
                   where user_id = 'aaaaaaaa-0000-4000-8000-00000000000e' and ended_at is null);

select pg_temp.login('aaaaaaaa-0000-4000-8000-00000000000f');
select lives_ok($$select public.upsert_profile('Phuong', 'vi', 'f0000000-0000-4000-8000-000000000001')$$, 'F creates profile');
select is(public.join_couple(current_setting('test.e_code'), 'f0000000-0000-4000-8000-000000000002') ->> 'error',
  'INVITE_EXPIRED', 'an expired code is rejected');
select is(public.join_couple('BAD', 'f0000000-0000-4000-8000-000000000003') ->> 'error', 'INVITE_INVALID', 'malformed code');
select is(public.join_couple('QQQQQ2', 'f0000000-0000-4000-8000-000000000004') ->> 'error', 'INVITE_INVALID', 'wrong code 3');
select is(public.join_couple('QQQQQ3', 'f0000000-0000-4000-8000-000000000005') ->> 'error', 'INVITE_INVALID', 'wrong code 4');
select is(public.join_couple('QQQQQ4', 'f0000000-0000-4000-8000-000000000006') ->> 'error', 'INVITE_INVALID', 'wrong code 5');
select throws_ok($$select public.join_couple('QQQQQ5', 'f0000000-0000-4000-8000-000000000007')$$,
  'P0001', 'RATE_LIMITED', 'sixth failed attempt within 15 minutes is rate limited');
reset role;

-- ---------------------------------------------------------------- B: relationship setup (LOVE-01)
select pg_temp.login('aaaaaaaa-0000-4000-8000-00000000000b');
select throws_ok($$select public.update_relationship(current_setting('test.couple')::uuid, current_date + 3,
  'Asia/Ho_Chi_Minh', 2, 'b0000000-0000-4000-8000-000000000010')$$, 'P0001', 'INVALID_INPUT', 'future start date rejected');
select throws_ok($$select public.update_relationship(current_setting('test.couple')::uuid, '2023-07-10',
  'EST', 2, 'b0000000-0000-4000-8000-000000000011')$$, 'P0001', 'INVALID_INPUT', 'non-IANA timezone rejected');
select throws_ok($$select public.update_relationship(current_setting('test.couple')::uuid, '2023-07-10',
  'Mars/Olympus_Mons', 2, 'b0000000-0000-4000-8000-000000000012')$$, 'P0001', 'INVALID_INPUT', 'unknown timezone rejected');
select throws_ok($$select public.update_relationship(current_setting('test.couple')::uuid, '2023-07-10',
  'Asia/Ho_Chi_Minh', 1, 'b0000000-0000-4000-8000-000000000013')$$, 'P0001', 'CONFLICT', 'stale version rejected');
select is(public.update_relationship(current_setting('test.couple')::uuid, '2023-07-10', 'Asia/Ho_Chi_Minh', 2,
  'b0000000-0000-4000-8000-000000000014') -> 'couple' ->> 'version', '3', 'setup bumps the version');
select is(public.get_bootstrap() ->> 'state', 'Ready', 'couple is ready after setup');
reset role;

-- ---------------------------------------------------------------- A: disconnect (PAIR-02)
select pg_temp.login('aaaaaaaa-0000-4000-8000-00000000000a');
select is(public.disconnect(current_setting('test.couple')::uuid, 'a0000000-0000-4000-8000-000000000020') ->> 'status',
  'disconnected', 'member can disconnect');
select is(public.get_bootstrap() ->> 'state', 'Unpaired', 'A is unpaired after disconnect');
select is(public.disconnect(current_setting('test.couple')::uuid, 'a0000000-0000-4000-8000-000000000020') ->> 'status',
  'disconnected', 'replaying disconnect returns the stored result');
select isnt(public.create_couple('a0000000-0000-4000-8000-000000000021') ->> 'couple_id',
  current_setting('test.couple'), 'a new space is created; the archived one is never reused');
reset role;

select pg_temp.login('aaaaaaaa-0000-4000-8000-00000000000b');
select is(public.get_bootstrap() ->> 'state', 'Unpaired', 'partner is unpaired after disconnect');
select is((select count(*)::int from public.couples where id = current_setting('test.couple')::uuid), 0,
  'partner loses access to the archived space');
reset role;

select is((select status::text from public.couples where id = current_setting('test.couple')::uuid),
  'disconnected', 'archived space is kept, not deleted');
select is((select count(*)::int from private.mutation_receipts
           where result ? 'code' and result ->> 'couple_id' = current_setting('test.couple')), 0,
  'receipts holding plaintext invite codes are dropped once the code is unusable');

select * from finish();
rollback;
