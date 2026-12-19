import Foundation

let resources = URL(fileURLWithPath: CommandLine.arguments[1])

valueTests()
shortcutTests()
generalConfigTests()
windowLayoutTests()
i18nTests(resources: resources.appendingPathComponent("localizations"))
keepAwakeTests()
moduleConfigTests()
browserTests()
saveBatchTests()
configurationTests()
shortcutBookTests()
clipboardHistoryTests()
systemReadingsTests()

if failureCount > 0 {
    print("\(failureCount) failure(s)")
    exit(1)
}
