#!/usr/bin/env bash
set -euo pipefail

# requires a dataspace configured with lds:versioningRepository (branch "main", path prefix "graphs")
# pointing at $VERSIONING_TEST_REPO ("owner/repo"), with the token in secrets/credentials.trig

if [ -z "${VERSIONING_TEST_REPO:-}" ] || [ -z "${GITHUB_TOKEN:-}" ] || ! command -v gh > /dev/null; then
    echo "SKIPPED: VERSIONING_TEST_REPO/GITHUB_TOKEN not set or gh CLI not available"
    exit 0
fi

initialize_dataset "$END_USER_BASE_URL" "$TMP_END_USER_DATASET" "$END_USER_ENDPOINT_URL"
initialize_dataset "$ADMIN_BASE_URL" "$TMP_ADMIN_DATASET" "$ADMIN_ENDPOINT_URL"
purge_cache "$END_USER_VARNISH_SERVICE"
purge_cache "$ADMIN_VARNISH_SERVICE"
purge_cache "$FRONTEND_VARNISH_SERVICE"
reset_packages
clear_ontology

# a Memento links the Memento before it (RFC 7089 sections 2.1.3 and 2.2.4: rel="prev memento" with its datetime); the
# first Memento links none

slug=$(uuidgen | tr '[:upper:]' '[:lower:]')
doc_url="${END_USER_BASE_URL}${slug}/"
path="${VERSIONING_PATH_PREFIX:-graphs}/${slug}.nt"

put_document()
{
    echo "<${doc_url}> <http://www.w3.org/1999/02/22-rdf-syntax-ns#type> <https://w3id.org/atomgraph/linkeddatahub/document-hierarchy#Item> .
<${doc_url}> <http://purl.org/dc/terms/title> \"${1}\" ." | \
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

memento_links()
{
    curl -k -f -s -I \
      -E "$OWNER_CERT_FILE":"$OWNER_CERT_PWD" \
      -H "Accept: application/n-triples" \
      "${doc_url}?version=${1}" \
    | tr -d '\r' | grep -i '^Link:' | awk '{ gsub(/, </, "\n<"); print }'
}

put_document "First version"

sha1=""
for i in $(seq 1 60); do
    sha1=$(head_sha)
    if [ -n "$sha1" ]; then break; fi
    sleep 1
done
[ -n "$sha1" ]

put_document "Second version"

sha2=""
for i in $(seq 1 60); do
    sha2=$(head_sha)
    if [ -n "$sha2" ] && [ "$sha2" != "$sha1" ]; then break; fi
    sleep 1
done
[ -n "$sha2" ] && [ "$sha2" != "$sha1" ]

# the second Memento links the first as the one before it

second=$(memento_links "$sha2")
echo "DEBUG: Link header of the second Memento: ${second}"
grep -F "<${doc_url}?version=${sha1}>" <<< "$second" | grep -q 'rel="prev memento"'
grep -F "<${doc_url}?version=${sha1}>" <<< "$second" | grep -q 'datetime="'

# the first links none

first=$(memento_links "$sha1")
echo "DEBUG: Link header of the first Memento: ${first}"
if grep -q 'rel="prev memento"' <<< "$first"; then
    exit 1
fi

# neither says which is the latest: that changes, and a Memento does not

if grep -q 'last memento' <<< "$first$second"; then
    exit 1
fi
