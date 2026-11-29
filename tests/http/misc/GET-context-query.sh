#!/usr/bin/env bash
set -euo pipefail

initialize_dataset "$END_USER_BASE_URL" "$TMP_END_USER_DATASET" "$END_USER_ENDPOINT_URL"
initialize_dataset "$ADMIN_BASE_URL" "$TMP_ADMIN_DATASET" "$ADMIN_ENDPOINT_URL"
purge_cache "$END_USER_VARNISH_SERVICE"
purge_cache "$ADMIN_VARNISH_SERVICE"
purge_cache "$FRONTEND_VARNISH_SERVICE"

# the public dataspace context answers SPARQL, anonymously, as <ns> does: by GET with ?query=, and POSTed as a form or as
# the query itself - which is how a view's block sends its query - over the same public context, its wiring withheld

select='PREFIX lds: <https://w3id.org/atomgraph/linkeddatahub/dataspaces#> SELECT ?origin WHERE { ?dataspace a lds:EndUserDataspace ; lds:origin ?origin }'
origin="${END_USER_BASE_URL%/}"

results=$(curl -k -f -s -G -H "Accept: application/sparql-results+xml" --data-urlencode "query=$select" "${END_USER_BASE_URL}context")
echo "$results" | grep -q "<uri>${origin}</uri>" || { echo "DEBUG: GET ?query= does not list ${origin}:"; echo "$results"; exit 1; }

results=$(curl -k -f -s -H "Accept: application/sparql-results+xml" --data-urlencode "query=$select" "${END_USER_BASE_URL}context")
echo "$results" | grep -q "<uri>${origin}</uri>" || { echo "DEBUG: a POSTed form does not list ${origin}:"; echo "$results"; exit 1; }

# as a view sends it: the query itself, POSTed, describing what it selects
results=$(curl -k -f -s -H "Content-Type: application/sparql-query" -H "Accept: application/n-triples" --data-binary "DESCRIBE ?dataspace WHERE { ?dataspace <https://w3id.org/atomgraph/linkeddatahub/dataspaces#origin> <${origin}> }" "${END_USER_BASE_URL}context")
echo "$results" | grep -q "<https://w3id.org/atomgraph/linkeddatahub/dataspaces#origin> <${origin}>" || { echo "DEBUG: a POSTed query does not describe ${origin}:"; echo "$results"; exit 1; }

wiring=$(curl -k -f -s -G -H "Accept: application/sparql-results+xml" --data-urlencode 'query=ASK { { ?s a <http://www.w3.org/ns/sparql-service-description#Service> } UNION { ?s <https://w3id.org/atomgraph/linkeddatahub/dataspaces#service> ?o } }' "${END_USER_BASE_URL}context")
echo "$wiring" | grep -q '<boolean>false</boolean>' || { echo "DEBUG: a query over the context reaches its wiring:"; echo "$wiring"; exit 1; }
