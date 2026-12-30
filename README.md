# Nivlet Swift

Native Swift/AppKit rewrite of [Nivlet for Mac](https://github.com/wivnelo/Nivlet), replacing the Hammerspoon + Lua runtime with no change in behaviour. Apple Silicon, macOS 13+.

Ported from `wivnelo/Nivlet` at `6fd4c8f` (2.1.3 / Build 70). Upgrades from 2.1.3 keep the same Bundle ID, settings keys, clipboard history folder, Sparkle feed and key.

## Install with an AI agent

The signed and notarized 3.0.0 release is on [Nivlet for Mac](https://github.com/wivnelo/Nivlet/releases/latest). To install from source instead, a coding agent that can run shell commands on your Mac, such as Claude Code or Codex, can build it for you. You need an Apple Silicon Mac with Xcode 26 or later (the full app, not only the Command Line Tools).

Paste this into the agent:

```text
Install Nivlet on this Mac from https://github.com/wivnelo/nivlet-swift.
Follow "Steps for the agent" in its README exactly, and stop and tell me if a step fails.
```

The build **replaces an installed Nivlet** and uses its settings and clipboard history.

### Steps for the agent

1. Check the Mac. Continue only if this prints `arm64` and Xcode 26 or later:

   ```sh
   uname -m
   xcodebuild -version
   ```

   If `xcodebuild` reports the Command Line Tools but Xcode is installed, run `export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer` in the shell used for the build. Leave installing Xcode or accepting its license to the user.

2. Get the source and build it. The build downloads Sparkle 2.10.0 from GitHub, checks its SHA-256, signs the app locally (ad hoc) and verifies the signature:

   ```sh
   git clone https://github.com/wivnelo/nivlet-swift.git
   cd nivlet-swift
   sh scripts/test.sh
   sh scripts/build.sh Release
   ```

   The app is `build/Release/Nivlet.app`. Do not install the Debug build.

3. If `/Applications/Nivlet.app` exists, **ask the user before replacing it**. Once they agree, ask them to save any open settings and quit Nivlet from its menu, then back up the app, preferences and data:

   ```sh
   backup="$HOME/Nivlet-backup-$(date +%Y%m%d-%H%M%S)"
   mkdir -m 700 "$backup"
   ditto -c -k --keepParent /Applications/Nivlet.app "$backup/Nivlet.app.zip"
   defaults export dev.local.DesktopToolkit "$backup/preferences.plist"
   data="$HOME/Library/Application Support/dev.local.DesktopToolkit"
   if [ -d "$data" ]; then ditto "$data" "$backup/data"; fi
   ```

   The backup can contain clipboard history in plain text: do not read or upload it. Continue only if every command succeeded.

4. Install and open the app:

   ```sh
   rm -rf /Applications/Nivlet.app
   ditto build/Release/Nivlet.app /Applications/Nivlet.app
   codesign --verify --deep --strict /Applications/Nivlet.app
   open /Applications/Nivlet.app
   ```

5. Tell the user where the backup is and what is left for them to do. Do not change these settings for them:
   - Click the **N** in the menu bar, choose **Settings…**, turn on the tools they want and save.
   - Allow Nivlet under System Settings → Privacy & Security: **Accessibility** for window actions, Option-paste and selection translation, **Screen Recording** for screenshots. If an old Nivlet entry is on but has no effect, remove it and add `/Applications/Nivlet.app` again.
   - For browser routing, set Nivlet as the default browser.

Never disable Gatekeeper or SIP, and do not use `sudo`.

To update a source build, run `git pull` and repeat steps 2–5; macOS may ask for the permissions again, because the local signature changes with each build. Do not use **Check for Updates**: a source build has build number 1, so the update feed offers the signed release (build 75 or later) and installing it replaces your build. To go back to a release, quit Nivlet and install it from [Nivlet for Mac](https://github.com/wivnelo/Nivlet/releases/latest).

## Build and test

```sh
sh scripts/test-all.sh            # everything below
sh scripts/test.sh                # Core logic tests
sh scripts/test-settings-ui.sh    # settings page regression groups, run in WKWebView by the Debug app
python3 Tests/app/app_runtime.py build/Debug/Nivlet.app    # links and system info in the running Debug app
sh scripts/test-updater.sh        # Check for Updates against the bundled Sparkle, without a feed
sh scripts/build.sh Debug         # build/Debug/Nivlet.app, Bundle ID dev.local.DesktopToolkit.dev
sh scripts/build.sh Release       # build/Release/Nivlet.app, Bundle ID dev.local.DesktopToolkit, with Sparkle
```

Release packaging signs with Developer ID, notarizes and staples the app and a ULFO DMG into `build/dist`:

```sh
NIVLET_SIGN_IDENTITY="Developer ID Application: …" NIVLET_NOTARY_PROFILE=<notarytool profile> \
NIVLET_BUILD_NUMBER=<build> NIVLET_DMGBUILD=<dmgbuild> python3 scripts/package.py
python3 scripts/update-feed.py build/dist/Nivlet-<version>-build<build>-arm64.zip --notes <notes.md> \
    --download-url <zip url> --release-url <release page> --output appcast.xml
```

Building needs Xcode 26 or later: translation uses the macOS 26 SDK. The app still runs on macOS 13+.

No Xcode project: `swiftc` compiles `Sources/Core` (Foundation only, covered by `Tests`) and `Sources/App` (AppKit, Carbon, WebKit) into the app, and `Sources/Capture` into `Contents/Helpers/capture-helper`.
The helper keeps its own executable, as in Nivlet 2.1.3: a second process started from the app's own executable would register as a second copy of the app, and quit requests, updates and logout could reach it instead of the app.
Debug builds use their own Bundle ID, so they never read or write the settings of an installed Nivlet.

## Layout

| Path | Contents |
|---|---|
| `Sources/Core` | Settings values and storage, i18n, validation, shortcut conflicts, URL routing, clipboard history rules, batch save, configuration import/export, keep-awake state |
| `Sources/App` | App lifecycle, module runtimes (`Modules`), settings window and bridge (`Settings`), hotkeys, menus, alerts, Sparkle loader (`Platform`) |
| `Sources/Capture` | Screenshot, annotation, OCR, pins and translation, from Nivlet's capture helper |
| `Resources/settings.html` | Settings page, unchanged from Nivlet 2.1.3 |
| `Resources/localizations` | UI dictionaries (en, zh-Hant, ja; zh-Hans is the source text) and main menu titles |

## Progress

- [x] Foundation: Store, I18n, Shortcut validation, Hotkey, Alert, main menu, single instance, Sparkle loader, build and CI
- [x] Settings bridge with every action and the full `reply` state
- [x] Modules: windows, launcher, input method, clipboard, browser routing, system info, keep awake and sleep, capture and translate, import/export and batch save, updates
- [x] Tests: Lua logic ported to Swift suites; settings page JS tests and UI groups; OCR recognition
- [x] Packaging: Developer ID signing, notarization, ULFO DMG, signed update feed
- [x] 3.0.0 (Build 75) released from `359cbef`
- [x] Sparkle upgrade 2.1.3 → 3.0.0 (Build 71) on an M1 Pro with a local feed: settings, clipboard history and permissions kept

The main menu has the same menus as 2.1.3. Three File and Help commands act on what replaced the Lua runtime: Reload Config reopens Nivlet, Open Config shows its preferences file in Finder, and Console opens the macOS Console. Nivlet Help opens the website.

Hold Command and Option while opening Nivlet to reset its settings.

## Reused instead of rewritten

Small native code was preferred over dependencies to keep the app small. These projects were reviewed for the same tasks:

- Global hotkeys: [soffes/HotKey](https://github.com/soffes/HotKey), [sindresorhus/KeyboardShortcuts](https://github.com/sindresorhus/KeyboardShortcuts) (Carbon `RegisterEventHotKey` directly, about 100 lines)
- Window management: [rxhanson/Rectangle](https://github.com/rxhanson/Rectangle) (geometry ported from Nivlet's own rules)
- Updates: [sparkle-project/Sparkle](https://github.com/sparkle-project/Sparkle) 2.10.0, loaded at run time

## License

MIT, see [LICENSE](LICENSE).
