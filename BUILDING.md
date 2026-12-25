# Install and build guide

This guide covers building Quindeo from source, updating it, removing it, fixing common problems and running the tests. For a quick start, see the [README](README.md).

## Requirements

| You need | Why |
|---|---|
| A Mac with Apple silicon | The build targets M1 and later |
| macOS 14 or later | Quindeo's minimum version |
| Recent Apple Command Line Tools | They provide the Swift compiler and signing tool. Full Xcode is only needed for the Simulator page |
| Python 3 and Node.js | Only for running the tests |

Check that the tools are ready:

```sh
swift --version
```

If that fails, run `xcode-select --install` and follow the prompt.

## Build and install

```sh
git clone https://github.com/Sairamsagar/quindeo.git
cd quindeo
./build.sh
ditto -x -k Site/Quindeo.zip /Applications
open /Applications/Quindeo.app
```

`build.sh` compiles the app, signs it for local use and packs it into `Site/Quindeo.zip`. It leaves no other copy in the source folder, so Spotlight shows only the app you install.

Copy the app to Applications before you connect any terminal sessions, because those connections remember where the app is.

The local signature is not an Apple Developer ID signature. It works for an app you built yourself. If you send your build to someone else, macOS will probably block it, so ask them to build their own copy.

macOS remembers permissions, such as access to your Downloads folder, for one exact build of an ad hoc signed app, so it asks again after every build. To keep them, make a self-signed code signing certificate named **Quindeo Local Signing** in Keychain Access (Certificate Assistant, Create a Certificate, type Code Signing). `build.sh` uses it when it exists, and also accepts one named Perch Local Signing. Keep it on your own Mac.

### Try the next version

The steps above build `main`. To try upcoming changes, switch to `develop` before you build:

```sh
git switch develop
```

## Update

1. In Quindeo, open **Settings** and choose **Quit Quindeo**.
2. From your `quindeo` folder, run:

```sh
git pull
./build.sh
rm -rf /Applications/Quindeo.app
ditto -x -k Site/Quindeo.zip /Applications
open /Applications/Quindeo.app
```

Your sessions and settings are stored outside the app, so they stay. If a terminal connection stops sending events, open **Settings → Terminal connections** and click **Update**.

## Moving from Perch

Quindeo was called Perch before version 2.0. To switch:

1. In Perch, open **Settings → Terminal connections** and click **Disconnect** for each connected agent. If you connected Claude limits, disconnect them too.
2. Choose **Quit Perch** in Settings. Then build and open Quindeo.
3. Connect your agents again in Quindeo. If you saved a Linear key, add it again.
4. When everything looks right, move Perch and `~/Library/Application Support/Perch` to the Trash.

The first start copies your chats, settings, restore points and provider tools. It changes nothing that belongs to Perch. macOS treats Quindeo as a new app, so it asks for permissions once more.

## Remove

1. In **Settings → Terminal connections**, click **Disconnect** for each connected agent. If you connected Claude limits on the Usage page, click **Disconnect Claude limits** too.
2. Choose **Quit Quindeo** in Settings.
3. Move Quindeo from Applications to the Trash.
4. To also delete Quindeo's saved chats, inbox and images, move `~/Library/Application Support/Quindeo` to the Trash. This removes them for good once you empty the Trash.

## Troubleshooting

| Problem | Try this |
|---|---|
| `swift` or `swiftc` is not found | Run `xcode-select --install`, then open a new Terminal window |
| The build stops with Swift errors | Update the Command Line Tools in **System Settings → General → Software Update**, then run `./build.sh` again |
| Quindeo opens but you can't find it | It has no Dock icon. Look at the top center of the screen or press **Control Option Space** |
| An agent shows **CLI not found** | Check that its command runs in Terminal. Quindeo looks in the folders listed under [Agent setup](Docs/GUIDE.md#agent-setup) |
| An agent is installed but a chat fails | Run the agent once in Terminal and finish signing in |
| Terminal sessions don't send approvals | Click **Connect** in **Settings → Terminal connections**, then restart the CLI. In Codex, also trust the hook with `/hooks` |
| Connections stopped after you moved the app | Move Quindeo back to where it was, disconnect, then move it and connect again |

Still stuck? [Report a bug](https://github.com/Sairamsagar/quindeo/issues/new?template=bug.yml) with your Quindeo version, macOS version and the error. Remove private paths and account details first.

## Run the tests

These are the checks GitHub runs on every pull request:

```sh
./build.sh
./test.sh --file-events --server --bridge
python3 Tests/assets.py
node --check Site/demo.js
```

`test.sh` keeps compiled files in your temporary folder, so a repeat run only compiles what changed. The build scripts use every processor core. Set `QUINDEO_JOBS`, for example `QUINDEO_JOBS=4 ./build.sh`, to use fewer cores and less memory.

Run them from a clone in your home folder. The file-event check can fail inside temporary folders such as `/tmp`.

### Full local checks

Use the macOS command-line tools from this directory. The bridge test uses a temporary socket. Use `--file-events` for an isolated filesystem test or `--history` to also read your local session summaries. The server test runs a temporary Node script. The bridge test denies a simulated request. The Python checks initialize the CLIs with temporary home directories without starting a chat.

```sh
./build.sh
./test.sh --history --server --bridge --providers
python3 Tests/handshake.py
python3 Tests/providers.py
python3 Tests/assets.py
./Tests/motion.sh
./Tests/motion.sh --live-hover
./Tests/motion.sh --displays
./Tests/motion.sh --external
./Design/preview.sh
```

The optional --providers flag asserts that all 13 CLIs are available locally. The motion test briefly displays a separate widget with synthetic data. The live hover check positions a temporary panel under the system pointer for about four seconds. Keep the pointer still during that check. Run ./Tests/motion.sh --live-click to click the expanded preview in the temporary test. The preview script writes 48 Retina renders to a temporary directory. Both run separately from the release build.

The build script signs and verifies the staged app before generating Site/Quindeo.zip. A synced workspace can add Finder metadata to its app copy. Use the ZIP for a clean installation. The icon is included. To regenerate it, run `node Design/export-icons.cjs` with Sharp installed, then `iconutil -c icns /tmp/QuindeoNext.iconset -o Quindeo.icns`.
