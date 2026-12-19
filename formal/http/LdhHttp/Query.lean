/-
The SPARQL endpoint: a query asked of the dataspace as a whole.

A dataspace's dataset is every document's graph, named by the document. The endpoint answers a query as if the store
held only the documents the asker may read (`SPARQLEndpointImpl`: the query is rewritten to check each graph it
reads), and it answers queries only: an update is refused with `405`, since writes go through the Graph Store
Protocol. A query is taken by what it answers of a dataset; its text and its evaluation are the SPARQL engine's.

The model takes the endpoint's contract as given: the answer is the query's over the readable documents. That the
rewriting achieves it is not proven here.

The claims: what the dataset holds after each plain write; a read of a document is the query for its graph; a query
is answered from the documents its asker may read and no others, so a write of any other document changes no answer;
and a query that only gains answers from more data loses none to a `POST`.
-/
import LdhHttp.Core

namespace LdhHttp

/-- A dataset: triples, each in the document it is in. -/
abbrev Quads := Node × Triple → Prop

/-- What a store holds, as one dataset: every document's graph, named by the document. -/
def dataset (st : Store) : Quads := fun q => ∃ g, st q.1 = some g ∧ g q.2

/-- The dataset as an asker sees it: the documents they may read. -/
def readableDataset (st : Store) (readable : Node → Prop) : Quads := fun q => readable q.1 ∧ dataset st q

/-- A query, by what it answers of a dataset. -/
abbrev SQuery (A : Type) := Quads → A → Prop

/-- The endpoint's answer to a query, for an asker who may read `readable`. Asking changes nothing: the endpoint
takes no update. -/
def ask {A : Type} (st : Store) (readable : Node → Prop) (q : SQuery A) : A → Prop := q (readableDataset st readable)

/-- A query that only gains answers from more data: patterns, joins, unions, projections. -/
def SQuery.Monotone {A : Type} (q : SQuery A) : Prop := ∀ X Y : Quads, (∀ p, X p → Y p) → ∀ a, q X a → q Y a

/-! ## The dataset after a write -/

/-- After a `POST`, the dataset has what it had and the payload, in the document. -/
theorem dataset_post (st : Store) (x : Node) (g : Graph) :
    dataset (core st (.post x g)) = fun q => dataset st q ∨ (q.1 = x ∧ g q.2) := by
  funext ⟨y, t⟩; apply propext
  by_cases hy : y = x
  · subst hy
    have e : core st (.post y g) y = (CoreReq.post y g).result (st y) := core_at st (.post y g)
    cases h : st y with
    | none =>
      rw [h] at e
      constructor
      · rintro ⟨g', hg', ht⟩
        have : g' = g := by
          have hh : some g' = some g := hg'.symm.trans e
          exact Option.some.inj hh
        exact Or.inr ⟨rfl, this ▸ ht⟩
      · rintro (⟨g', hg', _⟩ | ⟨_, ht⟩)
        · have hh : (none : Option Graph) = some g' := h.symm.trans hg'
          cases hh
        · exact ⟨g, e, ht⟩
    | some cur =>
      rw [h] at e
      constructor
      · rintro ⟨g', hg', ht⟩
        have hh : some g' = some fun t => cur t ∨ g t := hg'.symm.trans e
        have : g' = fun t => cur t ∨ g t := Option.some.inj hh
        rw [this] at ht
        rcases ht with ht | ht
        · exact Or.inl ⟨cur, h, ht⟩
        · exact Or.inr ⟨rfl, ht⟩
      · rintro (⟨g', hg', ht⟩ | ⟨_, ht⟩)
        · have hh : some cur = some g' := h.symm.trans hg'
          have : cur = g' := Option.some.inj hh
          exact ⟨_, e, Or.inl (this ▸ ht)⟩
        · exact ⟨_, e, Or.inr ht⟩
  · have e : core st (.post x g) y = st y := core_frame st _ hy
    constructor
    · rintro ⟨g', hg', ht⟩; exact Or.inl ⟨g', e ▸ hg', ht⟩
    · rintro (⟨g', hg', ht⟩ | ⟨hd, _⟩)
      · exact ⟨g', e.trans hg', ht⟩
      · exact absurd hd hy

