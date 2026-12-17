-- Private avatar (AUTH-02, D-017): RPC privileges, upload slots, object checks, who can read the image,
-- replace/remove queue the old image, slot cap, cleanup job never removes a live avatar, account deletion.
begin;
select no_plan();

-- ---------------------------------------------------------------- fixtures (as postgres)
insert into auth.users (id, email, aud, role) values
  ('aaaaaaaa-7000-4000-8000-00000000000a', 'va@test.local', 'authenticated', 'authenticated'),
  ('aaaaaaaa-7000-4000-8000-00000000000b', 'vb@test.local', 'authenticated', 'authenticated'),
  ('aaaaaaaa-7000-4000-8000-00000000000c', 'vc@test.local', 'authenticated', 'authenticated'),
  ('aaaaaaaa-7000-4000-8000-00000000000d', 'vd@test.local', 'authenticated', 'authenticated');
insert into public.profiles (id, display_name) values
  ('aaaaaaaa-7000-4000-8000-00000000000a', 'A'), ('aaaaaaaa-7000-4000-8000-00000000000b', 'B'),
  ('aaaaaaaa-7000-4000-8000-00000000000c', 'C');
insert into public.couples (id, status, started_on, timezone, created_by) values
  ('bbbbbbbb-7000-4000-8000-0000000000ab', 'active', '2026-01-01', 'UTC', 'aaaaaaaa-7000-4000-8000-00000000000a');
insert into public.couple_members (couple_id, user_id) values
  ('bbbbbbbb-7000-4000-8000-0000000000ab', 'aaaaaaaa-7000-4000-8000-00000000000a'),
  ('bbbbbbbb-7000-4000-8000-0000000000ab', 'aaaaaaaa-7000-4000-8000-00000000000b');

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
create function pg_temp.upload(p_path text, p_size integer default 40000, p_mime text default 'image/jpeg')
returns void language sql as $$
  insert into storage.objects (bucket_id, name, owner, metadata)
  values ('diary-media', p_path, auth.uid(), jsonb_build_object('size', p_size, 'mimetype', p_mime));
$$;
create function pg_temp.visible(p_path text) returns integer language sql as $$
  select count(*)::int from storage.objects where bucket_id = 'diary-media' and name = p_path;
$$;

-- ---------------------------------------------------------------- privileges
select is(
  (select count(*)::int from pg_proc p join pg_namespace n on n.oid = p.pronamespace
   where n.nspname = 'public' and p.proname in ('prepare_avatar', 'set_avatar', 'remove_avatar')
     and has_function_privilege('anon', p.oid, 'execute')),
  0, 'anon cannot execute any avatar RPC');
select is(
  (select count(*)::int from pg_proc p join pg_namespace n on n.oid = p.pronamespace
   where n.nspname = 'public' and p.proname in ('prepare_avatar', 'set_avatar', 'remove_avatar')
     and has_function_privilege('authenticated', p.oid, 'execute')),
  3, 'authenticated can execute the 3 avatar RPCs');
select is(has_table_privilege('authenticated', 'private.pending_avatars', 'select'), false, 'slots are not readable');

-- ---------------------------------------------------------------- prepare
select pg_temp.login('aaaaaaaa-7000-4000-8000-00000000000a');
select set_config('test.p1', public.prepare_avatar('11111111-7000-4000-8000-000000000001') ->> 'path', true);
select matches(current_setting('test.p1'), '^avatars/aaaaaaaa-7000-4000-8000-00000000000a/[0-9a-f-]{36}\.jpg$',
  'the slot path is under the caller''s own folder');
select is(public.prepare_avatar('11111111-7000-4000-8000-000000000001') ->> 'path', current_setting('test.p1'),
  'a retried operation returns the same slot');

-- ---------------------------------------------------------------- upload
select pg_temp.login('aaaaaaaa-7000-4000-8000-00000000000c');
select throws_ok(format('select pg_temp.upload(%L)', current_setting('test.p1')), '42501', null,
  'an outsider cannot upload into someone else''s slot');
select pg_temp.login('aaaaaaaa-7000-4000-8000-00000000000a');
select throws_ok($$select pg_temp.upload('avatars/aaaaaaaa-7000-4000-8000-00000000000a/no-slot.jpg')$$, '42501', null,
  'no upload without a slot, even in the own folder');
select is(pg_temp.err(format('select public.set_avatar(%L, %L)', current_setting('test.p1'), '11111111-7000-4000-8000-000000000002')),
  'INVALID_INPUT:AVATAR_MISSING', 'set_avatar needs the uploaded object');
