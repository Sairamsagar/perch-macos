# Release and review workflow

| Branch or tag | Use |
|---|---|
| main | Reviewed source and stable release tags |
| develop | Integration and upcoming improvements |
| vMAJOR.MINOR.PATCH | Stable release on main |
| vMAJOR.MINOR.PATCH-beta.N | Opt-in beta from a reviewed develop commit |

Send feature branches into develop by pull request. Promote a tested develop revision to main by pull request. A stable release should link its issue or pull request, state supported macOS versions and include installation and upgrade notes.

The macOS workflow runs on pull requests, pushes, tags and a weekly schedule. It builds the app, verifies the package and runs synthetic session, server and bridge checks. The separate Swift CodeQL workflow runs on pull requests to develop and on pushes to develop, and repeats daily. A release pull request uses the scan of the push to develop, because both have the same commit. For any other pull request to main, start the workflow by hand on its branch. The branch rules block the merge until then. A second CodeQL workflow scans the JavaScript and Python files on Linux for pull requests, pushes to main and develop, and daily. Dependabot checks workflow dependencies weekly. The Actions artifact is an ad hoc local test build. Stable release assets should contain a verified Developer ID signed and notarized application ZIP and its SHA-256 checksum. No workflow automatically publishes releases. GitHub sometimes has no free Mac and gives up after 15 minutes. The Retry without a Mac workflow restarts those jobs, up to 11 times. It never restarts a build or test that ran and failed. GitHub reads this workflow from the default branch.

After the repository is created, enable issues and discussions. Use issues for reproducible bugs and scoped proposals. Use an Ideas discussion category for open feedback. Enable private vulnerability reporting and secret scanning where available. Confirm the first hosted runs pass before making their check names required in branch rulesets. Protect main and develop from force pushes and deletion. Require a pull request and passing macOS tests. Add a reviewer requirement when a second maintainer is available.

Review new issues and security alerts weekly. Before tagging, review provider changes, permissions, session history parsing, terminal hooks and any workflow edits. Exercise a synthetic approval, a resumed session, the inbox, display anchoring and hover timing on a Mac. Use the resource measurements to check for idle CPU and memory regressions.

Quindeo follows Ice’s release-first installation example and Stats’ issue-first contribution flow. See [Ice](https://github.com/jordanbaird/Ice), [Stats](https://github.com/exelban/stats), [GitHub releases](https://docs.github.com/en/repositories/releasing-projects-on-github/managing-releases-in-a-repository), and [Apple notarization](https://developer.apple.com/documentation/security/notarizing-macos-software-before-distribution).
