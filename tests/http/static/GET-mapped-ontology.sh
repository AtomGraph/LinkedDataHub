#!/usr/bin/env bash
set -euo pipefail

initialize_dataset "$END_USER_BASE_URL" "$TMP_END_USER_DATASET" "$END_USER_ENDPOINT_URL"
initialize_dataset "$ADMIN_BASE_URL" "$TMP_ADMIN_DATASET" "$ADMIN_ENDPOINT_URL"
purge_cache "$END_USER_VARNISH_SERVICE"
purge_cache "$ADMIN_VARNISH_SERVICE"
purge_cache "$FRONTEND_VARNISH_SERVICE"
reset_packages
clear_ontology

# A document the platform maps to its own copy (prefix-mapping.ttl) is served as RDF/XML under /static/ontologies/, by
# its URI without the scheme (OntologyServlet), to anyone, and cached as the other static files are. The browser client
# loads the system ontologies from there; any other path under it is 404.

response=$(mktemp)
headers=$(curl -k -s -D - -o "$response" \
  "${END_USER_BASE_URL}static/ontologies/www.w3.org/2000/01/rdf-schema" | tr -d '\r')
echo "DEBUG: headers: $headers"

status=$(head -1 <<< "$headers" | cut -d' ' -f2)
echo "DEBUG: Expected: $STATUS_OK Got: $status"
[ "$status" = "$STATUS_OK" ] || exit 1
grep -qi '^content-type: application/rdf+xml' <<< "$headers" || { echo "DEBUG: not RDF/XML"; exit 1; }
grep -qi '^cache-control: .*public' <<< "$headers" || { echo "DEBUG: not cached as a static file"; exit 1; }
# the graph the server reads: RDFS describes rdfs:Class
grep -q 'rdf:about="http://www.w3.org/2000/01/rdf-schema#Class"' "$response" || { echo "DEBUG: no rdfs:Class in $(head -c 300 "$response")"; exit 1; }
rm -f "$response"

status=$(curl -k -s -o /dev/null -w '%{http_code}' "${END_USER_BASE_URL}static/ontologies/example.org/not-mapped")
echo "DEBUG: unmapped: Expected: $STATUS_NOT_FOUND Got: $status"
[ "$status" = "$STATUS_NOT_FOUND" ] || exit 1
