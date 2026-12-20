---
name: dataset
description: Model and load data into a LinkedDataHub dataspace with the ldh CLI — write the namespace ontology (classes, constructors, constraints, property views), import vocabulary packages, and map CSV or RDF into documents with SPARQL CONSTRUCT imports, or build a large CSV, JSON or XML dataset standalone (CSV2RDF, JSON2RDF, Saxon XSLT, then a quad CONSTRUCT) and bulk-load it. Use when the task is to define a domain model or get data into an existing dataspace. For the documents, views and charts that present it use ldh:app; for a new dataspace use ldh:dataspace.
---

# Model and load data into a LinkedDataHub dataspace

A dataspace's data is a set of **documents**, each a named graph whose name is the document URL. A
resource is described in the document about it: the document `https://host/products/42/` describes
`https://host/products/42/#this` and names it with `foaf:primaryTopic`. Its **model** is the
namespace ontology served at `${LDH_BASE}ns#`. The ontology drives the create/edit forms
(constructors), the validation (constraints) and the related-resource panels (property views).

References:
- HTTP API for agents: https://github.com/AtomGraph/LinkedDataHub/blob/master/AGENTS.md
- CLI: https://docs.linkeddatahub.com/reference/command-line-interface/
- Ontologies: https://docs.linkeddatahub.com/reference/administration/ontologies/
- Imports: https://docs.linkeddatahub.com/reference/imports/ (`csv/` and `rdf/` beneath it)
- Worked example: https://github.com/AtomGraph/LinkedDataHub-Apps/tree/master/demo/northwind-traders
  (`admin/model/ns.ttl`, and a `*.rq` mapping beside every `*.csv`)

## Ground rules shared with the other ldh skills

- **The default graph is empty.** Every SPARQL pattern goes inside `GRAPH ?g { … }`. A query
  without one returns no rows, which looks like missing data but is not.
- **One document per resource, so joins cross graphs.** Give each linked resource its own graph
  variable: `GRAPH ?o { ?order schema:customer ?c } GRAPH ?cg { ?c schema:name ?name }`.
- Writes go to document URLs (`PUT`/`POST`/`PATCH`); `/sparql` is read-only.
- **Use standard SPARQL 1.1 only**, in view, chart and constructor queries and in import and ETL mappings
  alike: no engine extensions such as Jena's `apf:` property functions (`apf:strSplit`) or `afn:`
  functions. `REGEX` and `REPLACE` take XPath regular expressions, so leave out what only Java's regex
  engine has: `\b`, non-capturing `(?:…)`, inline flags like `(?U)`, lookarounds. A pattern that
  matches the empty string is an error in `REPLACE`.
- Setup: start every Bash command that runs `ldh` with
  `export LDH_BASE='${user_config.ldh_base}' LDH_CERT_FILE='${user_config.cert_file}';`, the plugin's
  settings (`/plugin` → ldh → configure); a variable set in one Bash command is gone by the next. The
  certificate's password is the plugin's password setting, which `ldh` already has. If a setting is missing
  or `ldh` reports a missing password, ask the user to set it in the plugin's settings: never read `secrets/`,
  search the disk for a certificate or a password, or guess one.
  Commands that create a document print its URL as the only stdout line; exit `1` is an HTTP failure, including a redirect (its `Location` is on stderr).
- **Use an `ldh` that matches the instance.** Build it from the same LinkedDataHub checkout or release
  as the running image (`ldh --version`). An instance whose end-user responses carry no
  `https://w3id.org/atomgraph/linkeddatahub/dataspaces#admin` `Link` (check with `ldh get --head --accept text/turtle "$LDH_BASE"`)
  predates the CLI's admin discovery. There, `ldh admin` commands stop with "advertises no lds:admin link".
  An admin base advertises itself as its `lds:admin` only from 6.2.1 on. Use the image built from the same checkout as the CLI.

## 1. Reuse vocabulary before inventing it

Model with established vocabularies (schema.org, FOAF, Dublin Core, SKOS, …) and declare their
classes in the namespace ontology. Mint terms under `${LDH_BASE}ns#` only for what none of them
covers.

Check the package registry first, since a package can bring a whole vocabulary with its
constructors, views and rendering:

