#!/usr/bin/env bash
# Spec §10 concurrency check for daily questions against the LOCAL stack (never hosted):
#   1. both members fetch "today" at the same time  -> exactly one assignment, identical id
#   2. both members submit their answers at the same time -> revealed exactly once, both answers kept
# Session A holds its transaction open for 2 s; session B starts 0.5 s later and must wait on the row
# lock instead of reading stale state. Fixture rows are committed and removed again at the end.
set -euo pipefail
DB="${DB_CONTAINER:-supabase_db_Ourverse}"
psql_() { docker exec -i "$DB" psql -U postgres -v ON_ERROR_STOP=1 -At -q "$@"; }

A=11111111-0000-4000-8000-00000000000a
B=11111111-0000-4000-8000-00000000000b
C=22222222-0000-4000-8000-0000000000ab

cleanup() {
  psql_ >/dev/null <<SQL
delete from private.question_answers where author_id in ('$A', '$B');
delete from public.daily_questions where couple_id = '$C';
delete from private.question_clock where couple_id = '$C';
delete from private.mutation_receipts where user_id in ('$A', '$B');
delete from public.couple_members where couple_id = '$C';
delete from public.couples where id = '$C';
delete from public.profiles where id in ('$A', '$B');
delete from auth.users where id in ('$A', '$B');
SQL
}
cleanup
trap cleanup EXIT

psql_ >/dev/null <<SQL
insert into auth.users (id, email, aud, role) values
  ('$A', 'cc-a@test.local', 'authenticated', 'authenticated'), ('$B', 'cc-b@test.local', 'authenticated', 'authenticated');
insert into public.profiles (id, display_name) values ('$A', 'A'), ('$B', 'B');
insert into public.couples (id, status, started_on, timezone, created_by) values ('$C', 'active', '2026-01-01', 'Asia/Ho_Chi_Minh', '$A');
insert into public.couple_members (couple_id, user_id) values ('$C', '$A'), ('$C', '$B');
SQL

as_user() { # $1 uid, $2 sql, $3 hold seconds
  psql_ <<SQL
begin;
select set_config('request.jwt.claims', json_build_object('sub', '$1', 'role', 'authenticated')::text, true);
set local role authenticated;
$2;
select pg_sleep($3);
commit;
SQL
}

# 1. simultaneous first fetch
as_user "$A" "select public.get_daily_question() -> 'question' ->> 'id'" 2 > /tmp/cc_a1 &
sleep 0.5
as_user "$B" "select public.get_daily_question() -> 'question' ->> 'id'" 0 > /tmp/cc_b1 &
wait
ID_A=$(grep -E '^[0-9a-f-]{36}$' /tmp/cc_a1); ID_B=$(grep -E '^[0-9a-f-]{36}$' /tmp/cc_b1)
ROWS=$(psql_ -c "select count(*) from public.daily_questions where couple_id = '$C'")
[ "$ID_A" = "$ID_B" ] && [ "$ROWS" = "1" ] && echo "PASS concurrent fetch: one assignment, identical id" \
  || { echo "FAIL concurrent fetch: a=$ID_A b=$ID_B rows=$ROWS"; exit 1; }

# 2. simultaneous answers
as_user "$A" "select public.submit_answer('$ID_A', 'answer A', null, gen_random_uuid()) -> 'question' ->> 'revealed'" 2 > /tmp/cc_a2 &
sleep 0.5
as_user "$B" "select public.submit_answer('$ID_A', 'answer B', null, gen_random_uuid()) -> 'question' ->> 'revealed'" 0 > /tmp/cc_b2 &
wait
STATE=$(psql_ -c "select (revealed_at is not null)::text || ',' || (select count(*) from private.question_answers a where a.daily_question_id = d.id)
                  from public.daily_questions d where d.id = '$ID_A'")
REV_B=$(grep -E '^(true|false)$' /tmp/cc_b2)
[ "$STATE" = "true,2" ] && [ "$REV_B" = "true" ] && echo "PASS concurrent answers: revealed once with both answers" \
  || { echo "FAIL concurrent answers: state=$STATE second_caller_revealed=$REV_B"; exit 1; }
rm -f /tmp/cc_a1 /tmp/cc_b1 /tmp/cc_a2 /tmp/cc_b2
