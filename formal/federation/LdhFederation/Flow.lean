/-
What each endpoint of a federated query is sent.

Delegation settles who a `SERVICE` call is made as. It does not settle whose query it is. A query is asked by the
agent whose request carries it, and that agent need not have written it: a view or a chart in a document runs its
query for whoever opens the document, and so does a query an assistant wrote for the person it answers. This file is
the engine, run with one agent's access; which agent that is, the platform decides (`Rule.lean`).

The engine evaluates a group's legs in order and calls a `SERVICE` once per solution of what precedes it, with that
solution's values in the query it sends. So what an earlier leg returned to the asker is sent to every later target.
That is the model's assumption on ARQ, taken here in its coarsest form: a leg is sent every value before it.
-/
import LdhFederation.Door

namespace LdhFederation

open LdhHttp

/-- A leg of a query: the asking dataspace's own patterns, or a `SERVICE`. -/
inductive Leg where
  | own
  | service (t : Node)

/-- The data a query can reach. -/
structure World where
  /-- What the asking dataspace's own patterns give an agent: the graphs the agent may read there. -/
  own : Option Node → List Nat
  /-- What a target returns to the caller its door admitted, for a call carrying the values. -/
  answer : Node → Option Node → List Nat → List Nat

/-- What a target's operator sees of one call: who it was made as, and the values it carried. -/
structure Seen where
  target : Node
  caller : Option Node
  values : List Nat
  deriving DecidableEq, Repr

/-- Who a call to a target is made as: the agent the store delegates, when it delegates, and nobody otherwise. This
is the most a target's door admits (`service_as_asker`). -/
def caller (P : Platform) (M : Module) (asker : Option Node) (now now' : Nat) (t : Node) : Option Node :=
  match exec M now' (marked P asker now t) with
  | .delegated _ a => some a
  | _ => none

/-- A query's legs in order, from the values so far: what each target saw, and the values at the end. -/
def run (W : World) (who : Node → Option Node) (asker : Option Node) : List Leg → List Nat → List Seen × List Nat
  | [], vs => ([], vs)
  | .own :: ls, vs => run W who asker ls (vs ++ W.own asker)
  | .service t :: ls, vs =>
    let r := run W who asker ls (vs ++ W.answer t (who t) vs)
    (⟨t, who t, vs⟩ :: r.1, r.2)

/-- **A call is made as the asker or as nobody.** -/
theorem caller_cases (P : Platform) (M : Module) (asker : Option Node) (now now' : Nat) (t : Node) :
    caller P M asker now now' t = asker ∨ caller P M asker now now' t = none := by
  unfold caller
  split
  · rename_i t' a h
    exact Or.inl (delegated_is_asker h).1.symm
  · exact Or.inr rfl

/-- **A later `SERVICE` is sent what an earlier one returned.** -/
theorem later_leg_sees_earlier (W : World) (who : Node → Option Node) (asker : Option Node) (t₁ t₂ : Node) :
    (run W who asker [.service t₁, .service t₂] []).1 =
      [⟨t₁, who t₁, []⟩, ⟨t₂, who t₂, W.answer t₁ (who t₁) []⟩] := by
  simp [run]

/-- **A `SERVICE` is sent what the asker may read in the asking dataspace.** No delegation is involved: the own
patterns are answered for the asker by the dataspace's own access rule. -/
theorem own_data_reaches_service (W : World) (who : Node → Option Node) (asker : Option Node) (t : Node) :
    (run W who asker [.own, .service t] []).1 = [⟨t, who t, W.own asker⟩] := by
  simp [run]

/-- **A query with a single `SERVICE` and nothing before it sends no data.** -/
theorem single_service_sends_nothing (W : World) (who : Node → Option Node) (asker : Option Node) (t : Node) :
    (run W who asker [.service t] []).1 = [⟨t, who t, []⟩] := by
  simp [run]

/-! ## A query its asker did not write -/

section Counterexample

/-- The asker `iri 1`; a guarded endpoint `iri 10`, which asks for a certificate; another endpoint `iri 11`, which
asks nothing. -/
private def dep : Deployment :=
  ⟨fun _ => false, fun _ => false, fun _ => false, fun _ => false, fun _ => true, fun _ => false, fun t => t == .iri 10⟩

private def modl : Module := ⟨.ready 7, fun t => t == .iri 10⟩

/-- `iri 10` gives the value `42` to `iri 1` and to no one else. -/
private def world : World :=
  ⟨fun _ => [], fun t c _ => if t = .iri 10 ∧ c = some (.iri 1) then [42] else []⟩

private def query : List Leg := [.service (.iri 10), .service (.iri 11)]

/-- **Run with its asker's access, a query the asker did not write carries their reading out.** The endpoint `iri 10` returns `42` to the agent
`iri 1` alone. A query naming it and then a second endpoint, run by `iri 1`, sends `42` to the second, which was not
told who asked and whose operator may be anyone, the query's author included. With delegation off the first endpoint
is called anonymously, returns nothing, and nothing is sent on: delegation is what extends the reach of such a query
from the asking dataspace to every dataspace that admits the asker. This is why the platform does not run such a
query with its asker's access (`Rule.lean`, `foreign_query_closed`). -/
theorem delegated_read_leaves :
    (∀ c vs, c ≠ some (.iri 1) → world.answer (.iri 10) c vs = []) ∧
    (run world (caller ⟨dep, some 7⟩ modl (some (.iri 1)) 0 1) (some (.iri 1)) query []).1 =
      [⟨.iri 10, some (.iri 1), []⟩, ⟨.iri 11, none, [42]⟩] ∧
    (run world (caller ⟨dep, none⟩ modl (some (.iri 1)) 0 1) (some (.iri 1)) query []).1 =
      [⟨.iri 10, none, []⟩, ⟨.iri 11, none, []⟩] := by
  refine ⟨?_, by decide, by decide⟩
  intro c vs hc
  simp [world, hc]

/-- The asking dataspace gives `iri 1` the value `42`, and an anonymous agent nothing. -/
private def ownWorld : World := ⟨fun c => if c = some (.iri 1) then [42] else [], fun _ _ _ => []⟩

/-- **The asking dataspace's own data leaves the same way, with delegation off.** What only `iri 1` may read there
is sent to the `SERVICE` target of a query `iri 1` runs. -/
theorem own_read_leaves :
    ownWorld.own none = [] ∧
    (run ownWorld (caller ⟨dep, none⟩ modl (some (.iri 1)) 0 1) (some (.iri 1)) [.own, .service (.iri 11)] []).1 =
      [⟨.iri 11, none, [42]⟩] := by
  refine ⟨by decide, by decide⟩

end Counterexample

end LdhFederation
