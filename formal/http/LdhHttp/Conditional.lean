/-
Entity tags and conditional requests: one layer, over representations (`Read.lean`) and writes (`Answer.lean`).

A tag is of a representation: the graph's tag (`ETag.lean`) with the variant folded in
(`Response.getVariantEntityTag`), so the same graph in two syntaxes has two tags. A request may quote a tag, and the
server holds the request to it (RFC 9110 section 13), in two ways that are one mechanism:

* **a read** with `If-None-Match` is answered `304` when the selected variant still has the tag
  (`Response.evaluatePreconditions`). It only ever answers `304` in place of a `200` (`conditional_get_is_plain`);
* **a write** with `If-Match` goes through only when the tag is the document's current one, and is refused otherwise
  (`DocumentHierarchyGraphStoreImpl.evaluatePreconditions`). It only ever refuses (`stale_changes_nothing`). The tag
  is compared with that of the variant the write's own `Accept` selects, or, when it selects none, with that of any
  variant the server offers (`evaluatePreconditionsUnnegotiated`).

`ETag.lean` has the write side with the variant left out, as if there were one. Here the tag is the one a read
sends, so the two sides meet: the tag a `GET` gave is the tag a write is held to.

The one assumption beside `ETags.sound`: the fold keeps tags apart (`VariantTags.sound`), as the sum of the two hashes
does while they do not collide.

The claims: a `304` means the representation the client holds is the one it would be sent now, graph and variant
both; a write quoting the tag a `GET` gave changes the store only if the document still holds the graph that was
read; while the document is as it was read, that write is let through when it negotiates the same variant or none,
and refused when it negotiates another; and two variants of one graph never share a tag.

Not modelled: `If-Modified-Since`, `If-Match` on a read, weak tags, a list of tags in `If-Match`, and the per-agent
and per-language folding of rendered pages.
-/
import LdhHttp.Read
import LdhHttp.ETag

namespace LdhHttp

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

section
variable {Tag V Rep VTag : Type} [DecidableEq VTag] (E : ETags Tag) (R : Variants V Rep) (F : VariantTags Tag V VTag)

/-- The tag of the document `x` in the variant `v`, as the store has it. -/
def tagOf (fs : FinStore) (x : Node) (v : V) : VTag := F.fold (E.tag x (graphOf fs x)) v

/-- A `GET` of the document `x`: the read of `Read.lean`, with its tag, or `304` when the request quotes that tag. -/
def getB (fs : FinStore) (x : Node) (chosen : Option V) (inm : IfNoneMatch VTag) : ReadAnswer Rep VTag :=
  match readRep R fs x chosen with
  | .ok v rep => if inm.matches (tagOf E F fs x v) = true then .notModified (tagOf E F fs x v) else .ok rep (tagOf E F fs x v)
  | .notAcceptable => .notAcceptable
  | .notFound => .notFound

/-! ## Reads -/

/-- A read of a document that is there, in the variant `v`: `304` or the representation, by whether the tag is quoted. -/
theorem get_some {fs : FinStore} {x : Node} {v : V} (inm : IfNoneMatch VTag) (hx : hasDoc fs x = true) :
    getB E R F fs x (some v) inm =
      if inm.matches (tagOf E F fs x v) = true then .notModified (tagOf E F fs x v)
      else .ok (R.render v (graphOf fs x)) (tagOf E F fs x v) := by
  simp [getB, readRep_some R hx]

/-- A plain read of a document that is there. -/
theorem get_plain {fs : FinStore} {x : Node} {v : V} (hx : hasDoc fs x = true) :
    getB E R F fs x (some v) .none = .ok (R.render v (graphOf fs x)) (tagOf E F fs x v) := by
  rw [get_some E R F .none hx]; simp [IfNoneMatch.matches]

/-- **A `200` carries the document's graph in the selected variant, with that variant's tag.** -/
theorem get_ok {fs : FinStore} {x : Node} {chosen : Option V} {inm : IfNoneMatch VTag} {rep : Rep} {tag : VTag}
    (h : getB E R F fs x chosen inm = .ok rep tag) :
    hasDoc fs x = true ∧ ∃ v, chosen = some v ∧ rep = R.render v (graphOf fs x) ∧ tag = tagOf E F fs x v := by
  unfold getB at h
  cases hr : readRep R fs x chosen with
  | ok v rep' =>
    rw [hr] at h
    simp only at h
    obtain ⟨hx, hc, hrep⟩ := readRep_ok R hr
    split at h
    · cases h
    · cases h; exact ⟨hx, v, hc, hrep, rfl⟩
  | notAcceptable => rw [hr] at h; cases h
  | notFound => rw [hr] at h; cases h

