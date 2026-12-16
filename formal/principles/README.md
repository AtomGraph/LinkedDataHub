# LinkedDataHub against *First Principles of the Web*, in Lean

*First Principles of the Web* derives what state on the web must be and how it is read and written, and its Appendix B
is mechanized in Lean (`proofs/` of [its repository](https://github.com/AtomGraph/First-Principles-of-the-Web)).
`formal/http` models what LinkedDataHub's graph store does. This is the joint between the two: LinkedDataHub's model,
as it is, shown to meet the book's definitions, with the book's theorems then applied to it.

Nothing in `formal/http` is changed for this, and nothing there depends on the book: this project requires both and
is required by neither. The two are written differently on purpose, the book's as a derivation that assumes as
little as it can, LinkedDataHub's as a transcription of the code that is replayed against a server. What is here is
only the statement that the second is an instance of the first.

## Building

```bash
cd formal/principles
lake build
```

Lean `v4.15.0` (pinned in `lean-toolchain`), no Mathlib. It requires `formal/http` by path and the book's proofs at
the commit `lake-manifest.json` pins; `lake build` fetches the book. No `sorry`. The `Formal` workflow builds it.

## Files

| File | Book | Contents |
|------|------|----------|
| `LdhPrinciples/State.lean` | B-2a to B-2c, Prop. 7.1, Prop. 7.5 | The store's datasets are a state model; a write is a delta; writes of different documents commute |
| `LdhPrinciples/Anonymity.lean` | Prop. 9.1 | What the store holds is ground, and what skolemizing costs |
| `LdhPrinciples/Forms.lean` | Prop. 7.2 | A form submission is a delta |
| `LdhPrinciples/Generic.lean` | B.8 | A package's stylesheet over the platform's is generic relative to what the package declares |

## Results

| Theorem | Statement | From the book |
|---------|-----------|---------------|
| `datasets` | A dataspace's datasets merge by union, which is total, order-free and idempotent | `StateModel` |
| `post_is_merge`, `posts_in_either_order` | A `POST` is that merge, so two parties' additions compose in either order | the merge laws |
| `write_is_a_delta`, `delta_in_region` | Every plain write is a delta decided by the request alone and confined to its document | `applyDelta` |
| `writes_of_different_documents_commute` | Writes of different documents commute | `writes_commute` (Prop. 7.5): documents are disjoint regions |
| `platform_write_is_a_delta` | So is every write of the platform a delta confined to its document | with `LdhHttp.write_is_core` |
| `stored_is_ground`, `stored_merge_is_union`, `stored_idem` | What the store holds has nothing anonymous in it, so stored graphs merge by union exactly and a graph merged with itself is itself | `ground_merge_is_union`, `ground_idem` |
| `anonymous_twice_is_not_once` | A payload that names something it does not identify is not the same sent twice | `blank_idem_fails`; the store's side is `LdhHttp.blank_sent_twice_is_new` |
| `form_post_is_a_delta`, `form_put_is_a_delta` | A submitted form is a delta: it adds the graph its fields spell, and replaces the document's triples when it is a `PUT` | Prop. 7.2 |
| `layered_generic_rel` | The platform's stylesheet with a package's over it is generic relative to the names the package declares | `GenericRel` |
| `undeclared_names_are_not_special` | A package cannot change how a term it did not declare is rendered | `treats_no_name_outside_W_specially`, the free theorem |

## What is taken as given

- **Of a package** (`Generic.lean`): that which facts it claims is decided by declared names alone, and that its
  rules treat no other name specially. Precedence, which keeps a package's rules to the open modes, is the
  platform's; that a rule matches by a term the package's ontology declares is a check on the package, where one is
  made. The theorem says what follows when both hold.
- **Of the stylesheets**: they are taken as functions of the facts they are given. Their text is not modelled here;
  `formal/xslt` models what they put into a page from data someone else controls.

## What is not joined

- The book's query algebra and its correspondence with SPARQL (Prop. 8.1) and the endpoint of `LdhHttp/Query.lean`,
  which takes a query by what it answers.
- The book's window of a request (B.5) and what a read or a cache depends on.
- The book's canonical form (Prop. 6.1) and the representations of `LdhHttp/Read.lean`.
- Arity, uniqueness and the independence of the conditions, which are about why the model is this one, and say
  nothing a platform that takes triples as given has to meet.
