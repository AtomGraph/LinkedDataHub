/-
Solid-OIDC: the filter that authenticates a request by an access token (`DPoPFilter`, `TokenVerifier`), and the
decisions of this deployment's provider (`resource/oidc/Authorize`, `Token`, `server/oidc/Issuer`).

`DPoPFilter` runs before the certificate and cookie filters. A request that carries a DPoP-bound access token is
authenticated by that token or refused: never by a certificate or a cookie the browser added on its own, and never
left anonymous. The token authenticates its `webid` claim, and only when that WebID's profile names the token's issuer
as its `solid:oidcIssuer`. What `TokenVerifier` checks of the token and its proof is Nimbus's and is taken as given,
as `JWTVerifier`'s checks are: the signature, by a key of the issuer's JWKS found by discovery from `iss`; the expiry;
the `solid` audience; and the proof, signed by the key the token's `cnf.jkt` names, for the request's method and URI,
fresh, not used before, and with the token's hash.

The provider issues a code only for an agent the request is already authenticated as, not by a token, whose WebID
names it, to a redirect URI the client's document registers, for a client of this deployment or one the agent
consented to; a silent request (`prompt=none`) shows nothing. A code is redeemed once, by the client it was issued to,
at the redirect URI it was sent to, with the PKCE verifier of its challenge, while the login it was issued in is in
force, for tokens bound to the key of the proof that redeems it. A refresh token is redeemed once too, by the same
client with the same key, while its login is in force.
-/
import LdhAuth.Model

namespace LdhAuth.Token

open LdhHttp LdhAuth

/-! ## The filter -/

/-- A DPoP-bound access token and its proof, as `DPoPFilter` reads them. -/
structure AccessToken where
  iss : Node
  webid : Node
  /-- `TokenVerifier`: signed by its issuer's key, unexpired, for Solid resource servers. -/
  verified : Bool
  /-- `DPoPProtectedResourceRequestVerifier`: a proof of the token's key, for this request, fresh and unused. -/
  proof : Bool

/-- `DPoPFilter.authenticate`: the token's WebID, or a refusal; and the cache after the request. The WebID's profile is
read as the certificate filter reads it (`loadWebIDFromURI`), and cached once it names the issuer. A trailing slash
does not tell issuers apart in the code (`isIssuer`), which the model leaves to how issuers are interned. -/
def dpop (V : Vocab) (oidcIssuer : Node) (web : Web) (c : Cache) (t : AccessToken) : Out Node × Cache :=
  if !(t.verified && t.proof) then (.err .invalidToken, c)
  else if web.internal t.webid then (.err .internalUrl, c)
  else match loadWebID V web c t.webid with
    | .ok d => if (⟨t.webid, oidcIssuer, t.iss⟩ : Triple) ∈ d then (.ok t.webid, c.put t.webid d) else (.err .invalidToken, c)
    | .err .internalUrl => (.err .internalUrl, c)
    | _ => (.err .invalidToken, c)

/-- The filter chain with `DPoPFilter` first: a request without a token goes through the rest as it did before. -/
def authenticateWith (env : Env) (oidcIssuer : Node) (s : State) (r : Request) (t : Option AccessToken) :
    Except AuthError (Option Node) × State :=
  match t with
  | none => authenticate env s r
  | some tok =>
    match dpop env.V oidcIssuer env.web s.webids tok with
    | (.ok a, c) => (.ok (some a), { s with webids := c })
    | (.err e, c) => (.error e, { s with webids := c })
    | (.anon, c) => (.ok none, { s with webids := c })

/-- Without a token, the chain is the one before: every theorem about `authenticate` still holds of it. -/
theorem no_token_unchanged (env : Env) (i : Node) (s : State) (r : Request) :
    authenticateWith env i s r none = authenticate env s r := rfl

/-- A token authenticates exactly its WebID, and only one whose profile names the token's issuer. -/
theorem token_authenticates_its_webid {env : Env} {i : Node} {s : State} {r : Request} {t : AccessToken} {a : Node}
    (h : (authenticateWith env i s r (some t)).1 = .ok (some a)) :
    a = t.webid ∧ t.verified = true ∧ t.proof = true ∧
      ∃ d, loadWebID env.V env.web s.webids t.webid = .ok d ∧ (⟨t.webid, i, t.iss⟩ : Triple) ∈ d := by
  simp only [authenticateWith, dpop] at h
  cases hv : t.verified <;> cases hp : t.proof <;> simp [hv, hp] at h
  cases hi : env.web.internal t.webid <;> simp [hi] at h
  cases hl : loadWebID env.V env.web s.webids t.webid with
  | ok d =>
    simp only [hl] at h
    by_cases hm : (⟨t.webid, i, t.iss⟩ : Triple) ∈ d
    · simp [hm] at h
      exact ⟨h.symm, rfl, rfl, d, rfl, hm⟩
    · simp [hm] at h
  | anon => simp [hl] at h
  | err e => cases e <;> simp [hl] at h

