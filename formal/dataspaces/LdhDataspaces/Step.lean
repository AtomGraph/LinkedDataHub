/-
A request against the deployment: routed (`Deployment.route`), decided, then answered. The decision is the ACL
model's (`../acl/`, `allowRequest`): here it is a parameter, asked of the dataspace the request is routed to, for the
agent, the method and the request URI - `AuthorizationFilter` runs on every request that reached a dataspace, a mounted
one included (it has no mount case, and `AuthenticationFilter` skips none). What a document request does to the graphs
is the graph store model's (`../http/`); this model keeps only which documents each dataspace holds, which is what a
mount can clash with.
-/
import LdhDataspaces.Deployment

namespace LdhDataspaces

inductive Method where
  | get | head | post | put | patch | delete
deriving DecidableEq, Repr

/-- The decision: whether a dataspace's authorizations let an agent make a request with a method on a URI. -/
abbrev Decide (Agent : Type) := Dataspace → Agent → Method → Str → Bool

inductive Answer where
  | notFound
  | denied
  /-- one of the platform's own resources answered -/
  | platform
  /-- forwarded to the mount's target, at this URI -/
  | forwarded (to : Str)
  /-- `308` to the URI with a slash appended: `DocumentHierarchyGraphStoreImpl.put` writes a document only at a URI
  that ends in one -/
  | redirect
  /-- a document read, or an existing one written -/
  | document
  /-- a document created -/
  | created
  /-- `409`: `DocumentHierarchyGraphStoreImpl` refuses to create a document under a mount point -/
  | underMount
  /-- refused by the graph store for a reason of its own (a missing parent, a precondition): the graph store model's -/
  | refused
deriving DecidableEq, Repr

def setDocs (docs : Docs) (id : Nat) (v : List Str) : Docs := fun j => if j = id then v else docs j

/-- The URI ends in a slash. -/
def slashed (u : Str) : Bool := u.getLast? == some '/'

/-- A request by `a` with `meth` on `u`. `refuse` is whatever else the graph store refuses a create for. -/
def step {Agent : Type} (D : Deployment) (allow : Decide Agent) (refuse : Str → Bool)
    (a : Agent) (meth : Method) (u : Str) (docs : Docs) : Answer × Docs :=
  match route D u with
  | .none => (.notFound, docs)
  | .platform ds => if allow ds a meth u then (.platform, docs) else (.denied, docs)
  | .mount ds m => if allow ds a meth u then (.forwarded (forward m u), docs) else (.denied, docs)
  | .document ds =>
    if !allow ds a meth u then (.denied, docs)
    else match meth with
      | .put =>
        -- `!getURI().toString().endsWith("/")`, before every other check
        if !slashed u then (.redirect, docs)
        else if (docs ds.id).contains u then (.document, docs)
        else if refuse u then (.refused, docs)
        -- `existingModel == null && isUnderMountPoint(getURI())`
        else if D.mounts.any (fun m => isUnder m.point u) then (.underMount, docs)
        else (.created, setDocs docs ds.id (u :: docs ds.id))
      | .delete => (.document, setDocs docs ds.id ((docs ds.id).erase u))
      | _ => (.document, docs)

/-- A mount added: an `lds:Mount` described in the context. -/
def addMount (D : Deployment) (m : Mount) : Deployment := { D with mounts := m :: D.mounts }

/-- The condition on a new mount: no document lies under its point, as the platform's rule (`isUnder`) says. -/
def underFree (p : Str) (docs : List Str) : Bool := docs.all (fun d => !isUnder p d)

end LdhDataspaces
