#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
SEED_FILE="$REPO_ROOT/fixtures/seed.ldif"

CONTAINER_NAME="${LDAP_CONTAINER_NAME:-ldapeek-dev-ldap}"
IMAGE="${LDAP_IMAGE:-osixia/openldap:1.5.0}"
BIND_HOST="${LDAP_BIND_HOST:-127.0.0.1}"
LDAP_PORT="${LDAP_PORT:-3389}"
LDAPS_PORT="${LDAPS_PORT:-3636}"
BASE_DN="dc=example,dc=com"
BIND_DN="cn=admin,${BASE_DN}"
ADMIN_PASSWORD="${LDAP_TEST_PASSWORD:-admin}"
LDAP_URL="ldap://127.0.0.1:${LDAP_PORT}"
LDAPS_URL="ldaps://127.0.0.1:${LDAPS_PORT}"

ACTION="${1:-start}"

SECRET_DIR=""
cleanup() {
    if [[ -n "$SECRET_DIR" && -d "$SECRET_DIR" ]]; then
        rm -rf "$SECRET_DIR"
    fi
}
trap cleanup EXIT

make_secret_dir() {
    if [[ -z "$SECRET_DIR" ]]; then
        umask 077
        SECRET_DIR="$(mktemp -d "${TMPDIR:-/tmp}/ldapeek-dev.XXXXXX")"
        chmod 700 "$SECRET_DIR"
    fi
}

require_docker() {
    if ! command -v docker >/dev/null 2>&1; then
        echo "Error: docker is required to run the local OpenLDAP test container." >&2
        exit 1
    fi
    if ! docker info >/dev/null 2>&1; then
        echo "Error: docker daemon is not running or not reachable." >&2
        exit 1
    fi
}

require_ldap_tools() {
    if ! command -v ldapsearch >/dev/null 2>&1 || ! command -v ldapmodify >/dev/null 2>&1; then
        echo "Error: ldapsearch and ldapmodify are required (built into macOS; install ldap-utils on Linux)." >&2
        exit 1
    fi
}

wait_for_ldap() {
    echo "Waiting for OpenLDAP at ${LDAP_URL}..."
    local ready_streak=0
    for _ in $(seq 1 60); do
        if docker exec "$CONTAINER_NAME" test -f /container/service/slapd/assets/certs/ca.crt >/dev/null 2>&1 && \
           LDAPNOINIT=1 ldapsearch -H "$LDAP_URL" -x -LLL -o nettimeout=3 -b "" -s base "(objectClass=*)" namingContexts >/dev/null 2>&1; then
            ready_streak=$((ready_streak + 1))
            if [[ "$ready_streak" -ge 2 ]]; then
                return 0
            fi
        else
            ready_streak=0
        fi
        sleep 1
    done
    echo "Error: OpenLDAP did not become ready within 60 seconds." >&2
    docker logs "$CONTAINER_NAME" | tail -n 40 >&2 || true
    exit 1
}

seed_directory() {
    if [[ ! -f "$SEED_FILE" ]]; then
        echo "Error: seed file not found at $SEED_FILE" >&2
        exit 1
    fi

    make_secret_dir
    local pw_file="$SECRET_DIR/pw"
    printf '%s' "$ADMIN_PASSWORD" > "$pw_file"
    chmod 600 "$pw_file"

    if LDAPNOINIT=1 ldapsearch -H "$LDAP_URL" -x -D "$BIND_DN" -y "$pw_file" -LLL \
        -b "ou=People,${BASE_DN}" -s base "(objectClass=*)" dn >/dev/null 2>&1; then
        echo "Seed data is already loaded in ${BASE_DN}."
    else
        echo "Loading fixtures/seed.ldif..."
        LDAPNOINIT=1 ldapmodify -a -H "$LDAP_URL" -x -D "$BIND_DN" -y "$pw_file" -f "$SEED_FILE" >/dev/null
        echo "Loaded fixtures/seed.ldif."
    fi

    local people_count groups_count bulk_count
    people_count="$(LDAPNOINIT=1 ldapsearch -H "$LDAP_URL" -x -D "$BIND_DN" -y "$pw_file" -LLL \
        -b "ou=People,${BASE_DN}" -s one "(objectClass=*)" 1.1 | grep -c '^dn:' || true)"
    groups_count="$(LDAPNOINIT=1 ldapsearch -H "$LDAP_URL" -x -D "$BIND_DN" -y "$pw_file" -LLL \
        -b "ou=Groups,${BASE_DN}" -s one "(objectClass=*)" 1.1 | grep -c '^dn:' || true)"
    bulk_count="$(LDAPNOINIT=1 ldapsearch -H "$LDAP_URL" -x -D "$BIND_DN" -y "$pw_file" -LLL \
        -b "ou=Bulk,${BASE_DN}" -s one -E pr=500/noprompt "(objectClass=*)" 1.1 | grep -c '^dn:' || true)"

    echo "Verified seed tree: ou=People (${people_count} entries), ou=Groups (${groups_count} entries), ou=Bulk (${bulk_count} entries)."
}

