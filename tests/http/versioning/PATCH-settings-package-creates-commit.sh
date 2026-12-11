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

# importing a package copies its ontology into a document of the admin straight in the store, around the document
# resource whose writes are what get committed: the copy is committed all the same, by the secretary. Nothing else
# writes that document, so its file on the branch is the copy's commit

package_uri="${PACKAGES_BASE_URL}editor/taxonomy/#this" # the fixture registry, tests/packages
package_ontology="${PACKAGES_BASE_URL}editor/taxonomy/ns/#"
doc="${ADMIN_BASE_URL}ontologies/editor-taxonomy/"
path="${ADMIN_VERSIONING_PATH_PREFIX}/ontologies/editor-taxonomy.nt"

# the settings live in the in-memory application model, which initialize_dataset does not reset
function remove_import()
{
  ldh packages remove \
    -c "$OWNER_CERT_KEYSTORE" \
    -p "$OWNER_CERT_PWD" \
    --package "$package_uri" \
    "$END_USER_BASE_URL" > /dev/null || true
}

trap remove_import EXIT

ldh packages add \
  -c "$OWNER_CERT_KEYSTORE" \
  -p "$OWNER_CERT_PWD" \
  --package "$package_uri" \
  "$END_USER_BASE_URL"

# the copy is made when the settings change; it is in the store

curl -k -f -s -o /dev/null \
  -E "$OWNER_CERT_FILE":"$OWNER_CERT_PWD" \
  -H "Accept: application/n-triples" \
  "$doc"

commit_author()
{
    gh api "repos/${VERSIONING_TEST_REPO}/commits?path=${path}&sha=${VERSIONING_TEST_BRANCH:-main}&per_page=1" --jq '.[0].commit.author.name' 2> /dev/null || true
}

author=""
for i in $(seq 1 60); do
    author=$(commit_author)
    if [ -n "$author" ]; then break; fi
    sleep 1
done

echo "DEBUG: author of '${path}'. Expected: ${SECRETARY_URI}  Got: ${author}"
[ "$author" = "$SECRETARY_URI" ]

content=$(gh api "repos/${VERSIONING_TEST_REPO}/contents/${path}?ref=${VERSIONING_TEST_BRANCH:-main}" -H "Accept: application/vnd.github.raw")
grep -q "<${doc}> <http://xmlns.com/foaf/0.1/primaryTopic> <${package_ontology}> ." <<< "$content"
