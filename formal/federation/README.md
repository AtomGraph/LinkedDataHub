| `trustedTarget`, `decided`, `platformRun` | `ServiceTargets.isTrusted`, `decide`, `Decision`; the grants `SPARQLEndpointImpl.getResponseBuilder` asks for; `Application.getTrustedServiceEndpoints` |
| `LdhFederation/Rule.lean` | Whose access a query is run with: its asker's among trusted targets, an anonymous agent's otherwise |
# LinkedDataHub federation model in Lean

A Lean 4 model of a federated query: a query asked at one dataspace's SPARQL endpoint that names other endpoints with
`SERVICE`. It covers the three places the asker's identity passes through: the platform, which decides the targets
and marks each with the agent who asked; the store's module, which checks the marker and makes the call as the
secretary on the agent's behalf; and the door of the target, which is the authentication model's filter chain
([`../auth/`](../auth/), required by path). It proves who each call is made as, what each endpoint of a query is sent, and that
what an asker may read reaches only endpoints the deployment trusts.

The model is a specification. It is not extracted from the Java: each definition is transcribed from the code listed
in the mapping below, and when that code changes, the definition changes in the same commit.

## Building

```bash
cd formal/federation
lake build
```

Lean `v4.15.0` (pinned in `lean-toolchain`), core library only, with no Mathlib. `lake build` builds the graph store,
ACL and authentication models first. `tracks-code.sh` fails when a source listed under "Mapping to the code" changes
without a change in this directory:

```bash
formal/federation/tracks-code.sh origin/develop
```

## Files

| File | Contents |
|------|----------|
| `LdhFederation/Marker.lean` | The platform: which `SERVICE` targets are refused, and the marker written on the rest |
| `LdhFederation/Call.lean` | The store's module: reading and checking a marker, and what becomes of each call |
| `LdhFederation/Door.lean` | The target: a delegated call through `LdhAuth.authenticate`, and the hop end to end |
| `LdhFederation/Flow.lean` | What each endpoint of a query is sent, and two counterexamples |
| `LdhFederation/Rule.lean` | A rule the code does not have yet, which closes the counterexamples for a query its asker did not write |

## The model

- **The asker** is the agent the asking dataspace authenticated the query's request as: by a certificate, by a
  delegate's certificate with `On-Behalf-Of`, or by an ID token. From here on it is an agent's URI, and how it was
  established is not read again. An agent who logged in with an ID token holds no key, and needs none.
- **The platform (`target`):**
  - A target that is a variable, an internal address, or a dataspace of this deployment named other than by its
    endpoint is `400`. A mounted URI is accepted. An `https` target on the deployment's domain is not checked for
    being internal: it is reached through the front door.
  - Every `ldh-` parameter the query's author wrote is removed (`strip`).
  - The query is run with its asker's access only if every target is trusted (`trustedTarget`, `decided`): a
    dataspace or a mount of this deployment, or an endpoint it lists (`SERVICE_TRUSTED_ENDPOINTS`). Otherwise it is
    run as an anonymous agent's: the endpoint answers its own patterns with what everyone may read, and no target is
    marked.
  - With delegation on and an agent to run the query as, every `https` target is marked (`mark`): the agent, an
    expiry five minutes on,
    and the secretary's signature over the target, the asker and the expiry.
- **The signature (`Sig`)** is symbolic: the key, and what it is over. That nothing else verifies is the model's
  assumption on `SHA256withRSA`.
- **The module (`exec`):**
  - An IRI with no `ldh-` parameter is called as before, with no credentials.
  - An unknown or malformed parameter, or some of the three without the others, fails the query.
  - Without a keystore the marker is dropped. With one that cannot be read yet the query fails.
  - A marker that is expired or not signed with the module's key over its own target, agent and expiry fails the
    query, `SILENT` or not.
  - A target that asks for a client certificate is called as the secretary with `On-Behalf-Of` naming the agent. One
    that does not is called anonymously.
- **The door (`delegatedRequest`):** a delegated call arrives through the target's proxy with the secretary's
  certificate, `On-Behalf-Of` and no cookie, and goes through `LdhAuth.authenticate` like any request. The target's own
  authorization then decides.
- **A query (`run`):** its legs in order, each the asking dataspace's own patterns or a `SERVICE`. A `SERVICE` is sent
  every value the legs before it produced.

## Mapping to the code