/-- A request with a token is never anonymous: it is the token's agent's, or it is refused. -/
theorem token_never_anonymous (env : Env) (i : Node) (s : State) (r : Request) (t : AccessToken) :
    (authenticateWith env i s r (some t)).1 ≠ .ok none := by
  simp only [authenticateWith, dpop]
  cases hv : t.verified <;> cases hp : t.proof <;> simp
  cases hi : env.web.internal t.webid <;> simp
  cases hl : loadWebID env.V env.web s.webids t.webid with
  | ok d => by_cases hm : (⟨t.webid, i, t.iss⟩ : Triple) ∈ d <;> simp [hm]
  | anon => simp
  | err e => cases e <;> simp

/-- A request with a token is decided by the token alone: no certificate, `On-Behalf-Of` or cookie it also carries
changes the outcome. A token is what the page chose to send; what the browser adds on its own is not asked. -/
theorem token_outranks_ambient (env : Env) (i : Node) (s : State) (r r' : Request) (t : AccessToken) :
    authenticateWith env i s r (some t) = authenticateWith env i s r' (some t) := rfl

/-- A token or proof that does not verify is refused, whatever else the request carries. -/
theorem unverified_refused (env : Env) (i : Node) (s : State) (r : Request) (t : AccessToken)
    (h : t.verified = false ∨ t.proof = false) : (authenticateWith env i s r (some t)).1 = .error .invalidToken := by
  rcases h with h | h <;> simp [authenticateWith, dpop, h]

/-- A refused token is answered 401, the challenge a page refreshes its token on, never 403. -/
theorem invalid_token_401 : AuthError.invalidToken.code = 401 := rfl

/-! ## The provider's authorization endpoint -/

/-- What `Authorize.get` reads of an authorization request. -/
structure AuthzRequest where
  /-- the client ID document could be read, and describes its own client (`Clients.resolve`) -/
  clientKnown : Bool
  /-- the redirect URI is one the document lists -/
  redirectRegistered : Bool
  codeFlow : Bool
  /-- `openid` and `webid`, and nothing the provider does not grant -/
  scopeOk : Bool
  /-- an S256 challenge -/
  pkce : Bool
  /-- `prompt=none` -/
  silent : Bool
  /-- the agent the request is authenticated as -/
  agent : Option Node
  /-- authenticated by a token: a page's request, which consents to nothing for the agent -/
  byToken : Bool
  /-- the agent's profile names this provider -/
  namesIssuer : Bool
  /-- a page of one of this deployment's dataspaces -/
  trusted : Bool
  /-- the agent has let the client act for them -/
  consented : Bool

/-- What the endpoint answers. -/
inductive Answer where
  /-- an error page of the provider's: nothing is sent to the redirect URI, which may be anyone's -/
  | refuse
  /-- back to the client's redirect URI with an error -/
  | error (code : String)
  | loginPage
  | consentPage
  /-- back to the client's redirect URI with a code for the agent -/
  | code (agent : Node)
  deriving DecidableEq, Repr

/-- `Authorize.get`. -/
def authorize (q : AuthzRequest) : Answer :=
  if !q.clientKnown || !q.redirectRegistered then .refuse
  else if !q.codeFlow then .error "unsupported_response_type"
  else if !q.scopeOk then .error "invalid_scope"
  else if !q.pkce then .error "invalid_request"
  else match q.agent with
    | none => if q.silent then .error "login_required" else .loginPage
    | some a =>
      if q.byToken then .error "login_required"
      else if !q.namesIssuer then .error "access_denied"
      else if q.trusted || q.consented then .code a
      else if q.silent then .error "consent_required" else .consentPage

/-- A code is issued only for the agent the browser is logged in as, not by a token, whose WebID names this provider, to
a registered redirect URI, with a PKCE challenge, for a client of this deployment or one the agent consented to. -/
theorem code_conditions {q : AuthzRequest} {a : Node} (h : authorize q = .code a) :
    q.agent = some a ∧ q.byToken = false ∧ q.namesIssuer = true ∧ q.redirectRegistered = true ∧ q.clientKnown = true ∧
      q.pkce = true ∧ (q.trusted = true ∨ q.consented = true) := by
  unfold authorize at h
  cases hc : q.clientKnown <;> cases hr : q.redirectRegistered <;> cases hf : q.codeFlow <;> cases hs : q.scopeOk <;>
    cases hk : q.pkce <;> simp [hc, hr, hf, hs, hk] at h
  cases hg : q.agent with
  | none => simp [hg] at h; split at h <;> simp at h
  | some b =>
    simp only [hg] at h
    cases ht : q.byToken <;> cases hn : q.namesIssuer <;> cases htr : q.trusted <;> cases hco : q.consented <;>
      cases hsi : q.silent <;> simp_all

/-- Nothing is sent to a redirect URI the client's document does not register, nor for a client whose document
cannot be read: an open redirect needs one. -/
theorem unregistered_refused (q : AuthzRequest) (h : q.clientKnown = false ∨ q.redirectRegistered = false) :
    authorize q = .refuse := by
  rcases h with h | h <;> simp [authorize, h]

/-- A silent request shows the agent nothing: it gets a code or an error back at the client. -/
theorem silent_shows_nothing {q : AuthzRequest} (h : q.silent = true) :
    authorize q ≠ .loginPage ∧ authorize q ≠ .consentPage := by
  unfold authorize
  cases q.clientKnown <;> cases q.redirectRegistered <;> cases q.codeFlow <;> cases q.scopeOk <;> cases q.pkce <;>
    simp
  cases q.agent with
  | none => simp [h]
  | some a => cases q.byToken <;> cases q.namesIssuer <;> cases q.trusted <;> cases q.consented <;> simp [h]

/-! ## The provider's token endpoint -/

/-- What `Token.post` reads of a code's redemption, against the grant the code was issued for. -/
structure Redemption where
  /-- the DPoP proof verifies, for the token endpoint: its key is the one the tokens are bound to -/
  proof : Bool
  /-- the code is known, unspent and unexpired (`Issuer.redeemCode`, which spends it either way) -/
  grant : Option Node
  sameClient : Bool
  sameRedirect : Bool
  /-- the PKCE verifier is the challenge's (`Issuer.isCodeVerifier`) -/
  verifier : Bool
  /-- the login the code was issued in is in force (`Sessions.isLiveSession`); a certificate's grant has no login -/
  live : Bool

/-- `Token.post` for a code: the agent the tokens are for, if any. -/
def redeem (q : Redemption) : Option Node :=
  if !q.proof then none
  else match q.grant with
    | none => none
    | some a => if q.sameClient && q.sameRedirect && q.verifier && q.live then some a else none

/-- Tokens are issued for the code's agent only, with a proof of the key they are bound to, to the client the code was
issued to, at its redirect URI, with the verifier of its challenge, while its login is in force. -/
theorem redeem_conditions {q : Redemption} {a : Node} (h : redeem q = some a) :
    q.grant = some a ∧ q.proof = true ∧ q.sameClient = true ∧ q.sameRedirect = true ∧ q.verifier = true ∧ q.live = true := by
  unfold redeem at h
  cases hp : q.proof <;> simp [hp] at h
  cases hg : q.grant with
  | none => simp [hg] at h
  | some b =>
    simp only [hg] at h
    cases hc : q.sameClient <;> cases hr : q.sameRedirect <;> cases hv : q.verifier <;> cases hl : q.live <;> simp_all

/-- What `Token.post` reads of a refresh token's redemption, against the grant it was issued for. -/
structure Refresh where
  proof : Bool
  /-- the refresh token is known, unspent and unexpired (`Issuer.redeemRefreshToken`, which spends it either way) -/
  grant : Option Node
  sameClient : Bool
  /-- the proof's key is the one the refresh token was issued to -/
  sameKey : Bool
  live : Bool

/-- `Token.post` for a refresh token. -/
def refresh (q : Refresh) : Option Node :=
  if !q.proof then none
  else match q.grant with
    | none => none
    | some a => if q.sameClient && q.sameKey && q.live then some a else none

/-- A refresh token is useless without the key it was issued to: a copy, without the page's key, refreshes nothing; and
a login that has ended refreshes nothing either. -/
theorem refresh_needs_key_and_login {q : Refresh} {a : Node} (h : refresh q = some a) :
    q.sameKey = true ∧ q.sameClient = true ∧ q.live = true := by
  unfold refresh at h
  cases hp : q.proof <;> simp [hp] at h
  cases hg : q.grant with
  | none => simp [hg] at h
  | some b =>
    simp only [hg] at h
    cases hc : q.sameClient <;> cases hk : q.sameKey <;> cases hl : q.live <;> simp_all

end LdhAuth.Token
