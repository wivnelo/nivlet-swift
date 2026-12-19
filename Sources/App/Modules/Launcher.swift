import AppKit

final class Launcher {
    private(set) var config: LauncherConfig
    private let store: Store
    private let shortcuts: ShortcutBook
    private let hotkeys = HotkeyGroup()
    private let feedback = Feedback(style: .launcher, duration: 1.5)

    init(store: Store, shortcuts: ShortcutBook) {
        self.store = store
        self.shortcuts = shortcuts
        config = (try? LauncherConfig.parse(store.get(.launcher))) ?? .defaults
    }

    func start() {
        if let message = install(config) { Alert.show(message) }
    }

    static func open(_ bundleID: String) throws {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) else { throw i18n.failure("应用不可用，请重新选择：", bundleID) }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        NSWorkspace.shared.openApplication(at: url, configuration: configuration) { _, error in
            if error != nil { DispatchQueue.main.async { Alert.show(i18n.t("无法启动应用：") + bundleID) } }
        }
    }

    private static func label(_ shortcut: Shortcut) -> String {
        let symbols: [String: String] = ["ctrl": "⌃", "alt": "⌥", "cmd": "⌘", "shift": "⇧", "left": "←", "right": "→", "up": "↑", "down": "↓", "return": "↩"]
        return shortcut.mods.map { symbols[$0.rawValue]! }.joined() + (symbols[shortcut.key] ?? Shortcut.asciiUppercased(shortcut.key))
    }

    func releaseBindings() {
        hotkeys.clear()
    }

    private func install(_ config: LauncherConfig) -> String? {
        guard config.enabled else { return nil }
        for rule in config.rules {
            guard let shortcut = rule.shortcut else { continue }
            if shortcuts.conflict(shortcut, for: .launcher) != nil {
                hotkeys.clear()
                return i18n.t("应用快捷键与窗口管理或剪贴板菜单重复")
            }
            if !HotkeyCenter.shared.isBindable(shortcut) {
                hotkeys.clear()
                return i18n.t("快捷键被系统占用或无法注册：") + shortcut.key
            }
            let bound = hotkeys.bind(shortcut) { [feedback] in
                let running = !NSRunningApplication.runningApplications(withBundleIdentifier: rule.bundleID).isEmpty
                let prefix = Self.label(shortcut) + " · "
                feedback.show(prefix + i18n.t(running ? "正在切换到：" : "正在启动：") + rule.name)
                do { try Self.open(rule.bundleID) } catch { feedback.show(prefix + i18n.message(error)) }
            }
            if !bound {
                hotkeys.clear()
                return i18n.t("应用快捷键注册失败")
            }
        }
        return nil
    }

    func save(_ value: Value) throws -> String {
        let candidate: LauncherConfig
        do { candidate = try LauncherConfig.parse(value) } catch { throw UserMessage(i18n.message(error)) }
        if shortcuts.conflictMessage(candidate.rules.compactMap(\.shortcut), for: .launcher) != nil {
            throw i18n.failure("应用快捷键与窗口管理或剪贴板菜单重复")
        }
        hotkeys.clear()
        if let message = install(candidate) {
            let restored = install(config) == nil
            throw UserMessage(restored ? message : message + i18n.t("；旧快捷键也无法恢复，请重新配置"))
        }
        config = candidate
        store.set(.launcher, candidate.value)
        return i18n.t("应用启动设置已保存")
    }
}
