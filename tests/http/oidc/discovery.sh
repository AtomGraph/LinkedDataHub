#!/usr/bin/env bash
set -euo pipefail

# The root dataspace is this deployment's Solid-OIDC provider: its configuration names it as the issuer, with its
# endpoints and keys under it. No other dataspace is a provider, but every dataspace's page is a client, with a client
# ID document naming its own callback.

configuration=$(curl -k -s -f "${END_USER_BASE_URL}.well-known/openid-configuration")
echo "DEBUG: configuration: $configuration"

source "${HTTP_TEST_ROOT}/oidc/lib.sh"

for field in issuer authorization_endpoint token_endpoint jwks_uri solid_oidc_supported; do
    value=$(json_field "$configuration" "$field")
    echo "DEBUG: $field: $value"
    [ -n "$value" ] || { echo "The configuration has no $field"; exit 1; }
done
[ "$(json_field "$configuration" issuer)" = "$END_USER_BASE_URL" ] || { echo "The issuer is not the root dataspace's base"; exit 1; }
[ "$(json_field "$configuration" token_endpoint)" = "${END_USER_BASE_URL}oidc/token" ] || { echo "Unexpected token endpoint"; exit 1; }

keys=$(curl -k -s -f "$(json_field "$configuration" jwks_uri)")
echo "DEBUG: keys: $keys"
grep -q '"kty":"EC"' <<< "$keys" || { echo "The provider publishes no EC key"; exit 1; }
if grep -q '"d":' <<< "$keys"; then
    echo "The provider publishes its private key"
    exit 1
fi

# the admin dataspace is not a provider

status=$(curl -k -s -o /dev/null -w "%{http_code}" -E "$OWNER_CERT_FILE":"$OWNER_CERT_PWD" "${ADMIN_BASE_URL}.well-known/openid-configuration")
echo "DEBUG: admin configuration status: $status"
[ "$status" != "$STATUS_OK" ] || { echo "The admin dataspace answered as a provider"; exit 1; }

# but its page is a client, answered at its own callback

client=$(curl -k -s -f -H "Accept: application/ld+json" "${ADMIN_BASE_URL}oidc/client")
echo "DEBUG: admin client: $client"
[ "$(json_field "$client" client_id)" = "${ADMIN_BASE_URL}oidc/client" ] || { echo "The client ID document is not its own"; exit 1; }
grep -q "\"${ADMIN_BASE_URL}${CALLBACK_PATH}\"" <<< "$client" || { echo "The client ID document does not name the callback"; exit 1; }
