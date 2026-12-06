/-
Mounts: part of the deployment's URI space mapped onto another server's. A URI is a string here, as `MountImpl`
compares it: scheme, authority and raw path (`withoutQuery`, which also lower-cases the scheme and authority), the
query string kept apart. Nothing parses a URI; each definition is the string operation it names.
-/
namespace LdhDataspaces

/-- A URI without its query string, as `MountImpl.withoutQuery` gives it. -/
abbrev Str := List Char

/-- `MountImpl.isSubtree`: a mount point whose path ends with `/` maps its subtree. -/
def subtree (p : Str) : Bool := p.getLast? == some '/'

/-- `MountImpl.matches`: a subtree mount point maps every URI it is a prefix of, any other exactly its own URI. -/
def mounted (p u : Str) : Bool := if subtree p then p.isPrefixOf u else u == p

/-- `MountImpl.isUnder`: mounted, or beneath the mount point in the path hierarchy - where a document could not be
reached, or would hang off a URI that is another server's. -/
def isUnder (p u : Str) : Bool := mounted p u || (p ++ ['/']).isPrefixOf u

/-- A mount: `lds:mountPoint` and `lds:target`. -/
structure Mount where
  point : Str
  target : Str
deriving DecidableEq, Repr

/-- `MountImpl.getTarget(mountPoint, target, uri)` without the query string, which passes through: the target, then
the rest of the path after the mount point. -/
def forward (m : Mount) (u : Str) : Str := m.target ++ u.drop m.point.length

/-- One step of `Application.matchMount`'s loop: a mount whose point mounted replaces the one found so far when its
point is strictly longer (`point.toString().length() > longestLength`, starting from -1). -/
def better (u : Str) (best : Option Mount) (m : Mount) : Option Mount :=
  if mounted m.point u && (match best with | none => true | some b => decide (b.point.length < m.point.length))
  then some m else best

/-- `Application.matchMount`: of the mounts whose point mounted the URI, the first with the longest point. -/
def matchMount (ms : List Mount) (u : Str) : Option Mount := ms.foldl (better u) none

theorem mounted_isUnder {p u : Str} (h : mounted p u = true) : isUnder p u = true := by
  simp [isUnder, h]

/-- A matching mount point is a prefix of the URI: the rest is what follows it. -/
theorem mounted_prefix {p u : Str} (h : mounted p u = true) : p <+: u := by
  unfold mounted at h
  split at h
  · exact List.isPrefixOf_iff_prefix.mp h
  · have : u = p := by simpa using h
    subst this; exact List.prefix_refl u

/-- Forwarding keeps the rest of the path: the mount point and the rest are the URI, the target and the rest what is
forwarded. -/
theorem forward_rest {m : Mount} {u : Str} (h : mounted m.point u = true) :
    m.point ++ u.drop m.point.length = u ∧ forward m u = m.target ++ u.drop m.point.length :=
  ⟨List.prefix_iff_eq_append.mp (mounted_prefix h), rfl⟩

/-- An exact mount point forwards to its target, nothing appended. -/
theorem forward_exact {m : Mount} {u : Str} (hs : subtree m.point = false) (h : mounted m.point u = true) :
    forward m u = m.target := by
  simp [mounted, hs] at h
  subst h
  simp [forward]

/-- What the loop's accumulator says of the mounts it has seen. -/
def Found (u : Str) (seen : List Mount) : Option Mount → Prop
  | none => ∀ m ∈ seen, mounted m.point u = false
  | some b => b ∈ seen ∧ mounted b.point u = true ∧
      ∀ m ∈ seen, mounted m.point u = true → m.point.length ≤ b.point.length

