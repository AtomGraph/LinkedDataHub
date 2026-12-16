/-
Reading a document over HTTP: its representations, the conditional `GET`, and a cache that revalidates.

A read answers with a representation of the document's graph in the variant negotiation selected (a media type, with
its language and encoding), or `406` when no offered variant is acceptable, `404` when the document is not there.
The entity tag it sends is the graph's tag with the variant folded in (`Response.getVariantEntityTag`), so the same
graph in two syntaxes has two tags. A read that quotes a tag in `If-None-Match` is answered `304` when the selected
variant still has that tag (`Response.evaluatePreconditions`, RFC 9110 section 13.1.2).

Which variant is selected is left to the server (`selectVariant`): the model takes the choice, `chosen`, as given.
It depends on the request's `Accept` headers alone, which is what `Vary` says.

The one assumption beside `ETags.sound`: the fold keeps tags apart (`VariantTags.sound`), as the sum of the two hashes
does while they do not collide.

The claims: a `200` carries the document's graph in the selected variant; a conditional read differs from a plain one
only in answering `304`; a `304` means the representation the client holds is the one it would be sent now, graph and
variant both; so a cache that revalidates serves what the server would; and two variants of one graph never share a
tag.

Not modelled: `If-Modified-Since` and `If-Match` on a read, weak tags, the per-agent and per-language folding of
rendered pages, and `Cache-Control`: how long a cache may serve without revalidating is the response's to say.
-/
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

/-- What a cache that revalidates serves: it holds a representation, asks the server quoting its tag, and serves what
it holds on a `304`, or what it is sent. -/
def served (held : Rep) : ReadAnswer Rep VTag → Option Rep
  | .ok rep _ => some rep
  | .notModified _ => some held
  | _ => Option.none

/-- **A cache that revalidates serves what the server would.** Whatever the cache holds from an earlier read, and
however the store has changed since: when a plain read now would send `rep`, the cache, asking with the tag it holds,
serves `rep`. -/
theorem revalidating_cache_is_transparent {fs₀ fs : FinStore} {x : Node} {chosen₀ chosen : Option V} {rep₀ rep : Rep}
    {t₀ t : VTag} (h₀ : getB E R F fs₀ x chosen₀ .none = .ok rep₀ t₀)
    (hnow : getB E R F fs x chosen .none = .ok rep t) :
    served rep₀ (getB E R F fs x chosen (.tags [t₀])) = some rep := by
  cases hc : getB E R F fs x chosen (.tags [t₀]) with
  | ok rep' t' =>
    have := conditional_get_is_plain E R F hc
    rw [hnow] at this
    cases this; rfl
  | notModified t' =>
    have := not_modified_means_same E R F h₀ hc
    rw [hnow] at this
    cases this; rfl
  | notAcceptable =>
    obtain ⟨hx, v, rfl, _⟩ := get_ok E R F hnow
    simp [getB, hx] at hc
    split at hc <;> cases hc
  | notFound =>
    obtain ⟨hx, _⟩ := get_ok E R F hnow
    simp [getB, hx] at hc
    cases chosen with
    | none => cases hc
    | some v => simp only at hc; split at hc <;> cases hc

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
