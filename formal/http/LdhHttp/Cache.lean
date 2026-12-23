/-
A cache: a layer above conditional requests (`Conditional.lean`), beside the server. It holds what an earlier read was
answered with, a representation and its
tag, and stands between a client and the server. Asked for the document, it asks the server, quoting the tag it holds
(`If-None-Match`); on a `304` it serves what it holds, on a `200` what it is sent, which it then holds instead.

The cache is no part of the server: it sends reads and nothing else, and a read changes nothing in the store
(`read_is_the_store`), so with a cache or without, the store and every answer of the server are the same. What the
cache adds is on the client's side, and the one thing to prove is that it adds nothing there either: a client is
served through the cache what the server would have sent it.

This is a cache that revalidates every time. One that serves without asking, for as long as `Cache-Control` lets it,
can serve what the document no longer is; how long that may be is the response's to say and is not modelled.
-/
import LdhHttp.Conditional

namespace LdhHttp

section
variable {Tag V Rep VTag : Type} [DecidableEq VTag] (E : ETags Tag) (R : Variants V Rep) (F : VariantTags Tag V VTag)

/-- What a cache holds of a document: nothing, or a representation and its tag. -/
abbrev Held (Rep VTag : Type) := Option (Rep × VTag)

/-- What the cache quotes to the server: the tag it holds, or nothing. -/
def Held.asks (held : Held Rep VTag) : IfNoneMatch VTag :=
  match held with
  | Option.none => .none
  | some (_, t) => .tags [t]

/-- What the cache serves, given the server's answer: what it is sent, or what it holds on a `304`. -/
def Held.serves (held : Held Rep VTag) : ReadAnswer Rep VTag → Option Rep
  | .ok rep _ => some rep
  | .notModified _ => held.map (·.1)
  | _ => Option.none

/-- What the cache holds afterwards: what it was sent, or what it held on a `304`; nothing once the document cannot be
read. -/
def Held.after (held : Held Rep VTag) : ReadAnswer Rep VTag → Held Rep VTag
  | .ok rep t => some (rep, t)
  | .notModified _ => held
  | _ => Option.none

/-- What a cache holds came from the server: it is what some earlier plain read of the document was answered with. -/
def Held.FromServer (x : Node) (held : Held Rep VTag) : Prop :=
  ∀ rep₀ t₀, held = some (rep₀, t₀) → ∃ (fs₀ : FinStore) (chosen₀ : Option V), getB E R F fs₀ x chosen₀ .none = .ok rep₀ t₀

/-- An empty cache holds nothing that did not come from the server. -/
theorem held_none_fromServer (x : Node) : Held.FromServer E R F x (Option.none : Held Rep VTag) := by
  intro _ _ h; cases h

/-- **The cache serves what the server would.** Whatever the cache holds from earlier reads, and however the store has
changed since: when a plain read now would send `rep`, a client asking through the cache is served `rep`. -/
theorem cache_is_transparent {fs : FinStore} {x : Node} {chosen : Option V} {held : Held Rep VTag} {rep : Rep} {t : VTag}
    (hheld : Held.FromServer E R F x held) (hnow : getB E R F fs x chosen .none = .ok rep t) :
    held.serves (getB E R F fs x chosen held.asks) = some rep := by
  cases held with
  | none => simp only [Held.asks]; rw [hnow]; rfl
  | some p =>
    obtain ⟨rep₀, t₀⟩ := p
    obtain ⟨fs₀, chosen₀, h₀⟩ := hheld rep₀ t₀ rfl
    simp only [Held.asks]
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
      rw [get_some E R F _ hx] at hc
      split at hc <;> cases hc
    | notFound =>
      obtain ⟨hx, v, rfl, _⟩ := get_ok E R F hnow
      rw [get_some E R F _ hx] at hc
      split at hc <;> cases hc

/-- **What the cache holds afterwards still came from the server**: so it stays transparent, read after read. -/
theorem cache_stays_fromServer {fs : FinStore} {x : Node} {chosen : Option V} {held : Held Rep VTag}
    (hheld : Held.FromServer E R F x held) :
    Held.FromServer E R F x (held.after (getB E R F fs x chosen held.asks)) := by
  intro rep₁ t₁ h
  cases hc : getB E R F fs x chosen held.asks with
  | ok rep' t' =>
    rw [hc] at h
    simp only [Held.after, Option.some.injEq, Prod.mk.injEq] at h
    obtain ⟨rfl, rfl⟩ := h
    exact ⟨fs, chosen, conditional_get_is_plain E R F hc⟩
  | notModified t' =>
    rw [hc] at h
    exact hheld rep₁ t₁ h
  | notAcceptable => rw [hc] at h; cases h
  | notFound => rw [hc] at h; cases h

end

end LdhHttp