generate_tls_certs() {
    local cert_dir="$1"
    mkdir -p "$cert_dir"

    cat > "$cert_dir/ca.cnf" <<'EOF'
[req]
distinguished_name = dn
x509_extensions = v3_ca
prompt = no

[dn]
O = Example Inc.
CN = LDAPeek Local Test CA

[v3_ca]
subjectKeyIdentifier = hash
authorityKeyIdentifier = keyid:always,issuer
basicConstraints = critical, CA:true
keyUsage = critical, keyCertSign, cRLSign
EOF

    cat > "$cert_dir/server.cnf" <<'EOF'
[req]
distinguished_name = dn
prompt = no

[dn]
O = Example Inc.
CN = 127.0.0.1
EOF

    cat > "$cert_dir/server_ext.cnf" <<'EOF'
basicConstraints = critical, CA:false
keyUsage = critical, digitalSignature, keyEncipherment
extendedKeyUsage = serverAuth
subjectAltName = DNS:localhost, IP:127.0.0.1
EOF

    openssl req -x509 -newkey rsa:2048 -nodes -sha256 -days 365 \
        -keyout "$cert_dir/ca.key" \
        -out "$cert_dir/ca.crt" \
        -config "$cert_dir/ca.cnf" >/dev/null 2>&1

    openssl req -newkey rsa:2048 -nodes -sha256 \
        -keyout "$cert_dir/ldap.key" \
        -out "$cert_dir/ldap.csr" \
        -config "$cert_dir/server.cnf" >/dev/null 2>&1

    openssl x509 -req -sha256 -days 365 \
        -in "$cert_dir/ldap.csr" \
        -CA "$cert_dir/ca.crt" \
        -CAkey "$cert_dir/ca.key" \
        -CAcreateserial \
        -out "$cert_dir/ldap.crt" \
        -extfile "$cert_dir/server_ext.cnf" >/dev/null 2>&1
}

start_server() {
    require_docker
    require_ldap_tools

    if docker ps -a --format '{{.Names}}' | grep -Fxq "$CONTAINER_NAME"; then
        if ! docker ps --format '{{.Names}}' | grep -Fxq "$CONTAINER_NAME"; then
            echo "Starting existing container ${CONTAINER_NAME}..."
            docker start "$CONTAINER_NAME" >/dev/null
        else
            echo "Container ${CONTAINER_NAME} is already running."
        fi
    else
        make_secret_dir
        local env_file="$SECRET_DIR/docker.env"
        cat > "$env_file" <<EOF
LDAP_ORGANISATION=Example Inc.
LDAP_DOMAIN=example.com
LDAP_ADMIN_PASSWORD=${ADMIN_PASSWORD}
LDAP_TLS_CRT_FILENAME=ldap.crt
LDAP_TLS_KEY_FILENAME=ldap.key
LDAP_TLS_CA_CRT_FILENAME=ca.crt
LDAP_TLS_VERIFY_CLIENT=never
EOF
        chmod 600 "$env_file"

        local cert_dir="$SECRET_DIR/certs"
        generate_tls_certs "$cert_dir"

        echo "Starting ${IMAGE} as ${CONTAINER_NAME}..."
        docker create \
            --name "$CONTAINER_NAME" \
            --hostname localhost \
            -p "${BIND_HOST}:${LDAP_PORT}:389" \
            -p "${BIND_HOST}:${LDAPS_PORT}:636" \
            --env-file "$env_file" \
            "$IMAGE" --copy-service >/dev/null

        docker cp "$cert_dir/ca.crt" "${CONTAINER_NAME}:/container/service/slapd/assets/certs/ca.crt"
        docker cp "$cert_dir/ldap.crt" "${CONTAINER_NAME}:/container/service/slapd/assets/certs/ldap.crt"
        docker cp "$cert_dir/ldap.key" "${CONTAINER_NAME}:/container/service/slapd/assets/certs/ldap.key"
        docker start "$CONTAINER_NAME" >/dev/null
    fi

    wait_for_ldap
    seed_directory

    cat <<EOF

Local OpenLDAP test server is ready:
  Container : ${CONTAINER_NAME}
  LDAP URL  : ${LDAP_URL}
  LDAPS URL : ${LDAPS_URL}
  Base DN   : ${BASE_DN}
  Bind DN   : ${BIND_DN}
  Password  : value from \$LDAP_TEST_PASSWORD (defaults to container default)
  Export CA : ./scripts/dev-ldap.sh ca /tmp/ldapeek-dev-ca.crt
  Stop      : ./scripts/dev-ldap.sh stop
EOF
}

stop_server() {
    require_docker
    if docker ps -a --format '{{.Names}}' | grep -Fxq "$CONTAINER_NAME"; then
        docker rm -f "$CONTAINER_NAME" >/dev/null
        echo "Stopped and removed ${CONTAINER_NAME}."
    else
        echo "Container ${CONTAINER_NAME} is not present."
    fi
}

status_server() {
    require_docker
    if docker ps --format '{{.Names}}' | grep -Fxq "$CONTAINER_NAME"; then
        echo "Container ${CONTAINER_NAME} is running (${LDAP_URL}, ${LDAPS_URL})."
    elif docker ps -a --format '{{.Names}}' | grep -Fxq "$CONTAINER_NAME"; then
        echo "Container ${CONTAINER_NAME} exists but is stopped."
    else
        echo "Container ${CONTAINER_NAME} is not created."
    fi
}

export_ca() {
    require_docker
    local dest="${1:-}"
    if ! docker ps --format '{{.Names}}' | grep -Fxq "$CONTAINER_NAME"; then
        echo "Error: container ${CONTAINER_NAME} is not running." >&2
        exit 1
    fi
    if [[ -n "$dest" ]]; then
        docker exec "$CONTAINER_NAME" cat /container/service/slapd/assets/certs/ca.crt > "$dest"
        echo "Wrote CA certificate to $dest"
    else
        docker exec "$CONTAINER_NAME" cat /container/service/slapd/assets/certs/ca.crt
    fi
}

case "$ACTION" in
    start)
        start_server
        ;;
    stop)
        stop_server
        ;;
    reset)
        stop_server
        start_server
        ;;
    status)
        status_server
        ;;
    ca)
        export_ca "${2:-}"
        ;;
    *)
        echo "Usage: $0 [start|stop|reset|status|ca [output-path]]" >&2
        exit 1
        ;;
esac
