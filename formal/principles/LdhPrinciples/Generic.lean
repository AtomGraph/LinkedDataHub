/-
A package's stylesheet over the platform's, against the book's genericity (B.8).

The book says what it is for a transform to treat no name specially: it commutes with every renaming of names that
fixes a reserved vocabulary `V₀` (`Generic`), or, for a transform that renders some vocabulary on purpose, with every
renaming that also fixes the declared names `W` (`GenericRel`). Its free theorem is the consequence: such a transform
treats no name outside `V₀ ∪ W` specially.

LinkedDataHub's stylesheets are layered that way. The platform's rules render any resource, naming the vocabulary the
platform itself reads. A package's rules are composed over them and outrank them only in the open modes; what a
package's rules apply to is decided by the terms the package declares. This file is that layering, in the book's
terms: the facts a package claims go to its rules, the rest to the platform's, and the two renderings are put
together.

The claim: when what a package claims is decided by declared names alone, and its rules treat no other name
specially, the layered stylesheet is generic relative to the package's declared names, and so, by the book's free
theorem, renders every name the package did not declare as the platform alone decides. A package cannot change how
a term it did not declare is rendered.

What is taken as given is the package's side: that its claim reads declared names only (`ClaimInvariant`) and that
its rules are generic relative to them. Precedence, which keeps a package's rules to the open modes, is the
platform's; that a rule matches by a term the package's ontology declares is a check on the package, where one is
made.
-/
import FirstPrinciples

namespace LdhPrinciples

open FirstPrinciples (Set')
open FirstPrinciples.Homomorphism (DFact)
open FirstPrinciples.Genericity (Renaming actFact actState Generic GenericRel transposition
  treats_no_name_outside_W_specially)

universe u

variable {I V Out : Type u}

/-- The facts of a state that pass `c`. -/
def restrict (S : Set' (DFact I V)) (c : DFact I V → Prop) : Set' (DFact I V) := fun f => S f ∧ c f

/-- A claim that reads declared names only: renaming what is neither reserved nor declared does not change which
facts are claimed. -/
def ClaimInvariant (V₀ W : Set' I) (claims : DFact I V → Prop) : Prop :=
  ∀ (ρ : Renaming I (Set'.union V₀ W)) (f : DFact I V), claims (actFact ρ f) ↔ claims f

/-- Renaming and then taking what is claimed is taking what is claimed and then renaming. -/
theorem restrict_commutes {V₀ W : Set' I} (ρ : Renaming I (Set'.union V₀ W)) (S : Set' (DFact I V))
    (c : DFact I V → Prop) (hc : ∀ f, c (actFact ρ f) ↔ c f) :
    restrict (actState ρ S) c = actState ρ (restrict S c) := by
  apply Set'.ext; intro f; constructor
  · rintro ⟨⟨f₀, hs, e⟩, hcf⟩
    exact ⟨f₀, ⟨hs, (hc f₀).mp (e ▸ hcf)⟩, e⟩
  · rintro ⟨f₀, ⟨hs, hc₀⟩, e⟩
    exact ⟨⟨f₀, hs, e⟩, e ▸ (hc f₀).mpr hc₀⟩

/-- The platform's stylesheet with a package's over it: what the package claims is rendered by the package's rules,
the rest by the platform's, and the two are put together. -/
def layered (combine : Out → Out → Out) (claims : DFact I V → Prop) (base pkg : Set' (DFact I V) → Out) :
    Set' (DFact I V) → Out :=
  fun S => combine (pkg (restrict S claims)) (base (restrict S fun f => ¬ claims f))

/-- A stylesheet generic outright is generic relative to any declared names: the platform's own rules stay generic
under a package. -/
theorem generic_is_generic_rel {V₀ W : Set' I} {actOut : Renaming I V₀ → Out → Out} {T : Set' (DFact I V) → Out}
    (h : Generic V₀ actOut T) :
    GenericRel V₀ W (fun ρ => actOut (ρ.weaken fun _ hi => Or.inl hi)) T :=
  fun ρ S => h (ρ.weaken fun _ hi => Or.inl hi) S

/-- **The layered stylesheet is generic relative to what the package declares.** -/
theorem layered_generic_rel {V₀ W : Set' I} {actOut : Renaming I (Set'.union V₀ W) → Out → Out}
    {combine : Out → Out → Out} {claims : DFact I V → Prop} {base pkg : Set' (DFact I V) → Out}
    (hcombine : ∀ ρ a b, actOut ρ (combine a b) = combine (actOut ρ a) (actOut ρ b))
    (hclaims : ClaimInvariant V₀ W claims) (hbase : GenericRel V₀ W actOut base)
    (hpkg : GenericRel V₀ W actOut pkg) : GenericRel V₀ W actOut (layered combine claims base pkg) := by
  intro ρ S
  show combine (pkg (restrict (actState ρ S) claims)) (base (restrict (actState ρ S) fun f => ¬ claims f)) = _
  rw [restrict_commutes ρ S claims (hclaims ρ),
    restrict_commutes ρ S (fun f => ¬ claims f) (fun f => not_congr (hclaims ρ f)), hpkg ρ, hbase ρ]
  exact (hcombine ρ _ _).symm

/-- **A package cannot change how a term it did not declare is rendered.** Under a package, replacing a name that is
neither reserved nor declared by a fresh one changes the page by exactly that replacement, as it would without the
package: the book's free theorem, of the layered stylesheet. -/
theorem undeclared_names_are_not_special {V₀ W : Set' I} {actOut : Renaming I (Set'.union V₀ W) → Out → Out}
    {combine : Out → Out → Out} {claims : DFact I V → Prop} {base pkg : Set' (DFact I V) → Out}
    (hcombine : ∀ ρ a b, actOut ρ (combine a b) = combine (actOut ρ a) (actOut ρ b))
    (hclaims : ClaimInvariant V₀ W claims) (hbase : GenericRel V₀ W actOut base)
    (hpkg : GenericRel V₀ W actOut pkg) (u u' : I) (hu : ¬ Set'.union V₀ W u) (hu' : ¬ Set'.union V₀ W u')
    (S : Set' (DFact I V)) :
    layered combine claims base pkg (actState (transposition u u' hu hu') S) =
      actOut (transposition u u' hu hu') (layered combine claims base pkg S) :=
  treats_no_name_outside_W_specially (layered_generic_rel hcombine hclaims hbase hpkg) u u' hu hu' S

end LdhPrinciples
