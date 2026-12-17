/-
What the deployment guarantees of every request.
-/
import LdhDataspaces.Step

namespace LdhDataspaces

/-! ## Routing -/

/-- A mounted request is on a dataspace's origin, and goes to a mount whose point maps it, the longest that does. -/
theorem route_mount {D : Deployment} {u : Str} {ds : Dataspace} {m : Mount} (h : route D u = .mount ds m) :
    matchApp D u = some ds ∧ m ∈ D.mounts ∧ mounted m.point u = true ∧
      ∀ m' ∈ D.mounts, mounted m'.point u = true → m'.point.length ≤ m.point.length := by
  unfold route at h
  split at h
  · cases h
  · rename_i ds' hds
    split at h
    · cases h
    · split at h
      · rename_i m' hm
        cases h
        exact ⟨hds, matchMount_some hm⟩
      · cases h

/-- A request goes to the documents only where no mount maps it. -/
theorem route_document {D : Deployment} {u : Str} {ds : Dataspace} (h : route D u = .document ds) :
    matchApp D u = some ds ∧ D.reserved u = false ∧ ∀ m ∈ D.mounts, mounted m.point u = false := by
  unfold route at h
  split at h
  · cases h
  · rename_i ds' hds
    split at h
    · cases h
    · rename_i hr
      split at h
      · cases h
      · rename_i hm
        cases h
        exact ⟨hds, by simpa using hr, matchMount_none hm⟩

/-! ## No document under a mount point -/

/-- In a sound deployment no stored document is ever routed to a mount: a mount hides nothing. -/
theorem stored_not_mounted {D : Deployment} {docs : Docs} (hs : Sound D docs) {id : Nat} {d : Str}
    (hd : d ∈ docs id) (ds : Dataspace) (m : Mount) : route D d ≠ .mount ds m := by
  intro h
  obtain ⟨_, hm, hmu, _⟩ := route_mount h
  have := hs id d hd m hm
  rw [mounted_isUnder hmu] at this
  cases this

theorem setDocs_same (docs : Docs) (id : Nat) (v : List Str) : setDocs docs id v id = v := by simp [setDocs]

theorem setDocs_other (docs : Docs) {id j : Nat} (v : List Str) (h : j ≠ id) : setDocs docs id v j = docs j := by
  simp [setDocs, h]

/-- Every request keeps the deployment sound: the one that would create a document under a mount point is refused. -/
theorem step_sound {Agent : Type} {D : Deployment} {allow : Decide Agent} {refuse : Str → Bool} {a : Agent}
    {meth : Method} {u : Str} {docs : Docs} (hs : Sound D docs) : Sound D (step D allow refuse a meth u docs).2 := by
  unfold step
  split
  · exact hs
  · split <;> exact hs
  · split <;> exact hs
  · rename_i ds _
    split
    · exact hs
    · split
      · split
        · exact hs
        · split
          · exact hs
          · split
            · exact hs
            · split
              · exact hs
              · rename_i hfree
                intro j d hd m hm
                by_cases hj : j = ds.id
                · subst hj
                  dsimp only at hd; rw [setDocs_same] at hd
                  rcases List.mem_cons.mp hd with hd | hd
                  · subst hd
                    simp only [List.any_eq_true, not_exists, not_and, Bool.not_eq_true] at hfree
                    exact hfree m hm
                  · exact hs _ d hd m hm
                · dsimp only at hd; rw [setDocs_other _ _ hj] at hd
                  exact hs j d hd m hm
      · intro j d hd m hm
        by_cases hj : j = ds.id
        · subst hj
          dsimp only at hd; rw [setDocs_same] at hd
          exact hs _ d (List.mem_of_mem_erase hd) m hm
        · dsimp only at hd; rw [setDocs_other _ _ hj] at hd
          exact hs j d hd m hm
      · exact hs