/-- A `304` is of a document that is there, in the selected variant, whose tag the request quoted. -/
theorem get_not_modified {fs : FinStore} {x : Node} {chosen : Option V} {inm : IfNoneMatch VTag} {tag : VTag}
    (h : getB E R F fs x chosen inm = .notModified tag) :
    hasDoc fs x = true ∧ ∃ v, chosen = some v ∧ tag = tagOf E F fs x v ∧ inm.matches tag = true := by
  unfold getB at h
  cases hr : readRep R fs x chosen with
  | ok v rep' =>
    rw [hr] at h
    simp only at h
    obtain ⟨hx, hc, _⟩ := readRep_ok R hr
    split at h
    · rename_i hm
      cases h; exact ⟨hx, v, hc, rfl, hm⟩
    · cases h
  | notAcceptable => rw [hr] at h; cases h
  | notFound => rw [hr] at h; cases h

/-- **A conditional read differs from a plain one only in answering `304`**: when it sends a representation, it is
the one a plain read sends. -/
theorem conditional_get_is_plain {fs : FinStore} {x : Node} {chosen : Option V} {inm : IfNoneMatch VTag} {rep : Rep}
    {tag : VTag} (h : getB E R F fs x chosen inm = .ok rep tag) : getB E R F fs x chosen .none = .ok rep tag := by
  obtain ⟨hx, v, rfl, rfl, rfl⟩ := get_ok E R F h
  exact get_plain E R F hx

/-- **A `304` means the representation the client holds is the one it would be sent now.** A client read `rep₀` with
the tag `t₀`, from the store as it was then and whatever it accepted then. It asks again quoting `t₀` and is answered
`304`: a plain read now would send `rep₀` with `t₀`. The graph is the one that was read, and so is the variant: a tag
is of a variant, so a `304` never crosses from one syntax or language to another. -/
theorem not_modified_means_same {fs₀ fs : FinStore} {x : Node} {chosen₀ chosen : Option V} {rep₀ : Rep} {t₀ t : VTag}
    (h₀ : getB E R F fs₀ x chosen₀ .none = .ok rep₀ t₀)
    (h : getB E R F fs x chosen (.tags [t₀]) = .notModified t) :
    getB E R F fs x chosen .none = .ok rep₀ t₀ := by
  obtain ⟨_, v₀, rfl, rfl, rfl⟩ := get_ok E R F h₀
  obtain ⟨hx, v, rfl, rfl, hm⟩ := get_not_modified E R F h
  have hmem : tagOf E F fs x v = tagOf E F fs₀ x v₀ := by simpa [IfNoneMatch.matches] using hm
  obtain ⟨htag, rfl⟩ := F.sound _ _ _ _ hmem
  rw [get_plain E R F hx, R.set v _ _ (E.sound x _ _ htag)]
  simp only [tagOf, htag]

