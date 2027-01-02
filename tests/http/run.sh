#!/usr/bin/env bash

if [ "$#" -ne 4 ]; then
  echo "Usage:   $0" '$owner_pem_file $owner_cert_password $secretary_pem_file $secretary_cert_password' >&2
  echo "Example: $0 $PWD/ssl/owner/cert.pem OwnerPassword $PWD/ssl/secretary/cert.pem SecretaryPassword" >&2
  echo "Note: special characters such as $ need to be escaped in passwords!" >&2
  exit 1
fi

hash ldh 2>/dev/null || { echo >&2 "ldh not on \$PATH. Build it with 'mvn package' in cli/ and add cli/bin to \$PATH. Aborting."; exit 1; }

export OWNER_CERT_FILE="$(realpath "$1")"
export OWNER_CERT_PWD="$2"
export SECRETARY_CERT_FILE="$(realpath "$3")"
export SECRETARY_CERT_PWD="$4"

# the platform generates a PKCS12 keystore and derives the PEM beside it: ldh reads the keystore,
# the curl assertions read the PEM

export OWNER_CERT_KEYSTORE="$(dirname "$OWNER_CERT_FILE")/keystore.p12"
export SECRETARY_CERT_KEYSTORE="$(dirname "$SECRETARY_CERT_FILE")/keystore.p12"

for keystore in "$OWNER_CERT_KEYSTORE" "$SECRETARY_CERT_KEYSTORE"
do
    [ -f "$keystore" ] || { echo >&2 "PKCS12 keystore not found next to the certificate: $keystore. Aborting."; exit 1; }
done

# ldh verifies the server, so it is given the stack's self-signed server certificate, which
# server-cert-gen.sh writes to ssl/server/ beside ssl/owner/. LDH_CACERT names another one
if [ -z "${LDH_CACERT:-}" ]; then
    LDH_CACERT="$(dirname "$OWNER_CERT_FILE")/../server/server.crt"
    [ -f "$LDH_CACERT" ] || { echo >&2 "Server certificate not found: $LDH_CACERT. Set LDH_CACERT to the stack's server certificate. Aborting."; exit 1; }
    LDH_CACERT="$(realpath "$LDH_CACERT")"
fi
export LDH_CACERT

export STATUS_OK=200
export STATUS_DELETE_SUCCESS='200|204'
export STATUS_PATCH_SUCCESS='200|201|204'
export STATUS_POST_SUCCESS='200|201|204'
export STATUS_PUT_SUCCESS='200|201|204'
export STATUS_CREATED=201
export STATUS_NO_CONTENT=204
export STATUS_PARTIAL_CONTENT=206
export STATUS_UPDATED='201|204'
export STATUS_SEE_OTHER=303
export STATUS_NOT_MODIFIED=304
export STATUS_PERMANENT_REDIRECT=308
export STATUS_BAD_REQUEST=400
export STATUS_UNAUTHORIZED=401
export STATUS_FORBIDDEN=403
export STATUS_NOT_FOUND=404
export STATUS_METHOD_NOT_ALLOWED=405
export STATUS_NOT_ACCEPTABLE=406
export STATUS_CONFLICT=409
export STATUS_PRECONDITION_FAILED=412
export STATUS_REQUEST_ENTITY_TOO_LARGE=413
export STATUS_UNSUPPORTED_MEDIA=415
export STATUS_RANGE_NOT_SATISFIABLE=416
export STATUS_UNPROCESSABLE_ENTITY=422
export STATUS_PRECONDITION_REQUIRED=428
export STATUS_INTERNAL_SERVER_ERROR=500
export STATUS_NOT_IMPLEMENTED=501
export STATUS_BAD_GATEWAY=502

# Millisecond epoch. Uses GNU date when available, otherwise falls back to Python.
_ms_probe=$(date +%s%3N 2>/dev/null)
if [[ "$_ms_probe" == *N ]] || [ -z "$_ms_probe" ]; then
    function now_ms() { python3 -c 'import time; print(int(time.time()*1000))'; }
