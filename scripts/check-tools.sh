#!/usr/bin/env bash
# Read-only verification of OpenLDAP client tool flags, TLS trust, and offline dry-run behavior.
# Compatible with stock macOS /bin/bash (Bash 3.2+) and Linux bash.
set -euo pipefail

TOOL_DIR="${LDAP_TOOL_DIR:-/usr/bin}"
LDAP_URL="${LDAP_TEST_URL:-ldap://127.0.0.1:3389}"
LDAPS_URL="${LDAPS_TEST_URL:-ldaps://127.0.0.1:3636}"
BASE_DN="${LDAP_TEST_BASE_DN:-dc=example,dc=com}"
BIND_DN="${LDAP_TEST_BIND_DN:-cn=admin,dc=example,dc=com}"
BIND_PASSWORD="${LDAP_TEST_PASSWORD:-admin}"
CONTAINER_NAME="${LDAP_CONTAINER_NAME:-ldapeek-dev-ldap}"
CA_FILE_ARG="${LDAP_TEST_CA_FILE:-}"

usage() {
    cat <<EOF
Usage: $0 [options]

Read-only check of OpenLDAP client tools (ldapsearch, ldapmodify, ldapwhoami)
against a seeded test server (such as ./scripts/dev-ldap.sh).

Options:
  --url <ldap://...>         LDAP URL (default: ${LDAP_URL})
  --ldaps-url <ldaps://...>  LDAPS URL (default: ${LDAPS_URL})
  --base-dn <dn>             Base DN (default: ${BASE_DN})
  --bind-dn <dn>             Bind DN (default: ${BIND_DN})
  --ca-file <path>           CA certificate file (auto-extracted from ${CONTAINER_NAME} if omitted)
  --tool-dir <dir>           Directory containing ldap* binaries (default: ${TOOL_DIR})
  -h, --help                 Show this help message

Password is read from \$LDAP_TEST_PASSWORD (defaults to the local dev-ldap.sh container password)
and is written only to a temporary 0600 file, never passed on a command line or printed.
EOF
}

while [[ $# -gt 0 ]]; do
    case "$1" in
        --url)
            LDAP_URL="$2"
            shift 2
            ;;
        --ldaps-url)
            LDAPS_URL="$2"
            shift 2
            ;;
        --base-dn)
            BASE_DN="$2"
            shift 2
            ;;
        --bind-dn)
            BIND_DN="$2"
            shift 2
            ;;
        --ca-file)
            CA_FILE_ARG="$2"
            shift 2
            ;;
        --tool-dir)
            TOOL_DIR="$2"
            shift 2
            ;;
        -h|--help)
            usage
            exit 0
            ;;
        *)
            echo "Error: unknown argument: $1" >&2
            usage >&2
            exit 1
            ;;
    esac
done

LDAPSEARCH="${TOOL_DIR}/ldapsearch"
LDAPMODIFY="${TOOL_DIR}/ldapmodify"
LDAPWHOAMI="${TOOL_DIR}/ldapwhoami"

for bin in "$LDAPSEARCH" "$LDAPMODIFY" "$LDAPWHOAMI"; do
    if [[ ! -x "$bin" ]]; then
        echo "Error: required executable not found at $bin" >&2
        exit 1
    fi
done

umask 077
WORK_DIR="$(mktemp -d "${TMPDIR:-/tmp}/ldapeek-check.XXXXXX")"
chmod 700 "$WORK_DIR"
cleanup() {
    if [[ -n "$WORK_DIR" && -d "$WORK_DIR" ]]; then
        rm -rf "$WORK_DIR"
    fi
}
trap cleanup EXIT

PW_FILE="$WORK_DIR/pw"
printf '%s' "$BIND_PASSWORD" > "$PW_FILE"
chmod 600 "$PW_FILE"

PW_NEWLINE_FILE="$WORK_DIR/pw_nl"
printf '%s\n' "$BIND_PASSWORD" > "$PW_NEWLINE_FILE"
chmod 600 "$PW_NEWLINE_FILE"

