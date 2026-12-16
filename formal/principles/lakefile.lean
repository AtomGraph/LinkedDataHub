import Lake
open Lake DSL

package LdhPrinciples where
  -- ld64 in the pinned toolchain emits a __DATA_CONST segment that dyld on macOS 26 and later refuses to load
  -- ("missing SG_READ_ONLY flag"); not creating the segment sidesteps it. GNU ld knows no such flag
  moreLinkArgs := if System.Platform.isOSX then #["-Wl,-no_data_const"] else #[]

/-- The graph store: what is shown to meet the principles. Its model is not changed for this. -/
require LdhHttp from "../http"

/-- The mechanized appendix of *First Principles of the Web*: the state model, deltas, commuting writes, the bill
for anonymity and genericity are its definitions and theorems, used as they are. -/
require FirstPrinciples from git
  "https://github.com/AtomGraph/First-Principles-of-the-Web.git" @ "99fc964f28ba8cff39327135f40456cd7f62871b" / "proofs"

@[default_target]
lean_lib LdhPrinciples
