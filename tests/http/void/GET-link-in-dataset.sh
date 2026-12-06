#!/usr/bin/env bash
set -euo pipefail

initialize_dataset "$END_USER_BASE_URL" "$TMP_END_USER_DATASET" "$END_USER_ENDPOINT_URL"
initialize_dataset "$ADMIN_BASE_URL" "$TMP_ADMIN_DATASET" "$ADMIN_ENDPOINT_URL"
purge_cache "$END_USER_VARNISH_SERVICE"
purge_cache "$ADMIN_VARNISH_SERVICE"
purge_cache "$FRONTEND_VARNISH_SERVICE"

# A document's response links the dataset its dataspace's endpoint serves (rel=void:inDataset), which the dataspace
# describes at the well-known VoID URI: the drawer's class list reads the largest classes from that description, and
# counts them live where a store links none. Both dataspaces of the pair link their own.

void="http://rdfs.org/ns/void#"

headers=$(mktemp)
trap 'rm -f "$headers"' EXIT

for base in "$END_USER_BASE_URL" "$ADMIN_BASE_URL"; do
  curl -k -f -s -o /dev/null -D "$headers" \
    -E "$OWNER_CERT_FILE":"$OWNER_CERT_PWD" \
    -H "Accept: application/rdf+xml" \
    "$base"

  link=$(grep -i '^link:' "$headers" | tr ',' '\n' | grep "${void}inDataset" || true)
  expected="<${base}.well-known/void#dataset>"
  echo "DEBUG: Expected: $expected"
  echo "DEBUG: Got: $link"
  echo "$link" | grep -q -F "$expected" || exit 1
done
