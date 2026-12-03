/-
The link to a resource named in data read from a service (`ldh:resource-href`, `imports/default.xsl`), and what the
page it opens reads back from it (`ldh:parse-href`). A service that says `ldh:dereferenceable false` describes the
resources its results name itself, and they have no documents: the link is a `DESCRIBE` of the resource on the
service's endpoint, carrying the service as the `service` display parameter. Any other link is to the resource's
document, as before.
-/
import LdhClient.Href

namespace LdhClient

def uriKey : Str := ['u', 'r', 'i']
def queryKey : Str := ['q', 'u', 'e', 'r', 'y']
def serviceKey : Str := ['s', 'e', 'r', 'v', 'i', 'c', 'e']

/-- An `sd:Service` as the client has its description: its URI, whether what it names has documents
(`ldh:is-dereferenceable`: true unless it says `ldh:dereferenceable false`), and its `sd:endpoint`. -/
structure Service where
  uri : Str
  dereferenceable : Bool
  endpoint : Option Str

/-- `'DESCRIBE <' || $uri || '>'` -/
def describe (u : Str) : Str := ['D', 'E', 'S', 'C', 'R', 'I', 'B', 'E', ' ', '<'] ++ u ++ ['>']

/-- `ac:build-uri($endpoint, map{ 'query': 'DESCRIBE <' || $uri || '>' })` -/
def describeUri (Q : Query) (e u : Str) : Str := buildUri Q e (Q.single queryKey (describe u))

/-- `ldh:resource-href($uri, $fragment, $service)` on the page `page`. -/
def resourceHref (Q : Query) (page u : Str) (frag : Option Str) : Option Service → Option Str
  | some ⟨s, false, some e⟩ => href Q page (some (describeUri Q e u)) (Q.single serviceKey s) none
  | _ => href Q page (some (docUri u)) Q.empty frag

/-- What `ldh:parse-href` reads of a query map: one key's value, and the map without a key. The laws are what
`ac:build-uri`'s `encode-for-uri` and `ldh:parse-query-params`' `ldh:url-decode` give: a query string has no `#`, and
parsing it gives back the map. Kept apart from `Query`, which the href cases instantiate without encoding. -/
structure Display (Q : Query) where
  get : Str → Q.P → Option Str
  remove : Str → Q.P → Q.P
  get_single : ∀ k k' v, get k (Q.single k' v) = if k = k' then some v else none
  /-- `map:merge((map{ 'uri': $uri }, $q))`: the caller's `uri`, if it has one, else `$uri` -/
  get_withUri : ∀ u q, get uriKey (Q.withUri u q) = (get uriKey q).or (some u)
  remove_withUri : ∀ u q, get uriKey q = none → remove uriKey (Q.withUri u q) = q
  string_withUri : ∀ u q, ∃ s, Q.string (Q.withUri u q) = '?' :: s
  parse_string : ∀ q s, Q.string q = '?' :: s → Q.parse s = q
  no_hash : ∀ q, '#' ∉ Q.string q

/-- What a page opened from a link reads back from it: the document, and the display parameters. -/
structure Opened (Q : Query) where
  doc : Str
  params : Q.P

/-- `ldh:parse-href($href)` on the page `page`, without the fragment. -/
def parseHref (Q : Query) (D : Display Q) (page r : Str) : Opened Q :=
  let qp := Q.parse (after '?' (docUri r))
  if !isLocal page r then ⟨docUri r, Q.empty⟩
  else match D.get uriKey qp with
    | some u => ⟨docUri u, D.remove uriKey qp⟩
    | none => ⟨absPath r, qp⟩

/-- The service a page opened with these parameters links what it names by: the one its `service` display parameter
names, as the client loads its description (`ldh:load-service`). -/
def pageService (Q : Query) (D : Display Q) (load : Str → Option Service) (o : Opened Q) : Option Service :=
  (D.get serviceKey o.params).bind load

section lemmas

theorem not_mem_takeWhile {c : Char} : ∀ {u : Str}, c ∉ u.takeWhile (· != c)
  | [] => by simp
  | a :: u => by
    simp only [List.takeWhile_cons]
    split
    · rename_i h
      simp only [List.mem_cons, not_or]
      exact ⟨fun e => by subst e; simp at h, not_mem_takeWhile⟩
    · simp

theorem not_mem_of_takeWhile {c d : Char} {u : Str} (h : d ∉ u) : d ∉ u.takeWhile (· != c) :=
  fun m => h ((List.takeWhile_prefix _).subset m)

/-- `ac:absolute-path` leaves no `?`. -/
theorem absPath_noq (u : Str) : '?' ∉ absPath u := by
  unfold absPath before
  split
  · exact not_mem_takeWhile
  · rename_i hq
    have : '?' ∉ u := by simpa using hq
    split
    · exact not_mem_of_takeWhile this
    · exact this

theorem docUri_of_noHash {u : Str} (h : '#' ∉ u) : docUri u = u := by
  have : u.contains '#' = false := by simpa using h
  simp only [docUri, this, Bool.false_eq_true, if_false]

theorem after_of_noq {a s : Str} (h : '?' ∉ a) : after '?' (a ++ '?' :: s) = s := by
  unfold after
  rw [List.dropWhile_append_of_pos (fun x hx => by
    have : x ≠ '?' := fun e => h (e ▸ hx)
    simpa using this)]
  simp

