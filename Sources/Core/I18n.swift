import Foundation

enum LanguageMode: String, CaseIterable {
    case system
    case simplifiedChinese = "zh-Hans"
    case english = "en"
    case traditionalChinese = "zh-Hant"
    case japanese = "ja"

    init(stored: Value) {
        self = stored.string.flatMap(LanguageMode.init(rawValue:)) ?? .system
    }
}

final class I18n {
    var mode: LanguageMode = .system
    private let preferredLanguages: () -> [String]?
    private let dictionaryDirectory: URL
    private var dictionaries: [String: [String: String]] = ["zh-Hans": [:]]

    init(dictionaryDirectory: URL, preferredLanguages: @escaping () -> [String]? = { Locale.preferredLanguages }) {
        self.dictionaryDirectory = dictionaryDirectory
        self.preferredLanguages = preferredLanguages
    }

    static func language(forPreferred first: String?) -> String {
        let tag = (first ?? "").lowercased().replacingOccurrences(of: "_", with: "-")
        if tag.hasPrefix("zh") {
            let parts = Set(tag.split(separator: "-").map(String.init))
            if parts.contains("hans") { return "zh-Hans" }
            if !parts.isDisjoint(with: ["hant", "tw", "hk", "mo"]) { return "zh-Hant" }
            return "zh-Hans"
        }
        return tag.hasPrefix("ja") ? "ja" : "en"
    }

    var language: String {
        if mode != .system { return mode.rawValue }
        guard let languages = preferredLanguages() else { return "zh-Hans" }
        return I18n.language(forPreferred: languages.first)
    }

    var translations: [String: String] { dictionary(language) }

    func t(_ text: String) -> String { dictionary(language)[text] ?? text }

    func t(_ failure: Failure) -> String { t(failure.key) + failure.detail }

    private func dictionary(_ language: String) -> [String: String] {
        if let cached = dictionaries[language] { return cached }
        let url = dictionaryDirectory.appendingPathComponent("\(language).json")
        let loaded = (try? Data(contentsOf: url)).flatMap { try? JSONDecoder().decode([String: String].self, from: $0) } ?? [:]
        dictionaries[language] = loaded
        return loaded
    }
}

struct Failure: Error, Equatable {
    let key: String
    let detail: String

    init(_ key: String, _ detail: String = "") {
        self.key = key
        self.detail = detail
    }
}