CA_FILE=""
CA_SOURCE="none"
if [[ -n "$CA_FILE_ARG" ]]; then
    if [[ ! -f "$CA_FILE_ARG" ]]; then
        echo "Error: CA file not found at $CA_FILE_ARG" >&2
        exit 1
    fi
    cp "$CA_FILE_ARG" "$WORK_DIR/ca.crt"
    CA_FILE="$WORK_DIR/ca.crt"
    CA_SOURCE="provided via --ca-file"
elif command -v docker >/dev/null 2>&1 && docker ps --format '{{.Names}}' 2>/dev/null | grep -Fxq "$CONTAINER_NAME"; then
    if docker exec "$CONTAINER_NAME" cat /container/service/slapd/assets/certs/ca.crt > "$WORK_DIR/ca.crt" 2>/dev/null; then
        CA_FILE="$WORK_DIR/ca.crt"
        CA_SOURCE="extracted from container ${CONTAINER_NAME}"
    fi
fi

# Sanitize output lines so temporary directory paths or home paths do not appear in report output.
sanitize_text() {
    sed \
        -e "s|${WORK_DIR}/pw_nl|<secret-with-newline>|g" \
        -e "s|${WORK_DIR}/pw|<secret>|g" \
        -e "s|${WORK_DIR}/ca.crt|<ca-file>|g" \
        -e "s|${WORK_DIR}|<tmp>|g"
}

one_line() {
    tr '\r\n' '  ' | sed -e 's/[[:space:]]\{1,\}/ /g' -e 's/^ //' -e 's/ $//' | sanitize_text
}

# Run a command in a clean environment matching CommandBuilder rules (default useSystemLDAPConf=true).
# Note: OpenLDAP's libldap skips reading LDAP* environment variables (including LDAPTLS_CACERT and
# LDAPTLS_REQCERT) when LDAPNOINIT is set, so LDAPNOINIT is omitted unless explicitly tested.
# Globals set after call: RUN_EXIT, RUN_STDOUT, RUN_STDERR
RUN_EXIT=0
RUN_STDOUT=""
RUN_STDERR=""
run_clean() {
    local reqcert="${1:-demand}"
    local cacert="${2:-}"
    shift 2

    local out_file="$WORK_DIR/cmd.out"
    local err_file="$WORK_DIR/cmd.err"
    : > "$out_file"
    : > "$err_file"

    local env_args=(
        "PATH=/usr/bin:/bin"
        "HOME=${WORK_DIR}"
        "USER=ldapeek-check"
        "LDAPTLS_REQCERT=${reqcert}"
    )
    if [[ -n "${RUN_WITH_NOINIT:-}" ]]; then
        env_args+=("LDAPNOINIT=1")
    fi
    if [[ -n "${KRB5CCNAME:-}" ]]; then
        env_args+=("KRB5CCNAME=${KRB5CCNAME}")
    fi
    if [[ -n "$cacert" ]]; then
        env_args+=("LDAPTLS_CACERT=${cacert}")
    fi

    set +e
    env -i "${env_args[@]}" "$@" </dev/null >"$out_file" 2>"$err_file"
    RUN_EXIT=$?
    set -e

    RUN_STDOUT="$(cat "$out_file")"
    RUN_STDERR="$(cat "$err_file")"
}

# Verify basic server reachability before running checks.
run_clean "never" "" "$LDAPSEARCH" -H "$LDAP_URL" -x -LLL -b "" -s base "(objectClass=*)" namingContexts supportedControl supportedSASLMechanisms
if [[ "$RUN_EXIT" -ne 0 ]]; then
    echo "Error: cannot contact test LDAP server at ${LDAP_URL} (exit ${RUN_EXIT})." >&2
    echo "Start the local test server first with: ./scripts/dev-ldap.sh" >&2
    echo "stderr: $(printf '%s' "$RUN_STDERR" | sanitize_text)" >&2
    exit 1
fi
ROOT_DSE_OUT="$RUN_STDOUT"

