#!/usr/bin/env bash
# docker-compose.yml is copied as is into deployment repositories that have no platform source: they add their own
# config/, ssl/, secrets/, .env and an override naming published images. This fails when the file could not start
# there: a host path outside the folders a deployment owns, or a service built from a Dockerfile target that the
# release workflow does not publish as an image. Run from the repository root; needs docker compose and jq.
set -euo pipefail

owned='config ssl secrets datasets uploads sef packages settings statistics fuseki'
release=.github/workflows/release.yml
status=0

# the normalized model: every mount in long form, every path absolute, the services of every profile
model=$(docker compose -f docker-compose.yml --project-directory "$PWD" --profile '*' config --no-interpolate --format json)

paths=$(jq -r '[ .services[].volumes[]? | select(.type == "bind") | .source ] + [ .services[].env_file[]? | (.path? // .) ] + [ (.secrets // {})[].file?, (.configs // {})[].file? ] | map(select(. != null)) | unique | .[]' <<< "$model")
while IFS= read -r path; do
    [ -n "$path" ] || continue
    relative="${path#"$PWD"/}"
    folder="${relative%%/*}"
    case " $owned " in
        *" $folder "*) ;;
        *) echo "docker-compose.yml reads $relative, which a deployment without the platform's source does not have" >&2; status=1 ;;
    esac
done <<< "$paths"

# a build without a target is the platform image, which the release workflow always publishes
builds=$(jq -r '.services | to_entries[] | select(.value.build != null) | "\(.key)\t\(.value.build.target // "")"' <<< "$model")
while IFS=$'\t' read -r service target; do
    [ -n "$target" ] || continue
    if ! grep -qE "^[[:space:]]*target:[[:space:]]*$target[[:space:]]*$" "$release"; then
        echo "service $service builds the $target target, which $release does not publish: an override has no image to name" >&2
        status=1
    fi
done <<< "$builds"

[ $status -eq 0 ] && echo "docker-compose.yml reads only deployment-owned paths and builds only published targets"
exit $status
