#!/usr/bin/env bash
set -euo pipefail

purge_cache "$ADMIN_VARNISH_SERVICE"
purge_cache "$FRONTEND_VARNISH_SERVICE"

# The code flow a page of the admin dataspace runs: the owner, known to the provider by the certificate, gets a code
# at once (the deployment's own pages are trusted), redeems it with the PKCE verifier and a DPoP proof, and the token
# then reads the admin dataspace's root, which nobody else may, with no certificate at all. The code is spent once, the
# verifier must match, a proof is used once and names its request, and the refresh token rotates.

source "${HTTP_TEST_ROOT}/oidc/lib.sh"

key=$(mktemp)
other_key=$(mktemp)
$DPOP keygen "$key"
$DPOP keygen "$other_key"

answer=$(authorize "$OWNER_CERT_FILE" "$OWNER_CERT_PWD" "$ADMIN_BASE_URL")
echo "DEBUG: authorize: $answer"
[ "${answer%% *}" = "$STATUS_SEE_OTHER" ] || { echo "The authorization endpoint did not redirect"; exit 1; }
redirect="${answer#* }"
[[ "$redirect" == "${ADMIN_BASE_URL}${CALLBACK_PATH}?"* ]] || { echo "Redirected elsewhere than the client's callback: $redirect"; exit 1; }
[ "$(query_param "$redirect" state)" = "test-state" ] || { echo "The state did not come back"; exit 1; }
[ "$(query_param "$redirect" iss)" = "$END_USER_BASE_URL" ] || { echo "The issuer is not named in the response"; exit 1; }
code=$(query_param "$redirect" code)
verifier=$(cat "$PKCE_FILE")

# a wrong verifier spends the code and gets nothing

tokens=$(redeem "$key" "$ADMIN_BASE_URL" "$code" "not-the-verifier-not-the-verifier-not-the-verifier")
echo "DEBUG: wrong verifier: $tokens"
[ "$(json_field "$tokens" error)" = "invalid_grant" ] || { echo "A wrong PKCE verifier was accepted"; exit 1; }
tokens=$(redeem "$key" "$ADMIN_BASE_URL" "$code" "$verifier")
echo "DEBUG: spent code: $tokens"
[ "$(json_field "$tokens" error)" = "invalid_grant" ] || { echo "A spent code was accepted"; exit 1; }

# a fresh code, redeemed properly

answer=$(authorize "$OWNER_CERT_FILE" "$OWNER_CERT_PWD" "$ADMIN_BASE_URL")
code=$(query_param "${answer#* }" code)
tokens=$(redeem "$key" "$ADMIN_BASE_URL" "$code")
echo "DEBUG: tokens: $tokens"
token=$(json_field "$tokens" access_token)
refresh=$(json_field "$tokens" refresh_token)
[ "$(json_field "$tokens" token_type)" = "DPoP" ] || { echo "The token is not DPoP-bound"; exit 1; }
[ "$($DPOP claim "$token" webid)" = "$OWNER_URI" ] || { echo "The token is not the owner's"; exit 1; }
[ "$($DPOP claim "$(json_field "$tokens" id_token)" nonce)" = "test-nonce" ] || { echo "The ID token does not carry the nonce"; exit 1; }

# the token reads what the owner may, with no certificate

status=$(with_token "$key" "$token" GET "$ADMIN_BASE_URL" -H "Accept: application/n-triples")
echo "DEBUG: admin root with the token: $status"
[ "$status" = "$STATUS_OK" ] || { echo "The owner's token could not read the admin root: $status"; exit 1; }

status=$(curl -k -s -o /dev/null -w "%{http_code}" -H "Accept: application/n-triples" "$ADMIN_BASE_URL")
echo "DEBUG: admin root anonymous: $status"
[ "$status" = "$STATUS_FORBIDDEN" ] || { echo "The admin root is readable without the token: $status"; exit 1; }

# a proof is used once, and names its method; another key's proof does not go with the token

proof=$($DPOP proof "$key" GET "$ADMIN_BASE_URL" "$token")
first=$(curl -k -s -o /dev/null -w "%{http_code}" -H "Authorization: DPoP $token" -H "DPoP: $proof" -H "Accept: application/n-triples" "$ADMIN_BASE_URL")
replayed=$(curl -k -s -o /dev/null -w "%{http_code}" -H "Authorization: DPoP $token" -H "DPoP: $proof" -H "Accept: application/n-triples" "$ADMIN_BASE_URL")
echo "DEBUG: first use: $first, replayed: $replayed"
[ "$first" = "$STATUS_OK" ] && [ "$replayed" = "$STATUS_UNAUTHORIZED" ] || { echo "A replayed proof was not refused"; exit 1; }

head_proof=$($DPOP proof "$key" HEAD "$ADMIN_BASE_URL" "$token")
status=$(curl -k -s -o /dev/null -w "%{http_code}" -H "Authorization: DPoP $token" -H "DPoP: $head_proof" -H "Accept: application/n-triples" "$ADMIN_BASE_URL")
echo "DEBUG: a HEAD proof on a GET: $status"
[ "$status" = "$STATUS_UNAUTHORIZED" ] || { echo "A proof for another method was accepted"; exit 1; }

status=$(with_token "$other_key" "$token" GET "$ADMIN_BASE_URL" -H "Accept: application/n-triples")
echo "DEBUG: another key's proof: $status"
[ "$status" = "$STATUS_UNAUTHORIZED" ] || { echo "The token was accepted with another key's proof"; exit 1; }

# a token that fails is refused, never passed over for the certificate the request also carries

status=$(curl -k -s -o /dev/null -w "%{http_code}" -E "$OWNER_CERT_FILE":"$OWNER_CERT_PWD" -H "Authorization: DPoP $token" -H "Accept: application/n-triples" "$ADMIN_BASE_URL")
echo "DEBUG: certificate with a token without proof: $status"
[ "$status" = "$STATUS_UNAUTHORIZED" ] || { echo "A failed token fell back to the certificate: $status"; exit 1; }

# the refresh token is the key's and the client's, and rotates

endpoint="${END_USER_BASE_URL}oidc/token"
function refresh_with()
{
    curl -k -s -X POST -H "DPoP: $($DPOP proof "$1" POST "$endpoint")" \
      --data-urlencode "grant_type=refresh_token" --data-urlencode "refresh_token=$2" --data-urlencode "client_id=${ADMIN_BASE_URL}oidc/client" "$endpoint"
}
refreshed=$(refresh_with "$key" "$refresh")
echo "DEBUG: refreshed: $refreshed"
[ -n "$(json_field "$refreshed" access_token)" ] || { echo "The refresh failed"; exit 1; }
again=$(refresh_with "$key" "$refresh")
echo "DEBUG: refreshed again with the same token: $again"
[ "$(json_field "$again" error)" = "invalid_grant" ] || { echo "A spent refresh token was accepted"; exit 1; }
stolen=$(refresh_with "$other_key" "$(json_field "$refreshed" refresh_token)")
echo "DEBUG: refreshed with another key: $stolen"
[ "$(json_field "$stolen" error)" = "invalid_grant" ] || { echo "A refresh token was accepted with another key"; exit 1; }

rm -f "$key" "$other_key"
