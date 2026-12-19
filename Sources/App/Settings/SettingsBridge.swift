import AppKit
import UniformTypeIdentifiers

final class SettingsBridge {
    let app: Nivlet
    private let icons = AppCatalog()
    private(set) var window: SettingsWindow?
    private var section: String?
    private var focus: String?
    private var requestedApps: [String] = []
    private var pendingConfiguration: Value?
    private var silentTimer: Timer?
    private var warmer: Timer?
    private lazy var about = aboutSnapshot()
    var onQuit: () -> Void = {}

    private static let links = ["website": "https://wivnelo.github.io/Nivlet/", "project": "https://github.com/wivnelo/Nivlet",
                                "issues": "https://github.com/wivnelo/Nivlet/issues", "releases": "https://github.com/wivnelo/Nivlet/releases",
                                "license": "https://github.com/wivnelo/Nivlet/blob/main/LICENSE"]

    init(app: Nivlet) {
        self.app = app
    }

    var isOpen: Bool { window != nil }

    func open(section: String?, focus: String?) {
        self.section = section
        self.focus = focus
        if let window {
            window.show()
            reply(true, "")
            showPending()
            return
        }
        let created = SettingsWindow(page: app.resources.appendingPathComponent("settings.html"), title: "Nivlet for Mac",
                                     onMessage: { [unowned self] in handle($0) }, onCloseRequest: { [unowned self] in requestLeave("close") })
        window = created
        created.show()
    }

    private func showPending() {
        if let section { window?.call("window.showSection", .string(section)) }
        if let focus { window?.run("document.getElementById(\(Value.string(focus).json())).focus()") }
    }

    func requestLeave(_ intent: String) {
        guard let window else {
            if intent == "quit" { onQuit() }
            return
        }
        window.show()
        window.call("window.requestLeave", .string(intent), Self.currentKeyEvent())
    }

    private static func currentKeyEvent() -> Value {
        guard let event = NSApp.currentEvent, event.type == .keyDown, event.modifierFlags.contains(.command) else { return .null }
        return ["key": .string(event.charactersIgnoringModifiers ?? ""), "metaKey": true,
                "ctrlKey": .bool(event.modifierFlags.contains(.control)), "altKey": .bool(event.modifierFlags.contains(.option)),
                "shiftKey": .bool(event.modifierFlags.contains(.shift))]
    }

    func silentRefresh() {
        guard silentTimer == nil, window != nil else { return }
        silentTimer = Timer.scheduledTimer(withTimeInterval: 0.08, repeats: false) { [weak self] _ in
            self?.silentTimer = nil
            self?.reply(true, "", action: "refreshPermissionsSilent")
        }
    }

    private var configuredBundleIDs: [String] {
        app.input.config.rules.map(\.bundleID) + app.launcher.config.rules.map(\.bundleID) + app.browser.config.appRules.map(\.bundleID)
            + app.clipboard.config.excluded + BrowserInfo.catalog.map(\.id) + requestedApps
    }

    func warmCaches() {
        var jobs: [() -> Void] = configuredBundleIDs.map { id in { [icons] in _ = icons.icon(for: id) } }
        jobs += app.clipboard.prepareAll()
        warmer = Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { [weak self] timer in
            for _ in 0..<3 {
                guard !jobs.isEmpty else {
                    timer.invalidate()
                    self?.warmer = nil
                    return
                }
                jobs.removeFirst()()
            }
        }
    }

    private func aboutSnapshot() -> Value {
        let info = Bundle.main.infoDictionary ?? [:]
        func read(_ name: String) -> Value { (try? String(contentsOf: app.resources.appendingPathComponent(name), encoding: .utf8)).map(Value.string) ?? .null }
        let icon = NSImage(contentsOf: app.resources.appendingPathComponent("assets/nivlet-icon.png")).flatMap { AppCatalog.dataURL($0, side: 80) }
        var result: [String: Value] = ["version": .string(info["CFBundleShortVersionString"] as? String ?? "—"),
                                       "build": .string(info["CFBundleVersion"] as? String ?? "—"),
                                       "license": read("LICENSE"), "notices": read("THIRD-PARTY-NOTICES.md")]
        result["icon"] = icon.map(Value.string)
        return .object(result)
    }

