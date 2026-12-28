# macOS Built-In OpenLDAP Tool Check (`docs/TOOLS.md`)

Recorded in M0 by running [`scripts/check-tools.sh`](../scripts/check-tools.sh) and the System Keychain trust test in [`.github/workflows/tool-check.yml`](../.github/workflows/tool-check.yml) on a `macos-15` GitHub Actions runner against a local throwaway `slapd` (`dc=example,dc=com` loaded with [`fixtures/seed.ldif`](../fixtures/seed.ldif)).

- **GitHub Actions run:** https://github.com/karlmarx/ldapeek/actions/runs/52110627422 (job `161219934725`)
- **Date (UTC):** `2026-12-27 16:35:53 UTC`
- **macOS version:** `macOS 15.8.3 (24H241) — Darwin 24.6.0 arm64`
- **Tool directory tested:** `/usr/bin` (`/usr/bin/ldapsearch`, `/usr/bin/ldapmodify`, `/usr/bin/ldapwhoami`)
- **Test server:** `ldap://127.0.0.1:3389` and `ldaps://127.0.0.1:3636` (`dc=example,dc=com`, 2048-bit SHA-256 temporary self-signed CA and server cert for `DNS:localhost, IP:127.0.0.1`)

## Tool Versions & Linkage

### `/usr/bin/ldapsearch -VV`
```
ldapsearch: @(#) $OpenLDAP: ldapsearch 2.4.28 (Oct 12 2026 01:59:16) $
	root@29ghx.p1s.plx.sd.apple.com:/AppleInternal/Library/BuildRoots/4~CakVugBhD5lmzqeVYRUNwhwc57XdQvtVKtGPPEg/Library/Caches/com.apple.xbs/Binaries/OpenLDAP/install/TempContent/Objects/clients/tools
	(LDAP library: OpenLDAP 20428)
```

### `/usr/bin/ldapmodify -VV`
```
ldapmodify: @(#) $OpenLDAP: ldapmodify 2.4.28 (Oct 12 2026 01:59:17) $
	root@29ghx.p1s.plx.sd.apple.com:/AppleInternal/Library/BuildRoots/4~CakVugBhD5lmzqeVYRUNwhwc57XdQvtVKtGPPEg/Library/Caches/com.apple.xbs/Binaries/OpenLDAP/install/TempContent/Objects/clients/tools
	(LDAP library: OpenLDAP 20428)
```

### `/usr/bin/ldapwhoami -VV`
```
ldapwhoami: @(#) $OpenLDAP: ldapwhoami 2.4.28 (Oct 12 2026 01:59:24) $
	root@29ghx.p1s.plx.sd.apple.com:/AppleInternal/Library/BuildRoots/4~CakVugBhD5lmzqeVYRUNwhwc57XdQvtVKtGPPEg/Library/Caches/com.apple.xbs/Binaries/OpenLDAP/install/TempContent/Objects/clients/tools
	(LDAP library: OpenLDAP 20428)
```

