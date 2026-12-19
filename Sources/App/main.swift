import AppKit

let helperModes: Set<String> = ["--capture-helper", "--recognize", "--prewarm", "--permission"]
if CommandLine.arguments.dropFirst().contains(where: helperModes.contains) {
    CaptureHelper.run(arguments: CommandLine.arguments)
}

let application = NSApplication.shared
let delegate = AppDelegate()
application.delegate = delegate
application.setActivationPolicy(.accessory)
application.run()
