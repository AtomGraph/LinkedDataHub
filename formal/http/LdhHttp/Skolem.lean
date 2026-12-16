/-
Blank nodes, and what skolemizing on a write does with them.

A payload may name things it does not identify: blank nodes. The store holds none. Every write through a document
replaces each blank node of the payload, in subject or object position, with a URI of its own under the document
(`Skolemizer`: the document's URI with a fragment `id` and a fresh UUID), the same node for the same blank node
within the request and a new one for every request.

The one assumption is that the fresh nodes are fresh (`Fresh`): no two blank nodes get the same, and none gets a node
the payload already names. UUIDs give that while they do not collide.

The claims: a payload without blank nodes is stored as it was sent; skolemizing keeps the payload's shape, no two of
its terms becoming one; a `POST` of triples already there adds nothing; and a payload with a blank node, sent twice,
is stored twice: the second request's node is not the first's, so the triples of the second are new. Identity that is
not stated cannot be recovered, and the store does not guess it.

Not modelled: the UUID itself, and a `PATCH`'s `INSERT` with blank nodes, which is skolemized the same way.
-/
import LdhHttp.Core

namespace LdhHttp

/-- A term of a payload: a node, or a blank node by its label in the request. -/
inductive PTerm where
  | node (n : Node)
  | blank (b : Nat)
  deriving DecidableEq, Repr

/-- A triple of a payload. A predicate is never a blank node. -/
structure BTriple where
  s : PTerm
  p : Node
  o : PTerm
  deriving DecidableEq, Repr

/-- A term skolemized: a blank node becomes the node `fresh` gives its label. -/
def PTerm.skolem (fresh : Nat → Node) : PTerm → Node
  | .node n => n
  | .blank b => fresh b

def BTriple.skolem (fresh : Nat → Node) (t : BTriple) : Triple := ⟨t.s.skolem fresh, t.p, t.o.skolem fresh⟩

/-- `Skolemizer.apply`: the payload with every blank node replaced, the same node for the same label. -/
def skolemize (fresh : Nat → Node) (ts : List BTriple) : List Triple := ts.map (·.skolem fresh)

/-- A triple without blank nodes, as a payload's. -/
def Triple.asPayload (t : Triple) : BTriple := ⟨.node t.s, t.p, .node t.o⟩

/-- The nodes a payload names. -/
def names (ts : List BTriple) (n : Node) : Prop := ∃ t, t ∈ ts ∧ (t.s = .node n ∨ t.o = .node n)

/-- The fresh nodes of a request are fresh: one per blank node, and none that the payload names. -/
structure Fresh (fresh : Nat → Node) (ts : List BTriple) : Prop where
  inj : ∀ a b, fresh a = fresh b → a = b
  new : ∀ b, ¬ names ts (fresh b)

/-- **A payload without blank nodes is stored as it was sent.** -/
theorem skolemize_ground (fresh : Nat → Node) (ts : List Triple) : skolemize fresh (ts.map Triple.asPayload) = ts := by
  induction ts with
  | nil => rfl
  | cons t ts ih =>
    simp only [skolemize, List.map_cons] at ih ⊢
    rw [ih]; rfl

/-- Skolemizing keeps the terms a payload names or leaves blank apart: no two become one node. -/
theorem skolem_term_injective {fresh : Nat → Node} {ts : List BTriple} (hf : Fresh fresh ts) {a b : PTerm}
    (ha : ∀ n, a = .node n → names ts n) (hb : ∀ n, b = .node n → names ts n)
    (h : a.skolem fresh = b.skolem fresh) : a = b := by
  cases a with
  | node n =>
    cases b with
    | node m => exact congrArg PTerm.node h
    | blank c => exact absurd (ha n rfl) (by rw [show n = fresh c from h]; exact hf.new c)
  | blank c =>
    cases b with
    | node m => exact absurd (hb m rfl) (by rw [show m = fresh c from h.symm]; exact hf.new c)
    | blank d => exact congrArg PTerm.blank (hf.inj c d h)

/-- **Skolemizing keeps the payload's shape**: two triples of the payload that differ still differ afterwards. -/
theorem skolem_injective {fresh : Nat → Node} {ts : List BTriple} (hf : Fresh fresh ts) {t u : BTriple}
    (ht : t ∈ ts) (hu : u ∈ ts) (h : t.skolem fresh = u.skolem fresh) : t = u := by
  have hs : t.s = u.s :=
    skolem_term_injective hf (fun n e => ⟨t, ht, Or.inl e⟩) (fun n e => ⟨u, hu, Or.inl e⟩) (congrArg Triple.s h)
  have ho : t.o = u.o :=
    skolem_term_injective hf (fun n e => ⟨t, ht, Or.inr e⟩) (fun n e => ⟨u, hu, Or.inr e⟩) (congrArg Triple.o h)
  have hp : t.p = u.p := congrArg Triple.p h
  cases t; cases u
  simp only at hs ho hp
  subst hs; subst ho; subst hp; rfl

/-- **A `POST` of what is already there adds nothing**: sent twice, triples without blank nodes are stored once. -/
theorem post_twice_is_once (st : Store) (x : Node) (g : Graph) :
    coreGet (core (core st (.post x g)) (.post x g)) x = coreGet (core st (.post x g)) x := by
  cases h : st x with
  | none =>
    have e₁ : coreGet (core st (.post x g)) x = some g := by
      have e := core_at st (.post x g)
      show core st (.post x g) x = _
      rw [show (CoreReq.post x g).target = x from rfl] at e
      rw [e, h]; rfl
    rw [get_after_post (st := core st (.post x g)) (x := x) g e₁, e₁]
    exact congrArg some (funext fun t => propext ⟨fun h => h.elim id id, Or.inl⟩)
  | some cur =>
    have e₁ := get_after_post g h
    rw [get_after_post (st := core st (.post x g)) (x := x) g e₁, e₁]
    exact congrArg some (funext fun t => propext ⟨fun h => h.elim id Or.inr, Or.inl⟩)

/-- **A payload with a blank node, sent twice, is stored twice.** The second request skolemizes with nodes of its
own (`fresh₂`, none of them the first request's or one the payload names), so a triple with a blank node becomes a
triple the first request did not store. The store cannot tell that the two requests meant the same thing. -/
theorem blank_sent_twice_is_new {fresh₁ fresh₂ : Nat → Node} {ts : List BTriple} {t : BTriple}
    (hblank : (∃ b, t.s = .blank b) ∨ (∃ b, t.o = .blank b))
    (hapart : ∀ a b, fresh₁ a ≠ fresh₂ b) (hnew : ∀ b, ¬ names ts (fresh₂ b)) :
    t.skolem fresh₂ ∉ skolemize fresh₁ ts := by
  intro hmem
  obtain ⟨u, hu, e⟩ := List.mem_map.mp hmem
  rcases hblank with ⟨b, hb⟩ | ⟨b, hb⟩
  · have hs : u.s.skolem fresh₁ = fresh₂ b := by
      have := congrArg Triple.s e
      simpa [BTriple.skolem, hb, PTerm.skolem] using this
    cases hus : u.s with
    | node n => rw [hus] at hs; exact hnew b ⟨u, hu, Or.inl (by rw [hus]; exact congrArg PTerm.node hs)⟩
    | blank c => rw [hus] at hs; exact hapart c b hs
  · have ho : u.o.skolem fresh₁ = fresh₂ b := by
      have := congrArg Triple.o e
      simpa [BTriple.skolem, hb, PTerm.skolem] using this
    cases huo : u.o with
    | node n => rw [huo] at ho; exact hnew b ⟨u, hu, Or.inr (by rw [huo]; exact congrArg PTerm.node ho)⟩
    | blank c => rw [huo] at ho; exact hapart c b ho

end LdhHttp
