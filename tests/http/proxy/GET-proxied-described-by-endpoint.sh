#!/usr/bin/env bash
set -euo pipefail

initialize_dataset "$END_USER_BASE_URL" "$TMP_END_USER_DATASET" "$END_USER_ENDPOINT_URL"
initialize_dataset "$ADMIN_BASE_URL" "$TMP_ADMIN_DATASET" "$ADMIN_ENDPOINT_URL"
purge_cache "$END_USER_VARNISH_SERVICE"
purge_cache "$ADMIN_VARNISH_SERVICE"
purge_cache "$FRONTEND_VARNISH_SERVICE"
reset_packages
clear_ontology

# ?uri=X&endpoint=E: the proxy asks the SPARQL endpoint E to DESCRIBE X instead of dereferencing X. A resource a view drew
# from another endpoint need not resolve (a virtual graph's), so its row is opened this way. The resource here is the
# admin dataspace's readers group, described by the admin's own endpoint, another origin, through the end-user proxy.
# The owner is used because the admin SPARQL endpoint is ACL-protected.

group="${ADMIN_BASE_URL}acl/groups/readers/#this"

described=$(curl -k -f -s \
  -G \
  -E "$OWNER_CERT_FILE":"$OWNER_CERT_PWD" \
  -H 'Accept: application/n-triples' \
  --data-urlencode "uri=${group}" \
  --data-urlencode "endpoint=${ADMIN_BASE_URL}sparql" \
  "$END_USER_BASE_URL")

# the group's own description, fragment and all: what DESCRIBE <…#this> returns, which a GET of its document would not
# give alone (the document's triples are about the document too)
if ! echo "$described" | grep -q "<${group}> <http://www.w3.org/1999/02/22-rdf-syntax-ns#type> <http://xmlns.com/foaf/0.1/Group>"; then
    echo "the group is not described: $described"
    exit 1
fi
if echo "$described" | grep -q "<${ADMIN_BASE_URL}acl/groups/readers/> <http://xmlns.com/foaf/0.1/primaryTopic>"; then
    echo "the document was dereferenced instead of the resource described: $described"
    exit 1
fi
