#!/bin/sh
# Recounts the instances per class of TDB2 datasets with class-stats.rq, straight on their files - no query timeout,
# and nothing written into the store. A dataset's count is a file beside its DB2 folder (fuseki/<dataset>/class-stats.ttl),
# so it travels with the store when the folder is moved. A dataset whose files have not changed since its last count is
# skipped, so a restart without writes costs nothing.
#
#   class-stats.sh                  as the class-stats service, before fuseki starts (docker-compose.yml): every dataset
#                                   fuseki serves - those config.ttl declares and those the admin API created under the
#                                   run area - and each one's count is then copied to the statistics folder the platform
#                                   reads and keeps current ($STATISTICS/<dataset name>.ttl). With fuseki down no write
#                                   goes through the platform, so the count is the truth and replaces what was there.
#                                   Never fails: a count that does not finish leaves the previous one, and fuseki starts
#                                   either way.
#   class-stats.sh <dataset dir>…   the given datasets only (the folder holding DB2), wherever they are: for a store built
#                                   beside the live one - a bulk load into a new folder that is then swapped in - so that
#                                   it arrives counted and the service has nothing to count while fuseki is down. Fails
#                                   when a count does. The caller answers for no process having the dataset open.

DB=/fuseki/databases
CONFIG=/fuseki/config.ttl
STATISTICS=/statistics
STATISTICS_GRAPH="urn:linkeddatahub:statistics"
JAVA="$JAVA_HOME/bin/java"
JAR="/fuseki/$(ls /fuseki | grep -m1 '\.jar$')"

# the folder a location's count and stamp are kept in: beside a DB2 folder, in the dataset's own, and inside a location
# of another name
home() {
    case "$1" in
        */DB2) echo "${1%/DB2}" ;;
        *) echo "$1" ;;
    esac
}

# counts the dataset at a TDB2 location into class-stats.ttl unless its files are as its last count left them
# (class-stats.stamp)
count() {
    loc="${1%/}"
    dir="$(home "$loc")"
    stamp="$dir/class-stats.stamp"; counts="$dir/class-stats.ttl"
    name="${dir#$DB/}"

    [ -d "$loc" ] || { echo "class-stats: $name is not a folder" >&2; return 1; }

    # lock files excepted: every open of the dataset, fuseki's and a read-only one alike, rewrites Data-*/tdb.lock
    if [ -f "$stamp" ] && [ -f "$counts" ] && [ -z "$(find "$loc" -path "$loc/Data-*" -type f ! -name tdb.lock -newer "$stamp" | head -n 1)" ]; then
        echo "class-stats: $name unchanged since its last count" >&2
        return 0
    fi

    # a stopped fuseki leaves its PID-1 lock behind, which this container's PID 1 would appear to own (see make load)
    rm -f "$loc/tdb.lock"
    started=$(date +%s)

    # a store counted before the counts moved to a file (LinkedDataHub <= 6.7.1) holds them in a graph of its own,
    # which nothing reads any more and the count below would take for data: it goes, once, with the first count here
    if [ ! -f "$counts" ]; then
        echo "DROP SILENT GRAPH <$STATISTICS_GRAPH>" > /tmp/drop-statistics.ru
        "$JAVA" $JAVA_OPTIONS -cp "$JAR" tdb2.tdbupdate --loc="$loc" --update=/tmp/drop-statistics.ru ||
            echo "class-stats: $name: the statistics graph of an earlier version was not removed" >&2
        rm -f "$loc/tdb.lock"
    fi

    if "$JAVA" $JAVA_OPTIONS -cp "$JAR" tdb2.tdbquery --loc="$loc" --query=/class-stats.rq --results=ttl > "$counts.tmp" && mv "$counts.tmp" "$counts"; then
        touch "$stamp"
        echo "class-stats: $name counted in $(( $(date +%s) - started )) s" >&2
        status=0
    else
        rm -f "$counts.tmp"
        echo "class-stats: $name count failed after $(( $(date +%s) - started )) s, previous count kept" >&2
        status=1
    fi
    rm -f "$loc/tdb.lock"
    return $status
}

# copies a location's count to the statistics folder under the dataset's name, where the platform reads it. The platform
# runs as another user in another container and replaces the file as documents are written, hence the modes
publish() {
    counts="$(home "${1%/}")/class-stats.ttl"
    [ -f "$counts" ] || return 0
    [ -d "$STATISTICS" ] || { echo "class-stats: no statistics folder at $STATISTICS, $2 not published" >&2; return 0; }

    chmod a+rwx "$STATISTICS"
    cp "$counts" "$STATISTICS/$2.ttl.tmp" && chmod a+rw "$STATISTICS/$2.ttl.tmp" && mv "$STATISTICS/$2.ttl.tmp" "$STATISTICS/$2.ttl" ||
        echo "class-stats: $2 not published to $STATISTICS" >&2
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

# the datasets config.ttl declares, each with the name fuseki serves it under: a folder beside them that fuseki does not
# serve - a previous store kept for a rollback, one being built - is not counted. The dataset of a service is its TDB2
# dataset, or the one a text dataset indexes. Without the configuration, every folder that holds a DB2, under its
# folder's name
declared=""
if [ -f "$CONFIG" ]; then
    cat > /tmp/locations.rq <<'RQ'
PREFIX fuseki: <http://jena.apache.org/fuseki#>
PREFIX tdb2:   <http://jena.apache.org/2016/tdb#>
PREFIX text:   <http://jena.apache.org/text#>
SELECT DISTINCT ?name ?location { ?service fuseki:name ?name ; fuseki:dataset/(text:dataset)?/tdb2:location ?location }
RQ
    declared=$("$JAVA" -cp "$JAR" arq.arq --data="$CONFIG" --query=/tmp/locations.rq --results=tsv 2>/dev/null | sed -n 's/^"\(.*\)"\t"\(.*\)"$/\1\t\2/p')
    [ -n "$declared" ] || echo "class-stats: no dataset locations read from $CONFIG, counting every dataset under $DB" >&2
fi

if [ -n "$declared" ]; then
    echo "$declared" | while IFS="$(printf '\t')" read -r served location; do
        [ -d "$location" ] && { count "$location"; publish "$location" "${served#/}"; }
    done
else
    for loc in "$DB"/*/DB2; do
        [ -d "$loc" ] && { count "$loc"; publish "$loc" "$(basename "${loc%/DB2}")"; }
    done
fi

# the datasets the admin API created under the run area, each in the folder of its name
for loc in "$DB"/run/databases/*/DB2; do
    [ -d "$loc" ] && { count "$loc"; publish "$loc" "$(basename "${loc%/DB2}")"; }
done

exit 0
