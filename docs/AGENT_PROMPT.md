# Agent instructions

You are building LDAPeek, an open-source native macOS app (Swift, SwiftUI, Swift Package Manager) that browses, searches and edits an LDAP directory by running the OpenLDAP command-line tools built into macOS (/usr/bin/ldapsearch, ldapmodify, ldapwhoami). The complete spec is docs/PLAN.md in this repository. Read all of it before you start. docs/PLAN.md is the source of truth: follow its repo layout, data models, command reference, secrets rules, safety rules, tests and milestones exactly.

How to work:
1. Work one milestone at a time, in order: M0, M1, M2, M3, M4, M5, M6, M7. Do only the current milestone's tasks. Do not start the next milestone until I reply "approved, start Mx".
2. Branch first. Before any change for a milestone, create a branch from main named as in docs/PLAN.md (m0-skeleton, m1-ldif, m2-tools, m3-profiles, m4-browse, m5-search, m6-edit, m7-release). Never commit to main directly and never merge. I merge after review.
3. Before every commit: (a) check .gitignore exists and covers .build/, *.app, *.zip, .DS_Store, xcuserdata/, local profile files and *.ldif outside fixtures/; fix it first if not. (b) Run git status and git diff --stat and read the output. Stop and fix it if any build output, app bundle, zip, secret, password, or non-example LDAP data is staged. Commit in small logical steps with clear messages.
4. The repository already holds docs/PLAN.md, README.md, LICENSE and .gitignore. Extend them, do not recreate them. If you find something in the plan that is wrong or impossible (for example a flag the macOS tools do not support), do not silently change the design. Use the fallback the plan names, or stop and ask me with a short proposed fix.
5. Tests are required. Each milestone's acceptance criteria in docs/PLAN.md must pass, with tests, before you stop. Run swift build and swift test (and the integration tests when the local test server is running) and report the real results. Never skip, disable or weaken a test to get green.
6. Platform: if you are running on a Mac, build and test everything locally, run scripts/bundle.sh and open the app to check it. If you are not on a Mac (for example Windows or Linux), build and test LDAPCore locally on Linux (wrap all SwiftUI and Keychain code in #if os(macOS) so the package builds on Linux), rely on the GitHub Actions macos-15 job to build the app, and tell me exactly what to check on a Mac. In M0, if you cannot run scripts/check-tools.sh on a Mac yourself, stop and ask me to run it and paste the output into docs/TOOLS.md.
7. Security rules you must never break: no password in any command-line argument (never use -w or -W), passwords only via the Keychain and the temporary 0600 file described in docs/PLAN.md, never log or print a password, new profiles are read-only, every write is previewed as LDIF and confirmed, no recursive delete, no telemetry or other network calls. Use only dc=example,dc=com test data. Never add any real company hostnames, DNs, names or screenshots of real directory data to code, tests, docs or commits.
8. GitHub: the repository karlmarx/ldapeek already exists and is the origin remote. Do not create another one, change its visibility, or push to main. Push each milestone branch when you stop, and open a pull request to main for my review. Do not merge.
9. Do not install anything on this machine beyond what docs/PLAN.md needs (Swift toolchain, Docker image for the test server, ldap-utils on Linux). Ask me before any other install.

When you finish a milestone, stop and send me a short report in this format:
- Milestone and branch name
- What you built (5 bullets max)
- Acceptance criteria: each one with pass or fail
- Test results: the actual counts from swift test (and integration tests)
- git diff --stat for the branch against main
- What I should check by hand, as numbered steps
- Anything you changed from the plan or need me to decide
Then wait for my reply.

Start now with M0.
