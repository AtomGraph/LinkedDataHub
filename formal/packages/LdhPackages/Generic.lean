/-
A package's stylesheet over the platform's, against the book's genericity (B.8).

The book says what it is for a transform to treat no name specially: it commutes with every renaming of names that
fixes a reserved vocabulary `V₀` (`Generic`), or, for a transform that renders some vocabulary on purpose, with every
renaming that also fixes the names `W` it spells (`GenericRel`). Its free theorem is the consequence: such a
transform treats no name outside `V₀ ∪ W` specially.

The claims rule gives less than that, and something else (`Claims.lean`): it confines what a package renders to
facts that have a term the package named. Genericity asks that a package read no other name at all, in a pattern's
predicates and in a rule's body too. The contract checks the terms a pattern tests outside a predicate; it does not
check what a predicate or a body reads, nor that a name is used only by comparing and copying it.

So this is what follows when a package does read declared names only. The premise about patterns is reduced to
their predicates (`claims_invariant`); the premise about bodies (`hpkg`) stays a premise.

The claim: when a package's patterns name declared terms and their predicates read declared names only, and its
rules treat no other name specially, the layered stylesheet is generic relative to the declared names; so, by the
book's free theorem, replacing a name that is neither reserved nor declared by a fresh one changes the page by
exactly that replacement, under the package as without it.
-/
import LdhPackages.Claims

namespace LdhPackages