```bash
ldh packages list                    # state<TAB>package URI<TAB>title
ldh packages add --package https://packages.linkeddatahub.com/editor/taxonomy/#this   # SKOS
```

It takes effect on the next request, with no restart. A vocabulary the dataspace has not imported
is simply absent from the UI's property typeahead and forms.

## 2. Write the namespace ontology

Keep it as a file, `admin/model/ns.ttl`, with `@prefix : <#>` resolving against `${LDH_BASE}ns`:

```turtle
@prefix :       <#> .
@prefix ldh:    <https://w3id.org/atomgraph/linkeddatahub#> .
@prefix ac:     <https://w3id.org/atomgraph/client#> .
@prefix rdfs:   <http://www.w3.org/2000/01/rdf-schema#> .
@prefix owl:    <http://www.w3.org/2002/07/owl#> .
@prefix sp:     <http://spinrdf.org/sp#> .
@prefix spin:   <http://spinrdf.org/spin#> .
@prefix dct:    <http://purl.org/dc/terms/> .
@prefix schema: <https://schema.org/> .

: a owl:Ontology .

# a class
schema:Product a owl:Class ;
    rdfs:label "Product" ;
    rdfs:isDefinedBy : .

# constructor: the properties a new instance's form starts with, and their value types
schema:Product spin:constructor :ProductConstructor ;
    spin:constraint :MissingName .

:ProductConstructor a ldh:Constructor ;
    rdfs:label "Product constructor" ;
    sp:text """
        PREFIX schema: <https://schema.org/>
        PREFIX xsd:    <http://www.w3.org/2001/XMLSchema#>
        CONSTRUCT {
            $this schema:name [ a xsd:string ] ;
                schema:category [ a schema:ProductGroup ] .
        }
        WHERE {}""" ;
    rdfs:isDefinedBy : .

# constraint: a required property
:MissingName a ldh:MissingPropertyValue ;
    rdfs:label "Missing schema:name" ;
    sp:arg1 schema:name ;
    rdfs:isDefinedBy : .

# inverse property view: on a category page, list the products pointing at it. The view shows on the
# types in the property's rdfs:range, so the range is what puts it on a category's page
schema:category rdfs:range schema:ProductGroup ;
    ldh:inverseView :ProductsInCategory .

:ProductsInCategory a ldh:View ;
    dct:title "Products in this category" ;
    spin:query :SelectProductsInCategory ;
    ac:mode ac:TableMode ;
    rdfs:isDefinedBy : .

:SelectProductsInCategory a sp:Select ;
    rdfs:label "Select products in category" ;
    sp:text """
        PREFIX schema: <https://schema.org/>
        SELECT DISTINCT ?product
        WHERE { GRAPH ?g { ?product schema:category $about } }""" ;
    rdfs:isDefinedBy : .
```

- `$this` in a constructor is the new instance; `$about` in a view query is the resource whose page
  shows it. `ldh:view` attaches a view to a property for forward links, `ldh:inverseView` for
  backlinks.
