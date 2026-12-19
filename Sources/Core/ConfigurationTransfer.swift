struct ConfigurationAdapter {
    var get: () -> Value
    var defaults: () -> Value
    var validate: (Value) throws -> Value
    var save: (Value) throws -> Void
    var release: (() throws -> Void)?
}

struct ConfigurationEnvironment {
    var systemAssigned: (Shortcut) -> Bool
    var accessibility: () -> Bool
    var hasHistory: () -> Bool
    var available: (_ candidate: [String: Value], _ selected: Set<String>) throws -> Void
    var captureStored: () -> Any
    var restoreStored: (Any) throws -> Void
    var afterApply: (_ selected: Set<String>, _ stored: Any) -> Void = { _, _ in }
}

struct ConfigurationPlan {
    let modules: [String: Value]
    let selected: Set<String>
}

final class ConfigurationTransfer {
    static let version = 1
    static let names = ["general", "windows", "input", "clipboard", "popupShortcut", "system", "browser", "launcher", "capture", "translate"]
    private static let schemas: [String: Set<String>] = [
        "general": ["keepAwake", "keepDisplayOn", "sleepShortcut", "showMenu", "appearance", "language", "tabOrder"],
        "windows": ["enabled", "shortcuts"],
        "input": ["enabled", "rules"],
        "clipboard": ["enabled", "limit", "minutes", "images", "persistent", "excluded"],
        "system": ["network", "cpu", "memory", "disk", "ipv4", "ipv6", "mac", "date", "lunar"],
        "browser": ["enabled", "defaultBrowser", "rules", "appRules"],
        "launcher": ["enabled", "rules"],
    ]
    private static let ruleSchemas: [String: Set<String>] = [
        "input": ["bundleID", "name", "sourceID"], "browser": ["domain", "browser", "subdomains"], "launcher": ["bundleID", "name", "shortcut"],
    ]

    private let adapters: [String: ConfigurationAdapter]
    private let environment: ConfigurationEnvironment
    private let t: (String) -> String

    init(adapters: [String: ConfigurationAdapter], environment: ConfigurationEnvironment, translate: @escaping (String) -> String) {
        self.adapters = adapters
        self.environment = environment
        t = translate
    }

    func export(defaults: Bool = false) -> Value {
        let modules = Dictionary(uniqueKeysWithValues: Self.names.map { ($0, defaults ? adapters[$0]!.defaults() : adapters[$0]!.get()) })
        return ["format": "Nivlet", "version": .number(Double(Self.version)), "modules": .object(modules)]
    }

    private static func hasOnly(_ value: Value, _ allowed: Set<String>) -> Bool {
        guard let fields = value.fields else { return false }
        return fields.keys.allSatisfy(allowed.contains)
    }

    private static func isList(_ value: Value) -> Bool {
        guard let items = value.list else { return false }
        return items.count <= 1000
    }

    private static func isShortcut(_ value: Value) -> Bool {
        value == false || hasOnly(value, ["key", "mods"]) && isList(value["mods"])
    }

    static func hasValidShape(_ name: String, _ value: Value) -> Bool {
        switch name {
        case "popupShortcut":
            return isShortcut(value)
        case "translate":
            return hasOnly(value, ["enabled", "selectionTrigger", "screenshotTrigger", "mode", "remember", "showSource", "autoCopy"])
        case "capture":
            return hasOnly(value, ["enabled", "shortcut", "pinShortcut", "saveDirectory", "format", "snapWindows", "loupe"])
                && isShortcut(value["shortcut"]) && (value["pinShortcut"] == .null || isShortcut(value["pinShortcut"]))
        default:
            break
        }
        guard let schema = schemas[name], hasOnly(value, schema) else { return false }
        if name == "general", value["language"] != .null, value["language"].string == nil { return false }
        if name == "windows" {
            guard hasOnly(value["shortcuts"], Set(WindowAction.allCases.map(\.rawValue))) else { return false }
            if value["shortcuts"].fields!.values.contains(where: { $0 == false || !isShortcut($0) }) { return false }
        }
        if value["rules"].isTruthy {
            guard isList(value["rules"]) else { return false }
            for rule in value["rules"].list! {
                guard let ruleSchema = ruleSchemas[name], hasOnly(rule, ruleSchema), rule["name"] == .null || rule["name"].string != nil else { return false }
                if name == "launcher", rule["shortcut"] != .null, !isShortcut(rule["shortcut"]) { return false }
            }
        }
        if name == "browser", value["appRules"] != .null {
            guard isList(value["appRules"]), value["appRules"].list!.allSatisfy({ hasOnly($0, ["bundleID", "name", "browser"]) }) else { return false }
        }
        if name == "clipboard", !isList(value["excluded"]) { return false }
        return true
    }

