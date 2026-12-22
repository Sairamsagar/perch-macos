# Initial security review

Scope covers the local socket, approval and launch paths, provider configuration edits, persisted session data, distribution and repository automation. This was a source review with local regression checks.

| Area | Finding or control |
|---|---|
| Local bridge | A private directory and a same-user peer check limit access. The review build caps concurrent requests and message sizes and applies a read deadline and a write timeout. Applications already running as the same macOS user remain inside the trust boundary. |
| Agent permissions | Perch launches trusted, separately installed binaries and presents provider approval requests. The CLI handles its own sandbox and account. Use a trusted project folder and grant the smallest permission needed. |
| Hooks and settings | Edits are opt-in. Existing provider configuration is backed up and existing hooks are preserved. Provider timeout or bridge unavailability defers to the provider’s own policy. |
| Plan usage checks | Perch runs the installed CLI with fixed arguments in an empty folder, reads at most 4 MB and stops it after 30 seconds. The CLI uses its own sign-in. Perch reads no credential and stores only the plan name, percentages, reset times and notes. Users can turn off the periodic check. |
| Restore points | Copies of tracked and new files go in a private Perch folder, readable only by this account. The project’s branch, staged files and object store are never written, and Git filters are off, so no project program runs. A restore checks that the files match the preview, saves the current files first, and never overwrites or deletes a file that is not in that save. New files that Git does not ignore can include secrets, so users can turn this off or delete every copy. |
| Test commands | Off by default and set per project. An edited command must be turned on again. The command runs in a login shell with the user’s full access, outside the agent’s sandbox, and may run code the agent just wrote. The setting says so. A run stops after 15 minutes with the processes it started. Output sent to the agent is labeled as output. |
| Git writes | Commit, push, merge, worktree and pull request steps start only from a click that lists what will happen. Perch never forces a push, commits only ticked files, and leaves other staged files alone. Names that suggest a secret start unticked. The project’s own hooks run, as they would in Terminal. A GitHub merge is tied to the commit that was on screen. |
| Removing a copy | Uncommitted work is committed to the copy’s branch, then the folder moves to the Trash. Git deletes the branch only if its work is already merged. |
| Reading changes | Perch runs `git` with fixed arguments and does not write to the repository. It turns off hooks, file system monitors, external diff programs and text converters, so repository settings can't start a program. Output, file count and time are limited. |
| Finding a window | Perch reads the parent, folder, terminal and open file names of processes owned by the same user, and the process number in Claude Code's session records. It checks that the process still matches before using it. A script selects a Terminal or iTerm2 tab by its device name only. macOS controls that permission. |
| Free Codex resets | A reset is spent only after a click and a confirmation. A stored key makes a retry safe, so one confirmation can't spend two. Tests use a stand-in program. |
| Automatic continuation | Off by default. It resumes a session with the permissions the CLI already has, sends one message for each stop, and stays cancelled if you cancel it. |
| Data | Sessions, drafts, images, and queue state can contain private information. Review all public screenshots and use fixtures. Build and CI never require a provider account. |
| Workflow | CI checks tracked files for local state and common credential patterns. Workflow dependencies use immutable commit references. Pull requests use read-only build tokens. Swift security scanning has its own workflow. |
| Distribution | The supplied app uses ad hoc signing for local review. Public distribution requires an authorized Apple Developer ID and notarization. Third-party provider executables are installed separately by users. |

Before a public release, run both hosted workflows, enable private reporting, review provider artwork attribution and validate the notarized download on a clean Mac. Additional security reports belong in the private reporting channel.
