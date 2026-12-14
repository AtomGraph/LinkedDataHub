#!/usr/bin/env bash
set -euo pipefail

initialize_dataset "$END_USER_BASE_URL" "$TMP_END_USER_DATASET" "$END_USER_ENDPOINT_URL"
initialize_dataset "$ADMIN_BASE_URL" "$TMP_ADMIN_DATASET" "$ADMIN_ENDPOINT_URL"
purge_cache "$END_USER_VARNISH_SERVICE"
purge_cache "$ADMIN_VARNISH_SERVICE"
purge_cache "$FRONTEND_VARNISH_SERVICE"
reset_packages
clear_ontology

# /ns is an endpoint, not a document, and has no versions: a request for a Memento, the TimeMap or the TimeGate is not
# found, rather than answered with the current ontology

namespace_doc="${END_USER_BASE_URL}ns"

# the endpoint itself answers

curl -k -w "%{http_code}\n" -o /dev/null -s \
  -H "Accept: application/n-triples" \
  "$namespace_doc" \
| grep -q "$STATUS_OK"

for query in "version=0123456789abcdef0123456789abcdef01234567" "timemap" "timegate"; do
    status=$(
    curl -k -w "%{http_code}" -o /dev/null -s \
      -H "Accept: application/n-triples" \
      "${namespace_doc}?${query}")
    echo "DEBUG: GET ${namespace_doc}?${query}. Expected: ${STATUS_NOT_FOUND}  Got: ${status}"
    [ "$status" = "$STATUS_NOT_FOUND" ]
done

# so is a query sent to a Memento of it, by GET and by POST

status=$(
curl -k -w "%{http_code}" -o /dev/null -s \
  -G \
  -H 'Accept: application/sparql-results+xml' \
  --data-urlencode "version=0123456789abcdef0123456789abcdef01234567" \
  --data-urlencode "query=ASK {}" \
  "$namespace_doc")
echo "DEBUG: GET query of a Memento of ${namespace_doc}. Expected: ${STATUS_NOT_FOUND}  Got: ${status}"
[ "$status" = "$STATUS_NOT_FOUND" ]

status=$(
curl -k -w "%{http_code}" -o /dev/null -s \
  -H 'Accept: application/sparql-results+xml' \
  --data-urlencode "query=ASK {}" \
  "${namespace_doc}?version=0123456789abcdef0123456789abcdef01234567")
echo "DEBUG: POST query to a Memento of ${namespace_doc}. Expected: ${STATUS_NOT_FOUND}  Got: ${status}"
[ "$status" = "$STATUS_NOT_FOUND" ]
