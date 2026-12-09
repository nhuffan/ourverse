#!/usr/bin/env bash
# Local-only E2E helper: plays "the partner" against the LOCAL Supabase stack.
# Signs in via email OTP (code read from local Mailpit), creates a profile and joins with an invite code.
# Usage: scripts/e2e-partner.sh <email> <display_name> <invite_code>
set -euo pipefail
cd "$(dirname "$0")/.."

EMAIL=${1:?email}; NAME=${2:?display name}; CODE=${3:?invite code}
eval "$(supabase status -o env | grep -E '^(API_URL|PUBLISHABLE_KEY)=')"
MAILPIT=${MAILPIT_URL:-http://127.0.0.1:55424}
case "$API_URL" in http://127.0.0.1:*|http://localhost:*) ;; *) echo "refusing: not a local stack" >&2; exit 1;; esac

json() { python3 -c "import json,sys; print(json.dumps(dict(zip(sys.argv[1::2], sys.argv[2::2]))))" "$@"; }
api() { curl -sS -H "apikey: $PUBLISHABLE_KEY" -H "Content-Type: application/json" "$@"; }

curl -sS -X DELETE "$MAILPIT/api/v1/search?query=to:$EMAIL" >/dev/null || true
SENT=$(api -X POST "$API_URL/auth/v1/otp" -d "{\"email\":\"$EMAIL\",\"create_user\":true}")
[ "$SENT" = "{}" ] || { echo "OTP request failed: $SENT" >&2; exit 1; }

OTP=""
for _ in $(seq 1 60); do
  ID=$(curl -sS "$MAILPIT/api/v1/search?query=to:$EMAIL" | python3 -c "import json,sys; m=json.load(sys.stdin)['messages']; print(m[0]['ID'] if m else '')")
  if [ -n "$ID" ]; then
    OTP=$(curl -sS "$MAILPIT/api/v1/message/$ID" | python3 -c "import json,sys,re; print(re.findall(r'\b\d{6}\b', json.load(sys.stdin)['Text'])[0])")
    break
  fi
  sleep 0.5
done
[ -n "$OTP" ] || { echo "no OTP email for $EMAIL" >&2; exit 1; }

TOKEN=$(api -X POST "$API_URL/auth/v1/verify" -d "$(json type email email "$EMAIL" token "$OTP")" \
  | python3 -c "import json,sys; print(json.load(sys.stdin)['access_token'])")
rpc() { api -X POST -H "Authorization: Bearer $TOKEN" "$API_URL/rest/v1/rpc/$1" -d "$2"; echo; }

uuid() { python3 -c "import uuid; print(uuid.uuid4())"; }
echo "upsert_profile: $(rpc upsert_profile "$(json p_display_name "$NAME" p_locale vi p_operation_id "$(uuid)")")"
echo "join_couple:    $(rpc join_couple "$(json p_code "$CODE" p_operation_id "$(uuid)")")"
echo "bootstrap state: $(rpc get_bootstrap '{}' | python3 -c "import json,sys; print(json.load(sys.stdin).get('state'))")"
