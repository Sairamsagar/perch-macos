# Mote baseline and Quindeo 2.0 coverage

Checked December 17, 2026 against the [product page](https://trymote.app/), [agent table](https://trymote.app/compatibility), [usage guide](https://trymote.app/guides/claude-code-usage-limits), [approval guide](https://trymote.app/guides/approve-claude-code-permissions-without-terminal), [privacy description](https://trymote.app/privacy) and [release notes](https://github.com/aryanpxcr7/mote-releases/releases).

All 13 command-line tools were present on the test Mac on December 18, 2026. Each returned a version, and all 13 provider detail buttons opened in the installed app. Authentication and paid model turns were outside this check. Startup success establishes a local transport, and the end-to-end experience can depend on account access and CLI version.

| Provider | Version | Quindeo connection | Follow-up | Check on this Mac |
|---|---|---|---|---|
| Codex | 0.163.0 | App server, optional terminal hooks, local JSONL | Stop hook or resume | Initialized |
| Claude Code | 2.1.332 | Streaming JSON, optional hooks, local JSONL | Stop hook or resume | Initialized |
| Grok Build | 1.0.112 | ACP, optional terminal hooks | Stop hook or ACP load | Initialized |
| Copilot CLI | 1.0.128 | ACP | ACP load | Initialized |
| opencode | 1.18.11 | ACP and local SQLite history | ACP load | Initialized |
| Gemini CLI | 0.74.1 | ACP, optional before/after hooks | ACP load for Quindeo sessions | Initialized |
| Kilo Code | 7.8.32 | ACP and compatible SQLite history | ACP load | Initialized |
| Qwen Code | 0.30.6 | ACP | ACP load | Initialized |
| Kiro | 3.12.1 | ACP, text only | New chats only | Initialized |
| Antigravity | 1.5.9 | ACP | ACP load | Initialized |
| Factory Droid | 1.37.0 | ACP in exec mode | ACP load | Initialized |
| Devin | 3000.17.20 | ACP and compatible local history | ACP load | Initialized |
| Amp | 0.0.1797577780-g1837fb | Streaming JSON, text only | Continue thread | Version and flags, simulated result |

The [ACP Registry](https://github.com/agentclientprotocol/registry) and provider CLIs supplied the protocol entry points. Quindeo’s isolated folder uses [Copilot CLI](https://github.com/github/copilot-cli/releases/tag/v1.0.128), [Kiro](https://kiro.dev/docs/getting-started/installation/), [Droid](https://docs.factory.com/), [Devin](https://docs.devin.ai/cli), [Kilo](https://github.com/Kilo-Org/kilocode/releases/tag/v7.8.32), [Gemini CLI](https://www.npmjs.com/package/@google/gemini-cli), [Qwen Code](https://www.npmjs.com/package/@qwen-code/qwen-code) and [Amp](https://www.npmjs.com/package/@ampcode/cli-darwin-arm64). Provider binaries remain external to the app and its ZIP.

ACP means Agent Client Protocol. For those agents, start a session in Quindeo. Arbitrary existing terminal or IDE sessions do not automatically use Quindeo’s ACP channel. Permission options and resume support depend on each installed version. The implementation declines unsupported requests, including Codex MCP elicitation. A CLI can still enforce its own permission dialogs. Grok’s pre-tool gate can decline calls. Proceed lets Grok apply its own policy. The app does not type into other application windows.

The log reader scans uncompressed local Codex and Claude JSONL files and compatible OpenCode, Kilo and Devin databases. Older compressed archives and nested Claude subagent transcripts are left out of the session list. Subagent transcripts do count toward a session’s cost. The detail view uses recorded child session metadata or task summaries. Missing events can leave status or cost unknown. A resumed CLI process may be separate from the original terminal or desktop window.

## Validation

- The 2.0 build passed 895 local checks on December 23, 2026, including second accounts, agents on another computer with a stand-in for SSH, the phone page with a stand-in for Tailscale, the task board, search, usage history, budgets, usage layouts, shared agent setup, issues, second reviews, hand-offs, recurring jobs, undo, separate copies, test corrections and pull requests on temporary repositories with stand-ins for the agent and for `gh`, temporary hook install, exact backups, removal, malformed-file protection, one-time permissions, queue safety, simulated terminal denial, npm start/restart/stop and 500-line log retention.
- The live app exposed all 13 providers in Providers, Usage and New chat. All eight tabs were exercised, along with changing agents, switching image support, and reopening with the global shortcut. [Motion measurements and display coverage](Design/README.md) describe the separate performance run.
- Go to window found the Codex app thread and the Claude desktop app for live sessions on the test Mac. The Claude app has no documented link to an existing Code session, so Quindeo only brings it forward. The Terminal script was compiled but no tab was selected live. iTerm2 was not installed.
- A second review was run for real with Claude Code 2.1.332 and Codex 0.163.0 on a small project with one planted mistake. Both found it and changed nothing. Listing Linear issues was tested with sample answers only.
- Planning first, working in a second folder and a message during a turn were run for real with Claude Code or Codex on small projects. The connector check was run against both CLIs.
- Merge requests on GitLab and pull requests on Azure DevOps were tested with stand-ins for `glab` and `az` only. No real GitLab or Azure DevOps project has been used yet. Azure’s tool can’t name the commit to merge, so Quindeo reads the branch again right before it completes a pull request.
- Dictation starts macOS’s own and has not been tried with a voice. Skills of a second Claude Code account are not listed.
- Spending a free Codex reset was tested against a stand-in program because a real one can't be returned.
- A real second account, a real second computer over SSH, and a real phone with Tailscale have not been tried yet. Those features were tested with stand-ins, and the alert encryption against the example in RFC 8291.
- Xcode and a booted iOS runtime were unavailable. Simulator device parsing was tested against a fixture. Live preview, capture, recording and appearance changes remain unverified.
- Quindeo displays account plan windows for Claude Code, Codex, Antigravity and Grok Build. Each was checked against a signed-in account on December 22, 2026:

  | CLI | Version | How Quindeo asks |
  |---|---|---|
  | Claude Code | 2.1.332 | `get_usage` control request in stream-json mode |
  | Codex | 0.163.0 | `account/rateLimits/read` on the app server |
  | Antigravity | 1.5.9 | `agy --print /usage --output-format json` |
  | Grok Build | 1.0.116 | `_x.ai/billing` over the Agent Client Protocol |

  The Claude and Grok requests can change without notice. Quindeo then keeps the last answer and says so. The other providers have no account-level quota integration in this build. Quindeo does not read credentials. The reset scheduler is manually armed per session. No actual paid continuation was sent.
- The 13 animated companions are original Quindeo artwork. Mote branding, checkout, licence activation and its hosted software update service are outside this local build.

## Protocol references

[Codex app server](https://developers.openai.com/codex/app-server/) · [Codex hooks](https://developers.openai.com/codex/hooks/) · [Claude hooks](https://code.claude.com/docs/en/hooks) · [Copilot ACP](https://docs.github.com/en/copilot/reference/copilot-cli-reference/acp-server) · [Kiro ACP](https://kiro.dev/docs/cli/acp/) · [Kilo CLI](https://kilo.ai/docs/code-with-ai/platforms/cli-reference) · [Qwen Code](https://qwenlm.github.io/qwen-code-docs/en/developers/architecture/) · [Factory Droid](https://docs.factory.com/droid-exec/overview) · [Amp streaming JSON](https://ampcode.com/news/streaming-json) · [Gemini CLI hooks](https://geminicli.com/docs/hooks/reference/) · [Apple Simulator](https://developer.apple.com/library/archive/documentation/IDEs/Conceptual/iOS_Simulator_Guide/InteractingwiththeiOSSimulator/InteractingwiththeiOSSimulator.html)
