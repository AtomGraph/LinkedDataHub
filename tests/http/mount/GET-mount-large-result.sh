#!/usr/bin/env bash
set -euo pipefail

initialize_dataset "$END_USER_BASE_URL" "$TMP_END_USER_DATASET" "$END_USER_ENDPOINT_URL"
initialize_dataset "$ADMIN_BASE_URL" "$TMP_ADMIN_DATASET" "$ADMIN_ENDPOINT_URL"
purge_cache "$END_USER_VARNISH_SERVICE"
purge_cache "$ADMIN_VARNISH_SERVICE"
purge_cache "$FRONTEND_VARNISH_SERVICE"
reset_packages
clear_ontology

# A mounted body is streamed as it arrives, never read into memory: a result past the platform's response limit
# (MAX_QUERY_RESPONSE_LENGTH, 5 MiB), which /sparql refuses with 502 (sparql-protocol/query/POST-sparql-response-too-large-502.sh),
# passes whole through a mount. The result is about twice the limit (10,000 rows of some 1.2 kB) and no more: the store's query
# timeout (60 s) cancels a query still streaming, after the 200 has gone out, and 30,000 rows once ran past it

mount_point="${END_USER_BASE_URL}mounted-sparql"
limit=5242880

ldh admin create authorization \
  -c "$OWNER_CERT_KEYSTORE" \
  -p "$OWNER_CERT_PWD" \
  --label "Read the mounted endpoint" \
  --agent "$AGENT_URI" \
  --to "$mount_point" \
  --read \
  "$ADMIN_BASE_URL"

response=$(mktemp)
result=$(curl -k -w "%{http_code} %{size_download}" -o "$response" -s -G \
  -E "$AGENT_CERT_FILE":"$AGENT_CERT_PWD" \
  -H "Accept: application/sparql-results+xml" \
  "$mount_point" \
  --data-urlencode "query=SELECT * { GRAPH ?g1 { ?a ?b ?c } GRAPH ?g2 { ?d ?e ?f } GRAPH ?g3 { ?h ?i ?j } } LIMIT 10000")
status=${result% *}
size=${result#* }

echo "DEBUG: Expected: $STATUS_OK, over $limit bytes. Got: $status, $size bytes"
[ "$status" = "$STATUS_OK" ] || { head -c 2000 "$response"; exit 1; }
[ "$size" -gt "$limit" ] || exit 1
tail -c 200 "$response" | grep -q "</sparql>" || { echo "the result was cut short"; exit 1; }
rm -f "$response"