| Lean | Code |
|------|------|
| `Deployment`, `refusal`, `target`, `marked`, `ttl` | `ServiceTargets.target`, `isOnDomain`, `MARKER_TTL`; its construction in `SPARQLEndpointImpl` |
| `Iri`, `Param`, `strip`, `mark`, `Sig` | `server/util/ServiceDelegation`: `strip`, `mark`, `canonical` |
| `parse`, `agentOf`, `expiresOf`, `sigOf`, `verify` | the module's `ServiceDelegation`: `parse`, `verify` |
| `Keys`, `Module`, `Call`, `exec` | `DelegatingServiceExecutor.createExecution`, its `Delegation` supplier |
| `Module.asks` | `Routes.asksForCertificate`, `probe` |
| `delegatedRequest` | the headers `DelegatingServiceExecutor` adds; `Routes.client` |
| `LdhAuth.authenticate`, `LdhAuth.serve` | the authentication model's mapping |

`ServiceTargets` and the platform's `ServiceDelegation` are in `src/main/java/com/atomgraph/linkeddatahub/server/util/`,
`SPARQLEndpointImpl` in `server/model/impl/`, and the module in
`fuseki-module/src/main/java/com/atomgraph/linkeddatahub/fuseki/`.

## Results

Proven with no `sorry`, using only the axioms `propext` and `Quot.sound`:

| Theorem | Statement |
|---------|-----------|
| `variable_refused`, `internal_refused`, `dataspace_by_endpoint_only`, `mounted_accepted` | What the platform refuses before the store sees the query, and that a mounted URI is accepted |
| `author_marker_inert` | The decision and the marker written are the same whatever `ldh-` parameters the query's author put on the IRI |
| `marked_cases` | What the store is given carries no marker, or the platform's own: the asker, on an `https` target |
| `anonymous_unmarked`, `delegation_off_unmarked`, `plain_http_unmarked` | An anonymous query, a deployment with delegation off and a target that is not `https` are not marked |
| `delegated_signed` | Whatever sent the store the query, a call made on behalf of an agent had an IRI carrying the module's key's signature over that target, that agent and an expiry still ahead, and its target asked for a certificate |
| `not_told_unless_asked` | No call to a target that does not ask for a certificate is delegated: the agent is not announced to it |
| `unconfigured_never_delegates` | Without a keystore, nothing is delegated |
| `delegated_is_asker` | Of a query that came through the platform, a delegated call is to the target the query named and names the agent the platform authenticated |
| `anonymous_asker_anonymous` | An anonymous query's calls are anonymous |
| `platform_call` | While the marker holds, an authenticated agent's call to an `https` target is delegated if the target asks for a certificate and anonymous if not |
| `marker_expires`, `other_key_fails` | A call made after the marker's expiry, or checked against another key, fails the query |
| `anonymous_call_anonymous` | An anonymous call is anonymous at the target's door |
| `door_sound` | The door admits a delegated call as the agent it names or as nobody, never as the secretary or another agent |
| `door_complete` | An agent whose document says the secretary delegates it is admitted, with or without a key of its own |
| `enrolled_agent_admitted` | An agent the platform enrolled, by signing up or by a first OAuth login, is admitted: the delegation is what enrolling wrote into its document |
| `service_as_asker` | End to end: whatever the target establishes for a call the store delegated, it is the asker or anonymous |
| `service_answered_as_direct` | A delegated call the target admits as the agent is answered as every other request of that agent is |
| `caller_cases` | A call is made as the asker or as nobody |
| `later_leg_sees_earlier` | A later `SERVICE` is sent what an earlier one returned |
| `own_data_reaches_service` | A `SERVICE` is sent what the asker may read in the asking dataspace, with or without delegation |
| `single_service_sends_nothing` | A query with a single `SERVICE` and nothing before it sends no data |

`service_as_asker` and `service_answered_as_direct` are what the dataspaces model's README asked of federation: a
query in one dataspace reaching another gets at most what the asker could read there directly, and each dataspace is
guarded by its own door.

Two are what the engine does with a query run with its asker's access. They were counterexamples of the code, which
ran every query so, until the rule below:

- `delegated_read_leaves`: an endpoint returns a value to one agent alone. A query naming it and then a second
  endpoint, run by that agent, sends the value to the second, which was not told who asked. With delegation off the
  first endpoint returns nothing and nothing is sent on.
- `own_read_leaves`: what only the asker may read in the asking dataspace is sent to the `SERVICE` target of a query
  the asker runs, with delegation off.

