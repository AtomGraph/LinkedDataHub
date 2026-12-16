/-
A deployment: its dataspaces, each serving one origin, its mounts, and the paths the platform serves itself on every
dataspace. A request is routed to exactly one of four things: nothing (no dataspace has its origin), one of the
platform's own resources, a mount, or the dataspace's documents.
-/
import LdhDataspaces.Mount

namespace LdhDataspaces

/-- A dataspace as the context describes it: its URI, kept opaque, and its `lds:origin`. -/
structure Dataspace where
  id : Nat
  origin : Str
deriving DecidableEq, Repr

structure Deployment where
  dataspaces : List Dataspace
  mounts : List Mount
  /-- `Application.normalizeOrigin` of a request URI: its scheme and authority -/
  originOf : Str → Str
  /-- the dispatcher's own paths, which JAX-RS matches before the catch-all `{path: .*}`: `sparql`, `ns`,
  `ns/{slug}/`, `sign up`, `access`, `access/request`, `uploads/{sha1sum}`, `clear`, `context`, `settings`,
  `.well-known/void`, and the Solid-OIDC provider's `.well-known/openid-configuration`, `oidc/jwks`, `oidc/authorize`,
  `oidc/token`, `oidc/session`, `oidc/client` -/
  reserved : Str → Bool

/-- `Application.matchApp` (`getAppByOrigin`): the first dataspace whose origin is the request's. -/
def matchApp (D : Deployment) (u : Str) : Option Dataspace :=
  D.dataspaces.find? (fun ds => ds.origin == D.originOf u)

/-- Where a request goes. -/
inductive Route where
  /-- no dataspace has the request's origin: `ApplicationFilter` answers 404 -/
  | none
  /-- one of the platform's own resources (`Dispatcher`'s literal paths) -/
  | platform (ds : Dataspace)
  /-- a mounted URI (`ApplicationFilter` sets the mount, `Dispatcher.getSubResource` gives `Mount`) -/
  | mount (ds : Dataspace) (m : Mount)
  /-- the dataspace's documents (`Dispatcher.getSubResource` gives the document class) -/
  | document (ds : Dataspace)
deriving DecidableEq, Repr

/-- The dataspace a route is in, if any. -/
def Route.dataspace : Route → Option Dataspace
  | .none => .none
  | .platform ds => some ds
  | .mount ds _ => some ds
  | .document ds => some ds

/-- `ApplicationFilter.filter`, then `Dispatcher`: the dataspace by origin; on it, the platform's own paths first, then
the longest mount, then the documents. -/
def route (D : Deployment) (u : Str) : Route :=
  match matchApp D u with
  | .none => .none
  | some ds =>
    if D.reserved u then .platform ds
    else match matchMount D.mounts u with
      | some m => .mount ds m
      | .none => .document ds

/-- Every dataspace's documents, by its id: the URIs of the graphs its store holds. -/
abbrev Docs := Nat → List Str

/-- No document is under a mount point: none is hidden by a mount, nor hangs off a URI that is another server's. -/
def Sound (D : Deployment) (docs : Docs) : Prop :=
  ∀ id, ∀ d ∈ docs id, ∀ m ∈ D.mounts, isUnder m.point d = false

end LdhDataspaces
