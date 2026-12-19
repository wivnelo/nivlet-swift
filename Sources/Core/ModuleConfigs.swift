protocol ModuleConfig: Equatable {
    static var defaults: Self { get }
    static func parse(_ value: Value) throws -> Self
    var value: Value { get }
}

extension Shortcut {
    static func normalize(_ value: Value) throws -> Shortcut? {
        value.isTruthy ? try parse(value) : nil
    }
}

private func ruleName(_ rule: Value, fallback: String) -> String {
    rule["name"].string ?? fallback
}

struct AppShortcutRule: Equatable {
    var bundleID: String
    var name: String
    var shortcut: Shortcut?
}

struct LauncherConfig: ModuleConfig {
    var enabled: Bool
    var rules: [AppShortcutRule]

    static let defaults = LauncherConfig(enabled: false, rules: [])

    static func parse(_ value: Value) throws -> LauncherConfig {
        guard let enabled = value["enabled"].bool, value["rules"].isTable else { throw Failure("应用启动设置格式无效") }
        var rules: [AppShortcutRule] = []
        var apps = Set<String>(), signatures = Set<String>()
        for rule in value["rules"].elements {
            guard rule.isTable, BundleID.isValid(rule["bundleID"]), let bundleID = rule["bundleID"].string else { throw Failure("请选择要启动的应用") }
            guard !apps.contains(bundleID.lowercased()) else { throw Failure("同一应用只能配置一个启动快捷键") }
            let shortcut = try Shortcut.normalize(rule["shortcut"])
            if let shortcut, !signatures.insert(shortcut.signature).inserted { throw Failure("不同应用不能使用相同快捷键") }
            apps.insert(bundleID.lowercased())
            rules.append(AppShortcutRule(bundleID: bundleID, name: ruleName(rule, fallback: bundleID), shortcut: shortcut))
        }
        return LauncherConfig(enabled: enabled, rules: rules)
    }

    var value: Value {
        ["enabled": .bool(enabled), "rules": .array(rules.map { rule in
            var fields: [String: Value] = ["bundleID": .string(rule.bundleID), "name": .string(rule.name)]
            if let shortcut = rule.shortcut { fields["shortcut"] = shortcut.value }
            return .object(fields)
        })]
    }

    func conflicts(_ shortcut: Shortcut?) -> Bool {
        guard let shortcut else { return false }
        return rules.contains { $0.shortcut == shortcut }
    }
}

struct InputRule: Equatable {
    var bundleID: String
    var sourceID: String
    var name: String
}

struct InputConfig: ModuleConfig {
    var enabled: Bool
    var rules: [InputRule]

    static let defaults = InputConfig(enabled: false, rules: [])

    static func parse(_ value: Value) throws -> InputConfig { try parse(value, available: nil) }

    static func parse(_ value: Value, available: Set<String>?) throws -> InputConfig {
        guard let enabled = value["enabled"].bool, value["rules"].isTable else { throw Failure("输入法设置格式无效") }
        var rules: [InputRule] = []
        var used = Set<String>()
        for rule in value["rules"].elements {
            guard rule.isTable, BundleID.isValid(rule["bundleID"]), let bundleID = rule["bundleID"].string,
                  let sourceID = rule["sourceID"].string, !sourceID.isEmpty else { throw Failure("请选择应用和输入法") }
            guard used.insert(bundleID.lowercased()).inserted else { throw Failure("同一应用只能配置一条输入法规则") }
            if enabled, let available, !available.contains(sourceID) { throw Failure("输入法不可用，请重新选择：", sourceID) }
            rules.append(InputRule(bundleID: bundleID, sourceID: sourceID, name: ruleName(rule, fallback: bundleID)))
        }
        return InputConfig(enabled: enabled, rules: rules)
    }

    var value: Value {
        ["enabled": .bool(enabled), "rules": .array(rules.map {
            ["bundleID": .string($0.bundleID), "sourceID": .string($0.sourceID), "name": .string($0.name)]
        })]
    }
}

struct ClipboardConfig: ModuleConfig {
    var enabled: Bool
    var limit: Int
    var minutes: Int
    var images: Bool
    var persistent: Bool
    var excluded: [String]

