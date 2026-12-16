/-
The plain graph store under the platform, and the platform as layers over it.

The core is the SPARQL Graph Store Protocol and nothing else: a document is there or not, `PUT` replaces its graph,
`POST` adds to it, `DELETE` removes it. Everything else the platform does is one of three layers, and each leaves the
core as it is:

* **the platform's own triples** (`Write`): ownership and containment dropped from a payload, containment, the owner
  and `dh:Item` asserted on a `PUT`, and the refusals that keep the hierarchy. A write of the platform is a plain write
  of the graph the platform made of the request (`write_is_core`), and a triple the platform does not manage is stored
  as it was sent (`put_keeps_unmanaged`, `post_adds_unmanaged`);
* **preconditions** (`Answer.lean`, `ETag.lean`): a request that goes through is that plain write, or changes nothing
  (`answer_is_core_or_nothing`). Preconditions only refuse;
* **versions** (`Memento.lean`): kept beside the store, which a reconcile never touches
  (`versioning_leaves_the_store`).

A read gives the graph the store has (`coreGet`), so what is read after a write is what the write left
(`get_after_put`, `get_after_platform_put`), and the tag a read gives is the one a guarded write is held to
(`Conditional.lean`, `read_then_guarded_write`). Reading over HTTP is layers too, over that plain read:
representations (`Read.lean`), entity tags with the conditional requests that quote them, reads and writes alike
(`Conditional.lean`), and above those a cache beside the server (`Cache.lean`); the SPARQL endpoint is the dataset
asked as a whole (`Query.lean`).
-/
import LdhHttp.Answer

namespace LdhHttp

/-- A request of the Graph Store Protocol, with nothing of the platform's in it. -/
inductive CoreReq where
  /-- Replace the document's graph, or create the document with it. -/
  | put (x : Node) (g : Graph)
  /-- Add to the document's graph. -/
  | post (x : Node) (g : Graph)
  /-- Remove the document. -/
  | delete (x : Node)

def CoreReq.target : CoreReq → Node
  | .put x _ | .post x _ | .delete x => x

/-- What a request leaves of its document, given what is there. -/
def CoreReq.result : CoreReq → Option Graph → Option Graph
  | .put _ g, _ => some g
  | .post _ g, some cur => some fun t => cur t ∨ g t
  | .post _ g, none => some g
  | .delete _, _ => none

/-- The store after a plain request. -/
def core (st : Store) (r : CoreReq) : Store := st.set r.target (r.result (st r.target))

theorem core_at (st : Store) (r : CoreReq) : core st r r.target = r.result (st r.target) := by
  simp [core, Store.set]

/-- A plain request changes its own document only. -/
theorem core_frame (st : Store) (r : CoreReq) {y : Node} (h : y ≠ r.target) : core st r y = st y := by
  simp [core, Store.set, h]

/-- A triple of a document the platform manages itself: its ownership, its containment, and the class `PUT` gives a
document that is not a container. -/
def managed (x : Node) (t : Triple) : Prop := ownership x t ∨ containment x t ∨ t = ⟨x, .rdfType, .dhItem⟩

/-- What a payload is left with once the platform has dropped ownership and containment from it. -/
def kept (x : Node) (payload : Graph) : Graph := fun t => payload t ∧ ¬ ownership x t ∧ ¬ containment x t

theorem containedIn_managed {tr : Tree} {x : Node} {payload : Graph} {t : Triple} (h : containedIn tr x payload t) :
    managed x t :=
  Or.inr (Or.inl ⟨h.props.2.1, h.props.2.2.1⟩)

/-! ## The platform's own triples: a rewrite of the request -/

