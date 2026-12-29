#!/usr/bin/env bash
set -e

# a JVM past an OutOfMemoryError keeps running broken: one that killed Tomcat's acceptor and poller threads left the
# platform up but answering nothing. Exiting instead lets the container's restart policy bring it back. Set here
# rather than in the image's CATALINA_OPTS, which a compose override replaces
export CATALINA_OPTS="$CATALINA_OPTS -XX:+ExitOnOutOfMemoryError"

# set timezone

if [ -n "$TZ" ]; then
    export CATALINA_OPTS="$CATALINA_OPTS -Duser.timezone=$TZ"
fi

# ln -snf /usr/share/zoneinfo/$TZ /etc/localtime
# echo $TZ > /etc/timezone

# change server configuration

if [ -n "$HTTP" ]; then
    HTTP_PARAM="--stringparam Connector.http $HTTP "
fi

if [ -n "$HTTP_SCHEME" ]; then
    HTTP_SCHEME_PARAM="--stringparam Connector.scheme.http $HTTP_SCHEME "
fi

if [ -n "$HTTP_PORT" ]; then
    HTTP_PORT_PARAM="--stringparam Connector.port.http $HTTP_PORT "
fi

if [ -n "$HTTP_PROXY_NAME" ]; then
    lc_proxy_name=$(echo "$HTTP_PROXY_NAME" | tr '[:upper:]' '[:lower:]') # make sure it's lower-case
    HTTP_PROXY_NAME_PARAM="--stringparam Connector.proxyName.http $lc_proxy_name "
fi

if [ -n "$HTTP_PROXY_PORT" ]; then
    HTTP_PROXY_PORT_PARAM="--stringparam Connector.proxyPort.http $HTTP_PROXY_PORT "
fi

if [ -n "$HTTP_REDIRECT_PORT" ]; then
    HTTP_REDIRECT_PORT_PARAM="--stringparam Connector.redirectPort.http $HTTP_REDIRECT_PORT "
fi

if [ -n "$HTTP_CONNECTION_TIMEOUT" ]; then
    HTTP_CONNECTION_TIMEOUT_PARAM="--stringparam Connector.connectionTimeout.http $HTTP_CONNECTION_TIMEOUT "
fi

if [ -n "$HTTP_COMPRESSION" ]; then
    HTTP_COMPRESSION_PARAM="--stringparam Connector.compression.http $HTTP_COMPRESSION "
fi

if [ -n "$HTTPS" ]; then
    HTTPS_PARAM="--stringparam Connector.https $HTTPS "
fi

# RemoteIpValve configuration takes precedence over Connector proxy settings

if [ -n "$REMOTE_IP_VALVE" ]; then
    REMOTE_IP_VALVE_PARAM="--stringparam RemoteIpValve $REMOTE_IP_VALVE "
fi

if [ -n "$REMOTE_IP_VALVE_PROTOCOL_HEADER" ]; then
    REMOTE_IP_VALVE_PROTOCOL_HEADER_PARAM="--stringparam RemoteIpValve.protocolHeader $REMOTE_IP_VALVE_PROTOCOL_HEADER "
fi

if [ -n "$REMOTE_IP_VALVE_PORT_HEADER" ]; then
    REMOTE_IP_VALVE_PORT_HEADER_PARAM="--stringparam RemoteIpValve.portHeader $REMOTE_IP_VALVE_PORT_HEADER "
fi

if [ -n "$REMOTE_IP_VALVE_REMOTE_IP_HEADER" ]; then
    REMOTE_IP_VALVE_REMOTE_IP_HEADER_PARAM="--stringparam RemoteIpValve.remoteIpHeader $REMOTE_IP_VALVE_REMOTE_IP_HEADER "
fi

if [ -n "$REMOTE_IP_VALVE_HOST_HEADER" ]; then
    REMOTE_IP_VALVE_HOST_HEADER_PARAM="--stringparam RemoteIpValve.hostHeader $REMOTE_IP_VALVE_HOST_HEADER "
fi

transform="xsltproc \
  --output conf/server.xml \
  $HTTP_PARAM \
  $HTTP_SCHEME_PARAM \
  $HTTP_PORT_PARAM \
  $HTTP_PROXY_NAME_PARAM \
  $HTTP_PROXY_PORT_PARAM \
  $HTTP_REDIRECT_PORT_PARAM \
  $HTTP_CONNECTION_TIMEOUT_PARAM \
  $HTTP_COMPRESSION_PARAM \
  $HTTPS_PARAM \
  $REMOTE_IP_VALVE_PARAM \
  $REMOTE_IP_VALVE_PROTOCOL_HEADER_PARAM \
  $REMOTE_IP_VALVE_PORT_HEADER_PARAM \
  $REMOTE_IP_VALVE_REMOTE_IP_HEADER_PARAM \
  $REMOTE_IP_VALVE_HOST_HEADER_PARAM \
  conf/letsencrypt-tomcat.xsl \
  conf/server.xml"

eval "$transform"

# every connector refuses suspicious URIs (path parameters on dot segments and the like) with 400, always.
# The proxied HTTP connector's thread count: letsencrypt-tomcat.xsl sizes only the HTTPS connector, so
# this one keeps Tomcat's default of 200 unless set. Beyond capacity, the count bounds how many renders
# can wait on each other, since every server-side render calls back into this connector through the
# proxy; tests/load runs with a small value to reproduce that.
if [ -n "$HTTP_MAX_THREADS" ]; then
    HTTP_MAX_THREADS_PARAM="--stringparam Connector.maxThreads.http $HTTP_MAX_THREADS"
fi

xsltproc --output conf/server.xml $HTTP_MAX_THREADS_PARAM /var/linkeddatahub/xsl/server.xsl conf/server.xml

### PLATFORM ###

# check mandatory environmental variables (which are used in conf/ROOT.xml)

if [ -z "$TIMEOUT" ]; then
    echo '$TIMEOUT not set'
    exit 1
fi

if [ -z "$PROTOCOL" ]; then
    echo '$PROTOCOL not set'
    exit 1
fi

if [ -z "$HTTP_PROXY_PORT" ]; then
    echo '$HTTP_PROXY_PORT not set'
    exit 1
fi

if [ -z "$HTTPS_PROXY_PORT" ]; then
    echo '$HTTPS_PROXY_PORT not set'
    exit 1
fi

if [ -z "$HOST" ]; then
    echo '$HOST not set'
    exit 1
fi

if [ -z "$OWNER_MBOX" ]; then
    echo '$OWNER_MBOX not set'
    exit 1
fi

if [ -z "$OWNER_GIVEN_NAME" ]; then
    echo '$OWNER_GIVEN_NAME not set'
    exit 1
fi

if [ -z "$OWNER_FAMILY_NAME" ]; then
    echo '$OWNER_FAMILY_NAME not set'
    exit 1
fi

if [ -z "$OWNER_PUBLIC_KEY" ]; then
    echo '$OWNER_PUBLIC_KEY not set'
    exit 1
fi

if [ -z "$CLIENT_KEYSTORE" ]; then
    echo '$CLIENT_KEYSTORE not set'
    exit 1
fi

if [ -z "$CLIENT_KEYSTORE_MOUNT" ]; then
    echo '$CLIENT_KEYSTORE_MOUNT not set'
    exit 1
fi

if [ -z "$SECRETARY_CERT_ALIAS" ]; then
    echo '$SECRETARY_CERT_ALIAS not set'
    exit 1
fi

if [ -z "$SECRETARY_COMMON_NAME" ]; then
    echo '$SECRETARY_COMMON_NAME not set'
    exit 1
fi

if [ -z "$CLIENT_TRUSTSTORE" ]; then
    echo '$CLIENT_TRUSTSTORE not set'
    exit 1
fi

if [ -z "$UPLOAD_ROOT" ]; then
    echo '$UPLOAD_ROOT not set'
    exit 1
fi

if [ -z "$SIGN_UP_CERT_VALIDITY" ]; then
    echo '$SIGN_UP_CERT_VALIDITY not set'
    exit 1
fi

if [ -z "$CONTEXT_DATASET_URL" ]; then
    echo '$CONTEXT_DATASET_URL not set'
    exit 1
fi

if [ -z "$SERVICES_DATASET_URL" ]; then
    echo '$SERVICES_DATASET_URL not set'
    exit 1
fi

if [ -z "$END_USER_DATASET_URL" ]; then
    echo '$END_USER_DATASET_URL not set'
    exit 1
fi

if [ -z "$ADMIN_DATASET_URL" ]; then
    echo '$ADMIN_DATASET_URL not set'
    exit 1
fi

if [ -z "$MAIL_SMTP_HOST" ]; then
    echo '$MAIL_SMTP_HOST not set'
    exit 1
fi

if [ -z "$MAIL_SMTP_PORT" ]; then
    echo '$MAIL_SMTP_PORT not set'
    exit 1
fi

if [ -z "$MAIL_USER" ]; then
    echo '$MAIL_USER not set'
    exit 1
fi

# construct origins (ignore default HTTP and HTTPS ports) and the base URIs that derive from them

if [ "$PROTOCOL" = "https" ]; then
    if [ "$HTTPS_PROXY_PORT" = 443 ]; then
        export ORIGIN="${PROTOCOL}://${HOST}"
        export ADMIN_ORIGIN="${PROTOCOL}://admin.${HOST}"
    else
        export ORIGIN="${PROTOCOL}://${HOST}:${HTTPS_PROXY_PORT}"
        export ADMIN_ORIGIN="${PROTOCOL}://admin.${HOST}:${HTTPS_PROXY_PORT}"
    fi
else
    if [ "$HTTP_PROXY_PORT" = 80 ]; then
        export ORIGIN="${PROTOCOL}://${HOST}"
        export ADMIN_ORIGIN="${PROTOCOL}://admin.${HOST}"
    else
        export ORIGIN="${PROTOCOL}://${HOST}:${HTTP_PROXY_PORT}"
        export ADMIN_ORIGIN="${PROTOCOL}://admin.${HOST}:${HTTP_PROXY_PORT}"
    fi
fi

