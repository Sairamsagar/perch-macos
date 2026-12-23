# Development roadmap

Work is discussed in feature issues and tracked on `develop`.

## 2.0: what users of similar apps ask for

These choices came from public issues in other notch apps, checked December 22, 2026.

| Request | Where it came up | In 2.0 |
|---|---|---|
| Move the strip freely and remember it per display | [Vibe Island #180](https://github.com/vibeislandapp/vibe-island/issues/180), [Mio Island #12](https://github.com/MioMioOS/MioIsland/issues/12) | Drag anywhere, saved per display |
| Show it on every screen | [Vibe Island #10](https://github.com/vibeislandapp/vibe-island/issues/10) | Any number of displays, each configurable |
| Hide it while nothing runs | [Notchi #36](https://github.com/sk-ruban/notchi/issues/36) | Show it only when busy |
| Hear when an agent needs an answer | [Vibe Notch #50](https://github.com/farouqaldori/vibe-notch/issues/50) | Optional sound |
| See plan limits and resets without opening each tool | [Claude Code #80261](https://github.com/anthropics/claude-code/issues/80261), [Codex #1986](https://github.com/openai/codex/issues/1986) | Usage page and hover preview |
| Jump to the window where an agent runs | [Open Island #173](https://github.com/Octane0411/open-vibe-island/issues/173) | Go to window |
| Review what an agent changed | [Codex #2998](https://github.com/openai/codex/issues/2998), [Claude Code #18541](https://github.com/anthropics/claude-code/issues/18541) | Changes page with comments |
| Undo a turn, with files that were never committed | [Codex #9203](https://github.com/openai/codex/issues/9203), [#11626](https://github.com/openai/codex/issues/11626) | Undo tab, with a preview |
| Start each chat in its own Git worktree | [Codex #12862](https://github.com/openai/codex/issues/12862), [#10599](https://github.com/openai/codex/issues/10599) | Work in a separate copy |
| Continue after a limit resets, or use a banked reset | [Codex #21073](https://github.com/openai/codex/issues/21073), [#32218](https://github.com/openai/codex/issues/32218) | One click, or automatic if you turn it on |
| Show plan usage in the compact strip | [Vibe Island #26](https://github.com/vibeislandapp/vibe-island/issues/26), [Codex Island #32](https://github.com/ericjypark/codex-island/issues/32) | Tightest limit, always visible |
| Alerts and approvals on a phone | [Claude Code #29438](https://github.com/anthropics/claude-code/issues/29438), [#28765](https://github.com/anthropics/claude-code/issues/28765) | Phone page over Tailscale |
| Follow sessions on another machine over SSH | [Codex #10450](https://github.com/openai/codex/issues/10450), [Notchi #33](https://github.com/sk-ruban/notchi/issues/33), [Vibe Island #60](https://github.com/vibeislandapp/vibe-island/issues/60) | Other computers |
| Stay quiet when only a subagent finishes | [Vibe Notch #36](https://github.com/farouqaldori/vibe-notch/issues/36), [Vibe Island #223](https://github.com/vibeislandapp/vibe-island/issues/223) | Parent session reports |

## Candidates for the next round

- Explain what used up a plan limit.
- Accept or reject each change on its own.
- Clearer approvals that say what a command will do.
- Pull requests on GitLab and Azure DevOps.

## Ongoing work

- **Provider onboarding.** Confirm install and sign-in instructions across the supported CLIs and collect compatibility reports.
- **Sessions and Inbox.** Improve grouping and navigation using anonymized examples. Preserve resume, approval and queue behavior.
- **Security review.** Review every change that touches data access, project commands, provider permissions, hooks or publication. Use the private reporting process for security findings.
- **Distribution.** Validate a Developer ID signed and notarized package on a clean Apple silicon Mac once signing is set up.
- **Performance.** Repeat the motion, CPU and memory checks on new macOS versions and representative display configurations.

The [contributor guide](../CONTRIBUTING.md) explains how to propose changes.
