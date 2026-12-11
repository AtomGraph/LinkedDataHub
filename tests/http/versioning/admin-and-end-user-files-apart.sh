#!/usr/bin/env bash
set -euo pipefail

# requires both dataspaces configured with lds:versioningRepository pointing at $VERSIONING_TEST_REPO ("owner/repo"), the
# end-user one under $VERSIONING_PATH_PREFIX and the admin one under $ADMIN_VERSIONING_PATH_PREFIX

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

# the same slug in the two dataspaces: two documents, which land in two files under the two prefixes

slug=$(uuidgen | tr '[:upper:]' '[:lower:]')
end_user_doc="${END_USER_BASE_URL}${slug}/"
admin_doc="${ADMIN_BASE_URL}${slug}/"
end_user_path="${VERSIONING_PATH_PREFIX:-graphs}/${slug}.nt"
admin_path="${ADMIN_VERSIONING_PATH_PREFIX}/${slug}.nt"

[ "$end_user_path" != "$admin_path" ]

put_document()
{
    echo "<${1}> <http://www.w3.org/1999/02/22-rdf-syntax-ns#type> <https://w3id.org/atomgraph/linkeddatahub/document-hierarchy#Item> .
<${1}> <http://purl.org/dc/terms/title> \"${2}\" ." | \
      ldh put \
        -c "$OWNER_CERT_KEYSTORE" \
        -p "$OWNER_CERT_PWD" \
        -t "application/n-triples" \
        "$1"
}

head_sha()
{
    gh api "repos/${VERSIONING_TEST_REPO}/commits?path=${1}&sha=${VERSIONING_TEST_BRANCH:-main}&per_page=1" --jq '.[0].sha' 2> /dev/null || true
}

put_document "$end_user_doc" "End-user document"
put_document "$admin_doc" "Admin document"

end_user_sha=""
admin_sha=""
for i in $(seq 1 60); do
    [ -n "$end_user_sha" ] || end_user_sha=$(head_sha "$end_user_path")
    [ -n "$admin_sha" ] || admin_sha=$(head_sha "$admin_path")
    if [ -n "$end_user_sha" ] && [ -n "$admin_sha" ]; then break; fi
    sleep 1
done
echo "DEBUG: '${end_user_path}' at ${end_user_sha}, '${admin_path}' at ${admin_sha}"
[ -n "$end_user_sha" ] && [ -n "$admin_sha" ]

# each file holds its own document

gh api "repos/${VERSIONING_TEST_REPO}/contents/${end_user_path}?ref=${end_user_sha}" -H "Accept: application/vnd.github.raw" | grep -q '"End-user document"'
gh api "repos/${VERSIONING_TEST_REPO}/contents/${admin_path}?ref=${admin_sha}" -H "Accept: application/vnd.github.raw" | grep -q '"Admin document"'

# and each Memento returns its own document

end_user_memento=$(
curl -k -f -s \
  -E "$OWNER_CERT_FILE":"$OWNER_CERT_PWD" \
  -H "Accept: application/n-triples" \
  "${end_user_doc}?version=${end_user_sha}")
grep -q "<${end_user_doc}> <http://purl.org/dc/terms/title> \"End-user document\"" <<< "$end_user_memento"
if grep -q "Admin document" <<< "$end_user_memento"; then exit 1; fi

admin_memento=$(
curl -k -f -s \
  -E "$OWNER_CERT_FILE":"$OWNER_CERT_PWD" \
  -H "Accept: application/n-triples" \
  "${admin_doc}?version=${admin_sha}")
grep -q "<${admin_doc}> <http://purl.org/dc/terms/title> \"Admin document\"" <<< "$admin_memento"
if grep -q "End-user document" <<< "$admin_memento"; then exit 1; fi