else
    function now_ms() { date +%s%3N; }
fi
unset _ms_probe

# Escape a string for embedding inside a JSON string literal.
function json_escape()
{
    local s="$1"
    s="${s//\\/\\\\}"
    s="${s//\"/\\\"}"
    s="${s//	/\\t}"
    # Strip carriage returns, then encode newlines.
    s="${s//$'\r'/}"
    s="${s//$'\n'/\\n}"
    # Strip remaining control characters (anything below 0x20) - they would break JSON.
    s="$(printf '%s' "$s" | LC_ALL=C tr -d '\000-\037')"
    printf '%s' "$s"
}

function run_tests()
{
    local suite_name="$1"
    shift

    # HTTP_TEST_SUITES, when set, names the suites to run (space-separated); signup runs always, the others depend on it
    if [ -n "${HTTP_TEST_SUITES:-}" ] && [ "$suite_name" != "signup" ] && [[ " $HTTP_TEST_SUITES " != *" $suite_name "* ]]; then
        return 0
    fi

    local suite_start_ms suite_end_ms
    suite_start_ms=$(now_ms)

    local results_file=""
    if [ -n "$TEST_RESULTS_DIR" ]; then
        mkdir -p "$TEST_RESULTS_DIR"
        results_file="$TEST_RESULTS_DIR/${suite_name}.ctrf.json"
        : > "$results_file.tests"
    fi

    local tests_total=0 tests_passed=0 tests_failed=0

    for script_pathname in "$@"
    do
        echo -n "$script_pathname";
        local script_filename script_directory
        script_filename=$(basename "$script_pathname")
        script_directory=$(dirname "$script_pathname")

        local log_file
        log_file=$(mktemp)
        local t_start_ms t_end_ms duration_ms exit_code
        t_start_ms=$(now_ms)
        ( cd "$script_directory" || exit;
            bash -e "$script_filename";
        ) > "$log_file" 2>&1
        exit_code=$?
        t_end_ms=$(now_ms)
        duration_ms=$(( t_end_ms - t_start_ms ))

        local status
        if [[ $exit_code == "0" ]]
        then
            echo "   ok"
            status="passed"
            (( tests_passed += 1 ))
        else
            echo "   failed";
            status="failed"
            (( tests_failed += 1 ))
            # the suite's own tally, and the run's: each caller used to add the return value itself, and one
            # of the sixteen did not - so every failure under imports/ was printed, counted here, and dropped,
            # leaving "### Failed tests: 0" and a green workflow over a red test
            (( error_count += 1 ))
            # Echo the captured output so CI logs still show the failure.
            cat "$log_file"
        fi
        (( tests_total += 1 ))

        if [ -n "$results_file" ]; then
            local message=""
            if [ "$status" = "failed" ]; then
                # Keep the last ~4 KiB of captured output for the report.
                message=$(tail -c 4096 "$log_file")
            fi
            local rel_name="${script_pathname#./}"
            {
                printf '    {'
                printf '"name":"%s",' "$(json_escape "$rel_name")"
                printf '"status":"%s",' "$status"
                printf '"duration":%s,' "$duration_ms"
                printf '"suite":"%s"' "$(json_escape "$suite_name")"
                if [ -n "$message" ]; then
                    printf ',"message":"%s"' "$(json_escape "$message")"
                fi
                printf '}\n'
            } >> "$results_file.tests"
        fi

        rm -f "$log_file"
    done

    suite_end_ms=$(now_ms)

    if [ -n "$results_file" ]; then
        {
            printf '{\n'
            printf '  "results": {\n'
            printf '    "tool": {"name": "http-tests-run.sh"},\n'
            printf '    "summary": {\n'
            printf '      "tests": %s,\n' "$tests_total"
            printf '      "passed": %s,\n' "$tests_passed"
            printf '      "failed": %s,\n' "$tests_failed"
            printf '      "pending": 0,\n'
            printf '      "skipped": 0,\n'
            printf '      "other": 0,\n'
            printf '      "suites": 1,\n'
            printf '      "start": %s,\n' "$suite_start_ms"
            printf '      "stop": %s\n' "$suite_end_ms"
            printf '    },\n'
            printf '    "tests": [\n'
            # Join the per-test JSON object lines with commas.
            awk 'NR>1 {printf ",\n"} {printf "%s", $0}' "$results_file.tests"
            printf '\n    ]\n'
            printf '  }\n'
            printf '}\n'
        } > "$results_file"
        rm -f "$results_file.tests"
    fi

    return $tests_failed
}

