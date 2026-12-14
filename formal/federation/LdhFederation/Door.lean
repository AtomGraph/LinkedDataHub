/-
The other end of a federated query: the door a `SERVICE` call arrives at, when it is a dataspace's endpoint.

A delegated call is a request like the Linked Data proxy's delegated write: the secretary's certificate, which the
target's front door asked for, and `On-Behalf-Of` naming the agent. The target's own filter chain
(`LdhAuth.authenticate`) establishes the agent, by dereferencing the secretary's WebID and the agent's, and the
target's own authorization decides. So a dataspace is guarded by its own door whichever dataspace, of this deployment
or another, the query was asked at.
-/
import LdhFederation.Call

namespace LdhFederation

open LdhHttp LdhAuth

/-- The request a delegated call arrives as: through the target's proxy, with the secretary's certificate,
`On-Behalf-Of` naming the agent, and no cookie (the store has none to send). -/
def delegatedRequest (secretary : Cert) (a path : Node) : Request := ⟨true, some secretary, .uri a, none, path⟩

/-- The request an anonymous call arrives as. -/
def anonymousRequest (path : Node) : Request := ⟨true, none, .none, none, path⟩

/-- Without a cookie, no ID token filter sets an agent. -/
theorem tokens_none (env : Env) (tc : TokenCache) (path : Node) :
    ∀ pvs : List Provider, tokens env tc path none pvs = .anon
  | [] => rfl
  | pv :: pvs => by
    unfold tokens
    split
    · exact tokens_none env tc path pvs
    · rfl

/-- **An anonymous call is anonymous at the door.** -/
theorem anonymous_call_anonymous (env : Env) (s : State) (path : Node) :
    (authenticate env s (anonymousRequest path)).1 = .ok none := by
  simp [authenticate, anonymousRequest, webid, tokens_none]

/-- **The door admits a delegated call as the agent it names, or as nobody.** Never as the secretary, and never as
another agent: the agent's own document must say the secretary `acl:delegates` it (`LdhAuth.webid_sound`), and a
certificate that gives no identity leaves the call anonymous, there being no cookie for the ID token filters. -/
theorem door_sound {env : Env} {s : State} {sec : Cert} {a path : Node} {x : Option Node}
    (h : (authenticate env s (delegatedRequest sec a path)).1 = .ok x) : x = some a ∨ x = none := by
  unfold authenticate at h
  simp only [delegatedRequest, if_true] at h
  split at h
  · rename_i a' c hw
    simp only [Except.ok.injEq] at h
    have : a' = a := obo_acts_as_principal (by rw [hw])
    exact Or.inl (by rw [← h, this])
  · cases h
  · rename_i c hw
    simp only [tokens_none] at h
    simp only [Except.ok.injEq] at h
    exact Or.inr h.symm

/-- **A delegated agent is admitted.** When the secretary's certificate authenticates at the target and the agent's
document, as the target reads it, says the secretary delegates it, the call is the agent's. Signing up and the first
OAuth login both write that statement into the agent's document, so an agent who logged in with an ID token and holds
no key is admitted like one with a certificate. -/
theorem door_complete {env : Env} {s : State} {sec : Cert} {w a path : Node} {d dp : Doc}
    (hv : sec.valid = true) (hw : sec.webID = some w) (hi : env.web.internal w = false)
    (hd : loadWebID env.V env.web s.webids w = .ok d) (hk : keyMatch env.V d w sec.key = true)
    (hp : env.web.internal a = false) (hdp : loadWebID env.V env.web (s.webids.put w d) a = .ok dp)
    (hdel : Delegates env.V dp w a) :
    (authenticate env s (delegatedRequest sec a path)).1 = .ok (some a) := by
  simp [authenticate, delegatedRequest, obo_complete hv hw hi hd hk hp hdp hdel]

/-- **An agent enrolled by a login is admitted.** The delegation is no premise for an agent the platform enrolled:
signing up and the first OAuth login write it into the agent's document (`LdhAuth.enrolment`), so the door admits the
agent whenever the document it reads for the agent holds what enrolling wrote. That the document a dereference
returns is the graph the login wrote is the graph store's to keep. -/
theorem enrolled_agent_admitted {env : Env} {s : State} {sec : Cert} {w a path : Node} {d dp : Doc}
    (hv : sec.valid = true) (hw : sec.webID = some w) (hi : env.web.internal w = false)
    (hd : loadWebID env.V env.web s.webids w = .ok d) (hk : keyMatch env.V d w sec.key = true)
    (hp : env.web.internal a = false) (hdp : loadWebID env.V env.web (s.webids.put w d) a = .ok dp)
    (he : ∀ t ∈ enrolment env.V w a, t ∈ dp) :
    (authenticate env s (delegatedRequest sec a path)).1 = .ok (some a) :=
  door_complete hv hw hi hd hk hp hdp (enrolled_delegates he)

/-! ## From the asking dataspace to the target's door -/

/-- **A `SERVICE` call is admitted as the asker, or as nobody.** For a query that came through the platform: whatever
the target's door establishes for a call the store delegated, it is the agent the asking dataspace authenticated the
query's request as, or anonymous. How that agent was established there (a certificate, a delegate's with
`On-Behalf-Of`, an ID token) is no part of it: the asker is an agent's URI by then. -/
theorem service_as_asker {P : Platform} {M : Module} {asker : Option Node} {now now' : Nat} {t t' a : Node}
    {env : Env} {s : State} {sec : Cert} {path : Node} {x : Option Node}
    (hc : exec M now' (marked P asker now t) = .delegated t' a)
    (hx : (authenticate env s (delegatedRequest sec a path)).1 = .ok x) : (x = asker ∨ x = none) ∧ t' = t := by
  obtain ⟨ha, ht, _, _⟩ := delegated_is_asker hc
  rcases door_sound hx with h | h
  · exact ⟨Or.inl (by rw [h, ha]), ht⟩
  · exact ⟨Or.inr h, ht⟩

/-- **A `SERVICE` call gets what the asker gets directly.** A delegated call the target admits as the agent is
answered as every other request of that agent is: the same status and the same store after it, whatever the request.
The target's decision sees the agent and nothing of the dataspace the query was asked at. -/
theorem service_answered_as_direct {env₁ env₂ : Env} {s₁ s₂ : State} {sec : Cert} {a path : Node} {r : Request}
    (h₁ : (authenticate env₁ s₁ (delegatedRequest sec a path)).1 = .ok (some a))
    (h₂ : (authenticate env₂ s₂ r).1 = .ok (some a))
    (fsite : LdhAcl.FinSite) (fs : FinStore) (fa : LdhAcl.FinAdmin) (pc : Precond) (req : HReq) :
    serve env₁ s₁ (delegatedRequest sec a path) fsite fs fa pc req = serve env₂ s₂ r fsite fs fa pc req :=
  delegation_noninterference h₁ h₂ fsite fs fa pc req

end LdhFederation
