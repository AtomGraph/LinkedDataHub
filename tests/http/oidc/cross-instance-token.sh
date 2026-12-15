#!/usr/bin/env bash
set -euo pipefail

initialize_dataset "$END_USER_BASE_URL" "$TMP_END_USER_DATASET" "$END_USER_ENDPOINT_URL"
initialize_dataset "$ADMIN_BASE_URL" "$TMP_ADMIN_DATASET" "$ADMIN_ENDPOINT_URL"
purge_cache "$END_USER_VARNISH_SERVICE"
purge_cache "$ADMIN_VARNISH_SERVICE"
purge_cache "$FRONTEND_VARNISH_SERVICE"

# Federation by token: the owner of another instance B edits a document on this instance A as B's owner, with a token
# B's provider issued to a page of A's (A's admin page, a client B's provider shows its owner once for consent). A
# verifies the token by B's provider's keys, found from the token's issuer, and trusts that issuer because the owner's
# WebID names it. Neither instance proxies or delegates anything: the write is B's owner's own. The token is not ambient,
# so its write from any origin goes through, where the same write by a certificate from that origin is refused.
#
# The direction is B to A because B's container cannot reach A's provider: A's root dataspace is https://localhost:4443/,
# and localhost is B's own loopback there.

ISSUER_BASE="$REMOTE_END_USER_BASE_URL"
source "${HTTP_TEST_ROOT}/oidc/lib.sh"

remote_owner=$(webid-uri.sh "$REMOTE_OWNER_CERT_FILE")
echo "DEBUG: B's owner: $remote_owner"

item=$(ldh create item \
  -c "$OWNER_CERT_KEYSTORE" \
  -p "$OWNER_CERT_PWD" \
  --title "Token write target" \
  --slug "token-write-$(date +%s)" \
  --container "$END_USER_BASE_URL")
echo "DEBUG: document on A: $item"

ldh admin create authorization \
  -c "$OWNER_CERT_KEYSTORE" \
  -p "$OWNER_CERT_PWD" \
  --label "B's owner may edit the token write target" \
  --agent "$remote_owner" \
  --to "$item" \
  --read \
  --write \
  "$ADMIN_BASE_URL" > /dev/null

key=$(mktemp)
$DPOP keygen "$key"

# A's admin page is a foreign client to B's provider: consent once, then sign in

answer=$(authorize "$REMOTE_OWNER_CERT_FILE" "$OWNER_CERT_PWD" "$ADMIN_BASE_URL" --data-urlencode "prompt=none")
echo "DEBUG: silent sign-in: $answer"
if [ "$(query_param "${answer#* }" error)" = "consent_required" ]; then
    page=$(curl -k -s -G -E "$REMOTE_OWNER_CERT_FILE":"$OWNER_CERT_PWD" \
      --data-urlencode "response_type=code" \
      --data-urlencode "client_id=${ADMIN_BASE_URL}oidc/client" \
      --data-urlencode "redirect_uri=${ADMIN_BASE_URL}${CALLBACK_PATH}" \
      --data-urlencode "scope=openid webid" \
      --data-urlencode "code_challenge=$($DPOP pkce | sed -n 2p)" \
      --data-urlencode "code_challenge_method=S256" \
      "${ISSUER_BASE}oidc/authorize")
    interaction=$(grep -o 'name="interaction" value="[^"]*"' <<< "$page" | sed 's/.*value="//; s/"$//')
    redirect=$(curl -k -s -o /dev/null -w "%{redirect_url}" -E "$REMOTE_OWNER_CERT_FILE":"$OWNER_CERT_PWD" \
      --data-urlencode "interaction=$interaction" --data-urlencode "decision=allow" "${ISSUER_BASE}oidc/authorize")
    echo "DEBUG: consented: $redirect"
    answer=$(authorize "$REMOTE_OWNER_CERT_FILE" "$OWNER_CERT_PWD" "$ADMIN_BASE_URL" --data-urlencode "prompt=none")
fi
tokens=$(redeem "$key" "$ADMIN_BASE_URL" "$(query_param "${answer#* }" code)")
echo "DEBUG: tokens: $tokens"
token=$(json_field "$tokens" access_token)
[ -n "$token" ] || { echo "No token for A's page"; exit 1; }
[ "$($DPOP claim "$token" iss)" = "$REMOTE_END_USER_BASE_URL" ] || { echo "The token is not B's provider's"; exit 1; }

# the write, by the token alone, from A's admin page

tag=$(etag "$item" "$OWNER_CERT_FILE" "$OWNER_CERT_PWD" "application/rdf+xml")
status=$(with_token "$key" "$token" PATCH "$item" \
  -H "Origin: ${ADMIN_BASE_URL%/}" \
  -H "Content-Type: application/sparql-update" \
  -H "Accept: application/rdf+xml" \
  -H "If-Match: $tag" \
  --data-binary "INSERT DATA { <${item}> <http://purl.org/dc/terms/description> \"Written by token\" }")
echo "DEBUG: PATCH by token - Expected: $STATUS_NO_CONTENT  Got: $status"
[ "$status" = "$STATUS_NO_CONTENT" ] || { echo "The token's write was refused"; exit 1; }

served=$(curl -k -f -s -E "$OWNER_CERT_FILE":"$OWNER_CERT_PWD" -H "Accept: application/n-triples" "$item")
grep -q "Written by token" <<< "$served" || { echo "The token's write did not land on A"; exit 1; }

# from any origin, the token's write goes through; a certificate's from there does not

tag=$(etag "$item" "$OWNER_CERT_FILE" "$OWNER_CERT_PWD" "application/rdf+xml")
status=$(with_token "$key" "$token" PATCH "$item" \
  -H "Origin: https://evil.example" \
  -H "Content-Type: application/sparql-update" \
  -H "Accept: application/rdf+xml" \
  -H "If-Match: $tag" \
  --data-binary "INSERT DATA { <${item}> <http://purl.org/dc/terms/description> \"Written by token from anywhere\" }")
echo "DEBUG: PATCH by token from another origin: $status"
[ "$status" = "$STATUS_NO_CONTENT" ] || { echo "The token's write from another origin was refused"; exit 1; }

status=$(curl -k -s -o /dev/null -w "%{http_code}" -X PATCH -E "$OWNER_CERT_FILE":"$OWNER_CERT_PWD" \
  -H "Origin: https://evil.example" \
  -H "Content-Type: application/sparql-update" \
  --data-binary "INSERT DATA { <${item}> <http://purl.org/dc/terms/description> \"Written by certificate from anywhere\" }" \
  "$item")
echo "DEBUG: PATCH by certificate from another origin: $status"
[ "$status" = "$STATUS_FORBIDDEN" ] || { echo "The certificate's write from another origin was not refused: $status"; exit 1; }

# B's owner is who A's ACL says it is, and no more: A's admin root is not theirs to read

status=$(with_token "$key" "$token" GET "$ADMIN_BASE_URL" -H "Accept: application/n-triples")
echo "DEBUG: A's admin root by B's owner's token: $status"
[ "$status" = "$STATUS_FORBIDDEN" ] || { echo "A's admin root was not refused to B's owner: $status"; exit 1; }

rm -f "$key"
