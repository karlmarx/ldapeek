# LDAPeek

A native macOS app to browse, search and edit LDAP directories, using the `ldapsearch`, `ldapmodify` and `ldapwhoami` tools that already ship with macOS.

**Status:** planning. There is no app code yet.

## Goals

- SwiftUI app with a directory tree, entry view and search.
- No bundled LDAP library or extra runtime. It runs the built-in tools and nothing else.
- Read-only by default. Every write is shown as LDIF and confirmed before it is sent.
- Passwords stay in the macOS Keychain and never appear on a command line.

## Docs

- [Build plan](docs/PLAN.md)
- [Instructions for the coding agent](docs/AGENT_PROMPT.md)

## License

[MIT](LICENSE)
