# LDAPeek

A native macOS app to browse, search and edit LDAP directories, using the `ldapsearch`, `ldapmodify` and `ldapwhoami` tools that already ship with macOS.

**Status:** early development (M0 package skeleton and OpenLDAP tool verification).

## Goals

- SwiftUI app with a directory tree, entry view and search.
- No bundled LDAP library or extra runtime. It runs the built-in tools and nothing else.
- Read-only by default. Every write is shown as LDIF and confirmed before it is sent.
- Passwords stay in the macOS Keychain and never appear on a command line.

## Development

```bash
# Build and run unit tests
swift build
swift test --skip IntegrationTests

# Bundle LDAPeek.app and LDAPeek.zip (macOS 14+)
./scripts/bundle.sh

# Start local dc=example,dc=com OpenLDAP container in Docker and run integration tests
./scripts/dev-ldap.sh
./scripts/check-tools.sh
```

## Docs

- [Build plan](docs/PLAN.md)
- [macOS OpenLDAP tool check](docs/TOOLS.md)
- [Instructions for the coding agent](docs/AGENT_PROMPT.md)

## License

[MIT](LICENSE)