    static let maximumImages = 10
    static let defaults = ClipboardConfig(enabled: false, limit: 50, minutes: 30, images: true, persistent: false,
                                          excluded: ["com.apple.Passwords", "com.1password.1password", "com.agilebits.onepassword7", "com.bitwarden.desktop"])

    static func parse(_ value: Value) throws -> ClipboardConfig {
        func integer(_ field: String, in range: ClosedRange<Double>) -> Int? {
            guard let number = value[field].number, number == number.rounded(), range.contains(number) else { return nil }
            return Int(number)
        }
        guard value.isTable, let enabled = value["enabled"].bool, let limit = integer("limit", in: 10...100),
              let minutes = integer("minutes", in: 0...1440), value["excluded"].isTable else {
            throw Failure("容量须为 10–100 条，保留时间须为 1–1440 分钟或 0（永久）")
        }
        for field in ["images", "persistent", "paused"] where value[field] != .null && value[field].bool == nil {
            throw Failure("图片和缓存设置格式无效")
        }
        var excluded: [String] = []
        for id in value["excluded"].elements {
            guard BundleID.isValid(id), let bundleID = id.string else { throw Failure("排除应用须填写有效 Bundle ID") }
            if !excluded.contains(bundleID) { excluded.append(bundleID) }
        }
        return ClipboardConfig(enabled: enabled && value["paused"] != true, limit: limit, minutes: minutes,
                               images: value["images"] != false, persistent: value["persistent"] == true, excluded: excluded)
    }

    var value: Value {
        ["enabled": .bool(enabled), "limit": .number(Double(limit)), "minutes": .number(Double(minutes)), "images": .bool(images),
         "persistent": .bool(persistent), "excluded": .array(excluded.map(Value.string))]
    }
}

struct SystemConfig: ModuleConfig {
    static let fields = ["network", "cpu", "memory", "disk", "ipv4", "ipv6", "date", "lunar"]

    var shown: [String: Bool]

    static let defaults = SystemConfig(shown: Dictionary(uniqueKeysWithValues: fields.map { ($0, true) }))

    static func parse(_ value: Value) throws -> SystemConfig {
        guard value.isTable else { throw Failure("系统信息设置格式无效") }
        var shown: [String: Bool] = [:]
        for field in fields {
            guard let on = value[field].bool else { throw Failure("系统信息开关格式无效") }
            shown[field] = on
        }
        return SystemConfig(shown: shown)
    }

    subscript(field: String) -> Bool { shown[field] == true }

    var value: Value { .object(shown.mapValues(Value.bool)) }
}

struct CaptureConfig: ModuleConfig {
    var enabled: Bool
    var shortcut: Shortcut?
    var saveDirectory: String
    var format: String
    var snapWindows: Bool
    var loupe: Bool

    static let defaults = CaptureConfig(enabled: false, shortcut: Shortcut(key: "F1", mods: []), saveDirectory: "~/Pictures/Nivlet",
                                        format: "png", snapWindows: true, loupe: true)

    static func parseShortcut(_ value: Value) throws -> Shortcut? {
        guard value.isTruthy else { return nil }
        guard value.isTable, let rawKey = value["key"].string, value["mods"].isTable else { throw Failure("快捷键格式无效") }
        let key = Shortcut.asciiUppercased(rawKey)
        if let number = functionKeyNumber(key), (1...19).contains(number) {
            var flags = Set<Modifier>()
            for item in value["mods"].elements {
                guard let modifier = item.string.flatMap(Modifier.init(rawValue:)) else { throw Failure("未知修饰键") }
                flags.insert(modifier)
            }
            return Shortcut(key: key, mods: Modifier.allCases.filter(flags.contains))
        }
        return try Shortcut.normalize(value)
    }

    private static func functionKeyNumber(_ key: String) -> Int? {
        let digits = key.dropFirst()
        guard key.hasPrefix("F"), (1...2).contains(digits.count), digits.allSatisfy({ ("0"..."9").contains($0) }) else { return nil }
        return Int(digits)
    }