ORIGIN=$(echo "$ORIGIN" | tr '[:upper:]' '[:lower:]') # make sure it's lower-case
ADMIN_ORIGIN=$(echo "$ADMIN_ORIGIN" | tr '[:upper:]' '[:lower:]') # make sure it's lower-case

# a dataspace serves its documents from the root of its origin, so its base URI is the origin's root

export BASE_URI="${ORIGIN}/"
export ADMIN_BASE_URI="${ADMIN_ORIGIN}/"

printf "\n### Base URI: %s\n" "$BASE_URI"
printf "\n### Admin Base URI: %s\n" "$ADMIN_BASE_URI"
printf "\n### Origin: %s\n" "$ORIGIN"
printf "\n### Admin Origin: %s\n" "$ADMIN_ORIGIN"

# functions that wait for other services to start

wait_for_host()
{
    local host="$1"
    local counter="$2"
    i=1

    while [ "$i" -le "$counter" ] && ! ping -c1 "$host" >/dev/null 2>&1
    do
        sleep 1 ;
        i=$(( i+1 ))
    done

    if ! ping -c1 "$host" >/dev/null 2>&1 ; then
        printf "\n### Host %s not responding after ${counter} retries, exiting..." "$host"
        exit 1
    else
        printf "\n### Host %s responded\n" "$host"
    fi
}

wait_for_url()
{
    local url="$1"
    local auth_user="$2"
    local auth_pwd="$3"
    local counter="$4"
    local accept="$5"
    local auth_token="$6"
    i=1

    if [ -n "$auth_token" ]; then
        while [ "$i" -le "$counter" ] && ! curl -s -f -X OPTIONS "$url" -H "Authorization: Bearer $auth_token" -H "Accept: ${accept}" >/dev/null 2>&1
        do
            sleep 1 ;
            i=$(( i+1 ))
        done

        if ! curl -s -f -X OPTIONS "$url" -H "Authorization: Bearer $auth_token" -H "Accept: ${accept}" >/dev/null 2>&1 ; then
            printf "\n### URL %s not responding after %s retries, exiting...\n" "$url" "$counter"
            exit 1
        else
            printf "\n### URL %s responded\n" "$url"
        fi
    elif [ -n "$auth_user" ] && [ -n "$auth_pwd" ]; then
        while [ "$i" -le "$counter" ] && ! curl -s -f -X OPTIONS "$url" --user "$auth_user":"$auth_pwd" -H "Accept: ${accept}" >/dev/null 2>&1
        do
            sleep 1 ;
            i=$(( i+1 ))
        done

        if ! curl -s -f -X OPTIONS "$url" --user "$auth_user":"$auth_pwd" -H "Accept: ${accept}" >/dev/null 2>&1 ; then
            printf "\n### URL %s not responding after %s retries, exiting...\n" "$url" "$counter"
            exit 1
        else
            printf "\n### URL %s responded\n" "$url"
        fi
    else
        while [ "$i" -le "$counter" ] && ! curl -s -f -X OPTIONS "$url" -H "Accept: ${accept}"
        do
            sleep 1 ;
            i=$(( i+1 ))
        done

        if ! curl -s -f -X OPTIONS "$url" -H "Accept: ${accept}" >/dev/null 2>&1 ; then
            printf "\n### URL %s not responding after %s retries, exiting...\n" "$url" "$counter"
            exit 1
        else
            printf "\n### URL %s responded\n" "$url"
        fi
    fi
}

# Adds install metadata to every document that does not already carry it, so fixtures look like documents
# created through put(). One request rather than a query per document: the check lives in the WHERE clause.
# The dataset load appends rather than replaces, so without the check a document would collect one
# dct:created per container recreate. Creator and owner are guarded by the same condition rather than
# inserted unconditionally: $OWNER_URI is whoever the install owner is now, and re-asserting it would
# both accumulate a value each time that WebID changes (regenerated certs) and override ownership that
# has legitimately moved to another agent. Documents that have dct:created always have the other two.
insert_document_metadata()
{
    local endpoint_url="$1"
    local auth_user="$2"
    local auth_pwd="$3"
    local auth_token="$4"
    local owner_uri="$5"
    local graphs="${6:-}" # optional: the graphs to consider, as SPARQL IRIs separated by spaces; every graph by default
    local values=""
    [ -n "$graphs" ] && values="VALUES ?g { $graphs }"

    local now
    now=$(date -u +"%Y-%m-%dT%H:%M:%S.000Z")

    # in the LDH data model every named graph IS a document, so every graph is a candidate
    local update="PREFIX dct: <http://purl.org/dc/terms/>
PREFIX acl: <http://www.w3.org/ns/auth/acl#>
PREFIX xsd: <http://www.w3.org/2001/XMLSchema#>

INSERT
{
    GRAPH ?g
    {
        ?g dct:created \"${now}\"^^xsd:dateTime ;
            dct:creator <${owner_uri}> ;
            acl:owner <${owner_uri}> .
    }
}
WHERE
{
    ${values}
    { SELECT DISTINCT ?g WHERE { GRAPH ?g { ?s ?p ?o } } }
    FILTER NOT EXISTS { GRAPH ?g { ?g dct:created ?created } }
}"

    printf "\n### Adding dct:created=%s, dct:creator=acl:owner=<%s> to documents that lack it\n" "$now" "$owner_uri"

    if [ -n "$auth_token" ]; then
        curl -k -s -f -X POST "$endpoint_url" -H "Authorization: Bearer $auth_token" -H "Content-Type: application/sparql-update" --data-binary "$update" > /dev/null
    elif [ -n "$auth_user" ] && [ -n "$auth_pwd" ]; then
        curl -k -s -f -X POST "$endpoint_url" --user "$auth_user":"$auth_pwd" -H "Content-Type: application/sparql-update" --data-binary "$update" > /dev/null
    else
        curl -k -s -f -X POST "$endpoint_url" -H "Content-Type: application/sparql-update" --data-binary "$update" > /dev/null
    fi
}

# counts the store's instances per class (class-stats.rq) into its statistics file, which /.well-known/void serves and
# the platform keeps current as documents are written. Run after seeding, which loads straight into the store and past
# the platform; the seed is small, so the endpoint answers well within any timeout. The file is named after the last
# segment of the endpoint's path, as ClassStatistics.key names it: for a Fuseki dataset its name, the one the
# class-stats service publishes its counts under. Nothing is written into the store

count_classes()
{
    local endpoint_url="$1"
    local auth_user="$2"
    local auth_pwd="$3"
    local auth_token="$4"
    local key counts

    [ -n "$STATISTICS_ROOT" ] || return 0

    key="${endpoint_url%%\?*}"
    key="${key#*://}"
    case "$key" in */*) key="${key#*/}" ;; *) key="" ;; esac
    while [ "${key%/}" != "$key" ]; do key="${key%/}"; done
    key="${key##*/}"
    case "$key" in
        ""|.*|*[!A-Za-z0-9._-]*) printf "\n### Not counting the instances per class: <%s> names no statistics file\n" "$endpoint_url"; return 0 ;;
    esac
    counts="$STATISTICS_ROOT/$key.ttl"

    printf "\n### Counting the instances per class into %s\n" "$counts"

    if [ -n "$auth_token" ]; then
        curl -k -s -f -G "$endpoint_url" -H "Authorization: Bearer $auth_token" -H "Accept: text/turtle" --data-urlencode query@class-stats.rq -o "$counts.tmp"
    elif [ -n "$auth_user" ] && [ -n "$auth_pwd" ]; then
        curl -k -s -f -G "$endpoint_url" --user "$auth_user":"$auth_pwd" -H "Accept: text/turtle" --data-urlencode query@class-stats.rq -o "$counts.tmp"
    else
        curl -k -s -f -G "$endpoint_url" -H "Accept: text/turtle" --data-urlencode query@class-stats.rq -o "$counts.tmp"
    fi && mv "$counts.tmp" "$counts" || { rm -f "$counts.tmp"; printf "### The instances per class were not counted\n"; }
}

# function to append quad data to an RDF graph store

append_quads()
{
    local quad_store_url="$1"
    local auth_user="$2"
    local auth_pwd="$3"
    local filename="$4"
    local content_type="$5"
    local auth_token="$6"

    if [ -n "$auth_token" ]; then
        curl \
            -f \
            "$quad_store_url" \
            -H "Authorization: Bearer $auth_token" \
            -H "Content-Type: ${content_type}" \
            --data-binary @"$filename"
    elif [ -n "$auth_user" ] && [ -n "$auth_pwd" ]; then
        curl \
            -f \
            --basic \
            --user "$auth_user":"$auth_pwd" \
            "$quad_store_url" \
            -H "Content-Type: ${content_type}" \
            --data-binary @"$filename"
    else
        curl \
            -f \
            "$quad_store_url" \
            -H "Content-Type: ${content_type}" \
            --data-binary @"$filename"
    fi
}

# sends each named graph of an N-Quads file to a graph store with the Graph Store Protocol, one request per graph: the
# method POST appends the graph's triples, PUT replaces the graph with them