/-- After a `PUT`, the dataset has the payload in the document, and what it had in every other. -/
theorem dataset_put (st : Store) (x : Node) (g : Graph) :
    dataset (core st (.put x g)) = fun q => (dataset st q ∧ q.1 ≠ x) ∨ (q.1 = x ∧ g q.2) := by
  funext ⟨y, t⟩; apply propext
  by_cases hy : y = x
  · subst hy
    have e : core st (.put y g) y = some g := core_at st (.put y g)
    constructor
    · rintro ⟨g', hg', ht⟩
      have hh : some g' = some g := hg'.symm.trans e
      exact Or.inr ⟨rfl, Option.some.inj hh ▸ ht⟩
    · rintro (⟨_, hn⟩ | ⟨_, ht⟩)
      · exact absurd rfl hn
      · exact ⟨g, e, ht⟩
  · have e : core st (.put x g) y = st y := core_frame st _ hy
    constructor
    · rintro ⟨g', hg', ht⟩; exact Or.inl ⟨⟨g', e ▸ hg', ht⟩, hy⟩
    · rintro (⟨⟨g', hg', ht⟩, _⟩ | ⟨hd, _⟩)
      · exact ⟨g', e.trans hg', ht⟩
      · exact absurd hd hy

/-- After a `DELETE`, the dataset has what it had in every other document. -/
theorem dataset_delete (st : Store) (x : Node) :
    dataset (core st (.delete x)) = fun q => dataset st q ∧ q.1 ≠ x := by
  funext ⟨y, t⟩; apply propext
  by_cases hy : y = x
  · subst hy
    have e : core st (.delete y) y = none := core_at st (.delete y)
    constructor
    · rintro ⟨g', hg', _⟩
      have hh : (none : Option Graph) = some g' := e.symm.trans hg'
      cases hh
    · rintro ⟨_, hn⟩; exact absurd rfl hn
  · have e : core st (.delete x) y = st y := core_frame st _ hy
    constructor
    · rintro ⟨g', hg', ht⟩; exact ⟨⟨g', e ▸ hg', ht⟩, hy⟩
    · rintro ⟨⟨g', hg', ht⟩, _⟩; exact ⟨g', e.trans hg', ht⟩

/-! ## Reads and queries -/

/-- **A read of a document is the query for its graph**: what a `GET` gives is what the dataset holds in the
document. -/
theorem get_is_a_query {st : Store} {x : Node} {g : Graph} (h : coreGet st x = some g) (t : Triple) :
    dataset st (x, t) ↔ g t := by
  have e : st x = some g := h
  constructor
  · rintro ⟨g', hg', ht⟩
    have hh : some g = some g' := e.symm.trans hg'
    exact Option.some.inj hh ▸ ht
  · intro ht; exact ⟨g, e, ht⟩

/-- **A query is answered from the documents its asker may read, and no others.** Two stores that hold the same in
those documents give the same answer, whatever else either holds. -/
theorem ask_reads_only_readable {A : Type} (st st' : Store) (readable : Node → Prop) (q : SQuery A)
    (h : ∀ x, readable x → st x = st' x) : ask st readable q = ask st' readable q := by
  have e : readableDataset st readable = readableDataset st' readable := by
    funext ⟨y, t⟩; apply propext
    constructor
    · rintro ⟨hr, g, hg, ht⟩; exact ⟨hr, g, (h y hr) ▸ hg, ht⟩
    · rintro ⟨hr, g, hg, ht⟩; exact ⟨hr, g, (h y hr).trans hg, ht⟩
  unfold ask; rw [e]

/-- **A write of a document the asker may not read changes no answer of theirs.** -/
theorem ask_frame {A : Type} (st : Store) (r : CoreReq) (readable : Node → Prop) (q : SQuery A)
    (h : ¬ readable r.target) : ask (core st r) readable q = ask st readable q :=
  ask_reads_only_readable _ _ readable q fun _ hx =>
    core_frame st r (fun e => h (e ▸ hx))

/-- **A query that only gains answers loses none to a `POST`.** -/
theorem ask_monotone_post {A : Type} (st : Store) (x : Node) (g : Graph) (readable : Node → Prop) (q : SQuery A)
    (hq : q.Monotone) (a : A) (h : ask st readable q a) : ask (core st (.post x g)) readable q a := by
  refine hq _ _ ?_ a h
  rintro p ⟨hr, hd⟩
  exact ⟨hr, by rw [dataset_post]; exact Or.inl hd⟩

/-- **A query sees a write at once**: after a `PUT` of a document the asker may read, the dataset they see has
exactly the payload in it. -/
theorem ask_sees_put (st : Store) (x : Node) (g : Graph) (readable : Node → Prop) (hr : readable x) (t : Triple) :
    readableDataset (core st (.put x g)) readable (x, t) ↔ g t := by
  constructor
  · rintro ⟨_, hd⟩
    rw [dataset_put] at hd
    rcases hd with ⟨_, hn⟩ | ⟨_, ht⟩
    · exact absurd rfl hn
    · exact ht
  · intro ht
    exact ⟨hr, by rw [dataset_put]; exact Or.inr ⟨rfl, ht⟩⟩

end LdhHttp
