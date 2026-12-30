import AppKit

#if DEBUG
if let index = CommandLine.arguments.firstIndex(of: "--settings-ui-tests"), CommandLine.arguments.count > index + 2 {
    setvbuf(stdout, nil, _IOLBF, 0)
    NSApplication.shared.setActivationPolicy(.accessory)
    let tests = try! SettingsPageTests(page: Bundle.main.resourceURL!.appendingPathComponent("settings.html"),
                                       fixture: URL(fileURLWithPath: CommandLine.arguments[index + 1]), tests: URL(fileURLWithPath: CommandLine.arguments[index + 2]))
    DispatchQueue.main.async { tests.run() }
    NSApplication.shared.run()
}
if let index = CommandLine.arguments.firstIndex(of: "--clipboard-menu-test"), CommandLine.arguments.count > index + 1 {
    runClipboardMenuTest(directory: URL(fileURLWithPath: CommandLine.arguments[index + 1], isDirectory: true))
}
#endif

let application = NSApplication.shared
application.setActivationPolicy(.accessory)
PreferencesReset.offerIfKeysHeld()
let delegate = AppDelegate()
application.delegate = delegate
application.run()
