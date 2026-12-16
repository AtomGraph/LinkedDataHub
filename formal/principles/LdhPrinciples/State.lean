/-
The graph store as a state model of *First Principles of the Web*.

The book derives what state on the web must be: facts that merge by union, in any order and with any repetition
(its conditions B-2a to B-2c), changed by deltas (Prop. 7.1), with writes to disjoint regions commuting (Prop. 7.5).
Here LinkedDataHub's graph store model (`formal/http`), as it is, is shown to be that: nothing of the model is
changed, and the book's definitions and theorems are used, not restated.

The claims: a dataspace's datasets are a state model, and a `POST` is its merge; every plain write is a delta of the
book's, confined to the document it is of; so, by the book's theorem, writes of different documents commute; and so
does everything the platform writes, each of its writes being a plain one.
-/
import FirstPrinciples
import LdhHttp

namespace LdhPrinciples

open FirstPrinciples (Set')
open FirstPrinciples.Concurrency (applyDelta writes_commute)
open LdhHttp (Node Triple Graph Store CoreReq core dataset Quads Tree Write)

/-- **A dataspace's datasets are a state model**: they merge by union, which is total (B-2a), order-free (B-2b) and
idempotent (B-2c), with the empty dataset as its unit. -/
def datasets : StateModel where
  M := Quads
  merge := fun X Y q => X q ∨ Y q
  empty := fun _ => False
  merge_comm := fun _ _ => funext fun _ => propext Or.comm
  merge_assoc := fun _ _ _ => funext fun _ => propext or_assoc
  merge_idem := fun _ => funext fun _ => propext ⟨fun h => h.elim id id, Or.inl⟩
  empty_merge := fun _ => funext fun _ => propext ⟨fun h => h.elim False.elim id, Or.inr⟩

/-- The graph `g` as the dataset that has it in the document `x` and nothing else. -/
def inDocument (x : Node) (g : Graph) : Quads := fun q => q.1 = x ∧ g q.2

/-- The region of the document `x`: every triple that could be in it. -/
def region (x : Node) : Set' (Node × Triple) := fun q => q.1 = x

/-- **A `POST` is the merge**: the dataset afterwards is the dataset before, merged with the payload in its
document. Adding to a document is the book's composition of states. -/
theorem post_is_merge (st : Store) (x : Node) (g : Graph) :
    dataset (core st (.post x g)) = datasets.merge (dataset st) (inDocument x g) := by
  rw [LdhHttp.dataset_post]; rfl

/-- So two parties' additions compose in either order: what one `POST`s and then another is what the other and
then the one `POST`s, to the same document or to different ones. -/
theorem posts_in_either_order (st : Store) (x y : Node) (g h : Graph) :
    dataset (core (core st (.post x g)) (.post y h)) = dataset (core (core st (.post y h)) (.post x g)) := by
  rw [post_is_merge, post_is_merge, post_is_merge, post_is_merge,
    datasets.merge_assoc, datasets.merge_assoc, datasets.merge_comm (inDocument x g)]

/-- What a plain write removes: the document's triples, for a `PUT` and a `DELETE`. -/
def removes : CoreReq → Set' (Node × Triple)
  | .put x _ => region x
  | .post _ _ => fun _ => False
  | .delete x => region x

/-- What a plain write adds: the payload, in its document. -/
def adds : CoreReq → Set' (Node × Triple)
  | .put x g => inDocument x g
  | .post x g => inDocument x g
  | .delete _ => fun _ => False

/-- **Every plain write is a delta** (Prop. 7.1): the dataset afterwards is the dataset before without what the
write removes and with what it adds, both decided by the request alone. -/
theorem write_is_a_delta (st : Store) (r : CoreReq) :
    dataset (core st r) = applyDelta (dataset st) (removes r) (adds r) := by
  cases r with
  | put x g => rw [LdhHttp.dataset_put]; rfl
  | post x g =>
    rw [LdhHttp.dataset_post]
    exact Set'.ext fun q => ⟨fun h => h.elim (fun h => Or.inl ⟨h, id⟩) Or.inr, fun h => h.elim (fun h => Or.inl h.1) Or.inr⟩
  | delete x =>
    rw [LdhHttp.dataset_delete]
    exact Set'.ext fun q => ⟨fun h => Or.inl h, fun h => h.elim id False.elim⟩

/-- A write's delta is confined to its document's region. -/
theorem delta_in_region (r : CoreReq) :
    Set'.Subset (removes r) (region r.target) ∧ Set'.Subset (adds r) (region r.target) := by
  cases r with
  | put x g => exact ⟨fun _ h => h, fun _ h => h.1⟩
  | post x g => exact ⟨fun _ h => h.elim, fun _ h => h.1⟩
  | delete x => exact ⟨fun _ h => h, fun _ h => h.elim⟩

/-- **Writes of different documents commute**, by the book's Prop. 7.5: documents are disjoint regions, and each
write is a delta confined to its own. -/
theorem writes_of_different_documents_commute (st : Store) (r₁ r₂ : CoreReq) (h : r₁.target ≠ r₂.target) :
    dataset (core (core st r₁) r₂) = dataset (core (core st r₂) r₁) := by
  rw [write_is_a_delta, write_is_a_delta, write_is_a_delta (core st r₂), write_is_a_delta st r₂]
  exact writes_commute (region r₁.target) (region r₂.target) (fun q hq => h (hq.1.symm.trans hq.2)) _ _ _ _ _
    (delta_in_region r₁) (delta_in_region r₂)

/-- **So does what the platform writes.** Two writes of the platform to different documents, made one after the
other, leave a dataset that two plain writes of those documents would leave in either order: the platform's own
triples are of the document written, and a document is a region. -/
theorem platform_write_is_a_delta {tr : Tree} {agent : Option Node} {st st' : Store} {req : LdhHttp.Req}
    (h : Write tr agent st req st') :
    ∃ Dm Dp : Set' (Node × Triple), Set'.Subset Dm (region req.target) ∧ Set'.Subset Dp (region req.target) ∧
      dataset st' = applyDelta (dataset st) Dm Dp := by
  obtain ⟨r, ht, e⟩ := LdhHttp.write_is_core h
  refine ⟨removes r, adds r, ?_, ?_, ?_⟩
  · rw [← ht]; exact (delta_in_region r).1
  · rw [← ht]; exact (delta_in_region r).2
  · rw [e]; exact write_is_a_delta st r

end LdhPrinciples
