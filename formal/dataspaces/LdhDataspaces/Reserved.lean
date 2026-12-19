/-
The platform's own paths: `Dispatcher`'s literal `@Path` templates, as JAX-RS matches them, and why no document is on
one or beneath one.

`Deployment.reserved` is a parameter of the routing theorems, which hold whatever it is. This gives it the shape
`Dispatcher` has. Each of its own paths is a sub-resource locator, whose template JAX-RS matches followed by any
suffix (`(/.*)?`, JAX-RS 3.1 §3.7.3), and which it prefers to the documents' `{path: .*}`, since that has no literal
character. So a template claims its path, the path with a slash, and everything beneath it; the classes it returns
declare no sub-path, so beneath it matching answers `404`. Jersey drops a template's trailing slash (`ns/{slug}/`
matches `ns/foo`). A `PUT` beneath one is refused before matching: `AuthorizationFilter` is pre-matching and checks a
missing document's parent, a platform path no authorization names, so the answer is `403`. Either way it is no
document.

What keeps documents off these paths is not the trailing slash: `sparql/` and `ns/foo/` end in one, as every
document does (`slash_not_separator`). It is the order of routing: a request on a platform path never reaches the
graph store (`route`), so no document is created on one (`step_clear`) or beneath one (`stored_not_beneath`).
-/
import LdhDataspaces.Theorems

namespace LdhDataspaces

/-! ## Templates -/

