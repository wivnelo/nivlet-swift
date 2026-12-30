import AppKit
import Carbon

enum PreferencesReset {
    static func offerIfKeysHeld() {
        let held = [kVK_Command, kVK_Option].allSatisfy { CGEventSource.keyState(.combinedSessionState, key: CGKeyCode($0)) }
        let bundleID = Bundle.main.bundleIdentifier!
        guard held, NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).allSatisfy({ $0.processIdentifier == getpid() }) else { return }
        guard Dialogs.confirm(i18n.t("要删除偏好设置吗？"), i18n.t("Nivlet 的全部设置将恢复默认，剪贴板历史也会清空。应用支持目录中的缓存文件不会删除。"),
                              confirm: i18n.t("删除偏好设置"), cancel: i18n.t("取消")) else { return }
        UserDefaults.standard.removePersistentDomain(forName: bundleID)
        UserDefaults.standard.synchronize()
    }
}
