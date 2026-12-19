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
#endif

let application = NSApplication.shared
let delegate = AppDelegate()
application.delegate = delegate
application.setActivationPolicy(.accessory)
application.run()
