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

# a versioned document links its latest Memento (RFC 7089 section 2.2.4: rel="last memento" with its datetime), and
# links none while a commit of it is on its way - never the version before the write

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

get_headers()
{
    curl -k -f -s -I \
      -E "$OWNER_CERT_FILE":"$OWNER_CERT_PWD" \
      -H "Accept: application/n-triples" \
      "$doc_url" \
    | tr -d '\r'
}

# the link to a given version: the relation type and a datetime attribute, in whichever order the parameters come
links_to()
{
    grep -i '^Link:' <<< "$1" | awk '{ gsub(/, </, "\n<"); print }' | grep -F "<${doc_url}?version=${2}>" | grep -q 'rel="last memento"' &&
    grep -i '^Link:' <<< "$1" | awk '{ gsub(/, </, "\n<"); print }' | grep -F "<${doc_url}?version=${2}>" | grep -qE 'datetime="[A-Z][a-z]{2}, [0-9]{2} [A-Z][a-z]{2} [0-9]{4} [0-9]{2}:[0-9]{2}:[0-9]{2} GMT"'
}

wait_for_link()
{
    for i in $(seq 1 30); do
        if links_to "$(get_headers)" "$1"; then return 0; fi
        sleep 1
    done
    echo "DEBUG: Link header of <${doc_url}>: $(get_headers | grep -i '^Link:')"
    return 1
}

# the first version, committed and linked

put_document "First version"

sha1=""
for i in $(seq 1 60); do
    sha1=$(head_sha)
    if [ -n "$sha1" ]; then break; fi
    sleep 1
done
[ -n "$sha1" ]

wait_for_link "$sha1"

# right after the second write, the first version is not linked as the latest

put_document "Second version"

headers=$(get_headers)

if grep -i '^Link:' <<< "$headers" | grep -qF "<${doc_url}?version=${sha1}>"; then
    echo "DEBUG: the document links the version before the write as its latest"
    exit 1
fi

if grep -i '^Link:' <<< "$headers" | grep -q 'rel="last memento"'; then
    echo "DEBUG: the commit ended before the read" # it can only be the new version, checked below
elif grep -qi '^Cache-Control:.*no-store' <<< "$headers"; then
    # the response stays cacheable while the commit is on its way: the cache is purged when it ends (checked below)
    echo "DEBUG: the document is sent no-store while its commit is on its way"
    exit 1
fi

# once the commit ends, the new version is linked, also through the frontend cache that held the response without it

sha2=""
for i in $(seq 1 60); do
    sha2=$(head_sha)
    if [ -n "$sha2" ] && [ "$sha2" != "$sha1" ]; then break; fi
    sleep 1
done
[ -n "$sha2" ] && [ "$sha2" != "$sha1" ]

wait_for_link "$sha2"

# exactly one latest Memento

[ "$(get_headers | grep -i '^Link:' | awk '{ gsub(/, </, "\n<"); print }' | grep -c 'rel="last memento"')" = "1" ]
