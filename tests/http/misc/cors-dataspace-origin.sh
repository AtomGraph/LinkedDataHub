#!/usr/bin/env bash
set -euo pipefail

# A response to one of this deployment's dataspaces names its origin and allows credentials, so the client of one
# dataspace reads another's with the browser's certificate (js/fetch.js); a response to any other origin, another instance
# under the same host included, is "*", which a browser sends no credentials to. Either way it varies on Origin. The
# platform decides (CORSFilter), preflights included, and nginx relays it.

# headers <method> <origin> [extra curl args...]: the response headers
headers()
{
    local method="$1" origin="$2"
    shift 2
    curl -k -s -o /dev/null -D - -X "$method" \
      -E "$OWNER_CERT_FILE":"$OWNER_CERT_PWD" \
      -H "Origin: $origin" \
      -H "Accept: application/n-triples" \
      "$@" \
      "$END_USER_BASE_URL" | tr -d '\r'
}

# header <name> <headers>: the value of the first header of that name, or nothing
header()
{
    grep -i "^$1: " <<< "$2" | head -1 | cut -d' ' -f2-
}

# expect <what> <expected> <actual>
expect()
{
    echo "DEBUG: $1 - Expected: '$2' Got: '$3'"
    [ "$2" = "$3" ] || exit 1
}

admin="${ADMIN_BASE_URL%/}"
remote="${REMOTE_END_USER_BASE_URL%/}"

response=$(headers GET "$admin")
echo "DEBUG: GET from $admin: $response"
expect "Access-Control-Allow-Origin for the admin app" "$admin" "$(header access-control-allow-origin "$response")"
expect "Access-Control-Allow-Credentials for the admin app" "true" "$(header access-control-allow-credentials "$response")"
grep -qiE '^vary: .*\borigin\b' <<< "$response" || { echo "DEBUG: no Vary: Origin"; exit 1; }
header access-control-expose-headers "$response" | grep -q 'ETag' || { echo "DEBUG: ETag not exposed"; exit 1; }

response=$(headers GET "$remote")
echo "DEBUG: GET from $remote: $response"
expect "Access-Control-Allow-Origin for another instance" "*" "$(header access-control-allow-origin "$response")"
expect "Access-Control-Allow-Credentials for another instance" "" "$(header access-control-allow-credentials "$response")"
[ "$(grep -ci '^access-control-allow-origin:' <<< "$response")" = "1" ] || { echo "DEBUG: more than one Access-Control-Allow-Origin"; exit 1; }

response=$(headers OPTIONS "$admin" -H "Access-Control-Request-Method: PUT" -H "Access-Control-Request-Headers: if-match, content-type")
echo "DEBUG: preflight from $admin: $response"
grep -q '^HTTP/[^ ]* 204' <<< "$response" || { echo "DEBUG: preflight not 204"; exit 1; }
expect "preflight Access-Control-Allow-Origin" "$admin" "$(header access-control-allow-origin "$response")"
expect "preflight Access-Control-Allow-Credentials" "true" "$(header access-control-allow-credentials "$response")"
header access-control-allow-headers "$response" | grep -q 'If-Match' || { echo "DEBUG: If-Match not allowed"; exit 1; }
header access-control-max-age "$response" | grep -q '[0-9]' || { echo "DEBUG: no Access-Control-Max-Age"; exit 1; }
