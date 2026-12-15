#!/usr/bin/env bash
set -euo pipefail

# A client that is not one of this deployment's pages (here, the other instance's dataspaces) is shown to the agent,
# who lets it act for them or not; silently, it is told consent is missing. Consent given is kept: the next sign-in is
# silent. A denial is kept nowhere.

source "${HTTP_TEST_ROOT}/oidc/lib.sh"

# deny the other instance's admin dataspace, which is never consented to

answer=$(authorize "$OWNER_CERT_FILE" "$OWNER_CERT_PWD" "$REMOTE_ADMIN_BASE_URL" --data-urlencode "prompt=none")
echo "DEBUG: silent sign-in to a foreign client: $answer"
[ "$(query_param "${answer#* }" error)" = "consent_required" ] || { echo "A foreign client got a code without consent"; exit 1; }

page=$(curl -k -s -G -E "$OWNER_CERT_FILE":"$OWNER_CERT_PWD" \
  --data-urlencode "response_type=code" \
  --data-urlencode "client_id=${REMOTE_ADMIN_BASE_URL}oidc/client" \
  --data-urlencode "redirect_uri=${REMOTE_ADMIN_BASE_URL}${CALLBACK_PATH}" \
  --data-urlencode "scope=openid webid" \
  --data-urlencode "state=s" \
  --data-urlencode "code_challenge=$($DPOP pkce | sed -n 2p)" \
  --data-urlencode "code_challenge_method=S256" \
  "${END_USER_BASE_URL}oidc/authorize")
echo "DEBUG: consent page: $page"
interaction=$(grep -o 'name="interaction" value="[^"]*"' <<< "$page" | sed 's/.*value="//; s/"$//')
[ -n "$interaction" ] || { echo "No consent screen was shown"; exit 1; }

location=$(curl -k -s -o /dev/null -w "%{redirect_url}" -E "$OWNER_CERT_FILE":"$OWNER_CERT_PWD" \
  --data-urlencode "interaction=$interaction" --data-urlencode "decision=deny" "${END_USER_BASE_URL}oidc/authorize")
echo "DEBUG: denied: $location"
[ "$(query_param "$location" error)" = "access_denied" ] || { echo "A denial did not answer access_denied"; exit 1; }

# the answer is the agent's alone: another agent cannot answer the screen shown to the owner

page=$(curl -k -s -G -E "$OWNER_CERT_FILE":"$OWNER_CERT_PWD" \
  --data-urlencode "response_type=code" \
  --data-urlencode "client_id=${REMOTE_ADMIN_BASE_URL}oidc/client" \
  --data-urlencode "redirect_uri=${REMOTE_ADMIN_BASE_URL}${CALLBACK_PATH}" \
  --data-urlencode "scope=openid webid" \
  --data-urlencode "code_challenge=$($DPOP pkce | sed -n 2p)" \
  --data-urlencode "code_challenge_method=S256" \
  "${END_USER_BASE_URL}oidc/authorize")
interaction=$(grep -o 'name="interaction" value="[^"]*"' <<< "$page" | sed 's/.*value="//; s/"$//')
status=$(curl -k -s -o /dev/null -w "%{http_code}" -E "$SECRETARY_CERT_FILE":"$SECRETARY_CERT_PWD" \
  --data-urlencode "interaction=$interaction" --data-urlencode "decision=allow" "${END_USER_BASE_URL}oidc/authorize")
echo "DEBUG: answered by another agent: $status"
[ "$status" = "$STATUS_BAD_REQUEST" ] || { echo "Another agent answered the owner's consent screen: $status"; exit 1; }

# consent to the other instance's end-user dataspace, once; then signing in is silent

answer=$(authorize "$OWNER_CERT_FILE" "$OWNER_CERT_PWD" "$REMOTE_END_USER_BASE_URL" --data-urlencode "prompt=none")
echo "DEBUG: silent sign-in before consent: $answer"
if [ "$(query_param "${answer#* }" error)" = "consent_required" ]; then
    page=$(curl -k -s -G -E "$OWNER_CERT_FILE":"$OWNER_CERT_PWD" \
      --data-urlencode "response_type=code" \
      --data-urlencode "client_id=${REMOTE_END_USER_BASE_URL}oidc/client" \
      --data-urlencode "redirect_uri=${REMOTE_END_USER_BASE_URL}${CALLBACK_PATH}" \
      --data-urlencode "scope=openid webid" \
      --data-urlencode "code_challenge=$($DPOP pkce | sed -n 2p)" \
      --data-urlencode "code_challenge_method=S256" \
      "${END_USER_BASE_URL}oidc/authorize")
    interaction=$(grep -o 'name="interaction" value="[^"]*"' <<< "$page" | sed 's/.*value="//; s/"$//')
    location=$(curl -k -s -o /dev/null -w "%{redirect_url}" -E "$OWNER_CERT_FILE":"$OWNER_CERT_PWD" \
      --data-urlencode "interaction=$interaction" --data-urlencode "decision=allow" "${END_USER_BASE_URL}oidc/authorize")
    echo "DEBUG: allowed: $location"
    [ -n "$(query_param "$location" code)" ] || { echo "Consent did not issue a code"; exit 1; }
fi

answer=$(authorize "$OWNER_CERT_FILE" "$OWNER_CERT_PWD" "$REMOTE_END_USER_BASE_URL" --data-urlencode "prompt=none")
echo "DEBUG: silent sign-in after consent: $answer"
[ -n "$(query_param "${answer#* }" code)" ] || { echo "Consent was not kept"; exit 1; }
