# Nivlet Swift

Native Swift/AppKit rewrite of [Nivlet for Mac](https://github.com/wivnelo/Nivlet), replacing the Hammerspoon + Lua runtime with no change in behaviour. Apple Silicon, macOS 13+.

Ported from `wivnelo/Nivlet` at `6fd4c8f` (2.1.3 / Build 70). Upgrades from 2.1.3 keep the same Bundle ID, settings keys, clipboard history folder, Sparkle feed and key.

## Build and test

```sh
sh scripts/test-all.sh            # everything below
sh scripts/test.sh                # Core logic tests
sh scripts/test-settings-ui.sh    # settings page regression groups, run in WKWebView by the Debug app
python3 Tests/app/app_runtime.py build/Debug/Nivlet.app    # links and system info in the running Debug app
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
- [x] Sparkle upgrade 2.1.3 → 3.0.0 on an M1 Pro with a local feed: settings, clipboard history and permissions kept

The main menu keeps the App, Edit and Window menus. Hammerspoon's File menu (Reload Config, Console) and Help menu are dropped, since nothing in Nivlet uses them.

## Reused instead of rewritten

Small native code was preferred over dependencies to keep the app small. These projects were reviewed for the same tasks:

- Global hotkeys: [soffes/HotKey](https://github.com/soffes/HotKey), [sindresorhus/KeyboardShortcuts](https://github.com/sindresorhus/KeyboardShortcuts) (Carbon `RegisterEventHotKey` directly, about 100 lines)
- Window management: [rxhanson/Rectangle](https://github.com/rxhanson/Rectangle) (geometry ported from Nivlet's own rules)
- Updates: [sparkle-project/Sparkle](https://github.com/sparkle-project/Sparkle) 2.10.0, loaded at run time

## License

MIT, see [LICENSE](LICENSE).