    private func reply(_ ok: Bool, _ message: String, action: String? = nil, requestID: Value = .null, saveBatch: Value = .null) {
        guard let window else { return }
        let accessibility = Permissions.accessibility
        var iconMap: [String: Value] = [:]
        for id in configuredBundleIDs where iconMap[id] == nil { iconMap[id] = icons.icon(for: id).map(Value.string) ?? false }
        let states = iconMap.keys.reduce(into: [String: Value]()) { states, id in
            states[id] = ["installed": .bool(AppCatalog.isInstalled(id)), "name": .string(AppCatalog.name(for: id))]
        }
        let excludedNames = app.clipboard.config.excluded.reduce(into: [String: Value]()) { $0[$1] = .string(AppCatalog.name(for: $1)) }
        var state: [String: Value] = [
            "ok": .bool(ok), "message": .string(message), "requestID": requestID, "saveBatch": saveBatch,
            "language": .string(i18n.language), "translations": .object(i18n.translations.mapValues(Value.string)),
            "general": app.general.value, "launcher": AppCatalog.withNames(app.launcher.config.value), "config": app.windows.config.value,
            "input": AppCatalog.withNames(app.input.config.value),
            "sources": .array(InputSwitcher.sources().map { ["id": .string($0.id), "name": .string($0.name)] }),
            "clipboard": app.clipboard.snapshot(), "capture": app.capture.config.value, "translate": app.translate.config.value,
            "translateSupported": .bool(TranslateService.isSupported), "translateRemembered": .object(app.translate.memory.mapValues(Value.string)),
            "excludedAppNames": .object(excludedNames), "appIcons": .object(iconMap), "applicationStates": .object(states),
            "popupShortcut": app.popupShortcut?.value ?? false, "popupShortcutDefault": Shortcut.defaultPopup.value,
            "popupShortcutError": app.popupShortcutError.map { .string(i18n.t($0)) } ?? false,
            "system": app.system.config.value, "browser": AppCatalog.withNames(app.browser.config.value), "browserStatus": app.browser.status,
            "browsers": BrowserRouter.installed(), "accessibility": .bool(accessibility == .granted),
            "permissions": ["accessibility": .string(accessibility.rawValue)], "autoLaunch": .bool(LoginItem.isEnabled), "about": about,
        ]
        state["action"] = action.map(Value.string)
        state["capturePermission"] = app.capture.permission.map(Value.bool)
        window.call("window.receive", .object(state))
    }

    private func reply(_ action: String, _ work: () throws -> String) {
        do { reply(true, try work(), action: action) } catch { reply(false, i18n.message(error), action: action) }
    }

    private func setRequestedApps(_ value: Value) {
        requestedApps = Array(value.elements.filter(BundleID.isValid).compactMap(\.string).prefix(500))
    }

