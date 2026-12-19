#!/usr/bin/env bash
set -euo pipefail

# requires the admin dataspace configured with lds:versioningRepository, under the path prefix
# $ADMIN_VERSIONING_PATH_PREFIX, and VERSIONING_BACKEND naming where it is (see versioning_enabled in run.sh)

if ! versioning_enabled || [ -z "${ADMIN_VERSIONING_PATH_PREFIX:-}" ]; then
    echo "SKIPPED: graph versioning of the admin dataspace is not configured for the suite"
    exit 0
fi

initialize_dataset "$END_USER_BASE_URL" "$TMP_END_USER_DATASET" "$END_USER_ENDPOINT_URL"
initialize_dataset "$ADMIN_BASE_URL" "$TMP_ADMIN_DATASET" "$ADMIN_ENDPOINT_URL"
purge_cache "$END_USER_VARNISH_SERVICE"
purge_cache "$ADMIN_VARNISH_SERVICE"
purge_cache "$FRONTEND_VARNISH_SERVICE"
reset_packages
clear_ontology

# `ldh admin import ontology --source` POSTs the vocabulary and the constructors derived from it into an item under
# ontologies/: the append is committed like any other write. The source is a document of the dataspace, so the test
# reaches no external server

slug=$(uuidgen | tr '[:upper:]' '[:lower:]')
vocabulary_uri="http://example.org/vocabulary-${slug}"
path="${ADMIN_VERSIONING_PATH_PREFIX}/ontologies/${slug}.nt"

source=$(ldh create item \
  -c "$OWNER_CERT_KEYSTORE" \
  -p "$OWNER_CERT_PWD" \
  --title "Vendored vocabulary" \
  --slug "vocabulary-${slug}" \
  --container "$END_USER_BASE_URL")

ldh post \
  -c "$OWNER_CERT_KEYSTORE" \
  -p "$OWNER_CERT_PWD" \
  -t "application/n-triples" \
  "$source" <<EOT
<${vocabulary_uri}> <http://www.w3.org/1999/02/22-rdf-syntax-ns#type> <http://www.w3.org/2002/07/owl#Ontology> .
<${vocabulary_uri}#Thing> <http://www.w3.org/1999/02/22-rdf-syntax-ns#type> <http://www.w3.org/2002/07/owl#Class> .
<${vocabulary_uri}#Thing> <http://www.w3.org/2000/01/rdf-schema#label> "Thing"@en .
EOT

item=$(ldh create item \
  -c "$OWNER_CERT_KEYSTORE" \
  -p "$OWNER_CERT_PWD" \
  --title "Vendored vocabulary" \
  --slug "$slug" \
  --container "${ADMIN_BASE_URL}ontologies/")

head_sha()
{
    versioning_latest_sha "$path"
}

# the item's creation is the first commit of its file

sha1=""
for i in $(seq 1 60); do
    sha1=$(head_sha)
    if [ -n "$sha1" ]; then break; fi
    sleep 1
done
[ -n "$sha1" ]

ldh admin import ontology \
  -c "$OWNER_CERT_KEYSTORE" \
  -p "$OWNER_CERT_PWD" \
  --source "$source" \
  --graph "$item" \
  "$ADMIN_BASE_URL"

# the import is the second

sha2=""
for i in $(seq 1 60); do
    sha2=$(head_sha)
    if [ -n "$sha2" ] && [ "$sha2" != "$sha1" ]; then break; fi
    sleep 1
done
[ -n "$sha2" ] && [ "$sha2" != "$sha1" ]

content=$(versioning_file "$path" "$sha2")
grep -q "<${vocabulary_uri}#Thing> <http://www.w3.org/1999/02/22-rdf-syntax-ns#type> <http://www.w3.org/2002/07/owl#Class> ." <<< "$content"
