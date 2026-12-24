# Quindeo feature requests

**December 23, 2026** · [New requests 51–65](#new-requests-5165) · [Original requests 1–50](#original-requests-150)

The original Claude document *Quindeo 2.0: what changed and what to build next* numbers 50 requests. Its tables, recovered from the earlier project session, record 49 built and one deferred. The numbers belong to this tracker and are independent of GitHub issue and pull request numbers.

## Original requests 1–50

The links point to the files that implement each feature. The baseline is `1b7e764`. “Built” means the capability is present in that snapshot. Agent support varies. See the [guide](GUIDE.md) and [compatibility notes](../COMPATIBILITY.md) for what was tested.

| ID | What the request covers | Status and code |
|---:|---|---|
| 1 | Jump to the terminal, editor or agent window | [Built](../Sources/Jump.swift) |
| 2 | Review changed files and send line comments | [Built](../Sources/Changes.swift) |
| 3 | Resume after a plan limit resets or use an available Codex reset | [Built](../Sources/LimitWatch.swift) |
| 4 | Keep the tightest usage limit visible in the strip | [Built](../Sources/Navigation.swift) |
| 5 | Alert at configurable thresholds and on reset | [Built](../Sources/LimitWatch.swift) |
| 6 | Preview and undo an agent turn, including new files | [Built](../Sources/Restore.swift) |
| 7 | Give a task a separate Git worktree and merge its changes back | [Built](../Sources/Workspace.swift) |
| 8 | Run project tests after edits and send failures back with a retry limit | [Built](../Sources/Checks.swift) |
| 9 | Commit selected files, open a pull request, follow checks and confirm merge | [Built](../Sources/PullRequest.swift) |
| 10 | Start work from a GitHub or Linear issue | [Built](../Sources/Issues.swift) |
| 11 | Get a second agent’s review | [Built](../Sources/Review.swift) |
| 12 | Hand a task to another agent with context | [Built](../Sources/Review.swift) |
| 13 | Order tasks, control concurrency and search past sessions | [Built](../Sources/Board.swift) · [Search](../Sources/Search.swift) |
| 14 | Separate work and personal accounts by project | [Built](../Sources/Accounts.swift) |
| 15 | Receive alerts, answer requests and reply by phone | [Built](../Sources/Phone.swift) |
| 16 | Follow and run sessions on another computer over SSH | [Built](../Sources/Remote.swift) |
| 17 | Schedule recurring jobs | [Built](../Sources/Jobs.swift) |
| 18 | Share instructions, skills and connectors between Claude Code and Codex | [Built](../Sources/AgentSetup.swift) |
| 19 | Track usage history, forecast limit exhaustion and set budgets | [Built](../Sources/UsageLog.swift) · [Pace](../Sources/UsageDesigns.swift) |
| 20 | Publicly signed and notarized download with automatic updates | **Deferred** · [Local signing only](../BUILDING.md) |
| 21 | Explain which sessions, models and helpers used a limit, and flag spikes | [Built](../Sources/LimitCauses.swift) |
| 22 | Read a timeline of session activity | [Built](../Sources/Timeline.swift) |
| 23 | Keep or undo an individual block of changes | [Built](../Sources/Blocks.swift) |
| 24 | Group sessions into projects and spaces | [Built](../Sources/Projects.swift) |
| 25 | Work across several repositories in a single chat | [Built for additional folders](../Sources/ChatWays.swift) |
| 26 | Choose sounds per event, count down pending requests and mute alerts when looking | [Built](../Sources/Alerts.swift) |
| 27 | Break down approval commands and highlight risky steps | [Built](../Sources/CommandParts.swift) |
| 28 | Find and clean up old, empty or test sessions | [Built](../Sources/Cleanup.swift) |
| 29 | Copy clean text or code and read replies aloud | [Built](../Sources/CleanText.swift) |
| 30 | Follow and merge requests on GitLab and Azure DevOps | [Built](../Sources/Forge.swift) · [GitLab issues](../Sources/Issues.swift) |
| 31 | Show agent status through an optional companion | [Built](../Sources/Companions.swift) |
| 32 | Set model and effort per chat or agent | [Built](../Sources/ChatOptions.swift) |
| 33 | Compare several agents attempting the same task in separate copies | [Built](../Sources/Contest.swift) |
| 34 | Fork a chat at an earlier reply | [Built](../Sources/ChatWays.swift) |
| 35 | Send a message during an active turn | [Built](../Sources/ChatWays.swift) |
| 36 | Ask for a plan first, then decide whether to proceed | [Built](../Sources/ChatWays.swift) |
| 37 | Reuse saved or recent messages | [Built](../Sources/Prompts.swift) |
| 38 | Rename and pin sessions | [Built](../Sources/Labels.swift) |
| 39 | Export an entire conversation as Markdown | [Built](../Sources/Conversation.swift) |
| 40 | Dictate a message on the Mac | [Built](../Sources/Mentions.swift) |
| 41 | Keep the Mac awake during active work | [Built](../Sources/Awake.swift) |
| 42 | Check connector availability | [Built](../Sources/ConnectorHealth.swift) |
| 43 | Recap tasks, commits, tokens and estimated API value | [Built](../Sources/Recap.swift) |
| 44 | Configure setup commands and ports per worktree | [Built](../Sources/CopySetup.swift) |
| 45 | Read and search an entire conversation | [Built](../Sources/Conversation.swift) |
| 46 | Mention project files with @ or drop them onto a message | [Built](../Sources/Mentions.swift) |
| 47 | Insert skills with a slash command | [Built](../Sources/Mentions.swift) |
| 48 | Start a fresh chat with a summary when context fills | [Built](../Sources/DetailViews.swift) |
| 49 | Open pages, sessions or unsent drafts through Quindeo links | [Built](../Sources/Links.swift) |
| 50 | Transfer settings to another Mac while leaving permissions and commands behind | [Built](../Sources/SettingsFile.swift) |

The original tracker kept the Next page, movable displays, hover settings, eight usage layouts, session costs, top four agents and project trust outside the numbered sequence. The [2.0 changelog](../CHANGELOG.md) covers these too. For request 25, select a folder in Changes to see its own diff and pull request controls. Request 30 includes Azure pull requests. Starting a chat from Azure Boards remains on the [roadmap](ROADMAP.md).

## New requests 51–65

These ideas come from public requests in comparable tools, checked against the Quindeo guide and source on December 23. The links support the user need. Scope, order and effort are proposals for Quindeo. A small change uses existing data and one interface. A medium change crosses views or changes stored state. A large change affects Git operations or window geometry.

### First four prototypes

All four work locally in the feature lab. None has been pushed, installed or released. The first two address mistakes during parallel work. The next two extend existing usage and alert controls.

| ID | User need and proposed behavior | Evidence | Effort | Status |
|---:|---|---|---|---|
| 51 | **Edit and reorder queued follow-ups.** Fix the middle of three messages without resending the first or losing an image. Pause delivery for that chat during the edit. Move ordinary pending messages up or down within that chat. | [Codex #28864](https://github.com/openai/codex/issues/28864), [#22895](https://github.com/openai/codex/issues/22895), [#60365](https://github.com/openai/codex/issues/60365) | Medium | [Local prototype](../Sources/Workflow.swift) |
| 52 | **Filter Sessions and Projects by recent activity.** Use the same cutoff across grouped and ungrouped lists. Retain pending work and restore the whole list in one click. | [Claude Code #98565](https://github.com/anthropics/claude-code/issues/98565), [#79100](https://github.com/anthropics/claude-code/issues/79100) | Small | [Local prototype](../Sources/Projects.swift) |
| 53 | **Export usage as JSON.** Save the selected days and agent with daily totals per project and model. Show unpriced tokens separately. This extends the usage dashboard in 19. The Markdown export in 39 covers conversation text. | [Claude Code #1549](https://github.com/anthropics/claude-code/issues/1549) | Small | [Local prototype](../Sources/UsageExport.swift) |
| 54 | **Set completion panel duration.** Give people longer to read results. Renew the timer on a second completion and leave approvals and manually opened panels alone. | [Open Island #507](https://github.com/Octane0411/open-vibe-island/issues/507) | Small | [Local prototype](../Sources/Alerts.swift) |

### Recommended next

**Start with 55 and 56.** A user switching between agents can lose a draft or forget a reply that still needs action. These two requests cover both sides of that interruption. Then prioritize 57 for parallel development on repositories with a separate release branch.

| ID | Request and acceptance check | Evidence | Effort | Status |
|---:|---|---|---|---|
| 55 | **Recover drafts per chat.** Switch between two sessions and reopen the app. Restore each draft to its own account and folder without sending. Allow clearing stored drafts and flag missing attachments. | [Claude Code #102536](https://github.com/anthropics/claude-code/issues/102536) | Medium | Proposed |
| 56 | **Mark a reply unread.** Put a reviewed reply back on Next in one click. Retain the reminder past the normal 12-hour window until explicitly cleared or read again. | [Codex #31082](https://github.com/openai/codex/issues/31082) | Medium | Proposed |
| 57 | **Choose the starting branch for a separate copy.** Preview the local branch and commit before creating the worktree. Leave the original checkout untouched and show the intended merge target. | [Codex #15768](https://github.com/openai/codex/issues/15768) | Large | Proposed |
| 58 | **Review committed changes only.** Compare a branch tip with its common ancestor with a chosen base. Keep uncommitted edits out of the review and label the two revisions. | [Codex #8404](https://github.com/openai/codex/issues/8404) | Medium | Proposed |
| 59 | **Bookmark a message.** Jump back to a decision or command, including after reopening a long conversation. Store a reference and handle a missing source log gracefully. | [Codex #23350](https://github.com/openai/codex/issues/23350), [Claude Code #60992](https://github.com/anthropics/claude-code/issues/60992) | Medium | Proposed |

### Additional candidates

| ID | Request and acceptance check | Evidence | Effort | Status |
|---:|---|---|---|---|
| 60 | **Expand unchanged code in a diff.** Reveal neighboring lines in either direction without losing the current comment or scroll position. | [Codex #68888](https://github.com/openai/codex/issues/68888) | Medium | Proposed |
| 61 | **Hide whitespace-only differences.** Offer a read-only preview, label the active filter, and require the full diff before undoing a block. | [Codex #21009](https://github.com/openai/codex/issues/21009) | Medium | Proposed |
| 62 | **Navigate session rows by keyboard.** Move through filtered rows with arrows or Control-N/P and open with Return. Editing text or reviewing an approval must keep normal input behavior. | [Vibe Island #283](https://github.com/vibeislandapp/vibe-island/issues/283) | Small | Proposed |
| 63 | **Tag individual sessions.** Let a tag such as “release” span folders and providers. Combine it with project, date and text filters. | [Claude Code #50031](https://github.com/anthropics/claude-code/issues/50031) | Medium | Proposed |
| 64 | **Remember a larger panel on an external display.** Offer a roomier reading size, constrain it to the visible screen, then reconnect the display and restore the choice. | [Notchi #95](https://github.com/sk-ruban/notchi/issues/95) | Large | Proposed |
| 65 | **Cycle through usage providers.** While the panel has focus, switch the strip between configured providers without visiting Settings. Allow returning to Automatic and skip unavailable accounts. | [Vibe Island #214](https://github.com/vibeislandapp/vibe-island/issues/214) | Small | Proposed |

### Prototype checks before release

- **51** — Queue three follow-ups in a synthetic chat and edit the second. Complete the current turn during editing. The original must stay unsent, a different chat must remain responsive, and the corrected message must keep its image and position. Relaunch still requires review. Arrow controls cover reordering. Drag and drop remains open.
- **52** — Select three days, open a project and switch back. Check the cutoff, unresolved approvals, pending follow-ups and tasks. The project cost still uses 30 days.
- **53** — Choose seven days and one provider. Compare daily new tokens with the chart. Check two projects with identical names and one unpriced model. The saved file contains project and model names, so review before sharing.
- **54** — Try two completions in quick succession. Interact with the panel, then open an approval. Neither should close on the old timer. Confirm that a manual open stays open and an older settings file still loads.
