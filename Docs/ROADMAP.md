# Development roadmap

Work is discussed in feature issues and tracked on `develop`.

## 2.0: what users of similar apps ask for

These choices came from public issues in other notch apps, checked December 22, 2026.

| Request | Where it came up | In 2.0 |
|---|---|---|
| Move the strip freely and remember it per display | [Vibe Island #180](https://github.com/vibeislandapp/vibe-island/issues/180), [Mio Island #12](https://github.com/MioMioOS/MioIsland/issues/12) | Drag anywhere, saved per display |
| Show it on every screen | [Vibe Island #10](https://github.com/vibeislandapp/vibe-island/issues/10) | Any number of displays, each configurable |
| Hide it while nothing runs | [Notchi #36](https://github.com/sk-ruban/notchi/issues/36) | Only when agents are busy |
| Hear when an agent needs an answer | [Vibe Notch #50](https://github.com/farouqaldori/vibe-notch/issues/50) | Optional sound |
| Stay quiet when only a subagent finishes | [Vibe Notch #36](https://github.com/farouqaldori/vibe-notch/issues/36), [Vibe Island #223](https://github.com/vibeislandapp/vibe-island/issues/223) | Parent session reports |

## Candidates for the next round

- Show remaining plan usage in the compact strip. ([Vibe Island #26](https://github.com/vibeislandapp/vibe-island/issues/26), [Codex Island #32](https://github.com/ericjypark/codex-island/issues/32))
- Show several agents in the strip on wide displays. ([Notchi #24](https://github.com/sk-ruban/notchi/issues/24))
- Follow sessions on another machine over SSH. ([Notchi #33](https://github.com/sk-ruban/notchi/issues/33), [Vibe Island #60](https://github.com/vibeislandapp/vibe-island/issues/60))

## Ongoing work

- **Provider onboarding.** Confirm install and sign-in instructions across the supported CLIs and collect compatibility reports.
- **Sessions and Inbox.** Improve grouping and navigation using anonymized examples. Preserve resume, approval and queue behavior.
- **Security review.** Review every change that touches data access, project commands, provider permissions, hooks or publication. Use the private reporting process for security findings.
- **Distribution.** Validate a Developer ID signed and notarized package on a clean Apple silicon Mac once signing is set up.
- **Performance.** Repeat the motion, CPU and memory checks on new macOS versions and representative display configurations.

The [contributor guide](../CONTRIBUTING.md) explains how to propose changes.
