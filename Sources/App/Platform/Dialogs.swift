import AppKit
import ServiceManagement
import UniformTypeIdentifiers

enum Dialogs {
    static func chooseFolder(_ message: String) -> URL? {
        choose(message, directory: FileManager.default.homeDirectoryForCurrentUser, files: false, types: [])
    }

    static func chooseFile(_ message: String, directory: URL, types: [UTType]) -> URL? {
        choose(message, directory: directory, files: true, types: types)
    }

    private static func choose(_ message: String, directory: URL, files: Bool, types: [UTType]) -> URL? {
        let panel = NSOpenPanel()
        panel.message = message
        panel.directoryURL = directory
        panel.canChooseFiles = files
        panel.canChooseDirectories = !files
        panel.allowsMultipleSelection = false
        panel.resolvesAliases = true
        if !types.isEmpty { panel.allowedContentTypes = types }
        NSApp.activate(ignoringOtherApps: true)
        return panel.runModal() == .OK ? panel.url : nil
    }

    static func confirm(_ title: String, _ text: String, confirm: String, cancel: String) -> Bool {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = title
        alert.informativeText = text
        alert.addButton(withTitle: confirm)
        alert.addButton(withTitle: cancel)
        NSApp.activate(ignoringOtherApps: true)
        return alert.runModal() == .alertFirstButtonReturn
    }
}

enum LoginItem {
    static var isEnabled: Bool { SMAppService.mainApp.status == .enabled }

    static func set(_ enabled: Bool) -> Bool {
        if enabled == isEnabled { return true }
        do {
            if enabled { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            NSLog("Nivlet login item change failed: %@", error.localizedDescription)
        }
        return isEnabled == enabled
    }
}

enum SingleInstance {
    enum Claim { case owned, running(pid_t?) }

    private static var lock: Int32 = -1

    static func claim(directory: URL) -> Claim {
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        lock = open(directory.appendingPathComponent("instance.lock").path, O_RDWR | O_CREAT, 0o600)
        guard lock >= 0 else { return .owned }
        if flock(lock, LOCK_EX | LOCK_NB) == 0 {
            ftruncate(lock, 0)
            _ = "\(getpid())".withCString { pwrite(lock, $0, strlen($0), 0) }
            return .owned
        }
        var buffer = [CChar](repeating: 0, count: 32)
        let count = pread(lock, &buffer, 31, 0)
        return .running(count > 0 ? pid_t(String(cString: buffer)) : nil)
    }
}
