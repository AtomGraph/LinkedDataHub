# LinkedDataHub dataspaces model in Lean

A Lean 4 model of a deployment of dataspaces: which server answers for a URI, under whose authorizations, and what a
request can change. Each dataspace serves one origin; a mount maps part of the deployment's URI space onto another
server's; the platform serves a few paths itself on every dataspace. The other models each describe one dataspace (its
graph store, its authorization decision, how its agent is established); this one describes how dataspaces sit side by
side.

The model is a specification. It is not extracted from the Java: each definition is transcribed from the code
listed in the mapping below, and when that code changes, the definition changes in the same commit.

## Building

```bash
cd formal/dataspaces
lake build
```

Lean `v4.15.0` (pinned in `lean-toolchain`), core library only, with no Mathlib. The model stands alone.

The `Formal` workflow builds it on every push, fails on a `sorry`, and on a pull request runs `tracks-code.sh`, which
fails when a source listed under "Mapping to the code" changes without a change in this directory. `Application.java`
counts only through the methods named there, and `DocumentHierarchyGraphStoreImpl.java` only through its refusal of a
document under a mount point:

```bash
formal/dataspaces/tracks-code.sh origin/develop
```

## Files

| File | Contents |
|------|----------|
| `LdhDataspaces/Mount.lean` | URIs as strings; a mount point, what it maps (`mounted`), what lies under it (`isUnder`), forwarding, and `matchMount` with its proofs |
| `LdhDataspaces/Deployment.lean` | Dataspaces by origin, the platform's own paths, `route`; what keeps a deployment `Sound` |
| `LdhDataspaces/Step.lean` | A request: routed, decided by the dataspace it is routed to, answered; a mount added |
| `LdhDataspaces/Theorems.lean` | The guarantees below |

## What is proved

Every theorem is about every deployment, request and decision, not about examples, except the one counterexample.

**Routing.**
- `matchMount_some`, `matchMount_none`: a request is mounted only by a mount whose point maps it, and by the longest
  such; with no mount mapping it, it is not mounted.
- `mounted_same_length`: two different mount points never map one URI at the same length, so with no two mounts at one
  point, the mount a URI goes to is unique.
- `forward_rest`, `forward_exact`: what is forwarded is the target followed by the rest of the path after the mount
  point; an exact mount point forwards to its target, nothing appended.
- `route_mount`, `route_document`: a request goes to a mount only when one maps it, and to the documents only when none
  does and the path is not one of the platform's own.

**No document under a mount point.** `Sound` says no stored document is mounted or beneath a mount point.
- `stored_not_mounted`: in a sound deployment no stored document is routed to a mount; a mount hides nothing.
- `step_sound`: every request keeps the deployment sound; the one that would create a document under a mount point is
  refused (`409`).
- `addMount_sound`: a mount added over no document (`underFree`) keeps it sound.

**Isolation.** `step_isolated`: a request that changes a dataspace's documents is a document request routed to that
dataspace, which allowed it. `step_mount_keeps`: a mounted request changes no dataspace's documents; what its target
does is its own server's.

**Decisions are local, and a mount is no way around them.**
- `step_local`: only the decision of the dataspace a request is routed to counts. Two sets of authorizations that agree
  on it give the same answer and the same documents, whatever any other dataspace's say.
- `forwarded_allowed`: a request is forwarded only to the target of the mount that maps it, and only when the dataspace
  whose origin it is on allows it.

## What the proofs assume

- **The decision is the ACL model's.** `Decide` is a parameter: whether a dataspace's authorizations let an agent make a
  request with a method on a URI (`../acl/`, `allowRequest`). The theorems hold for every decision; which one the
  platform makes is the ACL model's to prove. `AuthorizationFilter` runs on every request that reached a dataspace, a
  mounted one included: it has no mount case, and `AuthenticationFilter` skips none (`../auth/`).
- **Origins are unique.** `matchApp` takes the first dataspace with the request's origin, as `getAppByOrigin` returns
  the first; a deployment gives no two dataspaces one origin.
- **The graph store's other refusals are abstract.** `refuse` stands for whatever else refuses a create (a missing
  parent, a precondition): the graph store model's (`../http/`). Only the mount refusal is this model's.
- **URIs are compared as `MountImpl` compares them**, without the query string and with the scheme and authority
  lower-cased (`withoutQuery`); that normalisation is not modelled.
- **The reserved paths are a predicate.** Which paths the dispatcher serves itself is `Deployment.reserved`; the
  routing theorems hold whatever they are.

## Not modelled yet

- **Federation:** a query in one dataspace reaching another (`SERVICE`) gets at most what the asker could read there
  directly. That is the federation model's (`../federation/`): `service_as_asker`, `service_answered_as_direct`.
- **A service whose resources have no documents** (`ldh:dereferenceable false`): a resource is read from its document,
  or by a `DESCRIBE` on its service, and following links keeps to that service. The client's part is the client
  model's (`../client/`).
- **The deployment changing:** dataspaces added and removed at runtime. Adding a mount is modelled (`addMount`).

## Mapping to the code

| Lean | Code |
|------|------|
| `Str` | `MountImpl.withoutQuery`: scheme, authority and raw path |
| `subtree`, `mounted`, `isUnder` | `MountImpl.isSubtree`, `matches`, `isUnder` |
| `forward` | `MountImpl.getTarget(URI, URI, URI)`, without the query string |
| `better`, `matchMount` | `Application.matchMount(Model, URI)` |
| `matchApp` | `Application.matchApp`, `getAppByOrigin` |
| `route` | `ApplicationFilter.filter` (the dataspace, then the mount), `Dispatcher` (its literal paths before `getSubResource`, which gives `Mount` or the document class) |
| `step`, `.underMount` | `DocumentHierarchyGraphStoreImpl` (`existingModel == null && isUnderMountPoint(getURI())`, `409`); `Application.isUnderMountPoint` |

`route` decides a request by its path. A `?uri=` naming another origin's document is answered before that by
`ApplicationFilter`, with the app shell or `404` since the Linked Data proxy is removed, and the model leaves it out
as it left the proxy out; the removal changes `Dispatcher` in a comment alone. `route` stands as it is.
