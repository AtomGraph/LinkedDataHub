#!/usr/bin/env bash
set -euo pipefail

initialize_dataset "$END_USER_BASE_URL" "$TMP_END_USER_DATASET" "$END_USER_ENDPOINT_URL"
initialize_dataset "$ADMIN_BASE_URL" "$TMP_ADMIN_DATASET" "$ADMIN_ENDPOINT_URL"
purge_cache "$END_USER_VARNISH_SERVICE"
purge_cache "$ADMIN_VARNISH_SERVICE"
purge_cache "$FRONTEND_VARNISH_SERVICE"
reset_packages
clear_ontology


# A query is run with its asker's access only when every SERVICE target it names is trusted with what the asker may
# read: a dataspace or a mount of this deployment, or an endpoint the deployment lists (SERVICE_TRUSTED_ENDPOINTS). The
# engine sends a SERVICE the values of what precedes it, and a query runs for whoever's request carries it, who need not
# have written it, so what the asker may read would reach whichever endpoint the query's author named.
# The owner asks for the admin root document, which only the owners may read (GET-sparql-service-dataspace.sh), in a
# query that also names the second instance's admin endpoint, which this deployment does not list. The whole query is
# answered as an anonymous agent's: the admin dataspace is called anonymously and refuses, and SILENT leaves no result

query="SELECT ?g { SERVICE SILENT <${ADMIN_BASE_URL}sparql> { GRAPH ?g { <${ADMIN_BASE_URL}> ?p ?o } } SERVICE SILENT <${REMOTE_ADMIN_BASE_URL}sparql> { ?g ?b ?c } } LIMIT 1"

results=$(curl -k -f -s -G \
  -E "$OWNER_CERT_FILE":"$OWNER_CERT_PWD" \
  -H "Accept: application/sparql-results+xml" \
  "${END_USER_BASE_URL}sparql" \
  --data-urlencode "query=${query}")

echo "DEBUG: results: ${results}"

if grep -q "<uri>${ADMIN_BASE_URL}</uri>" <<< "$results"; then
  echo "A query naming a SERVICE target that is not trusted was answered with what only its asker may read"
  exit 1
fi

# the same query without the target that is not trusted is the owner's: the admin dataspace answers them

results=$(curl -k -f -s -G \
  -E "$OWNER_CERT_FILE":"$OWNER_CERT_PWD" \
  -H "Accept: application/sparql-results+xml" \
  "${END_USER_BASE_URL}sparql" \
  --data-urlencode "query=SELECT ?g { SERVICE SILENT <${ADMIN_BASE_URL}sparql> { GRAPH ?g { <${ADMIN_BASE_URL}> ?p ?o } } } LIMIT 1")

grep -q "<uri>${ADMIN_BASE_URL}</uri>" <<< "$results" || { echo "SERVICE <${ADMIN_BASE_URL}sparql> did not answer the owner with the admin root document"; exit 1; }
