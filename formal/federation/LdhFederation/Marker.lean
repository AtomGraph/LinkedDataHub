/-
The platform's side of a federated query: which `SERVICE` targets a query may name, and the marker the platform
writes on each so the store can call it on behalf of the agent who asked.

The store runs `SERVICE` itself and knows nobody. So before the query goes to it, `ServiceTargets` decides
every target (a variable, an internal address and a dataspace named other than by its endpoint are `400`), removes
whatever marker the query's author wrote, and with delegation on and an agent authenticated writes its own on every
`https` target: the agent's WebID, an expiry and the secretary's signature over the target, the agent and the expiry.
-/
import LdhAuth

namespace LdhFederation

open LdhHttp

/-- A signature, symbolically: the key it was made with and the target, agent and expiry it is over
(`ServiceDelegation.canonical`). That nothing else verifies is the model's assumption on `SHA256withRSA`. -/
structure Sig where
  key : Nat
  target : Node
  agent : Node
  expires : Nat
  deriving DecidableEq, Repr

/-- A parameter of a `SERVICE` IRI whose name starts with `ldh-`: one of the marker's three, or anything else
(an unknown name, an expiry that is not a number, an agent that is not a URI, a signature that is not base64url). -/
inductive Param where
  | onBehalfOf (a : Node)
  | expires (e : Nat)
  | signature (s : Sig)
  | bad
  deriving DecidableEq, Repr

/-- A `SERVICE` IRI as both sides read it: the IRI without its `ldh-` parameters, every other parameter kept as
written, and the `ldh-` parameters in their order. -/
structure Iri where
  target : Node
  marker : List Param
  deriving DecidableEq, Repr

/-- `ServiceDelegation.strip`: the IRI without the marker's parameters. -/
def strip (i : Iri) : Iri := ⟨i.target, []⟩

/-- `ServiceDelegation.mark`: the target with the agent, the expiry and the signature of the key over them. -/
def mark (t a : Node) (expires key : Nat) : Iri :=
  ⟨t, [.onBehalfOf a, .expires expires, .signature ⟨key, t, a, expires⟩]⟩

/-- What `ServiceTargets` asks of the deployment about a target, its query string aside. -/
structure Deployment where
  /-- `matchMount`: the URI is mounted on this deployment (`lds:Mount`). -/
  mounted : Node → Bool
  /-- The URI belongs to a dataspace of this deployment. -/
  dataspace : Node → Bool
  /-- The URI is that dataspace's SPARQL endpoint, `<base>sparql`. -/
  endpoint : Node → Bool
  /-- `isOnDomain`: the host is the deployment's or a subdomain of it. -/
  onDomain : Node → Bool
  https : Node → Bool
  /-- `URLValidator.validateRemote` refuses the URI: an address on the deployment's own network or loopback. -/
  internal : Node → Bool
  /-- The URI, its query string aside, is an endpoint the deployment lists as trusted with what its agents may read
  (`SERVICE_TRUSTED_ENDPOINTS`). -/
  listed : Node → Bool

/-- Why a target is refused. Each is `400`, `SILENT` or not. -/
inductive Refusal where
  /-- A target that is a variable cannot be decided before the query runs. -/
  | variable
  /-- A dataspace of this deployment named other than by its SPARQL endpoint. -/
  | notEndpoint
  /-- An internal address, which the store would read past every access rule. -/
  | internal
  deriving DecidableEq, Repr

def Refusal.code : Refusal → Nat
  | _ => 400

/-- The checks of `ServiceTargets.target`, in their order: a mounted URI is accepted; a dataspace only by its
endpoint; an `https` target on the deployment's domain is reached through the front door and is not validated; any
other must not be internal. -/
def refusal (D : Deployment) (t : Node) : Option Refusal :=
  if D.mounted t then none
  else if D.dataspace t then (if D.endpoint t then none else some .notEndpoint)
  else if D.onDomain t && D.https t then none
  else if D.internal t then some .internal
  else none

/-- `ServiceTargets.isTrusted`: a mounted URI or a dataspace of this deployment, each behind its own access rule, or an
endpoint the deployment lists. -/
def trustedTarget (D : Deployment) (t : Node) : Bool := D.mounted t || D.dataspace t || D.listed t

/-- A `SERVICE` target as a query names it. -/
inductive Service where
  | var
  | iri (i : Iri)

/-- `MARKER_TTL`, in seconds. -/
def ttl : Nat := 300

/-- The platform, for one query. -/
structure Platform where
  dep : Deployment
  /-- The secretary's private key; `none` with `SERVICE_DELEGATION` off. -/
  key : Option Nat

