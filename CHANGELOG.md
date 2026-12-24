# Changelog

## 2.1.0

The numbers refer to the [request list](Docs/REQUESTS.md).

**Strip, panel and displays**

- The strip shows the four agents you use most beside a MacBook camera too, two on each side, each with its own tightest limit. It is wider than before and may cover some menu bar items. Turn the row off in Settings to get the small strip back. (101)
- ⌥⌘U in the panel switches the strip between your plans, then back to Automatic. (65)
- Choose a larger or smaller panel for each external display. (64, 93)
- Show an icon in the menu bar. With it, you can hide the strip on every display. (92)
- Open the whole panel by resting on the strip, and choose whether approvals and questions open it by themselves. (94, 95)
- Choose how long the panel stays open after an agent finishes. (54)
- **Session windows** follow up to four sessions in small floating windows, where you can also reply. (100)

**Drafts and messages**

- Quindeo keeps an unsent reply for each chat, also after a restart. (55)
- Edit queued messages and change their order. (51)
- Return can send a message, with Shift-Return for a new line. Spelling can be checked while you write. Both are off until you turn them on. (84, 87)
- Save up to nine models with an effort and pick one with ⌃1 to ⌃9. (85)
- **Ask on the side** opens a second chat for a question and changes no files. (88)
- Copy a plan or start it in a new chat. (99)

**Reading**

- Jump between your own messages, bookmark any message, and keep your place while an agent writes. (59, 66, 70)
- Choose the text size of replies, show them as raw text, and read right-to-left languages in the right direction. (67, 82, 86)
- Comment on parts of a reply, then add all comments to one message. (83)
- Open every step in Activity at once, see helpers of helpers as a tree, and see roughly what fills a chat's context. (68, 78, 90)

**Sessions and projects**

- Mark a reply unread, tag sessions, and show only recent activity. (52, 56, 63)
- Archive sessions yourself or after 7 to 90 quiet days. Archiving only hides them. (72, 73)
- Give a project a color, see the branch of each session, and put pinned sessions in order. (71, 76, 91)
- Move through sessions with the arrow keys and open one with Return. (62)
- **Find the moved folder** takes a project's settings to its new place. Quindeo asks again whether you trust it. (74)
- Save token use for the chosen days and agent as JSON. (53)

**Changes and separate copies**

- Review only committed changes, show more lines around a change, hide changes in spacing, and see the changed words in a line. (58, 60, 61, 81)
- Open every changed file at once, and see changes in several repositories. (69, 89)
- Show the diff that a command of your own prints. It runs only when you pick it, in a folder you trust. (80)
- Tell a second reviewer what to look for in each project. (79)
- Start a separate copy from any local branch, start a chat in an existing worktree, and choose what new branches start with. (57, 75, 77)

**Terminals and other computers**

- Choose the terminal that continues a session, and go straight to a tmux pane. (96, 97)
- Open a port of another computer on this Mac only. Nothing starts by itself. (98)

**Fixes**

- Reviewing a paused message, using a message again or undoing changes no longer replaces a reply you had started.
- Phone access says when a file of the phone page is missing, instead of serving a blank page. Quindeo reads those files only from its own app.
- The web demo picks its pictures from a fixed list.
- A queued message or a quick reply to a Codex chat no longer fails with “already has an active writer”. When Codex keeps a chat open in Terminal or in the background, Quindeo says so and holds your message in the queue.
- Showing a session's window finds its tab in Terminal again, also for Codex chats that run in Codex's background service.
- The message box of a new chat no longer reaches past the edge of the panel when the effort menu is shown.

## 2.0.0

