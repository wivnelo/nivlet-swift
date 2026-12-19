enum ShortcutOwner: String, CaseIterable {
    case general = "generalSection", windows = "windowSection", popup = "clipSection", launcher = "launcherSection", capture = "captureSection"
}

struct ShortcutEntry: Equatable {
    let owner: ShortcutOwner
    let shortcut: Shortcut
    let active: Bool
}

struct ShortcutPages {
    var general: GeneralConfig
    var windows: WindowsConfig
    var launcher: LauncherConfig
    var popup: Shortcut?
    var capture: CaptureConfig

    var entries: [ShortcutEntry] {
        var result: [ShortcutEntry] = []
        if general.sleepShortcut { result.append(ShortcutEntry(owner: .general, shortcut: .sleep, active: true)) }
        for action in WindowAction.allCases {
            if let shortcut = windows.shortcuts[action] { result.append(ShortcutEntry(owner: .windows, shortcut: shortcut, active: windows.enabled)) }
        }
        for rule in launcher.rules {
            if let shortcut = rule.shortcut { result.append(ShortcutEntry(owner: .launcher, shortcut: shortcut, active: launcher.enabled)) }
        }
        if let popup { result.append(ShortcutEntry(owner: .popup, shortcut: popup, active: true)) }
        if let shortcut = capture.shortcut { result.append(ShortcutEntry(owner: .capture, shortcut: shortcut, active: capture.enabled)) }
        return result
    }
}

final class ShortcutBook {
    private let live: () -> ShortcutPages
    var candidates: ShortcutPages?

    init(live: @escaping () -> ShortcutPages) {
        self.live = live
    }

    var isBatching: Bool { candidates != nil }

    func conflict(_ shortcut: Shortcut?, for owner: ShortcutOwner) -> ShortcutOwner? {
        guard let shortcut else { return nil }
        let pages = candidates ?? live()
        let entries = pages.entries.filter { entry in
            entry.owner != owner && (candidates != nil || entry.owner != .capture || pages.capture.enabled)
        }
        let checkOrder: [ShortcutOwner] = [.general, .launcher, .windows, .popup, .capture]
        return checkOrder.first { candidate in entries.contains { $0.owner == candidate && $0.shortcut.signature == shortcut.signature } }
    }

    func conflictMessage(_ shortcuts: [Shortcut], for owner: ShortcutOwner) -> String? {
        for shortcut in shortcuts {
            guard let other = conflict(shortcut, for: owner) else { continue }
            return Self.message(owner: owner, other: other, batching: isBatching)
        }
        return nil
    }

    static func message(owner: ShortcutOwner, other: ShortcutOwner, batching: Bool) -> String {
        let sleep = "Command + L 与已有快捷键冲突"
        switch owner {
        case .general: return sleep
        case .launcher: return "应用快捷键与窗口管理或剪贴板菜单重复"
        case .capture: return "截图快捷键与其他快捷键重复"
        case .popup:
            if batching { return "剪贴板快捷键与窗口管理配置重复" }
            switch other {
            case .general: return sleep
            case .launcher: return "快捷键与应用启动配置重复"
            case .capture: return "快捷键与截图配置重复"
            default: return "剪贴板快捷键与窗口管理配置重复"
            }
        case .windows:
            if batching { return "快捷键与应用启动配置重复" }
            switch other {
            case .general: return sleep
            case .popup: return "窗口快捷键与剪贴板菜单配置重复"
            case .capture: return "快捷键与截图配置重复"
            default: return "快捷键与应用启动配置重复"
            }
        }
    }
}
