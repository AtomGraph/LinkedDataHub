# The package contract

A package is an ontology and, optionally, an XSLT stylesheet, imported into a dataspace with one triple
(`<app> ldh:import <package#this>`). This is what a package may do, how the platform checks it, and why.
Once enforced, the author-facing version lives in LinkedDataHub-Apps (`packages/README.md`) and this file goes.

## Two channels

A package reaches the page through two channels, and nothing else:

1. **Rendering.** Its stylesheet returns markup or data in the open modes. It has no effect of its own: no
   `ixsl:` of any kind, no I/O, no code chosen at run time. What a rule returns, the platform places.
2. **Behaviour.** Its ontology declares actions (`<class> ldh:action <action>`, an `ldh:Action` with a
   `dct:title` and a Web-Algebra `ldh:plan`). The platform evaluates a plan first, shows the write set, refuses
   or flags what the policy says, and applies it only once the reader confirms.

Tree navigation sits between the two and belongs to the platform: a package says which predicates link a node
to its children and parents (`ldh:TreeChildrenLoad`, `ldh:TreeParentsLoad`, each returning a map) and asks for a
node to be revealed (`data-tree-reveal`); the fetch, the climb, the descent, the marking and the scroll are
`client/tree.xsl`'s, once, for the drawer's document tree and a package's tree alike.

The split is checked where the effect is, not where the code is. Rendering is checked as XML, and the check is
structural because a stylesheet with nothing in `ixsl:` and no I/O can only compute. Behaviour is checked as a
write set, because the executor evaluates a plan without applying it and returns every write with its URI.
Neither needs to follow what the platform's own code does when a package calls it.

## Rule 1: the stylesheet renders

`PackageContract` reads the stylesheet when the platform copies it (`PackageService.materializeStylesheet`) and
reports each breach with its line. The rules, by name:

- **modes.** A template matches only in an open mode, never `#all`. The open modes are derived from the
  platform's stylesheets: every mode declared or matched in the modules at and below the composition marker
  (`hooks.xsl`, `client/hooks.xsl` and what they import), the unnamed mode included for the value leaves.
  Today: `ldh:TreeNode`, `ac:PropertyEditor`, `ldh:ContentColumn`, `ldh:TreeChildrenLoad`, `ldh:TreeParentsLoad`,
  `ldh:DateTimePair`, `ldh:TypeControl`, the value leaves of `imports/values.xsl` and the unnamed mode.
