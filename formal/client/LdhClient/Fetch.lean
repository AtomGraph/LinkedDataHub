/-
Where a request for a document on another origin goes: `route` in `js/fetch.js`, the wrapper of `window.fetch` that
every `ixsl:http-request` and `document()` goes through.

The stylesheets address a document on another origin by `?uri=` on the page's origin (`ldh:href`, `href_same_origin`).
The wrapper sends such a request to the document's own origin instead. A page that holds a Solid-OIDC token session
(`js/oidc.js`) sends it with the token and none of the browser's credentials to this deployment's dataspaces and with
every write: the agent is its own WebID wherever the token is accepted. Another origin's read goes without it first. A page the server rendered for nobody, signed in by its token alone, sends the
token with its own origin's requests too. Without a token, a request for a trusted origin, one of this deployment's
dataspaces, goes with the browser's credentials (the client certificate, that origin's own cookie), and one for any
other origin with none. A mapped document is read from the server's copy on the page's own origin
(`/static/ontologies/`, `OntologyServlet`), with neither. Without a token, two kinds are left to the server: a request
for a trusted origin from an ID token session, whose cookie belongs to the page's origin alone, and an authenticated
write to another origin, which the deprecated Linked Data proxy delegates. (The wrapper also retries: a request whose token
another origin's CORS does not let through is sent again without it, as before tokens, and a token's write another
origin refuses goes through the proxy, for an instance that does not accept tokens yet. Retries, not decisions of
`route`'s.) URL parsing is the browser's (`URL`) and is not modelled: a request is what `route` reads off it.
-/
import LdhClient.Uri

namespace LdhClient.Fetch

open LdhClient

/-- How the server knows the page's agent: the `auth` of the wrapper's configuration. -/
inductive Auth where
  | anonymous
  | webid
  | idToken
  deriving DecidableEq, Repr

/-- The wrapper's configuration: the page's origin, the trusted origins, the mapped documents, how the server knows the
agent, and whether the page holds a token session. -/
structure Config where
  origin : Str
  trusted : List Str
  mapped : List Str
  auth : Auth
  token : Bool

/-- The document a `?uri=` names, as `URL` parses it: whether it is `http(s)`, its origin, its URI without the fragment. -/
structure Target where
  web : Bool
  origin : Str
  doc : Str
  deriving DecidableEq, Repr

/-- A request, as `route` reads it: one on another origin than the page's, one on the page's origin that is not a
`?uri=` request, or a `?uri=` request whose `uri` is malformed or relative (`none`) or names a document. -/
inductive Request where
  | other
  | own
  | uri (target : Option Target)

/-- The credentials of a direct request: `fetch`'s `credentials` option. -/
inductive Credentials where
  | include
  | omit
  deriving DecidableEq, Repr

inductive Decision where
  /-- left to the server, as the request was made, with the page's token or not -/
  | pass (token : Bool)
  /-- sent to the document's own origin, with the browser's credentials or not, and with the page's token or not -/
  | direct (target : Target) (credentials : Credentials) (token : Bool)
  /-- read from the server's copy of a mapped document, on the page's own origin, with no credentials and no token -/
  | mapped (doc : Str)
  deriving DecidableEq, Repr

/-- The page's own origin's request: with the token on a page signed in by it alone. -/
def own (c : Config) : Decision := .pass (c.token && c.auth == .anonymous)

/-- `route`. `read` is whether the request only reads: its method is `GET` or `HEAD`, or it is a SPARQL query
(`queryParams`), which reads whatever its method. -/
def route (c : Config) (r : Request) (read : Bool) : Decision :=
  match r with
  | .other => .pass false
  | .own => own c
  | .uri none => own c
  | .uri (some t) =>
    if !t.web then own c
    else if t.origin == c.origin then own c
    else if c.mapped.contains t.doc then .mapped t.doc
    else if c.token then
      if c.trusted.contains t.origin || !read then .direct t .omit true else .direct t .omit false
    else if c.trusted.contains t.origin then
      if c.auth == .idToken then .pass false else .direct t .include false
    else if !read && c.auth != .anonymous then .pass false
    else .direct t .omit false

/-! ## Where credentials and tokens go -/

/-- Every case of a request that names a document: whether it is `http(s)`, on the page's origin, mapped, trusted; how the
agent is authenticated; whether the page holds a token; whether the request reads. `route` branches on nothing else. -/
macro "cases_route" c:ident t:ident read:ident : tactic => `(tactic|
  (cases hw : ($t).web <;> cases ho : (($t).origin == ($c).origin) <;> cases hm : ($c).mapped.contains ($t).doc <;>
    cases ht : ($c).trusted.contains ($t).origin <;> cases ha : ($c).auth <;> cases hk : ($c).token <;> cases $read:ident <;>
    simp_all [route, own]))

/-- Every request, by its kind, then every case of one that names a document. -/
macro "cases_request" c:ident r:ident read:ident h:ident : tactic => `(tactic|
  (cases $r:ident with
    | other => simp [route, own] at $h:ident
    | own => cases ha : ($c).auth <;> cases hk : ($c).token <;> simp_all [route, own]
    | uri ot =>
      cases ot with
      | none => cases ha : ($c).auth <;> cases hk : ($c).token <;> simp_all [route, own]
      | some t' => cases_route $c t' $read))

/-- Credentials go only to a trusted origin. -/
theorem credentials_trusted {c : Config} {r : Request} {read : Bool} {t : Target} {k : Bool}
    (h : route c r read = .direct t .include k) : c.trusted.contains t.origin = true := by
  cases_request c r read h

/-- A token never goes with the browser's credentials: a request authenticated by it is authenticated by nothing else. -/
theorem token_no_credentials {c : Config} {r : Request} {read : Bool} {t : Target} {cr : Credentials}
    (h : route c r read = .direct t cr true) : cr = .omit := by
  cases cr
  · cases_request c r read h
  · rfl

/-- An ID token session sends no credentials directly: its cookie is the page's origin's alone. -/
theorem id_token_no_credentials {c : Config} {r : Request} {read : Bool} {t : Target} {k : Bool} (hi : c.auth = .idToken) :
    route c r read ≠ .direct t .include k := by
  intro h
  cases_request c r read h

/-- Another origin gets no credentials, whoever asks and whatever the method. -/
theorem untrusted_omit {c : Config} {r : Request} {read : Bool} {t : Target} {cr : Credentials} {k : Bool}
    (h : route c r read = .direct t cr k) (hu : c.trusted.contains t.origin = false) : cr = .omit := by
  cases cr
  · have := credentials_trusted h
    rw [hu] at this
    cases this
  · rfl

/-- A page with a token session sends it to every one of this deployment's other dataspaces and with every write to
another origin, never with the browser's credentials; the server's copy of a mapped document is the only exception. -/
theorem token_where_named {c : Config} {read : Bool} {t : Target} (hk : c.token = true)
    (hw : t.web = true) (ho : (t.origin == c.origin) = false) (hm : c.mapped.contains t.doc = false)
    (hn : c.trusted.contains t.origin = true ∨ read = false) :
    route c (.uri (some t)) read = .direct t .omit true := by
  rcases hn with hn | hn <;> cases read <;> simp_all [route]

/-- Another origin's read is sent without the token: the agent is not announced to every origin the page reads. (The
wrapper sends the read again with the token when the origin asks, `401` or `403`: a retry, not a decision of
`route`'s.) -/
theorem token_not_announced {c : Config} {t : Target} (hu : c.trusted.contains t.origin = false) {cr : Credentials} {k : Bool}
    (h : route c (.uri (some t)) true = .direct t cr k) : k = false := by
  cases_route c t true

/-- The token goes with a request the server answers only on the page's own origin, and only on a page the server
rendered for nobody: an authenticated page's own requests are its login's. -/
theorem token_passes_only_own {c : Config} {r : Request} {read : Bool} (h : route c r read = .pass true) :
    c.token = true ∧ c.auth = .anonymous ∧ r ≠ .other := by
  cases_request c r read h

/-- A token goes only where the page holds one. -/
theorem token_only_held {c : Config} {r : Request} {read : Bool} {t : Target} {cr : Credentials}
    (h : route c r read = .direct t cr true) : c.token = true := by
  cases_request c r read h

/-- A direct request is for the document the `?uri=` names, which is `http(s)`, not on the page's origin and not mapped. -/
theorem direct_target {c : Config} {r : Request} {read : Bool} {t : Target} {cr : Credentials} {k : Bool}
    (h : route c r read = .direct t cr k) :
    r = .uri (some t) ∧ t.web = true ∧ (t.origin == c.origin) = false ∧ c.mapped.contains t.doc = false := by
  cases_request c r read h

/-- A mapped document is read from the server's copy of it, which the configuration names. -/
theorem mapped_copy {c : Config} {r : Request} {read : Bool} {d : Str} (h : route c r read = .mapped d) :
    c.mapped.contains d = true := by
  cases_request c r read h

/-! ## The deprecated proxy, where it is still used -/

/-- The proxy delegates the caller (`Proxy.target` in `../auth/`): an authenticated caller, to one of this deployment's
dataspaces, or to another origin for a write. -/
def proxyDelegates (c : Config) (trusted read : Bool) : Bool :=
  c.auth != .anonymous && (trusted || !read)

/-- For a document the wrapper could send directly (`http(s)`, another origin, not mapped), it leaves the request to the
proxy only for a page without a token, and only where the proxy delegates the caller: the proxy is kept for what it does
that a direct request cannot. -/
theorem pass_only_where_proxy_delegates {c : Config} {read : Bool} {t : Target} {k : Bool}
    (hw' : t.web = true) (ho' : (t.origin == c.origin) = false) (hm' : c.mapped.contains t.doc = false)
    (h : route c (.uri (some t)) read = .pass k) :
    k = false ∧ c.token = false ∧ proxyDelegates c (c.trusted.contains t.origin) read = true := by
  cases_route c t read <;> simp_all [proxyDelegates]

/-- A read of another origin goes direct and anonymous, as the proxy sent it (`foreign_read_anonymous`), whether or not
the page holds a token. -/
theorem foreign_read_direct {c : Config} {t : Target}
    (hw : t.web = true) (ho : (t.origin == c.origin) = false) (hm : c.mapped.contains t.doc = false)
    (hu : c.trusted.contains t.origin = false) : route c (.uri (some t)) true = .direct t .omit false := by
  cases hk : c.token <;> simp_all [route]

/-! ## The cases `test/fetch.test.js` runs `route` on -/

private def page : Str := "https://localhost:4443".toList
private def cfg (auth : Auth) (token : Bool := false) : Config :=
  { origin := page, trusted := [page, "https://admin.localhost:4443".toList, "https://other.localhost:4443".toList],
    mapped := ["http://www.w3.org/2000/01/rdf-schema".toList], auth, token }
private def tgt (o d : String) : Target := ⟨true, o.toList, d.toList⟩

example : route (cfg .webid) (.uri (some (tgt "https://admin.localhost:4443" "https://admin.localhost:4443/acl/"))) false =
    .direct (tgt "https://admin.localhost:4443" "https://admin.localhost:4443/acl/") .include false := by decide
example : route (cfg .idToken) (.uri (some (tgt "https://other.localhost:4443" "https://other.localhost:4443/"))) true =
    .pass false := by decide
example : route (cfg .webid) (.uri (some (tgt "https://remote.org" "https://remote.org/doc/"))) false = .pass false := by decide
example : route (cfg .anonymous) (.uri (some (tgt "https://remote.org" "https://remote.org/sparql"))) false =
    .direct (tgt "https://remote.org" "https://remote.org/sparql") .omit false := by decide
example : route (cfg .webid) (.uri (some (tgt "http://www.w3.org" "http://www.w3.org/2000/01/rdf-schema"))) true =
    .mapped "http://www.w3.org/2000/01/rdf-schema".toList := by decide
example : route (cfg .idToken true) (.uri (some (tgt "https://admin.localhost:4443" "https://admin.localhost:4443/acl/"))) false =
    .direct (tgt "https://admin.localhost:4443" "https://admin.localhost:4443/acl/") .omit true := by decide
example : route (cfg .webid true) (.uri (some (tgt "https://remote.org" "https://remote.org/doc/"))) false =
    .direct (tgt "https://remote.org" "https://remote.org/doc/") .omit true := by decide
example : route (cfg .webid true) (.uri (some (tgt "https://remote.org" "https://remote.org/doc/"))) true =
    .direct (tgt "https://remote.org" "https://remote.org/doc/") .omit false := by decide
example : route (cfg .anonymous true) .own true = .pass true := by decide
example : route (cfg .webid true) .own true = .pass false := by decide
example : route (cfg .anonymous true) .other true = .pass false := by decide

end LdhClient.Fetch
