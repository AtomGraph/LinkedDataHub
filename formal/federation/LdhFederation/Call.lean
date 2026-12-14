/-
The store's side of a federated query: the Fuseki module that makes a marked `SERVICE` call on behalf of its agent.

`DelegatingServiceExecutor` sits in Jena's `SERVICE` chain. An IRI with no marker is called as before, with no
credentials. A marked one is checked against the secretary's key and its expiry, and a forged, partial or expired
marker fails the query. Then the target is asked, by an anonymous handshake, whether it wants a client certificate:
if it does, the call is made as the secretary with `On-Behalf-Of` naming the agent; if it does not, anonymously.
-/
import LdhFederation.Marker

namespace LdhFederation

open LdhHttp

/-- A marker as the module reads it off an IRI (`ServiceDelegation.Marked`). -/
structure Marker where
  target : Node
  agent : Node
  expires : Nat
  sig : Sig
  deriving DecidableEq, Repr

/-- The last value of each of the marker's parameters: the loop of `ServiceDelegation.parse` overwrites. -/
def agentOf (ps : List Param) : Option Node :=
  ps.foldl (fun acc p => match p with | .onBehalfOf a => some a | _ => acc) none

def expiresOf (ps : List Param) : Option Nat :=
  ps.foldl (fun acc p => match p with | .expires e => some e | _ => acc) none

def sigOf (ps : List Param) : Option Sig :=
  ps.foldl (fun acc p => match p with | .signature s => some s | _ => acc) none

inductive Parsed where
  /-- No `ldh-` parameter: the call is not the module's. -/
  | unmarked
  /-- An unknown or malformed parameter, or some of the three without the others. -/
  | refused
  | marker (m : Marker)

/-- `ServiceDelegation.parse`. -/
def parse (i : Iri) : Parsed :=
  match i.marker with
  | [] => .unmarked
  | p :: ps =>
    if Param.bad ∈ p :: ps then .refused
    else match agentOf (p :: ps), expiresOf (p :: ps), sigOf (p :: ps) with
      | some a, some e, some s => .marker ⟨i.target, a, e, s⟩
      | _, _, _ => .refused

/-- `ServiceDelegation.verify`: not expired, and signed with the key over this target, agent and expiry. -/
def verify (m : Marker) (key now : Nat) : Bool :=
  decide (now < m.expires) && decide (m.sig = ⟨key, m.target, m.agent, m.expires⟩)

/-- The secretary's key as the module has it. -/
inductive Keys where
  /-- No keystore configured: every marker is dropped before the call. -/
  | unconfigured
  /-- Configured but not readable yet (the platform makes the keystore, and starts after the store). -/
  | notReady
  | ready (key : Nat)

structure Module where
  keys : Keys
  /-- `Routes.asksForCertificate`: the target's server asks for a client certificate, as an anonymous handshake
  found, remembered per origin for ten minutes. -/
  asks : Node → Bool

/-- What becomes of one `SERVICE` call. -/
inductive Call where
  /-- `QueryExecException`: the query fails, `SILENT` or not. -/
  | failed
  /-- Jena's own call: no certificate, no `On-Behalf-Of`. -/
  | anonymous (t : Node)
  /-- The secretary's certificate, and `On-Behalf-Of` naming the agent. -/
  | delegated (t a : Node)
  deriving DecidableEq, Repr

/-- `DelegatingServiceExecutor.createExecution`, in its order of checks. -/
def exec (M : Module) (now : Nat) (i : Iri) : Call :=
  match parse i with
  | .unmarked => .anonymous i.target
  | .refused => .failed
  | .marker m =>
    match M.keys with
    | .notReady => .failed
    | .unconfigured => .anonymous m.target
    | .ready k =>
      if verify m k now then (if M.asks m.target then .delegated m.target m.agent else .anonymous m.target)
      else .failed

/-! ## Parsing -/

theorem parse_unmarked (t : Node) : parse ⟨t, []⟩ = .unmarked := rfl

