import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    private let app = Nivlet()
    private lazy var settings = SettingsBridge(app: app)
    private var exitApproved = false

    func applicationWillFinishLaunching(_ notification: Notification) {
        app.browser.listen()
        #if DEBUG
        if let index = CommandLine.arguments.firstIndex(of: "--handoff-link"), CommandLine.arguments.count > index + 1 {
            let activity = NSUserActivity(activityType: NSUserActivityTypeBrowsingWeb)
            activity.webpageURL = URL(string: CommandLine.arguments[index + 1])
            _ = self.application(NSApp, continue: activity) { _ in }
        }
        #endif
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        if case .running(let pid) = SingleInstance.claim(directory: Nivlet.supportDirectory) {
            pid.flatMap(NSRunningApplication.init(processIdentifier:))?.activate()
            exit(0)
        }
        app.openSettings = { [unowned self] section, focus in settings.open(section: section, focus: focus) }
        app.requestLeave = { [unowned self] intent in settings.requestLeave(intent) }
        settings.onQuit = { [unowned self] in quit() }
        app.capture.onPermission = { [unowned self] in settings.silentRefresh() }
        app.start()
        installMainMenu()
        Permissions.watchAccessibility { [unowned self] in settings.silentRefresh() }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [unowned self] in settings.warmCaches() }
        if app.updater.takeRecovery() { DispatchQueue.main.async { self.showUpdateRecovery() } }
        #if DEBUG
        if let index = CommandLine.arguments.firstIndex(of: "--settings-smoke") {
            settings.runSmoke(steps: Array(CommandLine.arguments.dropFirst(index + 1)))
        }
        #endif
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        app.browser.openFiles(urls)
    }

    func application(_ application: NSApplication, continue userActivity: NSUserActivity,
                     restorationHandler: @escaping ([NSUserActivityRestoring]) -> Void) -> Bool {
        guard userActivity.activityType == NSUserActivityTypeBrowsingWeb, let url = userActivity.webpageURL else { return false }
        app.browser.openWebpage(url)
        return true
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if exitApproved || !settings.isOpen { return .terminateNow }
        settings.requestLeave("quit")
        return .terminateCancel
    }

    func applicationWillTerminate(_ notification: Notification) {
        app.shutdown()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        settings.open(section: settings.isOpen ? nil : SettingsSection.generalSection.rawValue, focus: nil)
        return false
    }

    private func installMainMenu() {
        NSApp.mainMenu = MainMenu(translationsURL: app.resources.appendingPathComponent("localizations/menu.json"),
                                  language: I18n.language(forPreferred: Locale.preferredLanguages.first))
            .build(openSettings: #selector(openSettingsFromMenu), checkForUpdates: #selector(checkForUpdatesFromMenu))
    }

    @objc private func openSettingsFromMenu() {
        settings.open(section: SettingsSection.generalSection.rawValue, focus: nil)
    }

    @objc private func checkForUpdatesFromMenu() {
        _ = app.updater.checkForUpdates()
    }

    private func quit() {
        exitApproved = true
        DispatchQueue.main.async { NSApp.terminate(nil) }
    }

    private func showUpdateRecovery() {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = i18n.t("上次更新未完成")
        alert.informativeText = i18n.t("当前仍在运行原版本。可以重新检查更新，或从官网下载新版。")
        alert.addButton(withTitle: i18n.t("检查更新…"))
        alert.addButton(withTitle: i18n.t("稍后"))
        if alert.runModal() == .alertFirstButtonReturn { settings.open(section: SettingsSection.aboutSection.rawValue, focus: nil) }
    }
}
