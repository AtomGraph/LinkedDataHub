#!/usr/bin/env bash
set -euo pipefail

# requires the admin dataspace configured with lds:versioningRepository pointing at $VERSIONING_TEST_REPO ("owner/repo")
# under the path prefix $ADMIN_VERSIONING_PATH_PREFIX, with the token in secrets/credentials.trig

if [ -z "${VERSIONING_TEST_REPO:-}" ] || [ -z "${GITHUB_TOKEN:-}" ] || [ -z "${ADMIN_VERSIONING_PATH_PREFIX:-}" ] || ! command -v gh > /dev/null; then
    echo "SKIPPED: VERSIONING_TEST_REPO/GITHUB_TOKEN/ADMIN_VERSIONING_PATH_PREFIX not set or gh CLI not available"
    exit 0
fi

initialize_dataset "$END_USER_BASE_URL" "$TMP_END_USER_DATASET" "$END_USER_ENDPOINT_URL"
initialize_dataset "$ADMIN_BASE_URL" "$TMP_ADMIN_DATASET" "$ADMIN_ENDPOINT_URL"
purge_cache "$END_USER_VARNISH_SERVICE"
purge_cache "$ADMIN_VARNISH_SERVICE"
purge_cache "$FRONTEND_VARNISH_SERVICE"
reset_packages
clear_ontology

namespace="${END_USER_BASE_URL}ns#"
ontology_doc="${ADMIN_BASE_URL}ontologies/namespace/"
import_uri="http://www.w3.org/ns/auth/acl"
path="${ADMIN_VERSIONING_PATH_PREFIX}/ontologies/namespace.nt"
marker=$(uuidgen | tr '[:upper:]' '[:lower:]')

head_sha()
{
    gh api "repos/${VERSIONING_TEST_REPO}/commits?path=${path}&sha=${VERSIONING_TEST_BRANCH:-main}&per_page=1" --jq '.[0].sha' 2> /dev/null || true
}

wait_for_commit_after()
{
    local previous="$1" sha=""
    for i in $(seq 1 60); do
        sha=$(head_sha)
        if [ -n "$sha" ] && [ "$sha" != "$previous" ]; then break; fi
        sleep 1
    done
    # errexit does not reach into the command substitution this runs in, so the failure is returned
    if [ -z "$sha" ] || [ "$sha" = "$previous" ]; then return 1; fi
    printf '%s' "$sha"
}

# the namespace document's history on the branch holds whatever earlier tests wrote to it, and the dataset was reset since:
# a version without the import is made first, so that the import is the one change between it and the next

sha0=$(head_sha)

curl -k -f -s -o /dev/null \
  -E "$OWNER_CERT_FILE":"$OWNER_CERT_PWD" \
  -X PATCH \
  -H "Content-Type: application/sparql-update" \
  -H "Accept: application/n-triples" \
  -H "If-Match: $(etag "$ontology_doc" "$OWNER_CERT_FILE" "$OWNER_CERT_PWD")" \
  --data-binary "INSERT DATA { <${namespace}> <http://www.w3.org/2000/01/rdf-schema#comment> \"${marker}\" }" \
  "$ontology_doc"

sha1=$(wait_for_commit_after "$sha0")

# the import, added by the CLI as a PATCH of the namespace document

ldh admin add ontology-import \
  -c "$OWNER_CERT_KEYSTORE" \
  -p "$OWNER_CERT_PWD" \
  --import "$import_uri" \
  "$ontology_doc"

sha2=$(wait_for_commit_after "$sha1")

# the earlier version has no such import, the new one has it

before=$(
curl -k -f -s \
  -E "$OWNER_CERT_FILE":"$OWNER_CERT_PWD" \
  -H "Accept: application/n-triples" \
  "${ontology_doc}?version=${sha1}")

grep -q "\"${marker}\"" <<< "$before"

if grep -q "<${namespace}> <http://www.w3.org/2002/07/owl#imports> <${import_uri}>" <<< "$before"; then
    echo "DEBUG: the version before the import has it"
    exit 1
fi

curl -k -f -s \
  -E "$OWNER_CERT_FILE":"$OWNER_CERT_PWD" \
  -H "Accept: application/n-triples" \
  "${ontology_doc}?version=${sha2}" \
| grep -q "<${namespace}> <http://www.w3.org/2002/07/owl#imports> <${import_uri}>"