/-- What the store is given to call for an accepted target: the platform's marker on an `https` target when there is
an agent and a key, and the bare target otherwise. Nothing of the IRI's own marker is read. -/
def marked (P : Platform) (asker : Option Node) (now : Nat) (t : Node) : Iri :=
  match asker, P.key with
  | some a, some k => if P.dep.https t then mark t a (now + ttl) k else ⟨t, []⟩
  | _, _ => ⟨t, []⟩

/-- `ServiceTargets.target`: the refusal, or what the store is to call. `asker` is the agent the request was
authenticated as, `none` for an anonymous one. -/
def target (P : Platform) (asker : Option Node) (now : Nat) : Service → Except Refusal Iri
  | .var => .error .variable
  | .iri i =>
    match refusal P.dep i.target with
    | some r => .error r
    | none => .ok (marked P asker now i.target)

/-! ## What the platform refuses -/

/-- **A variable target is refused.** -/
theorem variable_refused (P : Platform) (asker : Option Node) (now : Nat) :
    target P asker now .var = .error .variable := rfl

/-- **An internal address is refused**, unless it is mounted, a dataspace's, or an `https` target on the deployment's
own domain, which is reached through the front door and never at the address its name has inside. -/
theorem internal_refused {P : Platform} {asker : Option Node} {now : Nat} {i : Iri}
    (hm : P.dep.mounted i.target = false) (hd : P.dep.dataspace i.target = false)
    (ho : (P.dep.onDomain i.target && P.dep.https i.target) = false) (hi : P.dep.internal i.target = true) :
    target P asker now (.iri i) = .error .internal := by
  simp [target, refusal, hm, hd, ho, hi]

/-- **A dataspace is federated through its endpoint only.** Any other URI of a dataspace of this deployment, not
mounted, is refused: the endpoint is the door that guards it. -/
theorem dataspace_by_endpoint_only {P : Platform} {asker : Option Node} {now : Nat} {i : Iri}
    (hm : P.dep.mounted i.target = false) (hd : P.dep.dataspace i.target = true)
    (he : P.dep.endpoint i.target = false) : target P asker now (.iri i) = .error .notEndpoint := by
  simp [target, refusal, hm, hd, he]

/-- **A mounted URI is accepted**, whatever else the deployment says of it: it is behind the dataspace's own access
rule, which the call meets on the asker's behalf. -/
theorem mounted_accepted {P : Platform} {asker : Option Node} {now : Nat} {i : Iri}
    (hm : P.dep.mounted i.target = true) :
    target P asker now (.iri i) = .ok (marked P asker now i.target) := by
  simp [target, refusal, hm]

/-! ## What the platform writes -/

/-- **A marker the query's author wrote is inert.** The decision and the marker written are the same whatever
`ldh-` parameters the query put on the IRI. -/
theorem author_marker_inert (P : Platform) (asker : Option Node) (now : Nat) (i : Iri) :
    target P asker now (.iri i) = target P asker now (.iri (strip i)) := rfl

/-- **The platform names the asker and no one else.** What the store is given carries no marker, or the platform's
own: the agent the request was authenticated as, on an `https` target, signed with the secretary's key, expiring
`ttl` seconds on. -/
theorem marked_cases (P : Platform) (asker : Option Node) (now : Nat) (t : Node) :
    marked P asker now t = ⟨t, []⟩ ∨
      ∃ a k, asker = some a ∧ P.key = some k ∧ P.dep.https t = true ∧ marked P asker now t = mark t a (now + ttl) k := by
  unfold marked
  rcases asker with _ | a
  · exact Or.inl rfl
  rcases hk : P.key with _ | k
  · exact Or.inl rfl
  cases hh : P.dep.https t
  · exact Or.inl (by simp)
  · exact Or.inr ⟨a, k, rfl, rfl, rfl, by simp⟩

/-- **An anonymous query is not marked.** -/
theorem anonymous_unmarked (P : Platform) (now : Nat) (t : Node) : marked P none now t = ⟨t, []⟩ := rfl

/-- **With delegation off, nothing is marked.** -/
theorem delegation_off_unmarked {P : Platform} (h : P.key = none) (asker : Option Node) (now : Nat) (t : Node) :
    marked P asker now t = ⟨t, []⟩ := by
  unfold marked
  rcases asker with _ | a
  · rfl
  · simp [h]

/-- **A target that is not `https` is not marked**: the agent's WebID and the signature never travel in the clear. -/
theorem plain_http_unmarked {P : Platform} {t : Node} (h : P.dep.https t = false) (asker : Option Node) (now : Nat) :
    marked P asker now t = ⟨t, []⟩ := by
  rcases marked_cases P asker now t with h' | ⟨_, _, _, _, hh, _⟩
  · exact h'
  · rw [h] at hh; cases hh

end LdhFederation
