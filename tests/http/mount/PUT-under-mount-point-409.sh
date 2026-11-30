#!/usr/bin/env bash
set -euo pipefail

initialize_dataset "$END_USER_BASE_URL" "$TMP_END_USER_DATASET" "$END_USER_ENDPOINT_URL"
initialize_dataset "$ADMIN_BASE_URL" "$TMP_ADMIN_DATASET" "$ADMIN_ENDPOINT_URL"
purge_cache "$END_USER_VARNISH_SERVICE"
purge_cache "$ADMIN_VARNISH_SERVICE"
purge_cache "$FRONTEND_VARNISH_SERVICE"
reset_packages
clear_ontology

# A document under a mount point would hang off a URI that is another server's: the store refuses to create one there.
# The exact mount point mounted-sparql maps its own URI; a container beneath its path is refused with 409, though the
# owner may create documents in the root container it would go in

document="${END_USER_BASE_URL}mounted-sparql/"

status=$(printf '<%s> <http://www.w3.org/1999/02/22-rdf-syntax-ns#type> <https://w3id.org/atomgraph/linkeddatahub/document-hierarchy#Container> .\n<%s> <http://purl.org/dc/terms/title> "Under a mount point" .\n' "$document" "$document" \
| curl -k -w "%{http_code}" -o /dev/null -s \
  -E "$OWNER_CERT_FILE":"$OWNER_CERT_PWD" \
  -X PUT \
  -H "Accept: application/n-triples" \
  -H "Content-Type: application/n-triples" \
  -H "If-None-Match: *" \
  --data-binary @- \
  "$document")

echo "DEBUG: Expected: $STATUS_CONFLICT Got: $status"
[ "$status" = "$STATUS_CONFLICT" ] || exit 1

# and nothing was written: the store has no graph there

answer=$(curl -s -G \
  -H "Accept: application/sparql-results+xml" \
  "$END_USER_ENDPOINT_URL" \
  --data-urlencode "query=ASK { GRAPH <${document}> { ?s ?p ?o } }")

echo "DEBUG: the refused document's graph: $answer"
grep -q "<boolean>false</boolean>" <<< "$answer" || exit 1