- Perch is now called **Quindeo**, after *quinde*, an Andean word for hummingbird. Entries for older versions use the new name too. The first start copies your chats, settings and provider tools from Perch and leaves the originals alone. `perch://` links and settings files saved by Perch still work. See [Moving from Perch](BUILDING.md#moving-from-perch).
- Added **Next**, the page Quindeo opens on. It lists what needs you in order: requests that block an agent, failed runs, paused messages, finished replies and plan windows close to their limit.
- Drag the compact strip anywhere on a display without a notch. The tray opens from that spot. Every display keeps its own position across restarts, reconnects and resolution changes, with no limit on the number of displays.
- Added per-display settings to always show a strip, show it only while agents are busy, or hide it. You can also pick a position without dragging and copy the setup to your other external displays.
- **Usage** shows your plan, each limit and its reset time for Claude Code, Codex, Antigravity and Grok Build, plus free resets that Codex has granted you. Each CLI answers with its own sign-in. A check sends no prompt.
- The hover preview shows plan usage while no agent is running.
- **Go to window** brings forward the terminal tab, editor or app where an agent is running.
- **Changes** shows what is different in a session's Git folder. Click a line to comment, then send every comment to the agent in one message. A request to edit a file now shows the edit itself.
- **Undo** returns a project to how it was before any agent turn, including new files that were never committed. You see the exact changes first, and the undo can itself be undone. Restore points live in Quindeo’s own folder, not in your Git history.
- **Work in a separate copy** gives a new chat its own Git worktree and branch. Quindeo copies the ignored files you list in `.worktreeinclude`, warns when two copies change the same file, finds conflicts before it merges, and never drops work when you remove a copy.
- **Tests** runs a command you choose after each turn that changes files. A failure goes back to the agent, up to a number of tries you set, before you hear that the work is done.
- **Pull request** commits the files you tick, pushes the branch and opens the pull request. Quindeo then follows its checks, sends a failed one to the agent, and merges when you confirm.
- **Start from an issue** lists open GitHub issues for a project, or Linear issues assigned to you, and writes the first message for you to edit. A pull request made from that chat closes the issue when it merges.
- **Second opinion** asks Codex or Claude Code to review a session's changes. The reviewer can only read. Its notes appear beside the code, and you tick the ones to send.
- **Hand off** opens a new chat with another agent in the same folder, with the requests, the files changed so far and what to do next written out for you to edit.
- **Tasks** replaces Chat. Line up work on a board, put it in order and choose how many tasks run at once. A task waits while its folder is busy, its plan limit is reached or a budget is used up.
- **Search inside conversations** finds words in past Codex and Claude Code sessions.
- **Usage** has eight layouts: Headline, Rings, Pace, Agenda, Columns, Batteries, Focus and Grid. The strip follows the one you choose. Pace estimates when a limit will run out.
- **Tokens and budgets** shows tokens by day, project and model. Set a daily share of a weekly limit or weekly tokens for a project, and Quindeo warns you once and can hold tasks and jobs.
- **Cost** shows what each session, project and model would cost through the API, split into input, cache write, cache read and output. Quindeo uses the agent’s own figure when it records one. Otherwise it estimates from the tokens and the provider’s prices, and marks the figure with ≈.
- On a display without a camera, the strip shows the four agents you use most, each with its tightest limit. The list follows your use from day to day.
- Quindeo asks once before an agent first starts in a folder, and names the project’s own agent settings if it has any. Settings lists the folders you trust.
- **Agent setup** shares one set of instructions, skills and connectors between Claude Code and Codex, and can undo its last change.
- **Second accounts** keep another Claude Code or Codex account signed in beside the first. Choose one per project and see the usage of both.
- **Other computers** starts, follows and answers Claude Code and Codex on a server or another Mac over SSH, with your own keys.
- **Phone** opens a page where you allow, deny and reply from your phone. Tailscale carries it to your own devices, and it is off until you turn it on. Alerts can wait until you leave your Mac.
- A session shows how full its context is when the provider reports it.
- **Recurring jobs** send a message to a new chat on the days and time you choose, in the project folder or in a separate copy.
- Quindeo notices when a plan limit stops a Claude Code or Codex session and offers to continue it after the reset. Settings can do this for every stopped session.
- Use a free Codex reset from the Usage page, after a confirmation.
- The compact strip shows your tightest plan limit without hovering. Choose one provider or turn it off in Settings.
- Alerts when a limit passes 75% and 90%, and when it resets. Type your own percentages in Settings.
- Choose how long to hover before the preview opens, from 0.1 to 3600 seconds. The default is now 0.5 seconds instead of 2.5.
- **What used it** on the Usage page lists the sessions, projects, models and helper agents behind each Claude Code or Codex limit. The parts are an estimate. Quindeo also warns when a limit rises unusually fast, and `quindeo usage` prints the same in Terminal.
- Choose a sound for each kind of event: an agent needs you, finishes, fails, or a plan limit is close. Quindeo stays quiet when you are already looking at that agent, counts down while a question waits, and calls again for the last 30 seconds.
- A request to run a command is split into its steps. Each says what it does in plain words, and risky ones stand out.
- **Clean up** on the Sessions page finds old, test and empty Claude Code and Codex sessions, shows their size and puts them away in a way you can undo.
- Copy a reply, its plain words or only its code without stray spaces and prompt signs, or have it read aloud by your Mac.
- **Activity** lists every step of a Claude Code or Codex session with its time, length, command or file, including what helper agents did. **Conversation** shows the whole chat, laid out, with search, and saves it as a Markdown file.
- **Keep** or **Undo** each part of a change on its own. Quindeo saves the project first and leaves a file alone if it changed after you looked.
- **Projects** groups sessions by folder, with their cost for 30 days, and **spaces** group projects.
- Choose the model and effort for a chat, or a usual one for each agent. The list comes from the agent's own CLI.
- **Plan first** asks Claude Code or Codex for a plan and changes nothing until you choose **Carry out the plan**.
- **Send now** reaches a working agent during its turn. **Fork** starts another chat from any reply and leaves the first one as it is.
- Let an agent change more than one folder. Quindeo asks if you trust each one.
- **Give it to several agents** sends one task to up to four agents, each in its own copy, and compares the results.
- Type **@** for a file or **/** for a skill, drop files on a message, dictate it, or use a saved or recent message.
- **Set up each copy** with a command of your own. Every separate copy also gets its own port number in `QUINDEO_PORT`.
- Name and pin sessions, and start fresh with a summary when a chat fills its context.
- **Recap** sums up today, yesterday or this week: tasks, your commits, tokens and API value.
- Quindeo opens merge requests on GitLab and pull requests on Azure DevOps, follows their checks and merges when you confirm. It can start from a GitLab issue.
- Keep the Mac awake while an agent works, if you turn it on. The display can still sleep.
- **Check connections** in Agent setup shows which connectors answer.
- `quindeo://` links open a session or a page, or fill in a new message. A link never sends one.
- Save your settings to a file and load them on another Mac. Trusted folders, rules, accounts and commands are left out.
- The companion shows when an agent failed or everything is quiet.
- A finished subagent no longer opens the tray or adds an Inbox card. The parent session reports the result.
- A paused message whose session is gone now opens in a new chat instead of being lost.
- The build leaves only the ZIP in the source folder, so Spotlight no longer lists extra copies of Quindeo.

## 1.4.5

- Show a compact widget on every extended display and put the full tray on the clicked display or the one under the pointer.
- Keep one shared expanded tray with the same editor and scroll state across displays.
- Reconcile display changes when a monitor disconnects, reconnects or is rearranged.

## 1.4.4

- Bound the local bridge’s connection count and request read time.
- Prepared a reproducible source tree, CI checks and community templates.

## 1.4.3

- Stopped hidden relative timestamps from forcing tray updates.
- Kept the quick open, delayed hover preview and 120 Hz motion behavior.

## 1.4.2

- Added reported prompt-cache usage for Codex and Claude.
- Kept the native tray anchored to the top of the display.
