#!/usr/bin/env bash
set -euo pipefail

initialize_dataset "$END_USER_BASE_URL" "$TMP_END_USER_DATASET" "$END_USER_ENDPOINT_URL"
initialize_dataset "$ADMIN_BASE_URL" "$TMP_ADMIN_DATASET" "$ADMIN_ENDPOINT_URL"
purge_cache "$END_USER_VARNISH_SERVICE"
purge_cache "$ADMIN_VARNISH_SERVICE"
purge_cache "$FRONTEND_VARNISH_SERVICE"
reset_packages
clear_ontology

# An OAuth login hands the browser a one-time code, not the ID token: the origin the browser returns to redeems it for a
# cookie scripts cannot read. Logging out ends the session of the cookie's token and removes the cookie.
# Needs no OAuth provider: a code no login issued sets nothing, and the logout path answers whatever the cookie holds.

# a code that no login issued: back to the same URL without it, and no cookie

headers=$(curl -k -s -D - -o /dev/null "${END_USER_BASE_URL}?ldh-session=not-a-code-any-login-issued")
echo "DEBUG: unknown code: ${headers}"

grep -q -i '^HTTP/[0-9.]* 303' <<< "$headers" || { echo "A login code was not answered with 303"; exit 1; }
location=$(grep -i '^location:' <<< "$headers" | tr -d '\r' | sed 's/^[^:]*: *//')
[ "$location" = "$END_USER_BASE_URL" ] || { echo "A login code redirected to <${location}>, not <${END_USER_BASE_URL}>"; exit 1; }
if grep -q -i '^set-cookie: *LinkedDataHub.id_token=' <<< "$headers"; then
  echo "A code no login issued set the ID token cookie"
  exit 1
fi

# logging out with a cookie: the cookie is removed, as one scripts cannot read

headers=$(curl -k -s -D - -o /dev/null -X POST \
  -H "Cookie: LinkedDataHub.id_token=not.a.token" \
  "${END_USER_BASE_URL}oauth2/logout")
echo "DEBUG: logout: ${headers}"

grep -q -i '^HTTP/[0-9.]* 303' <<< "$headers" || { echo "Logging out was not answered with 303"; exit 1; }
removed=$(grep -i '^set-cookie: *LinkedDataHub.id_token=' <<< "$headers" | tr -d '\r')
grep -q -i 'max-age=0' <<< "$removed" || { echo "Logging out did not remove the ID token cookie: ${removed}"; exit 1; }
grep -q -i 'httponly' <<< "$removed" || { echo "The cookie logging out sets is readable by scripts: ${removed}"; exit 1; }

# logging out without the cookie, as another site's form would arrive: nothing is removed

headers=$(curl -k -s -D - -o /dev/null -X POST "${END_USER_BASE_URL}oauth2/logout")

grep -q -i '^HTTP/[0-9.]* 303' <<< "$headers" || { echo "Logging out without a cookie was not answered with 303"; exit 1; }
if grep -q -i '^set-cookie: *LinkedDataHub.id_token=' <<< "$headers"; then
  echo "Logging out without a cookie set one"
  exit 1
fi

# and from another origin it is refused, as any write is

status=$(curl -k -s -o /dev/null -w "%{http_code}" -X POST \
  -H "Origin: https://evil.example" \
  -H "Cookie: LinkedDataHub.id_token=not.a.token" \
  "${END_USER_BASE_URL}oauth2/logout")

[ "$status" = "403" ] || { echo "Logging out from another origin was answered ${status}, not 403"; exit 1; }
