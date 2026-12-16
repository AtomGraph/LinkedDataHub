#!/usr/bin/env bash
set -euo pipefail

initialize_dataset "$END_USER_BASE_URL" "$TMP_END_USER_DATASET" "$END_USER_ENDPOINT_URL"
initialize_dataset "$ADMIN_BASE_URL" "$TMP_ADMIN_DATASET" "$ADMIN_ENDPOINT_URL"
purge_cache "$END_USER_VARNISH_SERVICE"
purge_cache "$ADMIN_VARNISH_SERVICE"
purge_cache "$FRONTEND_VARNISH_SERVICE"

# A SPARQL query reads, however it is sent: OriginFilter lets another origin POST one, as a page of that origin does with
# a query too long for a GET. An update is a write, which another origin still cannot POST.

origin="https://evil.example"

status=$(curl -k -s -o /dev/null -w "%{http_code}" \
  -E "$OWNER_CERT_FILE":"$OWNER_CERT_PWD" \
  -H "Origin: $origin" \
  -H "Content-Type: application/sparql-query" \
  -H "Accept: application/sparql-results+xml" \
  --data-binary "SELECT * { ?s ?p ?o } LIMIT 1" \
  "${END_USER_BASE_URL}sparql")
echo "DEBUG: cross-origin query POST Expected: $STATUS_OK  Got: $status"
[ "$status" = "$STATUS_OK" ] || exit 1

status=$(curl -k -s -o /dev/null -w "%{http_code}" \
  -E "$OWNER_CERT_FILE":"$OWNER_CERT_PWD" \
  -H "Origin: $origin" \
  -H "Content-Type: application/sparql-update" \
  --data-binary "INSERT DATA { <https://example.org/s> <https://example.org/p> \"o\" }" \
  "${END_USER_BASE_URL}sparql")
echo "DEBUG: cross-origin update POST Expected: $STATUS_FORBIDDEN  Got: $status"
[ "$status" = "$STATUS_FORBIDDEN" ] || exit 1
