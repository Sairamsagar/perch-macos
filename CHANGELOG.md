# Changelog

## 2.0.0

- Added **Next**, the page Perch opens on. It lists what needs you in order: requests that block an agent, failed runs, paused messages, finished replies and plan windows close to their limit.
- Drag the compact strip anywhere on a display without a notch. The tray opens from that spot. Every display keeps its own position across restarts, reconnects and resolution changes, with no limit on the number of displays.
- Added per-display settings to always show a strip, show it only while agents are busy, or hide it. The same menu sets a position without dragging and copies it to your other external displays.
- Added an optional sound when an agent needs you.
- A finished subagent no longer opens the tray or adds an Inbox card. The parent session reports the result.
- A paused message whose session is gone now opens in a new chat instead of being lost.
- The build leaves only the ZIP in the source folder, so Spotlight no longer lists extra copies of Perch.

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
