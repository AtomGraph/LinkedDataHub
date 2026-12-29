#!/usr/bin/env bash
set -euo pipefail

initialize_dataset "$END_USER_BASE_URL" "$TMP_END_USER_DATASET" "$END_USER_ENDPOINT_URL"
initialize_dataset "$ADMIN_BASE_URL" "$TMP_ADMIN_DATASET" "$ADMIN_ENDPOINT_URL"
purge_cache "$END_USER_VARNISH_SERVICE"
purge_cache "$ADMIN_VARNISH_SERVICE"
purge_cache "$FRONTEND_VARNISH_SERVICE"
reset_packages
clear_ontology

# Sign-in with OpenID Connect providers the deployment configures (LOGIN_PROVIDERS), against the mock provider of the
# test stack (tests/http/login-mock): two providers, mock-a and mock-b, whose ID tokens this script signs with a key it
# generates. Each login runs the platform's side of the code flow: the authorization redirect, the callback, which asks
# the mock's token endpoint and checks the ID token against its keys, and the one-time code the browser redeems.
#
# - the sign-in page offers both, in order, after Google and ORCID
# - mock-a's ID token carries no email address, so it is read from mock-a's UserInfo endpoint, verified
# - a second login with mock-a reuses the agent
# - mock-b's token has the same subject: it is another account, and another agent. mock-b's addresses are trusted, so
#   its unverified address is taken

mock_root="${HTTP_TEST_ROOT}/login-mock"
key_dir=$(mktemp -d)
trap 'rm -rf "$key_dir"' EXIT

base64url()
{
    openssl base64 -A | tr '+/' '-_' | tr -d '='
}

# the key the mock signs its ID tokens with, published in both providers' key sets; a new key ID every run, which the
# platform's cached key set does not have and so fetches again
openssl genpkey -algorithm RSA -pkeyopt rsa_keygen_bits:2048 -out "${key_dir}/key.pem" 2> /dev/null
kid="http-tests-$(date +%s)-${RANDOM}"
modulus=$(openssl rsa -in "${key_dir}/key.pem" -noout -modulus | sed 's/^Modulus=//' | xxd -r -p | base64url)
for provider in mock-a mock-b
do
    printf '{"keys":[{"kty":"RSA","use":"sig","alg":"RS256","kid":"%s","n":"%s","e":"AQAB"}]}' "$kid" "$modulus" > "${mock_root}/${provider}/jwks.json"
done

# signs an ID token of the claims given as JSON members
id_token()
{
    local header payload signature
    header=$(printf '{"alg":"RS256","typ":"JWT","kid":"%s"}' "$kid" | base64url)
    payload=$(printf '{%s}' "$1" | base64url)
    signature=$(printf '%s.%s' "$header" "$payload" | openssl dgst -sha256 -sign "${key_dir}/key.pem" -binary | base64url)
    printf '%s.%s.%s' "$header" "$payload" "$signature"
}

