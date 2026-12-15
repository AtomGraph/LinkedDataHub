#!/usr/bin/env bash
set -euo pipefail

# The provider tells this deployment's pages who the browser is logged in as there, so a page on another of its
# dataspaces knows to sign in silently. Only this deployment's origins may read the answer with the browser's
# credentials; any other origin gets no credentialed access.

source "${HTTP_TEST_ROOT}/oidc/lib.sh"

answer=$(curl -k -s -E "$OWNER_CERT_FILE":"$OWNER_CERT_PWD" "${END_USER_BASE_URL}oidc/session")
echo "DEBUG: with the certificate: $answer"
[ "$(json_field "$answer" webid)" = "$OWNER_URI" ] || { echo "The session does not name the owner"; exit 1; }

answer=$(curl -k -s "${END_USER_BASE_URL}oidc/session")
echo "DEBUG: anonymous: $answer"
[ -z "$(json_field "$answer" webid)" ] || { echo "An anonymous browser has a WebID"; exit 1; }

headers=$(curl -k -s -o /dev/null -D - -H "Origin: ${ADMIN_BASE_URL%/}" "${END_USER_BASE_URL}oidc/session" | tr -d '\r')
echo "DEBUG: from the admin origin: $headers"
grep -qi "^access-control-allow-origin: ${ADMIN_BASE_URL%/}$" <<< "$headers" || { echo "The admin origin may not read the session"; exit 1; }
grep -qi "^access-control-allow-credentials: true$" <<< "$headers" || { echo "The admin origin may not read it with credentials"; exit 1; }

headers=$(curl -k -s -o /dev/null -D - -H "Origin: https://evil.example" "${END_USER_BASE_URL}oidc/session" | tr -d '\r')
echo "DEBUG: from another origin: $headers"
if grep -qi "^access-control-allow-credentials: true" <<< "$headers"; then
    echo "Another origin may read the session with credentials"
    exit 1
fi

# the cache keeps none of it

grep -qi "^cache-control:.*no-store" <<< "$headers" || { echo "The session answer may be cached"; exit 1; }
