/-
A rule that closes `delegated_read_leaves` and `own_read_leaves` for a query its asker did not write. **The code does
not have it**: this file states the rule and proves what it gives and what it leaves, for the change to be decided
against.

The rule has two inputs the platform does not read today:

* the query's author: the agent who wrote it, when the platform can establish one, and nobody otherwise;
* the endpoints the deployment trusts with whatever its agents may read (`trusted`): its own dataspaces, and whichever
  others its administrator lists.

A query is run with its asker's access when the asker wrote it, or when every `SERVICE` target it names is trusted.
Any other query is run as an anonymous agent's: its own patterns read what everyone may read, and no call is
delegated. Nothing is refused, so a document's query over public data answers the same for whoever opens it.
-/
import LdhFederation.Flow

namespace LdhFederation

open LdhHttp

/-- Every `SERVICE` target of the query is trusted. -/
def allTrusted (trusted : Node → Bool) (ls : List Leg) : Bool :=
  ls.all fun l => match l with
    | .own => true
    | .service t => trusted t

/-- The agent a query is run as: its asker, if the asker wrote it or all its targets are trusted, and nobody
otherwise. -/
def effective (trusted : Node → Bool) (author asker : Option Node) (ls : List Leg) : Option Node :=
  if author = asker ∨ allTrusted trusted ls = true then asker else none

