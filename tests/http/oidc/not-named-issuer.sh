#!/usr/bin/env bash
set -euo pipefail

# The provider issues tokens only for an agent whose WebID names it as its solid:oidcIssuer: a resource server would
# refuse any other. The secretary's WebID names no issuer, so its certificate gets access_denied, back at the client.

source "${HTTP_TEST_ROOT}/oidc/lib.sh"

answer=$(authorize "$SECRETARY_CERT_FILE" "$SECRETARY_CERT_PWD" "$ADMIN_BASE_URL")
echo "DEBUG: authorize as the secretary: $answer"
[ "$(query_param "${answer#* }" error)" = "access_denied" ] || { echo "A WebID that does not name the provider got a code"; exit 1; }

# and an anonymous browser asked to sign in silently is told it is not logged in

answer=$(authorize "" "" "$ADMIN_BASE_URL" --data-urlencode "prompt=none")
echo "DEBUG: authorize anonymously, silently: $answer"
[ "$(query_param "${answer#* }" error)" = "login_required" ] || { echo "An anonymous silent sign-in was not answered login_required"; exit 1; }

# an address that is not the client's own is not redirected to at all

status=$(curl -k -s -G -o /dev/null -w "%{http_code}" -E "$OWNER_CERT_FILE":"$OWNER_CERT_PWD" \
  --data-urlencode "response_type=code" \
  --data-urlencode "client_id=${ADMIN_BASE_URL}oidc/client" \
  --data-urlencode "redirect_uri=https://evil.example/callback" \
  --data-urlencode "scope=openid webid" \
  --data-urlencode "code_challenge=abc" \
  --data-urlencode "code_challenge_method=S256" \
  "${END_USER_BASE_URL}oidc/authorize")
echo "DEBUG: foreign redirect URI: $status"
[ "$status" = "$STATUS_BAD_REQUEST" ] || { echo "A redirect URI that is not the client's was not refused: $status"; exit 1; }
