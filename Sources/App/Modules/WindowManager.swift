import AppKit

final class WindowManager {
    private(set) var config: WindowsConfig
    private let store: Store
    private let shortcuts: ShortcutBook
    private let hotkeys = HotkeyGroup()
    private var originals: [AXWindow: (frame: CGRect, screen: CGDirectDisplayID?)] = [:]

    init(store: Store, shortcuts: ShortcutBook) {
        self.store = store
        self.shortcuts = shortcuts
        config = (try? WindowsConfig.parse(store.get(.windows))) ?? .defaults
    }

    func start() {
        if let message = install(config) { Alert.show(message) }
    }

    func run(_ action: WindowAction) throws {
        guard Permissions.isAccessibilityGranted else { throw i18n.failure("请在通用设置中检查并开启辅助功能权限") }
        guard let window = AXWindow.focused(), window.isStandard, !window.isFullScreen else { throw i18n.failure("请选择可调整的普通窗口") }
        guard let screen = window.screen else { throw i18n.failure("无法确定窗口所在屏幕") }
        switch action {
        case .restore:
            guard let original = originals[window] else { throw i18n.failure("此窗口没有可恢复的位置") }
            let target = original.screen.flatMap(DisplayScreen.find)
            if let target { window.move(to: target) }
            window.frame = original.screen != nil && target == nil ? WindowLayout.fit(original.frame, in: screen.frame) : original.frame
            originals[window] = nil
        case .screenLeft, .screenRight:
            guard let target = screen.neighbor(east: action == .screenRight) else { throw i18n.failure("该方向没有相邻屏幕") }
            remember(window, on: screen)
            window.move(to: target)
        default:
            guard let target = WindowLayout.frame(for: action, in: screen.frame, current: window.frame) else { throw i18n.failure("未知窗口操作") }
            remember(window, on: screen)
            window.frame = target
        }
    }

    private func remember(_ window: AXWindow, on screen: DisplayScreen) {
        if originals[window] == nil { originals[window] = (window.frame, screen.id) }
    }

    func releaseBindings() {
        hotkeys.clear()
    }

    private func install(_ config: WindowsConfig) -> String? {
        guard config.enabled else { return nil }
        for action in WindowAction.allCases {
            guard let shortcut = config.shortcuts[action] else { continue }
            if !HotkeyCenter.shared.isBindable(shortcut) {
                hotkeys.clear()
                return i18n.t("快捷键被系统占用：") + shortcut.key
            }
            let bound = hotkeys.bind(shortcut) { [weak self] in
                do { try self?.run(action) } catch { Alert.show(i18n.message(error)) }
            }
            if !bound {
                hotkeys.clear()
                return i18n.t("无法注册快捷键：") + shortcut.key
            }
        }
        return nil
    }

    func save(_ value: Value) throws -> String {
        let candidate: WindowsConfig
        do { candidate = try WindowsConfig.parse(value) } catch { throw UserMessage(i18n.message(error)) }
        let ordered = WindowAction.allCases.compactMap { candidate.shortcuts[$0] }
        if let conflict = shortcuts.conflictMessage(ordered, for: .windows) { throw i18n.failure(conflict) }
        if candidate.enabled && !Permissions.isAccessibilityGranted { throw i18n.failure("请在通用设置中检查并开启辅助功能权限") }
        hotkeys.clear()
        if let message = install(candidate) {
            _ = install(config)
            throw UserMessage(message)
        }
        config = candidate
        store.set(.windows, candidate.value)
        return i18n.t("已保存")
    }
}