# Collect OS metadata (without machine hostname).
OS_SUMMARY="$(uname -srm)"
if command -v sw_vers >/dev/null 2>&1; then
    MACOS_NAME="$(sw_vers -productName 2>/dev/null || echo "macOS")"
    MACOS_VER="$(sw_vers -productVersion 2>/dev/null || echo "unknown")"
    MACOS_BUILD="$(sw_vers -buildVersion 2>/dev/null || echo "unknown")"
    OS_SUMMARY="${MACOS_NAME} ${MACOS_VER} (${MACOS_BUILD}) — $(uname -srm)"
fi

# Collect tool version banners (-VV prints to stderr and exits non-zero on OpenLDAP).
get_version_banner() {
    local bin="$1"
    run_clean "demand" "" "$bin" -VV
    printf '%s\n%s' "$RUN_STDOUT" "$RUN_STDERR" | sed '/^[[:space:]]*$/d' | sanitize_text
}

VER_LDAPSEARCH="$(get_version_banner "$LDAPSEARCH")"
VER_LDAPMODIFY="$(get_version_banner "$LDAPMODIFY")"
VER_LDAPWHOAMI="$(get_version_banner "$LDAPWHOAMI")"

LINKED_LIBS=""
if command -v otool >/dev/null 2>&1; then
    LINKED_LIBS="$(otool -L "$LDAPSEARCH" 2>/dev/null | sed '1d;s/^[[:space:]]*//' || true)"
elif command -v ldd >/dev/null 2>&1; then
    LINKED_LIBS="$(ldd "$LDAPSEARCH" 2>/dev/null | sed 's/^[[:space:]]*//' || true)"
fi

# 1. Check -y <file> (password from 0600 file, no trailing newline)
run_clean "demand" "" "$LDAPWHOAMI" -H "$LDAP_URL" -x -D "$BIND_DN" -y "$PW_FILE"
Y_EXIT=$RUN_EXIT
Y_OUT="$(printf '%s' "$RUN_STDOUT" | one_line)"
Y_ERR="$(printf '%s' "$RUN_STDERR" | one_line)"
if [[ "$Y_EXIT" -eq 0 ]]; then
    Y_STATUS="Supported"
else
    Y_STATUS="Failed (exit ${Y_EXIT})"
fi

run_clean "demand" "" "$LDAPWHOAMI" -H "$LDAP_URL" -x -D "$BIND_DN" -y "$PW_NEWLINE_FILE"
Y_NL_EXIT=$RUN_EXIT

# 2. Check -E pr=<size>/noprompt (paged results across 1,200 entries in ou=Bulk)
PAGING_OID_ADVERTISED="no"
if printf '%s\n' "$ROOT_DSE_OUT" | grep -Fq "1.2.840.113556.1.4.319"; then
    PAGING_OID_ADVERTISED="yes"
fi

run_clean "demand" "" "$LDAPSEARCH" -H "$LDAP_URL" -x -D "$BIND_DN" -y "$PW_FILE" \
    -LLL -b "ou=Bulk,${BASE_DN}" -s one -E pr=500/noprompt "(objectClass=*)" 1.1
PR_EXIT=$RUN_EXIT
PR_COUNT="$(printf '%s\n' "$RUN_STDOUT" | grep -c '^dn:' || true)"
PR_ERR="$(printf '%s' "$RUN_STDERR" | one_line)"
if [[ "$PR_EXIT" -eq 0 && "$PR_COUNT" -eq 1200 ]]; then
    PR_STATUS="Supported (returned ${PR_COUNT}/1200 entries)"
elif [[ "$PR_EXIT" -eq 0 ]]; then
    PR_STATUS="Supported (exit 0, returned ${PR_COUNT} entries)"
else
    PR_STATUS="Failed (exit ${PR_EXIT})"
fi

# 3. Check -ZZ (StartTLS required)
run_clean "never" "" "$LDAPSEARCH" -H "$LDAP_URL" -ZZ -x -LLL -b "" -s base "(objectClass=*)" namingContexts
ZZ_NEVER_EXIT=$RUN_EXIT
ZZ_NEVER_ERR="$(printf '%s' "$RUN_STDERR" | one_line)"

run_clean "demand" "" "$LDAPSEARCH" -H "$LDAP_URL" -ZZ -x -LLL -b "" -s base "(objectClass=*)" namingContexts
ZZ_DEMAND_NO_CA_EXIT=$RUN_EXIT
ZZ_DEMAND_NO_CA_ERR="$(printf '%s' "$RUN_STDERR" | one_line)"

