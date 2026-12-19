enum SettingsSection: String, CaseIterable {
    case generalSection, windowSection, inputSection, clipSection, captureSection, translateSection
    case systemSection, browserSection, launcherSection, aboutSection
}

enum Appearance: String {
    case system, light, dark
}

struct GeneralConfig: Equatable {
    var showMenu: Bool
    var appearance: Appearance
    var language: LanguageMode
    var tabOrder: [SettingsSection]
    var sleepShortcut: Bool
    var keepAwake: Bool
    var keepDisplayOn: Bool

    static let defaults = GeneralConfig(showMenu: true, appearance: .system, language: .system, tabOrder: [],
                                        sleepShortcut: false, keepAwake: false, keepDisplayOn: false)

    static func parse(_ value: Value) throws -> GeneralConfig {
        let invalid = Failure("通用设置格式无效")
        guard value.isTable, let showMenu = value["showMenu"].bool,
              let appearance = value["appearance"].string.flatMap(Appearance.init(rawValue:)) else { throw invalid }
        for field in ["sleepShortcut", "keepAwake", "keepDisplayOn"] where value[field] != .null && value[field].bool == nil { throw invalid }
        let rawLanguage = value["language"].isTruthy ? value["language"] : "system"
        guard let language = rawLanguage.string.flatMap(LanguageMode.init(rawValue:)) else { throw Failure("语言设置无效") }
        var order: [SettingsSection] = []
        if value["tabOrder"] != .null {
            guard let items = value["tabOrder"].list else { throw invalid }
            var seen = Set<SettingsSection>()
            for item in items {
                guard let section = item.string.flatMap(SettingsSection.init(rawValue:)), section != .generalSection,
                      seen.insert(section).inserted else { throw invalid }
                if section != .aboutSection { order.append(section) }
            }
        }
        let keepAwake = value["keepAwake"] == true
        return GeneralConfig(showMenu: showMenu, appearance: appearance, language: language, tabOrder: order,
                             sleepShortcut: value["sleepShortcut"] == true, keepAwake: keepAwake,
                             keepDisplayOn: keepAwake && value["keepDisplayOn"] == true)
    }

    var value: Value {
        ["showMenu": .bool(showMenu), "appearance": .string(appearance.rawValue), "language": .string(language.rawValue),
         "tabOrder": .array(tabOrder.map { .string($0.rawValue) }), "sleepShortcut": .bool(sleepShortcut),
         "keepAwake": .bool(keepAwake), "keepDisplayOn": .bool(keepDisplayOn)]
    }
}
