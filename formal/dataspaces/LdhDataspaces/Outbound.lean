/-
What a mounted request sends to the mount's target, and what comes back: `resource/Mount.java`. `Step.lean` proves a
request is forwarded only when the dataspace allows it (`forwarded_allowed`); this is what the forwarded request carries.

The mount's client is `getMountClient`: `getNoCertClient`, so its TLS context has no key manager and presents no
certificate; no `WebIDDelegationFilter` or `IDTokenDelegationFilter`, so no `On-Behalf-Of` and no token; no
`ClientUriRewriteFilter`, so no `Proxy-Secret`; and `FOLLOW_REDIRECTS` false. Of the reader's request headers, only
`FORWARDED_REQUEST_HEADERS` are copied, and the body's media type is the entity's. Of the target's response headers,
only `FORWARDED_RESPONSE_HEADERS` come back, with the sandbox policy added.
-/
import LdhDataspaces.Theorems

namespace LdhDataspaces.Outbound

open LdhDataspaces

/-- Request headers: those `FORWARDED_REQUEST_HEADERS` names, the body's media type, and those that say who sends a
request or from where. Any other is `other`. -/
inductive Header where
  | accept | acceptLanguage | contentLanguage | contentEncoding
  | ifMatch | ifNoneMatch | ifModifiedSince | ifUnmodifiedSince | ifRange | range
  | contentType | acceptEncoding
  | authorization | cookie | onBehalfOf | clientCert | proxySecret | origin
  | other (name : String)
deriving DecidableEq, Repr

/-- `Mount.FORWARDED_REQUEST_HEADERS`. -/
def forwardedRequest : List Header :=
  [.accept, .acceptLanguage, .contentLanguage, .contentEncoding,
   .ifMatch, .ifNoneMatch, .ifModifiedSince, .ifUnmodifiedSince, .ifRange, .range]

/-- The headers that carry a credential: the platform's own checks read them (`WebIDFilter`, `ProxiedWebIDFilter`, the
ID token filters), and the proxy's delegation filters add them. -/
def credential : Header → Bool
  | .authorization | .cookie | .onBehalfOf | .clientCert | .proxySecret => true
  | _ => false

/-- The reader's request, as the platform received it: who it was authenticated as, whether it came with a
certificate, its headers, its body and the body's media type. -/
structure Request (Agent : Type) where
  agent : Option Agent
  cert : Bool
  headers : List (Header × String)
  body : Option String
  mediaType : Option String

/-- What the mount's client sends: the method, the URI, the headers, the body, and whether a certificate is presented. -/
structure Sent where
  method : Method
  to : Str
  headers : List (Header × String)
  body : Option String
  cert : Bool
deriving DecidableEq, Repr

/-- The body's media type, `APPLICATION_OCTET_STREAM_TYPE` when the request names none (`Entity.entity`). -/
def bodyHeaders {Agent : Type} (r : Request Agent) : List (Header × String) :=
  match r.body with
  | none => []
  | some _ => [(.contentType, r.mediaType.getD "application/octet-stream")]

/-- `Mount.forward`: the target `MountImpl.getTarget` gives, the forwarded headers, the body; no certificate, since the
client has no key manager, and no header the client's filters would add, since it registers none. -/
def outbound {Agent : Type} (m : Mount) (meth : Method) (u : Str) (r : Request Agent) : Sent :=
  { method := meth
    to := forward m u
    headers := r.headers.filter (fun h => forwardedRequest.contains h.1) ++ bodyHeaders r
    body := r.body
    cert := false }

/-! ## What the target receives -/

theorem forwarded_not_credential (h : Header) (hf : forwardedRequest.contains h = true) : credential h = false := by
  cases h <;> simp_all [forwardedRequest, credential]

/-- A mounted request reaches its target anonymous: no certificate, and no header that carries a credential, whatever
the reader sent and whoever the reader is. -/
theorem mount_forwards_anonymous {Agent : Type} (m : Mount) (meth : Method) (u : Str) (r : Request Agent) :
    (outbound m meth u r).cert = false ∧ ∀ h ∈ (outbound m meth u r).headers, credential h.1 = false := by
  refine ⟨rfl, ?_⟩
  intro h hm
  simp only [outbound, List.mem_append, List.mem_filter] at hm
  rcases hm with ⟨_, hf⟩ | hb
  · exact forwarded_not_credential _ hf
  · unfold bodyHeaders at hb
    split at hb
    · cases hb
    · simp at hb; rw [hb]; rfl