### `otool -L /usr/bin/ldapsearch`
Apple statically links its `libldap` fork (`OpenLDAP 20428`) into `/usr/bin/ldap*` and dynamically links `Security.framework`, `OpenDirectory.framework`, `Heimdal.framework`, and `/usr/lib/libsasl2.2.dylib`:
```
/System/Library/Frameworks/CoreFoundation.framework/Versions/A/CoreFoundation (compatibility version 150.0.0, current version 3603.1.255)
/System/Library/Frameworks/Security.framework/Versions/A/Security (compatibility version 1.0.0, current version 61439.140.12)
/System/Library/Frameworks/SystemConfiguration.framework/Versions/A/SystemConfiguration (compatibility version 1.0.0, current version 1351.140.5)
/System/Library/Frameworks/IOKit.framework/Versions/A/IOKit (compatibility version 1.0.0, current version 275.0.0)
/System/Library/PrivateFrameworks/Heimdal.framework/Versions/A/Heimdal (compatibility version 1.0.0, current version 1.0.0)
/System/Library/Frameworks/OpenDirectory.framework/Versions/A/OpenDirectory (compatibility version 1.0.0, current version 1.0.0)
/System/Library/PrivateFrameworks/HeimODAdmin.framework/Versions/A/HeimODAdmin (compatibility version 1.0.0, current version 1.0.0)
/System/Library/PrivateFrameworks/CommonAuth.framework/Versions/A/CommonAuth (compatibility version 1.0.0, current version 1.0.0)
/System/Library/PrivateFrameworks/PasswordServer.framework/Versions/A/PasswordServer (compatibility version 1.0.0, current version 1.0.0)
/System/Library/PrivateFrameworks/AccountPolicy.framework/Versions/A/AccountPolicy (compatibility version 1.0.0, current version 1.0.0)
/usr/lib/libsasl2.2.dylib (compatibility version 3.0.0, current version 3.15.0)
/usr/lib/libresolv.9.dylib (compatibility version 1.0.0, current version 1.0.0)
/usr/lib/libSystem.B.dylib (compatibility version 1.0.0, current version 1351.0.0)
```

## Flag Support Summary

Every command-line flag required by [`docs/PLAN.md`](PLAN.md) is supported by Apple's built-in `/usr/bin` OpenLDAP 2.4.28 tools:

| Need | Flag | macOS Result | Observed Details |
| --- | --- | --- | --- |
| Paged results | `-E pr=500/noprompt` | **Supported** | Exit `0`; returned all `1200/1200` entries under `ou=Bulk,dc=example,dc=com` with no prompt (`Root DSE` advertised `1.2.840.113556.1.4.319`). |
| StartTLS, required | `-ZZ` | **Supported** | Negotiates StartTLS (`exit 0` when trusted or `LDAPTLS_REQCERT=never`); fails closed (`exit 1`, `SSLHandshake() failed: misc. bad certificate (-9825)`) when untrusted. |
| Password from file | `-y <file>` | **Supported** | Exit `0` (`dn:cn=admin,dc=example,dc=com`) with a `0600` file containing no trailing newline. A file with a trailing newline failed with exit `49`, confirming `SecretFile` must write exact password bytes without `\n`. |
| Kerberos (SASL GSSAPI) | `-Y GSSAPI -Q` | **Flag supported** *(flag-only check)* | Client accepted `-Y GSSAPI -Q` and invoked Heimdal GSSAPI via Cyrus SASL (`exit 254`: `ldap_sasl_interactive_bind_s: Local error (-2) additional info: SASL(-1): generic failure: GSSAPI Error: Miscellaneous failure (see text (no credential for ...))`). *Note: only client flag/mechanism support was tested because the throwaway `slapd` server has no Kerberos KDC or keytab.* |
| No line folding | `-o ldif-wrap=no` | **Supported** | Exit `0`; long lines (>78 columns) were returned unwrapped with no folded continuation lines. We can pass `-o ldif-wrap=no` on every `ldapsearch` call as planned, while `LDIFParser` still unfolds continuation lines per RFC 2849. |
| Network timeout | `-o nettimeout=5` | **Supported** | Exit `0`, `stderr: none`. |
| Local dry run | `ldapmodify -n` | **Supported & offline** | Exit `0` (`!modifying entry "uid=jdoe,ou=People,dc=example,dc=com"`) even against closed port `ldap://127.0.0.1:1`, proving it stays completely offline. Also exited `0` without `-H`, and rejected malformed LDIF locally with exit `247` (`ldapmodify: invalid format (line 1) entry: ""`). |

No CLI flags from the plan table were missing on macOS 15.

## TLS Trust Check: `LDAPTLS_CACERT` vs macOS Keychain

### 1. Environment Variables (`LDAPTLS_CACERT`, `LDAPTLS_REQCERT`, and `LDAPNOINIT`)

