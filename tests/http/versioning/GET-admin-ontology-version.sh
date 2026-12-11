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
class="${doc_url}#Added"
path="${ADMIN_VERSIONING_PATH_PREFIX}/ontologies/${slug}.nt"

put_ontology()
{
    {
        echo "<${doc_url}> <http://www.w3.org/1999/02/22-rdf-syntax-ns#type> <https://w3id.org/atomgraph/linkeddatahub/document-hierarchy#Item> .
<${doc_url}> <http://purl.org/dc/terms/title> \"Versioned ontology\" .
<${doc_url}> <http://xmlns.com/foaf/0.1/primaryTopic> <${ontology}> .
<${ontology}> <http://www.w3.org/1999/02/22-rdf-syntax-ns#type> <http://www.w3.org/2002/07/owl#Ontology> .
<${ontology}> <http://www.w3.org/2000/01/rdf-schema#label> \"Versioned ontology\" ."
        echo "${1:-}"
    } | \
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

# the first version, without the class

put_ontology

sha1=""
for i in $(seq 1 60); do
    sha1=$(head_sha)
    if [ -n "$sha1" ]; then break; fi
    sleep 1
done
[ -n "$sha1" ]

# the second version adds a class

put_ontology "<${class}> <http://www.w3.org/1999/02/22-rdf-syntax-ns#type> <http://www.w3.org/2002/07/owl#Class> .
<${class}> <http://www.w3.org/2000/01/rdf-schema#label> \"Added\" .
<${class}> <http://www.w3.org/2000/01/rdf-schema#isDefinedBy> <${ontology}> ."

sha2=""
for i in $(seq 1 60); do
    sha2=$(head_sha)
    if [ -n "$sha2" ] && [ "$sha2" != "$sha1" ]; then break; fi
    sleep 1
done
[ -n "$sha2" ] && [ "$sha2" != "$sha1" ]

# the first version is the ontology without the class

first=$(
curl -k -f -s \
  -E "$OWNER_CERT_FILE":"$OWNER_CERT_PWD" \
  -H "Accept: application/n-triples" \
  "${doc_url}?version=${sha1}")

grep -q "<${ontology}> <http://www.w3.org/1999/02/22-rdf-syntax-ns#type> <http://www.w3.org/2002/07/owl#Ontology> ." <<< "$first"

if grep -q "<${class}>" <<< "$first"; then
    echo "DEBUG: the first version holds the class added by the second"
    exit 1
fi

# the second one has it

curl -k -f -s \
  -E "$OWNER_CERT_FILE":"$OWNER_CERT_PWD" \
  -H "Accept: application/n-triples" \
  "${doc_url}?version=${sha2}" \
| grep -q "<${class}> <http://www.w3.org/1999/02/22-rdf-syntax-ns#type> <http://www.w3.org/2002/07/owl#Class> ."

# a Memento of an admin document: dated, linking to its Original Resource and the TimeMap

headers=$(
curl -k -f -s -I \
  -E "$OWNER_CERT_FILE":"$OWNER_CERT_PWD" \
  -H "Accept: application/n-triples" \
  "${doc_url}?version=${sha1}" \
| tr -d '\r')

grep -qiE '^Memento-Datetime: [A-Z][a-z]{2}, [0-9]{2} [A-Z][a-z]{2} [0-9]{4} [0-9]{2}:[0-9]{2}:[0-9]{2} GMT' <<< "$headers"
grep -q "<${doc_url}>; rel=\"original\"" <<< "$headers"
grep -q 'rel="timemap"' <<< "$headers"

# and read-only

(
curl -k -w "%{http_code}\n" -o /dev/null -s \
  -E "$OWNER_CERT_FILE":"$OWNER_CERT_PWD" \
  -X PUT \
  -H "Content-Type: application/n-triples" \
  --data-binary "<${doc_url}> <http://purl.org/dc/terms/title> \"Overwrite attempt\" ." \
  "${doc_url}?version=${sha1}"
) \
| grep -q "$STATUS_METHOD_NOT_ALLOWED"
