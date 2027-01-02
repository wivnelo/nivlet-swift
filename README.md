# Nivlet Swift

Native Swift/AppKit rewrite of [Nivlet for Mac](https://github.com/wivnelo/Nivlet), replacing the Hammerspoon + Lua runtime with no change in behaviour. Apple Silicon, macOS 13+.

Ported from `wivnelo/Nivlet` at `6fd4c8f` (2.1.3 / Build 70). Upgrades from 2.1.3 keep the same Bundle ID, settings keys, clipboard history folder, Sparkle feed and key.

## Install

Nivlet needs an Apple Silicon Mac with macOS 13 or later. Download the signed and notarized DMG from the [latest release](https://github.com/wivnelo/Nivlet/releases/latest) and drag `Nivlet.app` to Applications, or let an [AI agent](#install-with-an-ai-agent) do it. From 2.1.3, you can also use **About → Check for Updates**.

### Size

The native rewrite no longer ships the Hammerspoon and Lua runtime:

| | 2.1.3 (Build 70) | 3.0.0 (Build 75) | Change |
|---|---:|---:|---:|
| ZIP download | 8.20 MB | 1.30 MB | −84% |
| DMG download | 9.37 MB | 1.93 MB | −79% |
| Installed app | 25.5 MB | 3.0 MB | −88% |

Measured from the published arm64 files (1 MB = 1,000,000 bytes). The installed size is the total size of the files in `Nivlet.app`, without your settings and history.

## Install with an AI agent

A coding agent that can run shell commands on your Mac, such as Claude Code or Codex, can install the release for you. Paste this into the agent:

```text
Install Nivlet on this Mac. Read https://github.com/wivnelo/nivlet-swift/blob/main/README.md
and follow "Steps for the agent" exactly. Stop and tell me if a step fails.
```

An installed Nivlet is replaced; its settings and clipboard history folder are kept.

### Steps for the agent

Run each block in order and continue only if it succeeds. Never disable Gatekeeper or SIP, remove quarantine attributes or use `sudo`.

1. Check the Mac. Continue only if it prints `arm64` and macOS 13 or later:

   ```sh
   uname -m
   sw_vers -productVersion
   ```

2. Download the latest release, as listed in Nivlet's update feed, and check its SHA-256:

   ```sh
   rm -rf /tmp/nivlet-install && mkdir /tmp/nivlet-install && cd /tmp/nivlet-install &&
   curl -fsSLO https://wivnelo.github.io/Nivlet/appcast.xml &&
   zip=$(sed -n 's/.*<enclosure[^>]* url="\([^"]*-arm64\.zip\)".*/\1/p' appcast.xml | head -n 1) &&
   curl -fsSLO "$zip" && curl -fsSLO "${zip%.zip}.sha256" &&
   grep '\.zip$' Nivlet-*.sha256 | shasum -a 256 -c - &&
   ditto -x -k Nivlet-*.zip .
   ```

3. Check that the app is signed by Nivlet's developer and notarized by Apple. The second command must print `accepted` and `source=Notarized Developer ID`:

   ```sh
   codesign --verify --deep --strict -R='anchor apple generic and certificate leaf[subject.OU] = "3Z4GD8C2JP"' /tmp/nivlet-install/Nivlet.app &&
   spctl --assess --type execute --verbose /tmp/nivlet-install/Nivlet.app
   ```

4. If `/Applications/Nivlet.app` does not exist, go to step 5. Otherwise compare the installed and downloaded builds:

   ```sh
   defaults read /Applications/Nivlet.app/Contents/Info CFBundleVersion
   defaults read /tmp/nivlet-install/Nivlet.app/Contents/Info CFBundleVersion
   ```

   If they are the same, tell the user it is already installed and stop. If not, **ask the user before replacing it**. Once they agree, ask them to save any open settings and quit Nivlet from its menu, then back up the app, preferences and data:

   ```sh
   ! pgrep -x Nivlet &&
   backup="$HOME/Nivlet-backup-$(date +%Y%m%d-%H%M%S)" &&
   data="$HOME/Library/Application Support/dev.local.DesktopToolkit" &&
   mkdir -m 700 "$backup" &&
   ditto -c -k --keepParent /Applications/Nivlet.app "$backup/Nivlet.app.zip" &&
   defaults export dev.local.DesktopToolkit "$backup/preferences.plist" &&
   if [ -d "$data" ]; then ditto "$data" "$backup/data"; fi &&
   echo "$backup"
   ```

   If this prints only a number, Nivlet is still running. The backup can contain clipboard history in plain text: do not read or upload it.

5. Install and open the app:

   ```sh
   rm -rf /Applications/Nivlet.app &&
   ditto /tmp/nivlet-install/Nivlet.app /Applications/Nivlet.app &&
   codesign --verify --deep --strict /Applications/Nivlet.app &&
   open /Applications/Nivlet.app &&
   rm -rf /tmp/nivlet-install
   ```

6. Tell the user which version is installed, where the backup is, and what is left for them to do. Do not change these settings for them:
   - Click the **N** in the menu bar, choose **Settings…**, turn on the tools they want and save.
   - Allow Nivlet under System Settings → Privacy & Security: **Accessibility** for window actions, Option-paste and selection translation, **Screen Recording** for screenshots. If an old Nivlet entry is on but has no effect, remove it and add `/Applications/Nivlet.app` again.
   - For browser routing, set Nivlet as the default browser.

### Install from source

Use the release unless you want to change the code. With Xcode 26 or later (the full app, not only the Command Line Tools), build the app, then quit Nivlet and replace `/Applications/Nivlet.app` with `build/Release/Nivlet.app`:

```sh
git clone https://github.com/wivnelo/nivlet-swift.git
cd nivlet-swift
sh scripts/build.sh Release
```

A source build shares the release's Bundle ID and settings, but is signed locally, so macOS may ask for the permissions again after each build. Its build number is 1, so **Check for Updates** offers the signed release, which replaces your build.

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
- [x] 3.0.1 (Build 76): opens XHTML files, so System Settings lists Nivlet as a default browser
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