    static func parse(_ value: Value) throws -> CaptureConfig {
        guard value.isTable, let enabled = value["enabled"].bool else { throw Failure("截图设置格式无效") }
        let shortcut = try parseShortcut(value["shortcut"])
        guard let directory = value["saveDirectory"].string, !directory.isEmpty, directory.utf8.count <= 1024,
              directory.hasPrefix("/") || directory.hasPrefix("~/") else { throw Failure("保存位置无效") }
        guard let format = value["format"].string, format == "png" || format == "jpg" else { throw Failure("截图格式无效") }
        for field in ["snapWindows", "loupe"] where value[field] != .null && value[field].bool == nil { throw Failure("截图设置格式无效") }
        return CaptureConfig(enabled: enabled, shortcut: shortcut, saveDirectory: directory, format: format,
                             snapWindows: value["snapWindows"] != false, loupe: value["loupe"] != false)
    }

    var value: Value {
        ["enabled": .bool(enabled), "shortcut": shortcut?.value ?? false, "saveDirectory": .string(saveDirectory), "format": .string(format),
         "snapWindows": .bool(snapWindows), "loupe": .bool(loupe)]
    }

    func conflicts(_ other: Shortcut?) -> Bool {
        guard enabled, let other, let shortcut else { return false }
        return other == shortcut
    }
}

enum TapTrigger: Equatable {
    enum Side { case left, right }

    case off
    case double(Modifier, Side?)

    static func named(_ name: String) -> TapTrigger? {
        if name == "off" { return .off }
        for (suffix, modifier) in [("Alt", Modifier.alt), ("Cmd", .cmd), ("Ctrl", .ctrl)] {
            switch name {
            case "double\(suffix)": return .double(modifier, nil)
            case "doubleLeft\(suffix)": return .double(modifier, .left)
            case "doubleRight\(suffix)": return .double(modifier, .right)
            default: continue
            }
        }
        return nil
    }

    func overlaps(_ other: TapTrigger) -> Bool {
        guard case .double(let modifier, let side) = self, case .double(let otherModifier, let otherSide) = other else { return false }
        return modifier == otherModifier && (side == nil || otherSide == nil || side == otherSide)
    }
}

struct TranslateConfig: ModuleConfig {
    static let modes: Set<String> = ["auto", "zh-Hans", "zh-Hant", "en", "ja", "ko"]

    var enabled: Bool
    var selectionTrigger: String
    var screenshotTrigger: String
    var mode: String
    var remember: Bool
    var showSource: Bool
    var autoCopy: Bool

    static let defaults = TranslateConfig(enabled: false, selectionTrigger: "doubleAlt", screenshotTrigger: "doubleCtrl", mode: "auto",
                                          remember: true, showSource: true, autoCopy: false)

    static func parse(_ value: Value) throws -> TranslateConfig {
        let invalid = Failure("翻译设置格式无效")
        guard value.isTable, let enabled = value["enabled"].bool else { throw invalid }
        func trigger(_ field: String, fallback: String) throws -> (String, TapTrigger) {
            let raw = value[field].isTruthy ? value[field] : .string(fallback)
            guard let name = raw.string, let trigger = TapTrigger.named(name) else { throw invalid }
            return (name, trigger)
        }
        let selection = try trigger("selectionTrigger", fallback: "doubleAlt")
        let screenshot = try trigger("screenshotTrigger", fallback: "doubleCtrl")
        if selection.1.overlaps(screenshot.1) { throw Failure("选词翻译和截图翻译不能使用同一个按键") }
        let rawMode = value["mode"].isTruthy ? value["mode"] : "auto"
        guard let mode = rawMode.string, modes.contains(mode) else { throw invalid }
        for field in ["remember", "showSource", "autoCopy"] where value[field] != .null && value[field].bool == nil { throw invalid }
        return TranslateConfig(enabled: enabled, selectionTrigger: selection.0, screenshotTrigger: screenshot.0, mode: mode,
                               remember: value["remember"] != false, showSource: value["showSource"] != false, autoCopy: value["autoCopy"] == true)
    }

    var value: Value {
        ["enabled": .bool(enabled), "selectionTrigger": .string(selectionTrigger), "screenshotTrigger": .string(screenshotTrigger),
         "mode": .string(mode), "remember": .bool(remember), "showSource": .bool(showSource), "autoCopy": .bool(autoCopy)]
    }
}

extension WindowsConfig: ModuleConfig {}
extension GeneralConfig: ModuleConfig {}
