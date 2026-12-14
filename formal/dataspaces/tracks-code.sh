#!/usr/bin/env bash
# The Lean model of dataspaces is transcribed by hand from the code listed under "Mapping to the code" in README.md.
# This fails when a commit range changes one of those sources without touching the model, so the
# transcription cannot drift silently: either the definitions change in the same commit, or the README
# says why they do not.
#
# Usage: tracks-code.sh <base> [<head>]   (head defaults to HEAD; the range starts at their merge base)
set -euo pipefail

head=${2:-HEAD}
base=$(git merge-base "$1" "$head")
cd "$(git rev-parse --show-toplevel)"
model=formal/dataspaces
java=src/main/java/com/atomgraph/linkeddatahub

# Sources transcribed whole: any change counts
sources=(
  $java/dataspaces/model/impl/MountImpl.java
  $java/server/filter/request/ApplicationFilter.java
  $java/server/model/impl/Dispatcher.java
  $java/resource/Mount.java
)
# Application.java is transcribed method by method: only these count
methods=(matchApp getAppByOrigin matchMount isUnderMountPoint getNoCertClient)
# DocumentHierarchyGraphStoreImpl: only the refusal of a document under a mount point and the redirect to a trailing slash
store=$java/server/model/impl/DocumentHierarchyGraphStoreImpl.java

changed=()
while IFS= read -r file; do
  [ -n "$file" ] && changed+=("$file")
done < <(git diff --name-only "$base" "$head" -- "${sources[@]}")

method_text() { # <revision> <method name>: every declaration of it, from its signature to its closing brace
  git show "$1:$java/Application.java" 2>/dev/null | awk -v name="$2" '
    $0 ~ "^    public .*[ ]" name "\\(" { on = 1 }
    on { print }
    on && /^    }$/ { on = 0 }'
}
for method in "${methods[@]}"; do
  if [ "$(method_text "$base" "$method")" != "$(method_text "$head" "$method")" ]; then
    changed+=("$java/Application.java ($method)")
  fi
done

mount_client_text() { # <revision>: the lines that build the mount's client and register filters on it
  git show "$1:$java/Application.java" 2>/dev/null | grep -E "mountClient" || true
}
if [ "$(mount_client_text "$base")" != "$(mount_client_text "$head")" ]; then
  changed+=("$java/Application.java (the mount's client)")
fi

refusal_text() { # <revision>
  git show "$1:$store" 2>/dev/null | grep -E -B1 -A1 'isUnderMountPoint|endsWith\("/"\)' || true
}
if [ "$(refusal_text "$base")" != "$(refusal_text "$head")" ]; then
  changed+=("$store (the refusal under a mount point, the redirect to a trailing slash)")
fi

[ ${#changed[@]} -eq 0 ] && exit 0
[ -n "$(git diff --name-only "$base" "$head" -- "$model")" ] && exit 0

{
  echo "$model transcribes these sources, and $(git rev-parse --short "$base")..$(git rev-parse --short "$head") changes them without touching the model:"
  printf '  %s\n' "${changed[@]}"
  echo "Change the matching definitions in $model in the same commit, or record in $model/README.md why they stand."
} >&2
exit 1
