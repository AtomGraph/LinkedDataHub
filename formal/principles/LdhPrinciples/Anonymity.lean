/-
Blank nodes, against the book's bill for anonymity (Prop. 9.1).

The book's point: over ground facts merge is union and a state merged with itself is itself; a state that names
things it does not identify cannot have that, since two copies of an anonymous thing are two things, or one, and
nothing says which. Its states carry the ground facts and a count of anonymous parts, and merging adds the counts.

LinkedDataHub pays the bill at the write. A payload's blank nodes become nodes of the document's own before anything
is stored (`LdhHttp.skolemize`), so every stored graph is ground, and for stored graphs the book's ground laws hold
on the nose. What it costs is the other half of the same proposition: a payload with a blank node, sent twice, is
stored twice (`LdhHttp.blank_sent_twice_is_new`), where the book's state with one anonymous part merged with itself
is not itself (`blank_idem_fails`).
-/
import FirstPrinciples
import LdhHttp

namespace LdhPrinciples

open FirstPrinciples.Quads (EState emerge ground_idem ground_merge_is_union blank_idem_fails)
open LdhHttp (Triple Graph)

/-- A stored graph as a state of the book's: its triples, and no anonymous part. -/
def stored (g : Graph) : EState Triple := ⟨g, 0⟩

/-- **What the store holds is ground**: there is nothing anonymous in it. -/
theorem stored_is_ground (g : Graph) : (stored g).blanks = 0 := rfl

/-- **So stored graphs merge by union, exactly** (the book's `ground_merge_is_union`). -/
theorem stored_merge_is_union (g h : Graph) : emerge (stored g) (stored h) = stored (fun t => g t ∨ h t) :=
  ground_merge_is_union (stored g) (stored h) rfl rfl

/-- **And a stored graph merged with itself is itself** (the book's `ground_idem`): what `post_twice_is_once` says
of the store. -/
theorem stored_idem (g : Graph) : emerge (stored g) (stored g) = stored g := ground_idem (stored g) rfl

/-- A payload with one blank node, as a state of the book's, before it is skolemized. -/
def anonymous (g : Graph) : EState Triple := ⟨g, 1⟩

/-- **A payload that names something it does not identify is not the same sent twice** (the book's
`blank_idem_fails`): the store has two things for it, as `blank_sent_twice_is_new` says of the triples. -/
theorem anonymous_twice_is_not_once (g : Graph) : emerge (anonymous g) (anonymous g) ≠ anonymous g :=
  blank_idem_fails g

end LdhPrinciples
