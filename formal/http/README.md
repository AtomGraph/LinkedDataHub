# LinkedDataHub graph store model in Lean

A Lean 4 model of LinkedDataHub's graph store: the documents it keeps, the writes it makes of a request, its answer
to every request, the entity tags that guard its writes and the versions it serves (Memento), with proofs of the
invariants those writes keep. Who is asking is no part of it: the
authorization decision comes before all of it, and is the ACL model's ([`../acl/`](../acl/)), which builds on this
one.

The model is a specification. It is not extracted from the Java: each definition is transcribed from the code
listed in the mapping below, and when that code changes, the definition changes in the same commit.

## Building

```bash
cd formal/http
lake build
```

Lean `v4.15.0` (pinned in `lean-toolchain`), core library only, with no Mathlib.

The `Formal` workflow builds the model on every push, fails on a `sorry`, and on a pull request runs
`tracks-code.sh`, which fails when a source listed under "Mapping to the code" changes without a change in this
directory. `web.xml` counts only through `childQuery`. Run it locally against the branch point:

```bash
formal/http/tracks-code.sh origin/develop
```

## Files

| File | Contents |
|------|----------|
| `LdhHttp/Base.lean` | The store (one named graph per document), the document hierarchy, own-graph lookups and requests |
| `LdhHttp/Write.lean` | The graph store's writes as a relation, and the invariants they keep |
| `LdhHttp/Fin.lean` | A store as data, and the abstract store it denotes |
| `LdhHttp/Answer.lean` | The graph store's answer as a program: every status and the store after it, and the proof that what goes through is a `Write` |
| `LdhHttp/Core.lean` | The plain graph store under the platform (`PUT`, `POST`, `DELETE` of the Graph Store Protocol), and the platform as layers over it: its own triples, preconditions, versions |
| `LdhHttp/Skolem.lean` | Blank nodes in a payload and what skolemizing on a write does with them |
| `LdhHttp/Forms.lean` | A form submission (RDF/POST) as a write: the graph its fields spell |
| `LdhHttp/ETag.lean` | Entity tags, the precondition they resolve to, and the proof that a write guarded by one loses no update |
| `LdhHttp/Read.lean` | Representations: a document in the variant negotiation selected, the first layer over the plain read |
| `LdhHttp/Conditional.lean` | Entity tags of representations and the conditional requests that quote them, one layer for reads (`If-None-Match`, `304`) and writes (`If-Match`, `412`) |
| `LdhHttp/Cache.lean` | A cache that revalidates: a layer above conditional requests, beside the server |
| `LdhHttp/Query.lean` | The SPARQL endpoint: the dataset a query is asked of, what a write does to it, and that an answer comes from the documents its asker may read |
| `LdhHttp/Memento.lean` | The TimeGate's choice, the TimeMap, the commit queue and the version file |
| `LdhHttp/IO.lean` | Reading dumps and a request into the model's terms, and printing an answer |
| `Main.lean` | `ldh-http`: the answer over a live instance's datasets, and the TimeGate's choice over a history |

## The model

- **Documents:** one named graph per document, named by the document's URI. The default graph is empty and not
  modelled. A document exists when its graph does.
- **The hierarchy (`Tree`):** the URI parent `put()` resolves, and the roots, the documents with none.
- **The write rule:** a graph written for `x` may state `sioc:has_parent` or `sioc:has_container` of `x` only.
  `PUT` asserts the containment itself: `sioc:has_parent` of a container, `sioc:has_container` of anything else.
- **The type rule:** a graph written for `x` may type `x` with the hierarchy classes (`def:Root`, `dh:Container`,
  `dh:Item`) only, and leaves it typed with one: `PUT` adds `dh:Item` to a non-root document that is not a container,
  a `PUT` of the root must carry the type itself, and a `PATCH` may keep the types it finds, add hierarchy classes and
  not drop the last of them.
- **Ownership:** `acl:owner` and `dct:creator` of a document are the server's: a new document gets the agent's, an
  existing one keeps its own, and a `PATCH` cannot change them.
