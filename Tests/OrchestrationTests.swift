import Foundation

func saveBatchTests() {
    let order = ["generalSection", "windowSection", "inputSection", "clipSection", "systemSection", "browserSection", "launcherSection"]
    struct Options {
        var invalid: String?, validateThrows: String?, preflightFails: String?, preflightThrows = false, getThrows: String?
        var saveFails: String?, restoreFails: String?, group: [String] = [], beginThrows = false, restoreGroupThrows = false, endThrows = false
    }
    final class Fixture {
        var state: [String: Value] = [:]
        var saved: [String] = []
        var events: [String] = []
        var adapters: [String: SavePageAdapter] = [:]
        var batch: SaveBatch!
    }
    func setup(_ options: Options = Options()) -> Fixture {
        let fixture = Fixture()
        for page in order {
            fixture.state[page] = ["value": .string("old:\(page)")]
            fixture.adapters[page] = SavePageAdapter(
                get: {
                    if options.getThrows == page { throw CocoaError(.featureUnsupported) }
                    return fixture.state[page]!
                },
                validate: { value in
                    fixture.events.append("validate")
                    if options.validateThrows == page { throw CocoaError(.featureUnsupported) }
                    guard value["value"].string != nil else { throw UserMessage("Invalid page value") }
                    if options.invalid == page { throw UserMessage("Invalid draft") }
                    return value
                },
                save: { value in
                    let restoring = value["value"] == .string("old:\(page)")
                    fixture.events.append("save")
                    fixture.saved.append(page)
                    if options.restoreFails == page && restoring { throw UserMessage("Injected restore failure") }
                    if options.saveFails == page && !restoring { throw UserMessage("Injected save failure") }
                    fixture.state[page] = value
                })
        }
        var hooks = SaveBatchHooks()
        hooks.validate = { _ in
            fixture.events.append("preflight")
            if options.preflightThrows { throw CocoaError(.featureUnsupported) }
            if let page = options.preflightFails { throw UserMessage("Final candidate conflict", page: page) }
        }
        hooks.groupPages = { plan in options.group.filter(plan.selected.contains) }
        hooks.beginGroup = { _, _ in fixture.events.append("begin"); if options.beginThrows { throw CocoaError(.featureUnsupported) } }
        hooks.restoreGroup = { _, _ in fixture.events.append("restore"); if options.restoreGroupThrows { throw CocoaError(.featureUnsupported) } }
        hooks.endGroup = { fixture.events.append("end"); if options.endThrows { throw CocoaError(.featureUnsupported) } }
        fixture.batch = SaveBatch(adapters: fixture.adapters, hooks: hooks, translate: { $0 })
        return fixture
    }
    func drafts(_ pages: String...) -> Value { .object(Dictionary(uniqueKeysWithValues: pages.map { ($0, ["value": .string("new:\($0)")]) })) }
    func statuses(_ result: Value) -> [String: Value] {
        Dictionary(uniqueKeysWithValues: result["results"].elements.map { ($0["page"].string!, $0) })
    }
    func count(_ fixture: Fixture, _ event: String) -> Int { fixture.events.filter { $0 == event }.count }

    suite("Save batch: selected-only writes after preflight, in page order") {
        let x = setup()
        let result = x.batch.apply(drafts("browserSection", "inputSection", "generalSection"))
        expect(result["ok"] == true && x.saved == ["generalSection", "inputSection", "browserSection"])
        let pages = statuses(result)
        expect(pages.count == 3 && pages.values.allSatisfy { $0["status"] == "saved" })
        expect(x.state["windowSection"]!["value"] == "old:windowSection")
        expect(x.events.firstIndex(of: "preflight")! < x.events.firstIndex(of: "save")! && x.events.lastIndex(of: "validate")! < x.events.firstIndex(of: "save")!)
        let plan = try x.batch.prepare(drafts("browserSection"))
        expect(plan.selected == ["browserSection"] && plan.order == ["browserSection"])
    }
    suite("Save batch: invalid requests and preflight failures write nothing") {
        for bad: Value in [false, "bad", 17, [:], ["unknownPage": ["value": "x"]], ["browserSection": false]] {
            let x = setup()
            expect(x.batch.apply(bad)["ok"] == false && x.saved.isEmpty, "\(bad)")
        }
        let failures = [Options(invalid: "browserSection"), Options(validateThrows: "browserSection"), Options(preflightFails: "browserSection"),
                        Options(preflightThrows: true), Options(getThrows: "browserSection")]
        for options in failures {
            let x = setup(options)
            let result = x.batch.apply(drafts("generalSection", "browserSection"))
            expect(result["ok"] == false && x.saved.isEmpty && !(result["message"].string ?? "").isEmpty)
        }
    }
    suite("Save batch: ordered partial failure restores only the failed page") {
        let x = setup(Options(saveFails: "inputSection"))
        let result = x.batch.apply(drafts("generalSection", "inputSection", "browserSection"))
        let pages = statuses(result)
        expect(result["ok"] == false && result["failedPage"] == "inputSection")
        expect(pages["generalSection"]!["status"] == "saved" && pages["inputSection"]!["status"] == "failed" && pages["browserSection"]!["status"] == "pending")
        expect(x.saved == ["generalSection", "inputSection", "inputSection"] && result["recoveryAttempted"] == true && result["recoveryIncomplete"] == false)
        expect(pages["inputSection"]!["current"] == x.state["inputSection"]! && x.state["browserSection"]!["value"] == "old:browserSection")
        let incomplete = setup(Options(saveFails: "inputSection", restoreFails: "inputSection")).batch.apply(drafts("inputSection"))
        expect(incomplete["recoveryIncomplete"] == true && incomplete["results"].elements[0]["current"]["value"] == "old:inputSection")
    }
    suite("Save batch: shortcut groups roll back together") {
        var x = setup(Options(saveFails: "windowSection", group: ["windowSection", "launcherSection"]))
        var result = x.batch.apply(drafts("windowSection", "launcherSection", "browserSection"))
        var pages = statuses(result)
        expect(result["failedPage"] == "windowSection" && pages["browserSection"]!["status"] == "pending")
        expect(x.state["windowSection"]!["value"] == "old:windowSection" && x.state["launcherSection"]!["value"] == "old:launcherSection")
        expect(count(x, "restore") == 1 && count(x, "end") == 1 && x.saved == ["windowSection", "windowSection", "launcherSection"])

        x = setup(Options(saveFails: "windowSection", group: ["windowSection", "clipSection"]))
        var restoreAttempt: Bool?
        var hooks = SaveBatchHooks(); hooks.groupPages = { _ in ["windowSection", "clipSection"] }
        var adapters = x.adapters
        adapters["clipSection"]!.restore = { value, attempted in restoreAttempt = attempted; expect(value["value"] == "old:clipSection") }
        result = SaveBatch(adapters: adapters, hooks: hooks, translate: { $0 }).apply(drafts("windowSection", "clipSection"))
        pages = statuses(result)
        expect(restoreAttempt == false && pages["windowSection"]!["attempted"] == true && pages["clipSection"]!["attempted"] == .null)

        x = setup(Options(saveFails: "browserSection", group: ["windowSection", "launcherSection"]))
        result = x.batch.apply(drafts("windowSection", "launcherSection", "browserSection"))
        pages = statuses(result)
        expect(pages["windowSection"]!["status"] == "saved" && pages["browserSection"]!["status"] == "failed" && count(x, "restore") == 0)

        x = setup(Options(saveFails: "launcherSection", restoreFails: "windowSection", group: ["windowSection", "launcherSection"]))
        result = x.batch.apply(drafts("windowSection", "launcherSection", "browserSection"))
        expect(result["recoveryIncomplete"] == true && count(x, "end") == 1 && x.state["browserSection"]!["value"] == "old:browserSection")

        x = setup(Options(group: ["windowSection", "launcherSection"], beginThrows: true))
        result = x.batch.apply(drafts("windowSection", "launcherSection", "browserSection"))
        expect(result["recoveryAttempted"] == true && count(x, "restore") == 1 && count(x, "end") == 1 && x.state["windowSection"]!["value"] == "old:windowSection")

        x = setup(Options(saveFails: "launcherSection", group: ["windowSection", "launcherSection"], restoreGroupThrows: true))
        expect(x.batch.apply(drafts("windowSection", "launcherSection"))["recoveryIncomplete"] == true && count(x, "end") == 1)

        x = setup(Options(group: ["windowSection", "launcherSection"], endThrows: true))
        result = x.batch.apply(drafts("windowSection", "launcherSection", "browserSection"))
        pages = statuses(result)
        expect(result["recoveryIncomplete"] == true && pages["windowSection"]!["status"] != "pending" && pages["browserSection"]!["status"] == "pending")
    }
    suite("Save batch: shortcuts can be exchanged between pages") {
        var occupied = ["A": "windowSection", "B": "launcherSection"]
        var keyState: [String: Value] = ["windowSection": ["value": "A"], "launcherSection": ["value": "B"]]
        var writes: [String] = []
        var adapters: [String: SavePageAdapter] = [:]
        for page in order {
            keyState[page] = keyState[page] ?? ["value": .string("none:\(page)")]
            adapters[page] = SavePageAdapter(get: { keyState[page]! }, validate: { $0 }, save: { value in
                writes.append(page)
                let key = value["value"].string!
                if let owner = occupied[key], owner != page { throw UserMessage("Key is still occupied") }
                occupied[key] = page
                keyState[page] = value
            })
        }
        var hooks = SaveBatchHooks()
        hooks.validate = { plan in if plan.pages["windowSection"] == plan.pages["launcherSection"] { throw UserMessage("Duplicate final key", page: "windowSection") } }
        hooks.groupPages = { plan in ["windowSection", "launcherSection"].filter(plan.selected.contains) }
        hooks.beginGroup = { _, group in for page in group { occupied[keyState[page]!["value"].string!] = nil } }
        let batch = SaveBatch(adapters: adapters, hooks: hooks, translate: { $0 })
        expect(batch.apply(["windowSection": ["value": "B"], "launcherSection": ["value": "A"]])["ok"] == true)
        expect(occupied["A"] == "launcherSection" && occupied["B"] == "windowSection" && writes == ["windowSection", "launcherSection"])
        writes = []
        expect(batch.apply(["windowSection": ["value": "A"]])["ok"] == false && writes.isEmpty)
    }
}

