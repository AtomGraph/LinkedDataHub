#!/usr/bin/env bash
set -euo pipefail

initialize_dataset "$END_USER_BASE_URL" "$TMP_END_USER_DATASET" "$END_USER_ENDPOINT_URL"
initialize_dataset "$ADMIN_BASE_URL" "$TMP_ADMIN_DATASET" "$ADMIN_ENDPOINT_URL"
purge_cache "$END_USER_VARNISH_SERVICE"
purge_cache "$ADMIN_VARNISH_SERVICE"
purge_cache "$FRONTEND_VARNISH_SERVICE"
reset_packages
clear_ontology

# A mounted request is authorized like any other: nobody granted anonymous readers the mount point, so an anonymous query
# through it is refused before it reaches the target. And an agent with no authorization on it, the same

mount_point="${END_USER_BASE_URL}mounted-sparql"

status=$(curl -k -w "%{http_code}" -o /dev/null -s -G \
  -H "Accept: application/sparql-results+xml" \
  "$mount_point" \
  --data-urlencode "query=ASK { ?s ?p ?o }")

echo "DEBUG: anonymous. Expected: $STATUS_FORBIDDEN Got: $status"
[ "$status" = "$STATUS_FORBIDDEN" ] || exit 1

status=$(curl -k -w "%{http_code}" -o /dev/null -s -G \
  -E "$AGENT_CERT_FILE":"$AGENT_CERT_PWD" \
  -H "Accept: application/sparql-results+xml" \
  "$mount_point" \
  --data-urlencode "query=ASK { ?s ?p ?o }")

echo "DEBUG: agent without an authorization. Expected: $STATUS_FORBIDDEN Got: $status"
[ "$status" = "$STATUS_FORBIDDEN" ] || exit 1
