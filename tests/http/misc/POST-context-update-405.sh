#!/usr/bin/env bash
set -euo pipefail

initialize_dataset "$END_USER_BASE_URL" "$TMP_END_USER_DATASET" "$END_USER_ENDPOINT_URL"
initialize_dataset "$ADMIN_BASE_URL" "$TMP_ADMIN_DATASET" "$ADMIN_ENDPOINT_URL"
purge_cache "$END_USER_VARNISH_SERVICE"
purge_cache "$ADMIN_VARNISH_SERVICE"
purge_cache "$FRONTEND_VARNISH_SERVICE"

# anyone may POST a query to the context, and nothing else: an update is refused, data has no handler, and the context
# is unchanged - its POSTs only answer queries, so the public grant of acl:Append to <context> writes nothing

before=$(curl -k -f -s -H "Accept: application/n-triples" "${END_USER_BASE_URL}context" | sort)

for base in "$END_USER_BASE_URL" "$ADMIN_BASE_URL"; do
  status=$(curl -k -s -o /dev/null -w '%{http_code}' -H "Content-Type: application/sparql-update" --data 'INSERT DATA { <urn:x> <urn:p> "injected" }' "${base}context")
  [ "$status" = "405" ] || { echo "DEBUG: a POSTed update to ${base}context answered $status"; exit 1; }
  status=$(curl -k -s -o /dev/null -w '%{http_code}' --data-urlencode 'update=INSERT DATA { <urn:x> <urn:p> "injected" }' "${base}context")
  [ "$status" = "405" ] || { echo "DEBUG: a POSTed form update to ${base}context answered $status"; exit 1; }
  status=$(curl -k -s -o /dev/null -w '%{http_code}' -H "Content-Type: application/n-triples" --data '<urn:x> <urn:p> "injected" .' "${base}context")
  [ "$status" = "415" ] || { echo "DEBUG: POSTed data to ${base}context answered $status"; exit 1; }
done

after=$(curl -k -f -s -H "Accept: application/n-triples" "${END_USER_BASE_URL}context" | sort)
[ "$before" = "$after" ] || { echo "DEBUG: the context changed"; diff <(echo "$before") <(echo "$after"); exit 1; }