    private func handle(_ body: Value) {
        guard let action = body["action"].string else { return }
        switch action {
        case "confirmLeave":
            if body["intent"] == "quit" { onQuit() } else if body["intent"] == "close" { window?.hide() }
        case "setAutoLaunch":
            let ok = body["enabled"].bool.map { LoginItem.set($0) } ?? false
            reply(ok, i18n.t(ok ? "启动设置已更新" : "无法修改启动设置，请在系统设置中检查登录项"), action: action)
        case "openProjectLink":
            if let link = Self.links[body["link"].string ?? ""], let url = URL(string: link) { NSWorkspace.shared.open(url) }
        case "checkUpdates":
            if !app.updater.checkForUpdates() { reply(false, i18n.t("暂时无法检查更新，请稍后重试或查看版本记录。"), action: action) }
        case "prepareBrowserData":
            let ok = Permissions.isAccessibilityGranted
            reply(ok, ok ? "" : i18n.t("请在通用设置中检查并开启辅助功能权限"), action: action, requestID: body["requestID"])
        case "openBrowserData":
            app.browser.clearBrowsingData(body["bundleID"].string ?? "") { [weak self] ok, message in self?.reply(ok, message, action: "openBrowserData") }
        case "setDefaultBrowser":
            app.browser.requestDefault()
            reply(true, i18n.t("请完成系统确认，再点击重新检测；若未出现确认，请打开系统设置。"), action: action)
        case "refreshApplications":
            setRequestedApps(body["bundleIDs"])
            reply(true, "", action: action)
        case "refreshBrowserStatus":
            reply(true, "", action: action)
        case "focusRefresh":
            setRequestedApps(body["bundleIDs"])
            app.capture.checkPermission { [weak self] _ in self?.silentRefresh() }
        case "requestScreenRecording":
            app.capture.requestPermission { [weak self] granted in
                if granted != true { _ = Permissions.openScreenRecordingSettings() }
                self?.reply(true, i18n.t(granted == true ? "屏幕录制权限已开启" : "请在系统设置中允许 Nivlet 录制屏幕，然后重新检测"), action: action)
            }
        case "clearTranslateMemory":
            reply(action) { app.translate.clearMemory() }
        case "chooseCaptureFolder":
            guard let url = Dialogs.chooseFolder(i18n.t("选择截图保存位置")) else { return }
            var path = url.path
            let home = FileManager.default.homeDirectoryForCurrentUser.path
            if path.hasPrefix(home + "/") { path = "~" + path.dropFirst(home.count) }
            window?.call("window.setCaptureFolder", .string(path))
        case "openDefaultBrowserSettings":
            let ok = Permissions.openDesktopSettings()
            reply(ok, ok ? "" : i18n.t("无法打开系统设置，请手动打开桌面与程序坞。"), action: action)
        case "openLoginSettings":
            let ok = Permissions.openLoginItemSettings()
            reply(ok, ok ? "" : i18n.t("无法打开登录项设置，请手动打开系统设置"), action: action)
        case "refreshPermissions":
            app.capture.checkPermission { [weak self] _ in self?.silentRefresh() }
            let state = Permissions.accessibility
            let message = state == .granted ? "检测完成：辅助功能权限已开启" : state == .denied ? "检测完成：辅助功能权限未开启" : "权限检测失败，请重新检测"
            if body["silent"].isTruthy { silentRefresh() } else { reply(state != .error, i18n.t(message), action: action) }
        case "openAccessibility":
            let opened = Permissions.openAccessibilitySettings()
            reply(opened, i18n.t(opened ? "已打开系统设置，请选择 Nivlet 并开启辅助功能权限" : "无法打开系统设置，请手动前往隐私与安全性 → 辅助功能"), action: action)
        case "refreshSystemValues":
            window?.call("window.receiveSystemValues", ["ok": true, "values": app.system.snapshot()])
        case "saveTabOrder":
            reply(action) { try app.saveTabOrder(body["order"]) }
        case "load":
            app.capture.checkPermission { [weak self] _ in self?.silentRefresh() }
            reply(true, "", action: "load")
            showPending()
        case "exportConfiguration", "exportDefaults":
            exportConfiguration(defaults: action == "exportDefaults", action: action)
        case "chooseConfiguration":
            chooseConfiguration(action)
        case "cancelConfiguration":
            pendingConfiguration = nil
            window?.call("window.previewConfiguration", .null)
        case "applyConfiguration":
            guard let document = pendingConfiguration else { return }
            let result = app.configuration.apply(document)
            if result.ok {
                pendingConfiguration = nil
                let selected = Value.object(Dictionary(uniqueKeysWithValues: result.selected.map { ($0, Value.bool(true)) }))
                window?.run("window.importedModules=\(selected.json());window.previewConfiguration(null)")
            }
            reply(result.ok, result.message, action: action)
        case "saveAllSettings":
            guard let requestID = body["requestID"].string, requestID.utf8.count <= 100 else { return }
            let result = app.saveAll(body["pages"])
            reply(result["ok"] == true, result["message"].string ?? "", action: action, requestID: body["requestID"], saveBatch: result)
        case "saveLauncher":
            reply(action) { try app.launcher.save(body["config"]) }
        case "setShowMenu":
            reply(action) { try app.setShowMenu(body["enabled"]) }
        case "saveGeneral":
            reply(action) { try app.saveGeneralPage(body["config"], autoLaunch: body["autoLaunch"]) }
        case "save":
            reply(action) { try app.windows.save(body["config"]) }
        case "saveCapture":
            reply(action) { try app.capture.save(body["config"]) }
        case "saveTranslate":
            reply(action) { try app.translate.save(body["config"]) }
        case "savePopup":
            reply(action) { try app.savePopup(body["config"]) }
        case "saveBrowser":
            reply(action) { try app.browser.save(body["config"]) }
        case "saveSystem":
            reply(action) { try app.system.save(body["config"]) }
        case "saveInput":
            reply(action) { try app.input.save(body["config"]) }
        case "saveClipboard":
            reply(action) { try app.saveClipboardPage(body["config"], popupShortcut: body["popupShortcut"], popupShortcutChanged: body["popupShortcutChanged"]) }
        case "refreshClipboard":
            reply(true, "", action: action)
        case "previewClipboard":
            do { window?.call("window.showImage", try app.clipboard.preview(Int(body["id"].number ?? -1))) } catch { reply(false, i18n.message(error), action: action) }
        case "pinClipboard":
            pinClipboard(Int(body["id"].number ?? -1), action: action)
        case "copyClipboard":
            reply(action) { try app.clipboard.copy(Int(body["id"].number ?? -1)) }
        case "clearClipboard":
            reply(true, app.clipboard.confirmClear() ?? "", action: action)
        case "chooseApp", "chooseBrowserApp", "chooseLauncherApp", "chooseExcludedApp":
            chooseApp(action, replacing: body["replaceBundleID"].string)
        default:
            break
        }
    }