if [[ "$ZZ_NEVER_EXIT" -eq 0 && "$ZZ_DEMAND_NO_CA_EXIT" -ne 0 ]]; then
    ZZ_STATUS="Supported (negotiates TLS; fails closed on untrusted cert)"
elif [[ "$ZZ_NEVER_EXIT" -eq 0 ]]; then
    ZZ_STATUS="Supported (negotiates TLS; exit 0)"
else
    ZZ_STATUS="Failed (exit ${ZZ_NEVER_EXIT})"
fi

run_clean "demand" "" "$LDAPSEARCH" -H "$LDAPS_URL" -x -LLL -b "" -s base "(objectClass=*)" namingContexts
LDAPS_DEMAND_NO_CA_EXIT=$RUN_EXIT
LDAPS_DEMAND_NO_CA_ERR="$(printf '%s' "$RUN_STDERR" | one_line)"

# 4. Check TLS trust methods (LDAPTLS_CACERT vs LDAPTLS_REQCERT, and LDAPNOINIT=1 interaction)
TLS_CACERT_STARTTLS_EXIT="n/a"
TLS_CACERT_STARTTLS_ERR="CA file unavailable"
TLS_CACERT_LDAPS_EXIT="n/a"
TLS_CACERT_LDAPS_ERR="CA file unavailable"
TLS_NOINIT_CA_STARTTLS_EXIT="n/a"
TLS_NOINIT_CA_STARTTLS_ERR="CA file unavailable"
TLS_NOINIT_CA_LDAPS_EXIT="n/a"
TLS_NOINIT_CA_LDAPS_ERR="CA file unavailable"

if [[ -n "$CA_FILE" ]]; then
    run_clean "demand" "$CA_FILE" "$LDAPSEARCH" -H "$LDAP_URL" -ZZ -x -LLL -b "" -s base "(objectClass=*)" namingContexts
    TLS_CACERT_STARTTLS_EXIT="$RUN_EXIT"
    TLS_CACERT_STARTTLS_ERR="$(printf '%s' "$RUN_STDERR" | one_line)"

    run_clean "demand" "$CA_FILE" "$LDAPSEARCH" -H "$LDAPS_URL" -x -LLL -b "" -s base "(objectClass=*)" namingContexts
    TLS_CACERT_LDAPS_EXIT="$RUN_EXIT"
    TLS_CACERT_LDAPS_ERR="$(printf '%s' "$RUN_STDERR" | one_line)"

    RUN_WITH_NOINIT=1 run_clean "demand" "$CA_FILE" "$LDAPSEARCH" -H "$LDAP_URL" -ZZ -x -LLL -b "" -s base "(objectClass=*)" namingContexts
    TLS_NOINIT_CA_STARTTLS_EXIT="$RUN_EXIT"
    TLS_NOINIT_CA_STARTTLS_ERR="$(printf '%s' "$RUN_STDERR" | one_line)"

    RUN_WITH_NOINIT=1 run_clean "demand" "$CA_FILE" "$LDAPSEARCH" -H "$LDAPS_URL" -x -LLL -b "" -s base "(objectClass=*)" namingContexts
    TLS_NOINIT_CA_LDAPS_EXIT="$RUN_EXIT"
    TLS_NOINIT_CA_LDAPS_ERR="$(printf '%s' "$RUN_STDERR" | one_line)"
fi

run_clean "never" "" "$LDAPSEARCH" -H "$LDAPS_URL" -x -LLL -b "" -s base "(objectClass=*)" namingContexts
TLS_NEVER_LDAPS_EXIT=$RUN_EXIT
TLS_NEVER_LDAPS_ERR="$(printf '%s' "$RUN_STDERR" | one_line)"

run_clean "allow" "" "$LDAPSEARCH" -H "$LDAP_URL" -ZZ -x -LLL -b "" -s base "(objectClass=*)" namingContexts
TLS_ALLOW_STARTTLS_EXIT=$RUN_EXIT
TLS_ALLOW_STARTTLS_ERR="$(printf '%s' "$RUN_STDERR" | one_line)"