function download_dataset()
{
    curl -s -f \
      -H "Accept: application/trig" \
      "$1"
}

# The entity tag of a document, for a conditional write. A write to a document that already exists must
# carry If-Match: the graph store applies one by reading the graph, changing it in memory and writing the
# whole thing back, so two unconditional writers overwrite each other with nothing to show for it.
# The tag identifies a NEGOTIATED VARIANT rather than the graph alone - the same document answers a
# different tag as RDF/XML than as Turtle - so it is read with the Accept the write will send, and the
# write has to send that same Accept.
function etag()
{
    local uri="$1" cert_file="$2" cert_pwd="$3" accept="${4:-application/n-triples}"

    local tag
    tag=$(curl -k -s -I \
      -E "$cert_file":"$cert_pwd" \
      -H "Accept: $accept" \
      "$uri" \
    | grep -i '^etag:' | tr -d '\r' | sed 's/^[Ee][Tt][Aa][Gg]: *//')

    # say so rather than hand back an empty If-Match: the server refuses a blank one, so a silent empty
    # tag would surface as an unexplained 428 on the write instead of naming the document it came from
    if [ -z "$tag" ]; then
        echo "### etag: no entity tag for <$uri> as $accept" >&2
    fi

    printf '%s' "$tag"
}

function initialize_dataset()
{
    echo "@base <$1> ." \
    | cat - "$2" \
    | curl -f -s \
      -X PUT \
      --data-binary @- \
      -H "Content-Type: application/trig" \
      "$3" > /dev/null
}

# Packages are declared in the application's settings, and no dataset restore touches those: the import
# set is the one piece of application state a test can change and leave behind. It is also the most
# consequential, since a package changes how every document renders and which constraints a write is
# held to - a leaked import turned one failing test into two, the second dying on a 422 from a
# constraint the package brought with it. Removing every ldh:import here means a test cannot poison the
# next one, and none has to remember to clean up after itself.
#
# Unconditional rather than restored from a snapshot: the suite tests the committed configuration,
# which declares no packages. A deployment whose own config declares one loses it for the run and gets
# it back on the next restart.
#
# Read first, and PATCH only when there is something to remove: a settings PATCH clears and rebuilds
# the imports closure on the way through, which is not a cost worth paying 210 times for a no-op.
function reset_packages()
{
    local settings code
    settings=$(curl -k -s -w '\n%{http_code}' \
      -E "$OWNER_CERT_FILE":"$OWNER_CERT_PWD" \
      -H "Accept: application/n-triples" \
      "${END_USER_BASE_URL}settings")
    code="${settings##*$'\n'}"

    if [ "$code" != "200" ]; then
        echo "DEBUG: reset_packages: GET ${END_USER_BASE_URL}settings returned $code" >&2
        return 1
    fi
    if ! grep -q 'linkeddatahub#import' <<< "$settings"; then
        return 0
    fi

    code=$(curl -k -s -o /dev/null -w "%{http_code}" \
      -X PATCH \
      -E "$OWNER_CERT_FILE":"$OWNER_CERT_PWD" \
      -H "Content-Type: application/sparql-update" \
      -H "Accept: application/n-triples" \
      -H "If-Match: $(etag "${END_USER_BASE_URL}settings" "$OWNER_CERT_FILE" "$OWNER_CERT_PWD")" \
      -d "DELETE { ?app <https://w3id.org/atomgraph/linkeddatahub#import> ?package } WHERE { ?app <https://w3id.org/atomgraph/linkeddatahub#import> ?package }" \
      "${END_USER_BASE_URL}settings")

    if [ "$code" != "204" ]; then
        echo "DEBUG: reset_packages: PATCH ${END_USER_BASE_URL}settings returned $code" >&2
        return 1
    fi
}

