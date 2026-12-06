#!/usr/bin/env bash
set -euo pipefail

initialize_dataset "$END_USER_BASE_URL" "$TMP_END_USER_DATASET" "$END_USER_ENDPOINT_URL"
initialize_dataset "$ADMIN_BASE_URL" "$TMP_ADMIN_DATASET" "$ADMIN_ENDPOINT_URL"
purge_cache "$END_USER_VARNISH_SERVICE"
purge_cache "$ADMIN_VARNISH_SERVICE"
purge_cache "$FRONTEND_VARNISH_SERVICE"
reset_packages
clear_ontology

# The dataspace's VoID description (/.well-known/void) names its dataset and the SPARQL endpoint it is queried at. It
# counts what the endpoint holds, so it is readable exactly when the endpoint is: not anonymously, until
# `ldh admin make-public` lets anyone query the endpoint.

void="http://rdfs.org/ns/void#"
rdf="http://www.w3.org/1999/02/22-rdf-syntax-ns#"
dataset="${END_USER_BASE_URL}.well-known/void#dataset"

description=$(curl -k -f -s \
  -E "$OWNER_CERT_FILE":"$OWNER_CERT_PWD" \
  -H "Accept: application/n-triples" \
  "${END_USER_BASE_URL}.well-known/void")

echo "DEBUG: description:"
echo "$description"
echo "$description" | grep -q -F "<${dataset}> <${rdf}type> <${void}Dataset>" || { echo "DEBUG: no void:Dataset <${dataset}>"; exit 1; }
echo "$description" | grep -q -F "<${dataset}> <${void}sparqlEndpoint> <${END_USER_BASE_URL}sparql>" || { echo "DEBUG: no void:sparqlEndpoint"; exit 1; }

anonymous_status()
{
    curl -k -s -o /dev/null -w "%{http_code}" -H "Accept: application/n-triples" "${END_USER_BASE_URL}.well-known/void"
}

status=$(anonymous_status)
echo "DEBUG: anonymous GET before make-public. Expected: $STATUS_FORBIDDEN Got: $status"
[ "$status" = "$STATUS_FORBIDDEN" ] || exit 1

ldh admin make-public \
  -c "$OWNER_CERT_KEYSTORE" \
  -p "$OWNER_CERT_PWD" \
  "$END_USER_BASE_URL"

status=$(anonymous_status)
echo "DEBUG: anonymous GET after make-public. Expected: $STATUS_OK Got: $status"
[ "$status" = "$STATUS_OK" ] || exit 1
