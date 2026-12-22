# Initial security review

Scope covers the local socket, approval and launch paths, provider configuration edits, persisted session data, distribution and repository automation. This was a source review with local regression checks.

| Area | Finding or control |
|---|---|
| Local bridge | A private directory and a same-user peer check limit access. The review build caps concurrent requests and message sizes and applies a read deadline and a write timeout. Applications already running as the same macOS user remain inside the trust boundary. |
| Agent permissions | Perch launches trusted, separately installed binaries and presents provider approval requests. The CLI handles its own sandbox and account. Use a trusted project folder and grant the smallest permission needed. |
| Hooks and settings | Edits are opt-in. Existing provider configuration is backed up and existing hooks are preserved. Provider timeout or bridge unavailability defers to the provider’s own policy. |
| Plan usage checks | Perch runs the installed CLI with fixed arguments in an empty folder, reads at most 4 MB and stops it after 30 seconds. The CLI uses its own sign-in. Perch reads no credential and stores only the plan name, percentages, reset times and notes. Users can turn off the periodic check. |
| Data | Sessions, drafts, images, and queue state can contain private information. Review all public screenshots and use fixtures. Build and CI never require a provider account. |
| Workflow | CI checks tracked files for local state and common credential patterns. Workflow dependencies use immutable commit references. Pull requests use read-only build tokens. Swift security scanning has its own workflow. |
| Distribution | The supplied app uses ad hoc signing for local review. Public distribution requires an authorized Apple Developer ID and notarization. Third-party provider executables are installed separately by users. |

Before a public release, run both hosted workflows, enable private reporting, review provider artwork attribution and validate the notarized download on a clean Mac. Additional security reports belong in the private reporting channel.
