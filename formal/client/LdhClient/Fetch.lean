/-
Where a request for a document on another origin goes: `route` in `js/fetch.js`, the wrapper of `window.fetch` that
every `ixsl:http-request` and `document()` goes through.

The stylesheets address a document on another origin by `?uri=` on the page's origin (`ldh:href`, `href_same_origin`).
The wrapper sends such a request to the document's own origin instead, with the browser's credentials (the client
certificate, that origin's own cookie) when the origin is trusted, one of this deployment's dataspaces, and with none
otherwise. A mapped document is read from the server's copy on the page's own origin (`/static/ontologies/`,
`OntologyServlet`). It leaves two kinds to the server: a request for a trusted origin from an ID token session, whose
cookie belongs to the page's origin alone, and an authenticated write to another origin, which the deprecated Linked
Data proxy delegates. URL parsing is the browser's (`URL`) and is not
modelled: a request is what `route` reads off it.
-/
import LdhClient.Uri

namespace LdhClient.Fetch

open LdhClient

/-- How the page's agent is authenticated: the `auth` of the wrapper's configuration. -/
inductive Auth where
  | anonymous
  | webid
  | idToken
  deriving DecidableEq, Repr

/-- The wrapper's configuration: the page's origin, the trusted origins, the mapped documents, the agent. -/
structure Config where
  origin : Str
  trusted : List Str
  mapped : List Str
  auth : Auth

/-- The document a `?uri=` names, as `URL` parses it: whether it is `http(s)`, its origin, its URI without the fragment. -/
structure Target where
  web : Bool
  origin : Str
  doc : Str
  deriving DecidableEq, Repr

/-- A request, as `route` reads it: not a `?uri=` request on the page's origin, or one whose `uri` is malformed or
relative (`none`), or one that names a document. -/
inductive Request where
  | other
  | uri (target : Option Target)

/-- The credentials of a direct request: `fetch`'s `credentials` option. -/
inductive Credentials where
  | include
  | omit
  deriving DecidableEq, Repr

inductive Decision where
  /-- left to the server, as the request was made -/
  | pass
  /-- sent to the document's own origin -/
  | direct (target : Target) (credentials : Credentials)
  /-- read from the server's copy of a mapped document, on the page's own origin, without credentials -/
  | mapped (doc : Str)
  deriving DecidableEq, Repr

/-- `route`. `read` is whether the method is `GET` or `HEAD`. -/
def route (c : Config) (r : Request) (read : Bool) : Decision :=
  match r with
  | .other => .pass
  | .uri none => .pass
  | .uri (some t) =>
    if !t.web then .pass
    else if t.origin == c.origin then .pass
    else if c.mapped.contains t.doc then .mapped t.doc
    else if c.trusted.contains t.origin then
      if c.auth == .idToken then .pass else .direct t .include
    else if !read && c.auth != .anonymous then .pass
    else .direct t .omit

/-! ## Where credentials go -/

/-- Every case of a request that names a document: whether it is `http(s)`, on the page's origin, mapped, trusted; how the
agent is authenticated; whether the method reads. `route` branches on nothing else. -/
macro "cases_route" c:ident t:ident read:ident : tactic => `(tactic|
  (cases hw : ($t).web <;> cases ho : (($t).origin == ($c).origin) <;> cases hm : ($c).mapped.contains ($t).doc <;>
    cases ht : ($c).trusted.contains ($t).origin <;> cases ha : ($c).auth <;> cases $read:ident <;> simp_all [route]))

/-- Credentials go only to a trusted origin. -/
theorem credentials_trusted {c : Config} {r : Request} {read : Bool} {t : Target}
    (h : route c r read = .direct t .include) : c.trusted.contains t.origin = true := by
  cases r with
  | other => simp [route] at h
  | uri ot =>
    cases ot with
    | none => simp [route] at h
    | some t' => cases_route c t' read

/-- An ID token session sends no credentials directly: its cookie is the page's origin's alone, and a request for a
trusted origin is left to the server. -/
theorem id_token_no_credentials {c : Config} {r : Request} {read : Bool} {t : Target} (hi : c.auth = .idToken) :
    route c r read ≠ .direct t .include := by
  intro h
  cases r with
  | other => simp [route] at h
  | uri ot =>
    cases ot with
    | none => simp [route] at h
    | some t' => cases_route c t' read

/-- Another origin gets no credentials, whoever asks and whatever the method. -/
theorem untrusted_omit {c : Config} {r : Request} {read : Bool} {t : Target} {cr : Credentials}
    (h : route c r read = .direct t cr) (hu : c.trusted.contains t.origin = false) : cr = .omit := by
  cases cr
  · have := credentials_trusted h
    rw [hu] at this
    cases this
  · rfl

/-- A direct request is for the document the `?uri=` names, which is `http(s)`, not on the page's origin and not mapped. -/
theorem direct_target {c : Config} {r : Request} {read : Bool} {t : Target} {cr : Credentials}
    (h : route c r read = .direct t cr) :
    r = .uri (some t) ∧ t.web = true ∧ (t.origin == c.origin) = false ∧ c.mapped.contains t.doc = false := by
  cases r with
  | other => simp [route] at h
  | uri ot =>
    cases ot with
    | none => simp [route] at h
    | some t' => cases_route c t' read

/-- A mapped document is read from the server's copy of it, which the configuration names. -/
theorem mapped_copy {c : Config} {r : Request} {read : Bool} {d : Str} (h : route c r read = .mapped d) :
    c.mapped.contains d = true := by
  cases r with
  | other => simp [route] at h
  | uri ot =>
    cases ot with
    | none => simp [route] at h
    | some t' => cases_route c t' read

/-! ## The deprecated proxy, where it is still used -/

/-- The proxy delegates the caller (`Proxy.target` in `../auth/`): an authenticated caller, to one of this deployment's
dataspaces, or to another origin for a write. -/
def proxyDelegates (c : Config) (trusted read : Bool) : Bool :=
  c.auth != .anonymous && (trusted || !read)

/-- For a document the wrapper could send directly (`http(s)`, another origin, not mapped), it leaves the request to the
proxy only where the proxy delegates the caller: the proxy is kept for what it does that a direct request cannot. -/
theorem pass_only_where_proxy_delegates {c : Config} {read : Bool} {t : Target}
    (hw' : t.web = true) (ho' : (t.origin == c.origin) = false) (hm' : c.mapped.contains t.doc = false)
    (h : route c (.uri (some t)) read = .pass) : proxyDelegates c (c.trusted.contains t.origin) read = true := by
  cases_route c t read <;> simp_all [proxyDelegates]

/-- A read of another origin goes direct and anonymous, as the proxy sent it (`foreign_read_anonymous`). -/
theorem foreign_read_direct {c : Config} {t : Target}
    (hw : t.web = true) (ho : (t.origin == c.origin) = false) (hm : c.mapped.contains t.doc = false)
    (hu : c.trusted.contains t.origin = false) : route c (.uri (some t)) true = .direct t .omit := by
  simp_all [route]

/-! ## The cases `test/fetch.test.js` runs `route` on -/

private def page : Str := "https://localhost:4443".toList
private def cfg (auth : Auth) : Config :=
  { origin := page, trusted := [page, "https://admin.localhost:4443".toList, "https://other.localhost:4443".toList],
    mapped := ["http://www.w3.org/2000/01/rdf-schema".toList], auth }
private def tgt (o d : String) : Target := ⟨true, o.toList, d.toList⟩

example : route (cfg .webid) (.uri (some (tgt "https://admin.localhost:4443" "https://admin.localhost:4443/acl/"))) false =
    .direct (tgt "https://admin.localhost:4443" "https://admin.localhost:4443/acl/") .include := by decide
example : route (cfg .idToken) (.uri (some (tgt "https://other.localhost:4443" "https://other.localhost:4443/"))) true = .pass := by
  decide
example : route (cfg .webid) (.uri (some (tgt "https://remote.org" "https://remote.org/doc/"))) false = .pass := by decide
example : route (cfg .anonymous) (.uri (some (tgt "https://remote.org" "https://remote.org/sparql"))) false =
    .direct (tgt "https://remote.org" "https://remote.org/sparql") .omit := by decide
example : route (cfg .webid) (.uri (some (tgt "http://www.w3.org" "http://www.w3.org/2000/01/rdf-schema"))) true =
    .mapped "http://www.w3.org/2000/01/rdf-schema".toList := by decide

end LdhClient.Fetch
