# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Project Overview

LinkedDataHub (LDH) is a low-code Knowledge Graph application platform that enables managing data, creating visualizations, and building apps on RDF Knowledge Graphs. It's a completely data-driven platform where applications and documents are defined as data, managed using a single generic HTTP API, and presented using declarative technologies.

## Build System and Development Commands

LinkedDataHub uses Maven as the primary build system with Docker for containerization.

### Development Setup
```bash
# Initial setup (requires .env file configuration)
./bin/server-cert-gen.sh .env nginx ssl
make up -- --build
```

Service credentials (used by the entrypoint for Bearer auth) are stored in `secrets/credentials.trig`.

### Core Build Commands
```bash
# Maven build (Java 21 required)
mvn clean install

# Build specific profiles
mvn -Pstandalone clean install  # Standalone WAR
mvn -Pdependency clean install  # JAR dependency
mvn -Prelease clean install     # Release with signing

# Docker-based development. `make up`/`make down` forward their arguments to
# `docker-compose`; `--` is needed before any argument starting with `-` so make
# does not claim it as one of its own options
make up                                      # Start all services
make up -- --build                           # Rebuild images and start
make up nginx                                # Start named services only
make down                                    # Stop the services
make down -- -v                              # Stop and remove volumes
make drop                                    # Complete reset (down -v, then wipe local dirs)

make rdf                                     # Install the linkeddatahub-rdf library
make cli                                     # Build the ldh CLI (installs rdf first), print the PATH export
make cli-version                             # Set the rdf/ and cli/ poms and the ldh plugin to the platform version in pom.xml, and cli/'s core.version to the Core the platform resolves
make cli-version-check                       # Fail if any of those has fallen behind; the test workflows run it before building the CLI
```

### Testing
```bash
# HTTP tests (requires a running application). Depends on the `cli` target, so it builds
# the CLI and puts it on PATH for run.sh, which builds the suite's fixtures with it
make tests  # runs tests/http/run.sh with the certificates and secrets/ passwords

# For other certificates, invoke the runner directly
cd tests/http
./run.sh ssl/owner/cert.pem [password] ssl/secretary/cert.pem [password]

# Test individual suites
find ./document-hierarchy/ -name '*.sh' -exec bash {} \;
```

## Architecture Overview

### Core Application Structure
- **JAX-RS based**: Uses Jersey framework for RESTful web services
- **Multi-application architecture**: Separate admin and end-user applications
- **Data-driven design**: Applications and resources defined as RDF data
- **XSLT-based UI**: Client-side rendering using Saxon-JS with XSLT transformations

### Key Components

#### Dataspaces (`com.atomgraph.linkeddatahub.dataspaces.model`)
- `AdminDataspace` - Administrative interface and functions
- `EndUserDataspace` - Main user-facing application
- Dataspaces are data-driven and loaded from RDF datasets

#### Security & Authentication (`com.atomgraph.linkeddatahub.server.filter.request.auth`)
- WebID-based authentication with client certificates
- OAuth2 integration (Google)
- Authorization filters and context management
- Multi-level security: Agent, Authorization, and Application filters

#### Data Management (`com.atomgraph.linkeddatahub.model`)
- RDF-native data handling with Jena
- Import/Export functionality for CSV, RDF, and other formats
- SPARQL endpoint integration with separate admin and end-user stores

#### Resource Handling (`com.atomgraph.linkeddatahub.resource`)
- RESTful resource endpoints for CRUD operations
- File upload and content-addressed storage
- Transformation and generation utilities

#### Service Layer
- `ServiceContext` decouples HTTP infrastructure from `Service`, holding dataspace and service metadata separately
- Dataspace metadata and service metadata are split in configuration; the `lds:EndUserDataspace`/`lds:AdminDataspace` types are inferred on the fly from `system.trig`

### Dataspaces
Since v5.1.0, a single LDH instance supports multiple **dataspaces**, each identified by a distinct subdomain (origin). Each dataspace is a pair of applications: an end-user app (`<subdomain>`) and an admin app (`admin.<subdomain>`), routed by nginx via wildcard subdomain matching.

