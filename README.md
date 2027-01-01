# The *low-code* Knowledge Graph application platform

**_LinkedDataHub_ (LDH) is open source software you can use to manage data, create visualizations and build apps on RDF Knowledge Graphs.**

![LinkedDataHub rendering a SKOS concept with its multilingual labels](https://github.com/AtomGraph/LinkedDataHub/raw/master/screenshots.png)

Version 6 redraws the interface on a design system that ships with the platform: the app shell, content blocks, action bar, property lists, tables, modals and forms all render one class vocabulary, and `ldh.css` is the single app layer a dataspace stylesheet overrides. Bootstrap 2 is gone with the `bs2:` template modes — the [CHANGELOG](CHANGELOG.md) has what that means for an application stylesheet written against it.

[![LinkedDataHub 6 overview](https://img.youtube.com/vi/g3i-yH95WZA/maxresdefault.jpg)](https://www.youtube.com/watch?v=g3i-yH95WZA)

We started the project with the intention to use it for Linked Data publishing, but gradually realized that we've built a multi-purpose data-driven platform.

We are building LinkedDataHub primarily for:
* researchers who need an RDF-native FAIR data environment that can consume and collect Linked Data and SPARQL documents and follows the [FAIR principles](https://www.go-fair.org/fair-principles/)
* developers who are looking for a declarative full stack framework for Knowledge Graph application development, with out-of-the-box UI and API

What makes LinkedDataHub unique is its completely _data-driven architecture_: applications and documents are defined as data, managed using a single generic HTTP API and presented using declarative technologies. The default application structure and user interface are provided, but they can be completely overridden and customized. Unless a custom server-side processing is required, no imperative code such as Java or JavaScript needs to be involved at all.

XHTML documents can be edited in-place using a built-in RDFa-aware rich text editor — annotations link selected text directly to Knowledge Graph terms, embedding machine-readable RDF statements in the markup without leaving the page.

**Follow the [Get started](https://docs.linkeddatahub.com/get-started/) guide to LinkedDataHub.** The setup and basic configuration sections are provided below and should get you running.

**LinkedDataHub is also available as a free AWS Marketplace product!** <a href="https://aws.amazon.com/marketplace/pp/prodview-vqbeztc3f2nni" target="_blank"><img src="https://github.com/AtomGraph/LinkedDataHub/raw/master/AWS%20Marketplace.svg" width="160" alt="AWS Marketplace"/></a>  
It takes a few clicks and filling out a form to install the product into your own AWS account. No manual setup or configuration necessary!

## Setup

<details>
  <summary>Click to expand</summary>

### Prerequisites

* `bash` shell 4.x. It should be included by default on Linux. On Windows you can install the [Windows Subsystem for Linux](https://docs.microsoft.com/en-us/windows/wsl/install-win10).
* [Docker](https://docs.docker.com/install/) installed. At least 8GB of memory dedicated to Docker is recommended.
* [Docker Compose](https://docs.docker.com/compose/install/) installed

#### CLI

The [`ldh` command line interface](#command-line-interface) is attached to every release and needs only a Java 21 runtime; building it from source additionally requires [Maven](https://maven.apache.org/). The certificate and WebID scripts that remain in the `bin/` directory require [`openssl`](https://www.openssl.org/) and `keytool` (part of the JDK).

### Steps

  1. [Fork](https://guides.github.com/activities/forking/) this repository and clone the fork into a folder
  2. In the folder, copy [`.env_sample`](https://github.com/AtomGraph/LinkedDataHub/blob/master/.env_sample) to `.env` and fill in the owner's details, which go into the owner's WebID certificate. For example:
     ```
     COMPOSE_CONVERT_WINDOWS_PATHS=1
     COMPOSE_PROJECT_NAME=linkeddatahub
     
     PROTOCOL=https
     HTTP_PORT=81
     HTTPS_PORT=4443
     HOST=localhost
     
     OWNER_MBOX=john@doe.com
     OWNER_GIVEN_NAME=John
     OWNER_FAMILY_NAME=Doe
     OWNER_ORG_UNIT=My unit
     OWNER_ORGANIZATION=My org
     OWNER_LOCALITY=Copenhagen
     OWNER_STATE_OR_PROVINCE=Denmark
     OWNER_COUNTRY_NAME=DK
     ```
     The sample's values work as they are for a local install on `https://localhost:4443/`.
  3. `make up` creates the rest on its first run, and keeps what already exists:
     - `PROXY_SECRET`, `WEBALGEBRA_CALLER_SECRET` and `FUSEKI_ADMIN_PASSWORD` in `.env`, three random values Docker Compose refuses to start without: the secret nginx sends to the platform with every request, the one it sends the [assistant](#assistant)'s plan service, and the password of Fuseki's admin API (`make secrets`)
     - the certificate and truststore passwords in `secrets/`: `client_truststore_password.txt`, `owner_cert_password.txt` and `secretary_cert_password.txt` (`make secrets`). The one you will need to remember in order to authenticate with LinkedDataHub using WebID client certificate is `owner_cert_password`
     - the [assistant](#assistant)'s model key files `secrets/anthropic_api_key.txt` and `secrets/openai_api_key.txt`, empty: an empty file is no key (`make secrets`)
     - the server's SSL certificate in `ssl/server/`, made by `./bin/server-cert-gen.sh .env nginx ssl` (`make cert`)

     To set any of them yourself, create it before the first `make up`. The model key files are the ones to fill in yourself if you [enable the assistant](#assistant): an Anthropic API key in `secrets/anthropic_api_key.txt` or an OpenAI API key in `secrets/openai_api_key.txt`; with both empty the assistant runs plans but cannot write them.
  4. Launch the application services by running this from command line:
     ```shell
     make up -- --build
     ```
     `make up` passes its arguments on to `docker-compose up`. The `--` is required before any argument starting with `-`, otherwise `make` treats it as one of its own options.

     It will build LinkedDataHub's Docker image, start its container and mount the following sub-folders:
     - `ssl`
       * `owner` stores root owner's WebID certificate, keystore, and public key
       * `secretary` stores root application's WebID certificate, keystore, and public key
       * `server` stores the server's certificate (also used by nginx)
     - `data` where the triplestore(s) will persist RDF data
     - `datasets` where LDH persists agent metadata files
     - `uploads` where LDH stores content-hashed file uploads
     It should take up to half a minute as datasets are being loaded into triplestores. After a successful startup you should see periodic healtcheck requests being made to the https://localhost:4443/ns URL.
  5. Install `ssl/owner/keystore.p12` into a web browser of your choice (password is the `owner_cert_password` secret value)
     - Google Chrome: `Settings > Advanced > Manage Certificates > Import...`
     - Mozilla Firefox: `Options > Privacy > Security > View Certificates... > Import...`
     - Apple Safari: The file is installed directly into the operating system. Open the file and import it using the [Keychain Access](https://support.apple.com/guide/keychain-access/what-is-keychain-access-kyca1083/mac) tool (drag it to the `local` section).
     - Microsoft Edge: Does not support certificate management, you need to install the file into Windows. [Read more here](https://social.technet.microsoft.com/Forums/en-US/18301fff-0467-4e41-8dee-4e44823ed5bf/microsoft-edge-browser-and-ssl-certificates?forum=win10itprogeneral).
  6. For authenticated API access use the `ssl/owner/cert.pem` HTTPS client certificate with `curl`, or the `ssl/owner/keystore.p12` keystore beside it with the [`ldh` CLI](#command-line-interface).
     If you are running Linux with user other than `root`, you might need to fix the certificate permissions because Docker bind mounts are owned by `root` by default. For example:
     ```shell
     sudo setfacl -m u:$(whoami):r ./ssl/owner/*
     ```
  7. Open **https://localhost:4443/** in the web browser or use the API, for example:
     ```shell
     curl -k -E ./ssl/owner/cert.pem:<your cert password> -H "Accept: text/turtle" 'https://localhost:4443/'
     ```
     ```shell
     ldh get -c ./ssl/owner/keystore.p12 -p <your cert password> --accept text/turtle 'https://localhost:4443/'
     ```

  ### Notes

  * There might go up to a minute before the web server is available because the nginx server depends on healthy LinkedDataHub and the healthcheck is done every 20s
  * You will likely get a browser warning such as `Your connection is not private` in Chrome or `Warning: Potential Security Risk Ahead` in Firefox due to the self-signed server certificate. Ignore it: click `Advanced` and `Proceed` or `Accept the risk` to proceed.
    * If this option does not appear in Chrome (as observed on some MacOS), you can open `chrome://flags/#allow-insecure-localhost`, switch `Allow invalid certificates for resources loaded from localhost` to `Enabled` and restart Chrome
  * MacOS: Chrome subdomain support: Chrome on macOS requires the server certificate to be installed to the System keychain to properly load resources from dataspace subdomains (e.g., `admin.localhost:4443`). Firefox is more lenient and will work without this step.
    1. Open **Keychain Access** (Applications > Utilities > Keychain Access)
    2. Select **System** keychain in the left sidebar
    3. **File** → **Import Items** → select `ssl/server/server.crt`
    4. Enter your admin password when prompted
    5. Double-click the "localhost" certificate
    6. Expand the **Trust** section
    7. Set "When using this certificate:" to **Always Trust**
    8. Close the window (enter password again)
    9. Completely quit Chrome (Cmd+Q) and restart

    Alternatively, use the command line:
    ```shell
    sudo security add-trusted-cert -d -r trustRoot -k /Library/Keychains/System.keychain ssl/server/server.crt
    ```
  * `.env_sample` and `.env` files might be invisible in MacOS Finder which hides filenames starting with a dot. You should be able to [create it using Terminal](https://stackoverflow.com/questions/5891365/mac-os-x-doesnt-allow-to-name-files-starting-with-a-dot-how-do-i-name-the-hta) however.
  * On Linux your user may need to be a member of the `docker` group. Add it using
  ```shell
  sudo usermod -aG docker ${USER}
  ```
  and re-login with your user. An alternative, but not recommended, is to run
  ```shell
  sudo make up
  ```
</details>

## Configuration

<details>
  <summary>Click to expand</summary>

  ### Base URI

  A common case is changing the base URI from the default `https://localhost:4443/` to your own.

  Lets use `https://ec2-54-235-229-141.compute-1.amazonaws.com/` as an example. We need to split the URI into components and set them in the `.env` file using the following parameters:
  ```
  PROTOCOL=https
  HTTP_PORT=80
  HTTPS_PORT=443
  HOST=ec2-54-235-229-141.compute-1.amazonaws.com
  ```

  A dataspace serves its documents from the root of its origin, so the base URI is always the origin followed by `/` — there is no sub-path component to configure. Deploying several dataspaces on one instance is a matter of giving each its own subdomain, as described in [Dataspaces](#dataspaces) below.

  ### Dataspaces

  Since version 5.1.0, a single LinkedDataHub instance supports multiple **dataspaces**, each identified by a distinct subdomain (origin). Each dataspace consists of a pair of applications: an end-user app (e.g. `https://northwind-traders.demo.localhost:4443`) and an admin app on the `admin.` subdomain (e.g. `https://admin.northwind-traders.demo.localhost:4443`).

  Dataspace configuration is split across two files:
  - [`config/dataspaces.trig`](https://github.com/AtomGraph/LinkedDataHub/blob/master/config/dataspaces.trig) — public metadata: origins (`lds:origin`), ontologies, stylesheets
  - [`config/system.trig`](https://github.com/AtomGraph/LinkedDataHub/blob/master/config/system.trig) — internal wiring: SPARQL service bindings and dataspace types (`lds:AdminDataspace`/`lds:EndUserDataspace`)

  To add a new dataspace, add corresponding entries to both files. Relative URIs will be resolved against the base URI configured in the `.env` file.

_:warning: Do not use blank nodes to identify applications or services. We recommend using the `urn:` URI scheme, since LinkedDataHub application resources are not accessible under their own dataspace._

  ### Graph versioning

  Since version 5.9.0, LinkedDataHub can mirror every document of a dataspace into a GitHub repository. Each document (named graph) becomes an N-Triples file, and every write (`POST`/`PUT`/`PATCH`/`DELETE`) becomes a commit authored with the agent's WebID — giving you a full history, audit trail, and undo capability using plain git tooling. Commits happen asynchronously in the background and are best-effort: if GitHub is unavailable or the token is invalid, writes succeed as usual and the failures are only logged.

  Historical versions can be retrieved with the `version` query parameter using a commit SHA:
  ```shell
  curl -k -E ./ssl/owner/cert.pem:<your cert password> -H "Accept: text/turtle" 'https://localhost:4443/my-doc/?version=<commit-sha>'
  ```
  Version responses are immutable and carry a `Memento-Datetime` header with the commit's datetime. They are subject to the same access control as the live document.

  Versioning is **disabled by default**. To enable it for a dataspace:

  1. Create a GitHub repository (a private one is recommended) that will store the graph files.
  2. Obtain an access token: on GitHub, go to **Settings > Developer settings > Personal access tokens > Fine-grained tokens > Generate new token**. Under **Repository access** select **Only select repositories** and pick the repository from step 1; under **Permissions > Repository permissions** set **Contents** to **Read and write**. Generate the token and copy it (it starts with `github_pat_`). A classic token with the `repo` scope works as well, but grants far broader access.
  3. Describe the repository in [`config/system.trig`](https://github.com/AtomGraph/LinkedDataHub/blob/master/config/system.trig) and link the application to it (an example is included in the file):
     ```turtle
     <urn:linkeddatahub:apps/end-user>
     {
         <urn:linkeddatahub:apps/end-user> lds:versioningRepository <urn:linkeddatahub:versioning/end-user> .
     }

     <urn:linkeddatahub:versioning/end-user>
     {
         <urn:linkeddatahub:versioning/end-user> a doap:GitRepository ;
             doap:location <https://github.com/OWNER/REPO> ;
             github:branch "main" ;
             github:pathPrefix "graphs" .
     }
     ```
  4. Put the token into `secrets/credentials.trig` (create the file if it does not exist) as an `a:authToken` of the repository resource:
     ```turtle
     @prefix a: <https://w3id.org/atomgraph/core#> .

     <urn:linkeddatahub:versioning/end-user>
     {
         <urn:linkeddatahub:versioning/end-user> a:authToken "github_pat_..." .
     }
     ```
  5. Enable the `credentials` secret in `docker-compose.yml` by uncommenting it in the top-level `secrets:` block and in the `linkeddatahub` service's `secrets:` list.
  6. Restart with `make up`. The startup log will confirm: `Graph versioning enabled for application <...>`.

  Multiple dataspaces can be versioned into different repositories with different tokens. The token never appears in the environment or the process table — it is merged into the internal context dataset from the Docker secret, the same mechanism used for SPARQL service credentials.

  ### Secrets

  Secrets used in `docker-compose.yml`:

  <dl>
    <dt><code>owner_cert_password</code></dt>
    <dd>Password of the owner's WebID certificate</dd>
    <dt><code>secretary_cert_password</code></dt>
    <dd>Password of the secretary's WebID certificate</dd>
    <dt><code>client_truststore_password</code></dt>
    <dd>Password of the client truststore</dd>
    <dt><code>anthropic_api_key</code></dt>
    <dd>Anthropic API key the <code>web-algebra</code> service writes the <a href="#assistant">assistant</a>'s plans with (<code>secrets/anthropic_api_key.txt</code>). Used before the OpenAI key when both are set. <code>make secrets</code> creates the file empty, which is no key</dd>
    <dt><code>openai_api_key</code></dt>
    <dd>OpenAI API key the <code>web-algebra</code> service writes the <a href="#assistant">assistant</a>'s plans with (<code>secrets/openai_api_key.txt</code>). <code>make secrets</code> creates the file empty, which is no key. With neither key the service executes plans but writes none, and the assistant says that no model key is configured</dd>
    <dt><code>login_&lt;name&gt;_client_id</code></dt>
    <dd>Client ID registered with the <a href="#login-providers">login provider</a> <code>&lt;name&gt;</code> of <code>LOGIN_PROVIDERS</code>, such as <code>login_google_client_id</code></dd>
    <dt><code>login_&lt;name&gt;_client_secret</code></dt>
    <dd>Client secret registered with the login provider <code>&lt;name&gt;</code></dd>
    <dt><code>credentials</code></dt>
    <dd>TriG dataset (<code>secrets/credentials.trig</code>) with service credentials such as SPARQL auth and <a href="#graph-versioning">graph versioning</a> tokens, merged into the system dataset at startup</dd>
  </dl>

  ### Login providers

  People sign in with any OpenID Connect provider (Microsoft Entra ID, Okta, Keycloak, Auth0, ...), and with several at once. Each is named in `LOGIN_PROVIDERS`, whose order is the order of the sign-in buttons; a provider it does not name is not offered. Each is configured by its issuer; its endpoints are read from the issuer's discovery document (`<issuer>/.well-known/openid-configuration`) on the first login with it. A name is made of `a-z`, `0-9` and `-`; it keys the provider's settings and its addresses, `oauth2/authorize/<name>` and `oauth2/login/<name>`, the latter being the redirect URI to register with the provider. In the variables' names it is upper-cased, with `-` as `_`.

  ```yaml
  secrets:
    login_google_client_id:
      file: ./secrets/login/google/client_id.txt
    login_google_client_secret:
      file: ./secrets/login/google/client_secret.txt
    login_example_client_id:
      file: ./secrets/login/example/client_id.txt
    login_example_client_secret:
      file: ./secrets/login/example/client_secret.txt
  services:
    linkeddatahub:
      environment:
        - LOGIN_PROVIDERS=google example
        - LOGIN_EXAMPLE_ISSUER=https://example.okta.com
        - LOGIN_EXAMPLE_LABEL=Okta
      secrets:
        - login_google_client_id
        - login_google_client_secret
        - login_example_client_id
        - login_example_client_secret
  ```

  <dl>
    <dt><code>LOGIN_&lt;NAME&gt;_ISSUER</code></dt>
    <dd>The provider's issuer. Its discovery document has to name the same issuer, and its ID tokens are accepted only with it. Required, except for <code>google</code> and <code>orcid</code></dd>
    <dt><code>LOGIN_&lt;NAME&gt;_LABEL</code></dt>
    <dd>The words of the provider's sign-in button, after "Login with". The name by default ("Google" and "ORCID" for <code>google</code> and <code>orcid</code>)</dd>
    <dt><code>LOGIN_&lt;NAME&gt;_SCOPE</code></dt>
    <dd>The scope asked for. <code>openid email profile</code> by default, plus <code>offline_access</code> when the provider's discovery document lists it, so that it issues a refresh token (<code>openid</code> for <code>orcid</code>)</dd>
    <dt><code>LOGIN_&lt;NAME&gt;_TRUST_EMAIL</code></dt>
    <dd><code>true</code> to take the provider's <code>email</code> on a first login without <code>email_verified</code>, which Microsoft Entra ID often does not send. The address links the login to the agent who has it, so trust a provider only if its addresses are set by one organisation: a single tenant (<code>https://login.microsoftonline.com/&lt;tenant&gt;/v2.0</code>), never a multi-tenant issuer such as Entra's <code>common</code> or <code>organizations</code>, where anyone's tenant could claim anyone's address. Otherwise only a verified address is taken</dd>
  </dl>

  `google` and `orcid` are names like any other, with defaults of their own, each of which `LOGIN_GOOGLE_*` and `LOGIN_ORCID_*` override: Google's issuer `https://accounts.google.com`, whose endpoints are known in advance and which is asked for a refresh token, and ORCID's `https://orcid.org` (`LOGIN_ORCID_ISSUER=https://sandbox.orcid.org` for a client of ORCID's sandbox), whose endpoints are under the issuer and whose ID tokens and UserInfo carry no email address. Register `oauth2/login/google` or `oauth2/login/orcid` as the redirect URI. An account is keyed by its provider's issuer and its subject, so the same subject of two providers is two accounts.

  Anyone may read the configured providers' sign-in addresses: the "OAuth2 login access" authorization of each admin dataspace lists them, and it is a [configuration document](#configuration-documents), written on every start. A provider added to `LOGIN_PROVIDERS` can be signed in with after a restart, and a provider taken out of it can no longer be (`403`).

  ### Configuration documents

  A few documents follow the configuration rather than being seeded once: the platform writes them on every start, whether or not the dataspace's datasets are loaded on that start (`LOAD_DATASETS`). Each graph of `platform/config-documents/admin/*.trig.template` (or `end-user/` for end-user dataspaces), filled in from the configuration, replaces the graph of the same URI in the dataspace's graph store; nothing else in the store is touched. Such a document is owned by the configuration: **an edit made to it through the platform does not outlive a restart**. Change the configuration instead.

  | Document | Written from |
  |----------|--------------|
  | `acl/authorizations/oauth2/` of each admin dataspace, "OAuth2 login access" | the sign-in addresses of the providers `LOGIN_PROVIDERS` names |

  ### Environment

  LinkedDataHub supports a range of configuration options that can be passed as environment parameters in `docker-compose.yml`. The most common ones are:

  <dl>
    <dt><code>LOGIN_PROVIDERS</code></dt>
    <dd>Names of the OpenID Connect providers people sign in with, such as <code>google orcid</code>, separated by spaces, in the order of their sign-in buttons (see <a href="#login-providers">Login providers</a>)</dd>
    <dt><code>CATALINA_OPTS</code></dt>
    <dd>Tomcat's <a href="https://tomcat.apache.org/tomcat-9.0-doc/RUNNING.txt">command line options</a></dd>
    <dt><code>SELF_SIGNED_CERT</code></dt>
    <dd><code>true</code> if the server certificate is self-signed</dd>
    <dt><code>SIGN_UP_CERT_VALIDITY</code></dt>
    <dd>Validity of the WebID certificates of signed up users (<em>not the owner's</em>)</dd>
    <dt><code>IMPORT_KEEPALIVE</code></dt>
    <dd>The period for which the data import can keep an open HTTP connection before it times out, in ms. The larger files are being imported, the longer it has to be in order for the import to complete.</dd>
    <dt><code>MAX_CONTENT_LENGTH</code></dt>
    <dd>Maximum allowed size of the request body, in bytes</dd>
    <dt><code>MAX_QUERY_RESPONSE_LENGTH</code></dt>
    <dd>Maximum length of a query result the <code>/sparql</code> endpoint answers with, in bytes. A longer one is refused with <code>502</code>. 5242880 (5 MiB) by default</dd>
    <dt><code>VARNISH_SPARQL_STORAGE</code></dt>
    <dd>Size of the store the Varnish caches in front of the triplestore keep SPARQL results in, apart from their main one (Varnish size syntax, e.g. <code>64M</code>). A result too large for it ends the fetch, and the triplestore abandons the query, which bounds what one runaway query costs. <code>64M</code> by default</dd>
    <dt><code>COMPOSE_PROFILES</code></dt>
    <dd><code>assistant</code> to run and offer the <a href="#assistant">assistant</a>. Disabled by default</dd>
    <dt><code>WEBALGEBRA_VERSION</code></dt>
    <dd>Tag of the <code>ghcr.io/atomgraph/webalgebra-server-ldh</code> image the <a href="#assistant">assistant</a> runs; <code>local</code> for an image built from a REST-VKG checkout. <code>latest</code> by default</dd>
    <dt><code>ANTHROPIC_MODEL</code></dt>
    <dd>Anthropic model the <a href="#assistant">assistant</a> writes plans and queries with, when it has an Anthropic key. <code>claude-haiku-5-5</code> by default</dd>
    <dt><code>OPENAI_MODEL</code></dt>
    <dd>OpenAI model the <a href="#assistant">assistant</a> writes plans and queries with, when it has an OpenAI key and no Anthropic one. <code>gpt-4o</code> by default</dd>
    <dt><code>WEBALGEBRA_CALLER_SECRET</code></dt>
    <dd>Secret nginx sends the <a href="#assistant">assistant</a>'s plan service in a <code>Caller-Secret</code> header; the service refuses a request without it, so that only nginx can reach it. Required, whether the assistant runs or not; <code>make secrets</code> generates one</dd>
    <dt><code>FUSEKI_ADMIN_PASSWORD</code></dt>
    <dd>Password of Fuseki's <code>admin</code> user, for the admin API that creates and removes a dataset per dataspace. Required; <code>make secrets</code> generates one</dd>
    <dt><code>MAIL_SMTP_HOST</code></dt>
    <dd>Hostname of the mail server</dd>
    <dt><code>MAIL_SMTP_PORT</code></dt>
    <dd>Port number of the mail server</dd>
  </dl>

The options are described in more detail in the [configuration documentation](https://docs.linkeddatahub.com/reference/configuration/).

The search box asks a text index where the dataspace's service declares one, and runs a regex over every label where it does not. The end-user dataset in `config/fuseki/config.ttl` carries a jena-text index over the labels the search reads, and `config/system.trig` declares it on the dataspace's service with `sd:propertyFeature <http://jena.apache.org/text#query>`. The index follows writes through Fuseki on its own; after a bulk load with `tdb2.tdbloader`, `make reindex` rebuilds it from the data (`make load` runs it).

  ## Reset

  If you need to start fresh and wipe the existing setup (e.g. after configuring a new base URI), you can do that using
  ```shell
  make drop
  ```
  It asks for confirmation, then stops the services and removes their volumes before deleting the `datasets`, `fuseki`, `ssl`, and `uploads` folders. Stopping first matters: deleting those folders while the containers are running leaves Fuseki writing into directories that no longer exist.

_:warning: This will **remove the persisted data and files** as well as Docker volumes._
</details>

## [Documentation](https://docs.linkeddatahub.com/)

* [Get started](https://docs.linkeddatahub.com/get-started/)
* [Reference](https://docs.linkeddatahub.com/reference/)
* [User guide](https://docs.linkeddatahub.com/user-guide/)

## [Command line interface](https://docs.linkeddatahub.com/reference/command-line-interface/)

`ldh` wraps the HTTP API into a single executable with convenient parameters. It can be used for testing, automation, scheduled execution and such. It is usually much quicker to perform actions using the CLI rather than the user interface, as well as easier to reproduce.

Every release attaches an `ldh-<version>.tar.gz` archive, which needs only a Java 21 runtime — no build tools and no source checkout:

```shell
tar -xzf ldh-<version>.tar.gz
export PATH="$PWD/ldh-<version>:$PATH"

ldh --help
```

To build it from source instead — the CLI lives in the [`cli`](https://github.com/AtomGraph/LinkedDataHub/tree/master/cli) subfolder and needs Java 21 and Maven:

```shell
make cli
```

which prints the `export PATH=...` line to run afterwards. If you will be using LinkedDataHub's CLI regularly, add that `export` to your shell profile.

Commands authenticate with a WebID client certificate, read from a **PKCS12 keystore** or a **PEM file** holding the certificate and its private key — `ssl/owner/keystore.p12` and `ssl/owner/cert.pem` are the owner's, either works. Options that repeat across commands can be set once as environment variables:

```shell
export LDH_CERT_FILE=./ssl/owner/keystore.p12
export LDH_CERT_PASSWORD=$(cat secrets/owner_cert_password.txt)
export LDH_BASE=https://localhost:4443/

ldh create container --parent "$LDH_BASE" --title "Concepts" --slug concepts
ldh create item --container "${LDH_BASE}concepts/" --title "Example" --slug example
```

Commands that create or append to a document print its URL as the only line on stdout, so they compose in shell pipelines: `item=$(ldh create item ...)`. Commands group by verb — `ldh create container`, `ldh add xhtml-block`, `ldh import csv`, `ldh admin create group` — with `import` holding the workflows that compose the atomic commands. See [`cli/README.md`](https://github.com/AtomGraph/LinkedDataHub/blob/master/cli/README.md) for the full command table and the differences from the scripts.

_:warning: The `bin/` HTTP API scripts that `ldh` replaces have been **removed**; the [migration table](https://github.com/AtomGraph/LinkedDataHub/blob/master/cli/README.md#script--command-migration) maps each to its command. The certificate and WebID tooling (`webid-keygen.sh`, `webid-keygen-pem.sh`, `webid-uri.sh`, `webid-modulus.sh`, `server-cert-gen.sh`) talks to no API and stays in `bin/`._

## Sample applications

### [Demo apps](https://github.com/AtomGraph/LinkedDataHub-Apps)

These demo applications can be installed into a LinkedDataHub instance using `make install`. You will need to provide the path to your WebID certificate as well as its password.

## AI-Powered Automation

AI agents work with LinkedDataHub through the same HTTP API and access control as people do: an agent acts as a WebID, and can read and write only what that WebID may.

### Assistant

Users signed in with a WebID certificate who have append access to a document can open the assistant from its creation bar. A question becomes a Web-Algebra plan, and the plan is shown before anything runs. A plan that only reads can run straight away, and one that writes waits for the user to press Execute. The plan runs as the user who asked. Each conversation is stored in the document as a block, so it is still there when the user comes back.

_:warning: The assistant is **opt-in**. It is served by the `web-algebra` service, whose image (`ghcr.io/atomgraph/webalgebra-server-ldh`) is proprietary: AtomGraph publishes the image but not its source, and LinkedDataHub's license does not cover it._

To enable it, add to `.env`:
```
COMPOSE_PROFILES=assistant
```
The profile starts the service, and the platform reads the same variable to show the Assistant button. Set it in `.env` rather than with `docker compose --profile`, which the platform does not see. Writing plans needs a model key: put an Anthropic API key in `secrets/anthropic_api_key.txt` or an OpenAI API key in `secrets/openai_api_key.txt` (`make secrets` creates both empty, see [Setup](#setup)), then recreate the `web-algebra` service. The Anthropic key is used when both are set; `ANTHROPIC_MODEL` and `OPENAI_MODEL` in `.env` choose the model. With both files empty the assistant can still run plans but cannot write them, and says that no model key is configured. See the [assistant reference](https://docs.linkeddatahub.com/reference/assistant/#setup) for details.

### [Claude Code plugin and skills](https://github.com/AtomGraph/LinkedDataHub/tree/master/plugins/ldh)

The `ldh` plugin gives [Claude Code](https://claude.com/claude-code) skills for building on LinkedDataHub with the `ldh` CLI: provisioning a dataspace, modelling and importing a dataset, building an app, and writing a reusable package. Install it in Claude Code with:

```
/plugin marketplace add AtomGraph/LinkedDataHub
/plugin install ldh@linkeddatahub
```

Claude loads a skill by itself when a request matches it, for example:

> Here are products.csv and categories.csv. Model them with schema.org, import them into the inventory dataspace, and make each category's page list its products.

The skills need a LinkedDataHub instance, the owner's WebID certificate and the `ldh` CLI. See [`plugins/ldh/README.md`](https://github.com/AtomGraph/LinkedDataHub/blob/master/plugins/ldh/README.md) for the skills and more example requests.

### [Web-Algebra](https://github.com/AtomGraph/Web-Algebra) and MCP

Web-Algebra expresses LinkedDataHub operations, SPARQL queries and Linked Data reads as plans that run as one unit. The assistant writes its plans in it, and its [Model Context Protocol](https://modelcontextprotocol.io/) server exposes LinkedDataHub operations as tools to any MCP client, such as Claude Code or Cursor. Connected with a WebID certificate, an agent can create containers and items, add views, queries and charts, and run SPARQL. It can build a working application in a dataspace this way. The application is documents like any other, and you can keep editing them by hand. See [Connect an agent](https://docs.linkeddatahub.com/get-started/agents/) for the setup, and [`AGENTS.md`](AGENTS.md) for the conventions an agent should follow when it writes to LinkedDataHub.

## How to get involved

* contribute a new LDH application or modify [one of ours](https://github.com/AtomGraph/LinkedDataHub-Apps)
* work on [good first issues](../../contribute)
* work on the features in our [Roadmap](../../wiki/Roadmap)
* join our [community](#community)

## Test suite

LinkedDataHub includes an HTTP [test suite](https://github.com/AtomGraph/LinkedDataHub/tree/master/tests/http), run with `make tests`. It builds its fixtures with `ldh`, which `make tests` builds and puts on the `$PATH` for the run. The server implementation is also covered by the [Processor test suite](https://github.com/AtomGraph/Processor/tree/master/http-tests).

![HTTP-tests](https://github.com/AtomGraph/LinkedDataHub/actions/workflows/http-tests.yml/badge.svg)

## Formal verification

The parts of LinkedDataHub whose failure is a security incident are specified in [Lean 4](https://lean-lang.org/), with machine-checked proofs of what the server guarantees:

* [graph store](formal/http/): its answer to every request, and the invariants every write keeps, covering the document hierarchy, types limited to the hierarchy classes, and ownership. A write guarded by `If-Match` loses no update, and the Memento TimeGate selects the version closest to the requested datetime
* [access control](formal/acl/): the authorization decision in front of the graph store. A denied request answers `403` and reveals nothing else, not even whether the document exists. A write to an end-user document changes no authorization over any other document, and an authorization scoped to end-user documents opens no admin document

The models are transcribed from the code, not extracted from it. The `Formal` workflow builds them on every push, fails on an unproven theorem, and fails a pull request that changes a transcribed source without changing the model. The HTTP test suite replays the models' answers against a running server, comparing the status and the document's graph after each request. See [`formal/README.md`](formal/README.md) for the roadmap.

![Formal](https://github.com/AtomGraph/LinkedDataHub/actions/workflows/formal.yml/badge.svg)

## Dependencies

### Browser

* [Saxon-JS](https://www.saxonica.com/saxon-js/)
* [Traqula](https://github.com/comunica/traqula)
* [OpenLayers](https://openlayers.org)
* [Google Charts](https://developers.google.com/chart)

### Java

* [Jersey](https://eclipse-ee4j.github.io/jersey/)
* [JavaMail](https://javaee.github.io/javamail/)
* [Guava](https://github.com/google/guava)
* [java-jwt](https://github.com/auth0/java-jwt)
* [ExpiringMap](https://github.com/jhalterman/expiringmap)
* [CSV2RDF](https://github.com/AtomGraph/CSV2RDF)
* [Web-Client](https://github.com/AtomGraph/Web-Client)
* [Twirl](https://github.com/AtomGraph/Twirl)
* [jena-shacl](https://mvnrepository.com/artifact/org.apache.jena/jena-shacl)

### Docker

* [nginx](https://hub.docker.com/_/nginx)
* [varnish](https://hub.docker.com/_/varnish)
* [atomgraph/fuseki](https://hub.docker.com/r/atomgraph/fuseki)
* [namshi/smtp](https://hub.docker.com/r/namshi/smtp)
* `ghcr.io/atomgraph/webalgebra-server-ldh` — optional, proprietary (see [Assistant](#assistant))

## Support

Please [report issues](https://github.com/AtomGraph/LinkedDataHub/issues) if you've encountered a bug or have a feature request.

Commercial consulting, development, and support are available from [AtomGraph](https://atomgraph.com).

## Community

* [linkeddatahub@groups.io](https://groups.io/g/linkeddatahub) (mailing list)
* [linkeddatahub/Lobby](https://gitter.im/linkeddatahub/Lobby) on gitter
* [@atomgraphhq](https://twitter.com/atomgraphhq) on Twitter
* [AtomGraph](https://www.linkedin.com/company/atomgraph/) on LinkedIn
* [@atomgraph](https://www.youtube.com/@atomgraph) on YouTube