# Empties the platform's in-JVM graph cache and every assembled imports closure. The datasets and the
# Varnish layers are the other two caches a test restores; this is the third, and the only one a test
# could not reach before /clear stopped requiring an ontology URI. Without it, a graph the repository
# cached under a vocabulary URI survives the dataset being replaced and answers for the next test.
# No URI is passed on purpose: nothing needs reloading here, and the closures rebuild lazily.
function clear_ontology()
{
    # An empty form body, not a bodyless POST. /clear is @Consumes(APPLICATION_FORM_URLENCODED), and a
    # request carrying no Content-Type fails it before the method is reached - measured as a 500, which
    # under curl -f aborted every test in the suite with no output at all. Hence also the code check:
    # a helper every test depends on has to say what went wrong rather than end it silently.
    local code
    code=$(curl -k -s -o /dev/null -w "%{http_code}" \
      -X POST \
      -E "$OWNER_CERT_FILE":"$OWNER_CERT_PWD" \
      --data "" \
      "${ADMIN_BASE_URL}clear")

    if [[ ! "$code" =~ ^(200|204)$ ]]; then
        echo "DEBUG: clear_ontology: POST ${ADMIN_BASE_URL}clear returned $code" >&2
        return 1
    fi
}

function purge_cache()
{
    local service_name="$1"

    if [ -n "$(docker compose -f "$HTTP_TEST_ROOT/../../docker-compose.yml" -f "$HTTP_TEST_ROOT/docker-compose.http-tests.yml" --env-file "$HTTP_TEST_ROOT/.env" ps -q | grep "$(docker compose -f "$HTTP_TEST_ROOT/../../docker-compose.yml" -f "$HTTP_TEST_ROOT/docker-compose.http-tests.yml" --env-file "$HTTP_TEST_ROOT/.env" ps -q $service_name )" )" ]; then
        docker compose -f "$HTTP_TEST_ROOT/../../docker-compose.yml" -f "$HTTP_TEST_ROOT/docker-compose.http-tests.yml" --env-file "$HTTP_TEST_ROOT/.env" exec -T "$service_name" varnishadm "ban req.url ~ /" > /dev/null # purge all entries
    fi
}

# The graph versioning repository, as the versioning tests read it. VERSIONING_BACKEND says where the stack versions to:
# "git" is a bare repository on this host (VERSIONING_GIT_DIR), which the stack's container writes through a bind mount,
# read with git; "github" is a GitHub repository (VERSIONING_TEST_REPO, "owner/repo"), read with gh and GITHUB_TOKEN.
# Unset, versioning is not configured and the versioning tests skip. VERSIONING_TEST_BRANCH is the branch, main by default

function versioning_enabled()
{
    case "${VERSIONING_BACKEND:-}" in
        git) [ -n "${VERSIONING_GIT_DIR:-}" ] && command -v git > /dev/null ;;
        github) [ -n "${VERSIONING_TEST_REPO:-}" ] && [ -n "${GITHUB_TOKEN:-}" ] && command -v gh > /dev/null ;;
        *) return 1 ;;
    esac
}

# git on the bare repository; the container writes it as another user, which git would otherwise refuse to read
function versioning_git()
{
    git -c safe.directory='*' --git-dir="$VERSIONING_GIT_DIR" "$@"
}

