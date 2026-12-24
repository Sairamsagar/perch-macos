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
| Pull requests on GitLab and Azure DevOps | [Claude Code #12346](https://github.com/anthropics/claude-code/issues/12346), [#54054](https://github.com/anthropics/claude-code/issues/54054), [Codex #10665](https://github.com/openai/codex/issues/10665) | Same page for all three services |
| Undo one part of a change, edit an earlier message | [Codex #2788](https://github.com/openai/codex/issues/2788), [#2948](https://github.com/openai/codex/issues/2948) | Keep, Undo and Fork |
| Work in more than one folder | [Codex #11956](https://github.com/openai/codex/issues/11956), [#11747](https://github.com/openai/codex/issues/11747), [Claude Code #23627](https://github.com/anthropics/claude-code/issues/23627) | Also change another folder |
| Group chats by project | [Codex #25319](https://github.com/openai/codex/issues/25319), [#27943](https://github.com/openai/codex/issues/27943) | Projects and spaces |
| Pick the model by task | [Codex #9205](https://github.com/openai/codex/issues/9205), [Claude Code #43326](https://github.com/anthropics/claude-code/issues/43326) | Model and effort for each chat, chosen by you |
| Find text in a chat, export it | [Codex #8591](https://github.com/openai/codex/issues/8591), [Claude Code #63841](https://github.com/anthropics/claude-code/issues/63841) | Conversation |
| Rename and pin sessions | [Claude Code #25045](https://github.com/anthropics/claude-code/issues/25045), [#35185](https://github.com/anthropics/claude-code/issues/35185) | Names and pins |
| Dictate a message, drop files on it | [Codex #3000](https://github.com/openai/codex/issues/3000), [#3761](https://github.com/openai/codex/issues/3761) | Microphone button and drag and drop |
| See which connectors work | [Codex #11765](https://github.com/openai/codex/issues/11765) | Check connections |
| Share preferences between Macs | [Codex #11061](https://github.com/openai/codex/issues/11061) | Settings file |
| A companion that shows status | [Claude Code #45596](https://github.com/anthropics/claude-code/issues/45596) | Companion moods |
| Stay quiet when only a subagent finishes | [Vibe Notch #36](https://github.com/farouqaldori/vibe-notch/issues/36), [Vibe Island #223](https://github.com/vibeislandapp/vibe-island/issues/223) | Parent session reports |

## Numbered feature requests

The [request tracker](REQUESTS.md) preserves the original 50 updates, documents local prototypes 51–54 and ranks proposals 55–65 with source links.

## Candidates for the next round

- Azure Boards work items as a starting point for a chat.
- Skills and connectors of a second account.
- Pick a model for each task automatically.

## Ongoing work

- **Provider onboarding.** Confirm install and sign-in instructions across the supported CLIs and collect compatibility reports.
- **Sessions and Inbox.** Improve grouping and navigation using anonymized examples. Preserve resume, approval and queue behavior.
- **Security review.** Review every change that touches data access, project commands, provider permissions, hooks or publication. Use the private reporting process for security findings.
- **Distribution.** Validate a Developer ID signed and notarized package on a clean Apple silicon Mac once signing is set up.
- **Performance.** Repeat the motion, CPU and memory checks on new macOS versions and representative display configurations.

The [contributor guide](../CONTRIBUTING.md) explains how to propose changes.
