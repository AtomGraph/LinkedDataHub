/-
A package's stylesheet over the platform's.

The platform's rules render any resource. A package's rules are composed over them and outrank them in the open
modes; where one rule wins, a package's rule takes the nodes it matches and the platform's rules the rest. This is
that layering, with a stylesheet taken as a function of the facts it is given: the facts a package claims go to its
rules, the rest to the platform's, and the two renderings are put together.
-/
import FirstPrinciples

namespace LdhPackages

open FirstPrinciples (Set')
open FirstPrinciples.Homomorphism (DFact)

universe u

variable {I V Out : Type u}

/-- The facts of a state that pass `c`. -/
def restrict (S : Set' (DFact I V)) (c : DFact I V → Prop) : Set' (DFact I V) := fun f => S f ∧ c f

/-- The platform's stylesheet with a package's over it: what the package claims is rendered by the package's rules,
the rest by the platform's, and the two are put together. -/
def layered (combine : Out → Out → Out) (claims : DFact I V → Prop) (base pkg : Set' (DFact I V) → Out) :
    Set' (DFact I V) → Out :=
  fun S => combine (pkg (restrict S claims)) (base (restrict S fun f => ¬ claims f))

end LdhPackages
