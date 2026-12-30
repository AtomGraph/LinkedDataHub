#!/usr/bin/env bash
set -euo pipefail

initialize_dataset "$END_USER_BASE_URL" "$TMP_END_USER_DATASET" "$END_USER_ENDPOINT_URL"
initialize_dataset "$ADMIN_BASE_URL" "$TMP_ADMIN_DATASET" "$ADMIN_ENDPOINT_URL"
purge_cache "$END_USER_VARNISH_SERVICE"
purge_cache "$ADMIN_VARNISH_SERVICE"
purge_cache "$FRONTEND_VARNISH_SERVICE"
reset_packages
clear_ontology

# request read access to the root and every document below it: acl:default next to acl:accessTo

headers=$(curl -o /dev/null -k -s -D - \
  -E "$AGENT_CERT_FILE":"$AGENT_CERT_PWD" \
  -H "Accept: text/turtle" \
  -H "Content-Type: application/x-www-form-urlencoded" \
  --data-urlencode "rdf=" \
  --data-urlencode "sb=request" \
  --data-urlencode "pu=http://www.w3.org/1999/02/22-rdf-syntax-ns#type" \
  --data-urlencode "ou=http://www.w3.org/ns/auth/acl#Authorization" \
  --data-urlencode "pu=http://www.w3.org/ns/auth/acl#agent" \
  --data-urlencode "ou=${AGENT_URI}" \
  --data-urlencode "pu=http://www.w3.org/ns/auth/acl#accessTo" \
  --data-urlencode "ou=${END_USER_BASE_URL}" \
  --data-urlencode "pu=http://www.w3.org/ns/auth/acl#default" \
  --data-urlencode "ou=${END_USER_BASE_URL}" \
  --data-urlencode "pu=http://www.w3.org/ns/auth/acl#mode" \
  --data-urlencode "ou=http://www.w3.org/ns/auth/acl#Read" \
  "${END_USER_BASE_URL}access/request")

status=$(head -n 1 <<< "$headers" | cut -d ' ' -f 2)
location=$(grep -i '^location:' <<< "$headers" | cut -d ' ' -f 2 | tr -d '\r' || true)
echo "DEBUG: Expected status: $STATUS_CREATED"
echo "DEBUG: Got status: $status"
echo "DEBUG: Got location: $location"
[ "$status" = "$STATUS_CREATED" ]
[[ "$location" == "${ADMIN_BASE_URL}"* ]]

# the stored request asks for the root's own document and, with lacl:requestDefault, for the documents below it

request=$(ldh get \
  -c "$OWNER_CERT_KEYSTORE" \
  -p "$OWNER_CERT_PWD" \
  --accept "application/n-triples" \
  "$location")

echo "DEBUG: Got request: $request"
grep -q "<https://w3id.org/atomgraph/linkeddatahub/admin/acl#requestAccessTo> <${END_USER_BASE_URL}>" <<< "$request"
grep -q "<https://w3id.org/atomgraph/linkeddatahub/admin/acl#requestDefault> <${END_USER_BASE_URL}>" <<< "$request"
grep -q "<https://w3id.org/atomgraph/linkeddatahub/admin/acl#requestMode> <http://www.w3.org/ns/auth/acl#Read>" <<< "$request"

# a request without acl:default stores no lacl:requestDefault

headers=$(curl -o /dev/null -k -s -D - \
  -E "$AGENT_CERT_FILE":"$AGENT_CERT_PWD" \
  -H "Accept: text/turtle" \
  -H "Content-Type: application/x-www-form-urlencoded" \
  --data-urlencode "rdf=" \
  --data-urlencode "sb=request" \
  --data-urlencode "pu=http://www.w3.org/1999/02/22-rdf-syntax-ns#type" \
  --data-urlencode "ou=http://www.w3.org/ns/auth/acl#Authorization" \
  --data-urlencode "pu=http://www.w3.org/ns/auth/acl#agent" \
  --data-urlencode "ou=${AGENT_URI}" \
  --data-urlencode "pu=http://www.w3.org/ns/auth/acl#accessTo" \
  --data-urlencode "ou=${END_USER_BASE_URL}" \
  --data-urlencode "pu=http://www.w3.org/ns/auth/acl#mode" \
  --data-urlencode "ou=http://www.w3.org/ns/auth/acl#Read" \
  "${END_USER_BASE_URL}access/request")

location=$(grep -i '^location:' <<< "$headers" | cut -d ' ' -f 2 | tr -d '\r' || true)
echo "DEBUG: Got location: $location"

request=$(ldh get \
  -c "$OWNER_CERT_KEYSTORE" \
  -p "$OWNER_CERT_PWD" \
  --accept "application/n-triples" \
  "$location")

echo "DEBUG: Got request: $request"
grep -q "<https://w3id.org/atomgraph/linkeddatahub/admin/acl#requestAccessTo> <${END_USER_BASE_URL}>" <<< "$request"
if grep -q "<https://w3id.org/atomgraph/linkeddatahub/admin/acl#requestDefault>" <<< "$request"; then
  echo "DEBUG: lacl:requestDefault stored without acl:default"
  exit 1
fi