/-- Who the reader is never reaches the target: two requests with the same headers and body send the same request,
whatever agent each was authenticated as and whether each came with a certificate. -/
theorem outbound_caller_free {Agent : Type} (m : Mount) (meth : Method) (u : Str) (a a' : Option Agent) (c c' : Bool)
    (hs : List (Header × String)) (b mt : Option String) :
    outbound m meth u ⟨a, c, hs, b, mt⟩ = outbound m meth u ⟨a', c', hs, b, mt⟩ := rfl

/-- A request the deployment forwards (`step`) was allowed by the dataspace whose origin it is on, and goes to the
target of the mount that maps it, anonymous: the decision is the reader's, the request the target gets is no one's. -/
theorem step_forwards_anonymous {Agent : Type} {D : Deployment} {allow : Decide Agent} {refuse : Str → Bool}
    {a : Agent} {meth : Method} {u : Str} {docs : Docs} {t : Str}
    (h : (step D allow refuse a meth u docs).1 = .forwarded t) (r : Request Agent) :
    ∃ ds m, route D u = .mount ds m ∧ allow ds a meth u = true ∧ (outbound m meth u r).to = t ∧
      (outbound m meth u r).cert = false ∧ ∀ x ∈ (outbound m meth u r).headers, credential x.1 = false := by
  obtain ⟨ds, m, hr, hal, ht⟩ := forwarded_allowed h
  exact ⟨ds, m, hr, hal, ht.symm, mount_forwards_anonymous m meth u r⟩

/-! ## What comes back -/

/-- Response headers: those `FORWARDED_RESPONSE_HEADERS` names and some it leaves out. Any other is `other`. -/
inductive RHeader where
  | contentType | contentLanguage | contentDisposition | contentLocation | etag | lastModified | cacheControl
  | expires | vary | link | location | retryAfter | allow | acceptRanges | contentRange | age
  | setCookie | contentSecurityPolicy | wwwAuthenticate | strictTransportSecurity
  | other (name : String)
deriving DecidableEq, Repr

/-- `Mount.FORWARDED_RESPONSE_HEADERS`. -/
def forwardedResponse : List RHeader :=
  [.contentType, .contentLanguage, .contentDisposition, .contentLocation, .etag, .lastModified, .cacheControl,
   .expires, .vary, .link, .location, .retryAfter, .allow, .acceptRanges, .contentRange, .age]

/-- `Mount.SANDBOX_POLICY`. -/
def sandbox : String := "default-src 'none'; sandbox"

/-- The target's answer. -/
structure Upstream where
  status : Nat
  headers : List (RHeader × String)
  body : Option String

/-- The reader's answer. -/
structure Reply where
  status : Nat
  headers : List (RHeader × String)
  body : Option String

/-- `Mount.getResponse`: the target's status, its forwarded headers and the sandbox policy, and its body unless the
request was a `HEAD`. -/
def reply (up : Upstream) (head : Bool) : Reply :=
  { status := up.status
    headers := up.headers.filter (fun h => forwardedResponse.contains h.1) ++ [(.contentSecurityPolicy, sandbox)]
    body := if head then none else up.body }

/-- The mount follows no redirect: the target's status is the reader's, a `3xx` included, so the reader, not the
platform, decides whether to go where it points. -/
theorem mount_no_follow (up : Upstream) (head : Bool) : (reply up head).status = up.status := rfl

/-- ... and where it points comes back. -/
theorem location_returned {up : Upstream} {v : String} (head : Bool) (h : (.location, v) ∈ up.headers) :
    (.location, v) ∈ (reply up head).headers := by
  simp [reply, forwardedResponse, h]

/-- The target sets no cookie on this origin. -/
theorem reply_no_cookie (up : Upstream) (head : Bool) : ∀ h ∈ (reply up head).headers, h.1 ≠ .setCookie := by
  intro h hm
  simp only [reply, List.mem_append, List.mem_filter, List.mem_singleton] at hm
  rcases hm with ⟨_, hf⟩ | rfl
  · intro he; rw [he] at hf; simp [forwardedResponse] at hf
  · simp

/-- The only policy the target's bytes are served with is the sandbox: the target's own does not come back. -/
theorem reply_sandboxed (up : Upstream) (head : Bool) {v : String}
    (h : (.contentSecurityPolicy, v) ∈ (reply up head).headers) : v = sandbox := by
  simp only [reply, List.mem_append, List.mem_filter, List.mem_singleton] at h
  rcases h with ⟨_, hf⟩ | h
  · simp [forwardedResponse] at hf
  · cases h; rfl

end LdhDataspaces.Outbound
