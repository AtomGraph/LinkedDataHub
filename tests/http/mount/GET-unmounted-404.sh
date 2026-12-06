#!/usr/bin/env bash
set -euo pipefail

initialize_dataset "$END_USER_BASE_URL" "$TMP_END_USER_DATASET" "$END_USER_ENDPOINT_URL"
initialize_dataset "$ADMIN_BASE_URL" "$TMP_ADMIN_DATASET" "$ADMIN_ENDPOINT_URL"
purge_cache "$END_USER_VARNISH_SERVICE"
purge_cache "$ADMIN_VARNISH_SERVICE"
purge_cache "$FRONTEND_VARNISH_SERVICE"
reset_packages
clear_ontology

# A URI no mount maps is the store's: asked with a SPARQL query string, it is still not forwarded anywhere, and the store
# has no document there. The reader is granted the URI itself, so that the answer is the store's and not a refusal

unmounted="${END_USER_BASE_URL}unmounted-sparql"

ldh admin create authorization \
  -c "$OWNER_CERT_KEYSTORE" \
  -p "$OWNER_CERT_PWD" \
  --label "Read an unmounted URI" \
  --agent "$AGENT_URI" \
  --to "$unmounted" \
  --read \
  "$ADMIN_BASE_URL"

response=$(mktemp)
status=$(curl -k -w "%{http_code}" -o "$response" -s -G \
  -E "$AGENT_CERT_FILE":"$AGENT_CERT_PWD" \
  -H "Accept: application/n-triples" \
  "$unmounted")

echo "DEBUG: Expected: $STATUS_NOT_FOUND Got: $status"
echo "DEBUG: Body: $(head -c 500 "$response")"
[ "$status" = "$STATUS_NOT_FOUND" ] || exit 1
rm -f "$response"
