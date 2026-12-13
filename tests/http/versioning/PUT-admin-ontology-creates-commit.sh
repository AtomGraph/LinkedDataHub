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

# an ontology document of the admin dataspace is committed like a document of the end-user one, under the admin's prefix

slug=$(uuidgen | tr '[:upper:]' '[:lower:]')
doc_url="${ADMIN_BASE_URL}ontologies/${slug}/"
ontology="${doc_url}#"
path="${ADMIN_VERSIONING_PATH_PREFIX}/ontologies/${slug}.nt"

echo "<${doc_url}> <http://www.w3.org/1999/02/22-rdf-syntax-ns#type> <https://w3id.org/atomgraph/linkeddatahub/document-hierarchy#Item> .
<${doc_url}> <http://purl.org/dc/terms/title> \"Versioned ontology\" .
<${doc_url}> <http://xmlns.com/foaf/0.1/primaryTopic> <${ontology}> .
<${ontology}> <http://www.w3.org/1999/02/22-rdf-syntax-ns#type> <http://www.w3.org/2002/07/owl#Ontology> .
<${ontology}> <http://www.w3.org/2000/01/rdf-schema#label> \"Versioned ontology\" ." | \
  ldh put \
    -c "$OWNER_CERT_KEYSTORE" \
    -p "$OWNER_CERT_PWD" \
    -t "application/n-triples" \
    "$doc_url"

# wait for the commit, which names the owner as its author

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

echo "DEBUG: author of '${path}'. Expected: ${OWNER_URI}  Got: ${author}"
[ "$author" = "$OWNER_URI" ]

# the committed file is the document

content=$(gh api "repos/${VERSIONING_TEST_REPO}/contents/${path}?ref=${VERSIONING_TEST_BRANCH:-main}" -H "Accept: application/vnd.github.raw")
grep -q "<${ontology}> <http://www.w3.org/1999/02/22-rdf-syntax-ns#type> <http://www.w3.org/2002/07/owl#Ontology> ." <<< "$content"