- **claims.** In a mode where one rule wins (an open mode that is not collecting), a rule matches by a term the
  package claims, read off its pattern: a property or class element its path tests outside a predicate
  (`skos:narrower`, `as:content/text()`), or a string the pattern compares with (a class URI, a class of the
  package's own markup). Attributes, `rdf:` names, unprefixed names and a key's name are no term: `*`,
  `*[@rdf:about]`, `rdf:Description` and `button` claim every node, and are reported. When an application imports
  several packages, what each claims is compared mode by mode (`PackageService.reportConflicts`), and a term two of
  them claim in the same mode is reported: the package imported later would replace the other's rendering of it.
- **names.** A function, named template, variable, param, key, accumulator or mode is declared in the package's
  own namespace, not in `ldh:`, `ac:`, `lds:`, `xhtml:`, `svg:` or no namespace.
- **globals.** No `xsl:output`, `strip-space`, `preserve-space`, `decimal-format`, `namespace-alias`,
  `global-context-item`, `character-map`; no `xsl:mode` for the unnamed mode or a platform mode.
- **imports.** No `xsl:import`, `include`, `use-package` or `import-schema`: a package is one module.
- **ixsl.** Nothing in the `ixsl:` namespace: no instruction, no function (reading or writing), no
  `ixsl:updating`, no `ixsl:on*` event mode. A product guard (`use-when` on `xsl:product-name`) is not `ixsl:`.
- **io.** No `xsl:result-document`; no `document`, `doc`, `doc-available`, `unparsed-text*`, `json-doc`,
  `collection`, `uri-collection`, `environment-variable`, `available-environment-variables`.
- **dynamic.** No `xsl:evaluate`, shadow attributes, `function-lookup`, `transform`, `load-xquery-module`.
- **ids.** No literal `id` attribute and no constructed one: the platform finds its own elements by id, a
  package addresses its markup by class.
- **collecting.** In a mode marked `ldh:collecting="true"`, a template ends with `xsl:next-match`, so every
  package's contribution for a node runs. `ldh:ContentColumn` collects today; the drawer sections of #527 will.
  A mode collects when it is applied to something no one package owns: the document, the drawer.
- **failure.** No `xsl:message` with `terminate`, no `error()`: either ends the transformation, and with it the
  page every other rule was rendering. A rule with nothing to say renders nothing.
- **markup.** What a rule returns is placed in a page, so it holds nothing the page runs: no element the
  platform takes out of an XML literal (`script`, `style`, `object`, `embed`, `base`, `link`, `meta`... the
  `ldh:SafeXHTML` rule, in any namespace), no `on*` or `srcdoc` attribute, no `javascript:`, `vbscript:` or
  `data:` URL (an image's `src` excepted) written into `href`, `src`, `action`, `formaction`, `poster` or
  `background`; no `xsl:element` or `xsl:attribute` with a computed name or one of those names; no `parse-xml`
  or `parse-xml-fragment`; no `xsl:copy` or `xsl:copy-of`. An XML literal renders through `ldh:XHTMLContent`.

Calls into the platform are free. A rule may call any platform function, named template or open mode:
with no `ixsl:` and no I/O it can only compute with what they return.

What each open mode returns:

| Mode | Applied to | Returns |
| --- | --- | --- |
| `ldh:TreeNode` | a resource in a tree | the node's `li` (decorate the fallback with `xsl:next-match`) |
| `ac:PropertyEditor` | a resource or statement | its property list or row; empty hides |
| `ldh:ContentColumn` | the document | markup for a column beside the content body; collecting, so it ends with `xsl:next-match` passing `$mode` on |
| `ldh:TreeChildrenLoad` | a node's disclosure button | `map{ 'parent-properties': xs:anyURI*, 'child-properties': xs:anyURI* }` |
| `ldh:TreeParentsLoad` | the `ul.ldh-tree` | the same map, for the climb |
| the value leaves | a property, value or control | markup |

`ldh:HydrationHook`, the work a rendered element schedules, is sealed: a factory of deferred work is control flow,
which a package does not get. The mode, the `ldh:Hydrate` walk that asks it and the platform's own rules in it live in
`client/block.xsl`.

## Rule 2: behaviour is declared and carried out

```turtle
skos:Concept ldh:action :DeleteConcept .

:DeleteConcept a ldh:Action ;
    dct:title "Delete concept" ;
    ldh:plan """<Sequence xmlns="https://w3id.org/atomgraph/web-algebra">…</Sequence>"""^^rdf:XMLLiteral .
```

- The platform finds a resource's actions as it finds its constructors: a SPARQL query on `/ns` through
  `rdfs:subClassOf`. Discovery covers the typed rows of the content body, whose actions render as a menu in the
  block header, and the document itself: the actions of the document resource and of its `foaf:primaryTopic`
  join the document's Actions menu, each with the resource it was declared for as `?this`. Both for a reader who
  may write the document and where the dataspace has an executor (`lds:assistant`).
- A plan takes `$wa:bindings`, one row: `?this` (the resource), `?document`, `?base` (the dataspace), `?admin`,
  and `?ontology` when the action says what it is `rdfs:isDefinedBy` — a plan is a literal, so that is how it
  mints the package's own terms (`IRI(CONCAT(STR(?ontology), "Inbox"))`) wherever the package is published.
- An action that needs more declares arguments as a SPIN template does (`spin:constraint [ a spl:Argument ;
  spl:predicate :target ; spl:valueType skos:Concept ]`). The dialog asks for them before the dry run, a
  resource among the instances of its `spl:valueType`, and each is one more column of the row, named by the
  predicate's local name (`?target`).
- A click evaluates the plan with `dry-run="true"`. The executor returns the write set: every `PUT`, `PATCH`,
  `POST` and `DELETE` with its URI, derived from a snapshot and carrying `If-Match`/`If-None-Match: *`, and
  sends nothing.
- **The policy**, applied to that set by the platform before anything is shown:
  - a write outside `?base` and `?admin` is refused; the dialog names it and offers no confirmation;
  - a write into `?admin` or to `/settings` is flagged: access control and configuration;
  - a write to another dataspace goes through this one's Linked Data proxy (`?base` with a `uri` query
    parameter, the proxy's own convention, read off the request URL), which delivers it on the reader's behalf:
    it is listed as sent to its target and flagged. This is the only way a plan writes outside `?base` and `?admin`;
  - everything else is listed.
- The reader confirms, and the executor applies the dry run's evaluation as it is (`<wa:request apply="{its id}"/>`):
  the writes made are the writes listed, under the preconditions the dry run read them at, so a document changed since
  refuses its write. Submitting the plan again would be another evaluation, and a plan that mints a name (`StrUUID`)
  would then write a document other than the one shown. Needs an executor that keeps a dry run (Web-Algebra after
  2026-12-05). The document is read again
  after; its container, when the plan deleted it. A write refused mid-way (`409`) is told in the dialog with
  the executor's message; what was applied before it stands (atomicity is per document).
- The executor acts as the reader: the platform's own ACL authorizes every write.
- The executor must take the `wa:request` envelope (`dry-run`, `wa:bindings`): Web-Algebra has it since 2026-11-03,
  the published `webalgebra-server-ldh:latest` image (2026-10-29) does not and answers "Unknown operation: request".
  The action spec needs a release of it, or a locally built image (`WEBALGEBRA_VERSION`), to run.

## Rule 3: the ontology claims terms, one package per term

An application's ontology is the union of its own and its packages' (`owl:imports`), and a union takes nothing
back: what one package asserts holds for the others' data too. A package says what its own terms mean freely. An
axiom about a term it does not define is a **claim** on that term: the package speaks for it in the applications
that import it, which is what importing a package for SKOS or ActivityStreams means. `PackageOntologyContract`
reads the claims and reports two things:

- **reserved.** A claim on a term of the platform's vocabularies (`ldh:`, `lds:`, `dh:`, `def:`, `ac:`, `acl:`) or of
  the languages' (`rdf:`, `rdfs:`, `owl:`, `xsd:`): no package speaks for those. Read when the platform materialises
  the ontology (`PackageService.materialize`).
- **claims.** A term two imported packages claim: each would change what the other's data means. Compared once per
  import set (`PackageService.reportOntologyConflicts`), as the stylesheets' claims are.

What makes a claim: `rdfs:subClassOf`, `rdfs:subPropertyOf`, `rdfs:domain`, `rdfs:range`, a class expression
(`owl:unionOf`...), a property chain, a key or a characteristic (`a owl:FunctionalProperty`...) with a subject the
ontology does not define; `owl:equivalentClass`, `owl:equivalentProperty`, `owl:sameAs`, `owl:inverseOf`,
`owl:disjointWith` and `owl:propertyDisjointWith` with either end not its own, since they read both ways.

- A term is the ontology's own when it is a fragment of the ontology's document (a hash namespace), when it is
  `rdfs:isDefinedBy` the ontology, or when it is a blank node.
- No claim: placing an own class or property under another vocabulary's (`:Inbox rdfs:subClassOf as:OrderedCollection`),
  and attaching to another vocabulary's term what the platform reads off it (`skos:Concept ldh:action`,
  `spin:constraint`, a constructor, `skos:narrower ldh:view`, a label). An attachment adds to what a resource of
  the class offers; an axiom changes which resources are of the class.
- Messaging claims `as:inReplyTo` (`rdfs:range as:Note`, which shows the Replies view on notes); the taxonomy
  package claims nothing.

### What the check does not cover

- **Reads.** A plan's reads (GET, SELECT) go out with the reader's authority to this dataspace and anonymously
  elsewhere, bounded only by the deployment's egress proxy. A plan could read what the reader may read and write
  it into a public document; the write would show in the set, as a URI. A read policy is open.
- **Semantics.** The dialog shows methods and URIs, not what each update changes. Showing the bodies needs
  the executor to report them (`wa:write` carries method, uri and operations today).
- **A rule that fails.** The `failure` rule covers a rule that ends the transformation on purpose. A dynamic error
  (a type error, a division by zero) still ends it; containing one to the slot it happened in is the platform's to
  do, where it applies an open mode.
- **Markup the data carries.** The `markup` rule reads what the stylesheet writes. Nodes of the data returned by
  `xsl:sequence`, and a URL whose scheme comes from the data (`href="{@rdf:resource}"`), are not seen: the first
  cannot be told from constructed markup without typing the expression, the second is every link there is.
- **Two packages claiming the same resource by different terms**: a resource typed with a class of each, in a
  replacing mode applied to resources (`ldh:TreeNode`, `ac:PropertyEditor`). `rdf:type` is many-valued, so no
  comparison of patterns sees it; the later import wins. The `claims` rule covers the same term claimed twice.
- **Constraints.** A `spin:constraint` a package attaches to another vocabulary's class refuses data the other
  packages could write before it was imported. It is an attachment, and allowed; it is also the one that takes away.
- **Denial of service** in a stylesheet (unbounded recursion) or a plan (the executor's deadline bounds it).

## The two cases

**Taxonomy editor** (LinkedDataHub-Apps `packages/editor/taxonomy/`, copied in `tests/packages/`): renders
(`ldh:TreeNode`, `ldh:ContentColumn`, `ac:PropertyEditor`), names its relations (`TreeChildrenLoad` by depth,
`TreeParentsLoad` over `skos:broader`/`skos:narrower`), asks for the open concept to be revealed, and offers
four actions: *Delete concept* (drop every link to the concept from the documents that hold one, delete
its document), *Make top concept*, *Move concept* (argument: the concept to move under) and *Merge concepts*
(argument: the concept to merge into, which takes over every link and keeps the label as `skos:altLabel`). Zero violations; the previous version had 49.

**Messaging** (`tests/packages/messaging/`, not yet in LinkedDataHub-Apps): renders a note's content as prose
(a value leaf) and lists a note's replies through an ontology view; offers *Accept messages* on the root (the
inbox, its `ldp:inbox` link, an `acl:Append` grant to authenticated agents), *Send message* on the inbox
(arguments: the recipient, a subject, the message) and *Reply* on a note. A message is delivered by copy, as a
document in the recipient's inbox written through the sender's proxy, so the recipient's server records the
sender. Still to come: sent copies, *Archive* and *Mark read*, withdrawing consent, the drawer section (#527).

## Order of work

1. The check, reporting only. Done: `PackageContract`, `PackageContractTest`; `PackageOntologyContract`,
   `PackageOntologyContractTest`.
2. Generic tree operations; the drawer on them. Done: `client/tree.xsl`.
3. The taxonomy package on the contract. Done, both copies.
4. Actions. Done: `ldh:action`, `ldh:Action`, `ldh:plan`, `client/action.xsl`, `client/webalgebra.xsl`.
5. Enforcement: a breaching stylesheet is left out of the composition, an `ldh:import` of one answers `422`
   with the violations; `tests/http/misc/PATCH-settings-package-containment.sh`'s probe moves to a
   deployment-level fixture, since it breaks the contract on purpose.
6. The read policy for plans, and write bodies in the dialog (an executor change).
7. Author documentation in LinkedDataHub-Apps; this file goes.
