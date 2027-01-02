#!/usr/bin/env bash
set -uo pipefail

# Test: a query that fills the store's heap stops the store cleanly and it comes back.
#
# The 60 s query timeout bounds a query's time, not its memory. A query that materialises a large
# intermediate result (the five-way self-join, sorted) reaches OutOfMemoryError against the load
# stack's small Fuseki heap before the timeout fires. A JVM that keeps running past an
# OutOfMemoryError is in an undefined state and may answer every later query with a 500. The guard is
# -XX:+ExitOnOutOfMemoryError plus restart: on-failure: the JVM exits and the container restarts, so
# within seconds the store answers again. So after the concurrent queries stop, the store must serve a
# trivial query 200 again within the recovery window. And the restart must be that guard's doing: the
# JVM logs "Terminating due to java.lang.OutOfMemoryError" as it exits, which a container killed for
# its memory limit (exit 137) or crashing for any other reason does not.

. "$(dirname "$0")/lib/load.sh"

CONC="${CONC:-4}"
DURATION="${DURATION:-60}"
RECOVERY="${RECOVERY:-60}"
QUERY="$(dirname "$0")/queries/memory-bound.rq"

root=$(cd "$(dirname "$0")/../.." && pwd)
base="${END_USER_BASE_URL:-https://localhost:4443/}"
doc="${base}heap-load/"

export LDH_BASE="$base"
export LDH_CERT_FILE="${OWNER_CERT_KEYSTORE:-${root}/tests/http/ssl/owner/keystore.p12}"
export LDH_CERT_PASSWORD="${OWNER_CERT_PWD:-$(cat "${root}/secrets/owner_cert_password.txt")}"
# ldh verifies the server against the stack's self-signed certificate, beside the owner's keystore
[ "${LDH_INSECURE:-}" = true ] || export LDH_CACERT="${LDH_CACERT:-$(dirname "$LDH_CERT_FILE")/../server/server.crt}"

hash ldh 2>/dev/null || { echo >&2 "ldh not on \$PATH (make cli). Aborting."; exit 1; }

load_out=$(mktemp)
probe_out=$(mktemp)
teardown() {
    ldh delete "$doc" >/dev/null 2>&1 || true
    rm -f "$load_out" "$probe_out"
}
trap teardown EXIT

# a query reads only the graphs of this dataspace, and a fresh one holds the root alone: 9 triples, whose five-way
# join is 59049 rows, sorted without filling the heap. One more document of 64 values brings it to about 80 triples,
# billions of rows, which the sort cannot hold. Seeded as the owner; the dataspace is public, so the load reads it
ldh delete "$doc" >/dev/null 2>&1 || true
{
    echo "<${doc}> <http://www.w3.org/1999/02/22-rdf-syntax-ns#type> <https://w3id.org/atomgraph/linkeddatahub/document-hierarchy#Item> ."
    echo "<${doc}> <http://purl.org/dc/terms/title> \"Heap load data\" ."
    echo "<${doc}> <http://xmlns.com/foaf/0.1/primaryTopic> <${doc}#this> ."
    for i in $(seq 1 64); do echo "<${doc}#this> <https://example.org/test#value> \"${i}\" ."; done
} | ldh put -t "application/n-triples" "$doc" >/dev/null || exit 1

restarts_before=$(fuseki_restart_count)
started=$(now_s)
echo "DEBUG: fuseki restarts before: ${restarts_before}"

probe "$DURATION" "$probe_out" &
probe_pid=$!
run_load "$CONC" "$DURATION" "$QUERY" "$load_out"
wait "$probe_pid"

# give the store the recovery window to exit and come back, then check it answers
recovered=0
deadline=$(( $(now_s) + RECOVERY ))
while [ "$(now_s)" -lt "$deadline" ]; do
    if fuseki_answers; then recovered=1; break; fi
    sleep 3
done

restarts_after=$(fuseki_restart_count)
# a relative --since, so a Docker Desktop VM clock that drifts from the host's cannot shift the window; the
# 5 s margin reaches before this run, where no earlier test fills the heap
oom_exits=$(dc logs --no-color --since "$(( $(now_s) - started + 5 ))s" fuseki 2>&1 | grep -c 'Terminating due to java.lang.OutOfMemoryError' || true)

report "heap pressure (${CONC} concurrent for ${DURATION}s)" "$load_out" "$probe_out"
echo "DEBUG: fuseki restarts after: ${restarts_after} (delta $(( restarts_after - restarts_before )))"
echo "DEBUG: JVM exits on OutOfMemoryError logged: ${oom_exits}"
echo "DEBUG: store answers a trivial query again: $([ "$recovered" = 1 ] && echo yes || echo no)"

status=0

# the guard fired: the JVM exited on the heap pressure and the container restarted at least once. Without
# -XX:+ExitOnOutOfMemoryError the JVM stays up (restart count unchanged) and limps along answering 500s
if [ "$restarts_after" -le "$restarts_before" ]; then
    echo "FAIL: fuseki never restarted (${restarts_before} -> ${restarts_after}) - the JVM kept running past the heap pressure instead of exiting" >&2
    status=1
fi

# and it was the JVM exiting on OutOfMemoryError that restarted it, not some other way of dying
if [ "$oom_exits" -eq 0 ]; then
    echo "FAIL: fuseki logged no exit on OutOfMemoryError - it restarted for another reason (killed at the container memory limit?)" >&2
    status=1
fi

# and it recovered: the store serves a trivial query again within the window
if [ "$recovered" -ne 1 ]; then
    echo "FAIL: the store did not answer a trivial query within ${RECOVERY}s of the load stopping - it did not recover" >&2
    status=1
fi

exit "$status"