# the SHA of the latest commit of a file on the branch, or nothing when it has none
function versioning_latest_sha()
{
    local path="$1"

    if [ "$VERSIONING_BACKEND" = "github" ]; then
        gh api "repos/${VERSIONING_TEST_REPO}/commits?path=${path}&sha=${VERSIONING_TEST_BRANCH:-main}&per_page=1" --jq '.[0].sha' 2> /dev/null || true
    else
        versioning_git log -1 --format=%H "${VERSIONING_TEST_BRANCH:-main}" -- "$path" 2> /dev/null || true
    fi
}

# the author name of the latest commit of a file on the branch (the agent's WebID), or nothing when it has none
function versioning_latest_author()
{
    local path="$1"

    if [ "$VERSIONING_BACKEND" = "github" ]; then
        gh api "repos/${VERSIONING_TEST_REPO}/commits?path=${path}&sha=${VERSIONING_TEST_BRANCH:-main}&per_page=1" --jq '.[0].commit.author.name' 2> /dev/null || true
    else
        versioning_git log -1 --format=%an "${VERSIONING_TEST_BRANCH:-main}" -- "$path" 2> /dev/null || true
    fi
}

# the commits of a file on the branch, most recent first, one per line: the SHA and the author datetime in epoch seconds, tab-separated
function versioning_history()
{
    local path="$1"

    if [ "$VERSIONING_BACKEND" = "github" ]; then
        gh api "repos/${VERSIONING_TEST_REPO}/commits?path=${path}&sha=${VERSIONING_TEST_BRANCH:-main}&per_page=100" \
            --jq '.[] | "\(.sha)\t\(.commit.author.date | fromdateiso8601)"' 2> /dev/null || true
    else
        versioning_git log --format='%H%x09%at' "${VERSIONING_TEST_BRANCH:-main}" -- "$path" 2> /dev/null || true
    fi
}

# the author datetime of a commit, ISO 8601 in UTC (2026-12-19T10:00:00Z)
function versioning_commit_date()
{
    local sha="$1"

    if [ "$VERSIONING_BACKEND" = "github" ]; then
        gh api "repos/${VERSIONING_TEST_REPO}/commits/${sha}" --jq '.commit.author.date'
    else
        TZ=UTC versioning_git log -1 --date=format-local:%Y-%m-%dT%H:%M:%SZ --format=%ad "$sha"
    fi
}

# a file's content at a commit, the branch's head by default; fails when the file is not there
function versioning_file()
{
    local path="$1"
    local ref="${2:-${VERSIONING_TEST_BRANCH:-main}}"

    if [ "$VERSIONING_BACKEND" = "github" ]; then
        gh api "repos/${VERSIONING_TEST_REPO}/contents/${path}?ref=${ref}" -H "Accept: application/vnd.github.raw"
    else
        versioning_git show "${ref}:${path}"
    fi
}

# whether a file is on the branch's head
function versioning_file_exists()
{
    local path="$1"

    if [ "$VERSIONING_BACKEND" = "github" ]; then
        gh api "repos/${VERSIONING_TEST_REPO}/contents/${path}?ref=${VERSIONING_TEST_BRANCH:-main}" > /dev/null 2>&1
    else
        versioning_git cat-file -e "${VERSIONING_TEST_BRANCH:-main}:${path}" 2> /dev/null
    fi
}

export OWNER_URI="$(webid-uri.sh "$OWNER_CERT_FILE")"
if [ -z "$OWNER_URI" ]; then
    echo "Failed to extract the owner's WebID URI from the cert file: $OWNER_CERT_FILE"
    exit 1
fi

printf "### Owner agent URI: %s\n" "$OWNER_URI"

export SECRETARY_URI="$(webid-uri.sh "$SECRETARY_CERT_FILE")"

if [ -z "$SECRETARY_URI" ]; then
    echo "Failed to extract the secretary's WebID URI from the cert file: $SECRETARY_CERT_FILE"
    exit 1
fi

printf "### Secretary agent URI: %s\n" "$SECRETARY_URI"

export -f etag
export -f initialize_dataset
export -f purge_cache
export -f reset_packages
export -f clear_ontology
export -f versioning_enabled
export -f versioning_git
export -f versioning_latest_sha
export -f versioning_latest_author
export -f versioning_history
export -f versioning_commit_date
export -f versioning_file
export -f versioning_file_exists

