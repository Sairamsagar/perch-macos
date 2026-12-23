# Quindeo resource checks

Measured December 18, 2026, on a 14-inch Apple silicon MacBook Pro connected to AC. Quindeo was running with its normal local session monitoring enabled. No provider CLI, dev server or Simulator process was started by Quindeo during these samples.

| Quindeo state | 1.4 memory | 1.4.1 memory | 1.4 CPU | 1.4.1 CPU |
|---|---:|---:|---:|---:|
| Compact | 127 MB | 78 MB | 15.02% | 0.00% |
| Providers open | 129 MB | 92 MB | 13.93% | 1.05% |

Memory is the median of macOS `top` process-footprint samples. CPU is the mean percentage of one logical core. The compact run used 39 one-second intervals after the baseline sample. The expanded run used 34. The updated app reached 0.0% median CPU in both states, with a brief peak of 15.2% in the expanded run. The measured idle-wakeup count increased by 2 and 146 in the old compact and expanded runs. It increased by zero in both updated runs. macOS reported no sleep assertion for the Quindeo process. After visiting Sessions and closing the tray again, a separate 29-interval sample measured 92 MB and 0.20% mean CPU with zero additional idle wakeups. This includes memory for the dashboard kept ready for the next open.

These samples describe one Mac on AC power. Battery runtime and GPU energy require longer or separate measurements. macOS describes Energy Impact as a relative number. [Activity Monitor Energy guide](https://support.apple.com/en-ca/guide/activity-monitor/-actmntr43697/mac)

## Changes in 1.4.1

- Local session history uses batched filesystem notifications. Ordinary writes update the affected logs. A slower periodic check covers missing roots and missed events.
- The compact activity mark is static. The hover ribbon animates briefly and respects Low Power Mode and Reduce Motion. Hidden companion views stop updating.
- Quindeo builds the full tray the first time it opens and can release the hidden dashboard when macOS reports memory pressure.
- Autopilot permits normal sleep. After waking, Quindeo checks for a due follow-up and keeps the existing 30-minute expiry and stale-session checks.
- The Simulator samples a smaller image for the live preview, reduces the refresh rate in Low Power Mode and cancels future frames when the view closes. Saved screenshots and recordings retain their original resolution. This Mac has Command Line Tools, so the live preview requires a separate check on a machine with full Xcode and a booted iOS Simulator.

The app bundle occupies about 4.4 MiB on disk. Provider tools installed in Quindeo’s support folder occupy about 1.8 GiB. Provider tools and dev servers use their own CPU and memory when invoked. User-managed captures, saved images and conversation history contribute to disk usage over time.

## Repeat the check

Run [Tests/resources.sh](../Tests/resources.sh) with the sample count. Keep the tray in the same state throughout each sample. Compare the same provider workload and power source across versions. Use Activity Monitor’s Memory and Energy panes for longer comparisons, and include any provider or server subprocesses when measuring a workload you start from Quindeo.

## Quindeo 1.4.2 on December 22, 2026

Verified build 8 on the 14-inch MacBook Pro. The AppKit probe checked the real display geometry across 2,650 display callbacks. The widget stayed centered on the display’s top edge throughout dwell, peek, click, close and fast reversals. The 187 regression checks passed.

Quindeo was sampled on AC power with local history enabled. The two primary samples include 60 readings each. The repeat includes 30. All exclude the first reading. The open tray was pinned during sampling.

| State | Median RAM | Average CPU | Median relative power | Idle wakeups |
|---|---:|---:|---:|---:|
| Compact | 69 MB | 2.19% | 1.6 | 0 |
| Providers open | 75 MB | 9.79% | 10.5 | 1 |
| Providers open, 30-sample repeat | 81 MB | 5.48% | 5.25 | 0 |

CPU percentages use one logical core as the unit. The compact memory peak was 101 MB and the open peak was 75 MB. macOS showed no sleep assertion in either run. The power values are macOS `top` POWER scores. Battery discharge was outside the AC test. The open-tray stack sample spent most of its time waiting for events, with some SwiftUI and Core Animation work.

| Provider | Cached input | Total input | Cache hit rate | Sessions with cache data |
|---|---:|---:|---:|---:|
| Codex | 106,248,248 | 107,729,603 | 98.62% | 2 of 8 |
| Claude Code | 304,436,464 | 314,808,733 | 96.71% | 11 of 12 |

The counts were read from the installed app’s Usage pages. Cache hit rate divides cached input by total input across sessions reporting a breakdown.

## Quindeo 1.4.3 open-tray retest

The 1.4.2 stack sample captured SwiftUI resolving relative dates during repeated AppKit layout passes. Sessions, Chat and Inbox stayed mounted during navigation, so their relative-date labels continued refreshing while Providers was visible. Quindeo 1.4.3 uses plain timestamp strings and a shared clock. Visible age labels refresh together every 30 seconds. The clock stops when those views are hidden or the tray closes.

Two temporary builds ran the same fixtures on the Mac with Providers open. Each had 150 completed sessions, 24 Inbox cards and 12 chats, with local history monitoring disabled. Across 30 samples, the original averaged 1.65% of one CPU core and the fixed build rounded to 0.0%. This isolates the timestamp overhead from live file activity. The earlier 9.79% open CPU average did not recur in the same-day baseline. The captured stacks and controlled test identify the recurring timestamp work without quantifying its share of that earlier run.

| Installed build and state | Median RAM | Mean CPU, one logical core | Median relative power | Idle wakeups |
|---|---:|---:|---:|---:|
| 1.4.2 Providers open, same-day baseline, 35 samples | 78 MB | 1.73% | 1.5 | 0 |
| 1.4.3 compact, 35 samples | 67 MB | 0.00% | 0.0 | 0 |
| 1.4.3 Providers open, 45 samples | 73 MB | 0.07% | 0.0 | 0 |

The open 1.4.3 sample peaked at 3.1% CPU. The tray was held open and verified at the end of each open sample. Tests ran on AC with normal local history enabled. The power figures are relative macOS `top` POWER scores. macOS reported no Quindeo sleep assertion for either 1.4.3 sample. All 187 regression checks passed.

The 120 Hz motion probe passed eight tray transitions, two rapid reversals, hover dwell and dismissal, ten tab switches, eleven routes, six scrolls and Reduce Motion. It confirmed the top-center anchor across 2,624 display callbacks. The 95th-percentile callback intervals were 9.73 ms opening, 9.01 ms closing, 11.13 ms peeking and 11.13 ms for tab changes. No intervals exceeded 25 ms in those four groups. The first New Chat transition reached 42.69 ms once, close to the prior 1.4.2 route maximum of 42.11 ms. These measure display callbacks.
