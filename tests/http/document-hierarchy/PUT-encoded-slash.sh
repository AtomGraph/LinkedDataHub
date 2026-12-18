#!/usr/bin/env bash
set -euo pipefail

initialize_dataset "$END_USER_BASE_URL" "$TMP_END_USER_DATASET" "$END_USER_ENDPOINT_URL"
initialize_dataset "$ADMIN_BASE_URL" "$TMP_ADMIN_DATASET" "$ADMIN_ENDPOINT_URL"
purge_cache "$END_USER_VARNISH_SERVICE"
purge_cache "$ADMIN_VARNISH_SERVICE"
purge_cache "$FRONTEND_VARNISH_SERVICE"
reset_packages
clear_ontology

# add agent to the writers group

ldh admin add agent \
  -c "$OWNER_CERT_KEYSTORE" \
  -p "$OWNER_CERT_PWD" \
  --agent "$AGENT_URI" \
  "${ADMIN_BASE_URL}acl/groups/writers/"

# A path holding an encoded slash (%2F) is one of the URIs the Servlet 6 specification calls suspicious, and the
# connectors refuse those with 400 (rejectSuspiciousURIs): a document is not created at such a URI, nor read at it.
# --path-as-is keeps curl from normalising the path

item="${END_USER_BASE_URL}owner%2Fname/"

status=$(curl -k -s --path-as-is -o /dev/null -w "%{http_code}" \
  -E "$AGENT_CERT_FILE":"$AGENT_CERT_PWD" \
  -X PUT \
  -H "Accept: application/n-triples" \
  -F "rdf=" \
  -F "su=${item}" \
  -F "pu=http://purl.org/dc/terms/title" \
  -F "ol=Encoded slash" \
  "$item")

echo "DEBUG: PUT owner%2Fname/ Expected: $STATUS_BAD_REQUEST  Got: $status"
[ "$status" = "$STATUS_BAD_REQUEST" ]

status=$(curl -k -s --path-as-is -o /dev/null -w "%{http_code}" \
  -E "$AGENT_CERT_FILE":"$AGENT_CERT_PWD" \
  -H "Accept: application/n-triples" \
  "$item")

echo "DEBUG: GET owner%2Fname/ Expected: $STATUS_BAD_REQUEST  Got: $status"
[ "$status" = "$STATUS_BAD_REQUEST" ]