gsp_send_graphs()
{
    local method="$1"
    shift
    local graph_store_url="$1"
    local auth_user="$2"
    local auth_pwd="$3"
    local filename="$4"
    # $5 is content_type (ignored; hardcoded to application/n-triples internally)
    local auth_token="$6"

    # Create temporary SPARQL query to extract distinct graph URIs
    local query_file
    query_file=$(mktemp)
    cat > "$query_file" << 'EOF'
SELECT DISTINCT ?g WHERE { GRAPH ?g { ?s ?p ?o }}
EOF

    # Execute SPARQL query to get graph URIs safely
    local graph_uris
    graph_uris=$(sparql --data="$filename" --query="$query_file" --results=CSV | tail -n +2 | cut -d, -f1)

    # Clean up query file
    rm -f "$query_file"

    # Iterate through each graph URI
    while IFS= read -r graph_uri; do
        if [ -n "$graph_uri" ]; then
            # Remove any trailing newlines/whitespace
            graph_uri=$(echo "$graph_uri" | tr -d '\n\r')
            # Create temporary file for this graph's content
            local temp_file
            temp_file=$(mktemp)

            # Create SPARQL query to extract triples for specific graph
            local extract_query
            extract_query=$(mktemp)
            cat > "$extract_query" << EOF
CONSTRUCT { ?s ?p ?o } WHERE { GRAPH <$graph_uri> { ?s ?p ?o } }
EOF

            # Extract triples for this specific graph as N-Triples
            sparql --data="$filename" --query="$extract_query" --results=NT > "$temp_file"

            # Send the graph's triples to the graph store using standard GSP
            if [ -n "$auth_token" ]; then
                curl \
                    -f \
                    -X "$method" \
                    --url-query "graph=$graph_uri" \
                    "$graph_store_url" \
                    -H "Authorization: Bearer $auth_token" \
                    -H "Content-Type: application/n-triples" \
                    --data-binary @"$temp_file"
            elif [ -n "$auth_user" ] && [ -n "$auth_pwd" ]; then
                curl \
                    -f \
                    --basic \
                    --user "$auth_user":"$auth_pwd" \
                    -X "$method" \
                    --url-query "graph=$graph_uri" \
                    "$graph_store_url" \
                    -H "Content-Type: application/n-triples" \
                    --data-binary @"$temp_file"
            else
                curl \
                    -f \
                    -X "$method" \
                    --url-query "graph=$graph_uri" \
                    "$graph_store_url" \
                    -H "Content-Type: application/n-triples" \
                    --data-binary @"$temp_file"
            fi

            # Clean up temporary files
            rm -f "$temp_file" "$extract_query"
        fi
    done <<< "$graph_uris"
}

gsp_append_quads()
{
    gsp_send_graphs POST "$@"
}

gsp_replace_graphs()
{
    gsp_send_graphs PUT "$@"
}

generate_cert()
{
    local alias="$1"
    local webid_uri="$2"
    local common_name="$3"
    local org_unit="${4:-}"
    local organization="${5:-}"
    local locality="${6:-}"
    local state_or_province="${7:-}"
    local country_name="${8:-}"
    local validity_days="${9}"
    local keystore_output="${10}"
    local keystore_password="${11}"
    local cert_output="${12}"
    local public_key_output="${13}"

    # Build the Distinguished Name (DN) string, only including components if they're non-empty
    dname="CN=${common_name}"
    [ -n "$organization" ] && dname="$dname,O=${organization}"
    [ -n "$org_unit" ] && dname="$dname,OU=${org_unit}"
    [ -n "$locality" ] && dname="$dname,L=${locality}"
    [ -n "$state_or_province" ] && dname="$dname,ST=${state_or_province}"
    [ -n "$country_name" ] && dname="$dname,C=${country_name}"

    mkdir -p "$(dirname "$keystore_output")"
 
    # Generate keystore using keytool with the specified alias
    keytool -genkeypair \
        -alias "$alias" \
        -keyalg RSA \
        -storetype PKCS12 \
        -keystore "$keystore_output" \
        -storepass "$keystore_password" \
        -keypass "$keystore_password" \
        -dname "$dname" \
        -ext "SAN=uri:${webid_uri}" \
        -validity "$validity_days"

    if [ -n "$cert_output" ]; then
        mkdir -p "$(dirname "$cert_output")"

        # Convert keystore to PEM certificate
        openssl pkcs12 -in "$keystore_output" \
            -passin pass:"$keystore_password" \
            -out "$cert_output" \
            -passout pass:"$keystore_password" \
            -clcerts
    fi

    if [ -n "$public_key_output" ]; then
        # Extract public key from the certificate
        openssl x509 -in "$cert_output" -pubkey -noout > "$public_key_output"
    fi
}

get_modulus()
{
    local key_pem="$1"
    modulus_string=$(openssl rsa -pubin -in "$key_pem" -modulus -noout)
    modulus="${modulus_string##*Modulus=}"  # cut the 'Modulus=' part
    echo "$modulus" | tr '[:upper:]' '[:lower:]'  # lowercase the modulus
}

OWNER_UUID=$(uuidgen | tr '[:upper:]' '[:lower:]') # lowercase
OWNER_URI="${OWNER_URI:-${ADMIN_BASE_URI}acl/agents/${OWNER_UUID}/#this}" # WebID URI. Can be external!
OWNER_COMMON_NAME="$OWNER_GIVEN_NAME $OWNER_FAMILY_NAME" # those are required

SECRETARY_UUID=$(uuidgen | tr '[:upper:]' '[:lower:]') # lowercase
SECRETARY_URI="${SECRETARY_URI:-${ADMIN_BASE_URI}acl/agents/${SECRETARY_UUID}/#this}" # WebID URI. Can be external!

OWNER_DATASET_PATH="/var/linkeddatahub/datasets/owner/${OWNER_CERT_ALIAS}.trig"

# generate owner's keystore, cert, and public key if the public key does not exist
# store owner's metadata in an RDF dataset
if [ ! -f "$OWNER_PUBLIC_KEY" ]; then
    printf "\n### Generating owner's certificates and public key since they're not provided\n"

    if [ ! -f "/run/secrets/owner_cert_password" ]; then
        echo "'owner_cert_password' secret is missing"
        exit 1
    fi

    OWNER_CERT_PASSWORD=$(cat /run/secrets/owner_cert_password)

    generate_cert "$OWNER_CERT_ALIAS" "$OWNER_URI" \
                  "$OWNER_GIVEN_NAME $OWNER_FAMILY_NAME" \
                  "$OWNER_ORG_UNIT" "$OWNER_ORGANIZATION" \
                  "$OWNER_LOCALITY" "$OWNER_STATE_OR_PROVINCE" "$OWNER_COUNTRY_NAME" \
                  "$CERT_VALIDITY" "$OWNER_KEYSTORE" "$OWNER_CERT_PASSWORD" \
                  "$OWNER_CERT" "$OWNER_PUBLIC_KEY"

    # write owner's metadata to a file

    mkdir -p "$(dirname "$OWNER_DATASET_PATH")"

    OWNER_DOC_URI="${ADMIN_BASE_URI}acl/agents/${OWNER_UUID}/"
    OWNER_KEY_UUID=$(uuidgen | tr '[:upper:]' '[:lower:]') # lowercase
    OWNER_KEY_DOC_URI="${ADMIN_BASE_URI}acl/public-keys/${OWNER_KEY_UUID}/"
    OWNER_KEY_URI="${OWNER_KEY_DOC_URI}#this"
    OWNER_PUBLIC_KEY_MODULUS=$(get_modulus "$OWNER_PUBLIC_KEY")

    printf "\n### Root owner WebID public key modulus: %s\n" "$OWNER_PUBLIC_KEY_MODULUS"

    export OWNER_COMMON_NAME OWNER_URI OWNER_DOC_URI OWNER_KEY_DOC_URI OWNER_KEY_URI OWNER_PUBLIC_KEY_MODULUS SECRETARY_URI
    envsubst < root-owner.trig.template > "$OWNER_DATASET_PATH"
fi

SECRETARY_DATASET_PATH="/var/linkeddatahub/datasets/secretary/${SECRETARY_CERT_ALIAS}.trig"

# generate secretary's keystore,  cert, and public key if the public key does not exist
# store secretary's metadata in an RDF dataset
if [ ! -f "$SECRETARY_PUBLIC_KEY" ]; then
    printf "\n### Generating secretary's certificates and public key since they're not provided\n"

    if [ ! -f "/run/secrets/secretary_cert_password" ]; then
        echo "'secretary_cert_password' secret is missing"
        exit 1
    fi

    SECRETARY_CERT_PASSWORD=$(cat /run/secrets/secretary_cert_password)

    generate_cert "$SECRETARY_CERT_ALIAS" "$SECRETARY_URI" \
                  "$SECRETARY_COMMON_NAME" \
                  "" "" \
                  "" "" "" \
                  "$CERT_VALIDITY" "$SECRETARY_KEYSTORE" "$SECRETARY_CERT_PASSWORD" \
                  "$SECRETARY_CERT" "$SECRETARY_PUBLIC_KEY"

    # write secretary's metadata to a file

    mkdir -p "$(dirname "$SECRETARY_DATASET_PATH")"

    SECRETARY_DOC_URI="${ADMIN_BASE_URI}acl/agents/${SECRETARY_UUID}/"
    SECRETARY_KEY_UUID=$(uuidgen | tr '[:upper:]' '[:lower:]') # lowercase
    SECRETARY_KEY_DOC_URI="${ADMIN_BASE_URI}acl/public-keys/${SECRETARY_KEY_UUID}/"
    SECRETARY_KEY_URI="${SECRETARY_KEY_DOC_URI}#this"
    SECRETARY_PUBLIC_KEY_MODULUS=$(get_modulus "$SECRETARY_PUBLIC_KEY")

    printf "\n### Secretary WebID public key modulus: %s\n" "$SECRETARY_PUBLIC_KEY_MODULUS"

    export SECRETARY_URI SECRETARY_DOC_URI SECRETARY_KEY_DOC_URI SECRETARY_KEY_URI SECRETARY_PUBLIC_KEY_MODULUS
    envsubst < root-secretary.trig.template > "$SECRETARY_DATASET_PATH"
fi

mkdir -p /var/linkeddatahub/based-datasets

# If certs already exist, extract metadata from existing .trig files using SPARQL and create .nq files
printf "\n### Reading owner metadata from existing file: %s\n" /var/linkeddatahub/based-datasets/root-owner.nq

trig --base="$ADMIN_BASE_URI" --output=nq "$OWNER_DATASET_PATH" > /var/linkeddatahub/based-datasets/root-owner.nq

owner_metadata=$(sparql --data=/var/linkeddatahub/based-datasets/root-owner.nq --query=select-agent-metadata.rq --results=XML)

