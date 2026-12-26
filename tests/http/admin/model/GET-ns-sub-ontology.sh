#!/usr/bin/env bash
set -euo pipefail

initialize_dataset "$END_USER_BASE_URL" "$TMP_END_USER_DATASET" "$END_USER_ENDPOINT_URL"
initialize_dataset "$ADMIN_BASE_URL" "$TMP_ADMIN_DATASET" "$ADMIN_ENDPOINT_URL"
purge_cache "$END_USER_VARNISH_SERVICE"
purge_cache "$ADMIN_VARNISH_SERVICE"
purge_cache "$FRONTEND_VARNISH_SERVICE"
reset_packages
clear_ontology

# An ontology the namespace imports can be named under it, <ns/sales#>, and its terms are then described by the
# document <ns/sales>. That document answers with the ontology it describes, the way <ns> answers with the namespace
# ontology: a client that reads a term's definition from the term's own document (a view attached to a class, for one)
# finds it there. Like <ns>, it is no stored document, so it is readable by whom an authorization names it for with
# acl:accessTo, here anyone, and a second-level address that is the document of no ontology the namespace imports is
# not found.

namespace_doc="${END_USER_BASE_URL}ns"
namespace="${namespace_doc}#"
namespace_ontology_doc="${ADMIN_BASE_URL}ontologies/namespace/"
sales_doc="${namespace_doc}/sales"
sales="${sales_doc}#"
class="${sales}Order"
query="${sales}OrdersOfCustomer"
view="${sales}OrdersOfCustomerView"
unknown_doc="${namespace_doc}/unknown"

rdf_type="http://www.w3.org/1999/02/22-rdf-syntax-ns#type"
owl_ontology="http://www.w3.org/2002/07/owl#Ontology"
owl_imports="http://www.w3.org/2002/07/owl#imports"
ldh_view="https://w3id.org/atomgraph/linkeddatahub#View"
ldh_applies_to="https://w3id.org/atomgraph/linkeddatahub#appliesTo"

# GET as the anonymous agent: no certificate. Sets STATUS and BODY
anonymous_get() {
  local response
  response=$(curl -k -s -w $'\n%{http_code}' -H "Accept: application/n-triples" "$1") || true
  STATUS="${response##*$'\n'}"
  BODY="${response%$'\n'*}"
}

# fails unless BODY holds the line given, a triple without its final dot
assert_triple() { # <what> <triple>
  if ! printf '%s\n' "$BODY" | grep -F -q "$2"; then
    echo "DEBUG: $1. Expected the triple: $2" >&2
    echo "DEBUG: Got: $BODY" >&2
    exit 1
  fi
}

# fails if BODY holds the text given
assert_absent() { # <what> <text>
  if printf '%s\n' "$BODY" | grep -F -q "$2"; then
    echo "DEBUG: $1. Expected no: $2" >&2
    echo "DEBUG: Got: $BODY" >&2
    exit 1
  fi
}

# the address is no stored document and no authorization names it: it is refused, as any such address is

anonymous_get "$sales_doc"
echo "DEBUG: GET ${sales_doc} with no authorization. Expected: ${STATUS_FORBIDDEN}  Got: ${STATUS}"
[ "$STATUS" = "$STATUS_FORBIDDEN" ]

# an authorization names it, as the seeded one names <ns>: anyone may read it

ldh admin create authorization \
  -c "$OWNER_CERT_KEYSTORE" \
  -p "$OWNER_CERT_PWD" \
  --label "Public sales ontology access" \
  --agent-class 'http://xmlns.com/foaf/0.1/Agent' \
  --to "$sales_doc" \
  --read \
  "$ADMIN_BASE_URL" > /dev/null

# before the import, the address is the document of no ontology in the closure

anonymous_get "$sales_doc"
echo "DEBUG: GET ${sales_doc} before the import. Expected: ${STATUS_NOT_FOUND}  Got: ${STATUS}"
[ "$STATUS" = "$STATUS_NOT_FOUND" ]

# nor is a query answered there: it is no endpoint of the namespace until an ontology has it as its document

query_status=$(curl -k -s -o /dev/null -w '%{http_code}' -G -H 'Accept: application/sparql-results+xml' --data-urlencode 'query=ASK {}' "$sales_doc")
echo "DEBUG: query on ${sales_doc} before the import. Expected: ${STATUS_NOT_FOUND}  Got: ${query_status}"
[ "$query_status" = "$STATUS_NOT_FOUND" ]

# the ontology, in an admin document of its own, with a class and a view attached to it

