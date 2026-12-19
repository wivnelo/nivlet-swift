import AppKit

final class Nivlet {
    let resources = Bundle.main.resourceURL!
    let store = Store(defaults: .standard)
    let updater = Updater(defaults: .standard)
    private(set) var general: GeneralConfig
    private(set) var popupShortcut: Shortcut?
    private(set) var popupShortcutError: String?
    private var popupHotkey: Hotkey?
    lazy var shortcuts = ShortcutBook { [unowned self] in livePages }
    lazy var windows = WindowManager(store: store, shortcuts: shortcuts)
    lazy var launcher = Launcher(store: store, shortcuts: shortcuts)
    lazy var input = InputSwitcher(store: store)
    lazy var clipboard = Clipboard(store: store, directory: Self.supportDirectory.appendingPathComponent("clipboard-history", isDirectory: true))
    lazy var browser = BrowserRouter(store: store)
    lazy var system = SystemMonitor(store: store)
    lazy var capture = CaptureService(store: store, shortcuts: shortcuts)
    lazy var translate = TranslateService(store: store, capture: capture, clipboard: clipboard)
    let sleep = SleepShortcut()
    let keepAwake = KeepAwake()
    private var mainItem: NSStatusItem?
    var openSettings: (String?, String?) -> Void = { _, _ in }
    var requestLeave: (String) -> Void = { _ in }
    lazy var configuration = ConfigurationTransfer(adapters: configurationAdapters, environment: configurationEnvironment, translate: i18n.t)
    lazy var saveBatch = SaveBatch(adapters: pageAdapters, hooks: batchHooks, translate: i18n.t)

