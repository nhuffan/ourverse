#!/usr/bin/env bash
# End-to-end check of the media-cleanup Edge Function on the LOCAL stack only. Needs
# `supabase functions serve --env-file supabase/functions/.env` running (MEDIA_CLEANUP_SECRET lives in
# that git-ignored file and is never printed).
#
# Uploads four real objects to diary-media, queues/references them in the database, then checks that
# the function refuses calls without the secret, removes exactly the queued and abandoned objects, and
# keeps a photo that is still published and one queued too recently. Cleans up its fixtures.
#
#   scripts/e2e-media-cleanup.sh
set -euo pipefail
cd "$(dirname "$0")/.."
eval "$(supabase status -o env 2>/dev/null | grep -E '^(API_URL|SERVICE_ROLE_KEY)=')"
case "$API_URL" in http://127.0.0.1*|http://localhost*) ;; *) echo "local stack only" >&2; exit 1;; esac
SECRET=$(sed -n 's/^MEDIA_CLEANUP_SECRET=//p' supabase/functions/.env)
[ ${#SECRET} -ge 32 ] || { echo "MEDIA_CLEANUP_SECRET missing in supabase/functions/.env" >&2; exit 1; }

sql() { docker exec -i supabase_db_Ourverse psql -U postgres -v ON_ERROR_STOP=1 -Atq -c "$1"; }
RUN=$(openssl rand -hex 4)
P="e2e-cleanup-$RUN"
U=aaaaaaaa-e2e0-4000-8000-$(printf '%012d' 1)
C=bbbbbbbb-e2e0-4000-8000-$(printf '%012d' 1)
E=cccccccc-e2e0-4000-8000-$(printf '%012d' 1)
fail=0
check() { if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1 (got $2, want $3)"; fail=1; fi; }
upload() {
  curl -sf -o /dev/null -X POST "$API_URL/storage/v1/object/diary-media/$P/$1" \
    -H "Authorization: Bearer $SERVICE_ROLE_KEY" -H "Content-Type: image/jpeg" --data-binary "e2e $1"
}
exists() { sql "select count(*) from storage.objects where bucket_id = 'diary-media' and name = '$P/$1'"; }
call() { curl -s -o /dev/null -w '%{http_code}' -X POST "$API_URL/functions/v1/media-cleanup" "$@"; }

cleanup() {
  sql "delete from private.media_cleanup where object_path like '$P/%';
       delete from private.pending_media where object_path like '$P/%';
       delete from public.diary_media where entry_id = '$E';
       delete from public.diary_entries where id = '$E';
       delete from public.couple_members where couple_id = '$C';
       delete from private.question_clock where couple_id = '$C';
       delete from public.daily_questions where couple_id = '$C';
       delete from private.couple_invites where couple_id = '$C';
       delete from public.couples where id = '$C';
       delete from public.profiles where id = '$U';
       delete from auth.users where id = '$U';" || true
  curl -s -o /dev/null -X DELETE "$API_URL/storage/v1/object/diary-media" -H "Authorization: Bearer $SERVICE_ROLE_KEY" \
    -H "Content-Type: application/json" -d "{\"prefixes\":[\"$P/queued\",\"$P/abandoned\",\"$P/live\",\"$P/fresh\"]}" || true
}
trap cleanup EXIT

for f in queued abandoned live fresh; do upload "$f"; done
sql "insert into auth.users (id, email, aud, role) values ('$U', 'cleanup-$RUN@test.local', 'authenticated', 'authenticated');
     insert into public.profiles (id, display_name) values ('$U', 'E2E');
     insert into public.couples (id, status, started_on, timezone, created_by) values ('$C', 'active', '2026-01-01', 'UTC', '$U');
     insert into public.couple_members (couple_id, user_id) values ('$C', '$U');
     insert into public.diary_entries (id, couple_id, author_id, content, memory_date) values ('$E', '$C', '$U', 'e2e', '2026-02-01');
     insert into public.diary_media (id, entry_id, object_path, sort_order, width, height, byte_size, mime_type)
       values (gen_random_uuid(), '$E', '$P/live', 0, 10, 10, 10, 'image/jpeg');
     insert into private.pending_media (id, entry_id, couple_id, author_id, object_path, width, height, byte_size, mime_type, created_at, expires_at)
       values (gen_random_uuid(), gen_random_uuid(), '$C', '$U', '$P/abandoned', 10, 10, 10, 'image/jpeg', now() - interval '2 days', now() - interval '1 day');
     insert into private.media_cleanup (object_path, requested_by, reason, queued_at) values
       ('$P/queued', null, 'account_deleted', now() - interval '1 hour'),
       ('$P/live', '$U', 'media_removed', now() - interval '1 hour'),
       ('$P/fresh', '$U', 'entry_deleted', now());"
for f in queued abandoned live fresh; do check "uploaded $f" "$(exists $f)" 1; done

check "no secret is refused" "$(call)" 401
check "wrong secret is refused" "$(call -H "Authorization: Bearer $(openssl rand -hex 32)")" 401
check "a user's service key is not the secret" "$(call -H "Authorization: Bearer $SERVICE_ROLE_KEY")" 401
check "GET is refused" "$(curl -s -o /dev/null -w '%{http_code}' "$API_URL/functions/v1/media-cleanup")" 405
for f in queued abandoned live fresh; do check "$f still there after refused calls" "$(exists $f)" 1; done

check "run with the secret" "$(call -H "Authorization: Bearer $SECRET")" 200
check "queued object removed" "$(exists queued)" 0
check "abandoned upload removed" "$(exists abandoned)" 0
check "published photo kept" "$(exists live)" 1
check "freshly queued object kept" "$(exists fresh)" 1
check "queue rows cleared for removed objects" \
  "$(sql "select count(*) from private.media_cleanup where object_path in ('$P/queued', '$P/abandoned')")" 0
check "queue rows kept for skipped objects" \
  "$(sql "select count(*) from private.media_cleanup where object_path in ('$P/live', '$P/fresh')")" 2
check "second run is a no-op" "$(call -H "Authorization: Bearer $SECRET")" 200

[ $fail -eq 0 ] && echo "PASS" || { echo "FAILED"; exit 1; }