sales_ontology_doc=$(ldh admin create ontology \
  -c "$OWNER_CERT_KEYSTORE" \
  -p "$OWNER_CERT_PWD" \
  --label "Sales" \
  --slug "sales" \
  --uri "$sales" \
  "$ADMIN_BASE_URL")

ldh admin add class \
  -c "$OWNER_CERT_KEYSTORE" \
  -p "$OWNER_CERT_PWD" \
  --uri "$class" \
  --label "Order" \
  "$sales_ontology_doc"

query_file=$(mktemp)
trap 'rm -f "$query_file"' EXIT
# shellcheck disable=SC2016
echo 'SELECT DISTINCT ?order { GRAPH ?g { ?order <http://xmlns.com/foaf/0.1/maker> $about } }' > "$query_file"

ldh admin add select \
  -c "$OWNER_CERT_KEYSTORE" \
  -p "$OWNER_CERT_PWD" \
  --uri "$query" \
  --label "Orders of a customer" \
  --query-file "$query_file" \
  "$sales_ontology_doc"

ldh post \
  -c "$OWNER_CERT_KEYSTORE" \
  -p "$OWNER_CERT_PWD" \
  -t "application/n-triples" \
  "$sales_ontology_doc" <<EOF
<${view}> <${rdf_type}> <${ldh_view}> .
<${view}> <http://purl.org/dc/terms/title> "Orders" .
<${view}> <http://spinrdf.org/spin#query> <${query}> .
<${view}> <${ldh_applies_to}> <${class}> .
<${view}> <http://www.w3.org/2000/01/rdf-schema#isDefinedBy> <${sales}> .
EOF

# the namespace imports it

ldh admin add ontology-import \
  -c "$OWNER_CERT_KEYSTORE" \
  -p "$OWNER_CERT_PWD" \
  --import "$sales" \
  "$namespace_ontology_doc"

ldh admin clear ontology \
  -c "$OWNER_CERT_KEYSTORE" \
  -p "$OWNER_CERT_PWD" \
  --ontology "$namespace" \
  "$ADMIN_BASE_URL"

# its document answers with the ontology it describes: the header, the class and the view

anonymous_get "$sales_doc"
echo "DEBUG: GET ${sales_doc} after the import. Expected: ${STATUS_OK}  Got: ${STATUS}"
[ "$STATUS" = "$STATUS_OK" ]
assert_triple "the sub-ontology's document lacks its ontology" "<${sales}> <${rdf_type}> <${owl_ontology}>"
assert_triple "the sub-ontology's document lacks its class" "<${class}> <${rdf_type}> <http://www.w3.org/2002/07/owl#Class>"
assert_triple "the sub-ontology's document lacks its view" "<${view}> <${rdf_type}> <${ldh_view}>"
assert_triple "the sub-ontology's document lacks the view's class" "<${view}> <${ldh_applies_to}> <${class}>"

# and not with the namespace ontology

assert_absent "the sub-ontology's document carries the namespace ontology" "<${namespace}> "

# another second-level address is named by no authorization: the one given reaches the one document it names

anonymous_get "$unknown_doc"
echo "DEBUG: GET ${unknown_doc}. Expected: ${STATUS_FORBIDDEN}  Got: ${STATUS}"
[ "$STATUS" = "$STATUS_FORBIDDEN" ]

# the namespace's own document is the namespace ontology alone, as before: it names the import and holds none of it

anonymous_get "$namespace_doc"
echo "DEBUG: GET ${namespace_doc}. Expected: ${STATUS_OK}  Got: ${STATUS}"
[ "$STATUS" = "$STATUS_OK" ]
assert_triple "the namespace's document lacks its ontology" "<${namespace}> <${rdf_type}> <${owl_ontology}>"
assert_triple "the namespace's document lacks the import" "<${namespace}> <${owl_imports}> <${sales}>"
assert_absent "the namespace's document carries the imported ontology's header" "<${sales}> <${rdf_type}>"
assert_absent "the namespace's document carries the imported class" "<${class}>"
assert_absent "the namespace's document carries the imported view" "<${view}>"

# a query on the namespace is answered over the imports closure, so the view is found by the class it applies to

views=$(curl -k -f -s \
  -G \
  -H 'Accept: application/sparql-results+xml' \
  --data-urlencode "query=SELECT ?view { ?view <${ldh_applies_to}> <${class}> }" \
  "$namespace_doc" \
| xmllint --xpath "string(//*[local-name() = 'uri'])" -)
echo "DEBUG: view applying to <${class}> in the namespace's closure. Expected: ${view}  Got: ${views}"
[ "$views" = "$view" ]