theorem parse_mark (t a : Node) (e k : Nat) : parse (mark t a e k) = .marker ⟨t, a, e, ⟨k, t, a, e⟩⟩ := by
  simp [parse, mark, agentOf, expiresOf, sigOf]

private theorem sigOf_foldl_mem {ps : List Param} {acc : Option Sig} {s : Sig}
    (h : ps.foldl (fun acc p => match p with | .signature s => some s | _ => acc) acc = some s) :
    acc = some s ∨ Param.signature s ∈ ps := by
  induction ps generalizing acc with
  | nil => exact Or.inl h
  | cons p ps ih =>
    simp only [List.foldl_cons] at h
    rcases ih h with h' | h'
    · cases p with
      | signature s' =>
        simp only [Option.some.injEq] at h'
        subst h'
        exact Or.inr (List.mem_cons_self _ _)
      | onBehalfOf a => exact Or.inl h'
      | expires e => exact Or.inl h'
      | bad => exact Or.inl h'
    · exact Or.inr (List.mem_cons_of_mem _ h')

/-- A signature the module reads is one the IRI carries. -/
theorem sigOf_mem {ps : List Param} {s : Sig} (h : sigOf ps = some s) : Param.signature s ∈ ps := by
  rcases sigOf_foldl_mem h with h' | h'
  · cases h'
  · exact h'

/-! ## What the module guarantees of any query the store is sent -/

/-- **A delegated call was signed for.** Whatever sent the store the query, a call made as the secretary on behalf
of an agent had an IRI carrying the signature of the module's key over that target, that agent and an expiry still
ahead, and its target asked for a certificate. Anything that can reach the store can write the parameters; only a
holder of the key can write that one. -/
theorem delegated_signed {M : Module} {now : Nat} {i : Iri} {t a : Node} (h : exec M now i = .delegated t a) :
    ∃ k e, M.keys = .ready k ∧ now < e ∧ M.asks t = true ∧ t = i.target ∧ Param.signature ⟨k, t, a, e⟩ ∈ i.marker := by
  unfold exec at h
  rcases hi : i.marker with _ | ⟨p, ps⟩
  · simp [parse, hi] at h
  · simp only [parse, hi] at h
    by_cases hb : Param.bad ∈ p :: ps
    · rw [if_pos hb] at h; cases h
    rw [if_neg hb] at h
    rcases ha : agentOf (p :: ps) with _ | a'
    · simp [ha] at h
    rcases he : expiresOf (p :: ps) with _ | e
    · simp [ha, he] at h
    rcases hs : sigOf (p :: ps) with _ | s
    · simp [ha, he, hs] at h
    simp only [ha, he, hs] at h
    rcases hk : M.keys with _ | _ | k
    · simp [hk] at h
    · simp [hk] at h
    try simp only [hk] at h
    by_cases hv : verify ⟨i.target, a', e, s⟩ k now = true
    · simp only [hv, if_true] at h
      by_cases hq : M.asks i.target = true
      · simp only [hq, if_true, Call.delegated.injEq] at h
        obtain ⟨rfl, rfl⟩ := h
        simp only [verify, Bool.and_eq_true, decide_eq_true_eq] at hv
        obtain ⟨hlt, rfl⟩ := hv
        exact ⟨k, e, rfl, hlt, hq, rfl, sigOf_mem hs⟩
      · simp [hq] at h
    · simp [hv] at h

/-- **A target that does not ask is not told.** No call to it is delegated, whatever the IRI: the agent is not
announced to an endpoint that does not ask who is calling. -/
theorem not_told_unless_asked {M : Module} {t : Node} (h : M.asks t = false) (now : Nat) (i : Iri) (a : Node) :
    exec M now i ≠ .delegated t a := by
  intro hd
  obtain ⟨_, _, _, _, hq, _, _⟩ := delegated_signed hd
  rw [h] at hq; cases hq

/-- **Without a keystore, nothing is delegated**, and nothing is refused for its signature: the marker is dropped. -/
theorem unconfigured_never_delegates {M : Module} (h : M.keys = .unconfigured) (now : Nat) (i : Iri) (t a : Node) :
    exec M now i ≠ .delegated t a := by
  intro hd
  obtain ⟨_, _, hk, _⟩ := delegated_signed hd
  rw [h] at hk; cases hk

/-- **An unmarked call is anonymous.** -/
theorem unmarked_anonymous (M : Module) (now : Nat) (t : Node) : exec M now ⟨t, []⟩ = .anonymous t := rfl

/-! ## The platform's query, at the store -/

/-- **A delegated call names the asker.** Of a query that came through the platform, a call made on behalf of an
agent is to the target the query named, which is `https` and asked for a certificate, and the agent is the one the
platform authenticated the query's request as. The module's key plays no part in that: the platform wrote the name. -/
theorem delegated_is_asker {P : Platform} {M : Module} {asker : Option Node} {now now' : Nat} {t t' a : Node}
    (h : exec M now' (marked P asker now t) = .delegated t' a) :
    asker = some a ∧ t' = t ∧ M.asks t = true ∧ P.dep.https t = true := by
  rcases marked_cases P asker now t with hm | ⟨a₀, k, ha, _, hh, hm⟩
  · rw [hm, unmarked_anonymous] at h; cases h
  · rw [hm] at h
    obtain ⟨k', e, _, _, hq, ht, hsig⟩ := delegated_signed h
    simp only [mark] at ht hsig
    subst ht
    simp only [List.mem_cons, List.mem_singleton, Param.signature.injEq, Sig.mk.injEq, List.not_mem_nil,
      or_false, reduceCtorEq, false_or] at hsig
    obtain ⟨_, _, rfl, _⟩ := hsig
    exact ⟨ha, rfl, hq, hh⟩

/-- **An anonymous query's calls are anonymous.** -/
theorem anonymous_asker_anonymous (P : Platform) (M : Module) (now now' : Nat) (t : Node) :
    exec M now' (marked P none now t) = .anonymous t := rfl

/-- **The platform's marker is honoured while it holds.** With the module holding the key the platform signs with,
an authenticated agent's call to an `https` target, made before the marker expires, is delegated as that agent if
the target asks for a certificate, and anonymous if it does not. Any `https` server that asks is told who asked. -/
theorem platform_call {P : Platform} {M : Module} {a t : Node} {k now now' : Nat} (hk : P.key = some k)
    (hm : M.keys = .ready k) (hh : P.dep.https t = true) (hn : now' < now + ttl) :
    exec M now' (marked P (some a) now t) = if M.asks t then .delegated t a else .anonymous t := by
  simp [marked, hk, hh, exec, parse_mark, hm, verify, hn]

/-- **A marker expires.** A call made `ttl` seconds or more after the platform marked it fails the query. -/
theorem marker_expires {P : Platform} {M : Module} {a t : Node} {k now now' : Nat} (hk : P.key = some k)
    (hm : M.keys = .ready k) (hh : P.dep.https t = true) (hn : now + ttl ≤ now') :
    exec M now' (marked P (some a) now t) = .failed := by
  have : ¬ now' < now + ttl := Nat.not_lt.mpr hn
  simp [marked, hk, hh, exec, parse_mark, hm, verify, this]

/-- **Another key's marker fails the query.** A store whose module holds a different key than the one the marker was
signed with refuses it: one deployment's platform cannot have another's store call on an agent's behalf. -/
theorem other_key_fails {P : Platform} {M : Module} {a t : Node} {k k' now now' : Nat} (hk : P.key = some k)
    (hm : M.keys = .ready k') (hne : k' ≠ k) (hh : P.dep.https t = true) :
    exec M now' (marked P (some a) now t) = .failed := by
  have : ¬ k = k' := fun h => hne h.symm
  simp [marked, hk, hh, exec, parse_mark, hm, verify, this]

end LdhFederation