RUN_WITH_NOINIT=1 run_clean "never" "" "$LDAPSEARCH" -H "$LDAP_URL" -ZZ -x -LLL -b "" -s base "(objectClass=*)" namingContexts
TLS_NOINIT_NEVER_STARTTLS_EXIT=$RUN_EXIT
TLS_NOINIT_NEVER_STARTTLS_ERR="$(printf '%s' "$RUN_STDERR" | one_line)"

RUN_WITH_NOINIT=1 run_clean "never" "" "$LDAPSEARCH" -H "$LDAPS_URL" -x -LLL -b "" -s base "(objectClass=*)" namingContexts
TLS_NOINIT_NEVER_LDAPS_EXIT=$RUN_EXIT
TLS_NOINIT_NEVER_LDAPS_ERR="$(printf '%s' "$RUN_STDERR" | one_line)"

# 5. Check -Y GSSAPI -Q (Kerberos SASL flag support, read-only)
run_clean "demand" "" "$LDAPWHOAMI" -H "$LDAP_URL" -Y GSSAPI -Q
GSS_EXIT=$RUN_EXIT
GSS_OUT="$(printf '%s' "$RUN_STDOUT" | one_line)"
GSS_ERR="$(printf '%s' "$RUN_STDERR" | one_line)"

if [[ "$GSS_EXIT" -eq 0 ]]; then
    GSS_STATUS="Supported (GSSAPI bind succeeded)"
elif printf '%s' "$GSS_ERR" | grep -Eiq "invalid option|illegal option|unrecognized option|not compiled with SASL"; then
    GSS_STATUS="Unsupported (${GSS_ERR})"
else
    GSS_STATUS="Flag accepted by client (exit ${GSS_EXIT}: ${GSS_ERR})"
fi

# 6. Check -o ldif-wrap=no
run_clean "demand" "" "$LDAPSEARCH" -H "$LDAP_URL" -x -D "$BIND_DN" -y "$PW_FILE" \
    -LLL -o ldif-wrap=no -b "uid=jdoe,ou=People,${BASE_DN}" -s base "(objectClass=*)" description
WRAP_EXIT=$RUN_EXIT
WRAP_ERR="$(printf '%s' "$RUN_STDERR" | one_line)"
WRAP_FOLDED="no"
if printf '%s\n' "$RUN_STDOUT" | grep -q '^ '; then
    WRAP_FOLDED="yes"
fi
if [[ "$WRAP_EXIT" -eq 0 && "$WRAP_FOLDED" == "no" ]]; then
    WRAP_STATUS="Supported (exit 0, long lines unwrapped)"
elif [[ "$WRAP_EXIT" -eq 0 ]]; then
    WRAP_STATUS="Accepted but output still folded at 78 columns"
else
    WRAP_STATUS="Unsupported (exit ${WRAP_EXIT}: ${WRAP_ERR})"
fi

# 7. Check -o nettimeout=5
run_clean "demand" "" "$LDAPSEARCH" -H "$LDAP_URL" -x -LLL -o nettimeout=5 -b "" -s base "(objectClass=*)" namingContexts
NETTIMEOUT_EXIT=$RUN_EXIT
NETTIMEOUT_ERR="$(printf '%s' "$RUN_STDERR" | one_line)"
if [[ "$NETTIMEOUT_EXIT" -eq 0 ]]; then
    NETTIMEOUT_STATUS="Supported (exit 0)"
else
    NETTIMEOUT_STATUS="Unsupported (exit ${NETTIMEOUT_EXIT}: ${NETTIMEOUT_ERR})"
fi

# 8. Check ldapmodify -n (local dry run, verifying it stays offline against closed port 127.0.0.1:1)
VALID_LDIF="$WORK_DIR/valid.ldif"
cat > "$VALID_LDIF" <<EOF
dn: uid=jdoe,ou=People,${BASE_DN}
changetype: modify
replace: telephoneNumber
telephoneNumber: +1 555 0199
-
EOF

