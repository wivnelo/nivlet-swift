import CoreGraphics
import Foundation

func valueTests() {
    suite("Value keeps booleans and numbers apart through plist and JSON") {
        let original: Value = ["flag": true, "zero": 0, "one": 1, "ratio": 0.5, "list": [false, 1, "x"], "empty": [], "nested": ["off": false]]
        let plist = try PropertyListSerialization.data(fromPropertyList: original.foundation, format: .binary, options: 0)
        let restored = Value(foundation: try PropertyListSerialization.propertyList(from: plist, format: nil))
        expect(restored == original, "plist round trip")
        expect(restored["flag"].bool == true && restored["one"].number == 1 && restored["one"].bool == nil && restored["zero"].bool == nil)
        expect(try Value(json: Data(original.json().utf8)) == original, "JSON round trip")
        expect(Value.number(3).json() == "3" && Value.number(2.5).json() == "2.5")
    }
    suite("Empty Lua tables read as either array or dictionary") {
        expect(Value.array([]).fields == [:] && Value.object([:]).list == [])
        expect(Value.array(["a"]).fields == nil && Value.object(["a": 1]).list == nil)
    }
    suite("Store persists and clears values in its own domain") {
        let domain = "nivlet.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: domain)!
        defer { defaults.removePersistentDomain(forName: domain) }
        let store = Store(defaults: defaults)
        store.set(.general, ["showMenu": false, "count": 2])
        expect(store.get(.general)["showMenu"] == false && store.get(.general)["count"] == 2)
        store.set(.general, nil)
        expect(store.get(.general) == .null)
    }
    suite("Bundle identifiers follow the Lua pattern") {
        for id in ["com.apple.Safari", "a", "_x.y-z", "1Password"] { expect(BundleID.isValid(.string(id)), id) }
        for id: Value in ["", ".com", "a b", "é.app", 3, .string(String(repeating: "a", count: 256))] { expect(!BundleID.isValid(id), "\(id)") }
    }
}

func shortcutTests() {
    func windows(_ shortcuts: [String: Value], enabled: Bool = true) throws -> WindowsConfig {
        try WindowsConfig.parse(["enabled": .bool(enabled), "shortcuts": .object(shortcuts)])
    }
    suite("Window shortcut validation") {
        expect(WindowsConfig.defaults.enabled == false)
        expectFailure("至少选择 Control、Option 或 Command") { try windows(["left": ["key": "K", "mods": ["shift"]]]) }
        expectFailure("不同操作不能使用相同快捷键") { try windows(["left": ["key": "K", "mods": ["cmd", "ctrl"]], "right": ["key": "k", "mods": ["ctrl", "cmd"]]]) }
        expectFailure("快捷键支持字母、数字、方向键、Return、= 或 -") { try windows(["left": ["key": "F12", "mods": ["ctrl"]]]) }
        let valid = try windows(["left": ["key": "", "mods": []], "right": ["key": "k", "mods": ["ctrl", "cmd"]]], enabled: false)
        expect(valid.shortcuts[.left] == nil && valid.shortcuts[.right]?.key == "K")
        expectFailure("设置格式无效") { try WindowsConfig.parse(["enabled": 1, "shortcuts": [:]]) }
        expectFailure("快捷键格式无效") { try windows(["left": "K"]) }
        expectFailure("未知修饰键") { try windows(["left": ["key": "K", "mods": ["ctrl", "fn"]]]) }
        expect(try windows(["left": false]).shortcuts.isEmpty, "false entries are skipped")
    }
    suite("Arrow and special keys normalize; aliases collide") {
        for (input, expected) in ["left": "left", "RIGHT": "right", "ArrowUp": "up", "↓": "down"] {
            expect(try windows(["left": ["key": .string(input), "mods": ["ctrl", "alt"]]]).shortcuts[.left]?.key == expected, input)
        }
        expectFailure("不同操作不能使用相同快捷键") { try windows(["left": ["key": "ArrowLeft", "mods": ["ctrl"]], "right": ["key": "←", "mods": ["ctrl"]]]) }
        for action in WindowAction.allCases {
            expect(try windows([action.rawValue: ["key": "up", "mods": ["ctrl"]]], enabled: false).shortcuts[action] != nil, action.rawValue)
        }
        for (input, expected) in ["Enter": "return", "Return": "return", "=": "=", "-": "-"] {
            expect(try windows(["grow": ["key": .string(input), "mods": ["ctrl"]]]).shortcuts[.grow]?.key == expected, input)
        }
        expectFailure("不同操作不能使用相同快捷键") { try windows(["top": ["key": "up", "mods": ["ctrl"]], "grid9": ["key": "ArrowUp", "mods": ["ctrl"]]]) }
    }
    suite("Shortcut signature, equality and normalization") {
        let item = try Shortcut.parse(["key": "k", "mods": ["alt", "ctrl"]])
        expect(item == Shortcut(key: "K", mods: [.ctrl, .alt]) && item?.signature == "ctrl+alt+K")
        expect(Shortcut(key: "K", mods: [.ctrl]) != Shortcut(key: "K", mods: [.ctrl, .alt]))
        expect(try Shortcut.parse(["key": "", "mods": ["ctrl"]]) == nil, "empty key clears without error")
        expectFailure("至少选择 Control、Option 或 Command") { try Shortcut.parse(["key": "K", "mods": ["shift"]]) }
        expect(Shortcut.sleep.signature == "cmd+L" && Shortcut.defaultPopup.signature == "cmd+shift+V")
        expect(try Shortcut.parse(Shortcut.defaultPopup.value) == Shortcut.defaultPopup)
    }
}

