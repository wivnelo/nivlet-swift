# Nivlet Swift

Native Swift/AppKit rewrite of [Nivlet for Mac](https://github.com/wivnelo/Nivlet), replacing the Hammerspoon + Lua runtime with no change in behaviour. Apple Silicon, macOS 13+.

Ported from `wivnelo/Nivlet` at `6fd4c8f` (2.1.3 / Build 70). Upgrades from 2.1.3 keep the same Bundle ID, settings keys, clipboard history folder, Sparkle feed and key.

## Build and test

```sh
sh scripts/test.sh            # Core logic tests
sh scripts/build.sh Debug     # build/Debug/Nivlet.app, Bundle ID dev.local.DesktopToolkit.dev
sh scripts/build.sh Release   # build/Release/Nivlet.app, Bundle ID dev.local.DesktopToolkit, with Sparkle
```

No Xcode project: `swiftc` compiles `Sources/Core` (Foundation only, covered by `Tests`) and `Sources/App` (AppKit, Carbon, WebKit) straight into the app.
Debug builds use their own Bundle ID, so they never read or write the settings of an installed Nivlet.

## Layout

| Path | Contents |
|---|---|
| `Sources/Core` | Settings values and storage, i18n, shortcut and settings validation, window geometry, keep-awake state |
| `Sources/App` | App lifecycle, main and status menus, global hotkeys, HUD alerts, settings window, Sparkle loader |
| `Resources/settings.html` | Settings page, unchanged from Nivlet 2.1.3 |
| `Resources/localizations` | UI dictionaries (en, zh-Hant, ja; zh-Hans is the source text) and main menu titles |

## Progress

- [x] Foundation: Store, I18n, Shortcut validation, Hotkey, Alert, main menu, single instance, Sparkle loader, build and CI
- [ ] Settings bridge with the full `reply` state
- [ ] Modules: windows → launcher → input method → clipboard → browser → system info → keep awake and sleep → capture and translate → import/export and batch save → updates
- [ ] Remaining Lua, JS and Python tests
- [ ] Packaging: DMG, signing, notarization, upgrade from 2.1.3 on a real machine

The main menu keeps the App, Edit and Window menus. Hammerspoon's File menu (Reload Config, Console) and Help menu are dropped, since nothing in Nivlet uses them.

## Reused instead of rewritten

Small native code was preferred over dependencies to keep the app small. These projects were reviewed for the same tasks:

- Global hotkeys: [soffes/HotKey](https://github.com/soffes/HotKey), [sindresorhus/KeyboardShortcuts](https://github.com/sindresorhus/KeyboardShortcuts) (Carbon `RegisterEventHotKey` directly, about 100 lines)
- Window management: [rxhanson/Rectangle](https://github.com/rxhanson/Rectangle) (geometry ported from Nivlet's own rules)
- Updates: [sparkle-project/Sparkle](https://github.com/sparkle-project/Sparkle) 2.10.0, loaded at run time

## License

MIT, see [LICENSE](LICENSE).
