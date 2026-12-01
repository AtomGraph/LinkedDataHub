#!/usr/bin/env bash
set -euo pipefail

initialize_dataset "$END_USER_BASE_URL" "$TMP_END_USER_DATASET" "$END_USER_ENDPOINT_URL"
initialize_dataset "$ADMIN_BASE_URL" "$TMP_ADMIN_DATASET" "$ADMIN_ENDPOINT_URL"
purge_cache "$END_USER_VARNISH_SERVICE"
purge_cache "$ADMIN_VARNISH_SERVICE"
purge_cache "$FRONTEND_VARNISH_SERVICE"
reset_packages
clear_ontology

# A subtree mount point maps everything beneath it: the rest of the path after the mount point is appended to the
# target's (config/system.trig: mounted/ onto the store's root), so mounted/end-user/ reaches the end-user dataset. A
# request beneath the mount point is authorized as any other, by its own URI, and the target's own status passes back: a
# dataset the store does not have is its 404

mount_point="${END_USER_BASE_URL}mounted/"

ldh admin create authorization \
  -c "$OWNER_CERT_KEYSTORE" \
  -p "$OWNER_CERT_PWD" \
  --label "Read the mounted end-user dataset" \
  --agent "$AGENT_URI" \
  --to "${mount_point}end-user/" \
  --read \
  "$ADMIN_BASE_URL"

ldh admin create authorization \
  -c "$OWNER_CERT_KEYSTORE" \
  -p "$OWNER_CERT_PWD" \
  --label "Read a mounted path the target does not have" \
  --agent "$AGENT_URI" \
  --to "${mount_point}no-such-dataset/" \
  --read \
  "$ADMIN_BASE_URL"

response=$(mktemp)
status=$(curl -k -w "%{http_code}" -o "$response" -s -G \
  -E "$AGENT_CERT_FILE":"$AGENT_CERT_PWD" \
  -H "Accept: application/sparql-results+xml" \
  "${mount_point}end-user/" \
  --data-urlencode "query=ASK { GRAPH <${END_USER_BASE_URL}> { <${END_USER_BASE_URL}> ?p ?o } }")

echo "DEBUG: the rest of the path. Expected: $STATUS_OK Got: $status"
echo "DEBUG: Body: $(head -c 2000 "$response")"
[ "$status" = "$STATUS_OK" ] || exit 1
grep -q "<boolean>true</boolean>" "$response" || { echo "the rest of the path did not reach the end-user dataset"; exit 1; }
rm -f "$response"

status=$(curl -k -w "%{http_code}" -o /dev/null -s -G \
  -E "$AGENT_CERT_FILE":"$AGENT_CERT_PWD" \
  -H "Accept: application/sparql-results+xml" \
  "${mount_point}no-such-dataset/" \
  --data-urlencode "query=ASK { ?s ?p ?o }")

echo "DEBUG: a path the target does not have. Expected: $STATUS_NOT_FOUND Got: $status"
[ "$status" = "$STATUS_NOT_FOUND" ] || exit 1

# beneath the mount point, an anonymous request, granted nothing, is refused

status=$(curl -k -w "%{http_code}" -o /dev/null -s -G \
  -H "Accept: application/sparql-results+xml" \
  "${mount_point}end-user/" \
  --data-urlencode "query=ASK { ?s ?p ?o }")

echo "DEBUG: anonymous beneath the mount point. Expected: $STATUS_FORBIDDEN Got: $status"
[ "$status" = "$STATUS_FORBIDDEN" ] || exit 1
