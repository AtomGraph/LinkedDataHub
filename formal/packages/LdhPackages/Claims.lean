/-
The package contract's claims rule, and what it guarantees.

Where one rule wins, the contract asks that a package's rule match by a term: a property or a class its pattern tests
outside a predicate (`PackageContract`, the claims rule). A pattern that names no term (`*`, `*[@rdf:about]`,
`rdf:Description`) matches every node and is reported.

A rule is taken here by what the contract reads of it: the terms its pattern tests outside a predicate, and whatever
else the pattern asks (its predicates), or that it names no term at all. A pattern that tests a term outside a
predicate matches only what has that term; that reading of patterns is the model's, and the contract's.

The claims: what a package that passes claims has a term the package named; so facts that have none of those terms
are rendered by the platform alone, as without the package; and a rule that names no term claims everything, and
leaves the platform nothing, which is why it is reported.

Not modelled: how terms are read off a pattern's text (`PackageContract.terms`), the modes, and the comparison of
what two packages claim.
-/
import LdhPackages.Layered

namespace LdhPackages

open FirstPrinciples (Set')
open FirstPrinciples.Homomorphism (DFact)

universe u

variable {I V Out : Type u}

/-- A fact has the term `t`: as its property, or as the class it types its subject with. -/
def has (rdfType : I) (t : I) (f : DFact I V) : Prop := f.2.1 = t ∨ (f.2.1 = rdfType ∧ f.2.2 = Sum.inl t)

/-- A rule's match pattern, as the contract reads it. -/
inductive Pattern (I V : Type u) where
  /-- A pattern that names no term: it matches every node. -/
  | every
  /-- A pattern that tests the terms `terms` outside a predicate, and asks `also` beside. -/
  | byTerms (terms : List I) (also : DFact I V → Prop)

/-- What a pattern matches. -/
def Pattern.matches (rdfType : I) : Pattern I V → DFact I V → Prop
  | .every, _ => True
  | .byTerms terms also, f => (∃ t, t ∈ terms ∧ has rdfType t f) ∧ also f

/-- The claims rule: the pattern names a term. -/
def Pattern.passes : Pattern I V → Prop
  | .every => False
  | .byTerms _ _ => True

/-- The terms a pattern names. -/
def Pattern.terms : Pattern I V → List I
  | .every => []
  | .byTerms terms _ => terms

/-- What a package claims: what some rule of it matches. -/
def claims (rdfType : I) (rules : List (Pattern I V)) (f : DFact I V) : Prop := ∃ p, p ∈ rules ∧ p.matches rdfType f

/-- The terms a package names: those of its rules. -/
def named (rules : List (Pattern I V)) (t : I) : Prop := ∃ p, p ∈ rules ∧ t ∈ p.terms

/-- **What a package that passes claims has a term the package named.** -/
theorem claimed_has_a_named_term {rdfType : I} {rules : List (Pattern I V)} (hpass : ∀ p, p ∈ rules → p.passes)
    {f : DFact I V} (h : claims rdfType rules f) : ∃ t, named rules t ∧ has rdfType t f := by
  obtain ⟨p, hp, hm⟩ := h
  cases p with
  | every => exact absurd (hpass _ hp) id
  | byTerms terms also =>
    obtain ⟨⟨t, ht, hf⟩, _⟩ := hm
    exact ⟨t, ⟨_, hp, ht⟩, hf⟩

/-- **Facts that have none of a package's terms are rendered by the platform alone.** Under a package that passes,
a state none of whose facts has a term the package named is rendered as the platform renders it without the package,
given that a package renders nothing of nothing and that nothing put together with a rendering is that rendering. -/
theorem unnamed_is_the_platforms {rdfType : I} {rules : List (Pattern I V)} (hpass : ∀ p, p ∈ rules → p.passes)
    {combine : Out → Out → Out} {nothing : Out} {base pkg : Set' (DFact I V) → Out}
    (hpkg : pkg (fun _ => False) = nothing) (hcombine : ∀ x, combine nothing x = x) (S : Set' (DFact I V))
    (hS : ∀ f, S f → ∀ t, named rules t → ¬ has rdfType t f) :
    layered combine (claims rdfType rules) base pkg S = base S := by
  have hnone : restrict S (claims rdfType rules) = fun _ => False :=
    Set'.ext fun f => ⟨fun ⟨hs, hc⟩ => by
      obtain ⟨t, ht, hf⟩ := claimed_has_a_named_term hpass hc
      exact hS f hs t ht hf, False.elim⟩
  have hall : restrict S (fun f => ¬ claims rdfType rules f) = S :=
    Set'.ext fun f => ⟨fun h => h.1, fun hs => ⟨hs, fun hc => by
      obtain ⟨t, ht, hf⟩ := claimed_has_a_named_term hpass hc
      exact hS f hs t ht hf⟩⟩
  show combine (pkg (restrict S (claims rdfType rules))) (base (restrict S fun f => ¬ claims rdfType rules f)) = _
  rw [hnone, hall, hpkg, hcombine]

/-- **A rule that names no term claims everything, and leaves the platform nothing**: with such a rule in a
package, the platform's rules are given no fact at all. This is what the claims rule reports. -/
theorem every_leaves_the_platform_nothing {rdfType : I} {rules : List (Pattern I V)} (h : Pattern.every ∈ rules)
    (S : Set' (DFact I V)) : restrict S (fun f => ¬ claims rdfType rules f) = fun _ => False :=
  Set'.ext fun _ => ⟨fun hf => hf.2 ⟨.every, h, trivial⟩, False.elim⟩

end LdhPackages
