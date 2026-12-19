/-
A form as a write. A form submission carries a graph in RDF/POST (`application/rdf+x-www-form-urlencoded`): a
sequence of fields, each naming a subject, a predicate or an object, read in order (`RDFPostReader.parse`). A subject
field begins a new subject; a predicate field a new predicate of it; an object field completes a triple with the
subject and predicate before it, so a second object repeats neither. What the server then does with the graph is
what it does with a graph in any other syntax: the write of `Answer.lean`.

So a form is no second way of writing. It is a syntax for the payload, and a submission is a `PUT` or a `POST` of the
graph the fields spell.

The claims: every graph is spelled by some form, and a form's submission is the write of the graph it spells;
subjects and predicates carry over to the objects that follow them; and a field that completes no triple adds
nothing.

Not modelled: the namespace shorthands (`sn`/`sv`, `pn`/`pv`, `on`/`ov`), which abbreviate URIs; a literal's datatype
and language, a literal being a node here; and the skipping of an empty literal.
-/
import LdhHttp.Skolem

namespace LdhHttp

/-- A field of an RDF/POST body, by what it names. -/
inductive Field where
  /-- `su`, `sb`: a subject, by URI or as a blank node. -/
  | subj (t : PTerm)
  /-- `pu`: a predicate. -/
  | pred (p : Node)
  /-- `ou`, `ob`, `ol`: an object, by URI, as a blank node, or a literal. -/
  | obj (t : PTerm)
  /-- Any other field: a namespace declaration, or one the reader does not know. -/
  | other
  deriving DecidableEq, Repr

/-- The reader's state: the subject, predicate and object last named. -/
structure Reading where
  s : Option PTerm
  p : Option Node
  o : Option PTerm

/-- The state after a field: a subject forgets the predicate and object, a predicate the object. -/
def Reading.read (r : Reading) : Field → Reading
  | .subj t => ⟨some t, none, none⟩
  | .pred p => ⟨r.s, some p, none⟩
  | .obj t => ⟨r.s, r.p, some t⟩
  | .other => r

/-- The triple a state spells, when it has all three. -/
def Reading.triple (r : Reading) : Option BTriple :=
  match r.s, r.p, r.o with
  | some s, some p, some o => some ⟨s, p, o⟩
  | _, _, _ => none

/-- `RDFPostReader.parse`: after each field, the triple the state spells is added to the graph. -/
def decodeFrom (r : Reading) : List Field → List BTriple
  | [] => []
  | f :: fs =>
    match (r.read f).triple with
    | some t => t :: decodeFrom (r.read f) fs
    | none => decodeFrom (r.read f) fs

/-- The graph a form spells. The result is read as a set: a field that leaves the state as it is adds the same
triple again. -/
def decode (fs : List Field) : List BTriple := decodeFrom ⟨none, none, none⟩ fs

/-- A graph spelled out in full: each triple's subject, predicate and object. -/
def encode : List BTriple → List Field
  | [] => []
  | t :: ts => .subj t.s :: .pred t.p :: .obj t.o :: encode ts

/-- A form spelled out in full reads back as its graph, from whatever state. -/
theorem decodeFrom_encode : ∀ (ts : List BTriple) (r : Reading), decodeFrom r (encode ts) = ts
  | [], _ => rfl
  | t :: ts, r => by
    simp only [encode, decodeFrom, Reading.read, Reading.triple]
    rw [decodeFrom_encode ts]

/-- **Every graph is spelled by some form**: a form spelled out in full reads back as the graph. -/
theorem decode_encode (ts : List BTriple) : decode (encode ts) = ts := decodeFrom_encode ts _

/-- **A subject and a predicate carry over to the objects that follow**: one subject, one predicate and two objects
are two triples. -/
theorem objects_share_subject_and_predicate (s o₁ o₂ : PTerm) (p : Node) :
    decode [.subj s, .pred p, .obj o₁, .obj o₂] = [⟨s, p, o₁⟩, ⟨s, p, o₂⟩] := rfl

/-- A predicate carries its subject: one subject and two predicates with an object each are two triples of it. -/
theorem predicates_share_subject (s o₁ o₂ : PTerm) (p₁ p₂ : Node) :
    decode [.subj s, .pred p₁, .obj o₁, .pred p₂, .obj o₂] = [⟨s, p₁, o₁⟩, ⟨s, p₂, o₂⟩] := rfl

/-- **A field that completes no triple adds nothing**: a subject or a predicate with no object after it is not in
the graph. -/
theorem incomplete_adds_nothing (s : PTerm) (p : Node) : decode [.subj s, .pred p] = [] := rfl

/-- The payload of a form submission: the graph its fields spell, skolemized as any payload is. -/
def formPayload (fresh : Nat → Node) (fs : List Field) : List Triple := skolemize fresh (decode fs)

/-- **A form's submission is the write of the graph it spells.** For a graph without blank nodes, spelled out in
full, submitting the form to a document is the same request, answered the same and leaving the same store, as sending
the graph itself. -/
theorem form_put_is_put (hs : HSite) (fs : FinStore) (agent : Option Node) (pc : Precond) (x : Node)
    (fresh : Nat → Node) (ts : List Triple) :
    answerB hs fs agent pc (.put x (formPayload fresh (encode (ts.map Triple.asPayload)))) =
      answerB hs fs agent pc (.put x ts) := by
  rw [formPayload, decode_encode, skolemize_ground]

/-- And for a `POST`: a form appended to a document appends the graph it spells. -/
theorem form_post_is_post (hs : HSite) (fs : FinStore) (agent : Option Node) (pc : Precond) (x : Node)
    (fresh : Nat → Node) (ts : List Triple) :
    answerB hs fs agent pc (.post x (formPayload fresh (encode (ts.map Triple.asPayload)))) =
      answerB hs fs agent pc (.post x ts) := by
  rw [formPayload, decode_encode, skolemize_ground]

end LdhHttp