/-- A query under the rule: its own patterns answered for, and its targets marked with, the agent it is run as. -/
def ruled (W : World) (P : Platform) (M : Module) (trusted : Node → Bool) (author asker : Option Node)
    (now now' : Nat) (ls : List Leg) : List Seen × List Nat :=
  run W (caller P M (effective trusted author asker ls) now now') (effective trusted author asker ls) ls []

theorem allTrusted_mem {trusted : Node → Bool} {ls : List Leg} {t : Node} (h : allTrusted trusted ls = true)
    (ht : Leg.service t ∈ ls) : trusted t = true := by
  simp only [allTrusted, List.all_eq_true] at h
  exact h _ ht

/-- A target that saw a call is a `SERVICE` target of the query. -/
theorem seen_is_leg (W : World) (who : Node → Option Node) (asker : Option Node) :
    ∀ (ls : List Leg) (vs : List Nat) (s : Seen), s ∈ (run W who asker ls vs).1 → Leg.service s.target ∈ ls
  | [], _, s, h => by simp [run] at h
  | .own :: ls, vs, s, h => by
    simp only [run] at h
    exact List.mem_cons_of_mem _ (seen_is_leg W who asker ls _ s h)
  | .service t :: ls, vs, s, h => by
    simp only [run, List.mem_cons] at h
    rcases h with rfl | h
    · exact List.mem_cons_self _ _
    · exact List.mem_cons_of_mem _ (seen_is_leg W who asker ls _ s h)

theorem caller_anonymous (P : Platform) (M : Module) (now now' : Nat) :
    caller P M none now now' = fun _ => none := rfl

/-! ## What the rule leaves as it is -/

/-- **The asker's own query is run as today.** -/
theorem own_query_unchanged (W : World) (P : Platform) (M : Module) (trusted : Node → Bool) (asker : Option Node)
    (now now' : Nat) (ls : List Leg) :
    ruled W P M trusted asker asker now now' ls = run W (caller P M asker now now') asker ls [] := by
  simp [ruled, effective]

/-- **A query among trusted endpoints is run as today**, whoever wrote it: an assistant's query across the
deployment's own dataspaces is delegated as the person it answers. -/
theorem trusted_query_unchanged (W : World) (P : Platform) (M : Module) {trusted : Node → Bool}
    (author asker : Option Node) (now now' : Nat) {ls : List Leg} (h : allTrusted trusted ls = true) :
    ruled W P M trusted author asker now now' ls = run W (caller P M asker now now') asker ls [] := by
  simp [ruled, effective, h]

/-- **An anonymous asker's query is run as today.** -/
theorem anonymous_query_unchanged (W : World) (P : Platform) (M : Module) (trusted : Node → Bool)
    (author : Option Node) (now now' : Nat) (ls : List Leg) :
    ruled W P M trusted author none now now' ls = run W (caller P M none now now') none ls [] := by
  simp only [ruled, effective]
  split <;> rfl

/-! ## What the rule gives -/

/-- **An endpoint that is not trusted is sent only what an anonymous query sends.** If a query its asker did not
write calls an endpoint outside the trusted ones, the whole query was run as an anonymous agent's: every call
anonymous, and every value from what everyone may read. What the asker may read, in the asking dataspace or in any
other, reaches no such endpoint, and none is told who opened the document. -/
theorem untrusted_sees_anonymous_run {W : World} {P : Platform} {M : Module} {trusted : Node → Bool}
    {author asker : Option Node} {now now' : Nat} {ls : List Leg} {s : Seen} (hne : author ≠ asker)
    (hs : s ∈ (ruled W P M trusted author asker now now' ls).1) (hu : trusted s.target = false) :
    ruled W P M trusted author asker now now' ls = run W (fun _ => none) none ls [] := by
  by_cases hall : allTrusted trusted ls = true
  · have := allTrusted_mem hall (seen_is_leg W _ _ ls [] s hs)
    rw [hu] at this; cases this
  · simp [ruled, effective, hne, hall, caller_anonymous]

/-- Every call of an anonymous run is anonymous. -/
theorem run_anonymous_caller (W : World) : ∀ (ls : List Leg) (vs : List Nat) (s : Seen),
    s ∈ (run W (fun _ => none) none ls vs).1 → s.caller = none
  | [], _, s, h => by simp [run] at h
  | .own :: ls, vs, s, h => by
    simp only [run] at h
    exact run_anonymous_caller W ls _ s h
  | .service t :: ls, vs, s, h => by
    simp only [run, List.mem_cons] at h
    rcases h with rfl | h
    · rfl
    · exact run_anonymous_caller W ls _ s h

/-- **A delegated call is of the asker's own query or goes to a trusted endpoint.** -/
theorem delegated_own_or_trusted {W : World} {P : Platform} {M : Module} {trusted : Node → Bool}
    {author asker : Option Node} {now now' : Nat} {ls : List Leg} {s : Seen}
    (hs : s ∈ (ruled W P M trusted author asker now now' ls).1) (hc : s.caller ≠ none) :
    author = asker ∨ trusted s.target = true := by
  by_cases ha : author = asker
  · exact Or.inl ha
  · by_cases hu : trusted s.target = true
    · exact Or.inr hu
    · have hu' : trusted s.target = false := by simpa using hu
      have h := untrusted_sees_anonymous_run ha hs hu'
      rw [h] at hs
      exact absurd (run_anonymous_caller W ls [] s hs) hc

/-! ## The counterexamples, under the rule -/

section Closed

private def dep : Deployment := ⟨fun _ => false, fun _ => false, fun _ => false, fun _ => false, fun _ => true, fun _ => false⟩

private def modl : Module := ⟨.ready 7, fun t => t == .iri 10⟩

private def world : World :=
  ⟨fun c => if c = some (.iri 1) then [41] else [],
   fun t c _ => if t = .iri 10 ∧ c = some (.iri 1) then [42] else []⟩

/-- The deployment trusts the guarded endpoint `iri 10` and not `iri 11`. -/
private def trusted : Node → Bool := fun t => t == .iri 10

/-- **Both counterexamples are closed for a query its asker did not write.** Written by `iri 2` and run by `iri 1`:
the query that names the guarded endpoint and then the other sends the other nothing, and neither is told who asked;
the query over the asking dataspace's own data sends the other nothing. Written by `iri 1`, both run as today: where
the asker's own query sends what the asker may read is the asker's act. -/
theorem foreign_query_closed :
    (ruled world ⟨dep, some 7⟩ modl trusted (some (.iri 2)) (some (.iri 1)) 0 1
        [.service (.iri 10), .service (.iri 11)]).1 = [⟨.iri 10, none, []⟩, ⟨.iri 11, none, []⟩] ∧
    (ruled world ⟨dep, some 7⟩ modl trusted (some (.iri 2)) (some (.iri 1)) 0 1
        [.own, .service (.iri 11)]).1 = [⟨.iri 11, none, []⟩] ∧
    (ruled world ⟨dep, some 7⟩ modl trusted (some (.iri 1)) (some (.iri 1)) 0 1
        [.service (.iri 10), .service (.iri 11)]).1 = [⟨.iri 10, some (.iri 1), []⟩, ⟨.iri 11, none, [42]⟩] := by
  refine ⟨by decide, by decide, by decide⟩

/-- **A trusted endpoint is still sent what the asker may read**, in a query the asker did not write: that is what
trusting it means. Whoever may write queries and operates a trusted endpoint receives what its openers may read, so
the trusted endpoints are those whose operators the deployment trusts with that. -/
theorem trusted_endpoint_is_sent :
    (ruled world ⟨dep, some 7⟩ modl trusted (some (.iri 2)) (some (.iri 1)) 0 1 [.own, .service (.iri 10)]).1 =
      [⟨.iri 10, some (.iri 1), [41]⟩] := by
  decide

end Closed

end LdhFederation
