import AppKit

// Starts the real Sparkle through Updater, as "Check for Updates…" does. The feed is unreachable, so nothing can be offered.
let application = NSApplication.shared
application.setActivationPolicy(.accessory)
DispatchQueue.main.async {
    let started = Updater(defaults: .standard).checkForUpdates()
    print(started ? "PASS Sparkle starts and checks for updates" : "FAIL Sparkle did not start")
    exit(started ? 0 : 1)
}
application.run()
