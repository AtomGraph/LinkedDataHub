/-
Representations: the first layer over the plain read of `Core.lean` (`coreGet`, the graph the store has).

A read answers with a representation of the document's graph in the variant negotiation selected (a media type, with
its language and encoding), or `406` when no offered variant is acceptable, `404` when the document is not there.
The layer changes nothing of what is read: a `200` is the plain read's graph, rendered (`read_is_core_get`).

Which variant is selected is left to the server (`selectVariant`): the model takes the choice, `chosen`, as given.
It depends on the request's `Accept` headers alone, which is what `Vary` says.

Entity tags and the conditional requests that quote them are the next layer (`Conditional.lean`); a cache is a layer
above that (`Cache.lean`).
-/
import LdhHttp.Core

namespace LdhHttp

/-- The representations a read can send: a variant of a graph, as the bytes that are sent. A representation is of
the graph, a set of triples, whatever their order or repetition. -/
structure Variants (V Rep : Type) where
  render : V → List Triple → Rep
  set : ∀ v ts ts', (∀ t, t ∈ ts ↔ t ∈ ts') → render v ts = render v ts'

/-- A variant that loses nothing: its representation says which graph it is of. The RDF syntaxes are such. -/
def Variants.Faithful {V Rep : Type} (R : Variants V Rep) (v : V) : Prop :=
  ∀ ts ts', R.render v ts = R.render v ts' → ∀ t, t ∈ ts ↔ t ∈ ts'

/-- What a read is answered with, before anything is said of tags. -/
inductive Sent (V Rep : Type) where
  /-- `200`: the document in the variant `v`. -/
  | ok (v : V) (rep : Rep)
  /-- `406`: no offered variant is acceptable. -/
  | notAcceptable
  /-- `404`. -/
  | notFound

/-- A read of the document `x`. `chosen` is the variant negotiation selected, `none` when no offered one is
acceptable. -/
def readRep {V Rep : Type} (R : Variants V Rep) (fs : FinStore) (x : Node) (chosen : Option V) : Sent V Rep :=
  if hasDoc fs x = true then
    match chosen with
    | none => .notAcceptable
    | some v => .ok v (R.render v (graphOf fs x))
  else .notFound

section
variable {V Rep : Type} (R : Variants V Rep)

/-- A `200` is of a document that is there, in the selected variant, and carries its graph. -/
theorem readRep_ok {fs : FinStore} {x : Node} {chosen : Option V} {v : V} {rep : Rep}
    (h : readRep R fs x chosen = .ok v rep) :
    hasDoc fs x = true ∧ chosen = some v ∧ rep = R.render v (graphOf fs x) := by
  unfold readRep at h
  split at h
  · rename_i hx
    cases chosen with
    | none => cases h
    | some v' => cases h; exact ⟨hx, rfl, rfl⟩
  · cases h

/-- A read of a document that is there, in the variant `v`. -/
theorem readRep_some {fs : FinStore} {x : Node} {v : V} (hx : hasDoc fs x = true) :
    readRep R fs x (some v) = .ok v (R.render v (graphOf fs x)) := by
  simp [readRep, hx]

/-- **A `200` is the plain read, rendered.** The graph a representation is of is the one the store has for the
document (`coreGet`): negotiation chooses how it is sent, never what. -/
theorem read_is_core_get {fs : FinStore} {x : Node} {chosen : Option V} {v : V} {rep : Rep}
    (h : readRep R fs x chosen = .ok v rep) :
    coreGet fs.toStore x = some (fun t => t ∈ graphOf fs x) ∧ rep = R.render v (graphOf fs x) := by
  obtain ⟨hx, _, hr⟩ := readRep_ok R h
  exact ⟨toStore_hasDoc hx, hr⟩

/-- Two reads of one store in variants that lose nothing are of the same graph. -/
theorem faithful_variants_agree {fs : FinStore} {x : Node} {chosen : Option V} {v : V} {rep : Rep} {ts : List Triple}
    (hf : R.Faithful v) (h : readRep R fs x chosen = .ok v rep) (hrep : rep = R.render v ts) :
    ∀ t, t ∈ graphOf fs x ↔ t ∈ ts := by
  obtain ⟨_, _, hr⟩ := readRep_ok R h
  exact hf _ _ (hr ▸ hrep)

end

end LdhHttp
