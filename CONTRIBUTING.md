# Contributing to Quindeo

Bug reports, usability fixes and ideas are welcome. For a larger change, start with a feature issue so maintainers can discuss its scope. Use synthetic sessions and avoid uploading provider settings, credentials, private logs or unredacted screenshots.

Start a branch from `develop` and open a pull request against `develop`. Use `main` for releases. Include the Mac and provider versions you tested and the checks you ran.

On an Apple silicon Mac with current Xcode command-line tools, run:

```sh
./build.sh
./test.sh --file-events --server --bridge
python3 Tests/assets.py
node --check Site/demo.js
```

Python 3 and Node are used by the tests. The test suite can run with synthetic data and temporary sockets. Use `./Tests/motion.sh` for motion regressions on a Mac with a display. If you change session handling or terminal hooks, describe how the permissions, opt-in behavior and existing providers were tested.

See the [install and build guide](BUILDING.md), [release and review workflow](Docs/MAINTAINERS.md) and [private security reporting](SECURITY.md).