func generalConfigTests() {
    suite("General settings validation matches init.lua") {
        let base: [String: Value] = ["showMenu": true, "appearance": "system"]
        func parse(_ extra: [String: Value]) throws -> GeneralConfig { try GeneralConfig.parse(.object(base.merging(extra) { $1 })) }
        expect(try parse([:]) == GeneralConfig.defaults)
        expectFailure("通用设置格式无效") { try GeneralConfig.parse(["showMenu": 1, "appearance": "system"]) }
        expectFailure("通用设置格式无效") { try parse(["appearance": "blue"]) }
        expectFailure("通用设置格式无效") { try parse(["sleepShortcut": "yes"]) }
        expectFailure("语言设置无效") { try parse(["language": "fr"]) }
        expect(try parse(["language": false]).language == .system)
        expect(try parse(["keepAwake": false, "keepDisplayOn": true]).keepDisplayOn == false)
        expect(try parse(["keepAwake": true, "keepDisplayOn": true]).keepDisplayOn == true)
        expect(try parse(["tabOrder": ["clipSection", "aboutSection", "windowSection"]]).tabOrder == [.clipSection, .windowSection])
        expect(try parse(["tabOrder": [:]]).tabOrder == [])
        expectFailure("通用设置格式无效") { try parse(["tabOrder": false]) }
        expectFailure("通用设置格式无效") { try parse(["tabOrder": ["clipSection", "clipSection"]]) }
        expectFailure("通用设置格式无效") { try parse(["tabOrder": ["generalSection"]]) }
        expectFailure("通用设置格式无效") { try parse(["tabOrder": ["unknown"]]) }
        let config = try parse(["language": "ja", "sleepShortcut": true, "tabOrder": ["systemSection"]])
        expect(try GeneralConfig.parse(config.value) == config, "round trip")
    }
}

