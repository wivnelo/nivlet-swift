import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    private let resources = Bundle.main.resourceURL!
    private let store = Store(defaults: .standard)
    private let updater = Updater(defaults: .standard)
    private lazy var i18n = I18n(dictionaryDirectory: resources.appendingPathComponent("localizations"))
    private var general = GeneralConfig.defaults
    private var statusItem: NSStatusItem?
    private var settings: SettingsWindow?
    private var exitApproved = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        if activateRunningInstance() { exit(0) }
        general = (try? GeneralConfig.parse(store.get(.general))) ?? .defaults
        i18n.mode = general.language
        applyAppearance(general.appearance)
        NSApp.mainMenu = MainMenu(translationsURL: resources.appendingPathComponent("localizations/menu.json"),
                                  language: I18n.language(forPreferred: Locale.preferredLanguages.first))
            .build(openSettings: #selector(openSettingsFromMenu), checkForUpdates: #selector(checkForUpdatesFromMenu))
        if general.showMenu { installStatusItem() }
        if updater.takeRecovery() { DispatchQueue.main.async { self.showUpdateRecovery() } }
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if exitApproved || settings == nil { return .terminateNow }
        requestLeave("quit")
        return .terminateCancel
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        openSettings(section: settings == nil ? SettingsSection.generalSection.rawValue : nil)
        return false
    }

    @objc private func openSettingsFromMenu() {
        openSettings(section: SettingsSection.generalSection.rawValue)
    }

    @objc private func checkForUpdatesFromMenu() {
        _ = updater.checkForUpdates()
    }

    @objc private func quitFromMenu() {
        requestLeave("quit")
    }

    private func activateRunningInstance() -> Bool {
        guard let identifier = Bundle.main.bundleIdentifier else { return false }
        let others = NSRunningApplication.runningApplications(withBundleIdentifier: identifier).filter { $0 != .current }
        guard let running = others.first else { return false }
        running.activate()
        return true
    }

    private func applyAppearance(_ appearance: Appearance) {
        switch appearance {
        case .system: NSApp.appearance = nil
        case .light: NSApp.appearance = NSAppearance(named: .aqua)
        case .dark: NSApp.appearance = NSAppearance(named: .darkAqua)
        }
    }

    private func installStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        let icon = NSImage(contentsOf: resources.appendingPathComponent("assets/nivlet-menu.png"))
        icon?.size = NSSize(width: 18, height: 18)
        icon?.isTemplate = true
        item.button?.image = icon
        item.button?.toolTip = i18n.t("Nivlet 设置")
        let menu = NSMenu()
        menu.addItem(NSMenuItem(title: i18n.t("设置…"), action: #selector(openSettingsFromMenu), keyEquivalent: ""))
        menu.addItem(NSMenuItem(title: i18n.t("退出 Nivlet"), action: #selector(quitFromMenu), keyEquivalent: ""))
        menu.items.forEach { $0.target = self }
        item.menu = menu
        statusItem = item
    }

    private func openSettings(section: String?) {
        if let settings {
            settings.show()
            if let section { settings.call("window.showSection", .string(section)) }
            return
        }
        let window = SettingsWindow(page: resources.appendingPathComponent("settings.html"), title: "Nivlet for Mac",
                                    onMessage: { [unowned self] in handle($0) }, onCloseRequest: { [unowned self] in requestLeave("close") })
        settings = window
        window.show()
    }

    private func requestLeave(_ intent: String) {
        guard let settings else {
            if intent == "quit" { quit() }
            return
        }
        settings.show()
        settings.call("window.requestLeave", .string(intent), currentKeyEvent())
    }

    private func currentKeyEvent() -> Value {
        guard let event = NSApp.currentEvent, event.type == .keyDown, event.modifierFlags.contains(.command) else { return .null }
        return ["key": .string(event.charactersIgnoringModifiers ?? ""), "metaKey": true,
                "ctrlKey": .bool(event.modifierFlags.contains(.control)), "altKey": .bool(event.modifierFlags.contains(.option)),
                "shiftKey": .bool(event.modifierFlags.contains(.shift))]
    }

    private func quit() {
        exitApproved = true
        DispatchQueue.main.async { NSApp.terminate(nil) }
    }

    private func handle(_ body: Value) {
        switch body["action"].string {
        case "confirmLeave":
            if body["intent"] == "quit" { quit() } else if body["intent"] == "close" { settings?.hide() }
        default:
            break
        }
    }

    private func showUpdateRecovery() {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = i18n.t("上次更新未完成")
        alert.informativeText = i18n.t("当前仍在运行原版本。可以重新检查更新，或从官网下载新版。")
        alert.addButton(withTitle: i18n.t("检查更新…"))
        alert.addButton(withTitle: i18n.t("稍后"))
        if alert.runModal() == .alertFirstButtonReturn { openSettings(section: SettingsSection.aboutSection.rawValue) }
    }
}
