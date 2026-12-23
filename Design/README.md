# Quindeo design and engineering notes

## Design sources

The design references are public examples and product descriptions. The native interface and hummingbird emblem were drawn for Quindeo.

- [Kenneth Wang](https://designprompts.dev/about) created DesignPrompts. [LandingKit](https://designprompts.dev/landingkit) offers styled sections and React/Tailwind code through its Pro product. Quindeo uses the public [Modern Dark](https://designprompts.dev/modern-dark) guidance on tonal hierarchy, restrained accents and typography. The paid source was outside the material reviewed.
- [Superdesign’s SaaS landing and dashboard kit](https://superdesign.dev/library/saas-landing-page-and-dashboard-ui-kit) is credited to the Superdesign Team. It informed the labeled sidebar, compact table, and single primary action. The [public Superdesign repository](https://github.com/superdesigndev/superdesign) contains its tooling. [PromptBase](https://promptbase.com/free-prompts) is a prompt directory.
- [Mote compatibility](https://trymote.app/compatibility) defines the 13-agent scope. [DynamicNotchKit](https://github.com/MrKai77/DynamicNotchKit) and [NotchKit](https://github.com/nilkanthdesai76/swiftui-notch-kit) were references for AppKit window placement and screen-sized previews. Quindeo has no runtime dependency on these projects.
- The original Quindeo emblem and [complete app icon](Quindeo-Icon.svg) are vectors. Twelve provider vectors come from [Lobe Icons](https://github.com/lobehub/lobe-icons) 1.107.0. The Factory Droid mark comes from the [ACP Registry](https://github.com/agentclientprotocol/registry). See [attribution and licenses](../Assets/NOTICE.txt). Path data was preserved with expanded arc separators for CoreSVG. Antigravity’s filtered SVG has a dedicated 512-pixel lossless render for AppKit. All marks have [4096 × 4096 exports](Marks-4096) for design use. The large masters stay outside the application bundle.

## Architecture

| Area | Source | Responsibility |
|---|---|---|
| Provider registry | [Providers.swift](../Sources/Providers.swift) | CLI names, prioritized search paths, permissions, supported inputs, session resumption and documentation |
| Running agents | [Run.swift](../Sources/Run.swift) | One process per turn, protocol negotiation, scoped request IDs, immediate decisions and completion |
| Session state | [Store.swift](../Sources/Store.swift), [History.swift](../Sources/History.swift), [Workflow.swift](../Sources/Workflow.swift) | Background log reads, merged session updates, queued work and persisted history |
| Terminal integration | [Connections.swift](../Sources/Connections.swift), [Bridge.swift](../Sources/Bridge.swift) | Optional hook installation with backups and a per-user socket |
| Next steps | [NextSteps.swift](../Sources/NextSteps.swift) | Orders requests, failures, paused messages, replies and limits, and remembers what was read |
| Displays | [DisplayPreferences.swift](../Sources/DisplayPreferences.swift), [DisplayWidgets.swift](../Sources/DisplayWidgets.swift) | Per-display position and visibility keyed by display UUID, one window for each display |
| Window | [main.swift](../Sources/main.swift), [NotchLayout.swift](../Sources/NotchLayout.swift) | Monitor changes, global shortcut, keyboard focus, camera clearance and compact geometry |
| Motion | [PanelMotion.swift](../Sources/PanelMotion.swift) | Persistent compact, peek and expanded hosts, interruptible shape and opacity animations, reduced motion |
| Views | [Panel.swift](../Sources/Panel.swift), [DesignSystem.swift](../Sources/DesignSystem.swift), [Navigation.swift](../Sources/Navigation.swift) | Cached primary pages, reusable controls and artwork, native focus and accessibility |
| Previews | [Preview.swift](Preview.swift) | Fixture-only renderer compiled separately from the distributed application |

## Fit

Quindeo reads the screen’s top safe-area inset and the inner edges of the two [AppKit auxiliary areas](https://developer.apple.com/documentation/appkit/nsscreen/auxiliarytoprightarea-gr2n). The center remains empty. When AppKit rounds the window origin, Quindeo extends the two side regions equally. Layout recomputes when monitor configuration changes. Screens without a cutout use a floating pill that the user can drag. A dropped position is stored as a fraction of the free space around the strip, so it holds at any resolution. The preview and tray surround the strip, open toward the larger half of the screen and stay inside it.

| Case | Screen in points | Camera in points | Compact | Expanded |
|---|---:|---:|---:|---:|
| Measured 14-inch MacBook Pro | 1512 × 982 | 185 × 32 | 312 × 32 | 604 × 496 |
| Simulated 16-inch MacBook Pro | 1728 × 1117 | 185 × 32 | 312 × 32 | 662 × 548 |

The 16-inch mock uses a representative logical resolution and a sample cutout. The actual app measures each display. Additional tests vary scaling, inset, width, display origin and the absence of a camera. The [14-inch preview](../Site/preview/14-Providers.png) and [16-inch preview](../Site/preview/16-Providers.png) are native 2× renders using fictional sessions.

## Peek on hover

[MacTools’ hover panel](https://github.com/mactools-app/MacTools/blob/main/docs/plugins/notch-hover-panel.md) informed the separate entry and exit delays. [NotchPill](https://github.com/shawngeorgie06/NotchPill) was a reference for compact status previews. Quindeo uses an [AppKit tracking area](https://developer.apple.com/documentation/appkit/nstrackingarea) confined to its panel. The [intent handler](../Sources/HoverIntent.swift) checks for an uninterrupted 2.5-second dwell and a 210 ms exit, ignores drags and suppresses a new preview after a manual close until the cursor leaves. No extra accessibility permission is required.

The [preview](../Sources/Peek.swift) prioritizes pending requests, then active sessions and available providers. Its animated ribbon is decorative. Hover never shows commands, messages, project names, folder paths, or attachments. Only the expanded panel can take keyboard focus. [Active](../Site/preview/14-Peek.png) and [review](../Site/preview/16-Review.png) previews contain sample data.

## Motion check

The [Apple motion guidelines](https://developer.apple.com/design/human-interface-guidelines/motion) informed the short, interruptible transitions. The full outline opens over 310 ms and closes over 230 ms. The peek opens over 255 ms and closes over 200 ms. Text and images stay at their final size. A reversal resumes from the rendered outline. Reduce Motion skips spatial transitions. Hidden tabs are excluded from hit testing and accessibility. Quindeo merges streaming text updates every 33 ms while showing approvals and completions immediately.

Quindeo 1.4 uses Swift Observation to update views when the properties they display change. The main pages and text editor stay mounted during navigation. An approval covers the dashboard without resizing it. Provider detection runs in the background on navigation, and opening Settings reads hook status asynchronously.

On December 18, 2026, the [motion probe](../Tests/MotionProbe.swift) ran three times on the built-in 120 Hz display. Each run started a fresh process with 150 sample sessions, exercised eight panel transitions, two rapid reversals, ten tab changes, six scrolls, and eleven additional navigation steps. These included session details, provider details, the composer, Settings, Compare, Servers, Simulator and a sample approval. The probe checked instant transitions and injected Reduce Motion without changing macOS settings.

The table reports the highest 95th percentile and largest [display-link](https://developer.apple.com/documentation/quartzcore/cadisplaylink) callback interval across those runs. [Raw results](Motion-results.txt) include the compact waiting period separately and the first switch to Sessions in each run.

| Interaction | Highest 95th percentile | Longest interval |
|---|---:|---:|
| Hover and promotion | 12.51 ms | 24.99 ms |
| Open | 8.36 ms | 21.58 ms |
| Close | 8.35 ms | 16.67 ms |
| Reverse | 12.50 ms | 18.12 ms |
| Scroll | 8.35 ms | 24.99 ms |
| Primary tabs | 12.51 ms | 24.99 ms |
| Other screens | 12.51 ms | 27.47 ms |

The previous first switch to Sessions reached 35.65 ms. In these runs its longest intervals were 12.56 ms, 13.36 ms and 12.52 ms. The highest individual interval was 27.47 ms during the transition into New chat. The median was 8.33 ms in every category. The three timed runs preceded a keyboard-only change for key events delivered directly to Quindeo.

The timed sequences use controlled pointer coordinates. In separate native checks, the test panel moved under the stationary Mac pointer. AppKit generated tracking events and Quindeo read the live system pointer. One check moved the panel away to test dismissal. Another opened the full tray with a click on the visible preview. This setup uses the release hover and input handlers in a temporary app with sample content. The native dwell measured 2.501 seconds and the exit grace period measured 0.211 seconds. Moving away early canceled the preview in separate trials.

These intervals measure how promptly the main thread receives callbacks. They cannot establish GPU presentation times or guarantee a frame rate. System load, display refresh policy and power settings can change the results.