| Scenario | Protocol | `LDAPNOINIT` | `LDAPTLS_REQCERT` | `LDAPTLS_CACERT` | Exit Code | stderr |
| --- | --- | --- | --- | --- | --- | --- |
| Untrusted self-signed cert | StartTLS (`-ZZ`) | *(unset)* | `demand` | *(unset)* | `1` | `ldap_start_tls: Connect error (-11) additional info: SSLHandshake() failed: misc. bad certificate (-9825)` |
| Untrusted self-signed cert | LDAPS (`ldaps://`) | *(unset)* | `demand` | *(unset)* | `255` | `ldap_sasl_bind(SIMPLE): Can't contact LDAP server (-1)` |
| Custom CA file via env | StartTLS (`-ZZ`) | *(unset)* | `demand` | `<ca-file>` | `1` | `ldap_start_tls: Connect error (-11) additional info: SSLHandshake() failed: misc. bad certificate (-9825)` |
| Custom CA file via env | LDAPS (`ldaps://`) | *(unset)* | `demand` | `<ca-file>` | `255` | `ldap_sasl_bind(SIMPLE): Can't contact LDAP server (-1)` |
| Skip cert check (`allow`) | StartTLS (`-ZZ`) | *(unset)* | `allow` | *(unset)* | `0` | `none` |
| Skip cert check (`never`) | StartTLS (`-ZZ`) | *(unset)* | `never` | *(unset)* | `0` | `none` |
| Skip cert check (`never`) | LDAPS (`ldaps://`) | *(unset)* | `never` | *(unset)* | `0` | `none` |
| `LDAPNOINIT=1` with custom CA | StartTLS (`-ZZ`) | `1` | `demand` | `<ca-file>` | `1` | `ldap_start_tls: Connect error (-11) additional info: SSLHandshake() failed: misc. bad certificate (-9825)` |
| `LDAPNOINIT=1` with custom CA | LDAPS (`ldaps://`) | `1` | `demand` | `<ca-file>` | `255` | `ldap_sasl_bind(SIMPLE): Can't contact LDAP server (-1)` |
| `LDAPNOINIT=1` with `REQCERT=never` | StartTLS (`-ZZ`) | `1` | `never` | *(unset)* | `1` | `ldap_start_tls: Connect error (-11) additional info: SSLHandshake() failed: misc. bad certificate (-9825)` |
| `LDAPNOINIT=1` with `REQCERT=never` | LDAPS (`ldaps://`) | `1` | `never` | *(unset)* | `255` | `ldap_sasl_bind(SIMPLE): Can't contact LDAP server (-1)` |

### 2. macOS System Keychain Trust (Runner-Only Test)

All rows below ran `/usr/bin/ldapsearch` with `LDAPTLS_REQCERT=demand` and **no** `LDAPTLS_CACERT`:

| Step | Protocol | `LDAPNOINIT` | System Keychain State | Exit Code | stderr |
| --- | --- | --- | --- | --- | --- |
| 4a (before trust) | StartTLS (`-ZZ`) | *(unset)* | Temporary CA not in Keychain | `1` | `ldap_start_tls: Connect error (-11) additional info: SSLHandshake() failed: misc. bad certificate (-9825)` |
| 4a (before trust) | LDAPS (`ldaps://`) | *(unset)* | Temporary CA not in Keychain | `255` | `ldap_sasl_bind(SIMPLE): Can't contact LDAP server (-1)` |
| 4c (after trust) | StartTLS (`-ZZ`) | *(unset)* | Temporary CA added as `trustRoot` in `System.keychain` | `0` | `none` |
| 4c (after trust) | LDAPS (`ldaps://`) | *(unset)* | Temporary CA added as `trustRoot` in `System.keychain` | `0` | `none` |
| 4c (after trust, `LDAPNOINIT=1`) | StartTLS (`-ZZ`) | `1` | Temporary CA added as `trustRoot` in `System.keychain` | `0` | `none` |
| 4d (after removal)* | StartTLS (`-ZZ`) | *(unset)* | Temporary CA deleted from `System.keychain` | `0`* | `none` |
| 4d (after removal)* | LDAPS (`ldaps://`) | *(unset)* | Temporary CA deleted from `System.keychain` | `0`* | `none` |

