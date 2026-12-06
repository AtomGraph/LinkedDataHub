#!/bin/sh
# Recounts the instances per class of every TDB2 dataset under /fuseki/databases with class-stats.ru, straight on its
# files - no query timeout, and no write lock on a running store. Runs as the class-stats service, before fuseki starts
# (docker-compose.yml). A dataset whose files have not changed since its last count is skipped, so a restart without
# writes costs nothing. Never fails: a count that does not finish leaves the previous one, and fuseki starts either way.

DB=/fuseki/databases
JAVA="$JAVA_HOME/bin/java"
JAR="/fuseki/$(ls /fuseki | grep -m1 '\.jar$')"

# a running fuseki holds the datasets; its stale tdb.lock is removed below, which is only safe with it stopped
if nc -z -w 2 fuseki 3030 2>/dev/null; then
    echo "class-stats: fuseki is running, nothing counted" >&2
    exit 0
fi

# the datasets config.ttl declares, and those the admin API created under the run area
for loc in "$DB"/*/DB2 "$DB"/run/databases/*/DB2; do
    [ -d "$loc" ] || continue
    dataset="${loc%/DB2}"
    stamp="$dataset/class-stats.stamp"

    # lock files excepted: every open of the dataset, fuseki's and a read-only one alike, rewrites Data-*/tdb.lock
    if [ -f "$stamp" ] && [ -z "$(find "$loc" -path "$loc/Data-*" -type f ! -name tdb.lock -newer "$stamp" | head -n 1)" ]; then
        echo "class-stats: ${dataset#$DB/} unchanged since its last count" >&2
        continue
    fi

    # a stopped fuseki leaves its PID-1 lock behind, which this container's PID 1 would appear to own (see make load)
    rm -f "$loc/tdb.lock"
    started=$(date +%s)
    if "$JAVA" $JAVA_OPTIONS -cp "$JAR" tdb2.tdbupdate --loc="$loc" --update=/class-stats.ru; then
        touch "$stamp"
        echo "class-stats: ${dataset#$DB/} counted in $(( $(date +%s) - started )) s" >&2
    else
        echo "class-stats: ${dataset#$DB/} count failed after $(( $(date +%s) - started )) s, previous count kept" >&2
    fi
    rm -f "$loc/tdb.lock"
done

exit 0