export HTTP_TEST_ROOT="$PWD"
# the tests read the bare versioning repository from their own folders
[ -z "${VERSIONING_GIT_DIR:-}" ] || export VERSIONING_GIT_DIR="$(realpath "$VERSIONING_GIT_DIR")"

# purge_cache runs docker compose with this directory's .env, and compose requires PROXY_SECRET and
# WEBALGEBRA_CALLER_SECRET. Locally they live in the repository's .env (make secrets); CI puts them in the environment
if [ -z "$PROXY_SECRET" ] && [ -f "$HTTP_TEST_ROOT/../../.env" ]; then
    PROXY_SECRET=$(grep -m1 '^PROXY_SECRET=' "$HTTP_TEST_ROOT/../../.env" | cut -d= -f2-)
    [ -z "$PROXY_SECRET" ] || export PROXY_SECRET
fi
if [ -z "$WEBALGEBRA_CALLER_SECRET" ] && [ -f "$HTTP_TEST_ROOT/../../.env" ]; then
    WEBALGEBRA_CALLER_SECRET=$(grep -m1 '^WEBALGEBRA_CALLER_SECRET=' "$HTTP_TEST_ROOT/../../.env" | cut -d= -f2-)
    [ -z "$WEBALGEBRA_CALLER_SECRET" ] || export WEBALGEBRA_CALLER_SECRET
fi

# nginx rate-limits every client by its address, but for requests carrying the proxy secret in Rate-Limit-Exempt. The
# suite's requests all come from the runner's one address, and a conformance test sends a hundred and more back to
# back: without the header they are refused with 429 as the run's pace has it. Every curl of the suite reads this
# config. The ldh CLI sends no such header, and its requests stay limited
if [ -n "$PROXY_SECRET" ]; then
    CURL_HOME=$(mktemp -d)
    printf 'header = "Rate-Limit-Exempt: %s"\n' "$PROXY_SECRET" > "$CURL_HOME/.curlrc"
    export CURL_HOME
fi
export TEST_RESULTS_DIR="${TEST_RESULTS_DIR:-$HTTP_TEST_ROOT/out}"
mkdir -p "$TEST_RESULTS_DIR"
export END_USER_ENDPOINT_URL="http://localhost:3030/end-user/"
export ADMIN_ENDPOINT_URL="http://localhost:3030/admin/"
export END_USER_BASE_URL="https://localhost:4443/"
export ADMIN_BASE_URL="https://admin.localhost:4443/"
export PACKAGES_BASE_URL="https://packages.localhost:4443/" # the fixture package registry, tests/packages
# the second instance (docker-compose.http-tests.yml, linkeddatahub-remote): none of its dataspaces is one of the first's.
# Its entrypoint generates its owner's certificate under remote/ssl/owner, protected by the same password secret
export REMOTE_END_USER_ENDPOINT_URL="http://localhost:3030/remote.end-user/"
export REMOTE_ADMIN_ENDPOINT_URL="http://localhost:3030/remote.admin/"
export REMOTE_END_USER_BASE_URL="https://remote.localhost:4443/"
export REMOTE_ADMIN_BASE_URL="https://admin.remote.localhost:4443/"
export REMOTE_OWNER_CERT_FILE="$HTTP_TEST_ROOT/remote/ssl/owner/cert.pem"
export REMOTE_OWNER_CERT_KEYSTORE="$HTTP_TEST_ROOT/remote/ssl/owner/keystore.p12"
export END_USER_VARNISH_SERVICE="varnish-end-user"
export ADMIN_VARNISH_SERVICE="varnish-admin"
export FRONTEND_VARNISH_SERVICE="varnish-frontend"

error_count=0

### Signup test ###

export AGENT_CERT_FILE=$(mktemp)
export AGENT_CERT_KEYSTORE=$(mktemp)
export AGENT_CERT_PWD="changeit"