/-- A mount added over no document keeps the deployment sound. -/
theorem addMount_sound {D : Deployment} {docs : Docs} {m : Mount} (hs : Sound D docs)
    (hfree : ∀ id, underFree m.point (docs id) = true) : Sound (addMount D m) docs := by
  intro id d hd m' hm'
  rcases List.mem_cons.mp hm' with h | h
  · subst h
    have := hfree id
    simp only [underFree, List.all_eq_true, Bool.not_eq_true'] at this
    exact this d hd
  · exact hs id d hd m' h

/-! ## Isolation: a request changes only its own dataspace's documents -/

/-- A request that changes a dataspace's documents is a document request routed to that dataspace. -/
theorem step_isolated {Agent : Type} {D : Deployment} {allow : Decide Agent} {refuse : Str → Bool} {a : Agent}
    {meth : Method} {u : Str} {docs : Docs} {j : Nat} (h : (step D allow refuse a meth u docs).2 j ≠ docs j) :
    ∃ ds, route D u = .document ds ∧ ds.id = j ∧ allow ds a meth u = true := by
  unfold step at h
  split at h
  · exact absurd rfl h
  · split at h <;> exact absurd rfl h
  · split at h <;> exact absurd rfl h
  · rename_i ds hr
    split at h
    · exact absurd rfl h
    · rename_i hallow
      have hal : allow ds a meth u = true := by simpa using hallow
      refine ⟨ds, hr, ?_, hal⟩
      by_cases hj : j = ds.id
      · exact hj.symm
      · exfalso
        split at h
        · split at h
          · exact h rfl
          · split at h
            · exact h rfl
            · split at h
              · exact h rfl
              · split at h
                · exact h rfl
                · exact h (setDocs_other _ _ hj)
        · exact h (setDocs_other _ _ hj)
        · exact h rfl

/-- A mounted request, or one of the platform's own resources, changes no dataspace's documents: what a mount's target
does is its own server's. -/
theorem step_mount_keeps {Agent : Type} {D : Deployment} {allow : Decide Agent} {refuse : Str → Bool} {a : Agent}
    {meth : Method} {u : Str} {docs : Docs} {ds : Dataspace} {m : Mount} (hr : route D u = .mount ds m) :
    (step D allow refuse a meth u docs).2 = docs := by
  simp only [step, hr]
  split <;> rfl

/-! ## Decisions are local, and nothing is forwarded without one -/

/-- Only the decision of the dataspace a request is routed to counts: two deployments of authorizations that agree on
it give the same answer and the same documents. -/
theorem step_local {Agent : Type} {D : Deployment} {allow allow' : Decide Agent} {refuse : Str → Bool} {a : Agent}
    {meth : Method} {u : Str} {docs : Docs}
    (h : ∀ ds, (route D u).dataspace = some ds → allow ds a meth u = allow' ds a meth u) :
    step D allow refuse a meth u docs = step D allow' refuse a meth u docs := by
  unfold step
  split
  · rfl
  · rename_i ds hr
    have := h ds (by rw [hr]; rfl)
    rw [this]
  · rename_i ds m hr
    have := h ds (by rw [hr]; rfl)
    rw [this]
  · rename_i ds hr
    have := h ds (by rw [hr]; rfl)
    rw [this]

/-- A request is forwarded only to the target of the mount that maps it, and only when the dataspace whose origin it
is on allows it: a mount is no way around access control. -/
theorem forwarded_allowed {Agent : Type} {D : Deployment} {allow : Decide Agent} {refuse : Str → Bool} {a : Agent}
    {meth : Method} {u : Str} {docs : Docs} {t : Str} (h : (step D allow refuse a meth u docs).1 = .forwarded t) :
    ∃ ds m, route D u = .mount ds m ∧ allow ds a meth u = true ∧ t = forward m u := by
  unfold step at h
  split at h
  · cases h
  · split at h <;> cases h
  · rename_i ds m hr
    split at h
    · rename_i hal
      cases h
      exact ⟨ds, m, hr, hal, rfl⟩
    · cases h
  · rename_i ds hr
    split at h
    · cases h
    · split at h
      · split at h
        · cases h
        · split at h
          · cases h
          · split at h
            · cases h
            · split at h <;> cases h
      · cases h
      · cases h

end LdhDataspaces
