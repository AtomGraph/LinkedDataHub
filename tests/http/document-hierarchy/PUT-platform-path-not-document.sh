#!/usr/bin/env bash
set -euo pipefail

initialize_dataset "$END_USER_BASE_URL" "$TMP_END_USER_DATASET" "$END_USER_ENDPOINT_URL"
initialize_dataset "$ADMIN_BASE_URL" "$TMP_ADMIN_DATASET" "$ADMIN_ENDPOINT_URL"
purge_cache "$END_USER_VARNISH_SERVICE"
purge_cache "$ADMIN_VARNISH_SERVICE"
purge_cache "$FRONTEND_VARNISH_SERVICE"
reset_packages
clear_ontology

# The platform's own paths (Dispatcher's literal @Path templates) own their whole subtree, not just their URI: JAX-RS
# matches a sub-resource locator's template followed by any suffix, and prefers it to the documents' {path: .*}. So the
# template with a trailing slash is the platform's resource, a path beneath it is 404 to matching, and neither is ever a
# document, even for the owner. A PUT beneath one never gets that far: AuthorizationFilter runs before matching and checks
# a missing document's parent, a platform path no authorization names, so it is 403. formal/dataspaces models this as
# Deployment.reserved (Reserved.lean)

# assert that the store holds no graph with the given URI

assert_no_graph()
{
    local graph="$1" result

    result=$(curl -s -G \
      -H "Accept: application/sparql-results+json" \
      --data-urlencode "query=ASK { GRAPH <${graph}> { ?s ?p ?o } }" \
      "$END_USER_ENDPOINT_URL")
    echo "DEBUG: graph <${graph}> in the store: $result"
    grep -q '"boolean" *: *false' <<< "$result"
}

# put_document <uri>: the status of a PUT that would create a document at the URI

put_document()
{
    local uri="$1"

    curl -k -w "%{http_code}" -o /dev/null -s \
      -E "$OWNER_CERT_FILE":"$OWNER_CERT_PWD" \
      -X PUT \
      -H "Accept: application/n-triples" \
      -H "Content-Type: application/n-triples" \
      --data-binary @- \
      "$uri" <<EOF
<${uri}> <http://purl.org/dc/terms/title> "Not a document" .
EOF
}

# beneath a platform path: refused, and no document

for path in "sparql/beneath/" "context/beneath/" "settings/beneath/" "uploads/0123456789abcdef/beneath/" "access/requestx/"; do
    uri="${END_USER_BASE_URL}${path}"
    actual=$(put_document "$uri")
    echo "DEBUG: PUT <${uri}>: Expected: $STATUS_FORBIDDEN Got: $actual"
    [ "$actual" = "$STATUS_FORBIDDEN" ] || exit 1
    assert_no_graph "$uri"
done

# the platform path with a trailing slash: the platform's resource, which takes no PUT

uri="${END_USER_BASE_URL}sparql/"
actual=$(put_document "$uri")
echo "DEBUG: PUT <${uri}>: Expected: $STATUS_METHOD_NOT_ALLOWED Got: $actual"
[ "$actual" = "$STATUS_METHOD_NOT_ALLOWED" ] || exit 1
assert_no_graph "$uri"

# a path that only starts with a platform path's characters is the documents': the match stops at a segment boundary

uri="${END_USER_BASE_URL}sparqlx/"
actual=$(put_document "$uri")
echo "DEBUG: PUT <${uri}>: Expected: $STATUS_CREATED Got: $actual"
[ "$actual" = "$STATUS_CREATED" ] || exit 1