- **A property view shows only on the types its property is declared for.** An `ldh:inverseView` appears on
  pages whose resource has a type in the property's `rdfs:range`. An `ldh:view` appears on those with a
  type in its `rdfs:domain`. A domain or range that is an `owl:unionOf` counts each of its classes.
  Declare the range or domain in `ns.ttl`, since the dataspace does not import the vocabularies it
  reuses. A domain or range says something of every use of a property, so for a reused term like
  `schema:author` say instead how one class uses it, with a restriction:

  ```turtle
  :Article rdfs:subClassOf [ a owl:Restriction ;
      owl:onProperty schema:author ;
      owl:allValuesFrom schema:Person ] .

  schema:author ldh:inverseView :ArticlesOfAuthor .
  ```

  An `ldh:view` of `schema:author` then appears on `:Article` pages and an `ldh:inverseView` on
  `schema:Person` pages (`owl:someValuesFrom` counts as `owl:allValuesFrom` does, and an `owl:unionOf`
  there counts each of its classes). The class at the other end is what the view's Create button
  makes. Types are matched as the resource states them: a subclass does not inherit its superclass's
  views. A property with none of these puts its views on no page.
  Its query can be correct and still never be run, so check which views a type gets, not only the query.
  The page looks them up in the browser with a query against the installed ontology at `${LDH_BASE}ns`,
  and the same query answers without one. List the page's types in `VALUES ?type`:

  ```bash
  q='PREFIX rdfs: <http://www.w3.org/2000/01/rdf-schema#>
  PREFIX owl: <http://www.w3.org/2002/07/owl#>
  PREFIX rdf: <http://www.w3.org/1999/02/22-rdf-syntax-ns#>
  PREFIX ldh: <https://w3id.org/atomgraph/linkeddatahub#>
  SELECT ?property ?view ?inverse
  WHERE {
    { ?property ldh:view ?view ; rdfs:subPropertyOf*/rdfs:domain/(owl:unionOf/rdf:rest*/rdf:first)? ?type BIND(false AS ?inverse) }
    UNION
    { ?property ldh:view ?view . ?type rdfs:subClassOf/owl:onProperty ?property BIND(false AS ?inverse) }
    UNION
    { ?property ldh:inverseView ?view ; rdfs:subPropertyOf*/rdfs:range/(owl:unionOf/rdf:rest*/rdf:first)? ?type BIND(true AS ?inverse) }
    UNION
    { ?property ldh:inverseView ?view ; ^owl:onProperty/(owl:allValuesFrom|owl:someValuesFrom)/(owl:unionOf/rdf:rest*/rdf:first)? ?type BIND(true AS ?inverse) }
    VALUES ?type { <https://localhost:4443/ns#Category> }
  }'
  ldh get --accept text/csv "${LDH_BASE}ns?query=$(python3 -c 'import sys, urllib.parse; print(urllib.parse.quote(sys.argv[1]))' "$q")"
  ```

  A type with no row gets no panel, however correct the view's own query is.
- Constraints run on every write, imports included. A violating write answers `422`, and an import
  attaches its violations to the import document. Do not add a constraint the data cannot satisfy.
- View queries `SELECT` resources (one variable, the resource) and do not aggregate. Aggregates
  belong in charts (ldh:app).

### Install it

The ontology lives in the admin app's document `ontologies/namespace/`, and the dataspace serves it at
`${LDH_BASE}ns`. Install the file with one command, given the end-user base (`LDH_BASE`):

```bash
ldh admin import ontology --file admin/model/ns.ttl
```

`ldh` finds the admin app and the ontology IRI (`${LDH_BASE}ns#`) from the base's `Link` headers,
`lds:admin` and `lds:ontology`. It parses the file against that IRI, so `@prefix : <#>` names the
end-user namespace. Then it replaces the document, keeping the document's own description and the
ontology's header, and clears the ontology cache. It prints the document's URL. A re-run converges,
and a class or property removed from the file is gone. Triples about the ontology IRI itself (its
label, its `owl:imports`) accumulate instead, because the header carries the platform's own
`owl:imports <https://w3id.org/atomgraph/linkeddatahub/default#>` and must keep it. To read from
stdin, use `--file -` with `-t text/turtle`.

Then check it: `ldh get --accept text/turtle "${LDH_BASE}ns"` shows the new terms.

For a single change to a live ontology, `ldh patch` that document with a SPARQL update. Get its URL
from the output above, or from `lds:admin` in `${LDH_BASE}context`. Then run
`ldh admin clear ontology --ontology "${LDH_BASE}ns#"`. A `PATCH` body must not contain the `GRAPH`
keyword, because it runs inside the document's graph. A plain `INSERT { … } WHERE {}` is the safe
shape. `ldh admin add class|constructor|restriction|property-constraint` exist for one-off
additions. But `admin add constructor` only creates the query resource: linking it with
`spin:constructor` is a separate `patch`.

`ldh admin` commands take the end-user base and follow its `lds:admin` link to the admin app, so
never derive the admin URI yourself.

## 3. Import the data

Every import is a SPARQL `CONSTRUCT` mapping that turns the input into **documents**. Each document
is a `GRAPH` block in the template, named with a URL you mint under an existing container. The
server derives each document's parent from its URL and types it `dh:Item` unless the mapping types
it `dh:Container`. So **create the target containers first**, by `ldh create container` or by
pushing the document tree (ldh:app).

### CSV

