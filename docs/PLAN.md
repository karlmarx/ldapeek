# LDAPeek: build plan

A native Mac app, **LDAPeek**, that browses, searches and edits an LDAP directory by running the OpenLDAP tools already built into macOS (`/usr/bin/ldapsearch`, `ldapmodify`, `ldapwhoami`). It adds no LDAP library, no runtime and no network code of its own. Open source on GitHub under karlmarx. This is the full build spec. Instructions for the coding agent are in [AGENT_PROMPT.md](AGENT_PROMPT.md).

## Summary

- **What it is:** a SwiftUI app with a directory tree on the left, entry details on the right, a search panel, and edits that show the exact LDIF before anything is sent.
- **How it works:** a small Swift library (`LDAPCore`) builds tool arguments, runs the tools with `Process` (never through a shell), and parses their LDIF output. The UI only talks to `LDAPCore`.
- **Safe by default:** every connection starts read-only, passwords live in the Keychain and never appear on a command line, and every write is previewed and confirmed.
- **Size:** 8 milestones (M0 to M7). Work stops after each one for the maintainer’s review.
- **Check first:** get your organization’s approval before pointing this at a directory you don’t run.

## MVP (v0.1.0)

1. **Connection profiles:** name, server URL (`ldap://` or `ldaps://`), StartTLS on or off, base DN, sign-in method (anonymous, simple bind, or Kerberos via SASL GSSAPI), optional CA file, size and time limits, a “production” color tag, and read-only on by default. Passwords go in the Keychain.
2. **Test connection:** runs `ldapwhoami`, then reads the root DSE and shows who you are bound as, the naming contexts, and whether the server supports paging.
3. **Tree browse:** lazy-loads one level at a time, pages large containers, and warns when a size limit cut the list short.
4. **Entry view:** every attribute and value, multi-valued attributes grouped, binary values shown as size plus a short hex or base64 preview, operational attributes behind a toggle, copy DN, copy value, export the entry as LDIF.
5. **Search:** filter, base DN, scope (base, one level, subtree), attributes to return, a results table, click a row to open the entry, export results as LDIF, recent searches per profile.
6. **Edit:** change, add or remove values in an editor. The app turns your edit into LDIF, checks it locally with `ldapmodify -n`, shows it in a preview sheet, and sends it only after you press “Apply to \<profile name>”. Then it re-reads the entry.
7. **Add and delete:** add an entry (blank or “duplicate as new”). Delete one leaf entry at a time, with a confirm sheet showing the DN and server. No recursive delete.
8. **Activity log:** a panel listing every command run, with the password file shown as `<secret>`, exit code, duration and time. Kept in memory only.

## Later (v0.2 and on, not in MVP)

- **Schema-aware editing:** read the subschema entry, show required and allowed attributes per objectClass, enforce single-value attributes, pick attributes from a list.
- **Active Directory extras:** decode `objectGUID` and `objectSid`, decode `userAccountControl` flags, show Windows timestamps as dates, handle ranged retrieval (`member;range=0-1499`) for big groups. In the MVP, a ranged attribute shows a warning that the list is partial.
- **Rename and move:** `changetype: modrdn` with preview.
- **LDIF import:** load a file, preview every change, apply with stop-on-first-error.
- **Compare two entries** side by side.
- **TLS client certificates** and more SASL mechanisms.
- **Signed and notarized builds** if there is an Apple Developer account.
- **Several windows** and bookmarks.

## Stack

Native Swift and SwiftUI, built with Swift Package Manager. No Electron, no Python, no extra runtime.

