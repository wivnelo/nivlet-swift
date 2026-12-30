import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    private let app = Nivlet()
    private lazy var settings = SettingsBridge(app: app)
    private var exitApproved = false
    private var relaunches = false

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
        app.requestLeave = { [unowned self] intent in
            relaunches = false
            settings.requestLeave(intent)
        }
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
        if CommandLine.arguments.contains("--main-menu-test") {
            print(NSApp.mainMenu!.items.map(\.title).joined(separator: "|"))
            print(NSApp.mainMenu!.items[1].submenu!.items.map(\.title).joined(separator: "|"))
            exit(0)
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
        if exitApproved { return .terminateNow }
        relaunches = false
        if !settings.isOpen { return .terminateNow }
        settings.requestLeave("quit")
        return .terminateCancel
    }

    func applicationWillTerminate(_ notification: Notification) {
        app.shutdown()
        if relaunches { Self.openAfterExit() }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        settings.open(section: settings.isOpen ? nil : SettingsSection.generalSection.rawValue, focus: nil)
        return false
    }

    private func installMainMenu() {
        NSApp.mainMenu = MainMenu(translationsURL: app.resources.appendingPathComponent("localizations/menu.json"),
                                  language: I18n.language(forPreferred: Locale.preferredLanguages.first))
            .build(MainMenu.Actions(openSettings: #selector(openSettingsFromMenu), checkForUpdates: #selector(checkForUpdatesFromMenu),
                                    reload: #selector(reloadFromMenu), showConfiguration: #selector(showConfigurationFromMenu),
                                    openConsole: #selector(openConsoleFromMenu), showHelp: #selector(showHelpFromMenu)))
    }

    @objc private func reloadFromMenu() {
        relaunches = true
        settings.requestLeave("quit")
    }

    @objc private func showConfigurationFromMenu() {
        let library = FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask)[0]
        NSWorkspace.shared.activateFileViewerSelecting([library.appendingPathComponent("Preferences/\(Bundle.main.bundleIdentifier!).plist")])
    }

    @objc private func openConsoleFromMenu() {
        guard let console = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.Console") else { return }
        NSWorkspace.shared.openApplication(at: console, configuration: NSWorkspace.OpenConfiguration())
    }

    @objc private func showHelpFromMenu() {
        NSWorkspace.shared.open(URL(string: "https://wivnelo.github.io/Nivlet/")!)
    }

    private static func openAfterExit() {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = ["-c", "while kill -0 \"$0\" 2>/dev/null; do sleep 0.1; done; exec /usr/bin/open \"$1\"",
                             "\(getpid())", Bundle.main.bundlePath]
        do { try process.run() } catch { NSLog("Nivlet could not reopen itself: %@", error.localizedDescription) }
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
