# Quindeo user guide

This is the full reference for each part of the app. New here? Start with the [README](../README.md), then come back for details.

Quindeo launches compact. Click either side of the camera, or press **Control Option Space**, to open the full tray. Escape and the × button collapse it. Pin keeps it open. Settings contains Quit Quindeo and the optional animated companions. Turning on companions restores the previously selected character.

**Peek on hover** is enabled by default. Rest the pointer over the collapsed strip for half a second, or set your own delay in Settings, from 0.1 to 3600 seconds. A small preview shows active work, pending reviews or provider availability. Move into it to keep it open. Move away for 210 ms to retract it, or click to open the full panel. Hover leaves keyboard focus in your editor. After you press Escape, move out and back to peek again. Disable Peek on hover in Settings to use clicks alone. Reduce Motion in macOS skips the animations and keeps the same wait.

**Multiple displays.** A compact Quindeo strip appears on each extended display, for any number of displays. On a MacBook display it stays beside the camera. On a display without a notch it starts below the menu bar, and you can drag it anywhere on that screen. The tray opens from wherever you leave it. Drop the strip near its original spot to reset it. **Settings → Displays** also sets a position from a menu, shows a strip only while agents are busy, or hides it. Quindeo remembers each display separately, so unplugging a monitor or changing its resolution keeps your layout.

Click a strip or move the pointer to that display and press **Control Option Space** to open the tray there. All displays share Sessions, Inbox and your draft. Mirrored screens share the source widget.

See the [design sources, architecture and motion measurements](../Design/README.md) or open the [offline preview](../Site/index.html) to compare 14-inch and 16-inch layouts.

## Trying the local prototypes

- **Inbox or a session’s Latest tab** — Choose the pencil beside a queued follow-up. The queue for that chat waits until you choose **Save** or **Keep original**. The arrows change the order within one chat. Paused messages still require review and automatic continuations keep their scheduled time. Unsaved edits disappear on quit. The original waits for review on relaunch.
- **Sessions and Projects** — The clock menu filters by the last 24 hours, 3 days, 7 days or 30 days. The filter follows you between the two views. Choose **All time** to reset. Active work, requests and pending follow-ups stay visible. Projects with pending tasks also stay in the list.
- **Usage → Tokens and budgets** — Select the date range and agent, then use the export button on the token chart. Save a JSON file containing all matching projects and models, including local project names. Project numbers distinguish same-name folders within that export. The file omits prompts, full paths and session IDs. Unpriced tokens appear separately. API estimates are separate from plan charges.
- **Settings → Expand when a session finishes** — Choose 7 seconds (the default), 15, 30, 60 or **Until dismissed**. The next completion restarts a running countdown. Interacting with the panel stops it. Approvals keep the panel open.

- **A session** — Quindeo keeps an unsent reply for each session until you send or clear it. The three-dot menu tags, colors, archives or marks a session unread, and asks a question on the side. The window icon opens the session in a small window of its own.
- **Conversation** — Bookmark a message, jump between your prompts with ⌥↑ and ⌥↓, or show the raw text with #. Hover over part of a reply to comment on it. **Add to message** collects the comments and sends nothing.
- **Sessions** — Use the arrow keys or Control-N and Control-P, then Return. The tag menu filters across projects. The box icon shows archived sessions. Archiving only hides them in Quindeo.
- **Changes** — Compare the working tree, the commits since another branch, or the output of your own command. Hide whitespace or show more lines around a change. These previews are read-only.
- **New chat** — A separate copy can start from any local branch. You can also pick a worktree you already have.
- **Message field** — Settings can make Return send and check spelling. Save a model and effort as a preset in the model menu and choose it with ⌃1 to ⌃9.
- **Settings** — Choose the text size, what opens the panel by itself, a menu bar icon, the panel size for each external display, a terminal for resume commands and a prefix for new branches. **Other computers** can open a remote port on this Mac.
- **Moved project** — In Projects, choose **Find the moved folder…** on a project whose folder is gone. You trust the new folder again before an agent runs there.

## What each page does