OWNER_URI=$(echo "$owner_metadata" | xmlstarlet sel -N srx="http://www.w3.org/2005/sparql-results#" -T -t -v "/srx:sparql/srx:results/srx:result/srx:binding[@name='agent']/srx:uri")
OWNER_DOC_URI=$(echo "$owner_metadata" | xmlstarlet sel -N srx="http://www.w3.org/2005/sparql-results#" -T -t -v "/srx:sparql/srx:results/srx:result/srx:binding[@name='doc']/srx:uri")
OWNER_KEY_URI=$(echo "$owner_metadata" | xmlstarlet sel -N srx="http://www.w3.org/2005/sparql-results#" -T -t -v "/srx:sparql/srx:results/srx:result/srx:binding[@name='key']/srx:uri")
OWNER_KEY_DOC_URI=$(echo "$OWNER_KEY_URI" | sed 's|#this$||')
OWNER_KEY_URI="${OWNER_KEY_DOC_URI}#this"

printf "\n### Reading secretary metadata from existing file: %s\n" /var/linkeddatahub/based-datasets/root-secretary.nq

trig --base="$ADMIN_BASE_URI" --output=nq "$SECRETARY_DATASET_PATH" > /var/linkeddatahub/based-datasets/root-secretary.nq

secretary_metadata=$(sparql --data=/var/linkeddatahub/based-datasets/root-secretary.nq --query=select-agent-metadata.rq --results=XML)

SECRETARY_URI=$(echo "$secretary_metadata" | xmlstarlet sel -N srx="http://www.w3.org/2005/sparql-results#" -T -t -v "/srx:sparql/srx:results/srx:result/srx:binding[@name='agent']/srx:uri")
SECRETARY_DOC_URI=$(echo "$secretary_metadata" | xmlstarlet sel -N srx="http://www.w3.org/2005/sparql-results#" -T -t -v "/srx:sparql/srx:results/srx:result/srx:binding[@name='doc']/srx:uri")
SECRETARY_KEY_URI=$(echo "$secretary_metadata" | xmlstarlet sel -N srx="http://www.w3.org/2005/sparql-results#" -T -t -v "/srx:sparql/srx:results/srx:result/srx:binding[@name='key']/srx:uri")
SECRETARY_KEY_DOC_URI=$(echo "$SECRETARY_KEY_URI" | sed 's|#this$||')
SECRETARY_KEY_URI="${SECRETARY_KEY_DOC_URI}#this"

printf "\n### Owner's WebID URI: %s\n" "$OWNER_URI"
printf "\n### Secretary's WebID URI: %s\n" "$SECRETARY_URI"

# Note: LOAD_DATASETS check is now done per-app inside the loop

# base the $CONTEXT_DATASET

webapp_context_dataset="/WEB-INF/classes/com/atomgraph/linkeddatahub/system.nq"
based_context_dataset="${PWD}/webapps/ROOT${webapp_context_dataset}"

case "$CONTEXT_DATASET_URL" in
    "file://"*)
        CONTEXT_DATASET=$(echo "$CONTEXT_DATASET_URL" | cut -c 8-) # strip leading file://

        printf "\n### Reading context dataset from a local file: %s\n" "$CONTEXT_DATASET" ;;
    *)
        CONTEXT_DATASET=$(mktemp)

        printf "\n### Downloading context dataset from a URL: %s\n" "$CONTEXT_DATASET_URL"

        curl "$CONTEXT_DATASET_URL" > "$CONTEXT_DATASET" ;;
esac

case "$SERVICES_DATASET_URL" in
    "file://"*)
        SERVICES_DATASET=$(echo "$SERVICES_DATASET_URL" | cut -c 8-) # strip leading file://

        printf "\n### Reading services dataset from a local file: %s\n" "$SERVICES_DATASET" ;;
    *)
        SERVICES_DATASET=$(mktemp)

        printf "\n### Downloading services dataset from a URL: %s\n" "$SERVICES_DATASET_URL"

        curl "$SERVICES_DATASET_URL" > "$SERVICES_DATASET" ;;
esac

CREDENTIALS_DATASET=/run/secrets/credentials

if [ -f "$CREDENTIALS_DATASET" ]; then
    printf "\n### Loading credentials dataset from: %s\n" "$CREDENTIALS_DATASET"
    # the secret mounts without a .trig extension, which riot needs to pick the parser - parse a suffixed copy
    CREDENTIALS_DATASET_TRIG="$(mktemp).trig"
    cat "$CREDENTIALS_DATASET" > "$CREDENTIALS_DATASET_TRIG"
    trig --base="$BASE_URI" "$CONTEXT_DATASET" "$SERVICES_DATASET" "$CREDENTIALS_DATASET_TRIG" > "$based_context_dataset"
else
    trig --base="$BASE_URI" "$CONTEXT_DATASET" "$SERVICES_DATASET" > "$based_context_dataset"
fi

sparql --data="$based_context_dataset" --query="select-root-services.rq" --results=XML > root_service_metadata.xml

# extract app metadata from the system dataset using SPARQL and XPath queries

readarray apps < <(xmlstarlet sel -B \
    -N srx="http://www.w3.org/2005/sparql-results#" \
    -T -t -m "/srx:sparql/srx:results/srx:result" \
    -o "\"" \
    -v "srx:binding[@name = 'app']" \
    -o "\" \"" \
    -v "srx:binding[@name = 'type']" \
    -o "\" \"" \
    -v "srx:binding[@name = 'origin']" \
    -o "\" \"" \
    -v "srx:binding[@name = 'quadStore']" \
    -o "\" \"" \
    -v "srx:binding[@name = 'graphStore']" \
    -o "\" \"" \
    -v "srx:binding[@name = 'endpoint']" \
    -o "\" \"" \
    -v "srx:binding[@name = 'authUser']" \
    -o "\" \"" \
    -v "srx:binding[@name = 'authPwd']" \
    -o "\" \"" \
    -v "srx:binding[@name = 'authToken']" \
    -o "\" \"" \
    -v "srx:binding[@name = 'maker']" \
    -o "\"" \
    -n \
    root_service_metadata.xml)