Each row becomes a resource whose cells are `xsd:string` literals on `<#column-name>` predicates.
Map one row to one document:

```sparql
PREFIX dct:    <http://purl.org/dc/terms/>
PREFIX foaf:   <http://xmlns.com/foaf/0.1/>
PREFIX schema: <https://schema.org/>
PREFIX xsd:    <http://www.w3.org/2001/XMLSchema#>

CONSTRUCT
{
    GRAPH ?graph
    {
        ?graph dct:title ?name ;                 # mandatory on every document
            foaf:primaryTopic ?product .
        ?product a schema:Product ;
            schema:name ?name ;
            schema:price ?price ;
            schema:category ?category .
    }
}
WHERE
{
    ?row <#id> ?id ;
        <#name> ?name .
    OPTIONAL { ?row <#price> ?priceString BIND(xsd:decimal(?priceString) AS ?price) }
    OPTIONAL { ?row <#categoryId> ?categoryId
        BIND(uri(concat(str($base), "categories/", encode_for_uri(?categoryId), "/#this")) AS ?category) }

    BIND(uri(concat(str($base), "products/", encode_for_uri(?id), "/")) AS ?graph)
    BIND(uri(concat(str(?graph), "#this")) AS ?product)
}
```

- `$base` is the dataspace base URI. The query's own `BASE` is the uploaded file's URI, so do not
  set one.
- Mint URLs from natural keys with `encode_for_uri`. A foreign key becomes a link by minting the same
  URL the other mapping mints (here `categories/{id}/#this`), so the import order does not matter.
- Cast with `BIND` (`xsd:decimal`, `xsd:date`, `xsd:float` for `geo:lat`/`geo:long`). Wrap
  optional cells in `OPTIONAL`. An unbound variable silently drops its triple.

```bash
ldh create container --parent "$LDH_BASE" --title "Products" --slug products
ldh import csv --title "Products" --query-file "$PWD/products.rq" \
    --csv-file "$PWD/products.csv" "${LDH_BASE}products/"
```

`--query-file` and `--csv-file` take absolute paths. `--delimiter` defaults to `,`.

### RDF

```bash
# into one document, as is
ldh import rdf --title "Mappings" --rdf-file "$PWD/mappings.ttl" --content-type text/turtle \
    --graph "${LDH_BASE}mappings/" "${LDH_BASE}mappings/"
# or split into documents with a CONSTRUCT mapping shaped like the CSV one
ldh import rdf --title "People" --rdf-file "$PWD/people.ttl" --content-type text/turtle \
    --query-file "$PWD/people.rq" "${LDH_BASE}people/"
```

Pass `--graph` or `--query-file`, not both.

### Imports run in the background

The command returns once the import exists, before the data does. It prints the URI of the import, an
`ldh:CSVImport` or `ldh:RDFImport` resource in the target document. Add `--wait` to return only once
the import has ended: it prints the triple count to stderr, and exits `1` with the error if the import
failed or did not end within `--timeout` seconds (default 1200).

```bash
import=$(ldh import csv --title "Products" --query-file "$PWD/products.rq" \
    --csv-file "$PWD/products.csv" --wait "${LDH_BASE}products/")
ldh get --accept text/turtle "${import%%#*}"     # the import, its triple count and any error
```

Without `--wait`, the import is done when it carries `prov:endedAtTime`. Its outcome points back at
it with `prov:wasGeneratedBy`: a `void:Dataset` with `void:triples` on success, an entity with the
message in `dct:description` on failure.

Then confirm the data landed with a `GRAPH` query against the dataspace's SPARQL endpoint, the
`sd:endpoint` `Link` header of any response (conventionally `${LDH_BASE}sparql`):

```sparql
SELECT (COUNT(DISTINCT ?s) AS ?n) WHERE { GRAPH ?g { ?s a <https://schema.org/Product> } }
```

Every run is a new import, so re-running one creates another import record. The documents it
writes are the same, so the data converges.

## 4. Or build the dataset standalone

`ldh import` writes one document per request through the platform, which is fine up to tens of
thousands of documents. Above that, or when the source is not CSV, build the dataset **outside
LinkedDataHub** as a re-runnable pipeline whose output is TriG that already follows the platform's
conventions, then bulk-load it. Worked example:
https://github.com/AtomGraph/LTLOD (`etl/`, with the shared scripts in `etl/lib/`).

