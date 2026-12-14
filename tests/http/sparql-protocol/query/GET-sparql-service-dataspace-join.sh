#!/usr/bin/env bash
set -euo pipefail

initialize_dataset "$END_USER_BASE_URL" "$TMP_END_USER_DATASET" "$END_USER_ENDPOINT_URL"
initialize_dataset "$ADMIN_BASE_URL" "$TMP_ADMIN_DATASET" "$ADMIN_ENDPOINT_URL"
purge_cache "$END_USER_VARNISH_SERVICE"
purge_cache "$ADMIN_VARNISH_SERVICE"
purge_cache "$FRONTEND_VARNISH_SERVICE"
reset_packages
clear_ontology

# A join across dataspaces is many SERVICE calls, not one: the triplestore calls the other dataspace's endpoint once
# per solution of the pattern before the SERVICE. Those calls reach the endpoint through the reverse proxy, which rate
# limits a client's queries (2 a second, a burst of 10), so they have to pass as the deployment's own requests, as the
# platform's do. Here 30 solutions join the admin dataspace's root document, each by a call of its own, and every one
# of them has to be answered

count=30
values=$(seq -s ' ' 1 "$count")

response=$(mktemp)
status=$(curl -k -s -G -w "%{http_code}" -o "$response" \
  -E "$OWNER_CERT_FILE":"$OWNER_CERT_PWD" \
  -H "Accept: application/sparql-results+xml" \
  "${END_USER_BASE_URL}sparql" \
  --data-urlencode "query=SELECT DISTINCT ?i { VALUES ?i { ${values} } SERVICE <${ADMIN_BASE_URL}sparql> { GRAPH ?g { <${ADMIN_BASE_URL}> ?p ?o } } }")

joined=$(grep -c '<binding name="i">' "$response" || true)

echo "DEBUG: Expected: $STATUS_OK with $count solutions"
echo "DEBUG: Got: $status with $joined solutions"
[ "$status" = "$STATUS_OK" ] && [ "$joined" = "$count" ] || { echo "DEBUG: body: $(head -c 2000 "$response")"; }
rm "$response"

[ "$status" = "$STATUS_OK" ] || { echo "a join of $count solutions with SERVICE <${ADMIN_BASE_URL}sparql> failed"; exit 1; }
[ "$joined" = "$count" ] || { echo "SERVICE <${ADMIN_BASE_URL}sparql> joined $joined of $count solutions"; exit 1; }