    private func exportConfiguration(defaults: Bool, action: String) {
        guard let folder = Dialogs.chooseFolder(i18n.t("选择配置导出文件夹")) else { return }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        let file = folder.appendingPathComponent("Nivlet-\(defaults ? "defaults-" : "config-")\(formatter.string(from: Date())).json")
        if FileManager.default.fileExists(atPath: file.path) { return reply(false, i18n.t("目标文件已存在，请稍后重试"), action: action) }
        do {
            try Data(app.configuration.export(defaults: defaults).json(pretty: true).utf8).write(to: file, options: .withoutOverwriting)
            reply(true, i18n.t("配置已导出：") + file.path, action: action)
        } catch {
            reply(false, i18n.t("无法写入配置文件：") + error.localizedDescription, action: action)
        }
    }

    private func chooseConfiguration(_ action: String) {
        pendingConfiguration = nil
        window?.call("window.previewConfiguration", .null)
        guard let url = Dialogs.chooseFile(i18n.t("选择 JSON 配置文件"), directory: FileManager.default.homeDirectoryForCurrentUser, types: [.json]) else { return }
        guard let handle = try? FileHandle(forReadingFrom: url) else { return reply(false, i18n.t("无法读取配置文件"), action: action) }
        let data = handle.readData(ofLength: 1_048_577)
        try? handle.close()
        guard data.count <= 1_048_576 else { return reply(false, i18n.t("配置文件不得超过 1 MB"), action: action) }
        guard let document = try? Value(json: data), document.isTable else { return reply(false, i18n.t("JSON 格式无效"), action: action) }
        do { _ = try app.configuration.prepare(document) } catch { return reply(false, i18n.message(error), action: action) }
        pendingConfiguration = document
        window?.call("window.previewConfiguration", document)
        reply(true, i18n.t("请核对将替换的模块，再确认导入"), action: action)
    }

    private func pinClipboard(_ id: Int, action: String) {
        guard let image = app.clipboard.image(id) else { return reply(false, i18n.t("图片已过期或被清除"), action: action) }
        let path = FileManager.default.temporaryDirectory.appendingPathComponent("nivlet-pin-\(UUID().uuidString).png").path
        guard let tiff = image.tiffRepresentation, let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]),
              FileManager.default.createFile(atPath: path, contents: png) else { return reply(false, i18n.t("无法钉住这张图片"), action: action) }
        do {
            try app.capture.pinFile(path, size: image.size)
            reply(true, "", action: action)
        } catch {
            try? FileManager.default.removeItem(atPath: path)
            reply(false, i18n.message(error), action: action)
        }
    }

    private func chooseApp(_ action: String, replacing: String?) {
        let prompts = ["chooseExcludedApp": "选择不记录剪贴板的应用", "chooseLauncherApp": "选择要启动的应用", "chooseBrowserApp": "选择链接来源应用"]
        guard let url = Dialogs.chooseFile(i18n.t(prompts[action] ?? "选择要配置输入法的应用"), directory: URL(fileURLWithPath: "/Applications"),
                                           types: [.applicationBundle]) else { return }
        guard let bundleID = Bundle(url: url)?.bundleIdentifier else { return reply(false, i18n.t("无法识别所选应用")) }
        let value: Value = ["icon": icons.icon(for: bundleID, refresh: true).map(Value.string) ?? .null, "bundleID": .string(bundleID),
                            "name": .string(AppCatalog.name(for: bundleID, path: url.path))]
        let callbacks = ["chooseExcludedApp": "window.addExcludedApp", "chooseLauncherApp": "window.addLauncherRule", "chooseBrowserApp": "window.addBrowserAppRule"]
        if action == "chooseLauncherApp", let replacing {
            window?.call("window.replaceLauncherApp", value, .string(replacing))
        } else {
            window?.call(callbacks[action] ?? "window.addInputRule", value, true)
        }
        reply(true, "", action: "refreshApplications")
    }
}