for app in "${apps[@]}"; do
    app_array=(${app})
    app_uri="${app_array[0]//\"/}"
    app_type="${app_array[1]//\"/}"
    app_origin="${app_array[2]//\"/}"
    app_quad_store_url="${app_array[3]//\"/}"
    app_graph_store_url="${app_array[4]//\"/}"
    app_endpoint_url="${app_array[5]//\"/}"
    app_service_auth_user="${app_array[6]//\"/}"
    app_service_auth_pwd="${app_array[7]//\"/}"
    app_service_auth_token="${app_array[8]//\"/}"
    app_owner="${app_array[9]//\"/}"

    printf "\n### Processing app: %s (type: %s, origin: %s)\n" "$app_uri" "$app_type" "$app_origin"

    if [ -z "$app_uri" ]; then
        printf "\nApp URI could not be extracted from %s. Exiting...\n" "$CONTEXT_DATASET"
        exit 1
    fi
    if [ -z "$app_quad_store_url" ] && [ -z "$app_graph_store_url" ]; then
        printf "\nNeither quad store nor graph store URL could be extracted for the <%s> app. Exiting...\n" "$app_uri"
        exit 1
    fi
    if [ -z "$app_origin" ]; then
        printf "\nOrigin could not be extracted for the <%s> app. Exiting...\n" "$app_uri"
        exit 1
    fi

    # resolve the effective store URL and upload function for this app
    if [ -n "$app_quad_store_url" ]; then
        app_store_url="$app_quad_store_url"
        app_store_content_type="application/n-quads"
        app_store_fn="append_quads"
        printf "\n### Quad store URL: %s\n" "$app_quad_store_url"
    else
        app_store_url="$app_graph_store_url"
        app_store_content_type="application/n-triples"
        app_store_fn="gsp_append_quads"
        printf "\n### Graph store URL (GSP fallback): %s\n" "$app_graph_store_url"
    fi

    # check if this is the root end-user or root admin app by comparing origins
    if [ "$app_type" = "https://w3id.org/atomgraph/linkeddatahub/dataspaces#EndUserDataspace" ] && [ "$app_origin" = "$ORIGIN" ]; then
        root_end_user_app="$app_uri"
        root_end_user_quad_store_url="$app_quad_store_url"
        root_end_user_store_url="$app_store_url"
        root_end_user_store_content_type="$app_store_content_type"
        root_end_user_service_auth_user="$app_service_auth_user"
        root_end_user_service_auth_pwd="$app_service_auth_pwd"
        root_end_user_service_auth_token="$app_service_auth_token"
    fi
    if [ "$app_type" = "https://w3id.org/atomgraph/linkeddatahub/dataspaces#AdminDataspace" ] && [ "$app_origin" = "$ADMIN_ORIGIN" ]; then
        root_admin_app="$app_uri"
        root_admin_quad_store_url="$app_quad_store_url"
        root_admin_store_url="$app_store_url"
        root_admin_store_content_type="$app_store_content_type"
        root_admin_service_auth_user="$app_service_auth_user"
        root_admin_service_auth_pwd="$app_service_auth_pwd"
        root_admin_service_auth_token="$app_service_auth_token"
    fi

    # append ownership metadata to app if it's not present (apps have to be URI resources!)

    if [ -z "$app_owner" ]; then
        echo "<${app_uri}> <http://xmlns.com/foaf/0.1/maker> <${OWNER_URI}> <${app_uri}> ." >> "$based_context_dataset"
    fi

    # Create app-specific subfolder based on origin
    app_folder=$(echo "$app_origin" | sed 's|https://||' | sed 's|http://||' | sed 's|[:/]|-|g')

    # Determine whether to load datasets for this app. The marker is written once every upload below has succeeded, so a
    # seed cut short by a failed upload (set -e) leaves none, and the next start - restart: on-failure brings one - seeds
    # the app again instead of skipping it half-loaded
    seeded_marker="/var/linkeddatahub/based-datasets/${app_folder}/.seeded"
    load_datasets_for_app="$LOAD_DATASETS"
    if [ -z "$load_datasets_for_app" ]; then
        if [ ! -f "$seeded_marker" ]; then
            load_datasets_for_app=true
        else
            load_datasets_for_app=false
        fi
    fi

    # the variables the templates below are rendered with. The end-user origin is the admin origin without its leading
    # 'admin.'; the login providers' sign-in addresses, which anyone may read, are Google's, ORCID's and those
    # LOGIN_PROVIDERS names (one not made of a-z, 0-9 and - is left out, and stops the start further down)
    end_user_origin=$(echo "$app_origin" | sed 's|://admin\.|://|')
    login_access_to="<${end_user_origin}/oauth2/login/google>, <${end_user_origin}/oauth2/authorize/google>, <${end_user_origin}/oauth2/login/orcid>, <${end_user_origin}/oauth2/authorize/orcid>"
    for login_provider in $LOGIN_PROVIDERS; do
        if echo "$login_provider" | grep -q -E '^[a-z0-9-]+$'; then
            login_access_to="${login_access_to}, <${end_user_origin}/oauth2/login/${login_provider}>, <${end_user_origin}/oauth2/authorize/${login_provider}>"
        fi
    done
    export end_user_origin login_access_to

    # Check if this specific app's datasets should be loaded
    if [ "$load_datasets_for_app" = true ]; then
        printf "\n### Loading datasets for app: %s\n" "$app_uri"
        mkdir -p "/var/linkeddatahub/based-datasets/${app_folder}"

        if [ "$app_type" = "https://w3id.org/atomgraph/linkeddatahub/dataspaces#EndUserDataspace" ]; then

            case "$END_USER_DATASET_URL" in
                "file://"*)
                    END_USER_DATASET=$(echo "$END_USER_DATASET_URL" | cut -c 8-) # strip leading file://

                    printf "\n### Reading end-user dataset from a local file: %s\n" "$END_USER_DATASET" ;;
                *)
                    END_USER_DATASET=$(mktemp)

                    printf "\n### Downloading end-user dataset from a URL: %s\n" "$END_USER_DATASET_URL"

                    curl "$END_USER_DATASET_URL" > "$END_USER_DATASET" ;;
            esac

            trig --base="${app_origin}/" "$END_USER_DATASET" > "/var/linkeddatahub/based-datasets/${app_folder}/end-user.nq"

            printf "\n### Waiting for %s...\n" "$app_store_url"
            wait_for_url "$app_store_url" "$app_service_auth_user" "$app_service_auth_pwd" "$TIMEOUT" "$app_store_content_type" "$app_service_auth_token"

            printf "\n### Loading end-user dataset into the triplestore...\n"
            "$app_store_fn" "$app_store_url" "$app_service_auth_user" "$app_service_auth_pwd" "/var/linkeddatahub/based-datasets/${app_folder}/end-user.nq" "$app_store_content_type" "$app_service_auth_token"

        elif [ "$app_type" = "https://w3id.org/atomgraph/linkeddatahub/dataspaces#AdminDataspace" ]; then

            case "$ADMIN_DATASET_URL" in
                "file://"*)
                    ADMIN_DATASET=$(echo "$ADMIN_DATASET_URL" | cut -c 8-) # strip leading file://

                    printf "\n### Reading admin dataset from a local file: %s\n" "$ADMIN_DATASET" ;;
                *)
                    ADMIN_DATASET=$(mktemp)

                    printf "\n### Downloading admin dataset from a URL: %s\n" "$ADMIN_DATASET_URL"

                    curl "$ADMIN_DATASET_URL" > "$ADMIN_DATASET" ;;
            esac

            trig --base="${app_origin}/" "$ADMIN_DATASET" > "/var/linkeddatahub/based-datasets/${app_folder}/admin.nq"

            printf "\n### Waiting for %s...\n" "$app_store_url"
            wait_for_url "$app_store_url" "$app_service_auth_user" "$app_service_auth_pwd" "$TIMEOUT" "$app_store_content_type" "$app_service_auth_token"

            printf "\n### Loading admin dataset into the triplestore...\n"
            "$app_store_fn" "$app_store_url" "$app_service_auth_user" "$app_service_auth_pwd" "/var/linkeddatahub/based-datasets/${app_folder}/admin.nq" "$app_store_content_type" "$app_service_auth_token"

            namespace_ontology_dataset_path="/var/linkeddatahub/datasets/${app_folder}/namespace-ontology.trig"
            mkdir -p "$(dirname "$namespace_ontology_dataset_path")"
            envsubst < namespace-ontology.trig.template > "$namespace_ontology_dataset_path"

            trig --base="${app_origin}/" --output=nq "$namespace_ontology_dataset_path" > "/var/linkeddatahub/based-datasets/${app_folder}/namespace-ontology.nq"

            printf "\n### Loading namespace ontology into the admin triplestore...\n"
            "$app_store_fn" "$app_store_url" "$app_service_auth_user" "$app_service_auth_pwd" "/var/linkeddatahub/based-datasets/${app_folder}/namespace-ontology.nq" "$app_store_content_type" "$app_service_auth_token"

            # Load full owner/secretary metadata (agent + key) only for root admin app
            if [ "$app_origin" = "$ADMIN_ORIGIN" ]; then
                printf "\n### Uploading the metadata of the owner agent...\n\n"
                "$app_store_fn" "$app_store_url" "$app_service_auth_user" "$app_service_auth_pwd" /var/linkeddatahub/based-datasets/root-owner.nq "$app_store_content_type" "$app_service_auth_token"

                printf "\n### Uploading the metadata of the secretary agent...\n\n"
                "$app_store_fn" "$app_store_url" "$app_service_auth_user" "$app_service_auth_pwd" /var/linkeddatahub/based-datasets/root-secretary.nq "$app_store_content_type" "$app_service_auth_token"
            fi

            # Load owner/secretary authorizations for this app (with app-specific UUIDs)
            # Note: OWNER_URI and SECRETARY_URI reference the root admin URIs
            owner_auth_dataset_path="/var/linkeddatahub/datasets/${app_folder}/owner-authorization.trig"
            mkdir -p "$(dirname "$owner_auth_dataset_path")"

            # a stable slug, like every authorization bundled in admin.trig: a fresh UUID per run made this
            # document new every time, so each container recreate left another copy of the same grant behind
            OWNER_AUTH_DOC_URI="${app_origin}/acl/authorizations/owner-webid/"
            OWNER_AUTH_URI="${OWNER_AUTH_DOC_URI}#auth"

            export OWNER_URI OWNER_DOC_URI OWNER_KEY_DOC_URI OWNER_AUTH_DOC_URI OWNER_AUTH_URI
            envsubst < root-owner-authorization.trig.template > "$owner_auth_dataset_path"

            trig --base="${app_origin}/" --output=nq "$owner_auth_dataset_path" > "/var/linkeddatahub/based-datasets/${app_folder}/owner-authorization.nq"

            printf "\n### Uploading owner authorizations for this app...\n\n"
            "$app_store_fn" "$app_store_url" "$app_service_auth_user" "$app_service_auth_pwd" "/var/linkeddatahub/based-datasets/${app_folder}/owner-authorization.nq" "$app_store_content_type" "$app_service_auth_token"

            secretary_auth_dataset_path="/var/linkeddatahub/datasets/${app_folder}/secretary-authorization.trig"
            mkdir -p "$(dirname "$secretary_auth_dataset_path")"

            SECRETARY_AUTH_DOC_URI="${app_origin}/acl/authorizations/secretary-webid/"
            SECRETARY_AUTH_URI="${SECRETARY_AUTH_DOC_URI}#auth"

            export SECRETARY_URI SECRETARY_DOC_URI SECRETARY_KEY_DOC_URI SECRETARY_AUTH_DOC_URI SECRETARY_AUTH_URI
            envsubst < root-secretary-authorization.trig.template > "$secretary_auth_dataset_path"

            trig --base="${app_origin}/" --output=nq "$secretary_auth_dataset_path" > "/var/linkeddatahub/based-datasets/${app_folder}/secretary-authorization.nq"

            printf "\n### Uploading secretary authorizations for this app...\n\n"
            "$app_store_fn" "$app_store_url" "$app_service_auth_user" "$app_service_auth_pwd" "/var/linkeddatahub/based-datasets/${app_folder}/secretary-authorization.nq" "$app_store_content_type" "$app_service_auth_token"

        fi

        # after the uploads, so it covers every document this app just loaded, whichever branch loaded it
        insert_document_metadata "$app_endpoint_url" "$app_service_auth_user" "$app_service_auth_pwd" "$app_service_auth_token" "$OWNER_URI"
        count_classes "$app_endpoint_url" "$app_service_auth_user" "$app_service_auth_pwd" "$app_service_auth_token"

        touch "$seeded_marker"
    fi

    # the documents the configuration owns, re-applied on every start whether or not the datasets were loaded above:
    # each graph of config-documents/<admin|end-user>/*.trig.template, rendered with the variables above, replaces the
    # graph of the same URI in this dataspace's graph store. A person's edits to such a document do not outlive a
    # restart; nothing else in the store is touched
    case "$app_type" in
        "https://w3id.org/atomgraph/linkeddatahub/dataspaces#AdminDataspace") config_documents_dir="config-documents/admin" ;;
        "https://w3id.org/atomgraph/linkeddatahub/dataspaces#EndUserDataspace") config_documents_dir="config-documents/end-user" ;;
        *) config_documents_dir="" ;;
    esac
    config_documents=()
    if [ -n "$config_documents_dir" ] && [ -d "$config_documents_dir" ]; then
        for config_document_template in "$config_documents_dir"/*.trig.template; do
            [ -f "$config_document_template" ] && config_documents+=("$config_document_template")
        done
    fi
    if [ ${#config_documents[@]} -gt 0 ]; then
        printf "\n### Waiting for %s...\n" "$app_graph_store_url"
        wait_for_url "$app_graph_store_url" "$app_service_auth_user" "$app_service_auth_pwd" "$TIMEOUT" "application/n-triples" "$app_service_auth_token"

        config_documents_folder="/var/linkeddatahub/based-datasets/${app_folder}/config-documents"
        mkdir -p "$config_documents_folder"
        for config_document_template in "${config_documents[@]}"; do
            config_document_name=$(basename "$config_document_template" .trig.template)
            envsubst < "$config_document_template" > "${config_documents_folder}/${config_document_name}.trig"
            trig --base="${app_origin}/" --output=nq "${config_documents_folder}/${config_document_name}.trig" > "${config_documents_folder}/${config_document_name}.nq"

            printf "\n### Replacing the documents of %s in the graph store of <%s>\n" "$config_document_template" "$app_uri"
            gsp_replace_graphs "$app_graph_store_url" "$app_service_auth_user" "$app_service_auth_pwd" "${config_documents_folder}/${config_document_name}.nq" "application/n-triples" "$app_service_auth_token"

            # a replaced document is new to the store: it gets the install metadata a seeded one has
            echo 'SELECT DISTINCT ?g WHERE { GRAPH ?g { ?s ?p ?o } }' > "${config_documents_folder}/graphs.rq"
            config_document_graphs=$(sparql --data="${config_documents_folder}/${config_document_name}.nq" --query="${config_documents_folder}/graphs.rq" --results=CSV | tail -n +2 | tr -d '\r' | sed 's/.*/<&>/' | tr '\n' ' ')
            insert_document_metadata "$app_endpoint_url" "$app_service_auth_user" "$app_service_auth_pwd" "$app_service_auth_token" "$OWNER_URI" "$config_document_graphs"
        done
    fi
