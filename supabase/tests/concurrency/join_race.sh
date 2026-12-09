#!/usr/bin/env bash
# PAIR-01: two users claim the same invite at the same time -> exactly one winner.
# Runs against the local Supabase DB container. Creates throwaway users and removes them afterwards.
set -euo pipefail
DB_CONTAINER="${DB_CONTAINER:-supabase_db_Ourverse}"
psql_() { docker exec -i "$DB_CONTAINER" psql -U postgres -d postgres -X -q -t -A -v ON_ERROR_STOP=1 "$@"; }

A=$(uuidgen | tr A-Z a-z); B=$(uuidgen | tr A-Z a-z); C=$(uuidgen | tr A-Z a-z)
cleanup() {
  psql_ <<SQL >/dev/null
delete from private.mutation_receipts where user_id in ('$A','$B','$C');
delete from private.couple_invites where created_by in ('$A','$B','$C');
delete from public.couple_members where user_id in ('$A','$B','$C');
delete from public.couples where created_by in ('$A','$B','$C');
delete from public.profiles where id in ('$A','$B','$C');
delete from auth.users where id in ('$A','$B','$C');
SQL
}
trap cleanup EXIT

as_user() { # uid, sql
  printf "begin; select set_config('request.jwt.claims', '{\"sub\":\"%s\",\"role\":\"authenticated\"}', true); set local role authenticated; %s commit;\n" "$1" "$2"
}

psql_ <<SQL >/dev/null
insert into auth.users (id, email, aud, role) values
  ('$A','race-a@test.local','authenticated','authenticated'),
  ('$B','race-b@test.local','authenticated','authenticated'),
  ('$C','race-c@test.local','authenticated','authenticated');
SQL
for U in $A $B $C; do as_user "$U" "select public.upsert_profile('Race', 'vi', gen_random_uuid());" | psql_ >/dev/null; done
CODE=$(as_user "$A" "select public.create_couple(gen_random_uuid()) ->> 'code';" | psql_ | grep -E '^[A-Z0-9]{6}$')

# B holds the invite row lock for 2s; C arrives meanwhile and must wait, then lose.
(as_user "$B" "select coalesce(public.join_couple('$CODE', gen_random_uuid()) ->> 'error', 'JOINED'); select pg_sleep(2);" | psql_ 2>&1 | grep -E "^(JOINED|INVITE_|COUPLE_|ALREADY|ERROR)" | head -1 > /tmp/race_b.txt) &
sleep 0.5
(as_user "$C" "select coalesce(public.join_couple('$CODE', gen_random_uuid()) ->> 'error', 'JOINED');" | psql_ 2>&1 | grep -E "^(JOINED|INVITE_|COUPLE_|ALREADY|ERROR)" | head -1 > /tmp/race_c.txt) &
wait

RB=$(cat /tmp/race_b.txt); RC=$(cat /tmp/race_c.txt)
MEMBERS=$(psql_ -c "select count(*) from public.couple_members m join public.couple_members a on a.couple_id = m.couple_id where a.user_id = '$A' and m.ended_at is null;")
echo "B: $RB | C: $RC | live members: $MEMBERS"
if [[ "$RB" == "JOINED" && "$RC" == "INVITE_INVALID" && "$MEMBERS" == "2" ]]; then
  echo "PASS: exactly one winner"
else
  echo "FAIL"; exit 1
fi
