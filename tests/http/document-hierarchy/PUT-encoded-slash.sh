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

# A document whose URI holds an encoded slash (%2F) in a segment, such as one named after "owner/name", is created
# and read at that URI. Tomcat answered such a path 400 before it reached the platform. The %2F stays part of its
# segment: the document is not the one at owner/name/. --path-as-is keeps curl from normalising the path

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

echo "DEBUG: PUT owner%2Fname/ Expected: $STATUS_CREATED  Got: $status"
[ "$status" = "$STATUS_CREATED" ]

item_ntriples=$(curl -k -f -s --path-as-is \
  -E "$AGENT_CERT_FILE":"$AGENT_CERT_PWD" \
  -H "Accept: application/n-triples" \
  "$item")
echo "DEBUG: Created document:"
echo "$item_ntriples"

grep -qF "<${item}> <http://purl.org/dc/terms/title> \"Encoded slash\"" <<< "$item_ntriples"

# the path with a decoded slash is another document, which does not exist

status=$(curl -k -s --path-as-is -o /dev/null -w "%{http_code}" \
  -E "$AGENT_CERT_FILE":"$AGENT_CERT_PWD" \
  -H "Accept: application/n-triples" \
  "${END_USER_BASE_URL}owner/name/")

echo "DEBUG: GET owner/name/ Expected: not $STATUS_OK  Got: $status"
[ "$status" != "$STATUS_OK" ]