start_time=$(date +%s)

run_tests "signup" "signup.sh"

export AGENT_URI="$(webid-uri.sh "$AGENT_CERT_FILE")"
printf "### Signed up agent URI: %s\n" "$AGENT_URI"

# publish the fixture package registry before the datasets are stored, so that every test's reset restores it
"$HTTP_TEST_ROOT/../packages/publish.sh" "$PACKAGES_BASE_URL" "$OWNER_CERT_KEYSTORE" "$OWNER_CERT_PWD"

# store the end-user and admin datasets
export TMP_END_USER_DATASET=$(mktemp)
export TMP_ADMIN_DATASET=$(mktemp)
download_dataset "$END_USER_ENDPOINT_URL" > "$TMP_END_USER_DATASET"
download_dataset "$ADMIN_ENDPOINT_URL" > "$TMP_ADMIN_DATASET"
export TMP_REMOTE_END_USER_DATASET=$(mktemp)
export TMP_REMOTE_ADMIN_DATASET=$(mktemp)
download_dataset "$REMOTE_END_USER_ENDPOINT_URL" > "$TMP_REMOTE_END_USER_DATASET"
download_dataset "$REMOTE_ADMIN_ENDPOINT_URL" > "$TMP_REMOTE_ADMIN_DATASET"

### Other tests ###

run_tests "add" $(find ./add/ -type f -name '*.sh')
run_tests "admin" $(find ./admin/ -type f -name '*.sh')
run_tests "dataspaces" $(find ./dataspaces/ -type f -name '*.sh')
run_tests "access" $(find ./access/ -type f -name '*.sh')
run_tests "formal" $(find ./formal/ -type f -name '*.sh')
run_tests "oauth" $(find ./oauth/ -type f -name '*.sh')
run_tests "imports" $(find ./imports/ -type f -name '*.sh')
run_tests "push" $(find ./push/ -type f -name '*.sh')
run_tests "document-hierarchy" $(find ./document-hierarchy/ -type f -name '*.sh')
run_tests "misc" $(find ./misc/ -type f -name '*.sh')
run_tests "static" $(find ./static/ -type f -name '*.sh')
run_tests "proxy" $(find ./proxy/ -type f -name '*.sh')
run_tests "mount" $(find ./mount/ -type f -name '*.sh')
run_tests "federation" $(find ./federation/ -type f -name '*.sh')
run_tests "sparql-protocol" $(find ./sparql-protocol/ -type f -name '*.sh')
run_tests "versioning" $(find ./versioning/ -type f -name '*.sh')
run_tests "language" $(find ./language/ -type f -name '*.sh')
run_tests "rdfa" $(find ./rdfa/ -type f -name '*.sh')
run_tests "system" $(find ./system/ -type f -name '*.sh')
run_tests "void" $(find ./void/ -type f -name '*.sh')

end_time=$(date +%s)
runtime=$((end_time-start_time))

echo "### Failed tests: ${error_count} Test duration: ${runtime} s"

### Exit

# restore original datasets
initialize_dataset "$END_USER_BASE_URL" "$TMP_END_USER_DATASET" "$END_USER_ENDPOINT_URL"
initialize_dataset "$ADMIN_BASE_URL" "$TMP_ADMIN_DATASET" "$ADMIN_ENDPOINT_URL"
initialize_dataset "$REMOTE_END_USER_BASE_URL" "$TMP_REMOTE_END_USER_DATASET" "$REMOTE_END_USER_ENDPOINT_URL"
initialize_dataset "$REMOTE_ADMIN_BASE_URL" "$TMP_REMOTE_ADMIN_DATASET" "$REMOTE_ADMIN_ENDPOINT_URL"

rm "$AGENT_CERT_FILE"
rm "$TMP_END_USER_DATASET"
rm "$TMP_ADMIN_DATASET"
rm "$TMP_REMOTE_END_USER_DATASET"
rm "$TMP_REMOTE_ADMIN_DATASET"

exit $error_count
