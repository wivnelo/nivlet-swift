import Foundation

enum SettingsKey: String, CaseIterable {
    case general = "desktoptoolkit.general.v1"
    case windows = "desktoptoolkit.preferences.v1"
    case popupShortcut = "desktoptoolkit.clipboard.shortcut.v1"
    case input = "desktoptoolkit.input.v1"
    case clipboard = "desktoptoolkit.clipboard.v1"
    case clipboardHistory = "desktoptoolkit.clipboard.history.v1"
    case system = "desktoptoolkit.system.v1"
    case browser = "desktoptoolkit.browser.v1"
    case launcher = "desktoptoolkit.launcher.v1"
    case capture = "desktoptoolkit.capture.v1"
    case translate = "desktoptoolkit.translate.v1"
    case translateMemory = "desktoptoolkit.translate.memory.v1"
    case pendingUpdateBuild = "NivletPendingUpdateBuild"
}

final class Store {
    private let defaults: UserDefaults

    init(defaults: UserDefaults) {
        self.defaults = defaults
    }

    func get(_ key: SettingsKey) -> Value {
        Value(foundation: defaults.object(forKey: key.rawValue))
    }

    func set(_ key: SettingsKey, _ value: Value) {
        if value == .null { defaults.removeObject(forKey: key.rawValue) } else { defaults.set(value.foundation, forKey: key.rawValue) }
    }
}
