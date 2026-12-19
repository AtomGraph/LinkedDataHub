#!/usr/bin/env bash
set -euo pipefail

# requires the end-user dataspace configured with lds:versioningRepository, under the path prefix $VERSIONING_PATH_PREFIX
# ("graphs" by default), and VERSIONING_BACKEND naming where it is (see versioning_enabled in run.sh)

if ! versioning_enabled; then
    echo "SKIPPED: graph versioning is not configured for the suite"
    exit 0
fi

initialize_dataset "$END_USER_BASE_URL" "$TMP_END_USER_DATASET" "$END_USER_ENDPOINT_URL"
initialize_dataset "$ADMIN_BASE_URL" "$TMP_ADMIN_DATASET" "$ADMIN_ENDPOINT_URL"
purge_cache "$END_USER_VARNISH_SERVICE"
purge_cache "$ADMIN_VARNISH_SERVICE"
purge_cache "$FRONTEND_VARNISH_SERVICE"
reset_packages
clear_ontology

# add agent to the writers group

ldh admin add agent \
  -c "$OWNER_CERT_KEYSTORE" \
  -p "$OWNER_CERT_PWD" \
  --agent "$AGENT_URI" \
  "${ADMIN_BASE_URL}acl/groups/writers/"

slug=$(uuidgen | tr '[:upper:]' '[:lower:]')
doc_url="${END_USER_BASE_URL}${slug}/"
path="${VERSIONING_PATH_PREFIX:-graphs}/${slug}.nt"

# create a document and wait for its file to appear

echo "<${doc_url}> <http://www.w3.org/1999/02/22-rdf-syntax-ns#type> <https://w3id.org/atomgraph/linkeddatahub/document-hierarchy#Item> .
<${doc_url}> <http://purl.org/dc/terms/title> \"To be deleted\" ." | \
  ldh put \
    -c "$AGENT_CERT_KEYSTORE" \
    -p "$AGENT_CERT_PWD" \
    -t "application/n-triples" \
    "$doc_url"

# the poll is the assertion: re-reading the file after it succeeded only asks GitHub the same
# question again, and a read that just returned the file can still 404 moments later

found=""

for i in $(seq 1 30); do
    if versioning_file_exists "$path"; then
        found=1
        break
    fi
    sleep 1
done

if [ -z "$found" ]; then
    exit 1
fi

# delete the document and check that the file disappears

ldh delete \
  -c "$AGENT_CERT_KEYSTORE" \
  -p "$AGENT_CERT_PWD" \
  "$doc_url"

for i in $(seq 1 30); do
    if ! versioning_file_exists "$path"; then
        exit 0
    fi
    sleep 1
done

exit 1