done

rm -f root_service_metadata.xml

if [ -z "$root_end_user_app" ]; then
    printf "\nRoot end-user app with origin <%s> not found. Exiting...\n" "$ORIGIN"
    exit 1
fi
if [ -z "$root_admin_app" ]; then
    printf "\nRoot admin app (for end-user app with origin <%s>) not found. Exiting...\n" "$ORIGIN"
    exit 1
fi

# copy mounted client keystore to a location where the webapp can access it

mkdir -p "$(dirname "$CLIENT_KEYSTORE")"

cp -f "$CLIENT_KEYSTORE_MOUNT" "$(dirname "$CLIENT_KEYSTORE")"

# set passwords from secrets

if [ ! -f "/run/secrets/secretary_cert_password" ]; then
    echo "'secretary_cert_password' secret is missing"
    exit 1
fi
if [ ! -f "/run/secrets/client_truststore_password" ]; then
    echo "'client_truststore_password' secret is missing"
    exit 1
fi

CLIENT_KEYSTORE_PASSWORD=$(cat /run/secrets/secretary_cert_password)
CLIENT_TRUSTSTORE_PASSWORD=$(cat /run/secrets/client_truststore_password)

# if CLIENT_TRUSTSTORE does not exist:
# 1. import the certificate into the CLIENT_TRUSTSTORE
# 2. initialize an Agent/PublicKey with secretary's metadata and key modulus
# 3. import the secretary metadata metadata into the quad store

if [ ! -f "$CLIENT_TRUSTSTORE" ]; then
    # if server certificate is self-signed, import it into client truststore

    if [ "$SELF_SIGNED_CERT" = true ]; then
        printf "\n### Importing server certificate into the client truststore\n\n"

        mkdir -p "$(dirname "$CLIENT_TRUSTSTORE")"

        keytool -importcert \
            -alias "$SECRETARY_CERT_ALIAS" \
            -file "$SERVER_CERT" \
            -keystore "$CLIENT_TRUSTSTORE" \
            -noprompt \
            -storepass "$CLIENT_TRUSTSTORE_PASSWORD" \
            -storetype PKCS12 \
            -trustcacerts
    fi

    export CACERTS="${JAVA_HOME}/lib/security/cacerts"

    printf "\n### Importing default CA certificates into the client truststore\n\n"
 
    keytool -importkeystore \
        -destkeystore "$CLIENT_TRUSTSTORE" \
        -deststorepass "$CLIENT_TRUSTSTORE_PASSWORD" \
        -deststoretype PKCS12 \
        -noprompt \
        -srckeystore "$CACERTS" \
        -srcstorepass changeit
fi

# create empty properties file if it doesn't exist

if [ -n "$OIDC_REFRESH_TOKENS" ] && [ ! -f "$OIDC_REFRESH_TOKENS" ]; then
    mkdir -p "$(dirname "$OIDC_REFRESH_TOKENS")"

    touch "$OIDC_REFRESH_TOKENS"
fi

# change context configuration

BASE_URI_PARAM="--stringparam ldhc:baseUri '$BASE_URI' "
CLIENT_KEYSTORE_PARAM="--stringparam ldhc:clientKeyStore 'file://$CLIENT_KEYSTORE' "
SECRETARY_CERT_ALIAS_PARAM="--stringparam ldhc:secretaryCertAlias '$SECRETARY_CERT_ALIAS' "
CLIENT_TRUSTSTORE_PARAM="--stringparam ldhc:clientTrustStore 'file://$CLIENT_TRUSTSTORE' "
CLIENT_KEYSTORE_PASSWORD_PARAM="--stringparam ldhc:clientKeyStorePassword '$CLIENT_KEYSTORE_PASSWORD' "
CLIENT_TRUSTSTORE_PASSWORD_PARAM="--stringparam ldhc:clientTrustStorePassword '$CLIENT_TRUSTSTORE_PASSWORD' "
UPLOAD_ROOT_PARAM="--stringparam ldhc:uploadRoot 'file://$UPLOAD_ROOT' "
SIGN_UP_CERT_VALIDITY_PARAM="--stringparam ldhc:signUpCertValidity '$SIGN_UP_CERT_VALIDITY' "
CONTEXT_DATASET_PARAM="--stringparam ldhc:contextDataset '$webapp_context_dataset' "
# the context dataset above is regenerated from the source configuration on every boot, so it is no
# place for a setting changed at runtime. The overlay is: outside the deployed application, on a
# volume, and a SPARQL Update of what changed, applied to the dataset once it is loaded
SETTINGS_OVERLAY_PARAM="--stringparam ldhc:settingsOverlay 'file://$SETTINGS_ROOT/dataspaces.ru' "
# the stores' instances per class, a file per store: outside the stores and on a volume
if [ -n "$STATISTICS_ROOT" ]; then
    STATISTICS_ROOT_PARAM="--stringparam ldhc:statisticsRoot 'file://$STATISTICS_ROOT/' "
fi
MAIL_SMTP_HOST_PARAM="--stringparam mail.smtp.host '$MAIL_SMTP_HOST' "
MAIL_SMTP_PORT_PARAM="--stringparam mail.smtp.port '$MAIL_SMTP_PORT' "
MAIL_USER_PARAM="--stringparam mail.user '$MAIL_USER' "

if [ -n "$PROXY_SCHEME" ]; then
    PROXY_SCHEME_PARAM="--stringparam ldhc:proxyScheme '$PROXY_SCHEME' "
fi

if [ -n "$PROXY_HOST" ]; then
    PROXY_HOST_PARAM="--stringparam ldhc:proxyHost '$PROXY_HOST' "
fi

if [ -n "$PROXY_PORT" ]; then
    PROXY_PORT_PARAM="--stringparam ldhc:proxyPort '$PROXY_PORT' "
fi

# stylesheet URL must be relative to the base context URL
if [ -n "$STYLESHEET" ]; then
    STYLESHEET_PARAM="--stringparam ac:stylesheet '$STYLESHEET' "
fi

if [ -n "$CACHE_STYLESHEET" ]; then
    CACHE_STYLESHEET_PARAM="--stringparam ac:cacheStylesheet '$CACHE_STYLESHEET' "
fi

if [ -n "$RESOLVING_UNCACHED" ]; then
    RESOLVING_UNCACHED_PARAM="--stringparam ac:resolvingUncached '$RESOLVING_UNCACHED' "
fi

if [ -n "$AUTH_QUERY" ]; then
    AUTH_QUERY_PARAM="--stringparam ldhc:authQuery '$AUTH_QUERY' "
fi

if [ -n "$OWNER_AUTH_QUERY" ]; then
    OWNER_AUTH_QUERY_PARAM="--stringparam ldhc:ownerAuthQuery '$OWNER_AUTH_QUERY' "
fi

if [ -n "$ENABLE_LINKED_DATA_PROXY" ]; then
    ENABLE_LINKED_DATA_PROXY_PARAM="--stringparam ldhc:enableLinkedDataProxy '$ENABLE_LINKED_DATA_PROXY' "
fi

# the assistant is opt-in: its plan service is the web-algebra container, which runs only under the "assistant" compose
# profile, so the same profile list says whether the UI offers it. COMPOSE_PROFILES is comma-separated
case ",${COMPOSE_PROFILES// /}," in
    *,assistant,*) export CATALINA_OPTS="$CATALINA_OPTS -Dcom.atomgraph.linkeddatahub.enableAssistant=true" ;;
esac

# the sitemap is opt-in, since its queries walk every public document of a dataspace
if [ -n "$ENABLE_SITEMAP" ]; then
    export CATALINA_OPTS="$CATALINA_OPTS -Dcom.atomgraph.linkeddatahub.enableSitemap=$ENABLE_SITEMAP"
fi

if [ -n "$ALLOW_INTERNAL_URLS" ]; then
    export CATALINA_OPTS="$CATALINA_OPTS -Dcom.atomgraph.linkeddatahub.allowInternalUrls=$ALLOW_INTERNAL_URLS"
fi

# a query's SERVICE calls marked with the asking agent, for the triplestore's LinkedDataHub module to make on their behalf
if [ -n "$SERVICE_DELEGATION" ]; then
    export CATALINA_OPTS="$CATALINA_OPTS -Dcom.atomgraph.linkeddatahub.serviceDelegation=$SERVICE_DELEGATION"
fi

# the SPARQL endpoints, beside the deployment's own dataspaces and mounts, trusted with what its agents may read, separated
# by commas: a query naming any other SERVICE target is answered as an anonymous agent's
if [ -n "$SERVICE_TRUSTED_ENDPOINTS" ]; then
    export CATALINA_OPTS="$CATALINA_OPTS -Dcom.atomgraph.linkeddatahub.trustedServiceEndpoints=$SERVICE_TRUSTED_ENDPOINTS"
fi

