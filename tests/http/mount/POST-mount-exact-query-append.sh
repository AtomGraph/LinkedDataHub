#!/usr/bin/env bash
set -euo pipefail

initialize_dataset "$END_USER_BASE_URL" "$TMP_END_USER_DATASET" "$END_USER_ENDPOINT_URL"
initialize_dataset "$ADMIN_BASE_URL" "$TMP_ADMIN_DATASET" "$ADMIN_ENDPOINT_URL"
purge_cache "$END_USER_VARNISH_SERVICE"
purge_cache "$ADMIN_VARNISH_SERVICE"
purge_cache "$FRONTEND_VARNISH_SERVICE"
reset_packages
clear_ontology

# A POST to a mount point needs acl:Append, as a POST anywhere does: a SPARQL query sent by POST is refused to a reader
# with acl:Read only, and answered once the reader is granted acl:Append too. The body reaches the target as it was sent

mount_point="${END_USER_BASE_URL}mounted-sparql"

post_query()
{
  curl -k -w "%{http_code}" -o "$1" -s \
    -E "$AGENT_CERT_FILE":"$AGENT_CERT_PWD" \
    -X POST \
    -H "Content-Type: application/x-www-form-urlencoded" \
    -H "Accept: application/sparql-results+xml" \
    --data-urlencode "query=ASK { GRAPH <${END_USER_BASE_URL}> { <${END_USER_BASE_URL}> ?p ?o } }" \
    "$mount_point"
}

ldh admin create authorization \
  -c "$OWNER_CERT_KEYSTORE" \
  -p "$OWNER_CERT_PWD" \
  --label "Read the mounted endpoint" \
  --agent "$AGENT_URI" \
  --to "$mount_point" \
  --read \
  "$ADMIN_BASE_URL"

response=$(mktemp)
status=$(post_query "$response")
echo "DEBUG: POST with acl:Read only. Expected: $STATUS_FORBIDDEN Got: $status"
[ "$status" = "$STATUS_FORBIDDEN" ] || exit 1

ldh admin create authorization \
  -c "$OWNER_CERT_KEYSTORE" \
  -p "$OWNER_CERT_PWD" \
  --label "Query the mounted endpoint" \
  --agent "$AGENT_URI" \
  --to "$mount_point" \
  --append \
  "$ADMIN_BASE_URL"

purge_cache "$ADMIN_VARNISH_SERVICE"

status=$(post_query "$response")
echo "DEBUG: POST with acl:Append. Expected: $STATUS_OK Got: $status"
echo "DEBUG: Body: $(head -c 2000 "$response")"
[ "$status" = "$STATUS_OK" ] || exit 1
grep -q "<boolean>true</boolean>" "$response" || { echo "the mounted endpoint did not answer the POSTed query"; exit 1; }
rm -f "$response"