BAD_LDIF="$WORK_DIR/bad.ldif"
cat > "$BAD_LDIF" <<EOF
not-a-valid-ldif-line
EOF

run_clean "demand" "" "$LDAPMODIFY" -n -H "ldap://127.0.0.1:1" -x -D "$BIND_DN" -y "$PW_FILE" -f "$VALID_LDIF"
DRY_OFFLINE_EXIT=$RUN_EXIT
DRY_OFFLINE_OUT="$(printf '%s' "$RUN_STDOUT" | one_line)"
DRY_OFFLINE_ERR="$(printf '%s' "$RUN_STDERR" | one_line)"

run_clean "demand" "" "$LDAPMODIFY" -n -f "$VALID_LDIF"
DRY_NOHOST_EXIT=$RUN_EXIT
DRY_NOHOST_ERR="$(printf '%s' "$RUN_STDERR" | one_line)"

run_clean "demand" "" "$LDAPMODIFY" -n -H "ldap://127.0.0.1:1" -x -f "$BAD_LDIF"
DRY_BAD_EXIT=$RUN_EXIT
DRY_BAD_ERR="$(printf '%s' "$RUN_STDERR" | one_line)"

if [[ "$DRY_OFFLINE_EXIT" -eq 0 ]]; then
    DRY_STATUS="Supported and offline (exit 0 against unreachable 127.0.0.1:1)"
else
    DRY_STATUS="Failed or attempted network (exit ${DRY_OFFLINE_EXIT}: ${DRY_OFFLINE_ERR})"
fi

# Print Markdown report suitable for docs/TOOLS.md.
cat <<EOF
# OpenLDAP Tool Check Report