- **Why native:** small app, nothing to install beyond the app itself, direct Keychain access, and it only calls tools Apple already ships, which is the easiest story for IT.
- **Why the CLI tools instead of a library:** it avoids linking Apple’s deprecated LDAP C API, and every operation is a command you can read in the activity log and rerun by hand.
- **Toolchain:** Swift 6 toolchain, `swift-tools-version: 6.0`, Swift language mode 5 for v0.1 to keep strict concurrency from slowing the build. Minimum macOS 14 (Sonoma).
- **Build:** SwiftPM only, no `.xcodeproj`. `scripts/bundle.sh` wraps the built binary into `LDAPeek.app` with an `Info.plist` and an ad-hoc signature (`codesign --sign -`). This works with Xcode or the Command Line Tools.
- **No App Sandbox:** the app runs `/usr/bin` tools and is not going to the App Store. Hardened runtime stays on.
- **Two targets:** `LDAPCore` (Foundation only, no UI, unit-testable, also builds on Linux for integration tests) and `LDAPeekApp` (SwiftUI and Keychain).

### What the built-in tools support (check in M0)

macOS ships OpenLDAP 2.4.28 client tools (Apple’s fork, copyright 1998 to 2011). From Apple’s published `ldapsearch.c` source ([OpenLDAP-208.2](https://opensource.apple.com/source/OpenLDAP/OpenLDAP-208.2/OpenLDAP/clients/tools/ldapsearch.c.auto.html)):

| Need | Flag | Status |
| --- | --- | --- |
| Paged results | `-E pr=<size>/noprompt` | In the source |
| StartTLS, required | `-ZZ` | Standard 2.4 flag, confirm in M0 |
| Password from file | `-y <file>` | Standard 2.4 flag, confirm in M0 |
| Kerberos | `-Y GSSAPI` | Standard 2.4 flag, confirm in M0 |
| No line folding | `-o ldif-wrap=no` | Not in `ldapsearch.c`; may live in shared code. Confirm in M0. The parser must handle folded lines either way. |
| Local dry run | `ldapmodify -n` | Standard flag, confirm in M0 |

M0 records the real results in `docs/TOOLS.md` by running `ldapsearch -VV`, `ldapmodify -VV` and each flag against the test server. If a flag is missing, the plan falls back as noted in the command reference.

**TLS trust:** Apple’s build may trust the macOS Keychain rather than `LDAPTLS_CACERT`. M0 tests both against a server with a self-signed CA and writes down which works. The profile keeps an optional CA file field either way.

## Repo layout

```
ldapeek/
  Package.swift
  README.md  LICENSE  SECURITY.md  .gitignore
  .github/workflows/ci.yml
  .github/workflows/release.yml
  docs/PLAN.md            (this plan)
  docs/TOOLS.md           (M0 tool check results)
  scripts/bundle.sh       (build .app, ad-hoc sign, zip)
  scripts/dev-ldap.sh     (start a local test OpenLDAP in Docker, load seed)
  scripts/check-tools.sh  (read-only check of the macOS LDAP tool flags)
  fixtures/seed.ldif      (dc=example,dc=com test tree)
  Resources/Info.plist
  Sources/LDAPCore/
    Models/ConnectionProfile.swift
    Models/LDAPEntry.swift
    Models/SearchRequest.swift
    Models/Change.swift
    LDIF/LDIFParser.swift
    LDIF/LDIFWriter.swift
    Tools/ToolRunner.swift        (Process wrapper, timeouts)
    Tools/CommandBuilder.swift    (argument and env building)
    Tools/SecretFile.swift        (temp password file)
    Tools/ResultCode.swift        (exit code to message)
    Diff/EntryDiff.swift          (edited entry to Change)
    Services/DirectoryClient.swift
    Store/ProfileStore.swift      (JSON on disk, no secrets)
    Store/SecretStore.swift       (protocol)
  Sources/LDAPeekApp/
    LDAPeekApp.swift
    Keychain/KeychainSecretStore.swift
    ViewModels/  (ProfilesVM, BrowserVM, SearchVM, EditVM, ActivityLog)
    Views/       (ProfileList, ProfileEditor, Browser, Tree, Entry,
                  Search, EntryEditor, ChangePreviewSheet,
                  DeleteConfirmSheet, ActivityLogView, ErrorBanner)
  Tests/LDAPCoreTests/          (unit tests + Fixtures/*.ldif)
  Tests/IntegrationTests/       (run only when LDAP_TEST_URL is set)
```

## Data models (LDAPCore)

- **ConnectionProfile** (Codable, stored in `~/Library/Application Support/LDAPeek/profiles.json`, never holds a secret): `id: UUID`, `name`, `url`, `useStartTLS: Bool`, `baseDN`, `bind: BindMethod`, `caFilePath: String?`, `tlsReqCert: .never | .allow | .try | .demand` (default `.demand`), `readOnly: Bool` (default `true`), `isProduction: Bool`, `sizeLimit` (default 1000), `timeLimitSeconds` (default 30), `pageSize` (default 500), `useSystemLDAPConf: Bool` (default `true`), `toolDirectory` (default `/usr/bin`).
- **BindMethod:** `.anonymous`, `.simple(bindDN: String)`, `.saslGSSAPI`.
- **LDAPValue:** `.text(String)` or `.binary(Data)`.
- **LDAPEntry:** `dn: String`, `attributes: [LDAPAttribute]` in server order, where `LDAPAttribute` is `name` (as first seen), `values: [LDAPValue]`. Lookups are case-insensitive on the name before any `;option`.
- **SearchScope:** `.base`, `.one`, `.sub`.
- **SearchRequest:** `baseDN`, `scope`, `filter` (must start with `(`), `attributes: [String]` (empty means all user attributes), `includeOperational: Bool`, `sizeLimit`, `paged: Bool`.
- **SearchResult:** `entries`, `resultCode: Int32`, `message`, `truncated: Bool`, `warnings: [String]`, `stderr: String`.
- **Change:** `.add(dn, [LDAPAttribute])`, `.delete(dn)`, `.modify(dn, [Modification])`, where `Modification` is `.add(attr, values)`, `.delete(attr, values)` (empty values deletes the whole attribute), `.replace(attr, values)`.
- **CommandRecord:** `tool`, `redactedArguments`, `exitCode`, `duration`, `startedAt`.

## Command reference

Every tool runs through `ToolRunner` with `Process`, an arguments array, and no shell. The filter is always the last option-free argument and must start with `(`, so user text can never be read as a flag.

### Common arguments (CommandBuilder)

- `-H <url>` always.
- Anonymous: `-x`. Simple bind: `-x -D <bindDN> -y <secretFile>`. Kerberos: `-Y GSSAPI -Q` (no `-x`, no password).
- StartTLS: add `-ZZ` (fail if TLS cannot start).
- Network timeout: `-o nettimeout=<timeLimitSeconds>`.
- Never use `-w` or `-W`: `-w` puts the password in the process list, `-W` needs a terminal.

### Environment

Start from an empty environment, then set: `PATH=/usr/bin:/bin`, `HOME`, `USER`, `KRB5CCNAME` if present, `LDAPTLS_CACERT=<caFilePath>` if set, `LDAPTLS_REQCERT=<tlsReqCert>`, and `LDAPNOINIT=1` only when `useSystemLDAPConf` is false.

### Calls per feature

| Feature | Tool | Arguments after the common ones |
| --- | --- | --- |
| Test bind | `ldapwhoami` | none |
| Root DSE | `ldapsearch` | `-LLL -b "" -s base "(objectClass=*)" namingContexts defaultNamingContext subschemaSubentry supportedControl supportedSASLMechanisms vendorName vendorVersion` |
| Tree children | `ldapsearch` | `-LLL -b <dn> -s one -z <sizeLimit> [-E pr=<pageSize>/noprompt] "(objectClass=*)" 1.1` |
| Read entry | `ldapsearch` | `-LLL -b <dn> -s base "(objectClass=*)" "*" ["+"]` |
| Search | `ldapsearch` | `-LLL -b <base> -s <scope> -z <sizeLimit> -l <timeLimit> [-E pr=...] <filter> [attrs...]` |
| Check LDIF locally | `ldapmodify` | `-n -f <changeFile>` (no network) |
| Apply change | `ldapmodify` | `-f <changeFile>` (stops at the first error; never `-c`) |

Notes: request `1.1` (no attributes) for tree children so only DNs come back. Use paging only when the root DSE lists control `1.2.840.113556.1.4.319`. If `-o ldif-wrap=no` works in M0, add it to every `ldapsearch` call. All writes (add, modify, delete) go through `ldapmodify` with a `changetype`, so there is one write path and every write has a preview.

### Running a tool (ToolRunner)

- Read stdout and stderr on background readers so a full pipe cannot hang the process.
- Kill the process with SIGTERM, then SIGKILL after 2 seconds, if it runs past `timeLimitSeconds + 10`.
- Decode stdout as UTF-8. Keep stderr text for error details.
- Record a `CommandRecord` with the secret file path replaced by `<secret>`.
- If the tool binary is missing at `toolDirectory`, return a clear error naming the path.

### Password file (SecretFile)

1. Create a private directory under `NSTemporaryDirectory()` (per-user on macOS) with permissions `0700`.
2. Write the password with no trailing newline (`-y` reads the whole file, newline included) to a file with permissions `0600`.
3. Run the tool, then delete the file and directory in a `defer`, on success, error or timeout.
4. A named pipe does not work: OpenLDAP checks the file size and rejects an empty-looking file.

### Parsing LDIF output (LDIFParser, RFC 2849)

- Records are separated by one or more blank lines.
- A line starting with `#` is a comment: skip it.
- A line starting with one space continues the previous line: drop the space and join. Unfold before anything else.
- The first line of a record is `dn: <value>` or `dn:: <base64>`.
- `attr: value` is plain text. `attr:: base64` is decoded; if the bytes are valid UTF-8 with no control characters except tab, it is `.text`, otherwise `.binary`. `attr:< url` is kept as text and flagged as unsupported.
- `attr:` with nothing after it is an empty string value.
- A repeated attribute name adds another value. Names compare case-insensitively.
- Keep options such as `;binary` in the name. If the name has `;range=`, add the warning “This attribute is partial (ranged retrieval); full support comes later.”
- Unknown or broken lines produce a parse warning with the line number. They never crash the app.

### Writing change LDIF (LDIFWriter)

A value (or DN) is written as `attr:: <base64>` when it is not a safe string: it starts with space, `:` or `<`, ends with space, contains CR, LF or NUL, or contains any non-ASCII byte. Otherwise `attr: value`. No line wrapping needed.

```
dn: cn=Jane Doe,ou=People,dc=example,dc=com
changetype: modify
delete: telephoneNumber
telephoneNumber: 555-0100
-
add: telephoneNumber
telephoneNumber: 555-0199
-
```

### Turning an edit into a change (EntryDiff)

- Compare the entry as read with the edited copy, attribute by attribute.
- Removed values: `delete:` with those exact values. Added values: `add:` with the new values. An attribute removed completely: `delete:` listing its old values.
- Do not use `replace:` unless the user picks “Replace all values”. Listing exact old values means a change made by someone else in the meantime makes the server reject ours instead of silently overwriting it.
- No changes means no Apply button.

## Secrets

- **Where passwords live:** the macOS Keychain only, as a generic password item: service `io.github.karlmarx.ldapeek`, account = the profile’s UUID, accessibility `kSecAttrAccessibleWhenUnlockedThisDeviceOnly`, not synchronizable (no iCloud).
- **Interface:** `LDAPCore` defines a `SecretStore` protocol (`get`, `set`, `delete` by profile id). The app supplies `KeychainSecretStore`. Tests use an in-memory store.
- **Never on a command line:** passwords reach the tools only through the `SecretFile` steps in the command reference. `-w` is banned and a unit test fails the build if any built argument list contains the password.
- **Never on disk for long:** the temp file exists only while one tool runs. `profiles.json` holds no secret, and a test checks that.
- **Never in logs:** the activity log, error messages and crash output show `<secret>` instead of the file path, and never the password.
- **Kerberos:** with `-Y GSSAPI`, the app stores no password at all. It uses the ticket the Mac already has (from the AD login or `kinit`).
- **Deleting a profile** deletes its Keychain item too.

## Safety for a real directory

- **Read-only by default:** new profiles start with `readOnly = true`. While read-only, edit, add and delete controls are hidden, and `DirectoryClient.apply` refuses to run (checked in code, not just the UI).
- **Preview every write:** the change LDIF is shown in full, checked with `ldapmodify -n`, and sent only when you press “Apply to \<profile name>”.
- **Production tag:** a profile marked production shows a red banner with its name in every window, and its apply button is red.
- **One write at a time:** no bulk edits, no recursive delete, no LDIF import in the MVP. `ldapmodify` stops at the first error.
- **Safe diffs:** edits delete and add exact values instead of replacing, so a value changed by someone else is never silently overwritten.
- **No phone home:** no telemetry, no update checks, no network traffic except the tools talking to your LDAP server.
- **Public repo hygiene:** no real hostnames, DNs, names or screenshots of real directory data in code, tests, issues or the README. Tests use `dc=example,dc=com` only. `.gitignore` excludes `*.ldif` exports outside `fixtures/` and any local profile files.
- **Approval:** get your organization’s approval before using it on a directory you don’t run.

## Error handling

The tools return the LDAP result code as their exit status. `ResultCode` maps it to a plain message; the raw stderr is always one click away under “Details”.

| Exit code | Meaning | Message to show |
| --- | --- | --- |
| 0 | success | none |
| 3 / 4 | time or size limit | “Showing partial results: the server’s limit was reached.” Keep the entries. |
| 8 / 13 | stronger auth or TLS required | “The server requires a secure connection. Turn on StartTLS or use ldaps://.” |
| 19 / 65 | constraint or objectClass violation | “The server rejected the change: “ + stderr |
| 32 | no such object | “That entry no longer exists.” Refresh the tree. |
| 34 | invalid DN syntax | “That DN is not valid.” |
| 49 | invalid credentials | “Sign-in failed.” If stderr has `data 52e`: wrong password; `data 775`: account locked; `data 773`: password must be reset (AD codes). |
| 50 | insufficient access | “Your account is not allowed to do that.” |
| 53 | unwilling to perform | “The server refused: “ + stderr |
| 66 | not allowed on non-leaf | “Delete the entries under it first.” |
| 68 | already exists | “An entry with that DN already exists.” |
| 87 | filter error | “The search filter is not valid.” |
| 255 or stderr “Can’t contact LDAP server” | network | “Can’t reach the server. Check the URL, VPN and port.” |
| timeout (killed) | no answer | “The server didn’t answer in time.” |
| other | unknown | “LDAP error \<code>” + stderr |

Parse warnings never block the view: show the entries that parsed and a warning count.

## Milestones

One branch per milestone (`m0-skeleton`, `m1-ldif`, and so on), merged to `main` only after your review. Size: S is a short session, M is a normal one, L may take two.

### M0 Skeleton and tool check (S)

1. The repo already has `.gitignore` (Swift, `.build/`, `*.app`, `*.zip`, `.DS_Store`, `xcuserdata/`, `/profiles*.json`, `*.ldif` except `fixtures/**`), MIT `LICENSE`, a README stub and `docs/PLAN.md`. Keep them and extend them.
2. `Package.swift` with `LDAPCore`, `LDAPeekApp`, `LDAPCoreTests`, `IntegrationTests`.
3. A SwiftUI window that says “LDAPeek” and `scripts/bundle.sh` that makes `LDAPeek.app` and a zip.
4. `scripts/dev-ldap.sh` starts a local OpenLDAP container (for example `osixia/openldap:1.5.0`; confirm it runs) and loads `fixtures/seed.ldif`: `dc=example,dc=com`, `ou=People` with 3 users (one with a UTF-8 name, one with `jpegPhoto`, one multi-valued `mail`), `ou=Groups` with 2 groups, and an `ou=Bulk` with 1,200 entries for paging tests.
5. Write scripts/check-tools.sh, a read-only script that runs every flag in the Stack table with the macOS tools against a given test server and prints a report. If you (the agent) are on a Mac, run it against the container yourself; if not, stop and ask the maintainer to run it on a Mac and paste the output. Save the results to `docs/TOOLS.md`, including which TLS trust method works and whether `ldapmodify -n` stays offline.
6. CI workflow (see Repo, CI and release) with a placeholder integration test.

Accept when: `swift build` and `swift test` pass, the bundled app opens, `docs/TOOLS.md` is filled in, CI is green.

### M1 LDIF and models (M)

1. All data models from this plan.
2. `LDIFParser` and `LDIFWriter` exactly as in the command reference.
3. `EntryDiff`.

Accept when: fixture tests cover folded lines, `dn::`, UTF-8 base64, binary, comments, empty values, multi-valued attributes, `;range=` warnings and broken lines; writer round-trips every fixture; diff tests cover add, remove, change, whole-attribute delete and no-op.

### M2 Running tools (M)

1. `ToolRunner`, `CommandBuilder`, `SecretFile`, `ResultCode`.
2. `DirectoryClient`: `whoAmI`, `rootDSE`, `children`, `entry`, `search`, `checkChange` (`-n`), `apply`.
3. Integration tests against the container (run when `LDAP_TEST_URL` is set).

Accept when: a test proves the password never appears in arguments; a test proves the secret file is gone after success, failure and timeout; a hung fake tool is killed on time; `apply` refuses on a read-only profile; integration tests pass for bind, root DSE, children with paging over `ou=Bulk`, entry read and search.

### M3 Profiles and Keychain (M)

1. `ProfileStore` (JSON), `KeychainSecretStore`.
2. Profile list and editor views, Test Connection button showing bound identity, naming contexts and paging support.

Accept when: create, edit, duplicate and delete work; the password is in the Keychain and `profiles.json` has no secret (test); deleting a profile removes its Keychain item; wrong password shows the 49 message.

### M4 Browse and entry view (M)

1. `NavigationSplitView`: tree on the left, entry on the right.
2. Lazy loading, paging, size-limit warning, refresh.
3. Entry view as in the MVP list, operational attributes toggle, copy DN and value, export entry as LDIF.

Accept when: the seed tree browses fully, `ou=Bulk` shows all 1,200 entries with paging on, binary `jpegPhoto` shows a size and preview, nothing freezes the UI while a tool runs.

### M5 Search (S)

1. Search panel: base DN (defaults to the selected entry), scope, filter, attributes.
2. Results table, open entry on click, export results as LDIF, last 10 searches per profile.

Accept when: `(objectClass=person)`, `(mail=*)` and a broken filter all behave as expected (the broken one shows the 87 message or a local “filter must start with (” check).

### M6 Edit, add, delete (L)

1. Read-only gate in UI and in `DirectoryClient`.
2. Entry editor: edit, add and remove values and attributes; “Replace all values” option.
3. Change preview sheet with the LDIF, the `-n` check result, target server name and the “Apply to \<profile name>” button. After apply, re-read the entry.
4. Add entry (blank or duplicate as new) and delete leaf entry with a confirm sheet.

Accept when: against the container, an edit, an add and a delete each work and match the preview; a concurrent change (edit the value with the CLI between open and apply) is rejected, not overwritten; deleting a non-leaf shows the 66 message; nothing is sent from a read-only profile.

### M7 Polish and release (S)

1. Activity log panel, production banner, error banner polish.
2. README: what it is, security model, build from source, screenshots using the seed data only.
3. Release workflow and tag `v0.1.0`.

Accept when: the Definition of done below is met.

## Repo, CI and release

- **Repo:** `karlmarx/ldapeek`, public, default branch `main`, MIT license.
- **README:** one-line purpose, screenshot from seed data, “How it works” (calls the built-in tools, nothing else), security model (Keychain, no `-w`, read-only default, previews), build from source (`swift build -c release && scripts/bundle.sh`), unsigned-app note, license.
- **SECURITY.md:** how to report a problem; states that the app stores no passwords outside the Keychain.
- **Public repos get free GitHub Actions minutes** on standard runners.

### `.github/workflows/ci.yml` (on push and pull request)

- **Job `macos`** (`runs-on: macos-15`): checkout, `swift build`, `swift test --skip IntegrationTests`, `scripts/bundle.sh`, upload `LDAPeek.zip` as an artifact.
- **Job `integration`** (`runs-on: ubuntu-latest`): start the OpenLDAP container as a service, `apt-get install -y ldap-utils`, install Swift (`swift-actions/setup-swift` or the official Swift container), load `fixtures/seed.ldif`, run `swift test --filter IntegrationTests` with `LDAP_TEST_URL`, `LDAP_TEST_BIND_DN`, `LDAP_TEST_PASSWORD` set. macOS runners can’t run Docker, so integration tests run on Linux against newer OpenLDAP tools; the macOS 2.4.28 behavior is covered by the M0 tool check and by your manual test.
- `LDAPCore` must therefore build on Linux: Foundation only, with Keychain code kept in the app target.

### `.github/workflows/release.yml` (on tag `v*`)

Build release on `macos-15`, run `scripts/bundle.sh`, attach `LDAPeek-<version>.zip` and its SHA-256 to a GitHub Release. Unsigned (ad-hoc) until notarization is set up.

## Tests

- **Framework:** XCTest in `Tests/LDAPCoreTests` and `Tests/IntegrationTests` (Swift Testing is fine if the toolchain on every machine and runner has it).
- **Unit tests (no server):** LDIF parser fixtures, writer safe-string rules and round trips, `EntryDiff`, `CommandBuilder` (flags per profile, no password in arguments, filter must start with `(`, `-ZZ` and `-Y GSSAPI` cases, environment contents), `ResultCode` mapping including AD `data 52e/773/775`, `SecretFile` lifecycle (exists during run, gone after success, failure and timeout, permissions `0600`), `ToolRunner` timeout using a fake tool script that sleeps, `ProfileStore` writes no secret, read-only refusal in `DirectoryClient.apply`.
- **Integration tests (only with `LDAP_TEST_URL`):** whoami, root DSE, children of `dc=example,dc=com`, paging through 1,200 entries in `ou=Bulk`, size-limit warning, entry read with `jpegPhoto` and UTF-8, search, `-n` check, modify, add, delete leaf, delete non-leaf fails with 66, concurrent-change rejection, wrong password gives 49.
- **Manual check by you (before each merge from M4 on):** open the bundled app on a Mac, browse the seed directory, and try the milestone’s feature. The coding agent lists the exact steps in its stop message.
- **Rule:** every bug fixed gets a test that failed before the fix.

## Definition of done (v0.1.0)

- [ ] M0 to M7 accepted and merged to `main` after your review.
- [ ] CI green on both jobs; release `v0.1.0` has the zip and its SHA-256.
- [ ] Every MVP feature works against the seed directory in the bundled app on a Mac.
- [ ] No password in any argument list, log, file left on disk, or `profiles.json` (tests prove it).
- [ ] New profiles are read-only; nothing can be sent from a read-only profile.
- [ ] Every write was shown as LDIF and confirmed first.
- [ ] README and SECURITY.md written; no real directory data anywhere in the repo, issues or screenshots.
- [ ] `docs/TOOLS.md` records what the macOS tools support.