theorem page_prefix_absPath {page : Str} (hp : Page page) : origin page ++ ['/'] <+: absPath page := by
  obtain ⟨sch, auth, rest, hs, rfl, ha, hsl, hq, hh, hn⟩ := hp.shape
  have ho := origin_page hs ha hsl hn
  have schq : '?' ∉ sch ∧ '#' ∉ sch := by rcases hs with rfl | rfl <;> simp [http, https]
  have oq : '?' ∉ origin (sch ++ auth ++ '/' :: rest) ++ ['/'] := by rw [ho]; simp [schq.1, hq]
  have oh : '#' ∉ origin (sch ++ auth ++ '/' :: rest) ++ ['/'] := by rw [ho]; simp [schq.2, hh]
  have : origin (sch ++ auth ++ '/' :: rest) ++ ['/'] <+: sch ++ auth ++ '/' :: rest := by
    rw [ho]; exact ⟨rest, by simp⟩
  exact prefix_absPath this oq oh

end lemmas

/-- **A resource link stays on the page's origin**, whatever service the data came from: both kinds are built by
`ldh:href`. -/
theorem resourceHref_same_origin (Q : Query) {page : Str} (hp : Page page) (u : Str) (frag : Option Str)
    (s : Option Service) {r : Str} (h : resourceHref Q page u frag s = some r) : SameOrigin page r := by
  unfold resourceHref at h
  split at h <;> exact href_same_origin Q hp _ _ _ h

/-- **Nothing changes for any other data.** Without a service, or with one whose resources have documents, or one
that names no endpoint, the link is the one every view drew before `ldh:dereferenceable`: to the resource's
document. -/
theorem resourceHref_document (Q : Query) (page u : Str) (frag : Option Str) (s : Option Service)
    (h : ∀ svc e, s ≠ some ⟨svc, false, some e⟩) :
    resourceHref Q page u frag s = href Q page (some (docUri u)) Q.empty frag := by
  unfold resourceHref
  split
  · rename_i svc e; exact absurd rfl (h svc e)
  · rfl

/-- **A link from a service whose resources have no documents is a `DESCRIBE` on it, and the page it opens follows
that service.** On a page `window.location` can be, a link to `u` from a service whose endpoint `e` is on another
origin opens, as `ldh:parse-href` reads it back, the document `e?query=DESCRIBE <u>` with the display parameter
`service` naming the service. So the page links what it names by the same service, once its description is loaded
as it was. -/
theorem resourceHref_follows (Q : Query) (D : Display Q) {page : Str} (hp : Page page) (hph : '#' ∉ absPath page)
    {svc e : Str} (u : Str) (he : e ≠ []) (heh : '#' ∉ e) (hel : isLocal page (describeUri Q e u) = false)
    (frag : Option Str) (load : Str → Option Service) :
    ∃ r, resourceHref Q page u frag (some ⟨svc, false, some e⟩) = some r ∧
      parseHref Q D page r = ⟨describeUri Q e u, Q.single serviceKey svc⟩ ∧
      pageService Q D load (parseHref Q D page r) = load svc := by
  have hne : (describeUri Q e u).isEmpty = false := by
    cases e with
    | nil => exact absurd rfl he
    | cons a e => simp [describeUri, buildUri]
  let q := Q.single serviceKey svc
  let r := absPath page ++ Q.string (Q.withUri (describeUri Q e u) q)
  have hr : resourceHref Q page u frag (some ⟨svc, false, some e⟩) = some r := by
    simp [resourceHref, href, hne, hel, buildUri, tail, r, q]
  refine ⟨r, hr, ?_⟩
  obtain ⟨s, hs⟩ := D.string_withUri (describeUri Q e u) q
  have hrs : r = absPath page ++ '?' :: s := by simp only [r, hs]
  have hrh : '#' ∉ r := by
    simp only [r, List.mem_append, not_or]; exact ⟨hph, D.no_hash _⟩
  have hloc : isLocal page r = true :=
    List.isPrefixOf_iff_prefix.2 ((page_prefix_absPath hp).trans (List.prefix_append _ _))
  have hparse : Q.parse (after '?' (docUri r)) = Q.withUri (describeUri Q e u) q := by
    rw [docUri_of_noHash hrh, hrs, after_of_noq (absPath_noq page)]
    exact D.parse_string _ _ (hs ▸ rfl)
  have hq : D.get uriKey q = none := by
    have hk : (uriKey = serviceKey) = False := by simp [uriKey, serviceKey]
    simp only [q, D.get_single, hk, if_false]
  have hget : D.get uriKey (Q.withUri (describeUri Q e u) q) = some (describeUri Q e u) := by
    rw [D.get_withUri, hq]; rfl
  have hdh : '#' ∉ describeUri Q e u := by
    simp only [describeUri, buildUri, List.mem_append, not_or]; exact ⟨heh, D.no_hash _⟩
  have hp' : parseHref Q D page r = ⟨describeUri Q e u, q⟩ := by
    simp only [parseHref, hloc, Bool.not_true, Bool.false_eq_true, if_false, hparse, hget,
      docUri_of_noHash hdh, D.remove_withUri _ _ hq]
  refine ⟨hp', ?_⟩
  rw [hp']
  simp only [pageService, q, D.get_single, if_true, Option.some_bind]

end LdhClient
