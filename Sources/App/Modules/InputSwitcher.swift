import AppKit
import Carbon

final class InputSwitcher {
    struct Source { let id: String; let name: String }

    private(set) var config: InputConfig
    private let store: Store
    private var observer: NSObjectProtocol?

    init(store: Store) {
        self.store = store
        config = (try? InputConfig.parse(store.get(.input))) ?? .defaults
    }

    func start() {
        configure(config)
    }

    private static func property(_ source: TISInputSource, _ key: CFString) -> String? {
        guard let pointer = TISGetInputSourceProperty(source, key) else { return nil }
        return Unmanaged<CFString>.fromOpaque(pointer).takeUnretainedValue() as String
    }

    private static func enabled(_ type: CFString) -> [TISInputSource] {
        let filter = [kTISPropertyInputSourceType as String: type as String] as CFDictionary
        return (TISCreateInputSourceList(filter, false)?.takeRetainedValue() as? [TISInputSource]) ?? []
    }

    static func sources() -> [Source] {
        var seen = Set<String>()
        var result: [Source] = []
        for case let type? in [kTISTypeKeyboardLayout, kTISTypeKeyboardInputMode] as [CFString?] {
            for source in enabled(type) {
                guard let id = property(source, kTISPropertyInputSourceID), seen.insert(id).inserted else { continue }
                let chinese = i18n.language == "zh-Hans" && id == "com.apple.inputmethod.SCIM.ITABC" ? "简体拼音" : nil
                result.append(Source(id: id, name: chinese ?? property(source, kTISPropertyLocalizedName) ?? id))
            }
        }
        return result
    }

    static var availableIDs: Set<String> { Set(sources().map(\.id)) }

    private func apply(_ application: NSRunningApplication?) {
        guard config.enabled, let id = application?.bundleIdentifier, let rule = config.rules.first(where: { $0.bundleID == id }) else { return }
        guard let current = TISCopyCurrentKeyboardInputSource()?.takeRetainedValue(),
              Self.property(current, kTISPropertyInputSourceID) != rule.sourceID else { return }
        let filter = [kTISPropertyInputSourceID as String: rule.sourceID] as CFDictionary
        guard let target = (TISCreateInputSourceList(filter, false)?.takeRetainedValue() as? [TISInputSource])?.first,
              TISSelectInputSource(target) == noErr else {
            NSLog("Nivlet input source unavailable %@", rule.sourceID)
            return
        }
    }

    private func configure(_ config: InputConfig) {
        if let observer { NSWorkspace.shared.notificationCenter.removeObserver(observer) }
        observer = nil
        self.config = config
        guard config.enabled else { return }
        observer = NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] note in
            self?.apply(note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)
        }
    }

    func validate(_ value: Value) throws -> InputConfig {
        do { return try InputConfig.parse(value, available: value["enabled"] == true ? Self.availableIDs : nil) } catch { throw UserMessage(i18n.message(error)) }
    }

    func save(_ value: Value) throws -> String {
        let candidate = try validate(value)
        configure(candidate)
        store.set(.input, candidate.value)
        return i18n.t("输入法规则已保存")
    }
}