    func prepare(_ document: Value) throws -> ConfigurationPlan {
        guard Self.hasOnly(document, ["format", "version", "modules"]), document["format"] == "Nivlet",
              document["version"] == .number(Double(Self.version)), let modules = document["modules"].fields else {
            throw UserMessage(t("配置文件格式或版本不支持"))
        }
        var candidate = export()["modules"].fields!
        var selected = Set<String>()
        for name in modules.keys.sorted() {
            let value = modules[name]!
            guard let adapter = adapters[name], Self.hasValidShape(name, value) else { throw UserMessage(t("配置字段无效：") + name) }
            do { candidate[name] = try adapter.validate(value) } catch {
                throw UserMessage(name + ": " + ((error as? UserMessage)?.text ?? t("配置字段无效")))
            }
            selected.insert(name)
        }
        if selected.isEmpty { throw UserMessage(t("配置文件未包含任何模块")) }
        try checkShortcuts(candidate)
        if !selected.isDisjoint(with: ["windows", "launcher", "popupShortcut"]), candidate["windows"]!["enabled"] == true, !environment.accessibility() {
            throw UserMessage(t("请先在系统设置开启 Nivlet 的辅助功能权限"))
        }
        try environment.available(candidate, selected)
        if selected.contains("clipboard"), candidate["clipboard"] != adapters["clipboard"]!.get(), environment.hasHistory() {
            let old = adapters["clipboard"]!.get(), new = candidate["clipboard"]!
            let newMinutes = new["minutes"].number ?? 0, oldMinutes = old["minutes"].number ?? 0
            if (old["persistent"] == true && new["persistent"] != true) || (newMinutes > 0 && (oldMinutes == 0 || newMinutes < oldMinutes))
                || (new["limit"].number ?? 0) < (old["limit"].number ?? 0) || (old["images"] == true && new["images"] != true) {
                throw UserMessage(t("导入会清理剪贴板历史，请先在剪贴板设置中单独处理"))
            }
        }
        return ConfigurationPlan(modules: candidate, selected: selected)
    }

    private func checkShortcuts(_ candidate: [String: Value]) throws {
        var checks: [(Value, Bool)] = []
        if candidate["general"]!["sleepShortcut"] == true { checks.append((Shortcut.sleep.value, true)) }
        let windows = candidate["windows"]!
        for action in WindowAction.allCases where windows["shortcuts"][action.rawValue] != .null {
            checks.append((windows["shortcuts"][action.rawValue], windows["enabled"] == true))
        }
        let launcher = candidate["launcher"]!
        for rule in launcher["rules"].elements where rule["shortcut"].isTruthy { checks.append((rule["shortcut"], launcher["enabled"] == true)) }
        if candidate["popupShortcut"]!.isTruthy { checks.append((candidate["popupShortcut"]!, true)) }
        let capture = candidate["capture"]!
        if capture["shortcut"].isTruthy { checks.append((capture["shortcut"], capture["enabled"] == true)) }
        var signatures = Set<String>()
        for (item, active) in checks {
            let shortcut = Shortcut(key: item["key"].string ?? "", mods: item["mods"].elements.compactMap { $0.string.flatMap(Modifier.init(rawValue:)) })
            guard signatures.insert(shortcut.signature).inserted else { throw UserMessage(t("配置中存在跨模块快捷键冲突：") + shortcut.signature) }
            if active && environment.systemAssigned(shortcut) { throw UserMessage(t("快捷键被系统占用：") + shortcut.signature) }
        }
    }

    func apply(_ document: Value) -> (ok: Bool, message: String, selected: Set<String>) {
        let plan: ConfigurationPlan
        do { plan = try prepare(document) } catch { return (false, (error as? UserMessage)?.text ?? t("配置字段无效"), []) }
        let before = export()["modules"].fields!
        let stored = environment.captureStored()
        do {
            try write(plan.modules, selected: plan.selected, stored: stored)
            return (true, t("配置已导入"), plan.selected)
        } catch {
            let reason = (error as? UserMessage)?.text ?? ""
            var recoveryFailure: Error?
            do { try write(before, selected: plan.selected, stored: stored) } catch { recoveryFailure = error }
            do { try environment.restoreStored(stored) } catch { recoveryFailure = recoveryFailure ?? error }
            if let recoveryFailure {
                return (false, t("导入失败，部分状态无法恢复，请检查设置：") + ((recoveryFailure as? UserMessage)?.text ?? ""), [])
            }
            return (false, t("导入失败，已恢复原配置：") + reason, [])
        }
    }

    private func releaseShortcuts() throws {
        var general = adapters["general"]!.get()
        if general["sleepShortcut"] == true {
            if case .object(var fields) = general { fields["sleepShortcut"] = false; general = .object(fields) }
            try adapters["general"]!.save(general)
        }
        for name in ["launcher", "windows", "popupShortcut", "capture"] {
            let adapter = adapters[name]!
            if let release = adapter.release { try release() } else { try adapter.save(adapter.defaults()) }
        }
    }

    private func write(_ config: [String: Value], selected: Set<String>, stored: Any) throws {
        let shortcuts = !selected.isDisjoint(with: ["windows", "launcher", "popupShortcut", "capture"])
        if shortcuts { try releaseShortcuts() }
        let shortcutModules: Set<String> = ["windows", "popupShortcut", "launcher", "capture", "general"]
        for name in ["windows", "popupShortcut", "launcher", "capture", "translate", "input", "browser", "system", "general", "clipboard"] {
            guard selected.contains(name) || shortcuts && shortcutModules.contains(name) else { continue }
            if name == "clipboard" && config[name] == adapters[name]!.get() { continue }
            try adapters[name]!.save(config[name]!)
        }
        environment.afterApply(selected, stored)
    }
}