# the secret nginx sends in the Proxy-Secret header; the Client-Cert header is accepted only with it.
# Written to a file only this user can read, and removed from the environment, so the value stays out of
# the JVM's environment, its command line and the startup log
if [ -z "$PROXY_SECRET" ]; then
    echo '$PROXY_SECRET not set'
    exit 1
fi

PROXY_SECRET_FILE=/var/linkeddatahub/proxy_secret
(umask 077 && printf '%s' "$PROXY_SECRET" > "$PROXY_SECRET_FILE")
unset PROXY_SECRET

export CATALINA_OPTS="$CATALINA_OPTS -Dcom.atomgraph.linkeddatahub.proxySecretFile=$PROXY_SECRET_FILE"

# host:port of the egress forward proxy that the platform's in-JVM SPARQL SERVICE requests (PATCH, imports) go through;
# without it SERVICE is disabled in those paths (unless ALLOW_INTERNAL_URLS)
if [ -n "$EGRESS_PROXY" ]; then
    export CATALINA_OPTS="$CATALINA_OPTS -Dcom.atomgraph.linkeddatahub.egressProxy=$EGRESS_PROXY"
fi

if [ -n "$MAX_CONN_PER_ROUTE" ]; then
    export CATALINA_OPTS="$CATALINA_OPTS -Dcom.atomgraph.linkeddatahub.maxConnPerRoute=$MAX_CONN_PER_ROUTE"
fi

if [ -n "$MAX_TOTAL_CONN" ]; then
    export CATALINA_OPTS="$CATALINA_OPTS -Dcom.atomgraph.linkeddatahub.maxTotalConn=$MAX_TOTAL_CONN"
fi

if [ -n "$MAX_REQUEST_RETRIES" ]; then
    export CATALINA_OPTS="$CATALINA_OPTS -Dcom.atomgraph.linkeddatahub.maxRequestRetries=$MAX_REQUEST_RETRIES"
fi

if [ -n "$CONNECTION_REQUEST_TIMEOUT" ]; then
    export CATALINA_OPTS="$CATALINA_OPTS -Dcom.atomgraph.linkeddatahub.connectionRequestTimeout=$CONNECTION_REQUEST_TIMEOUT"
fi

if [ -n "$CLIENT_SOCKET_TIMEOUT" ]; then
    export CATALINA_OPTS="$CATALINA_OPTS -Dcom.atomgraph.linkeddatahub.socketTimeout=$CLIENT_SOCKET_TIMEOUT"
fi

if [ -n "$CLIENT_CONNECT_TIMEOUT" ]; then
    export CATALINA_OPTS="$CATALINA_OPTS -Dcom.atomgraph.linkeddatahub.connectTimeout=$CLIENT_CONNECT_TIMEOUT"
fi

# connect and read timeout for the platform's requests to its own URLs, which its own request threads answer
if [ -n "$CLIENT_SELF_REQUEST_TIMEOUT" ]; then
    export CATALINA_OPTS="$CATALINA_OPTS -Dcom.atomgraph.linkeddatahub.selfRequestTimeout=$CLIENT_SELF_REQUEST_TIMEOUT"
fi

if [ -n "$CLIENT_CONNECTION_TIME_TO_LIVE" ]; then
    export CATALINA_OPTS="$CATALINA_OPTS -Dcom.atomgraph.linkeddatahub.connectionTimeToLive=$CLIENT_CONNECTION_TIME_TO_LIVE"
fi

if [ -n "$CLIENT_VALIDATE_AFTER_INACTIVITY" ]; then
    export CATALINA_OPTS="$CATALINA_OPTS -Dcom.atomgraph.linkeddatahub.validateAfterInactivity=$CLIENT_VALIDATE_AFTER_INACTIVITY"
fi

if [ -n "$WEBID_CACHE_EXPIRATION" ]; then
    export CATALINA_OPTS="$CATALINA_OPTS -Dcom.atomgraph.linkeddatahub.webIDCacheExpiration=$WEBID_CACHE_EXPIRATION"
fi

# how long after its login an OAuth session is in force, in seconds (a week by default): from then on its ID token
# authenticates nothing and is not refreshed
if [ -n "$OIDC_SESSION_MAX_AGE" ]; then
    export CATALINA_OPTS="$CATALINA_OPTS -Dcom.atomgraph.linkeddatahub.oidcSessionMaxAge=$OIDC_SESSION_MAX_AGE"
fi

if [ -n "$JWKS_CACHE_EXPIRATION" ]; then
    export CATALINA_OPTS="$CATALINA_OPTS -Dcom.atomgraph.linkeddatahub.jwksCacheExpiration=$JWKS_CACHE_EXPIRATION"
fi

# where composed client stylesheets are written and which service compiles them. System properties
# rather than --stringparam: xsltproc's MAX_PARAMETERS is a hard 64 argv slots, two per parameter,
# and the ROOT.xml transform already sits at that ceiling once the optional mail and OAuth settings
# are configured - adding to it takes the container down at startup rather than failing visibly
if [ -n "$SEF_ROOT" ]; then
    export CATALINA_OPTS="$CATALINA_OPTS -Dcom.atomgraph.linkeddatahub.sefRoot=file://$SEF_ROOT"
fi

if [ -n "$SEF_COMPILER" ]; then
    export CATALINA_OPTS="$CATALINA_OPTS -Dcom.atomgraph.linkeddatahub.sefCompiler=$SEF_COMPILER"
fi

# where an imported package's stylesheet is copied to, and served from under /static/ (see below)
if [ -n "$PACKAGE_ROOT" ]; then
    export CATALINA_OPTS="$CATALINA_OPTS -Dcom.atomgraph.linkeddatahub.packageRoot=file://$PACKAGE_ROOT"
fi

if [ -n "$CLIENT_STYLESHEET" ]; then
    export CATALINA_OPTS="$CATALINA_OPTS -Dcom.atomgraph.linkeddatahub.clientStylesheet=$CLIENT_STYLESHEET"
fi

if [ -n "$MAX_CONTENT_LENGTH" ]; then
    MAX_CONTENT_LENGTH_PARAM="--stringparam ldhc:maxContentLength '$MAX_CONTENT_LENGTH' "
fi

# a separate limit for multipart (file upload) bodies; unset, uploads share MAX_CONTENT_LENGTH
if [ -n "$MAX_UPLOAD_LENGTH" ]; then
    MAX_UPLOAD_LENGTH_PARAM="--stringparam ldhc:maxUploadLength '$MAX_UPLOAD_LENGTH' "
fi

if [ -n "$MAX_QUERY_RESPONSE_LENGTH" ]; then
    MAX_QUERY_RESPONSE_LENGTH_PARAM="--stringparam ldhc:maxQueryResponseLength '$MAX_QUERY_RESPONSE_LENGTH' "
fi

if [ -n "$MAX_IMPORT_THREADS" ]; then
    MAX_IMPORT_THREADS_PARAM="--stringparam ldhc:maxImportThreads '$MAX_IMPORT_THREADS' "
fi

if [ -n "$NOTIFICATION_ADDRESS" ]; then
    NOTIFICATION_ADDRESS_PARAM="--stringparam ldhc:notificationAddress '$NOTIFICATION_ADDRESS' "
fi

if [ -n "$ENABLE_WEBID_SIGNUP" ]; then
    ENABLE_WEBID_SIGNUP_PARAM="--stringparam ldhc:enableWebIDSignUp '$ENABLE_WEBID_SIGNUP' "
fi

if [ -n "$OIDC_REFRESH_TOKENS" ]; then
    OIDC_REFRESH_TOKENS_PARAM="--stringparam ldhc:oidcRefreshTokens '$OIDC_REFRESH_TOKENS' "
fi

if [ -n "$MAIL_PASSWORD" ]; then
    MAIL_PASSWORD_PARAM="--stringparam mail.password '$MAIL_PASSWORD' "
fi

if [ -f "/run/secrets/google_client_id" ]; then
    GOOGLE_CLIENT_ID=$(cat /run/secrets/google_client_id)
    GOOGLE_CLIENT_ID_PARAM="--stringparam google:clientID '$GOOGLE_CLIENT_ID' "
fi

if [ -f "/run/secrets/google_client_secret" ]; then
    GOOGLE_CLIENT_SECRET=$(cat /run/secrets/google_client_secret)
    GOOGLE_CLIENT_SECRET_PARAM="--stringparam google:clientSecret '$GOOGLE_CLIENT_SECRET' "
fi

if [ -f "/run/secrets/orcid_client_id" ]; then
    ORCID_CLIENT_ID=$(cat /run/secrets/orcid_client_id)
    ORCID_CLIENT_ID_PARAM="--stringparam orcid:clientID '$ORCID_CLIENT_ID' "
fi

if [ -f "/run/secrets/orcid_client_secret" ]; then
    ORCID_CLIENT_SECRET=$(cat /run/secrets/orcid_client_secret)
    ORCID_CLIENT_SECRET_PARAM="--stringparam orcid:clientSecret '$ORCID_CLIENT_SECRET' "
fi

# https://sandbox.orcid.org for a client registered on ORCID's sandbox; production orcid.org otherwise
if [ -n "$ORCID_ISSUER" ]; then
    ORCID_ISSUER_PARAM="--stringparam orcid:issuer '$ORCID_ISSUER' "
fi

if [ -n "$FRONTEND_PROXY" ]; then
    FRONTEND_PROXY_PARAM="--stringparam 'ldhc:frontendProxy' '$FRONTEND_PROXY' "
fi

if [ -n "$BACKEND_PROXY_ADMIN" ]; then
    BACKEND_PROXY_ADMIN_PARAM="--stringparam 'ldhc:backendProxyAdmin' '$BACKEND_PROXY_ADMIN' "
fi

if [ -n "$BACKEND_PROXY_END_USER" ]; then
    BACKEND_PROXY_END_USER_PARAM="--stringparam 'ldhc:backendProxyEndUser' '$BACKEND_PROXY_END_USER' "
fi

