#!/usr/bin/env bash
set -euo pipefail

purge_cache "$END_USER_VARNISH_SERVICE"
purge_cache "$FRONTEND_VARNISH_SERVICE"

# An OAuth login's callback reads two cookies the authorize redirect set: the state, which it compares with the state
# parameter, and the nonce, which the ID token must carry. Both reach the platform through nginx and Varnish, whose
# cookie filter keeps only the cookies the server needs. A filter that drops either one refuses every login with a 400
# ("OAuth 'LinkedDataHub.nonce' cookie not set") before the provider is asked.
# The test stack offers both logins with placeholder clients (config/oauth). The code sent is one no provider issued,
# so the login never completes: the provider refuses the code (Google) or cannot be reached (ORCID's issuer does not
# resolve here). What is checked is that the callback gets past its cookie checks to that point, through the proxies.

for provider in google orcid
do
    authorize="${END_USER_BASE_URL}oauth2/authorize/${provider}"
    callback="${END_USER_BASE_URL}oauth2/login/${provider}"

    # the authorize redirect sets both cookies and carries the state

    headers=$(curl -k -s -G -D - -o /dev/null --data-urlencode "referer=${END_USER_BASE_URL}" "$authorize")
    echo "DEBUG: ${provider} authorize: $(grep -i '^HTTP/' <<< "$headers")"

    grep -q -i "^HTTP/[0-9.]* ${STATUS_SEE_OTHER}" <<< "$headers" || { echo "${provider}: authorize was not answered with ${STATUS_SEE_OTHER}; is the login offered?"; exit 1; }

    state_cookie=$(grep -i '^set-cookie: *LinkedDataHub.state=' <<< "$headers" | tr -d '\r' | sed 's/^[^:]*: *//; s/;.*//')
    nonce_cookie=$(grep -i '^set-cookie: *LinkedDataHub.nonce=' <<< "$headers" | tr -d '\r' | sed 's/^[^:]*: *//; s/;.*//')
    [ -n "$state_cookie" ] || { echo "${provider}: authorize set no state cookie"; exit 1; }
    [ -n "$nonce_cookie" ] || { echo "${provider}: authorize set no nonce cookie"; exit 1; }

    location=$(grep -i '^location:' <<< "$headers" | tr -d '\r' | sed 's/^[^:]*: *//')
    state=$(sed -E 's/.*[?&]state=([^&]*).*/\1/' <<< "$location")
    [ -n "$state" ] && [ "$state" != "$location" ] || { echo "${provider}: the authorize redirect carries no state: ${location}"; exit 1; }

    # the callback with both cookies, as the browser returns from the provider: past the cookie checks, so not a 400

    body=$(mktemp)
    status=$(curl -k -s -o "$body" -w "%{http_code}" \
      -H "Accept: text/html" \
      -H "Cookie: ${state_cookie}; ${nonce_cookie}" \
      "${callback}?state=${state}&code=not-a-code-any-provider-issued")
    echo "DEBUG: ${provider} callback with both cookies: ${status}"

    if grep -q -i "cookie not set\|failed to validate" "$body"; then
        echo "${provider}: the callback did not get the login's cookies through the proxies:"
        grep -o -i "OAuth [^<\"]*" "$body" | head -1
        rm "$body"
        exit 1
    fi
    rm "$body"
    [ "$status" != "$STATUS_BAD_REQUEST" ] || { echo "${provider}: the callback with both cookies was answered ${STATUS_BAD_REQUEST}"; exit 1; }

    # and without the nonce cookie it is refused before the provider is asked: the check above can tell the two apart

    body=$(mktemp)
    status=$(curl -k -s -o "$body" -w "%{http_code}" \
      -H "Accept: text/html" \
      -H "Cookie: ${state_cookie}" \
      "${callback}?state=${state}&code=not-a-code-any-provider-issued")
    echo "DEBUG: ${provider} callback without the nonce cookie: ${status}"

    [ "$status" = "$STATUS_BAD_REQUEST" ] || { echo "${provider}: the callback without the nonce cookie was answered ${status}, not ${STATUS_BAD_REQUEST}"; rm "$body"; exit 1; }
    grep -q "LinkedDataHub.nonce' cookie not set" "$body" || { echo "${provider}: the callback without the nonce cookie was refused for another reason"; rm "$body"; exit 1; }
    rm "$body"
done
