# Shared by the Solid-OIDC tests: the code flow a page runs, done with curl and a client certificate, which the
# provider's authorization endpoint authenticates the agent by. Sourced, not run.

DPOP="node ${HTTP_TEST_ROOT}/oidc/dpop.mjs"
CALLBACK_PATH="static/com/atomgraph/linkeddatahub/oidc/callback.html"
ISSUER_BASE="${ISSUER_BASE:-$END_USER_BASE_URL}" # the provider: this instance's root dataspace, unless a test names another
PKCE_FILE=$(mktemp) # the verifier of the last authorization request: authorize runs in a subshell, which sets nothing here

# authorize <cert> <password> <client base> [extra query...] - the status and the redirect URL the authorization endpoint
# answers with, for the client of the dataspace at <client base>; its PKCE verifier is kept in PKCE_FILE for the token request
function authorize()
{
    local cert="$1" password="$2" client="$3"
    shift 3

    local pkce
    pkce=$($DPOP pkce)
    sed -n 1p <<< "$pkce" > "$PKCE_FILE"
    local challenge
    challenge=$(sed -n 2p <<< "$pkce")

    curl -k -s -G -o /dev/null -w "%{http_code} %{redirect_url}" \
      ${cert:+-E "$cert":"$password"} \
      --data-urlencode "response_type=code" \
      --data-urlencode "client_id=${client}oidc/client" \
      --data-urlencode "redirect_uri=${client}${CALLBACK_PATH}" \
      --data-urlencode "scope=openid webid offline_access" \
      --data-urlencode "state=test-state" \
      --data-urlencode "nonce=test-nonce" \
      --data-urlencode "code_challenge=${challenge}" \
      --data-urlencode "code_challenge_method=S256" \
      "$@" \
      "${ISSUER_BASE}oidc/authorize"
}

# query_param <url> <name> - a query parameter of a URL, decoded
function query_param()
{
    node -e 'process.stdout.write(new URL(process.argv[1]).searchParams.get(process.argv[2]) || "")' "$1" "$2"
}

# redeem <key file> <client base> <code> [verifier] - the token endpoint's JSON answer to a code
function redeem()
{
    local key="$1" client="$2" code="$3" verifier="${4:-$(cat "$PKCE_FILE")}"
    local endpoint="${ISSUER_BASE}oidc/token"

    curl -k -s -X POST \
      -H "DPoP: $($DPOP proof "$key" POST "$endpoint")" \
      --data-urlencode "grant_type=authorization_code" \
      --data-urlencode "code=${code}" \
      --data-urlencode "redirect_uri=${client}${CALLBACK_PATH}" \
      --data-urlencode "client_id=${client}oidc/client" \
      --data-urlencode "code_verifier=${verifier}" \
      "$endpoint"
}

# json_field <json> <name> - a string field of a JSON object
function json_field()
{
    node -e 'const v = JSON.parse(process.argv[1])[process.argv[2]]; process.stdout.write(v === undefined ? "" : String(v))' "$1" "$2"
}

# owner_token <key file> <client base> - an access token for the owner, bound to the key, for the client at <client base>
function owner_token()
{
    local key="$1" client="$2"
    local answer
    answer=$(authorize "$OWNER_CERT_FILE" "$OWNER_CERT_PWD" "$client")
    local code
    code=$(query_param "${answer#* }" code)
    json_field "$(redeem "$key" "$client" "$code")" access_token
}

# with_token <key file> <token> <method> <url> [curl args...] - the status of a request authenticated by the token alone
function with_token()
{
    local key="$1" token="$2" method="$3" url="$4"
    shift 4

    curl -k -s -o /dev/null -w "%{http_code}" -X "$method" \
      -H "Authorization: DPoP ${token}" \
      -H "DPoP: $($DPOP proof "$key" "$method" "$url" "$token")" \
      "$@" \
      "$url"
}