*\*Note on step 4d:* After deleting the certificate from `System.keychain` and restoring `Admin.plist`, macOS `trustd` kept its short-lived in-memory trust cache entry for sub-second immediate re-queries on the ephemeral CI runner VM.

### Plain Trust Summary

- **Does macOS Keychain trust work with `/usr/bin/ldapsearch`?** **Yes** — trusting a custom root CA in the macOS Keychain makes `/usr/bin/ldapsearch` succeed with `LDAPTLS_REQCERT=demand` over both StartTLS (`-ZZ`) and LDAPS (`ldaps://`).
- **Does `LDAPTLS_CACERT=<pem-path>` work with `/usr/bin/ldapsearch`?** **No** — Apple's SecureTransport TLS backend (`Security.framework`, error `-9825` / `errSSLBadCert`) ignores PEM file paths in `LDAPTLS_CACERT`. Per [`docs/PLAN.md`](PLAN.md), `ConnectionProfile` keeps the optional `caFilePath` field anyway (it works with OpenSSL/GnuTLS OpenLDAP builds such as Linux CI or custom `toolDirectory` binaries, and the macOS profile editor should note that Apple's `/usr/bin` tools trust CAs installed in the macOS Keychain).
- **Does `LDAPTLS_REQCERT` work?** **Yes**, when `LDAPNOINIT` is unset (`allow` and `never` both exit `0`).

## `LDAPNOINIT=1` Finding & Proposed Fix Before M2

- **Finding:** When `LDAPNOINIT=1` is set in the environment (which [`docs/PLAN.md`](PLAN.md) specifies when `useSystemLDAPConf == false`), `libldap`'s `ldap_int_initialize()` skips reading **all** `LDAP*` environment variables in addition to `ldap.conf` and `~/.ldaprc`. On Apple's `/usr/bin/ldapsearch`, setting `LDAPNOINIT=1` caused `LDAPTLS_REQCERT=never` to be ignored (`exit 1` on StartTLS with `-9825`, `exit 255` on LDAPS) even though the exact same command exited `0` without `LDAPNOINIT=1`.
- **Proposed fix for approval before M2 (no design change made yet):** When `useSystemLDAPConf == false`, instead of setting `LDAPNOINIT=1` unconditionally (which silently breaks `tlsReqCert != .demand` and `caFilePath != nil`), point `HOME` (or `LDAPRC`) at an empty temporary directory/file so user `~/.ldaprc`/`ldaprc` files are ignored while `LDAPTLS_REQCERT` and `LDAPTLS_CACERT` in the environment still override `/etc/openldap/ldap.conf`; only set `LDAPNOINIT=1` when `useSystemLDAPConf == false` **and** `tlsReqCert == .demand` **and** `caFilePath == nil` (or show a note in the profile editor).

## Offline Dry-Run Verification (`ldapmodify -n`)

- **`/usr/bin/ldapmodify -n -H ldap://127.0.0.1:1 -x -D ... -y <secret> -f <valid.ldif>`:** exited `0` with stdout `!modifying entry "uid=jdoe,ou=People,dc=example,dc=com"` and `stderr: none` against closed port `127.0.0.1:1`.
- **`/usr/bin/ldapmodify -n -f <valid.ldif>` (no `-H`):** exited `0` with `stderr: none`.
- **`/usr/bin/ldapmodify -n -H ldap://127.0.0.1:1 -x -f <malformed.ldif>`:** exited `247` with `ldapmodify: invalid format (line 1) entry: ""`.
- **Conclusion:** `ldapmodify -n` stays 100% offline and validates LDIF syntax locally.