func configurationTests(example: URL) {
    let defaults: [String: Value] = [
        "general": GeneralConfig.defaults.value, "windows": WindowsConfig.defaults.value, "input": InputConfig.defaults.value,
        "clipboard": ClipboardConfig.defaults.value, "popupShortcut": false, "system": SystemConfig.defaults.value,
        "browser": BrowserConfig.defaults.value, "launcher": LauncherConfig.defaults.value, "capture": CaptureConfig.defaults.value,
        "translate": TranslateConfig.defaults.value,
    ]
    let validators: [String: (Value) throws -> Value] = [
        "general": { try GeneralConfig.parse($0).value }, "windows": { try WindowsConfig.parse($0).value }, "input": { try InputConfig.parse($0).value },
        "clipboard": { try ClipboardConfig.parse($0).value }, "system": { try SystemConfig.parse($0).value }, "browser": { try BrowserConfig.parse($0).value },
        "launcher": { try LauncherConfig.parse($0).value }, "capture": { try CaptureConfig.parse($0).value }, "translate": { try TranslateConfig.parse($0).value },
        "popupShortcut": { $0 == false ? false : (try Shortcut.normalize($0))?.value ?? false },
    ]
    var state = defaults, stored: [String: Value] = [:]
    var fail: String?, history = false, available = true, accessibility = true, systemKey: String?, saves = 0
    var adapters: [String: ConfigurationAdapter] = [:]
    for name in ConfigurationTransfer.names {
        adapters[name] = ConfigurationAdapter(get: { state[name]! }, defaults: { defaults[name]! }, validate: validators[name]!, save: { value in
            saves += 1
            state[name] = value
            stored[name] = value
            if fail == name { fail = nil; throw UserMessage("Injected save failure") }
        })
    }
    let manager = ConfigurationTransfer(adapters: adapters, environment: ConfigurationEnvironment(
        systemAssigned: { $0.key == systemKey }, accessibility: { accessibility }, hasHistory: { history },
        available: { _, _ in if !available { throw UserMessage("Unavailable target") } },
        captureStored: { stored }, restoreStored: { stored = $0 as! [String: Value] }), translate: { $0 })
    func document(_ modules: [String: Value]) -> Value { ["format": "Nivlet", "version": 1, "modules": .object(modules)] }
    func prepares(_ modules: [String: Value]) -> Bool { (try? manager.prepare(document(modules))) != nil }
    let key: Value = ["key": "left", "mods": ["ctrl"]]

    suite("Configuration export, strict schema and cross-module checks") {
        let exported = manager.export()
        expect(exported["modules"]["popupShortcut"] == false && exported["modules"]["clipboard"]["minutes"] == 30)
        expect((try? manager.prepare(manager.export(defaults: true))) != nil)
        for bad: Value in [["format": "Other", "version": 1, "modules": [:]], ["format": "Nivlet", "version": 2, "modules": [:]], document([:]), document(["unknown": [:]]),
                           document(["general": ["showMenu": true, "appearance": "system", "language": false]]),
                           document(["launcher": ["enabled": false, "rules": [["bundleID": "com.example.app", "name": false]]]]),
                           document(["windows": ["enabled": false, "shortcuts": ["other": [:]]]]), document(["input": ["enabled": false, "rules": ["bad": [:]]]]),
                           document(["launcher": ["enabled": false, "rules": [["bundleID": "com.example.app", "shortcut": ["key": "A", "mods": ["bad": "cmd"]]]]]])] {
            expect((try? manager.prepare(bad)) == nil, "\(bad)")
        }
        expect(!prepares(["clipboard": ["enabled": true, "limit": 1, "minutes": 30, "excluded": []]]))
        state["windows"] = ["enabled": false, "shortcuts": ["left": key]]
        expect(!prepares(["popupShortcut": key]) && !prepares(["launcher": ["enabled": false, "rules": [["bundleID": "com.example.app", "shortcut": key]]]]))
        state["windows"] = defaults["windows"]
        systemKey = "left"; expect(!prepares(["popupShortcut": key])); systemKey = nil
        available = false; expect(!prepares(["general": defaults["general"]!])); available = true
        accessibility = false; expect(!prepares(["windows": ["enabled": true, "shortcuts": ["left": key]]])); accessibility = true
        expect(prepares(["windows": ["enabled": false, "shortcuts": ["grid9": ["key": "up", "mods": ["ctrl"]]]]]))
        state["launcher"] = ["enabled": false, "rules": [["bundleID": "com.example.app", "shortcut": ["key": "up", "mods": ["ctrl"]]]]]
        expect(!prepares(["windows": ["enabled": false, "shortcuts": ["grid9": ["key": "up", "mods": ["ctrl"]]]]]))
        expect(!prepares(["windows": ["enabled": false, "shortcuts": ["grid10": ["key": "up", "mods": ["ctrl"]]]]]))
        state = defaults
        state["popupShortcut"] = ["key": "K", "mods": ["ctrl"]]
        expect(manager.export()["modules"]["popupShortcut"]["key"] == "K" && manager.export(defaults: true)["modules"]["popupShortcut"] == false)
        state = defaults
    }
    suite("Configuration example matches the default export") {
        let document = try Value(json: Data(contentsOf: example))
        expect(document["modules"]["popupShortcut"] == Shortcut.defaultPopup.value)
        expect((try? manager.prepare(document)) != nil)
    }
    suite("Configuration apply, rollback and round trip") {
        stored = [:]
        saves = 0
        var result = manager.apply(document(["general": ["showMenu": false, "appearance": "dark", "language": "en"]]))
        expect(result.ok && result.selected == ["general"] && state["general"]!["appearance"] == "dark" && saves == 1)
        fail = "browser"
        result = manager.apply(document(["general": defaults["general"]!, "browser": defaults["browser"]!, "windows": ["enabled": false, "shortcuts": ["left": key]], "popupShortcut": false]))
        expect(!result.ok && state["general"]!["appearance"] == "dark" && state["windows"]!["shortcuts"] == [:])
        expect(stored["windows"] == nil && stored["browser"] == nil && stored["general"]!["appearance"] == "dark")
        expect(manager.apply(document(["windows": ["enabled": false, "shortcuts": ["left": key]], "popupShortcut": false, "launcher": ["enabled": false, "rules": []]])).ok)
        expect(manager.apply(manager.export()).ok && state["windows"]!["shortcuts"]["left"]["key"] == "left")
    }
    suite("Configuration import protects clipboard history and accepts the retired MAC switch") {
        state = defaults
        var clipboard = state["clipboard"]!.fields!
        clipboard["enabled"] = true
        state["clipboard"] = .object(clipboard)
        history = true
        func retention(_ minutes: Double) -> [String: Value] { var config = state["clipboard"]!.fields!; config["minutes"] = .number(minutes); return ["clipboard": .object(config)] }
        expect(prepares(retention(0)) && prepares(retention(1440)))
        clipboard["minutes"] = 0
        state["clipboard"] = .object(clipboard)
        expect(!prepares(retention(1440)) && prepares(retention(0)))
        history = false
        expect(manager.apply(document(retention(1440))).ok && manager.export()["modules"]["clipboard"]["minutes"] == 1440)
        for legacy in [true, false] {
            var old = SystemConfig.defaults.value.fields!
            old["mac"] = .bool(legacy); old["ipv4"] = false; old["network"] = false
            let plan = try manager.prepare(document(["system": .object(old)]))
            expect(plan.modules["system"]!["mac"] == .null && plan.modules["system"]!["ipv4"] == false && plan.modules["system"]!["ipv6"] == true)
        }
    }
}

