#!/usr/bin/env bash
set -euo pipefail

initialize_dataset "$END_USER_BASE_URL" "$TMP_END_USER_DATASET" "$END_USER_ENDPOINT_URL"
initialize_dataset "$ADMIN_BASE_URL" "$TMP_ADMIN_DATASET" "$ADMIN_ENDPOINT_URL"
purge_cache "$END_USER_VARNISH_SERVICE"
purge_cache "$ADMIN_VARNISH_SERVICE"
purge_cache "$FRONTEND_VARNISH_SERVICE"
reset_packages
clear_ontology

# The VoID description counts the instances per class as documents are written, without a recount: a PUT that creates
# a document adds its instances, a POST adds the ones it appends, a PATCH removes the ones it deletes, a PUT that
# replaces a document moves its instances to their new class, and a DELETE takes them away - a class left with none
# drops out. The classes are this run's own, so the store's other counts do not matter.

run="$(date +%s)"
thing="http://example.org/void-test/${run}#Thing"
other="http://example.org/void-test/${run}#Other"
doc="${END_USER_BASE_URL}void-test-${run}/"

# the class's count as the description answers it, or 0 for a class it does not list
count()
{
    local class="$1"
    local results
    results=$(curl -k -f -s -G \
      -E "$OWNER_CERT_FILE":"$OWNER_CERT_PWD" \
      -H "Accept: application/sparql-results+xml" \
      --data-urlencode "query=PREFIX void: <http://rdfs.org/ns/void#> SELECT ?count WHERE { ?dataset void:classPartition ?partition . ?partition void:class <${class}> ; void:entities ?count }" \
      "${END_USER_BASE_URL}.well-known/void")
    local value
    value=$(echo "$results" | grep -o '<literal[^>]*>[0-9]*</literal>' | sed 's/<[^>]*>//g' || true)
    echo "${value:-0}"
}

assert_count()
{
    local step="$1" class="$2" expected="$3"
    local got
    got=$(count "$class")
    echo "DEBUG: ${step}: <${class}> Expected: $expected Got: $got"
    [ "$got" = "$expected" ] || exit 1
}

# the document's own title, which every document must have, then an instance of the class per index
triples()
{
    local class="$1"; shift
    echo "<${doc}> <http://purl.org/dc/terms/title> \"VoID test\" ."
    for i in "$@"; do
        echo "<${doc}#${i}> <http://www.w3.org/1999/02/22-rdf-syntax-ns#type> <${class}> ."
    done
}

triples "$thing" 1 2 3 | ldh put \
  -c "$OWNER_CERT_KEYSTORE" \
  -p "$OWNER_CERT_PWD" \
  -t "application/n-triples" \
  "$doc"
assert_count "PUT, created" "$thing" 3

triples "$thing" 4 5 | grep -v "/title>" | ldh post \
  -c "$OWNER_CERT_KEYSTORE" \
  -p "$OWNER_CERT_PWD" \
  -t "application/n-triples" \
  "$doc"
assert_count "POST" "$thing" 5

echo "DELETE DATA { <${doc}#5> a <${thing}> }" | ldh patch \
  -c "$OWNER_CERT_KEYSTORE" \
  -p "$OWNER_CERT_PWD" \
  "$doc"
assert_count "PATCH" "$thing" 4

triples "$other" 1 | ldh put \
  -c "$OWNER_CERT_KEYSTORE" \
  -p "$OWNER_CERT_PWD" \
  -t "application/n-triples" \
  "$doc"
assert_count "PUT, replaced" "$thing" 0
assert_count "PUT, replaced" "$other" 1

ldh delete \
  -c "$OWNER_CERT_KEYSTORE" \
  -p "$OWNER_CERT_PWD" \
  "$doc"
assert_count "DELETE" "$other" 0