select lives_ok(format('select pg_temp.upload(%L)', current_setting('test.p1')), 'A uploads into its slot');

-- Wrong type and oversized objects are refused.
select set_config('test.png', public.prepare_avatar('11111111-7000-4000-8000-000000000003') ->> 'path', true);
select lives_ok(format('select pg_temp.upload(%L, 1000, %L)', current_setting('test.png'), 'image/png'), 'a PNG can be stored');
select is(pg_temp.err(format('select public.set_avatar(%L, %L)', current_setting('test.png'), '11111111-7000-4000-8000-000000000004')),
  'INVALID_INPUT:AVATAR_TYPE', 'only JPEG avatars are accepted');
select set_config('test.big', public.prepare_avatar('11111111-7000-4000-8000-000000000005') ->> 'path', true);
select lives_ok(format('select pg_temp.upload(%L, 1048577)', current_setting('test.big')), 'an oversized JPEG can be stored');
select is(pg_temp.err(format('select public.set_avatar(%L, %L)', current_setting('test.big'), '11111111-7000-4000-8000-000000000006')),
  'INVALID_INPUT:AVATAR_TYPE', 'avatars over 1 MB are refused');

-- Slot cap: three live slots (p1, png, big) are the maximum.
select is(pg_temp.err($$select public.prepare_avatar('11111111-7000-4000-8000-000000000007')$$),
  'RATE_LIMITED:AVATAR_SLOTS', 'a fourth live slot is refused');

-- Someone else's slot cannot be claimed.
select pg_temp.login('aaaaaaaa-7000-4000-8000-00000000000b');
select is(pg_temp.err(format('select public.set_avatar(%L, %L)', current_setting('test.p1'), '22222222-7000-4000-8000-000000000001')),
  'INVALID_INPUT:AVATAR_INVALID', 'B cannot set A''s uploaded image as its own avatar');

-- ---------------------------------------------------------------- set
select pg_temp.login('aaaaaaaa-7000-4000-8000-00000000000a');
select is(public.set_avatar(current_setting('test.p1'), '11111111-7000-4000-8000-000000000008') ->> 'avatar_path',
  current_setting('test.p1'), 'set_avatar returns the profile with the new avatar');
select is((public.get_bootstrap() -> 'profile' ->> 'avatar_path'), current_setting('test.p1'), 'bootstrap shows it');
select is(pg_temp.visible(current_setting('test.p1')), 1, 'the owner can read the avatar');

select pg_temp.login('aaaaaaaa-7000-4000-8000-00000000000b');
select is((public.get_bootstrap() -> 'partner' ->> 'avatar_path'), current_setting('test.p1'), 'the partner sees the path');
select is(pg_temp.visible(current_setting('test.p1')), 1, 'the partner can read the avatar');
select is(pg_temp.visible(current_setting('test.png')), 0, 'the partner cannot read a pending upload');
-- A DELETE the policies do not allow either matches nothing or is refused; only the outcome matters.
select pg_temp.err(format('delete from storage.objects where name = %L', current_setting('test.p1')));
reset role;
select is((select count(*)::int from storage.objects where name = current_setting('test.p1')), 1, 'the avatar is still there');

select pg_temp.login('aaaaaaaa-7000-4000-8000-00000000000c');
select is(pg_temp.visible(current_setting('test.p1')), 0, 'an outsider cannot read the avatar');

-- ---------------------------------------------------------------- replace
select pg_temp.login('aaaaaaaa-7000-4000-8000-00000000000a');
-- Expire the two refused slots so a new one fits under the cap.
reset role;
update private.pending_avatars set expires_at = now() - interval '1 minute'
where object_path in (current_setting('test.png'), current_setting('test.big'));
select pg_temp.login('aaaaaaaa-7000-4000-8000-00000000000a');
select set_config('test.p2', public.prepare_avatar('11111111-7000-4000-8000-000000000009') ->> 'path', true);
reset role;
select is((select count(*)::int from private.pending_avatars where object_path in (current_setting('test.png'), current_setting('test.big'))),
  0, 'expired slots are dropped when a new slot is prepared');
select is((select array_agg(reason order by object_path) from private.media_cleanup
           where object_path in (current_setting('test.png'), current_setting('test.big'))),
  array['pending_expired', 'pending_expired'], '... and their uploads are queued for removal');
select pg_temp.login('aaaaaaaa-7000-4000-8000-00000000000a');
select lives_ok(format('select pg_temp.upload(%L)', current_setting('test.p2')), 'A uploads a new image');
select is(public.set_avatar(current_setting('test.p2'), '11111111-7000-4000-8000-00000000000a') ->> 'avatar_path',
  current_setting('test.p2'), 'A replaces the avatar');
