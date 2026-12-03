#!/usr/bin/env bash
set -euo pipefail

initialize_dataset "$END_USER_BASE_URL" "$TMP_END_USER_DATASET" "$END_USER_ENDPOINT_URL"
initialize_dataset "$ADMIN_BASE_URL" "$TMP_ADMIN_DATASET" "$ADMIN_ENDPOINT_URL"
purge_cache "$END_USER_VARNISH_SERVICE"
purge_cache "$ADMIN_VARNISH_SERVICE"
purge_cache "$FRONTEND_VARNISH_SERVICE"
reset_packages
clear_ontology

# An exact mount point maps its own URI and nothing beneath it: a URI under it is not forwarded, but asked of the store,
# which has no document there. The reader is granted the URI itself, so that the answer is the store's and not a refusal

beneath="${END_USER_BASE_URL}mounted-sparql/x"

ldh admin create authorization \
  -c "$OWNER_CERT_KEYSTORE" \
  -p "$OWNER_CERT_PWD" \
  --label "Read beneath the mount point" \
  --agent "$AGENT_URI" \
  --to "$beneath" \
  --read \
  "$ADMIN_BASE_URL"

status=$(curl -k -w "%{http_code}" -o /dev/null -s -G \
  -E "$AGENT_CERT_FILE":"$AGENT_CERT_PWD" \
  -H "Accept: application/n-triples" \
  "$beneath")

echo "DEBUG: Expected: $STATUS_NOT_FOUND Got: $status"
[ "$status" = "$STATUS_NOT_FOUND" ] || exit 1
