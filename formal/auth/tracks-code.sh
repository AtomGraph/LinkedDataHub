#!/usr/bin/env bash
# The Lean model of authentication is transcribed by hand from the code listed under "Mapping to the code" in README.md.
# This fails when a commit range changes one of those sources without touching the model, so the
# transcription cannot drift silently: either the definitions change in the same commit, or the README
# says why they do not.
#
# Usage: tracks-code.sh <base> [<head>]   (head defaults to HEAD; the range starts at their merge base)
set -euo pipefail

head=${2:-HEAD}
base=$(git merge-base "$1" "$head")
cd "$(git rev-parse --show-toplevel)"
model=formal/auth
web_xml=src/main/webapp/WEB-INF/web.xml
config=https://w3id.org/atomgraph/linkeddatahub/config#

# Sources transcribed whole: any change counts
sources=(
  src/main/java/com/atomgraph/linkeddatahub/server/filter/request/AuthenticationFilter.java
  src/main/java/com/atomgraph/linkeddatahub/server/filter/request/auth/WebIDFilter.java
  src/main/java/com/atomgraph/linkeddatahub/server/filter/request/auth/ProxiedWebIDFilter.java
  src/main/java/com/atomgraph/linkeddatahub/server/filter/request/auth/IDTokenFilterBase.java
  src/main/java/com/atomgraph/linkeddatahub/server/util/JWTVerifier.java
  src/main/java/com/atomgraph/linkeddatahub/server/util/Sessions.java
  src/main/java/com/atomgraph/linkeddatahub/server/filter/request/auth/SessionFilter.java
  src/main/java/com/atomgraph/linkeddatahub/resource/oauth2/AuthorizeBase.java
  src/main/java/com/atomgraph/linkeddatahub/resource/oauth2/LoginBase.java
  src/main/java/com/atomgraph/linkeddatahub/resource/oauth2/google/Login.java
  src/main/java/com/atomgraph/linkeddatahub/resource/oauth2/orcid/Login.java
  src/main/java/com/atomgraph/linkeddatahub/server/mapper/auth/webid/InvalidWebIDPublicKeyExceptionMapper.java
  src/main/java/com/atomgraph/linkeddatahub/server/mapper/auth/webid/WebIDDelegationExceptionMapper.java
  src/main/java/com/atomgraph/linkeddatahub/server/mapper/auth/webid/WebIDLoadingExceptionMapper.java
  src/main/java/com/atomgraph/linkeddatahub/server/mapper/auth/oauth2/TokenExpiredExceptionMapper.java
  src/main/java/com/atomgraph/linkeddatahub/server/filter/request/ProxyRequestFilter.java
  src/main/java/com/atomgraph/linkeddatahub/client/RedirectingClient.java
  src/main/java/com/atomgraph/linkeddatahub/client/GraphStoreClient.java
  src/main/java/com/atomgraph/linkeddatahub/client/filter/auth/WebIDDelegationFilter.java
  src/main/java/com/atomgraph/linkeddatahub/client/filter/auth/IDTokenDelegationFilter.java
  src/main/java/com/atomgraph/linkeddatahub/server/filter/request/auth/DPoPFilter.java
  src/main/java/com/atomgraph/linkeddatahub/server/oidc/TokenVerifier.java
  src/main/java/com/atomgraph/linkeddatahub/server/oidc/Issuer.java
  src/main/java/com/atomgraph/linkeddatahub/server/oidc/Clients.java
  src/main/java/com/atomgraph/linkeddatahub/resource/oidc/Authorize.java
  src/main/java/com/atomgraph/linkeddatahub/resource/oidc/Token.java
)
# web.xml is transcribed query by query: only these context params count
queries=(webIDQuery userAccountQuery agentQuery)

changed=()
while IFS= read -r file; do
  [ -n "$file" ] && changed+=("$file")
done < <(git diff --name-only "$base" "$head" -- "${sources[@]}")

query_text() { # <revision> <param name>
  git show "$1:$web_xml" | xmllint --xpath "string(//*[local-name()='context-param'][*[local-name()='param-name']='$config$2']/*[local-name()='param-value'])" -
}
for query in "${queries[@]}"; do
  if [ "$(query_text "$base" "$query")" != "$(query_text "$head" "$query")" ]; then
    changed+=("$web_xml ($query)")
  fi
done

[ ${#changed[@]} -eq 0 ] && exit 0
[ -n "$(git diff --name-only "$base" "$head" -- "$model")" ] && exit 0

{
  echo "$model transcribes these sources, and $(git rev-parse --short "$base")..$(git rev-parse --short "$head") changes them without touching the model:"
  printf '  %s\n' "${changed[@]}"
  echo "Change the matching definitions in $model in the same commit, or record in $model/README.md why they stand."
} >&2
exit 1