transform="xsltproc \
  --output conf/Catalina/localhost/ROOT.xml \
  $STYLESHEET_PARAM \
  $CACHE_STYLESHEET_PARAM \
  $RESOLVING_UNCACHED_PARAM \
  $BASE_URI_PARAM \
  $PROXY_SCHEME_PARAM \
  $PROXY_HOST_PARAM \
  $PROXY_PORT_PARAM \
  $CLIENT_KEYSTORE_PARAM \
  $SECRETARY_CERT_ALIAS_PARAM \
  $CLIENT_TRUSTSTORE_PARAM \
  $CLIENT_KEYSTORE_PASSWORD_PARAM \
  $CLIENT_TRUSTSTORE_PASSWORD_PARAM \
  $UPLOAD_ROOT_PARAM \
  $SIGN_UP_CERT_VALIDITY_PARAM \
  $CONTEXT_DATASET_PARAM \
  $SETTINGS_OVERLAY_PARAM \
  $STATISTICS_ROOT_PARAM \
  $AUTH_QUERY_PARAM \
  $OWNER_AUTH_QUERY_PARAM \
  $ENABLE_LINKED_DATA_PROXY_PARAM \
  $MAX_CONTENT_LENGTH_PARAM \
  $MAX_UPLOAD_LENGTH_PARAM \
  $MAX_QUERY_RESPONSE_LENGTH_PARAM \
  $MAX_IMPORT_THREADS_PARAM \
  $NOTIFICATION_ADDRESS_PARAM \
  $ENABLE_WEBID_SIGNUP_PARAM \
  $OIDC_REFRESH_TOKENS_PARAM \
  $MAIL_SMTP_HOST_PARAM \
  $MAIL_SMTP_PORT_PARAM \
  $MAIL_USER_PARAM \
  $MAIL_PASSWORD_PARAM \
  $GOOGLE_CLIENT_ID_PARAM \
  $GOOGLE_CLIENT_SECRET_PARAM \
  $ORCID_CLIENT_ID_PARAM \
  $ORCID_CLIENT_SECRET_PARAM \
  $ORCID_ISSUER_PARAM \
  $FRONTEND_PROXY_PARAM \
  $BACKEND_PROXY_ADMIN_PARAM \
  $BACKEND_PROXY_END_USER_PARAM \
  /var/linkeddatahub/xsl/context.xsl \
  conf/Catalina/localhost/ROOT.xml"

eval "$transform"

# the OpenID Connect providers people sign in with beside Google and ORCID. LOGIN_PROVIDERS names them, separated by
# spaces, in the order of their sign-in buttons; for each name (NAME is it upper-cased, with - as _) LOGIN_<NAME>_ISSUER
# is its issuer, LOGIN_<NAME>_LABEL the words of its button, LOGIN_<NAME>_SCOPE the scope asked for (openid email profile
# by default) and LOGIN_<NAME>_TRUST_EMAIL=true takes its email addresses without email_verified; the
# login_<name>_client_id and login_<name>_client_secret secrets hold its client. Written into ROOT.xml after the transform
# above, which has no argv budget left for them, and with xmlstarlet, so that no value goes through eval

add_context_parameter()
{
    # built under a placeholder name, so the attribute XPaths cannot also match the parameters already there
    xmlstarlet ed --inplace \
      -s "/Context" -t elem -n "ParameterNew" \
      -i "/Context/ParameterNew" -t attr -n "name" -v "$1" \
      -i "/Context/ParameterNew" -t attr -n "value" -v "$2" \
      -i "/Context/ParameterNew" -t attr -n "override" -v "false" \
      -r "/Context/ParameterNew" -v "Parameter" \
      conf/Catalina/localhost/ROOT.xml
}

if [ -n "$LOGIN_PROVIDERS" ]; then
    ldhc_ns="https://w3id.org/atomgraph/linkeddatahub/config#"

    for login_provider in $LOGIN_PROVIDERS; do
        if [[ ! "$login_provider" =~ ^[a-z0-9-]+$ ]]; then
            printf "\n### Login provider name '%s' in LOGIN_PROVIDERS is not made of a-z, 0-9 and -\n" "$login_provider" >&2
            exit 1
        fi
        if [ "$login_provider" = "google" ] || [ "$login_provider" = "orcid" ]; then
            printf "\n### Login provider name '%s' is reserved: it is configured by the %s_client_id and %s_client_secret secrets\n" "$login_provider" "$login_provider" "$login_provider" >&2
            exit 1
        fi

        login_provider_var=$(printf '%s' "$login_provider" | tr 'a-z-' 'A-Z_')
        login_provider_issuer_var="LOGIN_${login_provider_var}_ISSUER"
        login_provider_label_var="LOGIN_${login_provider_var}_LABEL"
        login_provider_scope_var="LOGIN_${login_provider_var}_SCOPE"
        login_provider_trust_email_var="LOGIN_${login_provider_var}_TRUST_EMAIL"
        login_provider_client_id_file="/run/secrets/login_${login_provider}_client_id"
        login_provider_client_secret_file="/run/secrets/login_${login_provider}_client_secret"

        if [ -z "${!login_provider_issuer_var}" ]; then
            printf "\n### Login provider '%s' has no %s\n" "$login_provider" "$login_provider_issuer_var" >&2
            exit 1
        fi
        if [ ! -f "$login_provider_client_id_file" ] || [ ! -f "$login_provider_client_secret_file" ]; then
            printf "\n### Login provider '%s' needs the login_%s_client_id and login_%s_client_secret secrets\n" "$login_provider" "$login_provider" "$login_provider" >&2
            exit 1
        fi

        add_context_parameter "${ldhc_ns}loginProvider.${login_provider}.issuer" "${!login_provider_issuer_var}"
        if [ -n "${!login_provider_label_var}" ]; then
            add_context_parameter "${ldhc_ns}loginProvider.${login_provider}.label" "${!login_provider_label_var}"
        fi
        if [ -n "${!login_provider_scope_var}" ]; then
            add_context_parameter "${ldhc_ns}loginProvider.${login_provider}.scope" "${!login_provider_scope_var}"
        fi
        if [ -n "${!login_provider_trust_email_var}" ]; then
            add_context_parameter "${ldhc_ns}loginProvider.${login_provider}.trustEmail" "${!login_provider_trust_email_var}"
        fi
        add_context_parameter "${ldhc_ns}loginProvider.${login_provider}.clientID" "$(cat "$login_provider_client_id_file")"
        add_context_parameter "${ldhc_ns}loginProvider.${login_provider}.clientSecret" "$(cat "$login_provider_client_secret_file")"
    done

    add_context_parameter "${ldhc_ns}loginProviders" "$LOGIN_PROVIDERS"
fi

# composed client stylesheets live outside the WAR so they survive redeploys,
# and are served under /static/ by the default servlet through a Context alias. Added here rather than
# in context.xsl because that transform has no argv budget left for another --stringparam
#
# A PostResources set, not the Context "aliases" attribute: that attribute was removed after
# Tomcat 7 and 10 rejects it outright with "failed to set property [aliases]", leaving the path
# 404 with nothing else to show for it. PostResources is the supported way to mount a directory
# outside the WAR into the web application, and being POST it is consulted only when the WAR has
# no such resource, so it cannot shadow anything the platform ships.

add_post_resources()
{
    local base="$1"
    local web_app_mount="$2"

    # built under a placeholder name, so the attribute XPaths cannot also match the sets already added
    xmlstarlet ed --inplace \
      -s "/Context/Resources" -t elem -n "PostResourcesNew" \
      -i "/Context/Resources/PostResourcesNew" -t attr -n "className" -v "org.apache.catalina.webresources.DirResourceSet" \
      -i "/Context/Resources/PostResourcesNew" -t attr -n "base" -v "$base" \
      -i "/Context/Resources/PostResourcesNew" -t attr -n "webAppMount" -v "$web_app_mount" \
      -r "/Context/Resources/PostResourcesNew" -v "PostResources" \
      conf/Catalina/localhost/ROOT.xml
}

if [ -n "$SEF_ROOT" ] || [ -n "$PACKAGE_ROOT" ]; then
    # Deleted before being added because a restart reuses the container filesystem and runs this again.
    xmlstarlet ed --inplace \
      -d "/Context/Resources" \
      -s "/Context" -t elem -n "Resources" \
      conf/Catalina/localhost/ROOT.xml

    if [ -n "$SEF_ROOT" ]; then
        add_post_resources "$SEF_ROOT" "/static/xsl/sef"
    fi

    # copies of imported packages' stylesheets, so that ac:stylesheet names a URL on the application's
    # own origin and the XSLT resolver reads it from the webapp instead of going out over HTTP
    if [ -n "$PACKAGE_ROOT" ]; then
        add_post_resources "$PACKAGE_ROOT" "/static/com/linkeddatahub/packages"
    fi
fi

# change webapp (servlet) configuration

if [ -n "$SERVLET_NAME" ]; then
    SERVLET_NAME_PARAM="--stringparam jee:servlet-name '$SERVLET_NAME' "
fi

transform="xsltproc \
  --output /usr/local/tomcat/webapps/ROOT/WEB-INF/web.xml \
  $SERVLET_NAME_PARAM \
  /var/linkeddatahub/xsl/web.xsl \
  /usr/local/tomcat/webapps/ROOT/WEB-INF/web.xml"

eval "$transform"

# print Java's memory settings

java -XX:+PrintFlagsFinal -version | grep -iE 'HeapSize|PermSize|ThreadStackSize'

# wait for the end-user service

printf "\n### Waiting for %s...\n" "$root_end_user_store_url"

wait_for_url "$root_end_user_store_url" "$root_end_user_service_auth_user" "$root_end_user_service_auth_pwd" "$TIMEOUT" "$root_end_user_store_content_type" "$root_end_user_service_auth_token"

# wait for the admin service

printf "\n### Waiting for %s...\n" "$root_admin_store_url"

wait_for_url "$root_admin_store_url" "$root_admin_service_auth_user" "$root_admin_service_auth_pwd" "$TIMEOUT" "$root_admin_store_content_type" "$root_admin_service_auth_token"

# run Tomcat (in debug mode if $JPDA_ADDRESS is defined)

if [ -z "$JPDA_ADDRESS" ]; then
    catalina.sh run
else
    catalina.sh jpda run
fi
