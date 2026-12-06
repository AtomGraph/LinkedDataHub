#!/usr/bin/env bash
set -euo pipefail

initialize_dataset "$END_USER_BASE_URL" "$TMP_END_USER_DATASET" "$END_USER_ENDPOINT_URL"
initialize_dataset "$ADMIN_BASE_URL" "$TMP_ADMIN_DATASET" "$ADMIN_ENDPOINT_URL"
purge_cache "$END_USER_VARNISH_SERVICE"
purge_cache "$ADMIN_VARNISH_SERVICE"
purge_cache "$FRONTEND_VARNISH_SERVICE"
reset_packages
clear_ontology

# A query may name a mounted URI as its SERVICE, though it lies on a dataspace origin, where nothing but the dataspace's
# /sparql is otherwise accepted. The store calls it through the front door on the asker's behalf, so the mount's access
# rule decides: here the owner, granted acl:Read and acl:Append on the mount point (config/system.trig: mounted-sparql onto
# the end-user dataset), gets the root document's graph through it

mount_point="${END_USER_BASE_URL}mounted-sparql"

ldh admin create authorization \
  -c "$OWNER_CERT_KEYSTORE" \
  -p "$OWNER_CERT_PWD" \
  --label "Query the mounted endpoint" \
  --agent "$OWNER_URI" \
  --to "$mount_point" \
  --read \
  --append \
  "$ADMIN_BASE_URL"

results=$(curl -k -f -s -G \
  -E "$OWNER_CERT_FILE":"$OWNER_CERT_PWD" \
  -H "Accept: application/sparql-results+xml" \
  "${END_USER_BASE_URL}sparql" \
  --data-urlencode "query=SELECT ?g { SERVICE <${mount_point}> { GRAPH ?g { <${END_USER_BASE_URL}> ?p ?o } } } LIMIT 1")

echo "DEBUG: results: ${results}"

grep -q "<uri>${END_USER_BASE_URL}</uri>" <<< "$results" || { echo "SERVICE <${mount_point}> did not answer the owner"; exit 1; }