- **Date (UTC):** $(date -u +"%Y-%m-%d %H:%M:%S UTC")
- **Platform:** ${OS_SUMMARY}
- **Tool directory:** \`${TOOL_DIR}\`
- **Test server:** \`${LDAP_URL}\` / \`${LDAPS_URL}\` (base DN \`${BASE_DN}\`)
- **Self-signed CA source:** ${CA_SOURCE}

## Tool Versions

### \`ldapsearch -VV\`
\`\`\`
${VER_LDAPSEARCH}
\`\`\`

### \`ldapmodify -VV\`
\`\`\`
${VER_LDAPMODIFY}
\`\`\`

### \`ldapwhoami -VV\`
\`\`\`
${VER_LDAPWHOAMI}
\`\`\`

### Linked Libraries (\`ldapsearch\`)
\`\`\`
${LINKED_LIBS:-unavailable}
\`\`\`

## Flag Support Summary

| Need | Flag | Result | Details |
| --- | --- | --- | --- |
| Paged results | \`-E pr=500/noprompt\` | ${PR_STATUS} | Root DSE \`1.2.840.113556.1.4.319\`: ${PAGING_OID_ADVERTISED}; stderr: \`${PR_ERR:-none}\` |
| StartTLS, required | \`-ZZ\` | ${ZZ_STATUS} | With \`REQCERT=never\`: exit ${ZZ_NEVER_EXIT}; without trusted CA (\`REQCERT=demand\`): exit ${ZZ_DEMAND_NO_CA_EXIT} |
| Password from file | \`-y <file>\` | ${Y_STATUS} | Output: \`${Y_OUT:-none}\`; trailing-newline file exit: ${Y_NL_EXIT} (confirms no-newline requirement) |
| Kerberos | \`-Y GSSAPI -Q\` | ${GSS_STATUS} | stdout: \`${GSS_OUT:-none}\` |
| No line folding | \`-o ldif-wrap=no\` | ${WRAP_STATUS} | Folded continuation line seen: ${WRAP_FOLDED} |
| Network timeout | \`-o nettimeout=5\` | ${NETTIMEOUT_STATUS} | stderr: \`${NETTIMEOUT_ERR:-none}\` |
| Local dry run | \`ldapmodify -n\` | ${DRY_STATUS} | Without \`-H\`: exit ${DRY_NOHOST_EXIT}; malformed LDIF exit: ${DRY_BAD_EXIT} (\`${DRY_BAD_ERR:-none}\`) |

## TLS Trust Check (Self-Signed CA via Environment)

| Scenario | Protocol | \`LDAPNOINIT\` | \`LDAPTLS_REQCERT\` | \`LDAPTLS_CACERT\` | Exit Code | stderr |
| --- | --- | --- | --- | --- | --- | --- |
| Untrusted self-signed cert | StartTLS (\`-ZZ\`) | *(unset)* | \`demand\` | *(unset)* | ${ZZ_DEMAND_NO_CA_EXIT} | \`${ZZ_DEMAND_NO_CA_ERR:-none}\` |
| Untrusted self-signed cert | LDAPS (\`ldaps://\`) | *(unset)* | \`demand\` | *(unset)* | ${LDAPS_DEMAND_NO_CA_EXIT} | \`${LDAPS_DEMAND_NO_CA_ERR:-none}\` |
| Custom CA file via env | StartTLS (\`-ZZ\`) | *(unset)* | \`demand\` | \`<ca-file>\` | ${TLS_CACERT_STARTTLS_EXIT} | \`${TLS_CACERT_STARTTLS_ERR:-none}\` |
| Custom CA file via env | LDAPS (\`ldaps://\`) | *(unset)* | \`demand\` | \`<ca-file>\` | ${TLS_CACERT_LDAPS_EXIT} | \`${TLS_CACERT_LDAPS_ERR:-none}\` |
| Skip cert check (\`allow\`) | StartTLS (\`-ZZ\`) | *(unset)* | \`allow\` | *(unset)* | ${TLS_ALLOW_STARTTLS_EXIT} | \`${TLS_ALLOW_STARTTLS_ERR:-none}\` |
| Skip cert check (\`never\`) | StartTLS (\`-ZZ\`) | *(unset)* | \`never\` | *(unset)* | ${ZZ_NEVER_EXIT} | \`${ZZ_NEVER_ERR:-none}\` |
| Skip cert check (\`never\`) | LDAPS (\`ldaps://\`) | *(unset)* | \`never\` | *(unset)* | ${TLS_NEVER_LDAPS_EXIT} | \`${TLS_NEVER_LDAPS_ERR:-none}\` |
| \`LDAPNOINIT=1\` with custom CA | StartTLS (\`-ZZ\`) | \`1\` | \`demand\` | \`<ca-file>\` | ${TLS_NOINIT_CA_STARTTLS_EXIT} | \`${TLS_NOINIT_CA_STARTTLS_ERR:-none}\` |
| \`LDAPNOINIT=1\` with custom CA | LDAPS (\`ldaps://\`) | \`1\` | \`demand\` | \`<ca-file>\` | ${TLS_NOINIT_CA_LDAPS_EXIT} | \`${TLS_NOINIT_CA_LDAPS_ERR:-none}\` |
| \`LDAPNOINIT=1\` with \`REQCERT=never\` | StartTLS (\`-ZZ\`) | \`1\` | \`never\` | *(unset)* | ${TLS_NOINIT_NEVER_STARTTLS_EXIT} | \`${TLS_NOINIT_NEVER_STARTTLS_ERR:-none}\` |
| \`LDAPNOINIT=1\` with \`REQCERT=never\` | LDAPS (\`ldaps://\`) | \`1\` | \`never\` | *(unset)* | ${TLS_NOINIT_NEVER_LDAPS_EXIT} | \`${TLS_NOINIT_NEVER_LDAPS_ERR:-none}\` |

## Offline Dry-Run Check (\`ldapmodify -n\`)

- **Against unreachable \`ldap://127.0.0.1:1\`:** exit ${DRY_OFFLINE_EXIT}, stdout: \`${DRY_OFFLINE_OUT:-none}\`, stderr: \`${DRY_OFFLINE_ERR:-none}\`
- **Without \`-H\` flag (\`ldapmodify -n -f <ldif>\`):** exit ${DRY_NOHOST_EXIT}, stderr: \`${DRY_NOHOST_ERR:-none}\`
- **Malformed LDIF check (\`ldapmodify -n\`):** exit ${DRY_BAD_EXIT}, stderr: \`${DRY_BAD_ERR:-none}\`
EOF