omit [DecidableEq VTag] in
/-- **Two variants of one graph never share a tag**: nothing keyed by tag can hand one syntax for another. -/
theorem variant_tags_differ {t t' : Tag} {v v' : V} (h : v ≠ v') : F.fold t v ≠ F.fold t' v' :=
  fun e => h (F.sound _ _ _ _ e).2

/-! ## Writes -/

/-- The conditional headers of a write, quoting the tag of a representation. -/
inductive WCond (VTag : Type) where
  /-- Neither `If-Match` nor `If-None-Match`. -/
  | none
  /-- `If-Match` with an entity tag. -/
  | ifMatch (t : VTag)
  /-- `If-None-Match: *`. -/
  | ifNoneMatchAny

/-- Whether a quoted tag is the document's current one for a write: that of the variant the write's `Accept` selects,
or, when it selects none, that of any variant the server offers. -/
def tagHolds (offered : List V) (fs : FinStore) (x : Node) (chosen : Option V) (t : VTag) : Bool :=
  match chosen with
  | some v => decide (tagOf E F fs x v = t)
  | Option.none => offered.any fun v => decide (tagOf E F fs x v = t)

/-- `evaluatePreconditions` of a write: `If-Match` holds when it quotes the document's current tag. -/
def WCond.resolve (offered : List V) (fs : FinStore) (x : Node) (chosen : Option V) : WCond VTag → Precond
  | .none => .none
  | .ifNoneMatchAny => .absent
  | .ifMatch t => if hasDoc fs x = true ∧ tagHolds E F offered fs x chosen t = true then .current else .stale

/-- A tag that holds is the current tag of some variant. -/
theorem tagHolds_some {offered : List V} {fs : FinStore} {x : Node} {chosen : Option V} {t : VTag}
    (h : tagHolds E F offered fs x chosen t = true) : ∃ v, tagOf E F fs x v = t := by
  cases chosen with
  | some v => exact ⟨v, by simpa [tagHolds] using h⟩
  | none =>
    simp only [tagHolds, List.any_eq_true, decide_eq_true_eq] at h
    obtain ⟨v, _, hv⟩ := h
    exact ⟨v, hv⟩

/-- **No lost update, for the tag a read sends.** A write guarded by `If-Match` with the tag of a representation of
the graph `g₀` changes the store only if the document still holds that graph, whichever variant the tag was of and
whichever the write negotiates. -/
theorem no_lost_update_of_variant {hs : HSite} {fs : FinStore} {agent : Option Node} {req : HReq} {s : Success}
    {fs' : FinStore} {g₀ : List Triple} {v₀ : V} {offered : List V} {chosen : Option V}
    (hd : answerB hs fs agent
      ((WCond.ifMatch (F.fold (E.tag req.target g₀) v₀)).resolve E F offered fs req.target chosen) req = .ok (s, fs'))
    (hw : fs' ≠ fs) :
    hasDoc fs req.target = true ∧ ∀ t, t ∈ graphOf fs req.target ↔ t ∈ g₀ := by
  simp only [WCond.resolve] at hd
  split at hd
  · rename_i hc
    obtain ⟨v, hv⟩ := tagHolds_some E F hc.2
    exact ⟨hc.1, E.sound _ _ _ (F.sound _ _ _ _ hv).1⟩
  · exact absurd (stale_changes_nothing hd) hw

/-- **A write quoting the tag a `GET` gave is a write over what was read.** A client reads a document, and later
writes quoting the tag that read sent: if the write changes the store, the document then still holds the graph that
was read, whatever other requests came between. The read and the guarded write are one step for the client. -/
theorem read_then_guarded_write {hs : HSite} {fs₀ fs : FinStore} {agent : Option Node} {req : HReq} {s : Success}
    {fs' : FinStore} {chosen₀ chosen : Option V} {rep₀ : Rep} {t₀ : VTag} {offered : List V}
    (hr : getB E R F fs₀ req.target chosen₀ .none = .ok rep₀ t₀)
    (hd : answerB hs fs agent ((WCond.ifMatch t₀).resolve E F offered fs req.target chosen) req = .ok (s, fs'))
    (hw : fs' ≠ fs) :
    hasDoc fs req.target = true ∧ ∀ t, t ∈ graphOf fs req.target ↔ t ∈ graphOf fs₀ req.target := by
  obtain ⟨_, v₀, _, _, rfl⟩ := get_ok E R F hr
  exact no_lost_update_of_variant E F hd hw

/-- **The tag a read gave lets a write through while the document is as it was read, when the write negotiates the
same variant.** -/
theorem read_tag_holds_same_variant {fs : FinStore} {x : Node} {v : V} {offered : List V} (hx : hasDoc fs x = true) :
    (WCond.ifMatch (tagOf E F fs x v)).resolve E F offered fs x (some v) = .current := by
  simp [WCond.resolve, tagHolds, hx]

/-- And when the write negotiates none, for a variant the server offers. -/
theorem read_tag_holds_unnegotiated {fs : FinStore} {x : Node} {v : V} {offered : List V} (hx : hasDoc fs x = true)
    (hv : v ∈ offered) : (WCond.ifMatch (tagOf E F fs x v)).resolve E F offered fs x Option.none = .current := by
  have : tagHolds E F offered fs x Option.none (tagOf E F fs x v) = true := by
    simp only [tagHolds, List.any_eq_true, decide_eq_true_eq]
    exact ⟨v, hv, rfl⟩
  simp [WCond.resolve, hx, this]

/-- **A write that negotiates another variant than the read is refused, though nothing has changed**: the tag is of
the variant that was read. A client sends a write the `Accept` it read with. -/
theorem read_tag_fails_other_variant {fs : FinStore} {x : Node} {v v' : V} {offered : List V} (h : v' ≠ v) :
    (WCond.ifMatch (tagOf E F fs x v)).resolve E F offered fs x (some v') = .stale := by
  have : tagHolds E F offered fs x (some v') (tagOf E F fs x v) = false := by
    simp only [tagHolds, decide_eq_false_iff_not]
    exact fun e => h (F.sound _ _ _ _ e).2
  simp [WCond.resolve, this]

end

end LdhHttp
