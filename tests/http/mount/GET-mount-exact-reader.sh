#!/usr/bin/env bash
set -euo pipefail

initialize_dataset "$END_USER_BASE_URL" "$TMP_END_USER_DATASET" "$END_USER_ENDPOINT_URL"
initialize_dataset "$ADMIN_BASE_URL" "$TMP_ADMIN_DATASET" "$ADMIN_ENDPOINT_URL"
purge_cache "$END_USER_VARNISH_SERVICE"
purge_cache "$ADMIN_VARNISH_SERVICE"
purge_cache "$FRONTEND_VARNISH_SERVICE"
reset_packages
clear_ontology

# An exact mount point (config/system.trig) maps its own URI onto the end-user dataset's query endpoint. A reader granted
# acl:Read on the mount point queries through it: the request is forwarded with its query string and Accept, and the
# store's answer comes back as it was written

mount_point="${END_USER_BASE_URL}mounted-sparql"

ldh admin create authorization \
  -c "$OWNER_CERT_KEYSTORE" \
  -p "$OWNER_CERT_PWD" \
  --label "Read the mounted endpoint" \
  --agent "$AGENT_URI" \
  --to "$mount_point" \
  --read \
  "$ADMIN_BASE_URL"

response=$(mktemp)
status=$(curl -k -w "%{http_code}" -o "$response" -s -G \
  -E "$AGENT_CERT_FILE":"$AGENT_CERT_PWD" \
  -H "Accept: application/sparql-results+xml" \
  "$mount_point" \
  --data-urlencode "query=ASK { GRAPH <${END_USER_BASE_URL}> { <${END_USER_BASE_URL}> ?p ?o } }")

echo "DEBUG: Expected: $STATUS_OK Got: $status"
echo "DEBUG: Body: $(head -c 2000 "$response")"
[ "$status" = "$STATUS_OK" ] || exit 1
grep -q "<boolean>true</boolean>" "$response" || { echo "the mounted endpoint did not answer the query"; exit 1; }
rm -f "$response"