    static var supportDirectory: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent(Bundle.main.bundleIdentifier!, isDirectory: true)
    }

    init() {
        general = (try? GeneralConfig.parse(store.get(.general))) ?? .defaults
    }

    private var livePages: ShortcutPages {
        var liveGeneral = general
        liveGeneral.sleepShortcut = sleep.enabled
        return ShortcutPages(general: liveGeneral, windows: windows.config, launcher: launcher.config, popup: popupShortcut, capture: capture.config)
    }

    func start() {
        i18n.mode = general.language
        applyAppearance(general.appearance)
        installMainMenu()
        clipboard.openSettings = { [unowned self] mode in openSettings(SettingsSection.clipSection.rawValue, mode == "settings" ? "clipEnabled" : "clipSearch") }
        clipboard.startMenu(icon: NSImage(contentsOf: resources.appendingPathComponent("assets/document.on.clipboard.png")))
        clipboard.start()
        input.start()
        browser.start()
        windows.start()
        startPopup()
        launcher.start()
        system.openSettings = { [unowned self] in openSettings(SettingsSection.systemSection.rawValue, nil) }
        system.start()
        capture.onCopied = { [unowned self] in clipboard.poll() }
        capture.appearance = { [unowned self] in general.appearance.rawValue }
        capture.start()
        translate.start()
        if general.sleepShortcut {
            do { _ = try saveGeneral(general.value) } catch { Alert.show(i18n.message(error)) }
        }
        do { try keepAwake.configure(awake: general.keepAwake, display: general.keepDisplayOn) } catch {
            reconcilePower()
            Alert.show(i18n.message(error))
        }
    }

    func shutdown() {
        keepAwake.stop()
        capture.stop()
        translate.stop()
        clipboard.stop()
    }

    func applyAppearance(_ appearance: Appearance) {
        switch appearance {
        case .system: NSApp.appearance = nil
        case .light: NSApp.appearance = NSAppearance(named: .aqua)
        case .dark: NSApp.appearance = NSAppearance(named: .darkAqua)
        }
    }

    private func installMainMenu() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.autosaveName = "NivletMain"
        let icon = NSImage(contentsOf: resources.appendingPathComponent("assets/nivlet-menu.png"))
        icon?.size = NSSize(width: 18, height: 18)
        icon?.isTemplate = true
        item.button?.image = icon
        item.isVisible = general.showMenu
        mainItem = item
        updateMainMenu()
    }

    private func updateMainMenu() {
        mainItem?.button?.toolTip = i18n.t("Nivlet 设置")
        let menu = NSMenu()
        menu.addItem(ClosureMenuItem(title: i18n.t("设置…")) { [unowned self] in openSettings(nil, nil) })
        menu.addItem(ClosureMenuItem(title: i18n.t("退出 Nivlet")) { [unowned self] in requestLeave("quit") })
        mainItem?.menu = menu
    }

    private func reconcilePower() {
        general.keepAwake = keepAwake.isAwake
        general.keepDisplayOn = keepAwake.keepsDisplayOn
    }

    private func parseGeneral(_ value: Value) throws -> GeneralConfig {
        do { return try GeneralConfig.parse(value) } catch { throw UserMessage(i18n.message(error)) }
    }

    func saveGeneral(_ value: Value) throws -> String {
        let config = try parseGeneral(value)
        if config.sleepShortcut, shortcuts.conflict(.sleep, for: .general) != nil { throw i18n.failure("Command + L 与已有快捷键冲突") }
        try sleep.configure(config.sleepShortcut)
        let previous = general
        do { try keepAwake.configure(awake: config.keepAwake, display: config.keepDisplayOn) } catch {
            let restored = (try? sleep.configure(previous.sleepShortcut)) != nil
            reconcilePower()
            throw UserMessage(i18n.message(error) + (restored ? "" : i18n.t("；旧快捷键也无法恢复，请重新配置")))
        }
        applyAppearance(config.appearance)
        mainItem?.isVisible = config.showMenu
        general = config
        i18n.mode = config.language
        updateMainMenu()
        clipboard.refreshTooltip()
        system.refreshTooltip()
        capture.refreshConfig()
        store.set(.general, config.value)
        return i18n.t("通用设置已保存")
    }

    func setShowMenu(_ enabled: Value) throws -> String {
        guard let enabled = enabled.bool else { throw i18n.failure("通用设置格式无效") }
        var value = general.value
        if case .object(var fields) = value {
            fields["showMenu"] = .bool(enabled)
            value = .object(fields)
        }
        return try saveGeneral(value)
    }

    func saveTabOrder(_ order: Value) throws -> String {
        var value = general.value
        if case .object(var fields) = value {
            fields["tabOrder"] = order == .null ? false : order
            value = .object(fields)
        }
        let config = try parseGeneral(value)
        general = config
        store.set(.general, config.value)
        return ""
    }

    func saveGeneralPage(_ value: Value, autoLaunch: Value) throws -> String {
        let config = try parseGeneral(value)
        guard let autoLaunch = autoLaunch.bool else { throw i18n.failure("通用设置格式无效") }
        let oldLogin = LoginItem.isEnabled
        guard oldLogin == autoLaunch || LoginItem.set(autoLaunch) else { throw i18n.failure("无法修改启动设置，请在系统设置中检查登录项") }
        do { return try saveGeneral(config.value) } catch {
            var message = i18n.message(error)
            if LoginItem.isEnabled != oldLogin && !LoginItem.set(oldLogin) { message += i18n.t("；登录项恢复失败，请检查系统设置") }
            throw UserMessage(message)
        }
    }

    private func installPopup(_ shortcut: Shortcut?) -> String? {
        popupHotkey?.unregister()
        popupHotkey = nil
        guard let shortcut else { return nil }
        guard HotkeyCenter.shared.isBindable(shortcut) else { return i18n.t("剪贴板快捷键被系统占用或无法注册") }
        popupHotkey = HotkeyCenter.shared.register(shortcut) { [unowned self] in clipboard.showPopup() }
        return popupHotkey == nil ? i18n.t("剪贴板快捷键注册失败") : nil
    }

    private func normalizePopup(_ value: Value) throws -> Shortcut? {
        do { return try Shortcut.normalize(value) } catch { throw UserMessage(i18n.message(error)) }
    }

    func savePopup(_ value: Value) throws -> String {
        let shortcut = try normalizePopup(value)
        if let message = shortcuts.conflictMessage(shortcut.map { [$0] } ?? [], for: .popup) { throw i18n.failure(message) }
        if !(shortcut == popupShortcut && popupHotkey != nil), let message = installPopup(shortcut) {
            let restored = installPopup(popupShortcut) == nil
            throw UserMessage(restored ? message : message + i18n.t("；旧快捷键也无法恢复，请重新配置"))
        }
        popupShortcut = shortcut
        store.set(.popupShortcut, shortcut?.value ?? false)
        popupShortcutError = nil
        return i18n.t(shortcut == nil ? "剪贴板菜单快捷键已解除" : "剪贴板菜单快捷键已保存")
    }

    private func startPopup() {
        let stored = store.get(.popupShortcut)
        let usingDefault = stored == .null
        var loadFailed = false
        do { popupShortcut = try Shortcut.normalize(usingDefault ? Shortcut.defaultPopup.value : stored) } catch {
            popupShortcut = nil
            loadFailed = true
            popupShortcutError = "快捷键格式无效"
        }
        let launcherConflict = usingDefault && popupShortcut != nil
            && ((try? LauncherConfig.parse(store.get(.launcher)))?.rules.contains { $0.shortcut == popupShortcut } ?? false)
        if launcherConflict {
            popupShortcutError = "快捷键与应用启动配置重复"
            popupShortcut = nil
            Alert.show(i18n.t(popupShortcutError!))
        } else if let popup = popupShortcut, windows.config.shortcuts.values.contains(popup) {
            if usingDefault {
                popupShortcutError = "剪贴板菜单快捷键与窗口配置冲突，未启用菜单绑定"
                popupShortcut = nil
            }
            Alert.show(i18n.t("剪贴板菜单快捷键与窗口配置冲突，未启用菜单绑定"))
        } else if let message = installPopup(popupShortcut) {
            if usingDefault {
                popupShortcutError = "剪贴板快捷键被系统占用或无法注册"
                popupShortcut = nil
            }
            Alert.show(message)
        } else if loadFailed {
            Alert.show(i18n.t(popupShortcutError!))
        }
    }

    private var popupState: Value {
        ["shortcut": popupShortcut?.value ?? false, "stored": store.get(.popupShortcut), "error": popupShortcutError.map(Value.string) ?? .null]
    }

    private func restorePopupMetadata(_ saved: Value) {
        store.set(.popupShortcut, saved["stored"])
        popupShortcutError = saved["error"].string
    }

    private func restorePopupState(_ saved: Value) throws {
        defer { restorePopupMetadata(saved) }
        _ = try savePopup(saved["shortcut"])
    }

    func saveClipboardPage(_ value: Value, popupShortcut shortcut: Value, popupShortcutChanged changed: Value) throws -> String {
        let config = try clipboard.validate(value)
        if changed != .null && changed.bool == nil { throw i18n.failure("设置格式无效") }
        let before = popupState
        var popupApplied = false
        do {
            if changed == false {
                if let popupShortcut, popupHotkey == nil, let message = installPopup(popupShortcut) { throw UserMessage(message) }
            } else {
                _ = try savePopup(shortcut)
            }
            popupApplied = true
            return try clipboard.save(config.value)
        } catch {
            var message = i18n.message(error)
            if popupApplied {
                do { try restorePopupState(before) } catch { message += "; " + i18n.message(error) }
            }
            throw UserMessage(message)
        }
    }

    func saveAll(_ pages: Value) -> Value {
        defer { shortcuts.candidates = nil }
        return saveBatch.apply(pages)
    }

    private func pages(from values: [String: Value]) -> ShortcutPages {
        let clip = values[ShortcutOwner.popup.rawValue]!
        return ShortcutPages(general: try! GeneralConfig.parse(values[ShortcutOwner.general.rawValue]!["config"]),
                             windows: try! WindowsConfig.parse(values[ShortcutOwner.windows.rawValue]!["config"]),
                             launcher: try! LauncherConfig.parse(values[ShortcutOwner.launcher.rawValue]!["config"]),
                             popup: try! Shortcut.normalize(clip["popupShortcut"]),
                             capture: try! CaptureConfig.parse(values[ShortcutOwner.capture.rawValue]!["config"]))
    }

    private func releaseBindings(_ group: [String]) {
        for page in group {
            switch ShortcutOwner(rawValue: page) {
            case .general: try? sleep.configure(false)
            case .windows: windows.releaseBindings()
            case .popup: _ = installPopup(nil)
            case .launcher: launcher.releaseBindings()
            case .capture: capture.releaseBindings()
            case nil: break
            }
        }
    }

    private func configPage(get: @escaping () -> Value, validate: @escaping (Value) throws -> Value, save: @escaping (Value) throws -> String) -> SavePageAdapter {
        SavePageAdapter(get: { ["config": get()] }, validate: { value in
            guard value.isTable else { throw i18n.failure("设置格式无效") }
            return ["config": try validate(value["config"])]
        }, save: { _ = try save($0["config"]) })
    }

    private var pageAdapters: [String: SavePageAdapter] {
        var adapters: [String: SavePageAdapter] = [:]
        adapters["generalSection"] = SavePageAdapter(
            get: { [unowned self] in ["config": general.value, "autoLaunch": .bool(LoginItem.isEnabled)] },
            validate: { [unowned self] value in
                guard value.isTable, let autoLaunch = value["autoLaunch"].bool else { throw i18n.failure("通用设置格式无效") }
                return ["config": try parseGeneral(value["config"]).value, "autoLaunch": .bool(autoLaunch)]
            },
            save: { [unowned self] in _ = try saveGeneralPage($0["config"], autoLaunch: $0["autoLaunch"]) })
        adapters["windowSection"] = configPage(get: { [unowned self] in windows.config.value },
                                               validate: { value in try i18n.translated { try WindowsConfig.parse(value).value } },
                                               save: { [unowned self] in try windows.save($0) })
        adapters["clipSection"] = SavePageAdapter(
            get: { [unowned self] in ["config": clipboard.config.value, "popupShortcut": popupShortcut?.value ?? false, "popupShortcutChanged": false,
                                      "popupState": popupState] },
            validate: { [unowned self] value in
                guard value.isTable, value["popupShortcutChanged"] == .null || value["popupShortcutChanged"].bool != nil else { throw i18n.failure("设置格式无效") }
                let config = try clipboard.validate(value["config"])
                let shortcut = value["popupShortcutChanged"] == false ? popupShortcut : value["popupShortcut"] == false ? nil : try normalizePopup(value["popupShortcut"])
                var result: [String: Value] = ["config": config.value, "popupShortcut": shortcut?.value ?? false]
                result["popupShortcutChanged"] = value["popupShortcutChanged"] == .null ? nil : value["popupShortcutChanged"]
                return .object(result)
            },
            save: { [unowned self] value in
                _ = try saveClipboardPage(value["config"], popupShortcut: value["popupShortcut"] == false ? .null : value["popupShortcut"],
                                          popupShortcutChanged: value["popupShortcutChanged"])
            },
            restore: { [unowned self] value, attempted in
                var failure: Error?
                do { try restorePopupState(value["popupState"]) } catch { failure = error }
                if attempted {
                    do { _ = try clipboard.save(value["config"]) } catch { failure = failure ?? error }
                }
                if let failure { throw failure }
            })
        adapters["inputSection"] = configPage(get: { [unowned self] in input.config.value }, validate: { [unowned self] in try input.validate($0).value },
                                              save: { [unowned self] in try input.save($0) })
        adapters["systemSection"] = configPage(get: { [unowned self] in system.config.value }, validate: { [unowned self] in try system.validate($0).value },
                                               save: { [unowned self] in try system.save($0) })
        adapters["browserSection"] = configPage(get: { [unowned self] in browser.config.value }, validate: { [unowned self] in try browser.validate($0).value },
                                                save: { [unowned self] in try browser.save($0) })
        adapters["launcherSection"] = configPage(get: { [unowned self] in launcher.config.value },
                                                 validate: { value in try i18n.translated { try LauncherConfig.parse(value).value } },
                                                 save: { [unowned self] in try launcher.save($0) })
        adapters["captureSection"] = configPage(get: { [unowned self] in capture.config.value }, validate: { [unowned self] in try capture.validate($0).value },
                                                save: { [unowned self] in try capture.save($0) })
        adapters["translateSection"] = configPage(get: { [unowned self] in translate.config.value }, validate: { [unowned self] in try translate.validate($0).value },
                                                  save: { [unowned self] in try translate.save($0) })
        return adapters
    }

    private var batchHooks: SaveBatchHooks {
        var hooks = SaveBatchHooks()
        hooks.validate = { [unowned self] plan in
            let current = pages(from: Dictionary(uniqueKeysWithValues: pageAdapters.map { ($0.key, (try? $0.value.get()) ?? .null) }))
            let owned = Set(current.entries.filter(\.active).map(\.shortcut.signature))
            var seen: [String: String] = [:]
            for entry in pages(from: plan.pages).entries {
                let page = entry.owner.rawValue, signature = entry.shortcut.signature
                if let previous = seen[signature], plan.selected.contains(page) || plan.selected.contains(previous) {
                    throw UserMessage(i18n.t("配置中存在跨模块快捷键冲突：") + signature, page: plan.selected.contains(page) ? page : previous)
                }
                seen[signature] = page
                if plan.selected.contains(page) && entry.active
                    && (HotkeyCenter.shared.isSystemAssigned(entry.shortcut) || !owned.contains(signature) && !HotkeyCenter.shared.isAssignable(entry.shortcut)) {
                    throw UserMessage(i18n.t("快捷键被系统占用：") + signature, page: page)
                }
            }
            if plan.selected.contains("windowSection"), plan.pages["windowSection"]!["config"]["enabled"] == true, !Permissions.isAccessibilityGranted {
                throw UserMessage(i18n.t("请在通用设置中检查并开启辅助功能权限"), page: "windowSection")
            }
            if plan.selected.contains("browserSection") {
                let config = try BrowserConfig.parse(plan.pages["browserSection"]!["config"])
                if AppCatalog.path(for: config.defaultBrowser) == nil { throw UserMessage(i18n.t("默认打开浏览器未安装"), page: "browserSection") }
                if !(config.rules.map(\.browser) + config.appRules.map(\.browser)).allSatisfy({ AppCatalog.path(for: $0) != nil }) {
                    throw UserMessage(i18n.t("规则中的浏览器未安装"), page: "browserSection")
                }
            }
        }
        hooks.groupPages = { plan in ["windowSection", "launcherSection", "generalSection", "clipSection", "captureSection"].filter(plan.selected.contains) }
        hooks.beginGroup = { [unowned self] plan, group in
            shortcuts.candidates = pages(from: plan.pages)
            releaseBindings(group)
        }
        hooks.restoreGroup = { [unowned self] plan, group in
            shortcuts.candidates = pages(from: plan.pages.merging(plan.before) { _, before in before })
            releaseBindings(group)
        }
        hooks.endGroup = { [unowned self] in shortcuts.candidates = nil }
        return hooks
    }

    private func moduleAdapter(get: @escaping () -> Value, defaults: Value, validate: @escaping (Value) throws -> Value,
                               save: @escaping (Value) throws -> String) -> ConfigurationAdapter {
        ConfigurationAdapter(get: get, defaults: { defaults }, validate: validate, save: { _ = try save($0) })
    }

    private var configurationAdapters: [String: ConfigurationAdapter] {
        [
            "general": moduleAdapter(get: { [unowned self] in general.value }, defaults: GeneralConfig.defaults.value,
                                     validate: { [unowned self] in try parseGeneral($0).value }, save: { [unowned self] in try saveGeneral($0) }),
            "windows": moduleAdapter(get: { [unowned self] in windows.config.value }, defaults: WindowsConfig.defaults.value,
                                     validate: { value in try i18n.translated { try WindowsConfig.parse(value).value } }, save: { [unowned self] in try windows.save($0) }),
            "popupShortcut": ConfigurationAdapter(get: { [unowned self] in popupShortcut?.value ?? false }, defaults: { Shortcut.defaultPopup.value },
                                                  validate: { [unowned self] in $0 == false ? false : try normalizePopup($0)?.value ?? false },
                                                  save: { [unowned self] in _ = try savePopup($0 == false ? .null : $0) },
                                                  release: { [unowned self] in _ = try savePopup(.null) }),
            "input": moduleAdapter(get: { [unowned self] in input.config.value }, defaults: InputConfig.defaults.value,
                                   validate: { value in try i18n.translated { try InputConfig.parse(value).value } }, save: { [unowned self] in try input.save($0) }),
            "clipboard": moduleAdapter(get: { [unowned self] in clipboard.config.value }, defaults: ClipboardConfig.defaults.value,
                                       validate: { [unowned self] in try clipboard.validate($0).value }, save: { [unowned self] in try clipboard.save($0) }),
            "system": moduleAdapter(get: { [unowned self] in system.config.value }, defaults: SystemConfig.defaults.value,
                                    validate: { [unowned self] in try system.validate($0).value }, save: { [unowned self] in try system.save($0) }),
            "browser": moduleAdapter(get: { [unowned self] in browser.config.value }, defaults: BrowserConfig.defaults.value,
                                     validate: { [unowned self] in try browser.validate($0).value }, save: { [unowned self] in try browser.save($0) }),
            "launcher": moduleAdapter(get: { [unowned self] in launcher.config.value }, defaults: LauncherConfig.defaults.value,
                                      validate: { value in try i18n.translated { try LauncherConfig.parse(value).value } }, save: { [unowned self] in try launcher.save($0) }),
            "capture": moduleAdapter(get: { [unowned self] in capture.config.value }, defaults: CaptureConfig.defaults.value,
                                     validate: { [unowned self] in try capture.validate($0).value }, save: { [unowned self] in try capture.save($0) }),
            "translate": moduleAdapter(get: { [unowned self] in translate.config.value }, defaults: TranslateConfig.defaults.value,
                                       validate: { [unowned self] in try translate.validate($0).value }, save: { [unowned self] in try translate.save($0) }),
        ]
    }

    private static let transferKeys: [String: SettingsKey] = [
        "general": .general, "windows": .windows, "popupShortcut": .popupShortcut, "input": .input, "clipboard": .clipboard, "system": .system,
        "browser": .browser, "launcher": .launcher, "capture": .capture, "translate": .translate,
    ]

    private var configurationEnvironment: ConfigurationEnvironment {
        ConfigurationEnvironment(
            systemAssigned: { HotkeyCenter.shared.isSystemAssigned($0) },
            accessibility: { Permissions.isAccessibilityGranted },
            hasHistory: { [unowned self] in !clipboard.history.entries.isEmpty },
            available: { candidate, selected in
                for name in ["launcher", "input"] where selected.contains(name) {
                    for rule in candidate[name]!["rules"].elements where AppCatalog.path(for: rule["bundleID"].string ?? "") == nil {
                        throw UserMessage(i18n.t("应用不可用，请重新选择：") + (rule["bundleID"].string ?? ""))
                    }
                }
                if selected.contains("input") {
                    let available = InputSwitcher.availableIDs
                    for rule in candidate["input"]!["rules"].elements where !available.contains(rule["sourceID"].string ?? "") {
                        throw UserMessage(i18n.t("输入法不可用，请重新选择：") + (rule["sourceID"].string ?? ""))
                    }
                }
                if selected.contains("browser") {
                    let config = candidate["browser"]!
                    let installed = { (id: Value) in AppCatalog.path(for: id.string ?? "") != nil }
                    if !installed(config["defaultBrowser"]) { throw i18n.failure("默认打开浏览器未安装") }
                    if !config["rules"].elements.allSatisfy({ installed($0["browser"]) }) { throw i18n.failure("规则中的浏览器未安装") }
                    if !config["appRules"].elements.allSatisfy({ installed($0["bundleID"]) && installed($0["browser"]) }) { throw i18n.failure("来源应用或浏览器未安装") }
                }
            },
            captureStored: { [unowned self] in
                var saved = Self.transferKeys.mapValues { store.get($0) }
                saved["popupShortcutError"] = popupShortcutError.map(Value.string) ?? .null
                return saved
            },
            restoreStored: { [unowned self] stored in
                let saved = stored as! [String: Value]
                for (name, key) in Self.transferKeys { store.set(key, saved[name]!) }
                popupShortcutError = saved["popupShortcutError"]!.string
            },
            afterApply: { [unowned self] selected, stored in
                let saved = stored as! [String: Value]
                if !selected.contains("popupShortcut") && !selected.isDisjoint(with: ["windows", "launcher"]) {
                    restorePopupMetadata(["stored": saved["popupShortcut"]!, "error": saved["popupShortcutError"]!])
                }
            })
    }
}
