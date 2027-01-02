# LinkedDataHub CLI

`ldh` is a command line interface for the [LinkedDataHub](https://github.com/AtomGraph/LinkedDataHub) HTTP API.
It covers the shell scripts in [`bin/`](../bin) one command per script, with the same option names,
implemented in Java on top of AtomGraph [Core](https://github.com/AtomGraph/Core)'s `GraphStoreClient`
(picocli + Apache Jena). It replaces the scripts' external dependencies (`curl`, `turtle`, `python`,
`uuidgen`, `shasum`) with a single executable jar.

Commands group by verb: `create` `PUT`s a new document, `add` `POST`s an append onto an existing
one, `remove` likewise names the single request it makes, and `import` holds the workflows that
compose the atomic commands. `admin` scopes the same verbs to the admin application, and
`packages` manages the application's package imports:

```bash
ldh create container --parent "$LDH_BASE" --title "Some" --slug some
ldh add view ...
ldh import csv ...                # workflow: add construct + add file + add csv-import
ldh push "$LDH_BASE"              # a directory of RDF documents and files, recursively
ldh admin create ontology ...
ldh packages list
```

The `bin/` HTTP API scripts it replaces have been removed (see
[Script → command migration](#script--command-migration)). The [`tests/http`](../tests/http) suite builds
all of its fixtures with `ldh`, so the commands are exercised against a live instance on every CI run;
`run.sh` aborts if `ldh` is not on `PATH`.

## Install

Every LinkedDataHub release attaches an `ldh-<version>.tar.gz` archive holding the launcher and the
jar. It needs a Java 21 runtime and nothing else:

```bash
tar -xzf ldh-<version>.tar.gz
export PATH="$PWD/ldh-<version>:$PATH"
ldh --help
```

## Build

Building from source requires Java 21 and Maven. From the repository root:

```bash
make cli
```

which prints the `export PATH=...` line to run afterwards. It is the equivalent of:

```bash
cd rdf && mvn install && cd ..
cd cli
mvn package
export PATH="$PWD/bin:$PATH"
```

The `rdf/` step installs `com.atomgraph:linkeddatahub-rdf`, which holds the vocabularies and the
document shapes the commands build — shared with Web-Algebra's `ldh-*` operations, so the two
cannot drift. It is resolved by `${project.version}`, so it has to be installed again after a
version bump; `make cli` does that for you.

This produces the self-contained `target/ldh.jar`, which the `cli/bin/ldh` launcher runs. The
launcher prefers `LDH_JAR`, then a jar sitting beside it (the release archive layout), then
`../target/ldh.jar` (the source checkout layout).

The launcher starts the JVM with `-XX:TieredStopAtLevel=1 -XX:+UseSerialGC`, trading peak
throughput for startup time — a command exits long before C2 could pay for itself, and spends
most of its life waiting on HTTP. `LDH_JAVA_OPTS` replaces those flags outright.

The CLI carries the same version as the platform: it ships with a LinkedDataHub release and is
exercised by the same `tests/http` suite, so `cli/pom.xml` tracks the root `pom.xml`. `release.sh` keeps
the two in step across the release bumps, and `make cli-version` sets `cli/pom.xml` from the
platform version if they ever drift. The same target copies the Core version the platform resolves
through Web-Client into `cli/pom.xml` as `core.version`, so the CLI is built against the Core the
platform runs on; `make cli-version-check` fails when the copy differs, and the test workflows run it.

`ldh --version` reports the version the jar was built at, read back from its `Implementation-Version`
manifest entry.

## As a library

From the release after 6.8.0, each LinkedDataHub release also publishes the CLI to Maven Central, at the
platform's version, so that a Java program can reuse its client, its credential loading and its commands:

```xml
<dependency>
    <groupId>com.atomgraph</groupId>
    <artifactId>linkeddatahub-cli</artifactId>
    <version><!-- the platform version --></version>
</dependency>
```

The published jar holds the classes alone, with their dependencies declared in its pom; `ldh.jar`, the
runnable jar the launcher and the release archive take, is built beside it and is not published. The CLI
logs nothing (`slf4j-nop`), and leaves that choice to a program that depends on it: there it is optional.

`ClientFactory.createClient(certFile, certPassword, proxy)` builds the client the commands use: it
authenticates with the certificate, verifies the server against the JDK's trusted authorities, does not
follow redirects and has no timeouts. `ClientFactory.builder()` starts from the same defaults and changes what a program needs changed:

```java
Client client = ClientFactory.builder().
    certificate(certFile, certPassword). // left out: an anonymous client, which presents no certificate
    proxy(proxy).
    trustStore(caFile, null).            // these authorities in place of the JDK's; the host name is checked all the same
    // verifyServer(false).              // or no verification at all, as curl -k: not with trustStore
    followRedirects(true).               // for reads; a redirected write did not happen where it was sent
    connectTimeout(Duration.ofSeconds(10)).
    readTimeout(Duration.ofSeconds(60)).
    build();
LDHClient ldh = new LDHClient(client, new MediaTypes());
```

By default the server's certificate has to chain to an authority the JDK trusts (its default trust store, or
the one named by `javax.net.ssl.trustStore`) and has to be issued for the host name of the request.
`trustStore(file, password)` trusts the authorities of a PEM file of certificates, or of a PKCS12 trust store
(which needs its password), in place of the JDK's: a development instance's self-signed certificate, for
one. `verifyServer(false)` accepts any server, as `curl -k` does, and a client given both is refused when
it is built.

`Credentials.load(certFile, password)` gives the keystore alone. A PKCS12 keystore is never opened with a
`null` password: one protected with an empty password takes `""`.

## Authentication

Commands authenticate with the agent's WebID client certificate, in either format it comes in:

- a **PKCS12 keystore** — what `bin/webid-keygen.sh` writes and what Sign up downloads as `cert.p12`
- a **PEM file** holding both the certificate and its PKCS#8 private key — the same pairing
  `curl -E` requires

```bash
ldh get --accept text/turtle \
  -c ssl/owner/keystore.p12 -p "$OWNER_CERT_PWD" \
  --cacert ssl/server/server.crt \
  https://localhost:4443/

ldh get --accept text/turtle \
  -c ssl/owner/cert.pem -p "$OWNER_CERT_PWD" \
  --cacert ssl/server/server.crt \
  https://localhost:4443/
```

The format is read from the file's content, not from its extension, so a keystore named `.pem` or a
PEM named `.p12` both load. `-p/--cert-password` is required for a keystore and for an encrypted PEM
key, and is left out for an unencrypted one (`openssl ... -noenc`).

A PEM file can carry the certificate's chain: the agent's own certificate first, then its issuer's, and so
on. The whole chain is presented to the server. Certificates that do not follow from one another in that
order are refused.

Three PEM shapes are refused, each naming what is wrong: a certificate with no private key (client
authentication needs both), a PKCS#1 or SEC1 key (`BEGIN RSA PRIVATE KEY`, `BEGIN EC PRIVATE KEY`),
which the JDK cannot read and which the error offers to convert with
`openssl pkcs8 -topk8`, and a file that is neither format.

### Server verification

`ldh` verifies the server, as `curl` does: the server's certificate has to chain to an authority the JDK
trusts (its default trust store, or the one named by `javax.net.ssl.trustStore`) and has to be issued for
the host name of the request. A server that fails verification is refused while the connection is set up,
before the client certificate or any request is sent.

A development instance's certificate is self-signed, which no authority vouches for. Give it to `--cacert`:

```bash
ldh get --accept text/turtle \
  -c ssl/owner/keystore.p12 -p "$OWNER_CERT_PWD" \
  --cacert ssl/server/server.crt \
  https://localhost:4443/
```

- `--cacert CA_FILE` trusts the certificates of `CA_FILE` instead of the JDK's, as `curl --cacert` does:
  a PEM file of one or more certificates (the authority that issued the server's certificate, or a
  self-signed server certificate itself), or a PKCS12 trust store, whose password goes to
  `--cacert-password`. The host name is checked all the same. `ssl/server/server.crt`, which
  `bin/server-cert-gen.sh` writes, names the host and every subdomain of it (`*.HOST`), so it covers the
  root dataspace and its admin origin. A dataspace at a subdomain has its admin origin one level further
  down (`admin.inventory.localhost`), which `*.HOST` does not cover: generate the certificate with that
  dataspace's wildcard as well (`bin/server-cert-gen.sh .env nginx ssl '*.inventory.localhost'`, or
  `make cert CERT_NAMES='*.inventory.localhost'`) and restart nginx.
- `-k/--insecure` accepts any server, as `curl -k` does. The client certificate and every request then go to
  whoever answers at the address, so it is for a throwaway instance whose certificate is not at hand, and
  nothing else. `--no-insecure` turns it off again over `LDH_INSECURE=true`.

`--cacert` and `-k` contradict each other, and a command given both (either of them from the environment
included) is refused as a usage error rather than one of them ignored.

A program that uses the CLI [as a library](#as-a-library) gets the same: its client verifies the server
unless built with `verifyServer(false)`, and `trustStore(file, password)` is `--cacert`.

### Environment variable defaults

Repeated options can be set once via environment variables:

| Variable | Option |
|---|---|
| `LDH_CERT_FILE` | `-c`, `--cert` |
| `LDH_CERT_PASSWORD` | `-p`, `--cert-password` |
| `LDH_BASE` | `BASE_URI`, the positional of the dataspace-addressing commands |
| `LDH_PROXY` | `--proxy` |
| `LDH_INSECURE` | `-k`, `--insecure` (`true` or `false`) |
| `LDH_CACERT` | `--cacert` |
| `LDH_CACERT_PASSWORD` | `--cacert-password` |

The commands that address no document of their own take the dataspace's base URI as their positional
argument instead, where every other command puts its target: the `packages` family,
`admin clear ontology`, `admin create ontology`, `admin create group`, `admin create authorization`,
`admin import ontology` and `admin make-public`. `LDH_BASE` is its default, so with it exported the
argument is left out.

The admin commands take the end-user base too. They find the admin application from its
`lds:admin` `Link` header, so a script never derives the admin URI. The admin base advertises itself,
so it works too. A base without that link comes from an older platform, and the command stops instead of
guessing:

```bash
ldh packages add --package https://packages.linkeddatahub.com/editor/taxonomy/#this https://localhost:4443/
ldh admin clear ontology https://localhost:4443/
ldh admin create group --name Editors --member "$AGENT_URI" https://localhost:4443/
```

`admin import ontology --file` installs a local file as the dataspace's namespace ontology in one step:
it takes the ontology IRI from the end-user base's `lds:ontology` link and resolves the file against it
(so `@prefix : <#>` names the ontology), replaces the `ontologies/namespace/` document keeping its own
description and seeded header (with the `owl:imports` of the platform's ontology), and clears the
ontology cache. A re-run converges, and a term removed from the file is gone. `--file -` reads stdin
with `-t/--content-type`. `--source` still imports an external ontology by URI with derived
constructors.

```bash
ldh admin import ontology --file admin/model/ns.ttl
```

```bash
export LDH_CERT_FILE=ssl/owner/keystore.p12 LDH_CERT_PASSWORD=... LDH_BASE=https://localhost:4443/
export LDH_CACERT=ssl/server/server.crt # the development instance's self-signed certificate

ldh create container --parent "$LDH_BASE" --title "Some" --slug some
ldh create item --container https://localhost:4443/some/ --title "My item" --slug my-item

# what the document is about: a fragment of the document itself, or a resource described elsewhere
ldh create item --container https://localhost:4443/some/ --title "Coffee" --slug coffee \
    --primary-topic '#this'
ldh create item --container https://localhost:4443/some/ --title "About Bob" --slug about-bob \
    --primary-topic https://example.org/bob#me
```

`--primary-topic` is resolved against the created document's URI, so `'#this'` names a fragment of
that document and an absolute URI names a resource described somewhere else. It is one value, not a
list: `foaf:primaryTopic` is an `owl:FunctionalProperty`, so a second value would not mean a second
topic — it would entail that the two topics are the same resource. It writes the link only; the
topic's own type and properties are the constructor's business, and a vocabulary may refuse a topic
without them (the taxonomy editor package rejects a concept with no `skos:inScheme`).

A container's first content block shows its children, as the `dh:Container` constructor makes it.
`--no-children-view` leaves it out, and the content is then appended like any other document's. A
container whose children are laid out in another mode embeds its own view:

```bash
container=$(ldh create container --parent "$LDH_BASE" --title "Products" --slug products --no-children-view)
ldh add view --uri '#children' --query https://w3id.org/atomgraph/linkeddatahub#SelectChildren \
    --mode https://w3id.org/atomgraph/client#GridMode --title "Products" "$container"
ldh add object-block --value "${container}#children" "$container"
```

## Conventions

- Commands that create or append to a document print its URL as the only line on stdout, so shell
  pipelines keep working: `item=$(ldh create item ...)`. `add file` prints the content-addressed
  upload URI (`uploads/{sha1}` under the root of the document's origin); it appends the file's
  description to the document (multipart `POST`), or with `--replace` replaces the document with it
  (multipart `PUT`). `import csv` and
  `import rdf` print the URI of the import they create, a fragment of the target document
  (`${import%%#*}` is the document). All diagnostics go to stderr.
- `create container` and `create item` only create: the `PUT` carries `If-None-Match: *`, so a
  document already at the URI is refused `412` and left as it is, and the command exits `1` with
  nothing on stdout. `--if-absent` accepts that document instead, as `mkdir -p` does a directory:
  the command exits `0` and prints its URL. To replace a document, `put` it. `put --create-only`
  creates a whole document from RDF the same way, and `admin acl create group|authorization` and
  `admin ontologies create ontology` only create too.
- An import runs in the background on the server. `import csv|rdf --wait` waits until it has ended
  (`prov:endedAtTime`), prints its triple count to stderr, and exits `1` with the error message if it
  failed, or after `--timeout` seconds (default 1200).
- `push` writes many documents in one run and prints one line per written document URL or upload
  URI, in write order, so the listing greps and cuts like `packages list` does. Progress
  (`PUT <url> <- <path>`, `POST <url> <- <path>`) and `Skipping <path>` lines go to stderr. On the
  first failed request the run stops with exit code `1`; stdout holds what was written before it.
- Exit codes: `0` success, `1` a status other than success or runtime failure (message on stderr,
  stack trace with `--verbose`), `2` usage error. Redirects are not followed and count as failures,
  with their `Location` on stderr: a `PUT` to a URI without a trailing slash is answered `308` and
  writes nothing. A write answered `303 See Other` succeeds; `get --head` reports any status, and
  `get --timegate` takes its `302`.
- `--proxy` sends every request to the proxy's scheme, host and port but keeps the logical URI's
  path and `Host` header, so the platform still routes the dataspace (an admin request through the
  end-user proxy reaches the admin application) and answers with logical URIs, which are the ones
  printed. No admin proxy is derived.
- A write is made against a state of the document. By default it is the current one: the command
  reads the document's entity tag (`HEAD`) just before writing and sends it as `If-Match`, so
  another write landing in between is refused `412`, not overwritten. `put`, `post`, `patch` and
  `delete` take `--if-match ETAG` to name a state read earlier instead, such as the tag `get --head`
  printed when a person reviewed the document: a change made since fails the write. The tag names a
  representation, so read it with the type the write accepts (`--accept text/turtle`). This is what a
  Web-Algebra plan's write does: it is conditional on the state the plan read.
- A command that derives its write from the document sends one update the server evaluates against
  the document as it is then, instead of reading it first: `add xhtml-block` and `add object-block`
  are one `PATCH` that appends the block at the next free position (`rdf:_N` after the highest the
  document has), so two blocks added at once never take one position. `import csv|rdf` uploads the
  file, then writes the query and the import together, and `admin ontologies import --source` writes
  the vocabulary and the constructors derived from it together; `--file` replaces the namespace
  document only if it is still the one read.
- A resource added to a document is named with `--uri`, a reference resolved against the document (`#rows`, or an
  absolute URI), or `--fragment`, a name in it (`rows` is `#rows`, never a sibling of the document); not both. With
  neither it is a blank node. Web-Algebra's operations take the same, as `<uri>` and `<fragment>`.
- `post` appends to a document that exists; it never creates one (`404`). `delete` of a document
  that is already gone succeeds, saying so on stderr, so a re-run converges.
- `post`/`put` read RDF from an optional `FILE` argument, recognizing the syntax from its
  extension (`ldh put "$LDH_BASE" root.ttl`), or from stdin, where `-t/--content-type` is
  required since a stream carries no name; either way relative URIs resolve against the target
  URI (the scripts' `turtle --base` piping). `patch` reads a SPARQL 1.1 update from stdin,
  validates it and sends it verbatim.

Shell completion: `source <(ldh generate-completion)` (bash/zsh).

## Memento

`get` also addresses the three [RFC 7089](https://datatracker.ietf.org/doc/html/rfc7089) roles a
document serves when its application is versioned — the version history, a historical version, and
the TimeGate that negotiates between them on datetime. They are mutually exclusive:

```bash
doc=https://localhost:4443/some/

ldh get --accept text/turtle --timemap "$doc"          # version history, described with PROV-O
ldh get --accept application/link-format --timemap "$doc"
ldh get --accept text/turtle --version <sha> "$doc"    # that version, with a Memento-Datetime
```

`--timegate` asks the server which version was current at a given time and prints the selected
version's URI as the only line on stdout, so it composes:

```bash
memento=$(ldh get --timegate --datetime "2026-08-20T10:00:00Z" "$doc")
ldh get --accept text/turtle "$memento"
```

`--datetime` takes either an RFC 1123 (`Wed, 20 Aug 2026 10:00:00 GMT`) or an ISO 8601
(`2026-08-20T10:00:00Z`) datetime, so a `prov:generatedAtTime` read out of a TimeMap can be handed
straight back. Without it the TimeGate selects the most recent version. `--accept` is required for
every other request but not for `--timegate`, whose `302` has no representation of its own.

The version history and the TimeGate are the ones the document advertises in its `Link` header
(`rel="timemap"`, `rel="timegate"`), read with a `HEAD` of it first. A version is committed after
the write that made it, so right after a write the TimeGate answers `503` with `Retry-After` until
the commit is in the history; `--timegate` waits as it says and then prints the new version, never
the one before it. A TimeGate that answers `500` lost the commit, and the next write records it.

## Packages

A package bundles an ontology with an optional stylesheet, and an application imports one by
declaring a single `ldh:import` triple in its settings — the declaration *is* the installation.
The commands write that triple; they do not install anything of their own.

```bash
ldh packages list
# available	https://packages.linkeddatahub.com/editor/taxonomy/#this	Taxonomy Editor

ldh packages add --package https://packages.linkeddatahub.com/editor/taxonomy/#this
ldh packages remove --package https://packages.linkeddatahub.com/editor/taxonomy/#this
```

Both take effect on the next request, with no restart: the package ontology joins the
application's `owl:imports` closure and its stylesheet is composed into the application
stylesheet. `packages remove` is idempotent — removing an import the application does not
have succeeds and changes nothing.

`packages list` prints one tab-separated line per package — state, URI, title — so the listing
greps and cuts:

```bash
ldh packages list | grep ^available | cut -f2
```

The registry defaults to `https://packages.linkeddatahub.com/` and `--registry` overrides it. It is
read through the application's Linked Data proxy rather than fetched directly, the same way the
application settings modal reads it, so `packages list` needs the application URI as much as the other two do.

The commands go through `PATCH /settings`, which is the live path: the change is in effect
immediately but lives in the running application's context dataset. Declaring the same
`ldh:import` triple in `config/dataspaces.trig` is the permanent one, applied on restart.

## Push

`push` replays a directory into the document tree it maps to, the [app as a
repository](https://github.com/AtomGraph/LinkedDataHub-Apps) convention: one RDF file per document,
a folder beside it for the files that document holds, and subfolders for its children.

```bash
ldh push "$LDH_BASE"                       # the current directory
ldh push --dir demo/northwind-traders "$LDH_BASE"
ldh push --dry-run "$LDH_BASE"             # print the plan, send nothing
```

With `D` the URL of the directory being walked (`TARGET_URI` for the pushed directory itself):

- `root.ttl` at the top of the tree is `PUT` to `TARGET_URI`. It describes the target document
  itself, so there is no separate step for it.
- Any other RDF file `name.ext` is `PUT` to `D/name/`, with its relative URIs resolved against
  that URL (the same `turtle --base` resolution `put` applies).
- Every other file is uploaded into `D`, as `add file` would: title = file name, media type
  detected, upload URI `uploads/{sha1}` under the root of the document's origin.
- A subdirectory `name` maps to `D/name/`: its document is the RDF file `name.ext` beside it, its
  files are uploaded into that document, and its subdirectories recurse.

A file is a document when Jena tells its RDF syntax from the file name and can parse it: `.ttl`,
`.nt`, `.rdf`, `.jsonld`, `.n3`, `.trig`, `.nq` and the other registered extensions, case
insensitively. `.csv`, `.rq`, `.md`, images and the like are uploads. `.xml` counts as RDF/XML, so
an XML file that is not RDF has to be listed in `.ldhignore`.

Within a directory the order is the root document, then documents, then uploads, then
subdirectories, each sorted by name — a subdirectory's document exists before anything is uploaded
into it. `PUT` replaces a document, so a repeated push converges: the document is rewritten and its
uploads re-appended, not duplicated.

Entries whose name starts with `.` are never pushed. A `.ldhignore` file in any directory excludes
entries from that directory's whole subtree, gitignore-style: blank lines and `#` comments are
skipped; a pattern without a `/` matches an entry's name at any depth beneath (`*.sh`, `Makefile`,
`screenshot*.png`); a pattern with a `/` matches the path relative to the ignore file's directory
(`categories/unesco-mappings.ttl`, `/root.ttl`); a trailing `/` restricts the pattern to directories
(`admin/`). Patterns are globs (`*`, `?`, `[ab]`, `**`); negation is not supported. Skipped entries
are reported on stderr.

`--dry-run` walks the tree, parses every document (so a syntax error fails the dry run too),
computes every upload URI and prints the plan, without sending a request or loading a certificate.

## Script → command migration

The HTTP API shell scripts that used to live in `bin/` have been removed. For callers still on them,
each maps to one command:

| Script | Command |
|---|---|
| `get.sh` | `ldh get` |
| `post.sh` | `ldh post` |
| `put.sh` | `ldh put` |
| `patch.sh` | `ldh patch` |
| `delete.sh` | `ldh delete` |
| `create-item.sh` | `ldh create item` |
| `create-container.sh` | `ldh create container` |
| `add-view.sh` | `ldh add view` |
| `add-construct.sh` | `ldh add construct` |
| `add-select.sh` | `ldh add select` |
| `add-result-set-chart.sh` | `ldh add result-set-chart` |
| `add-file.sh` | `ldh add file` |
| `add-generic-service.sh` | `ldh add generic-service` |
| `admin/clear-ontology.sh` | `ldh admin clear ontology` |
| `admin/add-ontology-import.sh` | `ldh admin add ontology-import` |
| `admin/ontologies/create-ontology.sh` | `ldh admin create ontology` |
| `admin/ontologies/import-ontology.sh` | `ldh admin import ontology` |
| `admin/ontologies/add-class.sh` | `ldh admin add class` |
| `admin/ontologies/add-constructor.sh` | `ldh admin add constructor` |
| `admin/ontologies/add-select.sh` | `ldh admin add select` |
| `admin/ontologies/add-property-constraint.sh` | `ldh admin add property-constraint` |
| `admin/ontologies/add-restriction.sh` | `ldh admin add restriction` |
| `admin/acl/create-group.sh` | `ldh admin create group` |
| `admin/acl/create-authorization.sh` | `ldh admin create authorization` |
| `admin/acl/add-agent-to-group.sh` | `ldh admin add agent` |
| `admin/acl/make-public.sh` | `ldh admin make-public` |
| `content/add-object-block.sh` | `ldh add object-block` |
| `content/add-xhtml-block.sh` | `ldh add xhtml-block` |
| `content/remove-block.sh` | `ldh remove block` |
| `imports/add-csv-import.sh` | `ldh add csv-import` |
| `imports/add-rdf-import.sh` | `ldh add rdf-import` |
| `imports/import-csv.sh` | `ldh import csv` |
| `imports/import-rdf.sh` | `ldh import rdf` |
| `update-folder.sh` (LinkedDataHub-Apps, one copy per app) | `ldh push` |

Local certificate tooling (`webid-keygen.sh`, `webid-keygen-pem.sh`, `webid-uri.sh`,
`webid-modulus.sh`, `server-cert-gen.sh`) remains shell scripts in `bin/`.

`bin/admin/packages/` has no counterpart under that name: a package is imported by declaring an
`ldh:import` triple rather than by installing files, and `ldh packages list`,
`ldh packages add` and `ldh packages remove` write that declaration.

### Differences from the scripts

- `-b/--base` is gone. The commands that take a document URI never needed it (the scripts required it
  but never read it, resolving relative URIs against the target instead; the upload URI `add file`,
  `import csv`, `import rdf` and `push` print is `uploads/{sha1}` under the root of the target's
  origin), and the ones that act on the dataspace itself take its base URI as the positional argument.
- `-f/--cert-pem-file` is now `-c/--cert` and takes either the PKCS12 keystore or the PEM the
  scripts fed `curl -E`, whichever is at hand.
- The server is verified, where the scripts ran `curl -k`: `--cacert ssl/server/server.crt` verifies a
  development instance, and `-k/--insecure` does what the scripts did.
- `admin create group` writes the `--name` value into `foaf:name`/`dct:title` (the script wrote an
  unset variable, producing empty literals).
- `add generic-service` drops the documented-but-unparsed `--slug` option.
- `add csv-import`/`import csv` default `--delimiter` to `,` (the script required it despite
  documenting a default).
- `import csv`/`import rdf` run their steps in-process instead of spawning subscripts, pass
  `--description` through to the import metadata, print the import's URI instead of the target's, and
  add `--wait`.
- The admin commands accept the end-user base and follow its `lds:admin` link; the scripts derived the
  admin base and proxy by prefixing `admin.` to the host. `--proxy` keeps the `Host` header instead of
  rewriting it.
- `admin import ontology` reads the `construct-constructors` query text by dereferencing its
  document instead of going through a `SELECT` on `/sparql`; the CONSTRUCT it then runs over the
  scratch graph is unchanged. It adds `--file`, which has no script equivalent: the apps scripted the
  same install as a reset `PATCH`, a `POST` with an `@base` and a cache clear.
- `create item`/`create container` add `--primary-topic`, which the scripts have no equivalent for:
  they could only create a document that says nothing about what it is about, leaving a `patch` as
  the only way to assert it.
- `create container` has no `--block` or `--mode`. The script's `--block` wrote a bare `rdf:_1`,
  which the platform rejects, and its `--mode` built a children view in place; `--no-children-view`
  followed by `add view` and `add object-block` builds the same content (see above).
- `push` replaces the apps' `update-folder.sh` together with the `root.ttl` step of their
  `install.sh`: `root.ttl` maps to the target document, so it needs neither the separate `put` nor
  its `.ldhignore` entry. `.ldhignore` applies to the whole subtree, as the apps documentation
  describes (the script matched names in its own folder only); any RDF syntax Jena parses is a
  document, not only `.ttl`; there is no `git check-ignore` and no built-in `target`/`*.sh`
  exclusion, so an app lists those in `.ldhignore`; directory and file names are percent-encoded in
  the URLs; and the run stops at the first failed request instead of carrying on.
