/-
Reading a document over HTTP, as two layers over the plain read of `Core.lean` (`coreGet`, the graph the store has).

* **Representations.** A read answers with a representation of the document's graph in the variant negotiation
  selected (a media type, with its language and encoding), or `406` when no offered variant is acceptable, `404` when
  the document is not there. The layer changes nothing of what is read: a `200` is the plain read's graph, rendered
  (`get_is_core_get`).
* **The conditional read.** The entity tag a read sends is the graph's tag with the variant folded in
  (`Response.getVariantEntityTag`), so the same graph in two syntaxes has two tags. A read that quotes a tag in
  `If-None-Match` is answered `304` when the selected variant still has that tag (`Response.evaluatePreconditions`,
  RFC 9110 section 13.1.2). The layer only ever answers `304` in place of a `200` (`conditional_get_is_plain`), as a
  write's precondition only refuses.

A cache is a third layer, beside the server (`Cache.lean`).

Which variant is selected is left to the server (`selectVariant`): the model takes the choice, `chosen`, as given.
It depends on the request's `Accept` headers alone, which is what `Vary` says.

The one assumption beside `ETags.sound`: the fold keeps tags apart (`VariantTags.sound`), as the sum of the two hashes
does while they do not collide.

The claims: a `200` carries the plain read's graph in the selected variant; a conditional read differs from a plain
one only in answering `304`; a `304` means the representation the client holds is the one it would be sent now, graph
and variant both; and two variants of one graph never share a tag.

Not modelled: `If-Modified-Since` and `If-Match` on a read, weak tags, and the per-agent and per-language folding of
rendered pages.
-/
import LdhHttp.Core
import LdhHttp.ETag

namespace LdhHttp

/-- The representations a read can send: a variant of a graph, as the bytes that are sent. A representation is of
the graph, a set of triples, whatever their order or repetition. -/
structure Variants (V Rep : Type) where
  render : V → List Triple → Rep
  set : ∀ v ts ts', (∀ t, t ∈ ts ↔ t ∈ ts') → render v ts = render v ts'

/-- A variant that loses nothing: its representation says which graph it is of. The RDF syntaxes are such. -/
def Variants.Faithful {V Rep : Type} (R : Variants V Rep) (v : V) : Prop :=
  ∀ ts ts', R.render v ts = R.render v ts' → ∀ t, t ∈ ts ↔ t ∈ ts'

/-- The tag of a variant of a graph: the graph's tag with the variant folded in. -/
structure VariantTags (Tag V VTag : Type) where
  fold : Tag → V → VTag
  /-- Collision-freeness: one tag, one graph tag and one variant. -/
  sound : ∀ t t' v v', fold t v = fold t' v' → t = t' ∧ v = v'

/-- `If-None-Match` on a read. -/
inductive IfNoneMatch (VTag : Type) where
  /-- No `If-None-Match`. -/
  | none
  /-- `If-None-Match: *`. -/
  | any
  /-- `If-None-Match` with entity tags. -/
  | tags (ts : List VTag)

def IfNoneMatch.matches {VTag : Type} [DecidableEq VTag] : IfNoneMatch VTag → VTag → Bool
  | .none, _ => false
  | .any, _ => true
  | .tags ts, t => decide (t ∈ ts)

/-- What a read is answered with. -/
inductive ReadAnswer (Rep VTag : Type) where
  /-- `200` with a representation and its tag. -/
  | ok (rep : Rep) (tag : VTag)
  /-- `304` with the tag of the selected variant. -/
  | notModified (tag : VTag)
  /-- `406`: no offered variant is acceptable. -/
  | notAcceptable
  /-- `404`. -/
  | notFound
  deriving DecidableEq

/-- A `GET` of the document `x`. `chosen` is the variant negotiation selected, `none` when no offered one is
acceptable. -/
def getB {Tag V Rep VTag : Type} [DecidableEq VTag] (E : ETags Tag) (R : Variants V Rep) (F : VariantTags Tag V VTag)
    (fs : FinStore) (x : Node) (chosen : Option V) (inm : IfNoneMatch VTag) : ReadAnswer Rep VTag :=
  if hasDoc fs x = true then
    match chosen with
    | Option.none => .notAcceptable
    | some v =>
      if inm.matches (F.fold (E.tag x (graphOf fs x)) v) = true then .notModified (F.fold (E.tag x (graphOf fs x)) v)
      else .ok (R.render v (graphOf fs x)) (F.fold (E.tag x (graphOf fs x)) v)
  else .notFound

section
variable {Tag V Rep VTag : Type} [DecidableEq VTag] (E : ETags Tag) (R : Variants V Rep) (F : VariantTags Tag V VTag)

/-- **A `200` carries the document's graph in the selected variant, with that variant's tag.** -/
theorem get_ok {fs : FinStore} {x : Node} {chosen : Option V} {inm : IfNoneMatch VTag} {rep : Rep} {tag : VTag}
    (h : getB E R F fs x chosen inm = .ok rep tag) :
    hasDoc fs x = true ∧ ∃ v, chosen = some v ∧ rep = R.render v (graphOf fs x) ∧
      tag = F.fold (E.tag x (graphOf fs x)) v ∧ inm.matches tag = false := by
  unfold getB at h
  split at h
  · rename_i hx
    cases chosen with
    | none => cases h
    | some v =>
      simp only at h
      split at h
      · cases h
      · rename_i hm
        cases h
        exact ⟨hx, v, rfl, rfl, rfl, by simpa using hm⟩
  · cases h