/-- **A `POST` of the platform is a plain `POST` of what the payload is left with.** -/
theorem post_is_core_post {tr : Tree} {agent : Option Node} {st st' : Store} {x : Node} {payload : Graph}
    (h : Write tr agent st (.post x payload) st') : st' = core st (.post x (kept x payload)) := by
  cases h with
  | post hg _ _ =>
    show _ = st.set x ((CoreReq.post x (kept x payload)).result (st x))
    rw [hg]; rfl

/-- **A `PATCH` is a plain `PUT` of the graph after the update.** -/
theorem patch_is_core_put {tr : Tree} {agent : Option Node} {st st' : Store} {x : Node} {after : Graph}
    (h : Write tr agent st (.patch x after) st') : st' = core st (.put x after) := by
  cases h with
  | patch _ _ _ _ _ => rfl

/-- **A `DELETE` is a plain `DELETE`.** -/
theorem delete_is_core_delete {tr : Tree} {agent : Option Node} {st st' : Store} {x : Node}
    (h : Write tr agent st (.delete x) st') : st' = core st (.delete x) := by
  cases h with
  | delete _ _ => rfl

/-- **A `PUT` of the platform is a plain `PUT` of a graph that has the payload's triples the platform does not manage,
and no others it does not manage.** What it manages is its own to state. -/
theorem put_is_core_put {tr : Tree} {agent : Option Node} {st st' : Store} {x : Node} {payload : Graph}
    {createOnly : Bool} (h : Write tr agent st (.put x payload createOnly) st') :
    ∃ G : Graph, st' = core st (.put x G) ∧ ∀ t, ¬ managed x t → (G t ↔ payload t) := by
  cases h with
  | putExisting hg _ _ _ _ =>
    refine ⟨_, rfl, fun t hm => ⟨?_, fun hp => Or.inl ⟨hp, fun ho => hm (Or.inl ho), fun hc => hm (Or.inr (Or.inl hc))⟩⟩⟩
    rintro (⟨hp, _, _⟩ | hc | ⟨_, ho⟩ | ⟨_, _, rfl⟩)
    · exact hp
    · exact absurd (containedIn_managed hc) hm
    · exact absurd (Or.inl ho) hm
    · exact absurd (Or.inr (Or.inr rfl)) hm
  | putNew _ _ _ _ _ =>
    refine ⟨_, rfl, fun t hm => ⟨?_, fun hp => Or.inl ⟨hp, fun ho => hm (Or.inl ho), fun hc => hm (Or.inr (Or.inl hc))⟩⟩⟩
    rintro (⟨hp, _, _⟩ | hc | ⟨_, _, hs, hpred, _⟩ | ⟨_, _, rfl⟩)
    · exact hp
    · exact absurd (containedIn_managed hc) hm
    · exact absurd (Or.inl ⟨hs, hpred⟩) hm
    · exact absurd (Or.inr (Or.inr rfl)) hm

/-- **Every write of the platform is a plain write, of its document.** The platform decides which graph; the store
takes it as any other. -/
theorem write_is_core {tr : Tree} {agent : Option Node} {st st' : Store} {req : Req}
    (h : Write tr agent st req st') : ∃ r : CoreReq, r.target = req.target ∧ st' = core st r := by
  cases req with
  | post x payload => exact ⟨_, rfl, post_is_core_post h⟩
  | put x payload createOnly =>
    obtain ⟨G, hG, _⟩ := put_is_core_put h
    exact ⟨.put x G, rfl, hG⟩
  | patch x after => exact ⟨_, rfl, patch_is_core_put h⟩
  | delete x => exact ⟨_, rfl, delete_is_core_delete h⟩

/-- A triple the platform does not manage is in a document after a `PUT` exactly when the payload has it. -/
theorem put_keeps_unmanaged {tr : Tree} {agent : Option Node} {st st' : Store} {x : Node} {payload : Graph}
    {createOnly : Bool} (h : Write tr agent st (.put x payload createOnly) st') :
    ∃ G : Graph, st' x = some G ∧ ∀ t, ¬ managed x t → (G t ↔ payload t) := by
  obtain ⟨G, hG, hiff⟩ := put_is_core_put h
  exact ⟨G, by rw [hG]; exact core_at st (.put x G), hiff⟩

/-- A triple the platform does not manage is in a document after a `POST` exactly when it was there or the payload
has it. -/
theorem post_adds_unmanaged {tr : Tree} {agent : Option Node} {st st' : Store} {x : Node} {payload g : Graph}
    (hg : st x = some g) (h : Write tr agent st (.post x payload) st') :
    ∃ G : Graph, st' x = some G ∧ ∀ t, ¬ managed x t → (G t ↔ g t ∨ payload t) := by
  refine ⟨fun t => g t ∨ kept x payload t, ?_, fun t hm => ⟨?_, ?_⟩⟩
  · rw [post_is_core_post h]
    have e := core_at st (.post x (kept x payload))
    show core st (.post x (kept x payload)) x = _
    rw [show (CoreReq.post x (kept x payload)).target = x from rfl] at e
    rw [e, hg]; rfl
  · rintro (hg' | ⟨hp, _, _⟩)
    · exact Or.inl hg'
    · exact Or.inr hp
  · rintro (hg' | hp)
    · exact Or.inl hg'
    · exact Or.inr ⟨hp, fun ho => hm (Or.inl ho), fun hc => hm (Or.inr (Or.inl hc))⟩

/-- **A document written in two requests holds both payloads.** After a `PUT` of one payload and a `POST` of another,
a triple the platform does not manage is in the document exactly when one of the two payloads has it: what a client
sends in parts adds up to what it would have sent whole. -/
theorem put_then_post_keeps_both {tr : Tree} {agent : Option Node} {st st₁ st₂ : Store} {x : Node} {a b : Graph}
    {createOnly : Bool} (h₁ : Write tr agent st (.put x a createOnly) st₁) (h₂ : Write tr agent st₁ (.post x b) st₂) :
    ∃ G : Graph, st₂ x = some G ∧ ∀ t, ¬ managed x t → (G t ↔ a t ∨ b t) := by
  obtain ⟨G₁, hG₁, hiff₁⟩ := put_keeps_unmanaged h₁
  obtain ⟨G₂, hG₂, hiff₂⟩ := post_adds_unmanaged hG₁ h₂
  exact ⟨G₂, hG₂, fun t hm => by rw [hiff₂ t hm, hiff₁ t hm]⟩

/-! ## Reading -/

/-- What a read of a document gives: its graph, or nothing when it is not there (`404`). A read changes nothing. -/
def coreGet (st : Store) (x : Node) : Option Graph := st x

/-- **A read after a `PUT` gives what was put.** -/
theorem get_after_put (st : Store) (x : Node) (g : Graph) : coreGet (core st (.put x g)) x = some g :=
  core_at st (.put x g)

/-- A read after a `POST` gives what was there and what was added. -/
theorem get_after_post {st : Store} {x : Node} {cur : Graph} (g : Graph) (h : st x = some cur) :
    coreGet (core st (.post x g)) x = some fun t => cur t ∨ g t := by
  have e : core st (.post x g) x = (CoreReq.post x g).result (st x) := core_at st (.post x g)
  show core st (.post x g) x = _
  rw [e, h]; rfl

/-- A read after a `DELETE` finds nothing. -/
theorem get_after_delete (st : Store) (x : Node) : coreGet (core st (.delete x)) x = none :=
  core_at st (.delete x)

/-- A read of any other document gives what it gave before the write. -/
theorem get_elsewhere (st : Store) (r : CoreReq) {y : Node} (h : y ≠ r.target) :
    coreGet (core st r) y = coreGet st y :=
  core_frame st r h

/-- **A read after a `PUT` of the platform gives the payload back, for what the platform does not manage**: a triple
it does not manage is read exactly when it was sent. -/
theorem get_after_platform_put {tr : Tree} {agent : Option Node} {st st' : Store} {x : Node} {payload : Graph}
    {createOnly : Bool} (h : Write tr agent st (.put x payload createOnly) st') :
    ∃ G : Graph, coreGet st' x = some G ∧ ∀ t, ¬ managed x t → (G t ↔ payload t) :=
  put_keeps_unmanaged h

/-- A read after a `DELETE` of the platform finds nothing. -/
theorem get_after_platform_delete {tr : Tree} {agent : Option Node} {st st' : Store} {x : Node}
    (h : Write tr agent st (.delete x) st') : coreGet st' x = none := by
  rw [delete_is_core_delete h]; exact get_after_delete st x

/-- **A `GET` that goes through changes nothing, and reads the graph the store has**: the answer's document is the
store's, whatever precondition the request carries. -/
theorem read_is_the_store {hs : HSite} {fs : FinStore} {agent : Option Node} {pc : Precond} {x : Node} {s : Success}
    {fs' : FinStore} (hd : answerB hs fs agent pc (.get x) = .ok (s, fs')) :
    fs' = fs ∧ coreGet fs.toStore x = some fun t => t ∈ graphOf fs x := by
  simp only [answerB, readB] at hd
  split at hd
  · rename_i hx
    cases hd
    exact ⟨rfl, toStore_hasDoc hx⟩
  · cases hd

/-- A `GET` of a document the store does not have is answered `404`. -/
theorem read_missing {hs : HSite} {fs : FinStore} {agent : Option Node} {pc : Precond} {x : Node}
    (h : hasDoc fs x = false) : answerB hs fs agent pc (.get x) = .error .notFound := by
  simp [answerB, readB, h]

/-! ## Preconditions: they only refuse -/

/-- **A request that goes through is a plain write of its document, or changes nothing.** Whatever precondition it
carries: a precondition refuses a request or lets it through, and never changes what the request does. -/
theorem answer_is_core_or_nothing {tr : Tree} {hs : HSite} (h : hs.agrees tr) {fs : FinStore} {agent : Option Node}
    {pc : Precond} {req : HReq} {s : Success} {fs' : FinStore}
    (hown : OwnGraphContainment fs.toStore) (hd : answerB hs fs agent pc req = .ok (s, fs')) :
    fs' = fs ∨ ∃ r : CoreReq, r.target = req.target ∧ fs'.toStore = core fs.toStore r := by
  rcases answer_write h hown hd with rfl | ⟨r, hw, hwrite⟩
  · exact Or.inl rfl
  · obtain ⟨cr, ht, hc⟩ := write_is_core hwrite
    exact Or.inr ⟨cr, ht.trans hw.1, hc⟩

end LdhHttp
