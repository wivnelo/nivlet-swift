import AppKit
import ApplicationServices

enum AccessibilityState: String {
    case granted, denied, error
}

enum Permissions {
    static var accessibility: AccessibilityState {
        var state: AccessibilityState = AXIsProcessTrusted() ? .granted : .denied
        guard let finder = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.finder").first else { return state }
        var windows: CFTypeRef?
        let result = AXUIElementCopyAttributeValue(AXUIElementCreateApplication(finder.processIdentifier), kAXWindowsAttribute as CFString, &windows)
        if result == .apiDisabled { state = .denied }
        else if result == .success && windows is [AnyObject] { state = .granted }
        else if state == .granted { state = .error }
        return state
    }

    static var isAccessibilityGranted: Bool { accessibility == .granted }

    static func watchAccessibility(_ handler: @escaping () -> Void) {
        DistributedNotificationCenter.default().addObserver(forName: NSNotification.Name("com.apple.accessibility.api"), object: nil, queue: .main) { _ in
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2, execute: handler)
        }
    }

    @discardableResult
    static func openSystemSettings(_ anchor: String) -> Bool {
        guard let url = URL(string: "x-apple.systempreferences:\(anchor)"),
              let settings = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.systempreferences") else { return false }
        NSWorkspace.shared.open([url], withApplicationAt: settings, configuration: NSWorkspace.OpenConfiguration())
        return true
    }

    static func openAccessibilitySettings() -> Bool { openSystemSettings("com.apple.preference.security?Privacy_Accessibility") }
    static func openScreenRecordingSettings() -> Bool { openSystemSettings("com.apple.preference.security?Privacy_ScreenCapture") }
    static func openLoginItemSettings() -> Bool { openSystemSettings("com.apple.LoginItems-Settings.extension") }
    static func openDesktopSettings() -> Bool { openSystemSettings("com.apple.Desktop-Settings.extension") }
}