/-- **A `200` is the plain read, rendered.** The graph a representation is of is the one the store has for the
document (`coreGet`): negotiation chooses how it is sent, never what. -/
theorem get_is_core_get {fs : FinStore} {x : Node} {chosen : Option V} {inm : IfNoneMatch VTag} {rep : Rep} {tag : VTag}
    (h : getB E R F fs x chosen inm = .ok rep tag) :
    coreGet fs.toStore x = some (fun t => t ∈ graphOf fs x) ∧ ∃ v, chosen = some v ∧ rep = R.render v (graphOf fs x) := by
  obtain ⟨hx, v, hv, hr, _⟩ := get_ok E R F h
  exact ⟨toStore_hasDoc hx, v, hv, hr⟩

/-- A `304` is of a document that is there, in the selected variant, whose tag the request quoted. -/
theorem get_not_modified {fs : FinStore} {x : Node} {chosen : Option V} {inm : IfNoneMatch VTag} {tag : VTag}
    (h : getB E R F fs x chosen inm = (.notModified tag : ReadAnswer Rep VTag)) :
    hasDoc fs x = true ∧ ∃ v, chosen = some v ∧ tag = F.fold (E.tag x (graphOf fs x)) v ∧ inm.matches tag = true := by
  unfold getB at h
  split at h
  · rename_i hx
    cases chosen with
    | none => cases h
    | some v =>
      simp only at h
      split at h
      · rename_i hm
        cases h
        exact ⟨hx, v, rfl, rfl, hm⟩
      · cases h
  · cases h

/-- A plain read of a document that is there, in the variant `v`. -/
theorem get_plain {fs : FinStore} {x : Node} {v : V} (hx : hasDoc fs x = true) :
    getB E R F fs x (some v) .none = .ok (R.render v (graphOf fs x)) (F.fold (E.tag x (graphOf fs x)) v) := by
  simp [getB, hx, IfNoneMatch.matches]

/-- **A conditional read differs from a plain one only in answering `304`**: when it sends a representation, it is
the one a plain read sends. -/
theorem conditional_get_is_plain {fs : FinStore} {x : Node} {chosen : Option V} {inm : IfNoneMatch VTag} {rep : Rep}
    {tag : VTag} (h : getB E R F fs x chosen inm = .ok rep tag) : getB E R F fs x chosen .none = .ok rep tag := by
  obtain ⟨hx, v, rfl, rfl, rfl, _⟩ := get_ok E R F h
  exact get_plain E R F hx

/-- **A `304` means the representation the client holds is the one it would be sent now.** A client read `rep₀` with
the tag `t₀`, from the store as it was then and whatever it accepted then. It asks again quoting `t₀` and is answered
`304`: a plain read now would send `rep₀` with `t₀`. The graph is the one that was read, and so is the variant: a tag
is of a variant, so a `304` never crosses from one syntax or language to another. -/
theorem not_modified_means_same {fs₀ fs : FinStore} {x : Node} {chosen₀ chosen : Option V} {rep₀ : Rep} {t₀ t : VTag}
    (h₀ : getB E R F fs₀ x chosen₀ .none = .ok rep₀ t₀)
    (h : getB E R F fs x chosen (.tags [t₀]) = (.notModified t : ReadAnswer Rep VTag)) :
    getB E R F fs x chosen .none = .ok rep₀ t₀ := by
  obtain ⟨_, v₀, rfl, rfl, rfl, _⟩ := get_ok E R F h₀
  obtain ⟨hx, v, rfl, rfl, hm⟩ := get_not_modified E R F h
  have hmem : F.fold (E.tag x (graphOf fs x)) v = F.fold (E.tag x (graphOf fs₀ x)) v₀ := by
    simpa [IfNoneMatch.matches] using hm
  obtain ⟨htag, rfl⟩ := F.sound _ _ _ _ hmem
  rw [get_plain E R F hx, R.set v _ _ (E.sound x _ _ htag), htag]

omit [DecidableEq VTag] in
/-- **Two variants of one graph never share a tag**: a cache keyed by tag cannot hand one syntax for another. -/
theorem variant_tags_differ {t t' : Tag} {v v' : V} (h : v ≠ v') : F.fold t v ≠ F.fold t' v' :=
  fun e => h (F.sound _ _ _ _ e).2

/-- Two reads of one store in variants that lose nothing are of the same graph. -/
theorem faithful_variants_agree {fs : FinStore} {x : Node} {v : V} {rep : Rep} {tag : VTag} {ts : List Triple}
    (hf : R.Faithful v) (h : getB E R F fs x (some v) .none = .ok rep tag) (hrep : rep = R.render v ts) :
    ∀ t, t ∈ graphOf fs x ↔ t ∈ ts := by
  obtain ⟨_, v', hv, hr, _⟩ := get_ok E R F h
  cases hv
  exact hf _ _ (hr ▸ hrep)

end

end LdhHttp
