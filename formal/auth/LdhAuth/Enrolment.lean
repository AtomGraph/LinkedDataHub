/-
What signing up and the first OAuth login write that makes an agent one the secretary can act for, and which agent a
first login makes the account's.

`Login.lean` models the account the callback writes. The same callback, and `SignUp.post` for an agent with a
certificate, write `<secretary> acl:delegates <agent>` into the agent's document. That statement is what the WebID
filter reads when the secretary names the agent in `On-Behalf-Of` (`Delegates`): it is why an agent who logged in with
an ID token, and holds no key, can be acted for at another dataspace's door.
-/
import LdhAuth.Gate

namespace LdhAuth

open LdhHttp

/-- The agent a first login makes the account's (`LoginBase.get`): the root's agent with the mailbox the provider
verified, if there is one, and else a new agent. The issuer is no input: whichever provider vouches for the address
links to whichever agent has it, however that agent was made. -/
def loginAgent (V : Vocab) (root : FinStore) (email : Option Node) (verified : Bool) (newAgent : Node) : Node :=
  match (if verified then email else none).bind (agentByMbox V root) with
  | some a => a
  | none => newAgent

/-- What enrolling an agent writes into its document, of what authentication reads: that the secretary delegates it.
`LoginBase.get` writes it for a new agent and adds it to an existing one's; `SignUp.post` writes it for an agent with
a certificate. -/
def enrolment (V : Vocab) (secretary agent : Node) : Doc := [⟨secretary, V.aclDelegates, agent⟩]

/-- **The account a first login writes is `loginAgent`'s.** For a subject with no account, whatever its issuer. -/
theorem login_links_loginAgent {V : Vocab} {fs root : FinStore} {iss sub : Node} {email : Option Node}
    {verified : Bool} {accountDoc account newAgent : Node}
    (hlocal : accountRows V fs iss sub = []) (hnew : accountRows V root iss sub = []) :
    (account, loginAgent V root email verified newAgent) ∈
      accountRows V (login V fs root iss sub email verified accountDoc account newAgent) iss sub := by
  simp only [login, hlocal, hnew, List.isEmpty_nil, and_self, if_true]
  simp only [accountRows, List.flatMap_cons, List.mem_append]
  left
  simp only [List.mem_filterMap]
  refine ⟨⟨account, V.siocAccountOf, loginAgent V root email verified newAgent⟩, ?_, ?_⟩
  · simp only [loginAgent, List.mem_cons, List.mem_singleton, Triple.mk.injEq, true_and]
    exact Or.inr (Or.inr (Or.inl rfl))
  · simp [loginAgent]

/-- **A first login's agent is the deployment's own.** It is a new agent, or one the deployment's root admin dataset
already gives that mailbox. A person who logs in at two deployments so has an agent in each, unless the second's own
data names the first's agent by the mailbox: an agent delegated from one deployment arrives at the other as the
first's (`LdhFederation.service_as_asker`), and the second's grants to its own agent for that person do not apply. -/
theorem login_agent_local (V : Vocab) (root : FinStore) (email : Option Node) (verified : Bool) (newAgent : Node) :
    loginAgent V root email verified newAgent = newAgent ∨
      ∃ m, email = some m ∧ verified = true ∧ agentByMbox V root m = some (loginAgent V root email verified newAgent) := by
  unfold loginAgent
  cases verified
  · exact Or.inl rfl
  · rcases email with _ | m
    · exact Or.inl rfl
    · rcases h : agentByMbox V root m with _ | a
      · exact Or.inl (by simp [h])
      · exact Or.inr ⟨m, rfl, rfl, by simp [h]⟩

/-- **An enrolled agent is one the secretary can act for.** A document that holds what enrolling wrote says the
secretary delegates the agent, whether or not it gives the agent a key. -/
theorem enrolled_delegates {V : Vocab} {dp : Doc} {secretary agent : Node}
    (h : ∀ t ∈ enrolment V secretary agent, t ∈ dp) : Delegates V dp secretary agent :=
  Or.inr (h _ (List.mem_singleton.2 rfl))

section Linked

private def vocab : Vocab := ⟨.iri 0, .iri 1, .iri 2, .iri 3, .iri 4, .iri 5, .iri 6, .iri 7⟩

/-- The root admin dataset: the agent `iri 40`, with a certificate's key and the mailbox `iri 60`, and no account. -/
private def root : FinStore :=
  [(.iri 50, [⟨.iri 40, .iri 0, .iri 12⟩, ⟨.iri 12, .iri 1, .iri 13⟩, ⟨.iri 12, .iri 2, .iri 14⟩,
    ⟨.iri 40, .iri 7, .iri 60⟩])]

/-- **An agent made with a certificate is any provider's to log in as, by its mailbox.** The agent `iri 40` signed up
with a certificate and has no account. The first login of a subject whose provider verified the agent's mailbox, at
either of two issuers, is that agent's: the provider's word for the address is all it takes, and the weakest
provider's check is the one that counts. An unverified address makes a new agent (`unverified_email_ignored`). -/
theorem certificate_agent_linked_by_email :
    loginAgent vocab root (some (.iri 60)) true (.iri 99) = .iri 40 ∧
    (.iri 71, .iri 40) ∈ accountRows vocab (login vocab [] root (.iri 20) (.iri 21) (some (.iri 60)) true (.iri 70) (.iri 71) (.iri 99)) (.iri 20) (.iri 21) ∧
    (.iri 73, .iri 40) ∈ accountRows vocab (login vocab [] root (.iri 22) (.iri 23) (some (.iri 60)) true (.iri 72) (.iri 73) (.iri 99)) (.iri 22) (.iri 23) ∧
    loginAgent vocab root (some (.iri 60)) false (.iri 99) = .iri 99 := by
  refine ⟨by decide, by decide, by decide, by decide⟩

end Linked

end LdhAuth
