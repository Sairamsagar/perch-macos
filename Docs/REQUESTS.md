# Quindeo feature requests

**December 23, 2026** · [New requests 51–65](#new-requests-5165) · [New requests 66–101](#new-requests-66101) · [Original requests 1–50](#original-requests-150)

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

Requests 51–101 are built and have automated checks. None has been released. The first two address mistakes during parallel work. The next two extend existing usage and alert controls.

| ID | User need and proposed behavior | Evidence | Effort | Status |
|---:|---|---|---|---|
| 51 | **Edit and reorder queued follow-ups.** Fix the middle of three messages without resending the first or losing an image. Pause delivery for that chat during the edit. Move ordinary pending messages up or down within that chat. | [Codex #28864](https://github.com/openai/codex/issues/28864), [#22895](https://github.com/openai/codex/issues/22895), [#60365](https://github.com/openai/codex/issues/60365) | Medium | [Local prototype](../Sources/Workflow.swift) |
| 52 | **Filter Sessions and Projects by recent activity.** Use the same cutoff across grouped and ungrouped lists. Retain pending work and restore the whole list in one click. | [Claude Code #98565](https://github.com/anthropics/claude-code/issues/98565), [#79100](https://github.com/anthropics/claude-code/issues/79100) | Small | [Local prototype](../Sources/Projects.swift) |
| 53 | **Export usage as JSON.** Save the selected days and agent with daily totals per project and model. Show unpriced tokens separately. This extends the usage dashboard in 19. The Markdown export in 39 covers conversation text. | [Claude Code #1549](https://github.com/anthropics/claude-code/issues/1549) | Small | [Local prototype](../Sources/UsageExport.swift) |
| 54 | **Set completion panel duration.** Give people longer to read results. Renew the timer on a second completion and leave approvals and manually opened panels alone. | [Open Island #507](https://github.com/Octane0411/open-vibe-island/issues/507) | Small | [Local prototype](../Sources/Alerts.swift) |

### Drafts, reminders and branches

A user switching between agents can lose a draft or forget a reply that still needs action. 55 and 56 cover both sides of that interruption. 57 helps with parallel development on repositories that have a separate release branch.

| ID | Request and acceptance check | Evidence | Effort | Status |
|---:|---|---|---|---|
| 55 | **Recover drafts per chat.** Switch between two sessions and reopen the app. Restore each draft to its own account and folder without sending. Allow clearing stored drafts and flag missing attachments. | [Claude Code #102536](https://github.com/anthropics/claude-code/issues/102536) | Medium | [Local prototype](../Sources/ReplyDraft.swift) |
| 56 | **Mark a reply unread.** Put a reviewed reply back on Next in one click. Retain the reminder past the normal 12-hour window until explicitly cleared or read again. | [Codex #31082](https://github.com/openai/codex/issues/31082) | Medium | [Local prototype](../Sources/NextSteps.swift) |
| 57 | **Choose the starting branch for a separate copy.** Preview the local branch and commit before creating the worktree. Leave the original checkout untouched and show the intended merge target. | [Codex #15768](https://github.com/openai/codex/issues/15768) | Large | [Local prototype](../Sources/CopyBranch.swift) |
| 58 | **Review committed changes only.** Compare a branch tip with its common ancestor with a chosen base. Keep uncommitted edits out of the review and label the two revisions. | [Codex #8404](https://github.com/openai/codex/issues/8404) | Medium | [Local prototype](../Sources/DiffReview.swift) |
| 59 | **Bookmark a message.** Jump back to a decision or command, including after reopening a long conversation. Store a reference and handle a missing source log gracefully. | [Codex #23350](https://github.com/openai/codex/issues/23350), [Claude Code #60992](https://github.com/anthropics/claude-code/issues/60992) | Medium | [Local prototype](../Sources/SessionNotes.swift) |

### Review, lists and displays

| ID | Request and acceptance check | Evidence | Effort | Status |
|---:|---|---|---|---|
| 60 | **Expand unchanged code in a diff.** Reveal neighboring lines in either direction without losing the current comment or scroll position. | [Codex #68888](https://github.com/openai/codex/issues/68888) | Medium | [Local prototype](../Sources/DiffReview.swift) |
| 61 | **Hide whitespace-only differences.** Offer a read-only preview, label the active filter, and require the full diff before undoing a block. | [Codex #21009](https://github.com/openai/codex/issues/21009) | Medium | [Local prototype](../Sources/DiffReview.swift) |
| 62 | **Navigate session rows by keyboard.** Move through filtered rows with arrows or Control-N/P and open with Return. Editing text or reviewing an approval must keep normal input behavior. | [Vibe Island #283](https://github.com/vibeislandapp/vibe-island/issues/283) | Small | [Local prototype](../Sources/Sessions.swift) |
| 63 | **Tag individual sessions.** Let a tag such as “release” span folders and providers. Combine it with project, date and text filters. | [Claude Code #50031](https://github.com/anthropics/claude-code/issues/50031) | Medium | [Local prototype](../Sources/SessionNotes.swift) |
| 64 | **Remember a larger panel on an external display.** Offer a roomier reading size, constrain it to the visible screen, then reconnect the display and restore the choice. | [Notchi #95](https://github.com/sk-ruban/notchi/issues/95) | Large | [Local prototype](../Sources/NotchLayout.swift) |
| 65 | **Cycle through usage providers.** While the panel has focus, switch the strip between configured providers without visiting Settings. Allow returning to Automatic and skip unavailable accounts. | [Vibe Island #214](https://github.com/vibeislandapp/vibe-island/issues/214) | Small | [Local prototype](../Sources/PlanUsage.swift) |

### Prototype checks before release

- **51** — Queue three follow-ups in a synthetic chat and edit the second. Complete the current turn during editing. The original must stay unsent, a different chat must remain responsive, and the corrected message must keep its image and position. Relaunch still requires review. Arrow controls cover reordering. Drag and drop remains open.
- **52** — Select three days, open a project and switch back. Check the cutoff, unresolved approvals, pending follow-ups and tasks. The project cost still uses 30 days.
- **53** — Choose seven days and one provider. Compare daily new tokens with the chart. Check two projects with identical names and one unpriced model. The saved file contains project and model names, so review before sharing.
- **54** — Try two completions in quick succession. Interact with the panel, then open an approval. Neither should close on the old timer. Confirm that a manual open stays open and an older settings file still loads.

## New requests 66–101

The same method found these on December 23. Each linked issue was open on that day. All 35, and 101, are prototypes with automated checks. [What still needs a person](#checks-by-hand-for-55101) lists the parts no test here covers.

### Reading

| ID | Request and what it does | Evidence | Effort | Status |
|---:|---|---|---|---|
| 66 | **Jump between your own prompts.** Buttons and ⌥↑/⌥↓ in Conversation. A focused text field keeps its keys. | [Claude Code #70678](https://github.com/anthropics/claude-code/issues/70678) | Small | [Local prototype](../Sources/ReadingPlace.swift) |
| 67 | **Text size of replies.** Five sizes for replies, messages and Activity details. The rest of the panel stays the same. | [Claude Code #50543](https://github.com/anthropics/claude-code/issues/50543) | Small | [Local prototype](../Sources/RichText.swift) |
| 68 | **Open every step in Activity.** New steps open too. A step you close stays closed. | [Codex #16415](https://github.com/openai/codex/issues/16415), [Codex #23868](https://github.com/openai/codex/issues/23868) | Small | [Local prototype](../Sources/Timeline.swift) |
| 69 | **Open every file in Changes.** Up to about 4,000 lines. A file you close stays closed after a refresh. | [Claude Code #61280](https://github.com/anthropics/claude-code/issues/61280) | Small | [Local prototype](../Sources/Changes.swift) |
| 70 | **Keep your place while an agent writes.** Turn off scrolling to new messages. A button shows that something arrived below. | [Claude Code #99736](https://github.com/anthropics/claude-code/issues/99736), [Codex #23517](https://github.com/openai/codex/issues/23517) | Medium | [Local prototype](../Sources/ReadingPlace.swift) |
| 78 | **See what fills the context.** A rough split by text length. The provider does not report one. | [Codex #29783](https://github.com/openai/codex/issues/29783) | Medium | [Local prototype](../Sources/ContextSplit.swift) |
| 82 | **Show replies as raw text.** Every Markdown sign, for copying and checking. | [Claude Code #117799](https://github.com/anthropics/claude-code/issues/117799) | Small | [Local prototype](../Sources/ReplyNotes.swift) |
| 83 | **Comment on parts of a reply.** Collect notes on paragraphs, lists or code, then add them to one message. | [Claude Code #95237](https://github.com/anthropics/claude-code/issues/95237) | Medium | [Local prototype](../Sources/ReplyNotes.swift) |
| 86 | **Right-to-left text.** Each paragraph follows its first letter. Code stays left to right. | [Claude Code #38005](https://github.com/anthropics/claude-code/issues/38005), [Codex #19504](https://github.com/openai/codex/issues/19504) | Medium | [Local prototype](../Sources/TextSide.swift) |
| 90 | **Tree of helpers.** Helpers of helpers appear indented, with status, time and tokens. | [Claude Code #24537](https://github.com/anthropics/claude-code/issues/24537) | Medium | [Local prototype](../Sources/HelperTree.swift) |

### Sessions and projects

| ID | Request and what it does | Evidence | Effort | Status |
|---:|---|---|---|---|
| 71 | **Project colors.** Eight colors or none, on session and project rows. | [Claude Code #103436](https://github.com/anthropics/claude-code/issues/103436), [Claude Code #96309](https://github.com/anthropics/claude-code/issues/96309) | Small | [Local prototype](../Sources/ProjectColors.swift) |
| 72 | **Archive quiet sessions by themselves.** After 7 to 90 days. Anything pinned, tagged, waiting or queued stays. No log is touched. | [Codex #13457](https://github.com/openai/codex/issues/13457) | Medium | [Local prototype](../Sources/Archive.swift) |
| 73 | **Archive and restore.** A switch shows archived sessions. New activity brings one back. | [Claude Code #67835](https://github.com/anthropics/claude-code/issues/67835), [Claude Code #102116](https://github.com/anthropics/claude-code/issues/102116), [Codex #27207](https://github.com/openai/codex/issues/27207) | Medium | [Local prototype](../Sources/Archive.swift) |
| 74 | **Find a project folder that moved.** Quindeo’s settings for the project follow, but trust does not. Codex chats go on in the new folder. Claude Code chats start fresh with a summary. | [Codex #15347](https://github.com/openai/codex/issues/15347), [Codex #11022](https://github.com/openai/codex/issues/11022) | Large | [Local prototype](../Sources/FolderMoves.swift) |
| 76 | **Branch on each session.** Reads the current branch or commit without starting Git. | [Claude Code #60097](https://github.com/anthropics/claude-code/issues/60097) | Small | [Local prototype](../Sources/CheckoutLabel.swift) |
| 88 | **Ask on the side.** Forks the chat for a question, in plan mode, so it changes no files. | [Codex #43207](https://github.com/openai/codex/issues/43207) | Small | [Local prototype](../Sources/ChatWays.swift) |
| 91 | **Order of pinned sessions.** Move a pin up or down. | [Claude Code #75511](https://github.com/anthropics/claude-code/issues/75511) | Small | [Local prototype](../Sources/Labels.swift) |
| 99 | **Copy a plan or start it in a new chat.** The plan becomes a message you can edit in a fresh chat. | [Codex #10561](https://github.com/openai/codex/issues/10561), [Codex #10948](https://github.com/openai/codex/issues/10948) | Medium | [Local prototype](../Sources/SessionNotices.swift) |

### Git and review

| ID | Request and what it does | Evidence | Effort | Status |
|---:|---|---|---|---|
| 75 | **Start in an existing worktree.** New chat lists the project’s other worktrees. | [Codex #22316](https://github.com/openai/codex/issues/22316), [Codex #12863](https://github.com/openai/codex/issues/12863) | Medium | [Local prototype](../Sources/Worktrees.swift) |
| 77 | **Branch prefix.** Choose what the branches of separate copies start with. | [Claude Code #85998](https://github.com/anthropics/claude-code/issues/85998) | Small | [Local prototype](../Sources/Workspace.swift) |
| 79 | **Review instructions.** Tell the second opinion what to look for, per project. | [Codex #10874](https://github.com/openai/codex/issues/10874) | Small | [Local prototype](../Sources/Review.swift) |
| 80 | **Your own diff command.** Shows what your command prints as a read-only diff. It runs only when you pick it, in a trusted folder. | [Codex #37277](https://github.com/openai/codex/issues/37277) | Medium | [Local prototype](../Sources/OwnDiff.swift) |
| 81 | **Mark the changed words in a line.** Pairs removed and added lines that are alike. | [Codex #35496](https://github.com/openai/codex/issues/35496) | Medium | [Local prototype](../Sources/LineMarks.swift) |
| 89 | **Changes in several repositories.** Finds repositories up to two folders down and counts the changed files in each. | [Claude Code #99042](https://github.com/anthropics/claude-code/issues/99042) | Medium | [Local prototype](../Sources/RepoScan.swift) |

### Writing and terminals

| ID | Request and what it does | Evidence | Effort | Status |
|---:|---|---|---|---|
| 84 | **Return sends.** Shift-Return starts a line. An open input method keeps its Return. | [Claude Code #96608](https://github.com/anthropics/claude-code/issues/96608) | Small | [Local prototype](../Sources/Composer.swift) |
| 85 | **Model presets.** Up to nine named models with an effort, on ⌃1 to ⌃9. | [Codex #35340](https://github.com/openai/codex/issues/35340) | Medium | [Local prototype](../Sources/Presets.swift) |
| 87 | **Check spelling.** Underlines words and never changes them. | [Codex #11846](https://github.com/openai/codex/issues/11846) | Small | [Local prototype](../Sources/Composer.swift) |
| 96 | **Preferred terminal.** Opens a resume command in the app you choose. | [Open Island #698](https://github.com/Octane0411/open-vibe-island/issues/698) | Medium | [Local prototype](../Sources/TerminalChoice.swift) |
| 97 | **Go to a tmux pane.** Selects the pane, then brings its terminal forward. | [Vibe Island #218](https://github.com/vibeislandapp/vibe-island/issues/218), [Vibe Island #256](https://github.com/vibeislandapp/vibe-island/issues/256) | Medium | [Local prototype](../Sources/Tmux.swift) |
| 98 | **Open a port of another computer.** Forwards it over SSH to this Mac only. Nothing starts by itself. | [Codex #21294](https://github.com/openai/codex/issues/21294) | Medium | [Local prototype](../Sources/Forwards.swift) |

### Panel and displays

| ID | Request and what it does | Evidence | Effort | Status |
|---:|---|---|---|---|
| 92 | **Menu bar icon.** Opens the panel, so you can hide the strip on every display. | [Vibe Notch #58](https://github.com/farouqaldori/vibe-notch/issues/58) | Large | [Local prototype](../Sources/MenuBar.swift) |
| 93 | **Smaller panel.** A lower panel for each external display. | [Vibe Notch #41](https://github.com/farouqaldori/vibe-notch/issues/41) | Medium | [Local prototype](../Sources/NotchLayout.swift) |
| 94 | **Open the whole panel on hover.** Leaves the keyboard with your editor until you click. | [Open Island #701](https://github.com/Octane0411/open-vibe-island/issues/701) | Medium | [Local prototype](../Sources/HoverStay.swift) |
| 95 | **Choose what opens the panel.** Separate switches for approvals and questions. | [Open Island #622](https://github.com/Octane0411/open-vibe-island/issues/622) | Small | [Local prototype](../Sources/Alerts.swift) |
| 100 | **Session windows.** Follow up to four sessions in small floating windows and reply from there. | [Codex #13036](https://github.com/openai/codex/issues/13036) | Large | [Local prototype](../Sources/PopOut.swift) |
| 101 | **Four agents beside the camera.** The strip on a MacBook display shows the four most used agents, as on other displays, each with its own limit. | Requested directly | Small | [Local prototype](../Sources/TopAgents.swift) |

### Checks by hand for 55–101

Tried on 24 December 2026 on a MacBook with macOS 27, with real Claude Code and Codex chats in a throwaway project:

- **55** — A draft and its image came back in a new store. A missing image is noticed, and nothing is sent without it.
- **57, 75, 77** — Chats started from another branch and in an existing worktree, and the copy was merged.
- **74** — After a project moved, its Codex chat went on at the new place.
- **64, 93** — Strips and the panel on a second, virtual display, also after unplugging it.
- **84** — Return during an open composition sends nothing. The composition was made by the test, not by an input method.
- **96, 97** — Terminal, and tmux with and without a window that shows it.
- **98** — A port through a real SSH connection to the same Mac. Every ssh ended on quit.
- Every control on the main pages has a name for VoiceOver.

Still to try by hand:

- **62, 66, 84, 85, 87** — Use the keys with a real Japanese or Chinese input method and with VoiceOver speaking.
- **70** — Scroll up in a long conversation while an agent writes, also on macOS 14.
- **74** — Copies made before a project moved need `git worktree repair`.
- **92, 94, 95** — Hide every strip, then open Quindeo from the menu bar, the shortcut and a request.
- **96** — Try iTerm2, Ghostty and the other terminals. Only Terminal and iTerm2 can select an exact tab.
- **101** — Open an app with many menus and check which menu bar items the wider strip covers.
- **100** — Reply from a session window while the main panel holds a different draft. “Fork from this reply” there still opens in the main panel.

Known limit: Codex 0.180 runs its Terminal chats in a background service that holds a chat for a while after its window closes. Quindeo can't reply to that chat until the service lets go.