open FirstPrinciples (Set')
open FirstPrinciples.Homomorphism (DFact)
open FirstPrinciples.Genericity (Renaming actObj actFact actState Generic GenericRel transposition
  treats_no_name_outside_W_specially)

universe u

variable {I V Out : Type u}

/-- A claim that reads declared names only: renaming what is neither reserved nor declared does not change which
facts are claimed. -/
def ClaimInvariant (V₀ W : Set' I) (c : DFact I V → Prop) : Prop :=
  ∀ (ρ : Renaming I (Set'.union V₀ W)) (f : DFact I V), c (actFact ρ f) ↔ c f

/-- A renaming sends a name to a name it fixes exactly when it is that name. -/
theorem fixed_iff {F : Set' I} (ρ : Renaming I F) {t : I} (ht : F t) (i : I) : ρ.toFun i = t ↔ i = t := by
  constructor
  · intro h
    have e : ρ.toFun i = ρ.toFun t := h.trans (ρ.fixes t ht).symm
    have := congrArg ρ.invFun e
    rwa [ρ.left_inv, ρ.left_inv] at this
  · intro h; rw [h]; exact ρ.fixes t ht

/-- Whether a fact has a term is unchanged by a renaming that fixes the term and `rdf:type`. -/
theorem has_invariant {F : Set' I} (ρ : Renaming I F) {rdfType t : I} (hty : F rdfType) (ht : F t) (f : DFact I V) :
    has rdfType t (actFact ρ f) ↔ has rdfType t f := by
  obtain ⟨s, p, o⟩ := f
  have hobj : actObj ρ o = Sum.inl t ↔ o = Sum.inl t := by
    cases o with
    | inl i =>
      show (Sum.inl (ρ.toFun i) : Sum I V) = Sum.inl t ↔ (Sum.inl i : Sum I V) = Sum.inl t
      constructor
      · intro h; exact congrArg Sum.inl ((fixed_iff ρ ht i).mp (Sum.inl.inj h))
      · intro h; exact congrArg Sum.inl ((fixed_iff ρ ht i).mpr (Sum.inl.inj h))
    | inr v =>
      show (Sum.inr v : Sum I V) = Sum.inl t ↔ (Sum.inr v : Sum I V) = Sum.inl t
      exact Iff.rfl
  show (ρ.toFun p = t ∨ (ρ.toFun p = rdfType ∧ actObj ρ o = Sum.inl t)) ↔ (p = t ∨ (p = rdfType ∧ o = Sum.inl t))
  rw [fixed_iff ρ ht p, fixed_iff ρ hty p, hobj]

/-- **What a package claims is decided by declared names, when its patterns name declared terms and their
predicates read declared names only.** The terms are fixed by every renaming that fixes what is declared, and so is
`rdf:type`, which is reserved; what is left is what the predicates ask. -/
theorem claims_invariant {V₀ W : Set' I} {rdfType : I} (hty : V₀ rdfType) {rules : List (Pattern I V)}
    (hnamed : ∀ t, named rules t → W t)
    (halso : ∀ terms also, Pattern.byTerms terms also ∈ rules →
      ∀ (ρ : Renaming I (Set'.union V₀ W)) (f : DFact I V), also (actFact ρ f) ↔ also f) :
    ClaimInvariant V₀ W (claims rdfType rules) := by
  intro ρ f
  have hstep : ∀ p, p ∈ rules → (p.matches rdfType (actFact ρ f) ↔ p.matches rdfType f) := by
    intro p hp
    cases p with
    | every => exact Iff.rfl
    | byTerms terms also =>
      have hterm : ∀ t, t ∈ terms → (has rdfType t (actFact ρ f) ↔ has rdfType t f) := fun t ht =>
        has_invariant ρ (Or.inl hty) (Or.inr (hnamed t ⟨_, hp, ht⟩)) f
      show ((∃ t, t ∈ terms ∧ has rdfType t (actFact ρ f)) ∧ also (actFact ρ f)) ↔
        ((∃ t, t ∈ terms ∧ has rdfType t f) ∧ also f)
      rw [halso terms also hp ρ f]
      constructor
      · rintro ⟨⟨t, ht, h⟩, ha⟩; exact ⟨⟨t, ht, (hterm t ht).mp h⟩, ha⟩
      · rintro ⟨⟨t, ht, h⟩, ha⟩; exact ⟨⟨t, ht, (hterm t ht).mpr h⟩, ha⟩
  constructor
  · rintro ⟨p, hp, hm⟩; exact ⟨p, hp, (hstep p hp).mp hm⟩
  · rintro ⟨p, hp, hm⟩; exact ⟨p, hp, (hstep p hp).mpr hm⟩

/-- Renaming and then taking what is claimed is taking what is claimed and then renaming. -/
theorem restrict_commutes {V₀ W : Set' I} (ρ : Renaming I (Set'.union V₀ W)) (S : Set' (DFact I V))
    (c : DFact I V → Prop) (hc : ∀ f, c (actFact ρ f) ↔ c f) :
    restrict (actState ρ S) c = actState ρ (restrict S c) := by
  apply Set'.ext; intro f; constructor
  · rintro ⟨⟨f₀, hs, e⟩, hcf⟩
    exact ⟨f₀, ⟨hs, (hc f₀).mp (e ▸ hcf)⟩, e⟩
  · rintro ⟨f₀, ⟨hs, hc₀⟩, e⟩
    exact ⟨⟨f₀, hs, e⟩, e ▸ (hc f₀).mpr hc₀⟩

/-- A stylesheet generic outright is generic relative to any declared names: the platform's own rules stay generic
under a package. -/
theorem generic_is_generic_rel {V₀ W : Set' I} {actOut : Renaming I V₀ → Out → Out} {T : Set' (DFact I V) → Out}
    (h : Generic V₀ actOut T) :
    GenericRel V₀ W (fun ρ => actOut (ρ.weaken fun _ hi => Or.inl hi)) T :=
  fun ρ S => h (ρ.weaken fun _ hi => Or.inl hi) S

/-- **The layered stylesheet is generic relative to what the package declares**, when what it claims is decided by
declared names and its rules treat no other name specially. -/
theorem layered_generic_rel {V₀ W : Set' I} {actOut : Renaming I (Set'.union V₀ W) → Out → Out}
    {combine : Out → Out → Out} {c : DFact I V → Prop} {base pkg : Set' (DFact I V) → Out}
    (hcombine : ∀ ρ a b, actOut ρ (combine a b) = combine (actOut ρ a) (actOut ρ b))
    (hclaims : ClaimInvariant V₀ W c) (hbase : GenericRel V₀ W actOut base)
    (hpkg : GenericRel V₀ W actOut pkg) : GenericRel V₀ W actOut (layered combine c base pkg) := by
  intro ρ S
  show combine (pkg (restrict (actState ρ S) c)) (base (restrict (actState ρ S) fun f => ¬ c f)) = _
  rw [restrict_commutes ρ S c (hclaims ρ),
    restrict_commutes ρ S (fun f => ¬ c f) (fun f => not_congr (hclaims ρ f)), hpkg ρ, hbase ρ]
  exact (hcombine ρ _ _).symm

/-- **Under such a package no undeclared name is treated specially.** Replacing a name that is neither reserved nor
declared by a fresh one changes the page by exactly that replacement: the book's free theorem, of the layered
stylesheet with the package's patterns as the contract reads them. -/
theorem undeclared_names_are_not_special {V₀ W : Set' I} {rdfType : I} (hty : V₀ rdfType)
    {rules : List (Pattern I V)} (hnamed : ∀ t, named rules t → W t)
    (halso : ∀ terms also, Pattern.byTerms terms also ∈ rules →
      ∀ (ρ : Renaming I (Set'.union V₀ W)) (f : DFact I V), also (actFact ρ f) ↔ also f)
    {actOut : Renaming I (Set'.union V₀ W) → Out → Out} {combine : Out → Out → Out}
    {base pkg : Set' (DFact I V) → Out}
    (hcombine : ∀ ρ a b, actOut ρ (combine a b) = combine (actOut ρ a) (actOut ρ b))
    (hbase : GenericRel V₀ W actOut base) (hpkg : GenericRel V₀ W actOut pkg)
    (u u' : I) (hu : ¬ Set'.union V₀ W u) (hu' : ¬ Set'.union V₀ W u') (S : Set' (DFact I V)) :
    layered combine (claims rdfType rules) base pkg (actState (transposition u u' hu hu') S) =
      actOut (transposition u u' hu hu') (layered combine (claims rdfType rules) base pkg S) :=
  treats_no_name_outside_W_specially
    (layered_generic_rel hcombine (claims_invariant hty hnamed halso) hbase hpkg) u u' hu hu' S

end LdhPackages
