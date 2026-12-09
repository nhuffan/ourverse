#!/usr/bin/env bash
# E2E helper that plays "the partner": signs up (or signs in) with email + password, creates a profile
# and joins with an invite code. Uses only the public API + publishable key, exactly like the apps.
#
#   scripts/e2e-partner.sh [--remote] <email> <password> <display_name> <invite_code>
#
# Default target is the local stack; --remote targets the hosted DEV project (never production).
set -euo pipefail
cd "$(dirname "$0")/.."
REMOTE_REF="fosfocygposikswshpfy" # ourverse-dev

if [ "${1:-}" = "--remote" ]; then
  shift
  API_URL="https://${REMOTE_REF}.supabase.co"
  PUBLISHABLE_KEY=$(supabase projects api-keys --project-ref "$REMOTE_REF" -o json 2>/dev/null | python3 -c '
import json, sys
print([k["api_key"] for k in json.load(sys.stdin) if k.get("type") == "publishable" and not k.get("disabled")][0])')
else
  eval "$(supabase status -o env 2>/dev/null | grep -E '^(API_URL|PUBLISHABLE_KEY)=')"
fi
EMAIL=${1:?email}; PASSWORD=${2:?password}; NAME=${3:?display name}; CODE=${4:?invite code}

json() { python3 -c "import json,sys; print(json.dumps(dict(zip(sys.argv[1::2], sys.argv[2::2]))))" "$@"; }
api() { curl -sS -H "apikey: $PUBLISHABLE_KEY" -H "Content-Type: application/json" "$@"; }
token() { python3 -c "import json,sys; print(json.load(sys.stdin).get('access_token') or '')"; }

CREDS=$(json email "$EMAIL" password "$PASSWORD")
TOKEN=$(api -X POST "$API_URL/auth/v1/token?grant_type=password" -d "$CREDS" | token)
if [ -z "$TOKEN" ]; then
  TOKEN=$(api -X POST "$API_URL/auth/v1/signup" -d "$CREDS" | token)
fi
[ -n "$TOKEN" ] || { echo "could not sign in or sign up $EMAIL" >&2; exit 1; }

rpc() { api -X POST -H "Authorization: Bearer $TOKEN" "$API_URL/rest/v1/rpc/$1" -d "$2"; echo; }
uuid() { python3 -c "import uuid; print(uuid.uuid4())"; }
echo "upsert_profile: $(rpc upsert_profile "$(json p_display_name "$NAME" p_locale vi p_operation_id "$(uuid)")")"
echo "join_couple:    $(rpc join_couple "$(json p_code "$CODE" p_operation_id "$(uuid)")")"
echo "bootstrap state: $(rpc get_bootstrap '{}' | python3 -c "import json,sys; print(json.load(sys.stdin).get('state'))")"