# logs in with a provider as a subject: the claims beside the standard ones are given as JSON members. Prints the ID
# token the login's code is redeemed for
login()
{
    local provider="$1" subject="$2" claims="$3"
    local client_id headers location state state_cookie nonce_cookie nonce now token callback redeem cookie

    client_id=$(cat "${HTTP_TEST_ROOT}/config/login/${provider}_client_id.txt")

    # the authorization redirect goes to the provider's discovered endpoint, with this provider's client and callback

    headers=$(curl -k -s -G -D - -o /dev/null --data-urlencode "referer=${END_USER_BASE_URL}" "${END_USER_BASE_URL}oauth2/authorize/${provider}")
    grep -q -i "^HTTP/[0-9.]* ${STATUS_SEE_OTHER}" <<< "$headers" || { echo "${provider}: authorize was not answered with ${STATUS_SEE_OTHER}: ${headers}" >&2; return 1; }

    location=$(grep -i '^location:' <<< "$headers" | tr -d '\r' | sed 's/^[^:]*: *//')
    echo "DEBUG: ${provider} authorize redirect: ${location}" >&2
    [[ "$location" == "http://login-mock/${provider}/authorize?"* ]] || { echo "${provider}: the redirect is not to the discovered authorization endpoint" >&2; return 1; }
    grep -q "[?&]client_id=${client_id}\(&\|$\)" <<< "$location" || { echo "${provider}: the redirect does not carry the provider's client ID" >&2; return 1; }
    local redirect_uri
    redirect_uri=$(sed -E 's/.*[?&]redirect_uri=([^&]*).*/\1/' <<< "$location")
    redirect_uri=$(printf '%b' "${redirect_uri//%/\\x}")
    [ "$redirect_uri" = "${END_USER_BASE_URL}oauth2/login/${provider}" ] || { echo "${provider}: the redirect URI <${redirect_uri}> is not the provider's callback" >&2; return 1; }

    state=$(sed -E 's/.*[?&]state=([^&]*).*/\1/' <<< "$location")
    state_cookie=$(grep -i '^set-cookie: *LinkedDataHub.state=' <<< "$headers" | tr -d '\r' | sed 's/^[^:]*: *//; s/;.*//')
    nonce_cookie=$(grep -i '^set-cookie: *LinkedDataHub.nonce=' <<< "$headers" | tr -d '\r' | sed 's/^[^:]*: *//; s/;.*//')
    nonce=$(sed 's/^[^=]*=//; s/"//g' <<< "$nonce_cookie")
    [ -n "$state" ] && [ -n "$state_cookie" ] && [ -n "$nonce" ] || { echo "${provider}: the authorize redirect set no state or nonce" >&2; return 1; }

    # the token the mock's token endpoint answers with, issued for this login

    now=$(date +%s)
    token=$(id_token "\"iss\":\"http://login-mock/${provider}\",\"aud\":\"${client_id}\",\"sub\":\"${subject}\",\"nonce\":\"${nonce}\",\"iat\":$((now - 5)),\"exp\":$((now + 3600))${claims}")
    printf '{"access_token":"mock-access-token","token_type":"Bearer","expires_in":3600,"id_token":"%s"}' "$token" > "${mock_root}/${provider}/token.json"

    # the callback, as the browser returns from the provider: back to the referer with a one-time code

    callback=$(mktemp)
    headers=$(curl -k -s -D - -o "$callback" \
      -H "Accept: text/html" \
      -H "Cookie: ${state_cookie}; ${nonce_cookie}" \
      "${END_USER_BASE_URL}oauth2/login/${provider}?state=${state}&code=mock-code")
    if ! grep -q -i "^HTTP/[0-9.]* ${STATUS_SEE_OTHER}" <<< "$headers"; then
        echo "${provider}: the callback was not answered with ${STATUS_SEE_OTHER}: ${headers}" >&2
        grep -o -i "<title>[^<]*\|OAuth [^<\"]*" "$callback" | head -3 >&2 || true
        rm "$callback"
        return 1
    fi
    rm "$callback"
    redeem=$(grep -i '^location:' <<< "$headers" | tr -d '\r' | sed 's/^[^:]*: *//')
    echo "DEBUG: ${provider} callback redirect: ${redeem}" >&2
    [[ "$redeem" == "${END_USER_BASE_URL}?ldh-session="* ]] || { echo "${provider}: the callback did not return to the referer with a code" >&2; return 1; }

    # the code is redeemed for the login's ID token, in a cookie

    headers=$(curl -k -s -D - -o /dev/null "$redeem")
    cookie=$(grep -i '^set-cookie: *LinkedDataHub.id_token=' <<< "$headers" | tr -d '\r' | sed 's/^[^:]*: *//; s/;.*//; s/^[^=]*=//; s/"//g')
    [ "$cookie" = "$token" ] || { echo "${provider}: the code was not redeemed for the login's ID token" >&2; return 1; }

    printf '%s' "$cookie"
}

# the agent a login's ID token authenticates as
agent_of()
{
    curl -k -s -D - -o /dev/null \
      -H "Accept: application/n-triples" \
      -H "Cookie: LinkedDataHub.id_token=$1" \
      "$END_USER_BASE_URL" | tr -d '\r' | grep -o '<[^>]*>; *rel="http://www.w3.org/ns/auth/acl#agent"' | sed 's/^<//; s/>.*//' | head -1 || true
}

# the agent's description, as the agent reads it
agent_description()
{
    curl -k -s -f \
      -H "Accept: application/n-triples" \
      -H "Cookie: LinkedDataHub.id_token=$2" \
      "${1%%#*}"
}

# the authorization that lets anyone read the sign-in addresses is written from the configuration on every start: its
# addresses are exactly Google's, ORCID's and those of the LOGIN_PROVIDERS of this stack (mock-a mock-b)

