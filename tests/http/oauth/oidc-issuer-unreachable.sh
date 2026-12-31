#!/usr/bin/env bash
set -euo pipefail

purge_cache "$END_USER_VARNISH_SERVICE"
purge_cache "$FRONTEND_VARNISH_SERVICE"

# The OpenID Connect login reads its provider's endpoints from the issuer's discovery document. While that cannot be read,
# the login answers 503, and an ID token of that issuer leaves the request anonymous instead of failing it.
# Needs an OpenID Connect issuer that does not resolve, which the test stack configures; skipped otherwise.

authorize="${END_USER_BASE_URL}oauth2/authorize/test"

status=$(curl -k -s -o /dev/null -w "%{http_code}" "$authorize")

echo "DEBUG: authorize status: $status"

if [ "$status" = "$STATUS_NOT_FOUND" ]; then
    echo "SKIPPED: no OpenID Connect provider configured (${authorize} returned $status)"
    exit 0
fi

if [ "$status" != "$STATUS_SERVICE_UNAVAILABLE" ]; then
    echo "DEBUG: expected: $STATUS_SERVICE_UNAVAILABLE"
    exit 1
fi

base64url()
{
    printf '%s' "$1" | openssl base64 -A | tr '+/' '-_' | tr -d '='
}

header=$(base64url '{"alg":"RS256","typ":"JWT","kid":"unreachable"}')
payload=$(base64url "{\"iss\":\"https://oidc.invalid\",\"aud\":\"test-oidc-client-id\",\"sub\":\"subject-$(date +%s)\",\"iat\":1000000000,\"exp\":4000000000}")
token="${header}.${payload}.c2lnbmF0dXJl"

anonymous=$(curl -k -s -o /dev/null -w "%{http_code}" -H "Accept: application/n-triples" "$END_USER_BASE_URL")

status=$(curl -k -s \
  -o /dev/null \
  -w "%{http_code}" \
  -H "Accept: application/n-triples" \
  -H "Cookie: LinkedDataHub.id_token=${token}" \
  "$END_USER_BASE_URL")

echo "DEBUG: expected: $anonymous (as without the token)"
echo "DEBUG: got: $status"

if [ "$status" != "$anonymous" ]; then
    echo "DEBUG: an ID token of an unreachable issuer did not leave the request anonymous"
    exit 1
fi