func shortcutBookTests() {
    let left = Shortcut(key: "left", mods: [.ctrl])
    var pages = ShortcutPages(general: .defaults, windows: WindowsConfig(enabled: false, shortcuts: [.left: left]), launcher: .defaults,
                              popup: .defaultPopup, capture: .defaults)
    let book = ShortcutBook { pages }

    suite("Shortcut book: live conflicts follow each module's rules") {
        expect(book.conflict(left, for: .windows) == nil)
        expect(book.conflict(left, for: .popup) == .windows)
        expect(book.conflictMessage([left], for: .popup) == "剪贴板快捷键与窗口管理配置重复")
        expect(book.conflict(.sleep, for: .windows) == nil)
        pages.general.sleepShortcut = true
        expect(book.conflictMessage([.sleep], for: .windows) == "Command + L 与已有快捷键冲突")
        expect(book.conflict(.defaultPopup, for: .windows) == .popup)
        expect(book.conflictMessage([.defaultPopup], for: .windows) == "窗口快捷键与剪贴板菜单配置重复")
        let f1 = Shortcut(key: "F1", mods: [])
        expect(book.conflict(f1, for: .launcher) == nil)
        pages.capture.enabled = true
        expect(book.conflictMessage([f1], for: .launcher) == "应用快捷键与窗口管理或剪贴板菜单重复")
        expect(book.conflict(nil, for: .launcher) == nil)
    }
    suite("Shortcut book: batch candidates replace live state and count disabled capture") {
        var candidate = pages
        candidate.capture.enabled = false
        candidate.windows.shortcuts = [:]
        book.candidates = candidate
        expect(book.conflict(left, for: .popup) == nil)
        expect(book.conflict(Shortcut(key: "F1", mods: []), for: .windows) == .capture)
        expect(book.conflictMessage([Shortcut(key: "F1", mods: [])], for: .windows) == "快捷键与应用启动配置重复")
        book.candidates = nil
        expect(book.conflict(left, for: .popup) == .windows)
    }
}
