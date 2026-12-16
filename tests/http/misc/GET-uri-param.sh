#!/usr/bin/env bash
set -euo pipefail

initialize_dataset "$END_USER_BASE_URL" "$TMP_END_USER_DATASET" "$END_USER_ENDPOINT_URL"
initialize_dataset "$ADMIN_BASE_URL" "$TMP_ADMIN_DATASET" "$ADMIN_ENDPOINT_URL"
purge_cache "$END_USER_VARNISH_SERVICE"
purge_cache "$ADMIN_VARNISH_SERVICE"
purge_cache "$FRONTEND_VARNISH_SERVICE"

# ?uri= naming another origin's document is the address of the page that browses it: a browser's navigation gets the app
# shell, whose client reads the document from its own origin, and the server serves nothing of the document itself -
# there is no Linked Data proxy. A ?uri= that is not http(s) is refused, and one naming this dataspace's own document is
# that document.

remote="https://example.org/some/doc"

# the shell, for a browser
status=$(curl -k -s -o /dev/null -w "%{http_code}" \
  -E "$OWNER_CERT_FILE":"$OWNER_CERT_PWD" \
  -H "Accept: text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8" \
  --url-query "uri=$remote" \
  "$END_USER_BASE_URL")
echo "DEBUG: GET ?uri=<remote> as HTML Expected: $STATUS_OK  Got: $status"
[ "$status" = "$STATUS_OK" ] || exit 1

# the document itself, in RDF or anything else: not served here
for accept in "application/rdf+xml" "text/turtle" "*/*"; do
  status=$(curl -k -s -o /dev/null -w "%{http_code}" \
    -E "$OWNER_CERT_FILE":"$OWNER_CERT_PWD" \
    -H "Accept: $accept" \
    --url-query "uri=$remote" \
    "$END_USER_BASE_URL")
  echo "DEBUG: GET ?uri=<remote> as $accept Expected: $STATUS_NOT_FOUND  Got: $status"
  [ "$status" = "$STATUS_NOT_FOUND" ] || exit 1
done

# nor written to
status=$(curl -k -s -o /dev/null -w "%{http_code}" \
  -E "$OWNER_CERT_FILE":"$OWNER_CERT_PWD" \
  -X PATCH \
  -H "Content-Type: application/sparql-update" \
  --data-binary "INSERT DATA { <https://example.org/s> <https://example.org/p> \"o\" }" \
  --url-query "uri=$remote" \
  "$END_USER_BASE_URL")
echo "DEBUG: PATCH ?uri=<remote> Expected: $STATUS_NOT_FOUND  Got: $status"
[ "$status" = "$STATUS_NOT_FOUND" ] || exit 1

# not http(s): refused, for a browser too
status=$(curl -k -s -o /dev/null -w "%{http_code}" \
  -E "$OWNER_CERT_FILE":"$OWNER_CERT_PWD" \
  -H "Accept: text/html" \
  --url-query "uri=javascript:alert(1)" \
  "$END_USER_BASE_URL")
echo "DEBUG: GET ?uri=javascript: Expected: $STATUS_BAD_REQUEST  Got: $status"
[ "$status" = "$STATUS_BAD_REQUEST" ] || exit 1

# this dataspace's own document is that document
status=$(curl -k -s -o /dev/null -w "%{http_code}" \
  -E "$OWNER_CERT_FILE":"$OWNER_CERT_PWD" \
  -H "Accept: application/n-triples" \
  --url-query "uri=$END_USER_BASE_URL" \
  "$END_USER_BASE_URL")
echo "DEBUG: GET ?uri=<own root> as N-Triples Expected: $STATUS_OK  Got: $status"
[ "$status" = "$STATUS_OK" ] || exit 1