Configuration is split across two files:
- `config/dataspaces.trig` — public metadata: origins (`lds:origin`), ontologies (`lds:ontology`), stylesheets (`ac:stylesheet`)
- `config/system.trig` — internal wiring: maps dataspaces to SPARQL services (`lds:service`) and assigns types (`lds:AdminDataspace`/`lds:EndUserDataspace`)

Multiple dataspaces can share the same backend SPARQL service.

The admin pairing is the `admin.` subdomain and nothing else: the server derives it
(`EndUserDataspaceImpl.getAdminDataspace()`) and publishes it, so no client derives it again. An
end-user response carries `Link: <admin base>; rel="…/dataspaces#admin"`, an admin response the same
link to itself (the CLI's admin commands follow it and stop on a base without it), and `/context` serves `PublicContext`: every dataspace's description (type, title,
origin, ontology, stylesheet, `lds:public`) plus `lds:admin`, readable by anyone through a seeded
authorization. Stylesheets read it through `lds:context()`: the server twin dereferences `/context`
(same-site, so `SameSiteSourceResolver` fetches it), the client twin reads the copy the bootstrap
preloads. No stylesheet param carries context: the full context dataset also holds the service
endpoints and credentials from `system.trig` and `secrets/credentials`, and stays in Java.

### Service Architecture
The application runs as a multi-container setup:
- **nginx**: Reverse proxy and SSL termination (wildcard subdomain routing for dataspaces)
- **linkeddatahub**: Main Java application (Tomcat)
- **fuseki**: One SPARQL server holding a TDB2 dataset per dataspace role (`config/fuseki/config.ttl`), named after the dataspace origin (deployment host dropped, role appended: `end-user`, `admin`, `northwind-traders.demo.end-user`, …), each under `fuseki/<dataset>/`; bound to apps in `config/system.trig`
- **egress**: Squid forward proxy for the store's and platform's outbound requests (SPARQL `SERVICE`, `LOAD`): public destinations only, so a query cannot reach another dataset, Varnish or the platform
- **web-algebra** (opt-in: the `assistant` compose profile, `COMPOSE_PROFILES=assistant` in `.env`; the entrypoint reads the same variable, and `/context` publishes it as `lds:assistant` and the Assistant button is gated on; the image is proprietary): REST-VKG's `webalgebra-server-ldh` image — executes Web-Algebra plans and writes them from natural language for the assistant drawer (`xsl/client/chat.xsl`). nginx forwards `/webalgebra` (a reserved path, like `/static/` and `/uploads/`) to it with the caller's certificate; it presents the secretary's certificate to this instance with `On-Behalf-Of` naming the caller, which `WebIDFilter` honours because every agent's WebID document carries `<secretary> acl:delegates <agent>`. It addresses the instance by its public origin, rewritten to `nginx:9443` (`WEBALGEBRA_PROXY_HOST`), the same trick the platform's own `ClientUriRewriteFilter` plays
- **varnish-frontend/varnish-admin/varnish-end-user**: Caching layers (admin and end-user caches both front the single `fuseki`)

`docker-compose.yml` is copied as is into deployment repositories that have no platform source: `config/`, `ssl/`,
`secrets/`, `.env` and an override that pins published images are all they add. So the file mounts nothing from
`platform/` or `src/`; what a service needs from the source is in its image (`class-stats` runs from the `fuseki`
image, which carries its script and update) or in an inline `configs:` block. `.github/compose-check.sh`, which the
http-tests workflow runs, fails when the file reads a host path outside the folders a deployment owns (`config`,
`ssl`, `secrets`, `datasets`, `uploads`, `sef`, `packages`, `settings`, `fuseki`) or builds a Dockerfile target that
`release.yml` does not publish as an image for an override to name.

### Data Flow
1. Requests come through nginx proxy
2. Varnish provides caching layer
3. LinkedDataHub application handles business logic
4. RDF data is read/written via the **Graph Store Protocol** — each document in the hierarchy corresponds to a named graph in the triplestore; the document URI is the graph name
5. Data persisted to appropriate Fuseki triplestore
6. XSLT transforms data for client presentation

### Documents on Other Origins and Client-Side Rendering

The stylesheets address a document on another origin by `?uri=` on the page's origin (`ldh:href`): the address of the
page that browses it. A browser navigation to such a URL (`Accept: text/html`) gets the local application shell, the
same whatever document it names, so the frontend Varnish keeps one copy per path; Saxon-JS then requests the document as
RDF and renders it with the same XSLT 3 templates as a local one, so it looks almost identical. The server serves
nothing of another origin's document: there is no Linked Data proxy, and `ApplicationFilter` answers any other request
for such a `?uri=` with `404` (and a `?uri=` that is not `http(s)` with `400`). `?uri=` naming the dataspace's own
document is that document.

`js/fetch.js` wraps `window.fetch`, which every `ixsl:http-request` and `document()` calls, and sends a `?uri=` request
to the document's own origin:

- **This deployment's dataspaces** (the public context's `lds:origin`s, admin apps included) are fetched with the
  browser's credentials, which `ixsl:http-request` cannot ask for itself (SaxonJS feature #7073). `CORSFilter` answers
  such an origin by name with `Access-Control-Allow-Credentials`, every other one with `*`, and `OriginFilter` lets
  their writes through.