- **Next** opens first and answers one question: what should I do now? A request that blocks an agent comes first, then failed runs, paused messages, finished replies from the last 12 hours, and plan windows above 85%. Opening a session marks its reply as read. Use the check mark or **Clear replies** to dismiss them, and a newer reply brings a session back.
- **Providers** shows every supported CLI. The featured provider follows your last selection in the composer. Select any card for its local launch command, setup guide, sessions and New chat. The copy icon beside the path gives you a quoted Terminal command for first-time sign-in.
- **New chat** lets you choose an installed CLI and a trusted project folder. Type a message and press Command Return. Sign in through the CLI first. The first time you use a folder for a chat, review, task or job, Quindeo asks if you trust it, because a project’s settings can start its own programs. Settings lists the folders you trust, and you can take each one back. Codex also keeps its own list in `~/.codex/config.toml` and adds a project when a chat starts there, so remove it there too. Once Codex trusts a project, the project’s own connectors can start even for a plan or a review that only reads. The project’s code, instructions and tools can run with your local permissions. Prompts and attachments use the CLI’s provider and plan.
- **Sessions** shows work that needs a response first, then running and completed sessions. Click a row for the latest reply, usage, elapsed session time and available subagent details. Use the Terminal icon to copy a resume command. Use the plus menu, Command V or drag and drop for an image where supported. The three-dot menu names, pins, forks, hands off or saves a session. The copy menu takes a reply, its plain words or only its code, and the speaker reads it aloud with your Mac’s own voice. **Clean up** (the box icon) lists test, empty and unused sessions with their size. Claude Code sessions go to the Trash. Codex archives its own, which `codex unarchive` reverses, so they keep their space.
- **Requests** show the whole command first, exactly as it will run, then split it into steps and say what each does. Red steps delete, overwrite or publish something, or run code nobody has read. Quindeo explains the commands it knows and can miss a risk, so the full request is always there to read. A request from Terminal counts down, because the agent stops waiting after about two minutes.
- **Inbox** keeps completion cards, photos, comparisons and queued follow-ups. Review a paused message before sending. Quit and relaunch pauses pending sends to avoid duplicate work. A live terminal approval expires after about 115 seconds and falls back to the CLI’s own handling. A pending approval cannot outlive its requesting process.
- **Tasks** has a board of work you line up, recurring jobs and your chats. Quindeo starts board tasks in order, two at once unless you change it, and one at a time in each folder unless a task uses its own copy. A task waits, and says why, while its provider is at a plan limit or a budget you set is used up. **Chats** lists local conversation copies. The trash button removes that chat copy and associated completion cards. Source logs remain under the agent’s control and can still appear in Sessions.
- **Usage** has eight layouts: Headline, Rings, Pace, Agenda, Columns, Batteries, Focus and Grid. Choose one from the menu on the page or in Settings, and the strip follows it. Pace estimates when a limit runs out from your average speed since it began. **What used it** lists the sessions, models and helper agents behind a Claude Code or Codex limit. Its parts follow what the tokens would cost, because no provider publishes how tokens become percentages. **Tokens and budgets** shows Codex and Claude Code tokens by day, project and model for the last month, read from logs on this Mac, and lets you set a daily share of a weekly limit or weekly tokens for a project. These token counts are estimates, because Claude Code can log fewer than it used.
- The page covers your account: the plan, each limit with its percentage and reset time, and any free resets, for Claude Code, Codex, Antigravity and Grok Build. Quindeo asks each installed CLI, which uses its own sign-in. It reads no token or cookie, starts no session and sends no prompt. It checks when you open the page and every 10 minutes, which you can turn off in Settings. Grok reports no percentage on its free plan. Below that are local session counts and reported tokens for all 13 providers. A dash means no count was reported. Choose a row to see session details and reported cached input, total input and generated output. Quindeo reuses the selected thread for follow-ups and shows cache counts supplied by the provider. Codex and Claude rows also include plan windows. Codex reads logs and protocol events. Connect Claude limits uses the [Claude Code status line](https://code.claude.com/docs/en/statusline), keeps an existing custom status line intact, and only receives usage when the CLI supplies it. Restart Claude after connecting. 
- **Cost** appears on each session, provider, project and model. Open a session to see its input, cache write, cache read and output, and select the card for the token counts. A figure without ≈ is the provider's own. Claude Code records one for sessions in a terminal, and OpenCode and Kilo keep one in their database. Quindeo estimates the rest from the tokens in the log and the [Claude](https://platform.claude.com/docs/en/about-claude/pricing) and [OpenAI](https://developers.openai.com/api/docs/pricing) API prices of December 22, 2026, including long requests and longer cache times. A model without a published price is counted in tokens only. These are API prices, not charges to your plan.
- **Usage in the strip** shows the four agents you used most lately, each with its own tightest limit. On a MacBook display two sit on each side of the camera. Settings can show one provider instead or hide the percentages. A new agent joins the row on the day you use it. Quindeo ranks them from session dates, and for Grok Build, Antigravity and Gemini CLI from the names and dates of their session files. An agent without a percentage shows only its icon. You can turn the row off in Settings. The strip is then smaller and shows the limit closest to running out. **Alerts** appear when a limit passes 75% and 90% and when it resets. Type any percentages you like in Settings.
- **Changes** opens from a session and compares its folder with the last commit, or with the commit from before the session started. It includes your own edits in that folder. Click a line to add a comment, then send all comments in one message. Quindeo queues it if the agent is still working. The page has more tabs:
  - **Undo** lists a restore point from before each turn of a chat started in Quindeo, and of a terminal agent connected in Settings. Choose one to see what would change, then confirm. Quindeo saves your current files first. Undo covers tracked and new files. It leaves ignored files, submodules, commits and new files over 25 MB alone. Quindeo keeps 60 points per project for up to 14 days in its own folder. Turn this off or delete them all in Settings.
  - **Tests** runs a command you choose after each turn that changes files. It is off until you turn it on for a project. The command runs with your full access and can run code the agent just wrote, so use it only in projects you trust. Chats started in Quindeo are corrected automatically. A terminal session shows the result and lets you send it.
  - **Pull request** works with GitHub, GitLab and Azure DevOps. It needs a remote named origin and that service’s signed-in tool: [gh](https://cli.github.com), [glab](https://gitlab.com/gitlab-org/cli) or [az](https://learn.microsoft.com/cli/azure/) with its azure-devops extension. Without the tool, Quindeo pushes the branch and opens the service’s form. Files that may hold a secret start unticked. Quindeo never forces a push, and your project’s own Git hooks run as usual.
  - Every connected part of a file also has its own **Keep** and **Undo**. Keep only marks it as read. Undo returns that part to the last commit, after Quindeo saves the project.
- **Activity and Conversation**, in a Claude Code or Codex session, show every step with its time and result, or the whole chat with search. The three-dot menu saves the chat as a Markdown file.
- **Projects**, in Sessions, groups sessions by folder. Use + to make a space, such as Client work, and put projects in it.
- **Model and effort**, under the message, apply to that chat. The same menu sets the usual choice for an agent. Quindeo asks the CLI which models your account has.
- **Plan first** lets Claude Code or Codex read the project and write a plan without changing files. Choose **Carry out the plan** to go on.
- **Send now** gives a message to an agent that Quindeo started, during its turn. Queue waits for the next turn. A session in Terminal can only queue.
- **Fork** starts another chat from one reply. Both chats work in the same folder, so files changed since then stay changed.
- **Also change another folder** lets Claude Code or Codex work in more than one project. Quindeo asks if you trust each folder.
- **Give it to several agents** sends one task to as many as four agents, each in its own copy. Compare their replies and changes, and merge the one you like. Each agent uses its own plan.
- **@ and /** in a message list the project’s files and the agent’s skills. Tab accepts the first one. Drop files on the message while Quindeo is pinned open. The microphone uses macOS dictation.
- **Saved messages** are in the plus menu, with your recent ones.
- **Recap**, from Next, sums up a day or the week and copies it as text.
- **Work in a separate copy**, in New chat, makes a Git worktree from your last commit under `~/.quindeo/workspaces`, which you can change in Settings. List ignored files to copy, such as `.env`, in a `.worktreeinclude` file. **Set up each copy with a command** runs your command, such as `npm ci`, before the agent starts, with your permissions. `QUINDEO_PORT` holds a port that no other copy uses. If the command fails, Inbox says so and the agent starts anyway. Use **Merge** in Changes to bring the work back. Removing a copy commits what is left to its branch, then moves the folder to the Trash.
- **Start from an issue**, in New chat, lists a project's open GitHub or GitLab issues through that service’s command line tool, or the Linear issues assigned to you. Linear needs a personal API key, which Quindeo keeps in your Keychain. Choosing an issue writes the first message for you to check before you send it. A pull request made from that chat closes the issue when it merges.
- **Second opinion**, in Changes, asks Codex or Claude Code to review what a session changed. The reviewer can read the project but not change it, and it uses that provider's plan. Tick the notes you agree with, then send them to the working agent.
- **Hand off**, in a session, opens a new chat with another agent in the same folder. Quindeo writes a summary of the requests and the files changed so far. Edit it, then send it.
- **Agent setup**, opened from Providers or Settings, shares one `AGENTS.md`, skills and connectors (MCP servers) between Claude Code and Codex, for every project or for one. Skills are linked, not copied. Quindeo shows each change, can undo the last one, and asks before it copies a connector’s saved values. **Check connections** asks each CLI which connectors answer, which starts the local ones for a moment.
- **Search inside conversations** in Sessions looks through past Codex and Claude Code messages on this Mac.
- **Recurring jobs** start from **Repeat on a schedule** in New chat and are listed in Tasks. Quindeo must be open. A job that comes due while the Mac sleeps runs when it wakes, up to 6 hours late. A job is skipped, with a note, while its last run is still working or its provider is at a plan limit. Permission requests still wait for you.
- **Go to window** finds the process behind a session. It selects the tab in Terminal and iTerm2, opens the project window in an editor, and opens the thread in the Codex app. Claude's desktop app has no documented link to an existing Code session, so Quindeo brings the app forward. If nothing is running, it copies the resume command. macOS asks once before Quindeo may select a terminal tab.
- **Continue after a reset** appears when a plan limit stops a Claude Code or Codex session. Quindeo sends “Continue” a minute after the reset, and waits longer if another limit is still used up. It is off by default for every session and can be turned on in Settings. It uses your plan and may run tools.
- **Free Codex resets** granted by OpenAI can be spent from Usage. Quindeo asks first, because a reset can't be returned.
- **Autopilot** is opt-in per session. Open a stopped or completed Codex or Claude session, select Autopilot, and choose an upcoming reset. Quindeo sends one continuation a minute after that reset. It can use paid quota and may run tools. Use it only if the original CLI is no longer continuing the task itself. It holds a scheduled message for review if the session advances, the app restarts, or the reset is missed by over 30 minutes. The Mac can sleep normally. When it wakes, Quindeo checks whether the follow-up is still due. Cancel in Inbox.
- **Servers** lists local TCP listeners and opens HTTP services. Add a trusted folder containing package.json. Review the script and confirm before launching. Quindeo chooses npm, pnpm, Bun or Yarn from the package declaration or lockfile. Start, restart, stop and the latest 500 lines of logs apply to scripts launched here. Quit stops managed processes. System services and unrelated listeners are left alone.
- **Simulator** needs full Xcode and a booted iOS runtime. Choose a device to view refreshed screenshots, change light or dark mode, save a screenshot or start and stop a video. Reveal capture opens the saved file’s folder. The view uses periodic simctl screenshots. Video uses simctl recordVideo.
- **Compare** accepts two screenshots. Drag across them, use the slider, or enable Difference to see changed pixels. Use matching dimensions for accurate alignment.

## Second accounts

Open Claude Code or Codex under **Providers** and add an account, such as Work. Quindeo makes a private folder for it, such as `~/.claude-work`, and shows the sign-in command to run in Terminal. Quindeo never sees the password or key. Choose the account for a project in New chat. Follow-ups stay with the account that has the conversation. Usage shows each account's own limits. Budgets and token history cover the main account only. Removing an account from Quindeo leaves its folder and sign-in alone. Use accounts you are entitled to, and check your provider's terms.

## Other computers

Add a name from your SSH settings, or user@host, under **Settings → Other computers**. SSH must already work without typing a password, and Claude Code or Codex must be installed and signed in there. Then choose the computer in New chat and type the project folder.

- The agent runs there with that account's permissions. Its requests come to Quindeo, and Stop ends it.
- Sessions you start in a terminal there appear in Quindeo, but their approvals stay in that terminal.
- Quindeo checks every two minutes, or every 30 seconds while an agent there works. It keeps private copies of the last 3 days of session logs on this Mac, at most 40 files, and deletes them when you remove the computer.
- Changes, undo, tests, separate copies, pull requests, images, tasks and jobs work only for projects on this Mac.

## Phone

Install [Tailscale](https://tailscale.com/download) on your Mac and phone, and sign in to both with the same account. Its Personal plan is free for personal, non-commercial use. Turn on **Settings → Phone** and scan the code.

- Tailscale may first ask you to turn on Serve and HTTPS for your account. HTTPS certificates are listed publicly, so your Mac's Tailscale name becomes public. The page itself does not.
- The phone shows what needs you and your recent sessions. Allow once, deny, answer a question or reply. It can't make standing rules, and a request too long to read there must be allowed on the Mac.
- For alerts on an iPhone, add the page to the Home Screen first, open it from there, then pair. Alerts travel encrypted through the phone's own browser service. They name the project and agent, not the command.
- **Stay quiet while I use this Mac** holds alerts until the Mac has been idle for a minute.
- The Mac must be awake with Quindeo open. Quitting Quindeo or turning this off closes the page.
- Remove a lost phone in Settings. It is locked out at once. Turning Phone off keeps your phones paired, and each has to pair again after 90 days.

## Agent setup

Quindeo looks for CLIs in ~/.local/bin, ~/.opencode/bin, ~/.amp/bin, ~/.droid/bin, /opt/homebrew/bin, /usr/local/bin the Quindeo-specific folder under ~/Library/Application Support/Quindeo/Providers/bin and system locations. The Quindeo ZIP contains the widget and artwork. Each Mac needs its own CLI installations and provider accounts.

Install the CLIs you want from the guide on each provider card, then authenticate from the provider’s Terminal CLI. Gemini and Qwen also need Node.js on the CLI search path. Quindeo discovers local executable paths. Provider accounts and login sessions stay with the CLI.

For Codex, Claude Code, Gemini CLI or Grok Build, open **Settings → Terminal connections**. Click **Connect**, review the path, and confirm. Use **Update** if an older connection is missing events. Restart the CLI. In Codex review and trust the hook using /hooks. This is optional for chats started in Quindeo. Grok’s extra pre-tool check requires its hook.

The app backs up an existing JSON file as a sibling .quindeo-UUID.bak before updating it. Unsupported or symlinked settings files are left untouched. Use the copy icon for manual merging. Disconnect before moving the app. Disconnect only removes hook entries for this executable. If you moved the app first, remove the old command from the agent’s settings. Managed policies or other clients may block hooks.

Project rules require a separate explicit decision in the approval card. An exact command matches only that text, agent and folder. A suffix of :* permits additional simple arguments for the displayed prefix. Broader patterns can approve unanticipated actions. Compound shell syntax does not match. Revoke rules in settings. A one-time decision never saves a rule. Denial notes are sent only by transports that support them. An ACP client offering only a permanent grant receives a cancellation.

## Command line

Use **Settings → Copy quindeo shell alias** and paste into a shell, or run the executable at Quindeo.app/Contents/MacOS/Quindeo directly. Start the app first. The alias is local to that shell unless you save it.

```sh
quindeo usage
quindeo notify "Finished reviewing the release"
quindeo proof ./before.png ./after.png
quindeo photos ./screen1.png ./screen2.png
quindeo watch my-command argument
```

The first form prints your plan limits and what used the tightest one. The last form runs the supplied program with its arguments and posts its exit status. It can wrap a one-shot Aider, Auggie, Cline, Goose, OpenHands or custom command. It reports process exit for an interactive shell, not every turn. Explicit photos and comparisons retain local file references. Keep those files available. The optional viewed-image setting copies images reported by compatible Claude and Codex post-tool hooks. Turning it off removes these copies.

## Links and settings file

`quindeo://new?text=Fix%20the%20tests&folder=/path/to/project` opens a new message with the text filled in. Quindeo marks text that came from a link and never sends it. `quindeo://session/ID`, `quindeo://usage`, `quindeo://sessions` and `quindeo://tasks` open those pages.

**Settings → Settings file** saves your choices, saved messages and spaces to a file for another Mac. It leaves out trusted folders, always-allow rules, accounts, test and setup commands, jobs and automatic continuing, so loading a file gives nothing permission.

**Keep this Mac awake while agents work** is off until you turn it on in Settings. It stops idle sleep only. Closing the lid still puts the Mac to sleep.

## Local storage and scope

The Unix socket under ~/Library/Application Support/Quindeo is limited to the signed-in macOS user. The app uses no Quindeo account, analytics or public listener. Agents still contact their providers. Quindeo itself contacts Linear only when you add a key and open its issue list, other computers only when you add them, and a phone alert service only when you turn alerts on. Local files include activity.json for cards, queued messages, rules, test commands, recurring jobs, linked issues and chat history, Phone.json for paired phones, Remote for copies of session logs from other computers, Restore for copies of changed files that undo needs, Paste-*.png for pasted images, Viewed-* for opt-in screenshots, and Captures for Simulator output. These files can contain private code and messages. Quit the app before manually clearing stored files. Other apps running as the same user may be able to access them.

**Site/index.html** is an offline interactive sample with a link to **Site/Quindeo.zip**. Build once to make the local app download available. See [Compatibility and validation](../COMPATIBILITY.md) for exact coverage and limitations.

## Check Mac resource use

Open the Memory or Energy pane in macOS Activity Monitor and search for **Quindeo**. Check Memory, Energy Impact and Preventing Sleep. For repeatable CPU, memory, wakeup and power samples, run `./Tests/resources.sh 31` from this directory. Run it once with the tray compact and once with Providers open. The first CPU sample establishes a baseline. See the [14-inch Mac measurements](../Design/Resources.md) for the results and test conditions.

Quindeo updates local history in batches when provider files change. The compact status is static, and the hover ribbon settles after opening. Session and Inbox age labels refresh together every 30 seconds while their page is visible. Quindeo keeps the tray ready for quick clicks. macOS memory pressure can release the hidden dashboard. The Simulator preview is scaled down and stops fetching frames when its view closes. Saved screenshots and recordings retain their original resolution.
