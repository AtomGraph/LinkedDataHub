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

### Linked Data Proxy and Client-Side Rendering

LDH includes a Linked Data proxy that dereferences external URIs on behalf of the browser. The original design rendered proxied resources identically to local ones — server-side RDF fetch + XSLT. This created a DDoS/resource-exhaustion vector: scraper bots routing arbitrary external URIs through the proxy would trigger a full server-side pipeline (HTTP fetch → XSLT rendering) per request, exhausting HTTP connection pools and CPU.

The current design splits rendering by request origin:

- **Browser requests** (`Accept: text/html`): `ProxyRequestFilter` bypasses the proxy entirely. The server returns the local application shell. Saxon-JS then issues a second, RDF-typed request (`Accept: application/rdf+xml`) from the browser.
- **RDF requests** (API clients, Saxon-JS second pass): `ProxyRequestFilter` fetches the external RDF, parses it, and returns it to the caller. No XSLT happens server-side.
- **Client-side rendering**: Saxon-JS receives the raw RDF and applies the same XSLT 3 templates used server-side (shared stylesheet), so proxied resources look almost identical to local ones.

Key implementation files:
- `ProxyRequestFilter.java` — intercepts `?uri=` proxy requests; HTML bypass; forwards external `Link` headers. A mounted URI (`lds:Mount`) is not a proxy request: `resource/Mount.java` serves it after authorization
- `ApplicationFilter.java` — registers external proxy target URI in request context (`AC.uri` property) as authoritative proxy marker
- `ResponseHeadersFilter.java` — skips local-only hypermedia links (`sd:endpoint`, `lds:ontology`, `ac:stylesheet`) for proxy requests; external ones are forwarded by `ProxyRequestFilter`
- `client.xsl` (`ldh:rdf-document-response`) — receives the RDF proxy response client-side; extracts `sd:endpoint` from `Link` header; stores it in `LinkedDataHub.endpoint`
- `functions.xsl` (`sd:endpoint()`) — returns `LinkedDataHub.endpoint` when set (external proxy), otherwise falls back to the local SPARQL endpoint

The SPARQL endpoint forwarding chain ensures ContentMode blocks (charts, maps) query the **remote** app's SPARQL endpoint, not the local one. `LinkedDataHub.endpoint` is reset to the local endpoint by `ldh:HTMLDocumentLoaded` on every HTML page navigation, so there is no stale state when navigating back to local documents.

### UI Conventions

**Form placement follows document membership.** A creation/edit form for a resource that lives (or will live) in its **own document** renders as a modal (`div.modal.modal-constructor` — Container/Item creation, document edit, inline creation in views); a form for a resource being added **to the current document** renders inline in the content body (`ldh:render-add-row-form`, content-block forms). The main content body renders only the current document's content.

### Key Extension Points
- **Vocabulary definitions** in `com.atomgraph.linkeddatahub.vocabulary`
- **Custom resource handlers** in `com.atomgraph.linkeddatahub.resource`
- **Import processors** in `com.atomgraph.linkeddatahub.imports`
- **XSLT transformations** in `src/main/webapp/static/com/atomgraph/linkeddatahub/xsl`

## The AWS extension

`aws/` builds `linkeddatahub-aws`, which signs the requests to an Amazon Neptune cluster with IAM
authentication (SigV4). It is a `ServiceExtension`, the platform's SPI for a kind of SPARQL service of
its own, found by `ServiceLoader`: it supplies the Jena implementation that wraps `aws:NeptuneService`
descriptions (the platform's `ServiceImplementation` asks the extensions' implementations first, since
Jena keeps one per interface, so such a node is a `Service` without being typed `sd:Service`), and the
client components `ServiceContext` registers on that service's SPARQL, Graph Store and quad store
clients. It is in every image and off unless `ENABLE_AWS=true` (the `aws:enabled` init parameter), which
`LinkedDataHubAWSStack` sets; on, a new dataspace's namespace ontology also imports `aws:`, so the class
can be created in the UI. A cluster that is not a store is queried through the Linked Data proxy, which
signs only for an endpoint the deployment declares in `system.trig` (`Application.declaredServiceComponents`),
never for one a dataspace document names, and authorizes the query as one of the dataspace's `/sparql`. The AWS SDK stays out of the platform's pom: the Dockerfile builds `aws/`
after the platform, against the `-classes` jar the platform's install puts in the local repository (a
release does not publish it), and copies its jar and the SDK's into the webapp. Like `rdf/` and `cli/`,
it is not a reactor module and carries the platform's version, which `release.sh` and `make cli-version`
keep in step; it must, since it resolves the platform by `${project.version}`. See `aws/README.md`.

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
registry catalog through the Linked Data proxy, marking the imported ones.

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