/-- A template's token: a literal character, or a variable, which matches one or more characters other than `/`
(JAX-RS's default `[^/]+`). -/
inductive Tok where
  | lit (c : Char)
  | var
deriving DecidableEq, Repr

abbrev Template := List Tok

def lits (s : String) : Template := s.toList.map .lit

/-- `Dispatcher`'s own paths, decoded as Jersey matches them (`sign up`, not `sign%20up`), the trailing slash of
`ns/{slug}/` dropped. -/
def sparqlT : Template := lits "sparql"
def nsT : Template := lits "ns"
def subOntologyT : Template := lits "ns/" ++ [.var]
def signUpT : Template := lits "sign up"
def accessT : Template := lits "access"
def accessRequestT : Template := lits "access/request"
def uploadT : Template := lits "uploads/" ++ [.var]
def clearT : Template := lits "clear"
def contextT : Template := lits "context"
def settingsT : Template := lits "settings"
def voidT : Template := lits ".well-known/void"

def dispatcher : List Template :=
  [sparqlT, nsT, subOntologyT, signUpT, accessT, accessRequestT, uploadT, clearT, contextT, settingsT, voidT]

/-- A variable is followed by the end of the template or by `/`, so matching it greedily is matching the regex. -/
def wellFormed : Template → Bool
  | [] => true
  | .var :: [] => true
  | .var :: .lit '/' :: ts => wellFormed (.lit '/' :: ts)
  | .var :: _ => false
  | .lit _ :: ts => wellFormed ts

theorem dispatcher_wellFormed : dispatcher.all wellFormed = true := by decide

/-! ## Matching -/

/-- The longest prefix with no `/`, and the rest. -/
def segRun : Str → Str × Str
  | [] => ([], [])
  | c :: cs => if c = '/' then ([], c :: cs) else ((segRun cs).1.cons c, (segRun cs).2)

/-- What a template leaves of a path after matching it from the start, if it does. -/
def matchT : Template → Str → Option Str
  | [], p => some p
  | .lit c :: ts, x :: p => if x = c then matchT ts p else none
  | .lit _ :: _, [] => none
  | .var :: ts, p => if (segRun p).1 = [] then none else matchT ts (segRun p).2

/-- A template claims a path when what it leaves is nothing or starts with `/`: the regex `T(/.*)?`. -/
def claims (t : Template) (p : Str) : Bool :=
  match matchT t p with
  | some r => r.isEmpty || r.head? == some '/'
  | none => false

/-- JAX-RS's first sort key: the number of literal characters. -/
def litCount (t : Template) : Nat := t.countP (· != .var)

/-- Of the templates that claim a path, the first with the most literal characters (JAX-RS 3.1 §3.7.2, step 2). -/
def dispatch (ts : List Template) (p : Str) : Option Template :=
  ts.foldl (fun best t =>
    if claims t p && (match best with | none => true | some b => decide (litCount b < litCount t)) then some t
    else best) none

inductive Outcome where
  /-- the platform's resource for this template -/
  | platform (t : Template)
  /-- beneath a template: its class declares no sub-path -/
  | notFound
  /-- the catch-all `{path: .*}`: a mount or the documents -/
  | documents
deriving DecidableEq, Repr

/-- Where `Dispatcher` sends the path of a request, the part after its origin's `/`. -/
def outcome (ts : List Template) (p : Str) : Outcome :=
  match dispatch ts p with
  | none => .documents
  | some t => match matchT t p with
    | some r => if r.isEmpty || r == ['/'] then .platform t else .notFound
    | none => .documents

/-! ## Conformance: Jersey 3.1.11 on `Dispatcher`'s templates -/

/-- The outcomes Jersey gave a replica of `Dispatcher`'s annotations, path by path. -/
def jerseyCases : List (String × Outcome) :=
  [("", .documents), ("foo/", .documents),
   ("sparql", .platform sparqlT), ("sparql/", .platform sparqlT), ("sparql/foo/", .notFound),
   ("sparql/foo", .notFound), ("sparqlx/", .documents),
   ("ns", .platform nsT), ("ns/", .platform nsT), ("ns/foo", .platform subOntologyT),
   ("ns/foo/", .platform subOntologyT), ("ns/foo/bar/", .notFound),
   ("context/", .platform contextT), ("context/foo/", .notFound), ("settings/", .platform settingsT),
   ("uploads/abc", .platform uploadT), ("uploads/abc/", .platform uploadT), ("uploads/", .documents),
   ("uploads/abc/def/", .notFound),
   ("access/", .platform accessT), ("access/request/", .platform accessRequestT), ("access/requestx/", .notFound),
   ("sign up/", .platform signUpT), (".well-known/void/", .platform voidT), (".well-known/", .documents),
   ("clear/x/", .notFound)]

theorem dispatcher_conforms : jerseyCases.all (fun (p, o) => outcome dispatcher p.toList == o) = true := by decide

/-- The trailing slash does not tell the platform's paths from documents: these two end in one, as every document
does, and are the platform's. -/
theorem slash_not_separator :
    slashed "sparql/".toList = true ∧ outcome dispatcher "sparql/".toList = .platform sparqlT ∧
    slashed "ns/foo/".toList = true ∧ outcome dispatcher "ns/foo/".toList = .platform subOntologyT := by
  decide

/-! ## A platform path owns its subtree -/

theorem segRun_rest (p : Str) : (segRun p).2 = [] ∨ (segRun p).2.head? = some '/' := by
  induction p with
  | nil => simp [segRun]
  | cons c cs ih =>
    unfold segRun
    split
    · next h => subst h; simp
    · exact ih

/-- Appending to a path past the end of the run: the run is the same, the rest is extended. -/
theorem segRun_append {p s : Str} (hs : (segRun p).2 = [] → s = [] ∨ s.head? = some '/') :
    segRun (p ++ s) = ((segRun p).1, (segRun p).2 ++ s) := by
  induction p with
  | nil =>
    have hs' : s = [] ∨ s.head? = some '/' := hs (by simp [segRun])
    rcases hs' with h | h
    · subst h; rfl
    · cases s with
      | nil => rfl
      | cons c cs => simp at h; subst h; simp [segRun]
  | cons c cs ih =>
    by_cases h : c = '/'
    · subst h; simp [segRun]
    · have hs' : (segRun cs).2 = [] → s = [] ∨ s.head? = some '/' := by simpa [segRun, h] using hs
      simp [segRun, h, ih hs']

theorem matchT_nil {t : Template} {r : Str} (h : matchT t [] = some r) : r = [] := by
  cases t with
  | nil => simp [matchT] at h; first | exact h | exact h.symm
  | cons k ts =>
    cases k with
    | lit c => simp [matchT] at h
    | var => simp [matchT, segRun] at h

/-- What a template leaves of a path extends with the path, provided that, when it leaves nothing, what is appended
starts a new segment. -/
theorem matchT_append {t : Template} {p r s : Str} (h : matchT t p = some r)
    (hs : r = [] → s = [] ∨ s.head? = some '/') : matchT t (p ++ s) = some (r ++ s) := by
  induction t generalizing p r with
  | nil => simp [matchT] at h; subst h; simp [matchT]
  | cons k ts ih =>
    cases k with
    | lit c =>
      cases p with
      | nil => simp [matchT] at h
      | cons x p =>
        simp only [matchT, List.cons_append] at h ⊢
        split at h
        · next hx => simp only [hx, if_true]; exact ih h hs
        · cases h
    | var =>
      simp only [matchT] at h ⊢
      split at h
      · cases h
      · next hrun =>
        have hr1 : (segRun p).2 = [] → s = [] ∨ s.head? = some '/' := by
          intro he
          rw [he] at h
          exact hs (matchT_nil h)
        rw [segRun_append hr1]
        simp only [hrun, if_false]
        exact ih h hs

theorem dispatch_isSome_iff (ts : List Template) (p : Str) :
    (dispatch ts p).isSome = true ↔ ∃ t ∈ ts, claims t p = true := by
  suffices ∀ (rest : List Template) (best : Option Template),
      (rest.foldl (fun best t =>
        if claims t p && (match best with | none => true | some b => decide (litCount b < litCount t)) then some t
        else best) best).isSome = true ↔ best.isSome = true ∨ ∃ t ∈ rest, claims t p = true by
    simpa [dispatch] using this ts none
  intro rest
  induction rest with
  | nil => intro best; simp
  | cons t rest ih =>
    intro best
    rw [List.foldl_cons, ih]
    by_cases hc : claims t p = true
    · cases best with
      | none => simp [hc]
      | some b =>
        constructor
        · intro _; exact Or.inl rfl
        · intro _; left; by_cases hlt : litCount b < litCount t <;> simp [hc, hlt]
    · have : (claims t p && (match best with | none => true | some b => decide (litCount b < litCount t))) = false := by
        simp [hc]
      rw [this]
      simp only [Bool.false_eq_true, if_false, List.mem_cons, exists_eq_or_imp, hc, false_or]

/-- Whatever lies beneath a platform path is the platform's too. -/
theorem reserved_subtree {ts : List Template} {p : Str} (q : Str) (h : (dispatch ts p).isSome = true) :
    (dispatch ts (p ++ '/' :: q)).isSome = true := by
  obtain ⟨t, ht, hc⟩ := (dispatch_isSome_iff ts p).mp h
  refine (dispatch_isSome_iff ts _).mpr ⟨t, ht, ?_⟩
  unfold claims at hc ⊢
  split at hc
  · next r hm =>
    rw [matchT_append hm (fun _ => Or.inr rfl)]
    cases r <;> simp_all
  · cases hc

/-! ## No document on a platform path, nor beneath one -/

/-- `Deployment.reserved` is `Dispatcher`'s: on a dataspace's origin, a URI is reserved when its path is claimed by
one of the templates. -/
def pathOf (o u : Str) : Option Str := if (o ++ ['/']).isPrefixOf u then some (u.drop (o.length + 1)) else none

def Dispatches (D : Deployment) (ts : List Template) : Prop :=
  ∀ u ds, matchApp D u = some ds →
    D.reserved u = (match pathOf ds.origin u with | some p => (dispatch ts p).isSome | none => false)

/-- No stored document is on a platform path. -/
def Clear (D : Deployment) (docs : Docs) : Prop := ∀ id, ∀ d ∈ docs id, D.reserved d = false

/-- Every stored document ends in a slash. -/
def Slashed (docs : Docs) : Prop := ∀ id, ∀ d ∈ docs id, slashed d = true

theorem route_platform {D : Deployment} {u : Str} {ds : Dataspace} (h : route D u = .platform ds) :
    matchApp D u = some ds ∧ D.reserved u = true := by
  unfold route at h
  split at h
  · cases h
  · next ds' hds =>
    split at h
    · next hr => cases h; exact ⟨hds, hr⟩
    · split at h <;> cases h

/-- A document a request stores was already stored, or is the request URI, routed to the documents and ending in a
slash. -/
theorem step_new {Agent : Type} {D : Deployment} {allow : Decide Agent} {refuse : Str → Bool} {a : Agent}
    {meth : Method} {u : Str} {docs : Docs} {j : Nat} {d : Str} (hd : d ∈ (step D allow refuse a meth u docs).2 j) :
    d ∈ docs j ∨ (d = u ∧ (∃ ds, route D u = .document ds) ∧ slashed u = true) := by
  unfold step at hd
  split at hd
  · exact Or.inl hd
  · split at hd <;> exact Or.inl hd
  · split at hd <;> exact Or.inl hd
  · next ds hr =>
    split at hd
    · exact Or.inl hd
    · split at hd
      · split at hd
        · exact Or.inl hd
        · next hsl =>
          split at hd
          · exact Or.inl hd
          · split at hd
            · exact Or.inl hd
            · split at hd
              · exact Or.inl hd
              · by_cases hj : j = ds.id
                · subst hj
                  dsimp only at hd; rw [setDocs_same] at hd
                  rcases List.mem_cons.mp hd with hd | hd
                  · exact Or.inr ⟨hd, ⟨ds, hr⟩, by simpa using hsl⟩
                  · exact Or.inl hd
                · dsimp only at hd; rw [setDocs_other _ _ hj] at hd
                  exact Or.inl hd
      · by_cases hj : j = ds.id
        · subst hj
          dsimp only at hd; rw [setDocs_same] at hd
          exact Or.inl (List.mem_of_mem_erase hd)
        · dsimp only at hd; rw [setDocs_other _ _ hj] at hd
          exact Or.inl hd
      · exact Or.inl hd

/-- Every request keeps every stored document off the platform's paths: one on a platform path never reaches the
graph store. -/
theorem step_clear {Agent : Type} {D : Deployment} {allow : Decide Agent} {refuse : Str → Bool} {a : Agent}
    {meth : Method} {u : Str} {docs : Docs} (hc : Clear D docs) : Clear D (step D allow refuse a meth u docs).2 := by
  intro j d hd
  rcases step_new hd with hd | ⟨rfl, ⟨ds, hr⟩, _⟩
  · exact hc j d hd
  · exact (route_document hr).2.1

/-- Every request keeps every stored document ending in a slash. -/
theorem step_slashed {Agent : Type} {D : Deployment} {allow : Decide Agent} {refuse : Str → Bool} {a : Agent}
    {meth : Method} {u : Str} {docs : Docs} (hs : Slashed docs) : Slashed (step D allow refuse a meth u docs).2 := by
  intro j d hd
  rcases step_new hd with hd | ⟨rfl, _, hsl⟩
  · exact hs j d hd
  · exact hsl

/-- So no stored document is ever routed to the platform. -/
theorem stored_not_platform {D : Deployment} {docs : Docs} (hc : Clear D docs) {id : Nat} {d : Str}
    (hd : d ∈ docs id) (ds : Dataspace) : route D d ≠ .platform ds := by
  intro h
  have := (route_platform h).2
  rw [hc id d hd] at this
  cases this

/-- Nor beneath a platform path: with `Dispatcher`'s templates, a stored document's path has no platform path as an
ancestor, whose subtree the platform owns whole. -/
theorem stored_not_beneath {D : Deployment} {ts : List Template} (hD : Dispatches D ts) {docs : Docs}
    (hc : Clear D docs) {id : Nat} {d : Str} (hd : d ∈ docs id) {ds : Dataspace} (hm : matchApp D d = some ds)
    {p q : Str} (hp : pathOf ds.origin d = some (p ++ '/' :: q)) : (dispatch ts p).isSome = false := by
  have h := hD d ds hm
  rw [hc id d hd, hp] at h
  cases hb : (dispatch ts p).isSome
  · rfl
  · have := reserved_subtree q hb
    simp [this] at h

end LdhDataspaces
