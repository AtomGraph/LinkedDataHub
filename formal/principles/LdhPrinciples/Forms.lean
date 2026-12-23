/-
Forms as writes, against the book's Prop. 7.2: a submitted form denotes a delta.

A form submission is a `PUT` or a `POST` of the graph its fields spell (`LdhHttp.formPayload`), and a plain write is
a delta (`write_is_a_delta`). So a submission is one of the book's deltas, confined to the document it is sent to:
there is no second kind of write for forms.
-/
import LdhPrinciples.State

namespace LdhPrinciples

open FirstPrinciples (Set')
open FirstPrinciples.Concurrency (applyDelta)
open LdhHttp (Node Triple Store core dataset Field formPayload)

/-- **A form appended to a document is a delta that removes nothing and adds the graph the form spells.** -/
theorem form_post_is_a_delta (st : Store) (x : Node) (fresh : Nat → Node) (fs : List Field) :
    dataset (core st (.post x fun t => t ∈ formPayload fresh fs)) =
      applyDelta (dataset st) (fun _ => False) (inDocument x fun t => t ∈ formPayload fresh fs) :=
  write_is_a_delta st _

/-- **A form that replaces a document is a delta that removes the document's triples and adds the graph the form
spells.** -/
theorem form_put_is_a_delta (st : Store) (x : Node) (fresh : Nat → Node) (fs : List Field) :
    dataset (core st (.put x fun t => t ∈ formPayload fresh fs)) =
      applyDelta (dataset st) (region x) (inDocument x fun t => t ∈ formPayload fresh fs) :=
  write_is_a_delta st _

end LdhPrinciples
