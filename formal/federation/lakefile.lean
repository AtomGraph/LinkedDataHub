import Lake
open Lake DSL

package LdhFederation where
  -- ld64 in the pinned toolchain emits a __DATA_CONST segment that dyld on macOS 26 and later refuses to load
  -- ("missing SG_READ_ONLY flag"); not creating the segment sidesteps it. GNU ld knows no such flag
  moreLinkArgs := if System.Platform.isOSX then #["-Wl,-no_data_const"] else #[]

/-- Authentication: the door a delegated `SERVICE` call arrives at is its filter chain. -/
require LdhAuth from "../auth"

@[default_target]
lean_lib LdhFederation