func windowLayoutTests() {
    let bounds = CGRect(x: -1800, y: -900, width: 1800, height: 900)
    func check(_ action: WindowAction, _ expected: CGRect, in area: CGRect = bounds, current: CGRect? = nil, line: UInt = #line) {
        guard let actual = WindowLayout.frame(for: action, in: area, current: current) else { return expect(false, action.rawValue, line: line) }
        let close = [actual.minX - expected.minX, actual.minY - expected.minY, actual.width - expected.width, actual.height - expected.height].allSatisfy { abs($0) < 0.001 }
        expect(close, "\(action.rawValue) \(actual)", line: line)
    }
    suite("Window halves, corners, portrait thirds, nine cells and resize bounds") {
        check(.right, CGRect(x: -960, y: 40, width: 960, height: 1040), in: CGRect(x: -1920, y: 40, width: 1920, height: 1040))
        check(.top, CGRect(x: -1800, y: -900, width: 1800, height: 450))
        check(.bottom, CGRect(x: -1800, y: -450, width: 1800, height: 450))
        for (action, x, y) in [(WindowAction.topLeft, -1800.0, -900.0), (.topRight, -900, -900), (.bottomLeft, -1800, -450), (.bottomRight, -900, -450)] {
            check(action, CGRect(x: x, y: y, width: 900, height: 450))
        }
        check(.center, CGRect(x: -1350, y: -675, width: 900, height: 450))
        for (action, offset, span) in [(WindowAction.leftThird, 0.0, 1.0), (.middleThird, 1, 1), (.rightThird, 2, 1), (.leftTwoThirds, 0, 2), (.rightTwoThirds, 1, 2)] {
            check(action, CGRect(x: -1800 + 600 * offset, y: -900, width: 600 * span, height: 900))
            check(action, CGRect(x: -900, y: -1800 + 600 * offset, width: 900, height: 600 * span), in: CGRect(x: -900, y: -1800, width: 900, height: 1800))
        }
        for (index, action) in [WindowAction.grid1, .grid2, .grid3, .grid4, .grid5, .grid6, .grid7, .grid8, .grid9].enumerated() {
            check(action, CGRect(x: -1800 + Double(index % 3) * 600, y: -900 + Double(index / 3) * 300, width: 600, height: 300))
        }
        let window = CGRect(x: -1500, y: -700, width: 400, height: 300)
        check(.grow, CGRect(x: -1520, y: -720, width: 440, height: 340), current: window)
        check(.shrink, CGRect(x: -1480, y: -680, width: 360, height: 260), current: window)
        check(.grow, bounds, current: bounds)
        let tiny = WindowLayout.frame(for: .shrink, in: bounds, current: CGRect(x: -1800, y: -900, width: 20, height: 20))!
        expect(tiny.width > 0 && tiny.height > 0)
        expect(WindowLayout.frame(for: .restore, in: bounds, current: nil) == nil && WindowLayout.frame(for: .screenLeft, in: bounds, current: nil) == nil)
    }
}

func i18nTests(resources: URL) {
    suite("Four-language system mapping, explicit modes and API fallback") {
        var preferred: [String]? = ["en-US"]
        let i18n = I18n(dictionaryDirectory: resources) { preferred }
        expect(i18n.mode == .system && i18n.language == "en")
        let cases = ["zh-Hans-CN": "zh-Hans", "zh-Hans-TW": "zh-Hans", "zh_Hans_HK": "zh-Hans", "zh-CN": "zh-Hans", "zh-SG": "zh-Hans", "zh": "zh-Hans",
                     "zh-Hant": "zh-Hant", "zh-Hant-CN": "zh-Hant", "zh-TW": "zh-Hant", "zh_HK": "zh-Hant", "zh-MO": "zh-Hant",
                     "ja": "ja", "ja-JP": "ja", "ja_JP": "ja", "en-US": "en", "fr-FR": "en"]
        for (locale, language) in cases {
            preferred = [locale]
            expect(i18n.language == language, locale)
        }
        preferred = []
        expect(i18n.language == "en")
        preferred = nil
        expect(i18n.language == "zh-Hans")
        for mode in [LanguageMode.simplifiedChinese, .english, .traditionalChinese, .japanese] {
            i18n.mode = mode
            preferred = ["fr-FR"]
            expect(i18n.language == mode.rawValue)
            expect(i18n.t("用户自己的内容") == "用户自己的内容" && i18n.t("com.example.App") == "com.example.App")
            if mode == .simplifiedChinese { expect(i18n.translations.isEmpty && i18n.t("设置…") == "设置…") }
            else { expect(i18n.translations["设置…"] != nil && i18n.t("设置…") == i18n.translations["设置…"]) }
        }
        i18n.mode = .english
        expect(i18n.t("设置…") == "Settings…" && i18n.t(Failure("快捷键被系统占用：", "cmd+L")) == i18n.t("快捷键被系统占用：") + "cmd+L")
        expect(LanguageMode(stored: "invalid") == .system && LanguageMode(stored: "ja") == .japanese && LanguageMode(stored: nil) == .system)
    }
    suite("Dictionaries cover the same keys with matching placeholders") {
        func load(_ name: String) throws -> [String: String] {
            try JSONDecoder().decode([String: String].self, from: Data(contentsOf: resources.appendingPathComponent("\(name).json")))
        }
        let pattern = try NSRegularExpression(pattern: "%[-+ #0]*\\d*\\.?\\d*[cdeEfgGiouxXqs]|\\{[A-Za-z0-9_]+\\}")
        func placeholders(_ text: String) -> [String] {
            pattern.matches(in: text, range: NSRange(text.startIndex..., in: text)).map { String(text[Range($0.range, in: text)!]) }.sorted()
        }
        let english = try load("en")
        for name in ["zh-Hant", "ja"] {
            let dictionary = try load(name)
            expect(Set(dictionary.keys) == Set(english.keys), "\(name) key coverage")
            for (key, value) in dictionary {
                expect(!value.trimmingCharacters(in: .whitespaces).isEmpty, "empty \(name) \(key)")
                expect(placeholders(key) == placeholders(value), "placeholder \(name) \(key)")
            }
        }
        print("  \(english.count) keys")
    }
}

