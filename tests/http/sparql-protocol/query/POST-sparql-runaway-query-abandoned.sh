#!/usr/bin/env bash
set -euo pipefail

initialize_dataset "$END_USER_BASE_URL" "$TMP_END_USER_DATASET" "$END_USER_ENDPOINT_URL"
initialize_dataset "$ADMIN_BASE_URL" "$TMP_ADMIN_DATASET" "$ADMIN_ENDPOINT_URL"
purge_cache "$END_USER_VARNISH_SERVICE"
purge_cache "$FRONTEND_VARNISH_SERVICE"

# The platform refuses a result past MAX_QUERY_RESPONSE_LENGTH and hangs up, but a cached Varnish fetch runs on without its
# client, and the triplestore with it: an unbounded three-way cross join used to be read until the main store was full
# (3 GB, ~25 s of evaluation). SPARQL results are kept in a store of their own (VARNISH_SPARQL_STORAGE), so the fetch fails
# once the result outgrows it, which closes the backend connection and makes the triplestore abandon the query. That
# failure is what is counted here: an allocator failure in the SPARQL store, the fetch having been cut where it was bounded

# the agent reads every document: a query reads only the graphs its agent may read

ldh admin add agent \
  -c "$OWNER_CERT_KEYSTORE" \
  -p "$OWNER_CERT_PWD" \
  --agent "$AGENT_URI" \
  "${ADMIN_BASE_URL}acl/groups/readers/"

# a query reads only the graphs of this dataspace, and a fresh one holds the root alone: 9 triples, which cross-join to
# 729 rows, well under either bound. One more document of 64 values brings it to about 80 triples, whose three-way cross
# join reaches the query's limit and is far past both bounds

doc_url="${END_USER_BASE_URL}$(uuidgen | tr '[:upper:]' '[:lower:]')/"

{
  echo "<${doc_url}> <http://www.w3.org/1999/02/22-rdf-syntax-ns#type> <https://w3id.org/atomgraph/linkeddatahub/document-hierarchy#Item> ."
  echo "<${doc_url}> <http://purl.org/dc/terms/title> \"Cross join data\" ."
  echo "<${doc_url}> <http://xmlns.com/foaf/0.1/primaryTopic> <${doc_url}#this> ."
  for i in $(seq 1 64); do echo "<${doc_url}#this> <https://example.org/test#value> \"${i}\" ."; done
} | ldh put \
  -c "$OWNER_CERT_KEYSTORE" \
  -p "$OWNER_CERT_PWD" \
  -t "application/n-triples" \
  "$doc_url" > /dev/null

compose=(docker compose -f "$HTTP_TEST_ROOT/../../docker-compose.yml" -f "$HTTP_TEST_ROOT/docker-compose.http-tests.yml" --env-file "$HTTP_TEST_ROOT/.env")

sparql_store_failures()
{
    "${compose[@]}" exec -T "$END_USER_VARNISH_SERVICE" varnishstat -1 -f SMA.sparql.c_fail | awk '{ print $2 }'
}

# the SPARQL store's counters, and the platform's log since the request, show what cut the fetch when the endpoint answers
# anything but 502: a store left full by an earlier fetch, or a body the platform read to its end

sparql_store_stats()
{
    "${compose[@]}" exec -T "$END_USER_VARNISH_SERVICE" varnishstat -1 -f 'SMA.sparql.*' -f MAIN.n_object -f MAIN.n_lru_nuked -f MAIN.bans || true
}

echo "DEBUG: SPARQL store before the request:"
sparql_store_stats

failures_before=$(sparql_store_failures)

query="SELECT * { GRAPH ?g1 { ?a ?b ?c } GRAPH ?g2 { ?d ?e ?f } GRAPH ?g3 { ?h ?i ?j } }"

start=$(date +%s)
since=$(date -u +%Y-%m-%dT%H:%M:%SZ)
response=$(mktemp)
actual=$(curl -k -w "%{http_code}" -o "$response" -s \
  -E "$AGENT_CERT_FILE":"$AGENT_CERT_PWD" \
  -X POST \
  -H "Content-Type: application/x-www-form-urlencoded" \
  -H "Accept: application/sparql-results+xml" \
  --data-urlencode "query=$query" \
  "${END_USER_BASE_URL}sparql")
expected="$STATUS_BAD_GATEWAY"
echo "DEBUG: Expected: $expected"
echo "DEBUG: Got: $actual"
if [ "$actual" != "$expected" ]; then
    echo "DEBUG: Mismatch! $(wc -c < "$response") bytes in $(( $(date +%s) - start )) s, $(grep -c '<result>' "$response" || true) rows; the body ends:"
    tail -c 300 "$response"; echo
    echo "DEBUG: SPARQL store after the request:"
    sparql_store_stats
    echo "DEBUG: platform log since the request:"
    "${compose[@]}" logs --no-log-prefix --since "$since" linkeddatahub 2>&1 | grep -i -E "exception|error|eof|too ?large|truncat" | head -40 || true
fi
rm -f "$response"
echo "$actual" | grep -qE "^(${expected})$"

# the fetch outlives the response, so wait for it to end - well inside the triplestore's 60 s query timeout, which would
# end it as well, and which this test must not be passing on

for _ in $(seq 1 20); do
    failures_after=$(sparql_store_failures)
    [ "$failures_after" -gt "$failures_before" ] && break
    sleep 1
done
echo "DEBUG: SPARQL store allocator failures: before $failures_before, after $failures_after, $(( $(date +%s) - start )) s after the request"
[ "$failures_after" -gt "$failures_before" ]
