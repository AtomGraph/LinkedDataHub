# A package's stylesheet over the platform's, in Lean

A Lean 4 model of what the package contract's claims rule guarantees of a page, and of what it does not: the
genericity *First Principles of the Web* defines (its B.8), which asks more of a package than the contract checks.

A stylesheet is taken as a function of the facts it is given. The platform's rules render any resource; a package's
rules are composed over them and, where one rule wins, take the nodes they match (`Layered.lean`).

## Building

```bash
cd formal/packages
lake build
```

Lean `v4.15.0` (pinned in `lean-toolchain`), no Mathlib. It requires the book's mechanized appendix (`proofs/` of
[its repository](https://github.com/AtomGraph/First-Principles-of-the-Web)) at the commit `lake-manifest.json` pins;
`lake build` fetches it. No `sorry`. The `Formal` workflow builds it, and on a pull request runs `tracks-code.sh`,
which fails when `PackageContract.java` changes without a change in this directory.

## Files

| File | Contents |
|------|----------|
| `LdhPackages/Layered.lean` | The platform's stylesheet with a package's over it |
| `LdhPackages/Claims.lean` | The claims rule: a rule matches by a term, and what follows of the page |
| `LdhPackages/Generic.lean` | Genericity relative to the names a package declares, and what of it is still a premise |

## What the claims rule guarantees

Where one rule wins, the contract asks that a package's rule match by a term: a property or a class its pattern
tests outside a predicate. A pattern that names none (`*`, `*[@rdf:about]`, `rdf:Description`) matches every node
and is reported.

| Theorem | Statement |
|---------|-----------|
| `claimed_has_a_named_term` | What a package that passes claims has a term the package named |
| `unnamed_is_the_platforms` | Facts that have none of a package's terms are rendered by the platform alone, as without the package |
| `every_leaves_the_platform_nothing` | A rule that names no term claims everything and leaves the platform's rules no fact at all: what the rule reports |

So a package changes the rendering only of what has a term it named. That is the book's condition on an override: it
refines what the platform renders and does not replace it.

## What it does not: genericity

The book's genericity is stronger: a transform treats no name specially beyond a reserved vocabulary and the names
it declares, so renaming any other name changes the page by exactly that renaming.

The claims rule reads the terms a pattern tests outside a predicate. It does not check what a predicate reads, what a
rule's body reads, or that a name is used only by comparing and copying it. A rule matching `skos:Concept[foaf:name]`
passes, and treats `foaf:name` specially without naming it.

| Theorem | Statement | Premise that stays |
|---------|-----------|--------------------|
| `claims_invariant` | What a package claims is decided by declared names, when its patterns name declared terms | that the patterns' predicates read declared names only |
| `layered_generic_rel` | The layered stylesheet is generic relative to what the package declares | that the package's rules treat no other name specially |
| `undeclared_names_are_not_special` | Under such a package no undeclared name is treated specially: the book's free theorem | both of the above |
| `generic_is_generic_rel` | The platform's own rules, generic outright, stay generic under a package | none |

The two premises are what a check of a package's predicates and bodies would have to establish. None is made today.

## Mapping to the code

| Model | Code |
|-------|------|
| `Pattern`, `Pattern.passes`, `Pattern.terms` | `PackageContract`: the claims rule, `terms` of a template's `match` |
| `claims`, `named` | `PackageContract.claims`: the terms a stylesheet's rules match by, where one rule wins |
| `layered` | the composition of a package's stylesheet after `hooks.xsl`, by import precedence |

## Not modelled

- How terms are read off a pattern's text (`PackageContract.terms`): a pattern is taken as the terms it tests outside
  a predicate and whatever else it asks.
- The modes: the model is of one mode where one rule wins. A collecting mode, where every package's rule runs, is not
  layered this way.
- The comparison of what two packages claim (`PackageContract.conflicts`).
- A stylesheet's text and its evaluation: a stylesheet is a function of facts here.
- The contract's other rules.