- **Any other origin** is fetched without credentials. What comes back is read into triples by `js/rdf.min.js`
  (`src/main/js/rdf`, loaded on first use) and written as plain RDF/XML by `convert/rdf-xml.xsl`, which groups with
  Web-Client's `ac:group-triples()`. GRDDL runs here too: `grddl/youtube.xsl`'s `json-uri` names the JSON endpoint of
  a URI, whose JSON its initial template turns into RDF. Unreachable or CORS-less origins answer `502`, and the
  client then opens the document itself.
- **Mapped documents** (the system ontologies, `prefix-mapping.ttl`) are read from the server's copy as RDF/XML
  under `/static/ontologies/`, by URI without the scheme (`OntologyServlet`, outside JAX-RS), both by the
  bootstrap's location mapping and by the wrapper.
- **A page with a Solid-OIDC token session** sends its agent's token, and none of the browser's credentials, to the
  deployment's other dataspaces and with every write (see below). Another origin's read goes without it, and again
  with it only when the origin answers `401` or `403`; an origin whose CORS does not allow the token's headers is read
  without them. A SPARQL query is a read whatever its method, and goes to another origin as a `GET` where its URL fits
  in 8 KB.
- **Without a token**, an ID token session's request for another dataspace goes with no credentials (the cookie is the
  page's origin's alone), and a write to another origin goes with none: another origin knows the agent only by a
  token. A refusal is the answer; nothing is retried through the page's server.

Saxon-JS's `document()`, `doc()` and `doc-available()` fetch a document missing from its pool with a synchronous
`XMLHttpRequest`, which the `fetch` wrapper does not see: `fetch.js` rewrites such a request's URL by the same decision
(`syncTarget`), with the browser's credentials where the token would go, as a synchronous request cannot be signed.
`route()` in `fetch.js` is the decision; the client model transcribes it (`formal/client/LdhClient/Fetch.lean`) and
proves credentials go only to trusted origins and no request for another origin's document reaches the page's server
(`never_passed`). `layout.xsl` installs the wrapper with its configuration before the SaxonJS transform starts.
Nothing of another origin is fetched or parsed on the server. Non-browser clients dereference a document themselves:
the CLI's `packages list` and `admin import ontology` read the registry and the source ontology from their own URIs.

### Solid-OIDC