reset role;
select is((select reason from private.media_cleanup where object_path = current_setting('test.p1')), 'avatar_replaced',
  'the old image is queued for removal');
select pg_temp.login('aaaaaaaa-7000-4000-8000-00000000000b');
select is(pg_temp.visible(current_setting('test.p1')), 0, 'the partner can no longer read the old image');
select is(pg_temp.visible(current_setting('test.p2')), 1, 'the partner reads the new image');

-- ---------------------------------------------------------------- cleanup job never takes a live avatar
reset role;
insert into private.media_cleanup (object_path, requested_by, reason, queued_at)
values (current_setting('test.p2'), null, 'avatar_removed', now() - interval '1 hour');
update private.media_cleanup set queued_at = now() - interval '1 hour' where object_path = current_setting('test.p1');
set local role service_role;
select ok(current_setting('test.p1') = any (select object_path from public.media_cleanup_claim(100)),
  'the replaced image is handed to the cleanup job');
select ok(not (current_setting('test.p2') = any (select object_path from public.media_cleanup_claim(100))),
  'the live avatar is never handed out, even if queued');
reset role;
delete from private.media_cleanup where object_path = current_setting('test.p2');

-- ---------------------------------------------------------------- remove
select pg_temp.login('aaaaaaaa-7000-4000-8000-00000000000a');
select is(public.remove_avatar('11111111-7000-4000-8000-00000000000b') -> 'avatar_path', 'null'::jsonb,
  'remove_avatar clears the avatar');
select is(public.remove_avatar('11111111-7000-4000-8000-00000000000b') -> 'avatar_path', 'null'::jsonb,
  'a retried remove returns the same result');
reset role;
select is((select reason from private.media_cleanup where object_path = current_setting('test.p2')), 'avatar_removed',
  'the removed image is queued');

-- ---------------------------------------------------------------- disconnect revokes partner access
select pg_temp.login('aaaaaaaa-7000-4000-8000-00000000000a');
select set_config('test.p3', public.prepare_avatar('11111111-7000-4000-8000-00000000000c') ->> 'path', true);
select lives_ok(format('select pg_temp.upload(%L)', current_setting('test.p3')), 'A uploads a third image');
select lives_ok(format('select public.set_avatar(%L, %L)', current_setting('test.p3'), '11111111-7000-4000-8000-00000000000d'),
  'A sets it');
reset role;
update public.couple_members set ended_at = now() where couple_id = 'bbbbbbbb-7000-4000-8000-0000000000ab';
update public.couples set status = 'disconnected', disconnected_at = now() where id = 'bbbbbbbb-7000-4000-8000-0000000000ab';
select pg_temp.login('aaaaaaaa-7000-4000-8000-00000000000b');
select is(pg_temp.visible(current_setting('test.p3')), 0, 'after disconnect the former partner cannot read it');
select pg_temp.login('aaaaaaaa-7000-4000-8000-00000000000a');
select is(pg_temp.visible(current_setting('test.p3')), 1, 'the owner still can');

-- ---------------------------------------------------------------- constraint and account deletion
reset role;
select throws_ok($$update public.profiles set avatar_path = 'avatars/aaaaaaaa-7000-4000-8000-00000000000b/x.jpg'
                  where id = 'aaaaaaaa-7000-4000-8000-00000000000a'$$, '23514', null,
  'a profile cannot point at another user''s folder');
select pg_temp.login('aaaaaaaa-7000-4000-8000-00000000000a');
select set_config('test.p4', public.prepare_avatar('11111111-7000-4000-8000-00000000000e') ->> 'path', true);
select lives_ok($$select public.delete_account('DELETE_MY_ACCOUNT')$$, 'A deletes the account');
reset role;
select is((select array_agg(reason order by object_path) from private.media_cleanup
           where object_path in (current_setting('test.p3'), current_setting('test.p4'))),
  array['account_deleted', 'account_deleted'], 'the avatar and the open slot are queued on account deletion');
select is((select count(*)::int from private.pending_avatars where object_path = current_setting('test.p4')), 0,
  'the slot is gone with the profile');

-- A user without a profile cannot get a slot.
select pg_temp.login('aaaaaaaa-7000-4000-8000-00000000000d');
select is(pg_temp.err($$select public.prepare_avatar('44444444-7000-4000-8000-000000000001')$$),
  'INVALID_INPUT:PROFILE_REQUIRED', 'a profile is required');

select * from finish();
rollback;
