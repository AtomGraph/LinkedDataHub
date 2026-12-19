#!/usr/bin/env bash
set -euo pipefail

# the counterpart of GET-last-memento-link.sh: a document of a dataspace without a versioning repository (the second
# instance's, which no test stack versions) links no Memento. Runs with or without the versioning token

initialize_dataset "$REMOTE_END_USER_BASE_URL" "$TMP_REMOTE_END_USER_DATASET" "$REMOTE_END_USER_ENDPOINT_URL"
initialize_dataset "$REMOTE_ADMIN_BASE_URL" "$TMP_REMOTE_ADMIN_DATASET" "$REMOTE_ADMIN_ENDPOINT_URL"
purge_cache "$END_USER_VARNISH_SERVICE"
purge_cache "$ADMIN_VARNISH_SERVICE"
purge_cache "$FRONTEND_VARNISH_SERVICE"

slug=$(uuidgen | tr '[:upper:]' '[:lower:]')
doc_url="${REMOTE_END_USER_BASE_URL}${slug}/"

echo "<${doc_url}> <http://www.w3.org/1999/02/22-rdf-syntax-ns#type> <https://w3id.org/atomgraph/linkeddatahub/document-hierarchy#Item> .
<${doc_url}> <http://purl.org/dc/terms/title> \"Unversioned\" ." | \
  ldh put \
    -c "$REMOTE_OWNER_CERT_KEYSTORE" \
    -p "$OWNER_CERT_PWD" \
    -t "application/n-triples" \
    "$doc_url"

headers=$(
curl -k -f -s -I \
  -E "$REMOTE_OWNER_CERT_FILE":"$OWNER_CERT_PWD" \
  -H "Accept: application/n-triples" \
  "$doc_url" \
| tr -d '\r')

echo "DEBUG: Link header of <${doc_url}>: $(grep -i '^Link:' <<< "$headers" || true)"

for rel in memento timemap timegate; do
    if grep -i '^Link:' <<< "$headers" | grep -q "$rel"; then
        exit 1
    fi
done