end_user_origin="${END_USER_BASE_URL%/}"
expected=$(for provider in google orcid mock-a mock-b; do
    printf '%s\n' "<${end_user_origin}/oauth2/login/${provider}>" "<${end_user_origin}/oauth2/authorize/${provider}>"
done | sort)
actual=$(curl -s -f -G -H "Accept: application/n-triples" \
  --data-urlencode "graph=${ADMIN_BASE_URL}acl/authorizations/oauth2/" \
  "$ADMIN_ENDPOINT_URL" | grep "<${ADMIN_BASE_URL}acl/authorizations/oauth2/#this> <http://www.w3.org/ns/auth/acl#accessTo> " | awk '{ print $3 }' | sort)
echo "DEBUG: sign-in addresses anyone may read: $(echo $actual)"
[ "$actual" = "$expected" ] || { echo "The sign-in access authorization does not list the configured providers' addresses"; exit 1; }

# the sign-in page offers every provider, in order, with its label

page=$(curl -k -s -H "Accept: text/html" "$END_USER_BASE_URL")
order=$(grep -o 'oauth2/authorize/[a-z0-9-]*' <<< "$page" | uniq | tr '\n' ' ')
echo "DEBUG: sign-in buttons: ${order}"
[ "$order" = "oauth2/authorize/google oauth2/authorize/orcid oauth2/authorize/mock-a oauth2/authorize/mock-b " ] || { echo "The sign-in page does not offer the providers in order"; exit 1; }
grep -q 'Mock A' <<< "$page" || { echo "The sign-in page does not label mock-a's button"; exit 1; }
grep -q 'Mock B' <<< "$page" || { echo "The sign-in page does not label mock-b's button"; exit 1; }

# an unknown provider has no sign-in: authorization comes before the resources, and no authorization lets anyone read the
# address of a provider the deployment does not configure, so it is answered 403 as any address without a grant

status=$(curl -k -s -o /dev/null -w "%{http_code}" "${END_USER_BASE_URL}oauth2/authorize/unknown")
[ "$status" = "$STATUS_FORBIDDEN" ] || { echo "An unknown provider's authorize was answered ${status}, not ${STATUS_FORBIDDEN}"; exit 1; }

suffix="$(date +%s)-${RANDOM}"
subject="subject-${suffix}"
email_a="person-a-${suffix}@example.org"
email_b="person-b-${suffix}@example.org"

# mock-a: no address in the ID token; the UserInfo endpoint gives it, verified

printf '{"sub":"%s","email":"%s","email_verified":true,"name":"Person A"}' "$subject" "$email_a" > "${mock_root}/mock-a/userinfo.json"

token_a=$(login mock-a "$subject" ',"name":"Person A","given_name":"Person","family_name":"A"')
agent_a=$(agent_of "$token_a")
echo "DEBUG: mock-a agent: ${agent_a}"
[ -n "$agent_a" ] || { echo "The login with mock-a authenticates no agent"; exit 1; }

description=$(agent_description "$agent_a" "$token_a")
grep -q "<${agent_a}> <http://xmlns.com/foaf/0.1/mbox> <mailto:${email_a}>" <<< "$description" || { echo "The agent of mock-a has not the address its UserInfo endpoint gave: ${description}"; exit 1; }

# a second login with mock-a is the same agent

token_a2=$(login mock-a "$subject" ',"name":"Person A"')
agent_a2=$(agent_of "$token_a2")
echo "DEBUG: second mock-a agent: ${agent_a2}"
[ "$agent_a2" = "$agent_a" ] || { echo "A second login with mock-a is another agent: <${agent_a2}>, not <${agent_a}>"; exit 1; }

# mock-b, the same subject: another provider's account, and another agent. Its address comes without email_verified,
# and mock-b's addresses are trusted

token_b=$(login mock-b "$subject" ",\"name\":\"Person B\",\"email\":\"${email_b}\"")
agent_b=$(agent_of "$token_b")
echo "DEBUG: mock-b agent: ${agent_b}"
[ -n "$agent_b" ] || { echo "The login with mock-b authenticates no agent"; exit 1; }
[ "$agent_b" != "$agent_a" ] || { echo "The same subject of mock-b signed in as mock-a's agent"; exit 1; }

description=$(agent_description "$agent_b" "$token_b")
grep -q "<${agent_b}> <http://xmlns.com/foaf/0.1/mbox> <mailto:${email_b}>" <<< "$description" || { echo "The agent of mock-b has not its trusted address: ${description}"; exit 1; }

# and mock-a's token still signs in mock-a's agent

[ "$(agent_of "$token_a2")" = "$agent_a" ] || { echo "mock-a's token no longer signs in mock-a's agent"; exit 1; }

rm -f "${mock_root}/mock-a/token.json" "${mock_root}/mock-b/token.json" "${mock_root}/mock-a/userinfo.json"
