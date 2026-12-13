#!/usr/bin/env bash
# Seeds a ready couple on the LOCAL stack only (after `supabase db reset`): owner signs up, creates the
# space, partner joins via scripts/e2e-partner.sh, owner sets the start date. Password is read from the
# git-ignored scripts/.env.e2e (E2E_PASSWORD) and never printed.
#
#   scripts/e2e-local-couple.sh <owner_email> <owner_name> <partner_email> <partner_name> <started_on>
set -euo pipefail
cd "$(dirname "$0")/.."
eval "$(supabase status -o env 2>/dev/null | grep -E '^(API_URL|PUBLISHABLE_KEY)=')"
case "$API_URL" in http://127.0.0.1*|http://localhost*) ;; *) echo "local stack only" >&2; exit 1;; esac
PASSWORD=$(sed -n 's/^E2E_PASSWORD=//p' scripts/.env.e2e)
OWNER=${1:?owner email}; OWNER_NAME=${2:?}; PARTNER=${3:?partner email}; PARTNER_NAME=${4:?}; STARTED_ON=${5:?yyyy-mm-dd}

json() { python3 -c "import json,sys; print(json.dumps(dict(zip(sys.argv[1::2], sys.argv[2::2]))))" "$@"; }
api() { curl -sS -H "apikey: $PUBLISHABLE_KEY" -H "Content-Type: application/json" "$@"; }
uuid() { python3 -c "import uuid; print(uuid.uuid4())"; }
field() { python3 -c "import json,sys; print(json.load(sys.stdin).get('$1') or '')"; }

CREDS=$(json email "$OWNER" password "$PASSWORD")
TOKEN=$(api -X POST "$API_URL/auth/v1/signup" -d "$CREDS" | field access_token)
[ -n "$TOKEN" ] || TOKEN=$(api -X POST "$API_URL/auth/v1/token?grant_type=password" -d "$CREDS" | field access_token)
[ -n "$TOKEN" ] || { echo "owner sign-up failed" >&2; exit 1; }
rpc() { api -X POST -H "Authorization: Bearer $TOKEN" "$API_URL/rest/v1/rpc/$1" -d "$2"; }

rpc upsert_profile "$(json p_display_name "$OWNER_NAME" p_locale vi p_operation_id "$(uuid)")" >/dev/null
CREATE=$(rpc create_couple "$(json p_operation_id "$(uuid)")")
CODE=$(echo "$CREATE" | field code); COUPLE=$(echo "$CREATE" | field couple_id)
[ -n "$CODE" ] || { echo "create_couple failed: $(echo "$CREATE" | field message)" >&2; exit 1; }
scripts/e2e-partner.sh "$PARTNER" "$PASSWORD" "$PARTNER_NAME" "$CODE" | grep "bootstrap state"
VERSION=$(rpc get_bootstrap '{}' | python3 -c "import json,sys; print(json.load(sys.stdin)['couple']['version'])")
rpc update_relationship "{\"p_couple_id\":\"$COUPLE\",\"p_started_on\":\"$STARTED_ON\",\"p_timezone\":\"Asia/Ho_Chi_Minh\",\"p_expected_version\":$VERSION,\"p_operation_id\":\"$(uuid)\"}" >/dev/null
echo "owner state: $(rpc get_bootstrap '{}' | field state)"