Neither is a fault of delegation, which does what `service_as_asker` says. They held because a query ran with the
access of whoever's request carried it, and that agent need not have written it: a view or a chart in a document runs
its query for whoever opens the document, and a query an assistant wrote runs for the person it answers. The query's
author is no input to any definition here. `own_read_leaves` was the case before delegation; `delegated_read_leaves`
is what delegation adds, the reach of such a query extending from the asking dataspace to every dataspace that admits
the asker.

## Whose access a query is run with

The platform runs a query with its asker's access when every `SERVICE` target it names is trusted with what the
deployment's agents may read, and as an anonymous agent's otherwise (`decided`, `platformRun`). Nothing is refused, so
a document's query over public data answers the same for whoever opens it.

| Theorem | Statement |
|---------|-----------|
| `platform_untrusted_sees_anonymous_run` | If a query calls a target that is not trusted, the whole query was run as an anonymous agent's, whoever asked: that endpoint is sent only what an anonymous query sends, and none is told who asked |
| `platform_delegates_to_trusted` | The platform delegates to trusted endpoints only |
| `trusted_query_unchanged` | A query among trusted endpoints is run with its asker's access, whoever wrote it |
| `anonymous_query_unchanged` | An anonymous asker's query is run as an anonymous agent's, whatever it names |
| `platform_closed` | The two queries of the counterexamples, through the platform, send the endpoint that is not trusted nothing |
| `trusted_endpoint_is_sent` | A trusted endpoint is still sent what the asker may read |

The rule is stated with the query's author as an input (`effective`, `ruled`): a query known to be its asker's own
could keep the asker's access wherever it calls (`own_query_unchanged`, `untrusted_sees_anonymous_run`,
`delegated_own_or_trusted`, `foreign_query_closed`). The platform cannot establish an author, since it is sent a
query's text and not the document it came from, so it takes every query as someone else's (`decided_eq_effective`,
`platformRun_eq_ruled`).

What the rule leaves:

- **A trusted endpoint receives what a query's openers may read** (`trusted_endpoint_is_sent`). So the trusted
  endpoints are those whose operators the deployment trusts with that. Every dataspace of a deployment is trusted by
  the others: tenants that do not trust each other do not share a deployment.
- **An asker's own query to an endpoint that is not trusted is answered with what everyone may read.** Listing the
  endpoint is the administrator's decision that it may be sent more.

## Not modelled

- **How the engine sends values.** That a `SERVICE` is called with the values of what precedes it in the query sent
  is a fact of ARQ, which the module's `ServiceValuesTest` checks against ARQ itself: a later `SERVICE` is sent what
  an earlier one returned, and what the dataset gave. `run` takes it in its coarsest form, every value so far; the
  engine sends the values of the variables the patterns share, and the same test shows a `SERVICE` that shares none
  is sent none. That narrowing, and the order the engine evaluates a group in, are not modelled.
- **The query's shape.** Sub-queries, `EXISTS`, `OPTIONAL` and `UNION` are rewritten by the platform like any group;
  the model has a list of legs.
- **The marker is not bound to a query.** It signs the target, the agent and the expiry. Until it expires, anything
  that can send the store a query can reuse it for another query to the same target. The store is reached by the
  platform only.
- **The signature and the handshake.** `SHA256withRSA`, TLS and the client certificate are trusted. The probe's cache
  (ten minutes per origin) is taken as it is when the call is made.
- **Routes.** How a call reaches a target on the deployment's own domain (the internal proxy, the `Host` header, the
  rate limit exemption) and through which proxy it reaches any other.
- **`SILENT`.** A delegated call the target refuses fails the query, or yields the incoming solution under `SILENT`.
  Neither changes who the call was made as.
- **The parameters' text.** URL encoding, the order of other parameters and the fragment; `Iri` is the parsed form.
- **The agent's document as served.** Signing up and the first OAuth login write `<secretary> acl:delegates <agent>`
  into the agent's document (`LdhAuth.enrolment`), and `enrolled_agent_admitted` takes the document the target reads to
  hold it. That a dereference of the agent returns the graph the login wrote, to any reader, is not modelled here.
- **One person, two deployments, as one agent.** A person who logs in at two deployments has an agent in each
  (`LdhAuth.login_agent_local`). A call delegated from one arrives at the other as the first deployment's agent
  (`service_as_asker`), and the second's grants to its own agent for that person do not apply to it. Nothing links
  the two.
- **Replay.** The model is not replayed against the server. The platform and the module share the marker's format
  through a test vector, which is the Java's, and `ServiceValuesTest` checks the engine's part.
