#!/usr/bin/env bash
# The Lean model of federation is transcribed by hand from the code listed under "Mapping to the code" in README.md.
# This fails when a commit range changes one of those sources without touching the model, so the
# transcription cannot drift silently: either the definitions change in the same commit, or the README
# says why they do not.
#
# Usage: tracks-code.sh <base> [<head>]   (head defaults to HEAD; the range starts at their merge base)
set -euo pipefail

head=${2:-HEAD}
base=$(git merge-base "$1" "$head")
cd "$(git rev-parse --show-toplevel)"
model=formal/federation
java=src/main/java/com/atomgraph/linkeddatahub
module=fuseki-module/src/main/java/com/atomgraph/linkeddatahub/fuseki
endpoint=$java/server/model/impl/SPARQLEndpointImpl.java

# Sources transcribed whole: any change counts
sources=(
  $java/server/util/ServiceTargets.java
  $java/server/util/ServiceDelegation.java
  $module/ServiceDelegation.java
  $module/DelegatingServiceExecutor.java
  $module/Routes.java
)

changed=()
while IFS= read -r file; do
  [ -n "$file" ] && changed+=("$file")
done < <(git diff --name-only "$base" "$head" -- "${sources[@]}")

# SPARQLEndpointImpl: only what it gives ServiceTargets, the asker and the key among it, and what it does with the decision
targets_text() { # <revision>
  git show "$1:$endpoint" 2>/dev/null | grep -B2 -A2 "new ServiceTargets\|decision" || true
}
if [ "$(targets_text "$base")" != "$(targets_text "$head")" ]; then
  changed+=("$endpoint (what ServiceTargets is given)")
fi

[ ${#changed[@]} -eq 0 ] && exit 0
[ -n "$(git diff --name-only "$base" "$head" -- "$model")" ] && exit 0

{
  echo "$model transcribes these sources, and $(git rev-parse --short "$base")..$(git rev-parse --short "$head") changes them without touching the model:"
  printf '  %s\n' "${changed[@]}"
  echo "Change the matching definitions in $model in the same commit, or record in $model/README.md why they stand."
} >&2
exit 1