- **Creation:** a document is created only below a parent the store has (`409`, checked under the parent's lock).
- **The answer (`Answer.lean`):** each method's checks in the order the graph store makes them: the methods a
  document allows (`405`), the URI (`308`, `400`), the write and type rules (`422`), the preconditions (`428` without
  one on an existing document, `412` on a stale one or on `If-None-Match: *`), existence (`404`), the parent and the
  children (`409`), and the rest of `PATCH`'s guards (`422`).
- **The core and its layers (`Core.lean`):** under everything above is a plain graph store: a document is there or
  not, `PUT` replaces its graph, `POST` adds to it, `DELETE` removes it. What the platform does beyond that is three
  layers, each of which leaves the core as it is. Its own triples (`managed`: ownership, containment, the `dh:Item`
  it gives a document that is not a container) are a rewrite of the request: a write of the platform is a plain write
  of the graph the platform made of it. Preconditions only refuse: a request that goes through is that plain write,
  or changes nothing. Versions are kept beside the store, which a reconcile never touches. A read (`coreGet`) gives
  the graph the store has, so what a client reads after a write is what the write left. So a client that knows the
  Graph Store Protocol knows what the platform does with every triple it does not manage.
- **Blank nodes (`Skolem.lean`):** the store holds none. Every write through a document replaces each blank node of
  the payload, in subject or object position, with a URI of its own under the document (`Skolemizer`), the same for
  the same blank node within the request and a new one for every request. The one assumption is that those nodes
  are fresh: UUIDs give that while they do not collide.
- **Forms (`Forms.lean`):** a form submission carries a graph in RDF/POST, a sequence of fields each naming a
  subject, a predicate or an object, read in order (`RDFPostReader.parse`): a subject field begins a new subject, a
  predicate field a new predicate of it, an object field completes a triple with the two before it. What the server
  does with the graph is what it does with a graph in any other syntax, so a form is a syntax for the payload and no
  second way of writing.
- **Entity tags (`ETag.lean`):** a function of the document and its graph, the same for the same set of triples
  (`toSortedNTriples` sorts them) and, the one assumption, different for different graphs: the 128 bits of
  SHA-256 `EntityTags.entityTag` keeps being collision-free on the graphs that occur. `If-Match` holds when it quotes
  the tag of the graph the store has. `ETag.lean` leaves out the negotiated variant the server folds into a tag, as
  if there were one; `Conditional.lean` has it, for reads and writes alike. Here the model takes
  one, as the replay negotiates N-Triples throughout.
- **Reading, tags and a cache (`Read.lean`, `Conditional.lean`, `Cache.lean`):** layers over the plain read of
  `Core.lean`, each leaving what is below it as it is.
  - *Representations.* A `GET` answers `404` for a document that is not there, `406` when no offered variant is
    acceptable, and otherwise the graph in the variant negotiation selected: a `200` is the plain read, rendered.
    Which variant is selected is the server's choice from the request's `Accept` headers and is taken as given.
  - *Entity tags and conditional requests.* A tag is of a representation: the graph's tag folded with the variant
    (`Response.getVariantEntityTag`), so one graph in two syntaxes has two tags. A read quoting a tag in
    `If-None-Match` is answered `304` when the selected variant still has it; a write quoting one in `If-Match` goes
    through only when it is the current tag of the variant the write's own `Accept` selects, or of any offered
    variant when it selects none (`evaluatePreconditions`, `evaluatePreconditionsUnnegotiated`). The two are one
    mechanism over one tag: a conditional read only answers `304` in place of a `200`, a guarded write only
    refuses. The one assumption beside `ETags.sound` is that the fold keeps tags apart.
  - *A cache.* Above conditional requests and beside the server: it holds a representation and its tag, asks
    quoting the tag, and serves what it holds on a `304`.
- **The SPARQL endpoint (`Query.lean`):** a dataspace's dataset is every document's graph, named by the document. The
  endpoint answers a query as if the store held only the documents the asker may read, and takes no update (`405`):
  writes go through the Graph Store Protocol. A query is taken by what it answers of a dataset; that the rewriting
  `SPARQLEndpointImpl` does achieves the restriction is its contract, taken as given here.
- **Memento (`Memento.lean`):** a document's history is the commits that touched its file, most recent first, as
  the repository client lists them (`GitRepositoryClient.listCommits`: `GitHubClient` on GitHub, `LocalGitClient` on a bare
  repository of the platform's own). The TimeGate selects the commit closest in time to `Accept-Datetime`, the
  more recent of two as close, and the most recent with none. The TimeMap lists the history, each Memento a
  `prov:wasRevisionOf` the next one down. Every write that succeeds queues a reconcile (`VersioningFilter`), a
  branch's reconciles run one at a time, and each commits the graph the store has when it runs: a version is a
  snapshot then, not one per write. A reconcile with another of the document queued behind it leaves the commit to
  that one (`reconcileSuperseded`). A reconcile can fail and leave the file as it was. The TimeGate answers `503`
  with `Retry-After` while a reconcile of the document is queued or running and `500` when the last one failed, so a
  redirect without a datetime is always to the document's graph. Its newest version is the commit the last reconcile
  made, as `GraphVersioningService` records it when the reconcile ends, not the head of `listCommits`, which GitHub
  updates seconds later (a local repository at once: the model does not depend on which). A read of the document links that same version, `rel="last memento"`, and no version in the
  states the TimeGate does not redirect in.

## Mapping to the code

| Lean | Code |
|------|------|
| `Write.post`, `Write.putExisting`, `Write.putNew`, `Write.patch`, `Write.delete` | `DocumentHierarchyGraphStoreImpl.post`, `put`, `patch`, `delete` |
| `NoForeign` | `getForeignContainment`, `checkForeignContainment` |
| `hierClass`, `HierTypes`, `TypedBy` | `HIERARCHY_CLASSES`, `getForeignTypes`, `isHierarchyTyped`, `checkDocumentTypes`, and their checks in `put` (the root) and `patch` |
| `containedIn`, `itemTyped` | the `sioc:has_parent` or `sioc:has_container`, and the `dh:Item`, that `put` asserts |
| `ownership`, `containment` | `removeOwnership`, `isOwnershipChanged`, `removeContainment`, `isContainmentChanged` |
| `hasChild` | `childQuery` (`web.xml`), `hasChild` |
| `Write.putNew`'s parent | `put`'s `409` for a parent that does not exist |
| `readB` | `get()`, and the store client's `404` for a graph it does not have |
| `postB`, `putB`, `patchB`, `deleteB`, `deleteChecked` | `DocumentHierarchyGraphStoreImpl.post`, `put`, `patch`, `delete`, in their order of checks; `delete`'s `404` is Core's `GraphStoreBase.delete` |
| `precondFails` | `evaluatePreconditions`: `428` without `If-Match` or `If-None-Match: *`, and Core's evaluation of either |
| `HSite.fixed`, `HSite.isRoot` | `allowedMethods`: no `PUT` or `DELETE` of the owner's or the secretary's WebID document, no `DELETE` of the root |
| `parentIri`, `doubleSlash`, `slashed` (`IO.lean`) | `IRIx.resolve("..")`; `put`'s redirect to a trailing slash and refusal of a double slash |
| `ETags` | `EntityTags.entityTag`, over `toSortedNTriples` (`server/util/`) |
| `Cond.resolve` | `evaluatePreconditions`' reading of `If-Match` and `If-None-Match: *` |
| `readRep` | `com.atomgraph.core.model.impl.Response` (the Core library): the selected variant's representation, `404`, `406`; `selectVariant`'s choice is `chosen` |
| `getB`, `IfNoneMatch.matches`, `tagOf`, `VariantTags.fold` | the same class: `getResponseBuilder`, `evaluatePreconditions`' `If-None-Match` on `GET`, `getVariantEntityTag` |
| `skolemize`, `PTerm.skolem` | `Skolemizer.apply`, called by `post()`, `put()` and `patch()` |
| `Reading.read`, `decodeFrom` | `com.atomgraph.core.riot.lang.RDFPostReader.parse` (the Core library) |
| `WCond.resolve`, `tagHolds` | `DocumentHierarchyGraphStoreImpl.evaluatePreconditions` with `getWriteResponse` (the variant the write's `Accept` selects) and `evaluatePreconditionsUnnegotiated` (any offered variant) |
| `dataset`, `readableDataset`, `ask` | `SPARQLEndpointImpl.getResponseBuilder`: the readable graphs of a query, `ReadableGraphsTransform`; `updateNotAllowed` |
| `Commit`, the history | `GitRepositoryClient.CommitInfo` and `listCommits` (`client/`), implemented by `GitHubClient` and `LocalGitClient`: the file's commits, most recent first |
| `selectMemento`, `closer` | `GraphVersioningService.selectMemento`: `stream().min()` over the absolute distance |
| `members`, `revisions` | `GraphVersioningService.toTimeMap`'s `prov:hadMember` and `prov:wasRevisionOf` |
| `Versioning.step` | `VersioningFilter` (`server/filter/response/`), which queues a reconcile after a write that succeeds, and `commitAsync` and `reconcile`, which run a branch's one at a time; `queued` and `failed` are `GraphVersioningService`'s `pending` and `failed` |
| `Versioning.timeGate` | `DocumentHierarchyGraphStoreImpl.get` with `?timegate` and no `Accept-Datetime`: `503` while `isCommitPending`, `500` when `isCommitFailed`, else the `302` |
| `Versioning.lastMemento` | `ResponseHeadersFilter.addLastMementoLink` (`server/filter/response/`): no link while `isCommitPending`, none when `getLatestMemento` is empty after a failed commit, else the commit `commitAsync` recorded when the reconcile ended |
| `versionFile` | `GraphVersioningService.path` |

`DocumentHierarchyGraphStoreImpl` lives in `server/model/impl/`, all of them under
`src/main/java/com/atomgraph/linkeddatahub/`. Core's `GraphStoreBase` is a dependency, outside what `tracks-code.sh`
can watch.

## Results

Proven with no `sorry`, using only the axioms `propext`, `Quot.sound` and, through case splits on presence,
`Classical.choice`:

| Theorem | Statement |
|---------|-----------|
| `Write.inv` | The containment rule, exact containment, the hierarchy and the roots hold after every write |
| `Write.typed` | After every write, every document is still typed with a hierarchy class |
| `Write.ownTypes` | A write types a document with nothing but the classes it had and hierarchy classes |
| `Write.owner_confined` | Whoever owns a document after a write owned it before, or created it with that write |
| `respond_refused` | A refused request leaves the store as it was |
| `answer_not_forbidden` | No check of the graph store answers `403`: that status is the authorization decision's |
| `answer_write` | A request that goes through is a `Write` of it from the store before to the store after, or changes nothing |
| `answer_inv` | So the graph store keeps `Inv` and `Typed`, as every `Write` does |
| `patch_untypes_described` | A PATCH that deletes only `rdf:type` statements of resources other than the document is accepted: only the document is held to being typed. The direction `answer_write` leaves out, since a refusal is never a write |
| `write_is_core` | Every write of the platform is a plain Graph Store Protocol write of its document: the platform decides which graph, the store takes it as any other |
| `post_is_core_post`, `patch_is_core_put`, `delete_is_core_delete` | A `POST` is a plain `POST` of the payload without ownership and containment, a `PATCH` a plain `PUT` of the graph after the update, a `DELETE` a plain `DELETE` |
| `put_is_core_put`, `put_keeps_unmanaged` | A `PUT` is a plain `PUT` of a graph that has, of the triples the platform does not manage, exactly the payload's |
| `post_adds_unmanaged` | After a `POST`, a triple the platform does not manage is in the document exactly when it was there or the payload has it |
| `put_then_post_keeps_both` | A document written by a `PUT` and then a `POST` holds, of the triples the platform does not manage, exactly those of the two payloads: what is sent in parts adds up to what would have been sent whole |
| `answer_is_core_or_nothing` | Whatever precondition it carries, a request that goes through is a plain write of its document, or changes nothing: preconditions only refuse |
| `skolemize_ground`, `skolem_injective` | A payload without blank nodes is stored as it was sent; skolemizing keeps a payload's shape, no two of its triples becoming one |
| `post_twice_is_once`, `blank_sent_twice_is_new` | A `POST` of what is already there adds nothing; a payload with a blank node, sent twice, is stored twice: the second request's node is not the first's |
| `decode_encode` | Every graph is spelled by some form: a form spelled out in full reads back as the graph |
| `objects_share_subject_and_predicate`, `predicates_share_subject`, `incomplete_adds_nothing` | A subject and a predicate carry over to the objects that follow; a field that completes no triple adds nothing |
| `form_put_is_put`, `form_post_is_post` | A form's submission is the write of the graph it spells: answered the same and leaving the same store as sending the graph |
| `get_after_put`, `get_after_post`, `get_after_delete`, `get_elsewhere` | On the plain store a read gives what the last write of the document left: what was put, what was there with what was added, nothing after a delete; and a write of another document changes no read |
| `get_after_platform_put`, `get_after_platform_delete` | Through the platform a read after a `PUT` gives the payload back for what the platform does not manage, and a read after a `DELETE` finds nothing |
| `read_is_the_store`, `read_missing` | A `GET` that goes through changes nothing and reads the graph the store has; one of a document the store does not have is answered `404` |
| `no_lost_update` | A write guarded by `If-Match` with the tag of the graph a client read changes the store only if the document still holds that graph |
| `concurrent_write_changes_nothing` | Once another write has changed the graph a client read, the client's write quoting its tag changes nothing |
| `no_lost_update_of_variant`, `read_then_guarded_write` | The same of the tag a read sends: a write quoting the tag a `GET` gave changes the store only if the document still holds the graph that was read, whichever variant the tag was of and whichever the write negotiates |
| `read_tag_holds_same_variant`, `read_tag_holds_unnegotiated`, `read_tag_fails_other_variant` | While the document is as it was read, the tag a read gave lets a write through when the write negotiates the same variant, or none; a write that negotiates another variant is refused though nothing has changed, so a client sends a write the `Accept` it read with |
| `get_ok`, `conditional_get_is_plain` | A `200` carries the document's graph in the selected variant with that variant's tag; a conditional read differs from a plain one only in answering `304` |
| `not_modified_means_same` | A `304` means the representation the client holds is the one it would be sent now: the graph is the one that was read and so is the variant, so a `304` never crosses from one syntax or language to another |
| `read_is_core_get` | A `200` is the plain read, rendered: negotiation chooses how the graph is sent, never what |
| `cache_is_transparent`, `cache_stays_fromServer` | A cache that revalidates serves what the server would, whatever it holds and however the store has changed, and goes on doing so read after read. The cache is beside the server: it sends reads only, and a read changes nothing |
| `variant_tags_differ`, `faithful_variants_agree` | Two variants of one graph never share a tag; two reads in variants that lose nothing are of the same graph |
| `dataset_put`, `dataset_post`, `dataset_delete` | What the dataset holds after each plain write: the payload in the document and the rest as it was; what it had and the payload; the rest as it was |
| `get_is_a_query` | A read of a document is the query for its graph |
| `ask_reads_only_readable`, `ask_frame` | A query is answered from the documents its asker may read and no others: stores that agree on those give the same answer, and a write of any other document changes none |
| `ask_monotone_post`, `ask_sees_put` | A query that only gains answers loses none to a `POST`; a query sees a `PUT` at once |
| `select_mem`, `select_none_iff` | The TimeGate's Memento is one of the document's; there is one exactly when the history is not empty |
| `select_latest` | With no datetime, the most recent |
| `select_closest` | No commit is closer to the datetime, and every more recent one is further from it |
| `mem_revisions` | Each Memento is a revision of the one before it in the history, and of nothing else |
| `versioning_leaves_the_store` | A write sets the document's graph whatever is queued, recorded or failed, and a reconcile does not touch it: with versioning or without, the store holds the same |
| `recorded_stays`, `recorded_mem_stays` | A version, once recorded, stays: whatever events follow, the versions recorded so far are the first of those recorded in the end, in the same order |
| `drained_is_current` | Whatever writes and reconciles follow, whenever none is queued and the last one succeeded the newest version is the document's graph |
| `timeGate_current` | A TimeGate that redirects a document written since versioning began redirects to its graph, never to an older version |
| `lastMemento_current` | A read of a document written since versioning began that links a latest version links its graph, never an older version |
| `lastMemento_timeGate` | A read links a latest version exactly when the TimeGate redirects, and to the same version |
| `versionFile_root_collides`, `versionFile_inj` | The root document and a top-level document named `root` share a version file; no two other documents do |

The invariants are hypotheses the ACL model's theorems take; it proves them of its authorized writes through these.

## Replaying the model

`ldh-http` runs the answer on N-Quads dumps of the stores:

```bash
lake build
.lake/build/bin/ldh-http --dataset end-user.nq --dataset admin.nq --request request.tsv --payload payload.nt
```

A request is `AGENT<TAB>METHOD<TAB>DOCUMENT<TAB>PRECONDITION`, with the precondition `none`, `current` or `stale`
(`If-Match` with the current entity tag or another) or `absent` (`If-None-Match: *`); the body of a `POST` or `PUT`
is `--payload`, and a `PATCH` is `DELETE { --delete } INSERT { --insert } WHERE {}`. The answer is the status, then
the document's graph after the request. It is what the graph store does with a request it is asked to answer; the
server's own answer puts the authorization decision first, which is `ldh-acl --request` in the ACL model, and what
`tests/http/formal/acl-conformance.sh` replays. That replay sends the current entity tag, a stale one, none and
`If-None-Match: *`, and states which it sent: the model's tags are abstract, so the replay resolves them, which it
can, having read the tag it quotes.

The TimeGate is replayed twice:

```bash
.lake/build/bin/ldh-http --select history.tsv --datetime 1761523200   # SHA<TAB>SECONDS per commit, most recent first
.lake/build/bin/ldh-http --select-cases
```

- `--select-cases` prints 500 generated histories and datetimes, many with two commits as close, and the model's
  choice for each. They are `GraphVersioningServiceTest`'s `memento-cases.tsv`: the test checks the Java's choice
  on every case, and the `Formal` workflow regenerates the file and fails when it is not the model's.
- `tests/http/versioning/memento-conformance.sh` writes a document four times on a versioned dataspace, reads its
  history from the repository (a local bare one in CI, GitHub in the workflow's GitHub leg), and checks the server's TimeMap against it and its TimeGate against `--select`: with no
  datetime, at each commit, midway between two, and outside the history. It runs where the versioning suite does, on
  a dataspace with a test repository.

## Not modelled

- **Concurrency:** writes are sequential. Under the locks, a `PUT` holds its parent's lock as well as its own and
  re-checks that the parent exists, and a `DELETE` checks for children; the model does not prove that
  serialisation.
- **Other server work:** constraint validation, parsing, dates, imports and uploads. Of forms: the namespace
  shorthands, a literal's datatype and language, and the skipping of an empty literal. Of reading:
  `If-Modified-Since` and `If-Match` on a `GET`, weak tags, the per-agent and per-language folding of a rendered
  page's tag, and `Cache-Control`, so how long a cache may serve without revalidating. Of the endpoint: a query's
  text and evaluation, `SERVICE` (`formal/federation`), and the tag and caching of a result. Neither `Read.lean` nor
  `Query.lean` is replayed against the server yet, nor are `Skolem.lean` and `Forms.lean`.
  Uploads have a model of their own, `formal/uploads`, built on this one:
  staging, committing and recording a write's files (`stageFiles`, `commitFiles`) run beside its graph write, and
  change nothing this model's answer says. A write refused for its body, such as one with a malformed IRI or a
  missing title answered with `422`, changes nothing, and the model has no write for it. Nor are the bodies of
  refusals: the model answers a refusal by its status, and a check that throws `ClientErrorException` rather than
  `WebApplicationException`, so that its message is described in the body, answers the same status. The answer takes the
  payload as ground triples free of `dct:created` and `dct:modified`, and the replay sends only such payloads, valid
  against the ontology's constraints, with a single-operation `PATCH`.
- **Class statistics:** after a `POST`, `PUT`, `PATCH` or `DELETE` has written, `updateClassStatistics` applies the
  change in instances per class between the document's graph before and after to the store's statistics file, which
  is kept outside the store. The store's graphs are documents only, as the model has them, and a failed update is
  logged without changing the answer, so the model's answers and graphs stand. The counts are tested on their own
  (`ClassStatisticsTest`, `tests/http/void/`).
- **A `PATCH` of several operations:** `patch()` runs the request's operations in order, in one execution, and
  makes its checks once, on the graph before and the graph after, as for one operation. The model's `PATCH` is that
  pair (`Write.patch` takes the graph after; `HReq.patch` its ground `DELETE`/`INSERT`), and any graph after is one
  ground `DELETE`/`INSERT` of the graph before (delete what it lost, insert what it gained), so the theorems hold for
  a request of several operations as they stand. The replay sends single-operation requests; the chained requests
  are covered by `tests/http/document-hierarchy/PATCH-chained*.sh`.
- **The entity tag's value:** the replay cannot compute the server's tags (Jena's N-Triples, SHA-256, the variant
  folding), so it states whether the tag it quotes is current.
- **Versioning's failures and limits:** why a reconcile fails (the model has that it can, and what the TimeGate then
  answers), a write whose response fails after the store has changed (no reconcile is queued for it), and a history longer than `listCommits` pages through. The history's order
  is the repository's: GitHub's listing, or `git log -- <path>` on a local repository, which are the same order. How often a request is asked again before a reconcile counts as failed (`GitHubClient.invoke`: a rate limit, and a
  `5xx` response, each a bounded number of times; a spent quota whose reset is more than a few seconds off, not at all)
  is within "why a reconcile fails": the model has only that it can. A read of the history that fails leaves the
  Memento link out of a document's response, which the model does not describe either.
- **The store's failures:** the model's store always answers. When it answers with an error instead, the child lookup
  (`childQuery`), like the platform's other reads, answers `502`, or `504` on a read timeout, and the request changes
  nothing. A write of the graph the store answers with an error fails with `502` as well, as if refused: the store
  did not take the write, and a multipart write takes back the files it committed. When the answer is lost, or a proxy
  gives one in the store's place, the write fails too, but the store may have taken it, so the files stay. The reads a write makes of the
  document under its lock go to the store past the backend proxy (`ServiceContext.getUncachedGraphStoreClient`), so
  the graph the model's `Write` starts from is the store's, not a cached copy.
- **Which dataspaces are versioned:** the model takes a document's dataspace as versioned or not. Which ones are, and
  with which repository, `GraphVersioningService` reads from the dataspace descriptions as they are when asked
  (`lds:versioningRepository`), building a repository again only when its description changes.
- **How a commit is written to the host:** the model has a write schedule a commit and the commit end, made or
  failed. How `GraphVersioningService` and `GitHubClient.putFile` write it is not described: the blob SHA of the
  graph's last commit is kept and sent with the next one, so the host is not asked for it; a write the host refuses
  with 409 or 422 (a SHA that is not the file's, or none for a file that exists) is sent again with the SHA read
  from the host, a bounded number of times; and a commit that fails says what the host answered. The file of a
  document a write created (`201`) is committed without a SHA and without asking the host for one, and is sent again
  in the same way if the host holds a file after all. A reconcile that finds the file holding the graph already (the
  git blob SHA of what it would commit is the one kept) makes no commit: it is the model's `reconcile` of a graph that
  is the newest version already, which leaves the newest version what it was. The SHA kept and the file known to be
  absent are hints of `GitRepositoryClient` that `LocalGitClient` does without: it reads its own tree, so it writes the
  same file with or without them, and its blob SHA is git's as GitHub's is. None of it changes
  when a commit is pending, made or failed, which is all the model takes from it.
- **What is kept of a version:** a version's graph and datetime are a function of its commit, so the model's Memento
  is the same however it is read. `GraphVersioningService` keeps the datetime and the file content of the versions
  it has read or committed, by document and full commit SHA, and `DocumentHierarchyGraphStoreImpl.get` answers
  `304` to a conditional request for a version whose datetime is kept without reading its file: the tag compared is
  derived from the SHA requested, as it is when the file is read. The `304` then carries no `Last-Modified`.
- **Mounts:** a `PUT` that would create a document under a mount point (`lds:Mount`) is refused with `409` before
  anything is written, as a `PUT` whose container is gone is. A request for a mounted URI never reaches the graph
  store: it is forwarded to the mount's target, which this model does not describe.
