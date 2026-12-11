#!/usr/bin/env bash
set -euo pipefail

initialize_dataset "$END_USER_BASE_URL" "$TMP_END_USER_DATASET" "$END_USER_ENDPOINT_URL"
initialize_dataset "$ADMIN_BASE_URL" "$TMP_ADMIN_DATASET" "$ADMIN_ENDPOINT_URL"
purge_cache "$END_USER_VARNISH_SERVICE"
purge_cache "$ADMIN_VARNISH_SERVICE"
purge_cache "$FRONTEND_VARNISH_SERVICE"
reset_packages
clear_ontology

# /ns is not versioned, whether or not the dataspace is: it advertises no TimeMap, TimeGate or Original Resource

namespace_doc="${END_USER_BASE_URL}ns"

headers=$(
curl -k -f -s -I \
  -H "Accept: application/n-triples" \
  "$namespace_doc" \
| tr -d '\r')

echo "DEBUG: Link header of ${namespace_doc}: $(grep -i '^Link:' <<< "$headers" || true)"

for rel in timemap timegate original; do
    if grep -i '^Link:' <<< "$headers" | grep -q "rel=\"${rel}\""; then
        exit 1
    fi
done

# nor do its queries

headers=$(
curl -k -f -s -D - -o /dev/null \
  -G \
  -H 'Accept: application/sparql-results+xml' \
  --data-urlencode "query=ASK {}" \
  "$namespace_doc" \
| tr -d '\r')

for rel in timemap timegate original; do
    if grep -i '^Link:' <<< "$headers" | grep -q "rel=\"${rel}\""; then
        exit 1
    fi
done