theorem found_better {u : Str} {seen : List Mount} {best : Option Mount} {m : Mount} (h : Found u seen best) :
    Found u (seen ++ [m]) (better u best m) := by
  unfold better
  cases best with
  | none =>
    by_cases hm : mounted m.point u = true
    · simp only [hm, Bool.true_and, decide_true, ↓reduceIte, Found]
      refine ⟨by simp, trivial, ?_⟩
      intro x hx hxm
      rcases List.mem_append.mp hx with hx | hx
      · have := h x hx; simp_all
      · simp at hx; subst hx; exact Nat.le_refl _
    · have hm' : mounted m.point u = false := by simpa using hm
      simp only [hm', Bool.false_and, Bool.false_eq_true, ↓reduceIte, Found]
      intro x hx
      rcases List.mem_append.mp hx with hx | hx
      · exact h x hx
      · simp at hx; subst hx; exact hm'
  | some b =>
    obtain ⟨hb, hbm, hlong⟩ := h
    by_cases hm : mounted m.point u = true ∧ b.point.length < m.point.length
    · obtain ⟨hm, hlt⟩ := hm
      simp only [hm, hlt, decide_true, Bool.and_self, ↓reduceIte, Found]
      refine ⟨by simp, trivial, ?_⟩
      intro x hx hxm
      rcases List.mem_append.mp hx with hx | hx
      · have := hlong x hx hxm; omega
      · simp at hx; subst hx; exact Nat.le_refl _
    · have hcond : (mounted m.point u && decide (b.point.length < m.point.length)) = false := by
        cases hmu : mounted m.point u <;> simp_all
      simp only [hcond, Bool.false_eq_true, ↓reduceIte, Found]
      refine ⟨List.mem_append_left _ hb, hbm, ?_⟩
      intro x hx hxm
      rcases List.mem_append.mp hx with hx | hx
      · exact hlong x hx hxm
      · simp at hx; subst hx
        have : ¬ b.point.length < x.point.length := fun hlt => hm ⟨hxm, hlt⟩
        omega

theorem found_foldl {u : Str} (rest : List Mount) :
    ∀ (seen : List Mount) (best : Option Mount), Found u seen best → Found u (seen ++ rest) (rest.foldl (better u) best) := by
  induction rest with
  | nil => intro seen best h; simpa using h
  | cons m rest ih =>
    intro seen best h
    have := ih (seen ++ [m]) (better u best m) (found_better h)
    simpa [List.foldl_cons, List.append_assoc] using this

/-- What `matchMount` finds: no mount when none matches; otherwise one of them that matches, with a point at least as
long as every other matching one's. -/
theorem matchMount_found (ms : List Mount) (u : Str) : Found u ms (matchMount ms u) := by
  have := found_foldl (u := u) ms [] none (by intro m hm; simp at hm)
  simpa [matchMount] using this

theorem matchMount_some {ms : List Mount} {u : Str} {m : Mount} (h : matchMount ms u = some m) :
    m ∈ ms ∧ mounted m.point u = true ∧ ∀ m' ∈ ms, mounted m'.point u = true → m'.point.length ≤ m.point.length := by
  have := matchMount_found ms u
  rw [h] at this
  exact this

theorem matchMount_none {ms : List Mount} {u : Str} (h : matchMount ms u = none) :
    ∀ m ∈ ms, mounted m.point u = false := by
  have := matchMount_found ms u
  rw [h] at this
  exact this

/-- Two matching mount points of the same length are the same point: so with no two mounts at one point,
the longest match is unique. -/
theorem mounted_same_length {p q u : Str} (hp : mounted p u = true) (hq : mounted q u = true)
    (hl : p.length = q.length) : p = q := by
  have ep := List.prefix_iff_eq_append.mp (mounted_prefix hp)
  have eq := List.prefix_iff_eq_append.mp (mounted_prefix hq)
  have h1 : u.take p.length = p := by
    have := congrArg (List.take p.length) ep; simpa using this.symm
  have h2 : u.take q.length = q := by
    have := congrArg (List.take q.length) eq; simpa using this.symm
  rw [← h1, ← h2, hl]

end LdhDataspaces