Every source goes through four stages:

1. **Fetch** the raw source (a dump, an API export) into a cache directory. Fail loudly on an empty
   result.
2. **Transform** it into documents in the target vocabulary. How depends on the data model:
   - **CSV/TSV and JSON** take two steps. First a generic converter makes source-shaped RDF:
     [`atomgraph/csv2rdf`](https://github.com/AtomGraph/CSV2RDF), run with the identity query
     `CONSTRUCT WHERE { ?s ?p ?o }`, gives one resource per row with its cells on
     `<{base}#column>`. [`atomgraph/json2rdf`](https://github.com/AtomGraph/JSON2RDF) puts keys on
     `<{base}#key>`, types numbers and booleans, makes nested objects blank nodes and loses array
     order. Then a quad `CONSTRUCT { GRAPH ?graph { … } }` mapping, run by Jena's `arq` with `$base`
     substituted and the query `BASE` set to the base, maps that RDF to documents. This is the same
     mapping shape as a CSV import (section 3), so one `.rq` serves both paths. `arq` has no
     parameters, so substitute with `sed` (`s|\$base|<$LDH_BASE>|g`), matching only the names you
     substitute: a `REPLACE` replacement such as `"$1"` must survive. csv2rdf names a column with
     a space `<#source%20type>`, writes no triple for an empty cell, trims spaces and control
     characters at the ends of a cell, and stops at cells over 4096 characters unless given
     `--max-chars-per-column`.
   - **XML** takes one step. An XSLT 3 stylesheet on
     [`atomgraph/saxon`](https://github.com/AtomGraph/saxon-docker) emits the final RDF in the
     target vocabulary, with no follow-up `CONSTRUCT`. To keep one document per named graph, emit
     **TriX**, the XML syntax for quads: a `<graph>` per document whose `<uri>` is the document URL,
     and `<triple>`s of `<uri>`, `<id>` (blank node), `<plainLiteral>` and `<typedLiteral>`. RDF/XML
     has no named graphs, so an RDF/XML output only works with one file per document. Pass the base
     as a stylesheet parameter.

   ```bash
   docker run --rm -i -a stdin -a stdout -a stderr -v "$PWD/identity.rq":/tmp/identity.rq \
       atomgraph/csv2rdf /tmp/identity.rq "$LDH_BASE" < books.csv > books.nt
   docker run --rm -i -a stdin -a stdout -a stderr atomgraph/json2rdf "$LDH_BASE" < books.json > books.nt
   # then: arq --data books.nt --query books.rq (with $base substituted) --results=NQ > books.nq

   docker run --rm -v "$PWD":/work atomgraph/saxon -s:/work/books.xml -xsl:/work/books.xsl \
       base="$LDH_BASE" > books.trix
   riot --syntax=trix --output=trig books.trix > books.trig
   ```

   Because the platform does not see these writes, the output adds what the platform would
   otherwise add. Type each document `dh:Item` with `sioc:has_container <its container/>`, and give
   it a `dct:created`: a top-level `BIND(NOW() AS ?now)` for one run, or `current-dateTime()` in
   XSLT. When the input is converted in chunks (below), each run's `NOW()` differs and a document
   that several chunks write gets several `dct:created`, so substitute one `$created` constant
   into every run instead. The containers themselves still come from the app (`ldh push`, ldh:app).
3. **Validate** the TriG: `riot --validate`, then check that every graph carries `dct:title` and
   `foaf:primaryTopic` on the graph URI, then run SHACL shapes per entity type.
4. **Load** it, as described below.

Glue code the four stages need beyond these tools (reconciliation against Wikidata, scraping,
geometry) is Python with rdflib.

### A CSV too large for one `arq` run

`arq` holds its input and its result in memory, and csv2rdf makes about one triple per non-empty cell,
so a CSV of millions of rows is converted in chunks:

```bash
# chunks of 100k rows, each with the header, and a row number in a leading "row" column
awk -v n=100000 'NR == 1 { h = "row," $0; next }
    { if ((NR - 2) % n == 0) { if (f) close(f); f = sprintf("part-%05d.csv", (NR - 2) / n); print h > f }
      print (NR - 1) "," $0 > f }' big.csv
# then per chunk, in parallel (xargs -P): csv2rdf, then arq --results=NQ, gzipped
```

The `awk` split assumes no cell holds a line break; check that the line count is the row count plus
one. The row number is for rows that have no natural key: csv2rdf makes each row a blank node with no
position, and a URL minted from a hash of the cells merges identical rows.

- **Each run deduplicates only its own output.** A document many chunks write, such as an entity or a
  category, is repeated in every chunk's file. The store keeps one copy, so this is harmless, but it
  adds to the file size: 16% of the quads in a 4.8M-row example.
- **A mapping sees one row at a time.** It cannot keep the first value or merge values across rows. Every
  value on a document (`dct:title`, label, types) must follow from the key its URL is minted from.
  Where rows with the same key disagree, the document gets each of their values, such as two
  `dct:title`s. Mint the key from what fixes the values, or settle them in a pre-pass (below).
- **Alignment tables go in a small Turtle file**, passed as a second `--data` and joined with
  `OPTIONAL`. Examples are a source type to a class, a phrase to a predicate, or a name to a taxonomy
  ID. Bind the lookup key to `""` when its cell is missing, with `COALESCE(…, "")`. An `OPTIONAL` on
  an unbound variable matches every entry of the table: the solutions multiply and pick up wrong
  bindings, and the example ran more than 5× slower.
- **A list in a cell is split without `apf:strSplit`**, by a `VALUES` index and a pattern built per
  index. It is slow, because every call compiles its pattern. In the example it took most of the run
  time. Apply it only to the columns that need it, or let a pre-pass put each item on a row of its
  own (below):

  ```sparql
  BIND(concat(",", ?cell, ",") AS ?list)              # "a, b, c" -> ",a, b, c,"
  VALUES ?i { 0 1 2 3 4 5 6 7 8 9 10 11 12 }          # 0 is the row itself; at most 12 items
  BIND(IF(?i > 0, REPLACE(?list, concat("^,([^,]*,){", str(?i - 1), "}([^,]*),.*$"), "$2"), ?u) AS ?elem)
  BIND(IF(?elem = ?list, ?u, ?elem) AS ?item)         # an unchanged string: no item at ?i
  FILTER(?i = 0 || BOUND(?item))
  BIND(REPLACE(?item, "^\\s+|\\s+$", "") AS ?value)  # " b" -> "b"
  ```

### Mapping, pre-pass or script

Use the first of these that fits:

1. **A `CONSTRUCT` mapping**, by default. The same `.rq` serves `ldh import csv`. It is declarative
   and standard, and it can be reviewed without reading code. Expect about 1 ms per row on Jena 5.6
   for a mapping of 20 columns with some 60 `BIND`s.
2. **A pre-pass, then mappings**, when the rows need what a mapping cannot do, or does slowly. That
   means settling values across rows, splitting lists, or writing a shared document (an entity, a
   category) once rather than for every row that mentions it. A short script reshapes the CSV into
   one CSV per kind of document: the rows with their keys settled, the distinct entities, one row
   per list item. It mints no URL and maps no vocabulary; one `CONSTRUCT` per CSV still does that.
   Keep every input row, even one the mapping skips, so the row numbers stay those of the input.
3. **A one-pass script**, when run time matters more than keeping the mapping in SPARQL, or when
   the logic does not fit per row even after a pre-pass. Such a script:
   - streams the input and writes each document once;
   - keeps the alignments as data, not code;
   - writes its output as strings, because rdflib is too slow at 100M quads;
   - follows the same document conventions.

   Where a `.rq` exists too, compare the two outputs on a sample.

Measured on a 4.8M-row CSV (110M distinct quads), with 6 workers for the mappings:

| Pipeline | Wall time | CPU time |
|---|---|---|
| One mapping per row, splitting lists in SPARQL | 55 min | 7,700 s |
| Pre-pass (50 s), then 5 mappings | 18 min | 2,900 s |
| One-pass script | 2 min | 110 s |

The outputs are the same, except for 32 rows whose cells csv2rdf trims of a control character. The
single mapping also gives two titles to the 27 documents whose rows disagree, which the pre-pass settles.

Keep the output **base-relative** so one dataset loads at any deployment base: serialize with riot's
streaming TriG writer after prepending `@base <$LDH_BASE> .` (`riot --syntax=trig --output=trig`,
not `--formatted`), and strip the emitted base line. Every later read then needs the base back:
`riot --base="$LDH_BASE" …`, or the relative IRIs resolve to `file://` paths.

Load it with `tdb2.tdbloader` straight into the dataspace's end-user TDB2 dataset
(`fuseki/<dataset>/DB2`, the name from `config/fuseki/config.ttl`):

- Stop `fuseki` first. One server holds every dataset, so the admin stores go down with it.
- Remove the stale `fuseki/*/DB2/tdb.lock` files, because their PIDs are container-relative.
- Resolve the TriG to N-Quads with `riot --base=…`, since `tdbloader` has no `--base`.
- Load the N-Quads, then `make reindex`: the dataset's search index follows writes through Fuseki,
  but `tdbloader` writes past it, so it is rebuilt from the data (`jena.textindexer`, under a minute
  for 15M quads). Without this the search box finds nothing of what was loaded.
- Start `fuseki`, and restart the Varnish caches.

The canonical Makefile's `make load` does all of this when `make/config.mk` sets `LOAD_STAGING`
and `docker-compose.override.yml` defines a `tdb-loader` service. LTLOD's override has one to copy.
The load is append-only: for a clean rebuild, delete the dataset directory and restart before
loading. Then run `ldh admin make-public` if the data is public. It grants read on the end-user root
and, through `acl:default`, on every document below it.

## 5. Connect to external data

An external SPARQL endpoint joins as an `sd:Service`, either added to a document
(`ldh add generic-service --title … --endpoint https://… <doc>`) or written in Turtle, and is then named by
a query (`ldh:service`). Before building anything on a remote endpoint, time the query against it:
remote endpoints are slow and rate-limited. Bind local values into the remote query (`VALUES`, or
`STRLANG` for language-tagged labels) instead of fetching and filtering. Then write the result back as
links (`skos:exactMatch`, `owl:sameAs`) with an RDF import, so the connection lives in the data
and is not only displayed side by side.

## Pitfalls

- Jena's `shacl validate` ignores named graphs and always exits `0`. Merge the TriG to N-Triples
  first (`riot --merge`), and treat any report other than `Conforms` as a failure.
- `arq` 6.x before 6.3 (6.1 checked) cannot write quad `CONSTRUCT` results in any format (apache/jena#4091): it fails
  with "No dataset writer for Turtle_pretty", and with "Unrecognized output format" when given
  `--results`. Use Jena 6.3 or later, or 5.6. Point `JENA_HOME` at the same install: Jena's `bin/`
  scripts load their jars from `$JENA_HOME`, so a working `arq` run with `JENA_HOME` set to a broken
  install still fails. Set it explicitly, because a default such as `${JENA_HOME:-…}` keeps the one
  already in the user's profile.
- `arq` writes a quad `CONSTRUCT` as pretty TriG by default, which holds the whole result in memory
  first. Pass `--results=NQ` to stream N-Quads, with absolute IRIs. To get base-relative TriG,
  serialize them as described in section 4.
- With many `docker run -i` conversions running in parallel, one can stall: its container idles, its
  output stops growing, and Docker cannot remove it. Check that every chunk's output grows, and rerun a
  stalled chunk with the jar instead (`java -jar csv2rdf-…-jar-with-dependencies.jar`, from a build of
  CSV2RDF), which takes the same arguments.
- `make load` restarts the Varnish caches right before `make public`, whose first request can meet them
  mid-restart and answer `500`. The load itself has succeeded by then; run `make public` again.

- Documents built without `foaf:primaryTopic`, or with the domain properties on the document itself,
  render an empty page. The properties go on `#this`.
- A `403` for a URL you expect to be missing is normal. Non-owners get `403`, not `404`, for
  nonexistent documents.
- Package imports added with `ldh packages add` are lost on a platform restart. Re-add them, or
  declare them permanently in `config/dataspaces.trig` (ldh:dataspace).

## Next

Present the data with **ldh:app**: container pages, views, charts, and an installable app directory.
