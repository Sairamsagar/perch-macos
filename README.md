<p align="center">
  <img src="Assets/Quindeo.svg" width="96" alt="Quindeo hummingbird logo">
</p>

<h1 align="center">Quindeo</h1>

<p align="center">
  Watch and steer your coding agents from the notch of your Mac.<br>
  Free, open source, and no Quindeo account.
</p>

<p align="center">
  <a href="https://github.com/Sairamsagar/quindeo/actions/workflows/ci.yml"><img src="https://github.com/Sairamsagar/quindeo/actions/workflows/ci.yml/badge.svg?branch=main" alt="macOS checks"></a>
  <a href="https://github.com/Sairamsagar/quindeo/actions/workflows/codeql.yml"><img src="https://github.com/Sairamsagar/quindeo/actions/workflows/codeql.yml/badge.svg?branch=main" alt="Swift security scan"></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-blue" alt="MIT license"></a>
</p>

<p align="center">
  <img src="Site/preview/14-Next.png" width="604" alt="Quindeo Next page with sample coding sessions">
</p>

[What it does](#what-it-does) · [Install](#install) · [First run](#first-run) · [Supported agents](#supported-agents) · [Privacy](#privacy-and-security) · [Help wanted](#help-wanted) · [Contribute](#contribute)

## What it does

If you run coding agents such as Codex, Claude Code or Gemini CLI, you probably have several terminals open and keep checking which one needs you. Quindeo puts them in one small panel at the top of your screen.

- **Next.** Open Quindeo and see what needs you first: blocked requests, failed runs and finished replies.
- **Sessions.** See which agents are working, finished or waiting for you.
- **Approvals.** Read a tool request and allow or deny it without hunting for the right terminal.
- **Inbox.** Collect finished work, images and queued follow-ups in one place.
- **Tasks.** Line up work for any installed agent, start from a GitHub or Linear issue, repeat it on a schedule, or hand it over to another agent.
- **New chats.** Choose the model, ask for a plan first, send one task to several agents, or fork a chat from any reply.
- **Changes.** Read what an agent changed in a Git folder and send comments back to it. Undo a turn or one part of a file, run your tests after each turn, or open a pull request on GitHub, GitLab or Azure DevOps.
- **Usage.** See plan limits and reset times for Claude Code, Codex, Antigravity and Grok Build, in the layout you like, plus tokens by project and budgets.
- **Agent setup.** Share instructions, skills and connectors between Claude Code and Codex.
- **Two accounts.** Keep a second Claude Code or Codex account signed in and choose one per project.
- **Other computers.** Start, follow and answer Claude Code and Codex on a server or another Mac over SSH.
- **Phone.** Allow, deny and reply from your phone over your own Tailscale network.
- **Every display.** Show the strip on each screen and drag it where you like on displays without a notch.
- **Extras.** Start local dev servers, view the iOS Simulator and compare two screenshots.

Quindeo is a companion to the agents' own command-line tools (CLIs). It does not include any agent, account or subscription. You install and sign in to the ones you want.

Quindeo was called Perch before version 2.0. [Moving from Perch](BUILDING.md#moving-from-perch) explains how to keep your chats and settings.

## Install

> **Quindeo is in beta and is built from source for now.** There is no signed, ready-to-download app yet. Building takes a few commands and does not need full Xcode or an Apple developer account.

**You need**

- a Mac with Apple silicon (M1 or later)
- macOS 14 or later
- a recent version of Apple's Command Line Tools

**1. Install the Command Line Tools.** Skip this if you already have them.

```sh
xcode-select --install
```

**2. Download the source and build it.**

```sh
git clone https://github.com/Sairamsagar/quindeo.git
cd quindeo
./build.sh
```

**3. Copy the app to Applications and open it.**

```sh
ditto -x -k Site/Quindeo.zip /Applications
open /Applications/Quindeo.app
```

Quindeo has no Dock icon. Look for the small strip around the camera at the top of your screen, or at the top center if your display has no notch.

To update, remove or troubleshoot Quindeo, see the [install and build guide](BUILDING.md).

## First run

1. **Install at least one agent.** Pick one from [Supported agents](#supported-agents) and follow its guide.
2. **Sign in to it in Terminal.** Run its command once, for example `claude` or `codex`, and complete its sign-in. Quindeo never asks for your password or API key.
3. **Open Quindeo.** Click the strip or press **Control Option Space**. Your agent should show as installed under **Providers**.
4. **Start a chat.** Choose **New chat**, pick a project folder you trust, type a message and press **Command Return**.
5. **Optional: connect your terminal sessions.** To get approvals and updates from Codex, Claude Code, Gemini CLI or Grok Build sessions you start in Terminal, open **Settings → Terminal connections**, click **Connect**, and restart that CLI. Quindeo backs up the settings file before it changes it.

The [user guide](Docs/GUIDE.md) explains every page and setting.

## Supported agents

| Agent | Command | Set it up |
|---|---|---|
| Codex | `codex` | [Guide](https://developers.openai.com/codex/cli/) |
| Claude Code | `claude` | [Guide](https://code.claude.com/docs/en/overview) |
| Grok Build | `grok` | [Guide](https://x.ai/cli) |
| Copilot CLI | `copilot` | [Guide](https://docs.github.com/en/copilot/how-tos/copilot-cli/set-up-copilot-cli/install-copilot-cli) |
| opencode | `opencode` | [Guide](https://opencode.ai/docs/) |
| Gemini CLI | `gemini` | [Guide](https://geminicli.com/docs/) |
| Kilo Code | `kilo` | [Guide](https://kilo.ai/docs/code-with-ai/platforms/cli) |
| Qwen Code | `qwen` | [Guide](https://qwenlm.github.io/qwen-code-docs/en/users/overview/) |
| Kiro (new chats only) | `kiro-cli` | [Guide](https://kiro.dev/docs/getting-started/installation/) |
| Antigravity | `agy` | [Guide](https://antigravity.google/) |
| Factory Droid | `droid` | [Guide](https://docs.factory.com/) |
| Devin | `devin` | [Guide](https://docs.devin.ai/cli) |
| Amp | `amp` | [Guide](https://ampcode.com/manual) |

Features differ between agents. [Compatibility](COMPATIBILITY.md) lists what was tested and what was not.

## Privacy and security

- Quindeo has no account, analytics or public network listener. The optional phone page is reachable only from your own Tailscale devices.
- Your sessions, drafts and images stay on your Mac in `~/Library/Application Support/Quindeo`. They can contain private code, so treat that folder accordingly.
- To show plan limits, Quindeo asks your installed CLIs, which use their own sign-in. It doesn't read your credentials. You can turn off the regular check in Settings.
- Agents still send your prompts and attachments to their own providers, under your plan with them.
- Agents run with your macOS permissions. Only use project folders you trust, and read a request before you allow it.

Found a security problem? Please [report it privately](https://github.com/Sairamsagar/quindeo/security/advisories/new) instead of opening an issue. See the [security policy](SECURITY.md).

## Help wanted

Quindeo works today, and these are the areas where help matters most:

- **A ready-to-install app.** Set up Developer ID signing and Apple notarization so people can download Quindeo without building it.
- **Agent setup reports.** Tell us which agents and versions work for you, and where sign-in or setup was confusing.
- **More Macs.** Try Quindeo on macOS 14 and later, different screen sizes and external displays.
- **Simulator testing.** Live preview, screenshots and recording still need checking on a Mac with full Xcode.
- **Sessions and Inbox.** Suggest better grouping and navigation.

The [roadmap](Docs/ROADMAP.md) has more detail.

## Contribute

- **Something broken?** [Report a bug](https://github.com/Sairamsagar/quindeo/issues/new?template=bug.yml).
- **Have a suggestion?** [Share an idea](https://github.com/Sairamsagar/quindeo/issues/new?template=idea.yml) or [start a discussion](https://github.com/Sairamsagar/quindeo/discussions).
- **Want to write code?** Branch from `develop`, make your change and open a pull request back to `develop`. The [contributor guide](CONTRIBUTING.md) has the steps and checks.

`main` holds reviewed versions. `develop` holds the next one.

## More documentation

| Read this | For |
|---|---|
| [Install and build guide](BUILDING.md) | Building, updating, removing, troubleshooting and running the tests |
| [User guide](Docs/GUIDE.md) | Every page, setting and command-line option |
| [Compatibility](COMPATIBILITY.md) | What was tested with each agent |
| [Design notes](Design/README.md) | Architecture, design sources and performance measurements |
| [Changelog](CHANGELOG.md) | What changed in each version |

## License and credits

Quindeo is available under the [MIT License](LICENSE). It is an independent project inspired by [Mote](https://trymote.app/) and is not affiliated with Mote or with any agent provider. Provider logos belong to their owners and have their own [notices](Assets/NOTICE.txt).
