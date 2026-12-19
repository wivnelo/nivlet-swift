# Nivlet Swift

Native Swift/AppKit rewrite of [Nivlet for Mac](https://github.com/wivnelo/Nivlet), replacing the Hammerspoon + Lua runtime with no change in behaviour. Apple Silicon, macOS 13+.

Ported from `wivnelo/Nivlet` at `6fd4c8f` (2.1.3 / Build 70). Upgrades from 2.1.3 keep the same Bundle ID, settings keys, clipboard history folder, Sparkle feed and key.

## Build and test

```sh
sh scripts/test-all.sh            # everything below
sh scripts/test.sh                # Core logic tests
sh scripts/test-settings-ui.sh    # settings page regression groups, run in WKWebView by the Debug app
sh scripts/build.sh Debug         # build/Debug/Nivlet.app, Bundle ID dev.local.DesktopToolkit.dev
sh scripts/build.sh Release       # build/Release/Nivlet.app, Bundle ID dev.local.DesktopToolkit, with Sparkle
```

No Xcode project: `swiftc` compiles `Sources/Core` (Foundation only, covered by `Tests`), `Sources/App` (AppKit, Carbon, WebKit) and `Sources/Capture` straight into one binary.
The capture and translate helper is the same binary started with `--capture-helper`; `--recognize`, `--prewarm` and `--permission` work as before.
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
- [ ] Packaging: DMG, signing, notarization, upgrade from 2.1.3 on a real machine

The main menu keeps the App, Edit and Window menus. Hammerspoon's File menu (Reload Config, Console) and Help menu are dropped, since nothing in Nivlet uses them.

## Reused instead of rewritten

Small native code was preferred over dependencies to keep the app small. These projects were reviewed for the same tasks:

- Global hotkeys: [soffes/HotKey](https://github.com/soffes/HotKey), [sindresorhus/KeyboardShortcuts](https://github.com/sindresorhus/KeyboardShortcuts) (Carbon `RegisterEventHotKey` directly, about 100 lines)
- Window management: [rxhanson/Rectangle](https://github.com/rxhanson/Rectangle) (geometry ported from Nivlet's own rules)
- Updates: [sparkle-project/Sparkle](https://github.com/sparkle-project/Sparkle) 2.10.0, loaded at run time

## License

MIT, see [LICENSE](LICENSE).
