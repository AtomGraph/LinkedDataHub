#!/bin/sh
# Recounts the instances per class of TDB2 datasets with class-stats.ru, straight on their files - no query timeout,
# and no write lock on a running store. A dataset whose files have not changed since its last count is skipped, so a
# restart without writes costs nothing.
#
#   class-stats.sh                  as the class-stats service, before fuseki starts (docker-compose.yml): every dataset
#                                   fuseki serves - those config.ttl declares and those the admin API created under the
#                                   run area. Never fails: a count that does not finish leaves the previous one, and
#                                   fuseki starts either way.
#   class-stats.sh <dataset dir>…   the given datasets only (the folder holding DB2), wherever they are: for a store built
#                                   beside the live one - a bulk load into a new folder that is then swapped in - so that
#                                   it arrives counted and the service has nothing to count while fuseki is down. Fails
#                                   when a count does. The caller answers for no process having the dataset open.

DB=/fuseki/databases
CONFIG=/fuseki/config.ttl
JAVA="$JAVA_HOME/bin/java"
JAR="/fuseki/$(ls /fuseki | grep -m1 '\.jar$')"

# counts the dataset at a TDB2 location unless its files are as its last count left them. The stamp of the last count is
# beside a DB2 folder, in the dataset's own (fuseki/<dataset>/class-stats.stamp), and inside a location of another name
count() {
    loc="${1%/}"
    case "$loc" in
        */DB2) stamp="${loc%/DB2}/class-stats.stamp"; name="${loc%/DB2}" ;;
        *) stamp="$loc/class-stats.stamp"; name="$loc" ;;
    esac
    name="${name#$DB/}"

    [ -d "$loc" ] || { echo "class-stats: $name is not a folder" >&2; return 1; }

    # lock files excepted: every open of the dataset, fuseki's and a read-only one alike, rewrites Data-*/tdb.lock
    if [ -f "$stamp" ] && [ -z "$(find "$loc" -path "$loc/Data-*" -type f ! -name tdb.lock -newer "$stamp" | head -n 1)" ]; then
        echo "class-stats: $name unchanged since its last count" >&2
        return 0
    fi

    # a stopped fuseki leaves its PID-1 lock behind, which this container's PID 1 would appear to own (see make load)
    rm -f "$loc/tdb.lock"
    started=$(date +%s)
    if "$JAVA" $JAVA_OPTIONS -cp "$JAR" tdb2.tdbupdate --loc="$loc" --update=/class-stats.ru; then
        touch "$stamp"
        echo "class-stats: $name counted in $(( $(date +%s) - started )) s" >&2
        status=0
    else
        echo "class-stats: $name count failed after $(( $(date +%s) - started )) s, previous count kept" >&2
        status=1
    fi
    rm -f "$loc/tdb.lock"
    return $status
}

# the given datasets
if [ $# -gt 0 ]; then
    failed=0
    for dataset in "$@"; do
        count "${dataset%/}/DB2" || failed=1
    done
    exit $failed
fi

# a running fuseki holds the datasets; its stale tdb.lock is removed in count, which is only safe with it stopped
if nc -z -w 2 fuseki 3030 2>/dev/null; then
    echo "class-stats: fuseki is running, nothing counted" >&2
    exit 0
fi

# the datasets config.ttl declares: a folder beside them that fuseki does not serve - a previous store kept for a
# rollback, one being built - is not counted. Without the configuration, every folder that holds a DB2
declared=""
if [ -f "$CONFIG" ]; then
    echo 'PREFIX tdb2: <http://jena.apache.org/2016/tdb#> SELECT DISTINCT ?location { ?dataset tdb2:location ?location }' > /tmp/locations.rq
    declared=$("$JAVA" -cp "$JAR" arq.arq --data="$CONFIG" --query=/tmp/locations.rq --results=tsv 2>/dev/null | sed -n 's/^"\(.*\)"$/\1/p')
    [ -n "$declared" ] || echo "class-stats: no dataset locations read from $CONFIG, counting every dataset under $DB" >&2
fi

if [ -n "$declared" ]; then
    echo "$declared" | while IFS= read -r loc; do
        [ -d "$loc" ] && count "$loc"
    done
else
    for loc in "$DB"/*/DB2; do
        [ -d "$loc" ] && count "$loc"
    done
fi

# the datasets the admin API created under the run area
for loc in "$DB"/run/databases/*/DB2; do
    [ -d "$loc" ] && count "$loc"
done

exit 0
