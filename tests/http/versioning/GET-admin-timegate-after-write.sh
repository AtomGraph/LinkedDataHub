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

slug=$(uuidgen | tr '[:upper:]' '[:lower:]')
doc_url="${ADMIN_BASE_URL}ontologies/${slug}/"
ontology="${doc_url}#"
path="${ADMIN_VERSIONING_PATH_PREFIX}/ontologies/${slug}.nt"

put_ontology()
{
    echo "<${doc_url}> <http://www.w3.org/1999/02/22-rdf-syntax-ns#type> <https://w3id.org/atomgraph/linkeddatahub/document-hierarchy#Item> .
<${doc_url}> <http://purl.org/dc/terms/title> \"${1}\" .
<${doc_url}> <http://xmlns.com/foaf/0.1/primaryTopic> <${ontology}> .
<${ontology}> <http://www.w3.org/1999/02/22-rdf-syntax-ns#type> <http://www.w3.org/2002/07/owl#Ontology> .
<${ontology}> <http://www.w3.org/2000/01/rdf-schema#label> \"${1}\" ." | \
      ldh put \
        -c "$OWNER_CERT_KEYSTORE" \
        -p "$OWNER_CERT_PWD" \
        -t "application/n-triples" \
        "$doc_url"
}

head_sha()
{
    gh api "repos/${VERSIONING_TEST_REPO}/commits?path=${path}&sha=${VERSIONING_TEST_BRANCH:-main}&per_page=1" --jq '.[0].sha' 2> /dev/null || true
}

# the first version, committed

put_ontology "First version"

sha1=""
for i in $(seq 1 60); do
    sha1=$(head_sha)
    if [ -n "$sha1" ]; then break; fi
    sleep 1
done
[ -n "$sha1" ]

# right after the second write the TimeGate of the admin document asks the client to come back until the commit lands,
# then redirects to the new version - never to the first, which is no longer the current state

put_ontology "Second version"

location=""
waited=false
for i in $(seq 1 90); do
    headers=$(
    curl -k -s -I \
      -E "$OWNER_CERT_FILE":"$OWNER_CERT_PWD" \
      "${doc_url}?timegate" \
    | tr -d '\r')
    status=$(head -n 1 <<< "$headers" | cut -d ' ' -f 2)

    if [ "$status" = "503" ]; then
        grep -qi '^Retry-After: [0-9]' <<< "$headers"
        waited=true
        sleep 1
        continue
    fi

    [ "$status" = "302" ]
    location=$(echo "$headers" | grep -i '^Location: ' | cut -d ' ' -f 2)
    break
done

echo "DEBUG: TimeGate redirected to: ${location} (first version: ${doc_url}?version=${sha1})"
[ -n "$location" ]
[ "$location" != "${doc_url}?version=${sha1}" ]

# the version it redirects to is the second one, once the host lists it

for i in $(seq 1 30); do
    sha2=$(head_sha)
    if [ "$sha2" != "$sha1" ]; then break; fi
    sleep 1
done
[ "$location" = "${doc_url}?version=${sha2}" ]

echo "Admin TimeGate after a write: waited=${waited}, redirected to the new version"