The root dataspace is the deployment's Solid-OIDC provider (`/.well-known/openid-configuration`, `oidc/authorize`,
`oidc/token`, `oidc/jwks`, `oidc/session`; `server/oidc/Issuer`, `resource/oidc/`). It authenticates nobody itself: the
authorization endpoint finds the agent by the certificate or the Google/ORCID cookie the browser holds on the root
origin (the OAuth callback is there, and sets the cookie there too), and issues a code only if the agent's WebID names
it (`solid:oidcIssuer`). Every dataspace's page is a client (`oidc/client`, called back at
`static/com/atomgraph/linkeddatahub/oidc/callback.html`); the deployment's own pages are signed in without consent, any
other client after the agent consents once. Tokens are DPoP-bound to a non-exportable WebCrypto key; a refresh token
lasts as long as the login it was granted in (`Sessions.isLiveSession`).

`js/oidc.js` (bundled into `js/fetch.js`) settles the page's token session before the client renders: an authenticated
page signs in silently (`prompt=none`) in a hidden frame; a page the server rendered for nobody asks the provider
(`oidc/session`, credentialed CORS that only the deployment's origins may read) and signs in if the browser is logged in
there. Such a page is then rendered by the client with the token (`$ldh:tokenIssuer`, `$acl:agent` from the token),
including the account menu (`ldh:AccountMenu`, shared by `layout.xsl` and `client.xsl`).

`DPoPFilter` authenticates any provider's token, before the certificate and cookie filters: as the token's WebID, when
its profile names the token's issuer, or refuses with `401`. A request carrying `Authorization` is never cached by the
frontend Varnish, as one with a certificate or the ID token cookie is not. `OriginFilter` lets a token's write through
from any origin. The authentication model covers it (`formal/auth/LdhAuth/Token.lean`).

Key implementation files:
- `src/main/js/rdf/` — `fetch.js` (the wrapper, built readable to `js/fetch.js`), `index.js` (the parsers, built to
  `js/rdf.min.js`), and their tests, run on Saxon-JS by the `JS-tests` workflow
- `xsl/convert/rdf-xml.xsl`, `src/main/resources/.../xsl/grddl/youtube.xsl` — compiled to SEFs by Maven and `make sef`
- `CORSFilter.java`, `OriginFilter.java`, `servlet/OntologyServlet.java`. A mounted URI (`lds:Mount`) is served by
  `resource/Mount.java` after authorization
- `ApplicationFilter.java` — answers a `?uri=` naming another origin's document with the shell or `404`
  (`isShellRequest`), and registers the target in the request context (`AC.uri` property) for the shell's stylesheets
- `client.xsl` (`ldh:rdf-document-response`) — extracts `sd:endpoint` from the response's `Link` header into
  `LinkedDataHub.endpoint`; `functions.xsl` (`sd:endpoint()`) returns it when set, else the local endpoint

The SPARQL endpoint forwarding chain ensures ContentMode blocks (charts, maps) query the **remote** app's SPARQL endpoint, not the local one. `LinkedDataHub.endpoint` is reset to the local endpoint by `ldh:HTMLDocumentLoaded` on every HTML page navigation, so there is no stale state when navigating back to local documents.

### UI Conventions

**Form placement follows document membership.** A creation/edit form for a resource that lives (or will live) in its **own document** renders as a modal (`div.modal.modal-constructor` — Container/Item creation, document edit, inline creation in views); a form for a resource being added **to the current document** renders inline in the content body (`ldh:render-add-row-form`, content-block forms). The main content body renders only the current document's content.

### Key Extension Points
- **Vocabulary definitions** in `com.atomgraph.linkeddatahub.vocabulary`
- **Custom resource handlers** in `com.atomgraph.linkeddatahub.resource`
- **Import processors** in `com.atomgraph.linkeddatahub.imports`
- **XSLT transformations** in `src/main/webapp/static/com/atomgraph/linkeddatahub/xsl`

## CLI Tools

`ldh` (in `cli/`) is the command line interface for the HTTP API — one command per former `bin/`
script, same option names, grouped by verb (`create`, `add`, `remove`, `import`) plus the `packages`
family and the `admin` scope. Built with Maven on Java 21
into a shaded `cli/target/ldh.jar` that `cli/bin/ldh` launches. See `cli/README.md` for the full
script → command table and the behavioral differences from the scripts.

```bash
make cli && export PATH="$PWD/cli/bin:$PATH"

ldh create container --parent "$LDH_BASE" --title "Some" --slug some
ldh admin add agent --agent "$AGENT_URI" "${ADMIN_BASE}acl/groups/writers/"
```

The `ldh` Claude Code plugin (`plugins/ldh/`, published by the marketplace in `.claude-plugin/`)
teaches agents to build on LinkedDataHub with this CLI: one skill each for provisioning a dataspace,
modelling and importing a dataset, building an app, and writing a package. Its skills quote command
options and config shapes, so a change to either updates them in the same commit. `plugin.json`
carries the platform version, set by `release.sh` and `make cli-version` along with the poms.

## The RDF library

`rdf/` builds `com.atomgraph:linkeddatahub-rdf` — the vocabularies (`com.atomgraph.linkeddatahub.rdf.vocabulary`)
and the document shapes the HTTP API accepts (`Documents`, `Blocks`, `Views`, `Queries`, `Services`,
`Imports`, `Acl`, `Ontologies`, plus the SPARQL `Updates`). Jena and nothing else: no Jersey, no
picocli. Every consumer talks to the platform over HTTP its own way, so what is shared is the shape
of the request body, not how it is sent.

Two consumers today — the CLI, and Web-Algebra's `ldh-*` operations in `../REST-VKG` — which is why
the builders live here rather than on the picocli command classes that used to own them. A shape
described in one place cannot drift between them.

The platform keeps its own `com.atomgraph.linkeddatahub.vocabulary`, still duplicated with this
library's. Collapsing them would make the platform depend on `rdf/`, and the Dockerfile builds the
webapp from `COPY src` + `COPY pom.xml` alone — so the dependency has to point away from the
platform, not at it.

Neither `rdf/` nor `cli/` is a module of the platform reactor (the root pom is the webapp artifact,
so it cannot carry `<modules>`), but both share the platform's version: `release.sh` runs
`versions:set` on them around both release bumps, and `make cli-version` re-aligns them if they
drift. `cli/pom.xml` resolves the library by `${project.version}`, so the two move together. The
Core version travels the same way: the platform never declares Core, it arrives through Web-Client,
so `make cli-version` reads the version Maven resolves for it and copies it into `cli/pom.xml` as
`core.version`, where the CLI, which has no Web-Client, pins Core directly. `make cli-version-check`
fails when any of these copies differs from the platform, and the http-tests and ui-tests workflows
run it before building the CLI.
`make cli` installs `rdf/` first; building `cli/` on its own needs `make rdf` to have run at least
once since the last version bump.

`linkeddatahub-rdf` publishes to Maven Central on its own, since `release:perform` only carries
reactor modules: `release.sh` deploys it right after the platform, extracting `rdf/` from the release
tag with `git archive` because the working tree has already moved on to the next SNAPSHOT by then.
A snapshot can be published by hand with `cd rdf && mvn -Prelease clean deploy` — the `release`
profile attaches the sources and javadoc jars and signs them, which is what
`<releaseProfiles>release</releaseProfiles>` gets the platform.

`LDH_CERT_FILE`, `LDH_CERT_PASSWORD`, `LDH_BASE` and `LDH_PROXY` supply defaults for `-c`, `-p`,
`-b` and `--proxy`. `-c/--cert` takes either format the agent's credential comes in — a PKCS12
keystore or a PEM file with the certificate and its PKCS#8 private key — told apart by content, not
by extension. Commands that create or append to a document print its URL as the only line on
stdout (diagnostics go to stderr), so `item=$(ldh create item ...)` works; exit codes are `0`
success, `1` HTTP or runtime failure, `2` usage error.

The admin commands take the end-user base and find the admin application from its `lds:admin` link,
so scripts never prefix `admin.` themselves. `--proxy` connects to the proxy but keeps the logical
`Host`, which is how nginx routes dataspaces. `admin import ontology --file ns.ttl` installs the
namespace ontology in one step, and `import csv|rdf` print the import's URI, with `--wait` to block
until it ends.

Packages are declarative: an application imports one with a single `<app> ldh:import <package>`
triple in its settings, and `ldh packages list`, `ldh packages add` and
`ldh packages remove` write that triple through `PATCH /settings`. `packages list` reads the
registry catalog from the registry, marking the imported ones.

`ldh get` also addresses the RFC 7089 Memento roles of a versioned document, as mutually exclusive
options: `--timemap` (version history), `--version <sha>` (a historical version) and `--timegate`
with an optional `--datetime` (RFC 1123 or ISO 8601), which prints the selected version's URI as the
only line on stdout so it pipes into another `ldh get`.

The `bin/` HTTP API scripts have been removed — `ldh` replaces them, and tests/http builds its
fixtures with it. `bin/` holds only the certificate and WebID tooling, which talks to no API:
`webid-keygen.sh`, `webid-keygen-pem.sh`, `webid-uri.sh`, `webid-modulus.sh`, `server-cert-gen.sh`.

```bash
export PATH="$PWD/bin:$PATH"
```

## XSLT Mode Namespaces

Template mode names carry the rendering layer:

- **`xhtml:` = childless element primitives.** The mode's local name is the XHTML element it emits
  (`xhtml:Input`, `xhtml:Anchor`, `xhtml:Option`, `xhtml:Title`, `xhtml:Meta`, `xhtml:Script`): one
  element, every attribute a parameter, content at most a text label, no design-system classes baked
  in. If an emitter needs element children, it is a component and does not belong here.
- **Component namespaces = structure.** Anything with internal element structure takes the owning
  layer's namespace and, where one exists, the design system's component name: Web-Client-owned
  surfaces use `ac:` (`ac:AppShell`, `ac:Head`, `ac:Stylesheets`, the `ac:ResultsTable*` family,
  `ac:PropertyListLabel`/`ac:PropertyListValue`, `ac:FieldShell`), LDH-owned ones use `ldh:`
  (`ldh:Modal`, `ldh:DataTable`, `ldh:DateTimePair`, `ldh:PropertyLabel`).
- **The unnamed mode is the value leaf.** Mode-less `apply-templates` renders an object/literal
  "somehow" — it lands in Web-Client's default-mode value emitters, the bottom of the dispatch tree.
- **Open modes live in `hooks.xsl` and `imports/values.xsl`.** Package stylesheets are composed into
  the import tree right after the `hooks.xsl` import (`client/hooks.xsl` on the client), so they
  outrank the open modes' generic fallbacks declared there and nothing else. `hooks.xsl` holds the
  structural hooks; `imports/values.xsl`, which it imports, holds the value leaves (property row, value
  cell, form control, annotation), so a package's rule for its own property or datatype wins. An open
  mode is a leaf: it renders or contributes for one node and carries no control flow (`ldh:RenderRow`
  walks, `ldh:RowHook` is what it asks). Everything else is sealed by precedence, including
  `imports/default.xsl`, which is the library (keys, params, functions, component emitters, rewriters);
  a core fallback a package should be able to specialise moves down into the open tier, never the
  other way round.

## Development Notes
- Java 21 is required for compilation (both the platform and the `cli/` project)
- The application uses AtomGraph's Processor and Web-Client libraries as core dependencies
- XSLT stylesheets are processed during build to inline XML entities
- Saxon-JS SEF files are generated during Maven package phase for client-side XSLT
- WebID certificates are required for authenticated API access
- The system expects Jena CLI tools to be available (`JENA_HOME` environment variable)

## Debugging Test Failures

When HTTP tests fail:
1. NEVER speculate about failures - always add debug output first
2. Add echo statements showing:
    - The actual values being tested
    - The expected values
    - HTTP response codes and bodies where relevant
3. Run the test to see actual output
4. Only then diagnose and fix

Example debug pattern:
```bash
result=$(curl ...)
expected="..."
echo "DEBUG: Expected: $expected"
echo "DEBUG: Got: $result"
if [ "$result" != "$expected" ]; then
echo "DEBUG: Mismatch!"
exit 1
fi