func keepAwakeTests() {
    suite("Keep-awake transitions roll back on every failure combination") {
        final class Power {
            var nextID: UInt32 = 1, calls = 0, creates = 0, releases = 0, failBits: UInt32 = 0
            var live: Set<UInt32> = [1]
            func failing() -> Bool { defer { calls += 1 }; return calls < 32 && failBits & (1 << UInt32(calls)) != 0 }
            func create(_: Bool) -> UInt32? {
                if failing() { return nil }
                nextID += 1; live.insert(nextID); creates += 1; return nextID
            }
            func release(_ id: UInt32) -> Bool {
                precondition(id != 1 && live.contains(id))
                if failing() { return false }
                live.remove(id); releases += 1; return true
            }
            func owns(_ state: KeepAwakeAssertions) -> Bool { live == Set([1, state.system, state.display].filter { $0 != 0 }) }
        }
        var scenarios = 0
        for before in 0..<3 {
            for after in 0..<4 {
                for failures: UInt32 in 0..<256 {
                    let power = Power()
                    var state = KeepAwakeAssertions(create: power.create, release: power.release)
                    expect(state.set(awake: before > 0, display: before == 2).ok)
                    power.calls = 0; power.failBits = failures
                    let awake = after & 1 != 0, display = awake && after & 2 != 0
                    let result = state.set(awake: awake, display: display)
                    expect(power.owns(state))
                    if result.ok { expect(state.isAwake == awake && state.keepsDisplayOn == display) }
                    else if result.restored { expect(state.isAwake == (before > 0) && state.keepsDisplayOn == (before == 2)) }
                    power.calls = 0; power.failBits = 0
                    expect(state.stop() && power.owns(state))
                    let total = power.calls
                    expect(state.stop() && power.calls == total && power.creates == power.releases)
                    scenarios += 1
                }
            }
        }
        let power = Power()
        var state = KeepAwakeAssertions(create: power.create, release: power.release)
        expect(state.set(awake: true, display: true).ok)
        let total = power.calls
        for _ in 0..<100_000 where !state.set(awake: true, display: true).ok { expect(false) }
        expect(power.calls == total && power.creates == 2)
        power.calls = 0; power.failBits = 1
        expect(!state.stop() && !state.isAwake && state.keepsDisplayOn && power.owns(state))
        power.failBits = 0
        expect(state.stop() && power.owns(state))
        print("  \(scenarios) transition/failure scenarios")
    }
}
