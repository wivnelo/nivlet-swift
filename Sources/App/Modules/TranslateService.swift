import AppKit
import ApplicationServices

final class TranslateService {
    private(set) var config: TranslateConfig
    private(set) var memory: [String: String]
    private let store: Store
    private let capture: CaptureService
    private let clipboard: Clipboard
    private let feedback = Feedback(style: .capture, duration: 1.6)
    private var detectors: [TapDetector] = []
    private var monitors: [Any] = []

    init(store: Store, capture: CaptureService, clipboard: Clipboard) {
        self.store = store
        self.capture = capture
        self.clipboard = clipboard
        config = (try? TranslateConfig.parse(store.get(.translate))) ?? .defaults
        memory = (store.get(.translateMemory).fields ?? [:]).compactMapValues(\.string)
    }

    static var isSupported: Bool { ProcessInfo.processInfo.isOperatingSystemAtLeast(OperatingSystemVersion(majorVersion: 15, minorVersion: 0, patchVersion: 0)) }

    func start() {
        capture.handlers["directionChosen"] = { [weak self] in self?.remember($0) }
        capture.handlers["replaceSelection"] = { [weak self] in self?.replace($0) }
        capture.translatePrefs = { [weak self] in self?.prefs ?? ["enabled": false] }
        apply(config)
    }

    func stop() {
        stopWatcher()
    }

    private var remembered: Value { config.remember ? .object(memory.mapValues(Value.string)) : [:] }

    private var prefs: Value {
        guard config.enabled && Self.isSupported else { return ["enabled": false] }
        return ["enabled": true, "mode": .string(config.mode), "remembered": remembered, "showSource": .bool(config.showSource), "autoCopy": .bool(config.autoCopy)]
    }

    private static var primaryHeight: CGFloat { NSScreen.screens.first?.frame.height ?? 0 }

    private static func selectionFromAccessibility() -> (text: String, anchor: CGPoint?, editable: Bool)? {
        var focused: CFTypeRef?
        guard AXUIElementCopyAttributeValue(AXUIElementCreateSystemWide(), kAXFocusedUIElementAttribute as CFString, &focused) == .success,
              let focused, CFGetTypeID(focused) == AXUIElementGetTypeID() else { return nil }
        let element = focused as! AXUIElement
        var selected: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXSelectedTextAttribute as CFString, &selected) == .success,
              let text = selected as? String, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        var settable: DarwinBoolean = false
        let editable = AXUIElementIsAttributeSettable(element, kAXSelectedTextAttribute as CFString, &settable) == .success && settable.boolValue
        var anchor: CGPoint?
        var range: CFTypeRef?, bounds: CFTypeRef?
        if AXUIElementCopyAttributeValue(element, kAXSelectedTextRangeAttribute as CFString, &range) == .success, let range,
           AXUIElementCopyParameterizedAttributeValue(element, kAXBoundsForRangeParameterizedAttribute as CFString, range, &bounds) == .success, let bounds {
            var rect = CGRect.zero
            if AXValueGetValue(bounds as! AXValue, .cgRect, &rect), rect.height > 0 { anchor = CGPoint(x: rect.minX, y: primaryHeight - rect.maxY) }
        }
        return (text, anchor, editable)
    }

    private static var mouseAnchor: CGPoint {
        let location = NSEvent.mouseLocation
        return CGPoint(x: location.x, y: location.y - 12)
    }

    private static func savePasteboard() -> [NSPasteboardItem] {
        (NSPasteboard.general.pasteboardItems ?? []).map { item in
            let copy = NSPasteboardItem()
            for type in item.types { if let data = item.data(forType: type) { copy.setData(data, forType: type) } }
            return copy
        }
    }

    private static func restorePasteboard(_ items: [NSPasteboardItem]) {
        NSPasteboard.general.clearContents()
        if !items.isEmpty { NSPasteboard.general.writeObjects(items) }
    }

    private static func keystroke(_ keyCode: CGKeyCode) {
        let source = CGEventSource(stateID: .combinedSessionState)
        for down in [true, false] {
            let event = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: down)
            event?.flags = .maskCommand
            event?.post(tap: .cghidEventTap)
        }
    }

    private func selectionFromCopy(_ done: @escaping (String?) -> Void) {
        let saved = Self.savePasteboard()
        let before = NSPasteboard.general.changeCount
        clipboard.suspend(2)
        Self.keystroke(8)
        var attempts = 0
        let finish: (String?) -> Void = { [clipboard] text in
            Self.restorePasteboard(saved)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { clipboard.resume() }
            done(text)
        }
        func check() {
            attempts += 1
            if NSPasteboard.general.changeCount != before {
                let text = NSPasteboard.general.string(forType: .string)
                finish(text.flatMap { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : $0 })
            } else if attempts < 8 {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.04, execute: check)
            } else {
                finish(nil)
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.04, execute: check)
    }

    private func send(_ text: String, anchor: CGPoint, editable: Bool) {
        capture.dispatch(["cmd": "translate", "text": .string(text), "x": .number(anchor.x), "y": .number(anchor.y), "mode": .string(config.mode),
                          "remembered": remembered, "showSource": .bool(config.showSource), "autoCopy": .bool(config.autoCopy), "editable": .bool(editable)])
    }

    func translateSelection() {
        if let selection = Self.selectionFromAccessibility() {
            return send(selection.text, anchor: selection.anchor ?? Self.mouseAnchor, editable: selection.editable)
        }
        selectionFromCopy { [weak self] copied in
            guard let self else { return }
            if let copied { send(copied, anchor: Self.mouseAnchor, editable: false) } else { feedback.show(i18n.t("没有读取到选中的文字")) }
        }
    }

    func translateScreenshot() {
        capture.dispatch(["cmd": "captureTranslate"])
    }

    private func stopWatcher() {
        monitors.forEach(NSEvent.removeMonitor)
        monitors = []
        detectors = []
    }

    private static func modifiers(_ flags: NSEvent.ModifierFlags) -> Set<Modifier> {
        var result = Set<Modifier>()
        if flags.contains(.command) { result.insert(.cmd) }
        if flags.contains(.option) { result.insert(.alt) }
        if flags.contains(.control) { result.insert(.ctrl) }
        if flags.contains(.shift) { result.insert(.shift) }
        return result
    }

    private func startWatcher(_ config: TranslateConfig) {
        stopWatcher()
        let actions: [(String, () -> Void)] = [(config.selectionTrigger, { [weak self] in self?.translateSelection() }),
                                               (config.screenshotTrigger, { [weak self] in self?.translateScreenshot() })]
        for (name, action) in actions {
            guard case .double(let modifier, let side)? = TapTrigger.named(name) else { continue }
            detectors.append(TapDetector(modifier: modifier, side: side, clock: { Date().timeIntervalSince1970 }) {
                DispatchQueue.main.async(execute: action)
            })
        }
        guard !detectors.isEmpty else { return }
        let handler: (NSEvent) -> Void = { [weak self] event in
            guard let self else { return }
            if event.type == .keyDown {
                detectors.forEach { $0.keyDown() }
            } else {
                let flags = Self.modifiers(event.modifierFlags)
                detectors.forEach { $0.flagsChanged(flags, keyCode: Int(event.keyCode)) }
            }
        }
        if let global = NSEvent.addGlobalMonitorForEvents(matching: [.flagsChanged, .keyDown], handler: handler) { monitors.append(global) }
        if let local = NSEvent.addLocalMonitorForEvents(matching: [.flagsChanged, .keyDown], handler: { handler($0); return $0 }) { monitors.append(local) }
    }

    private func apply(_ config: TranslateConfig) {
        if config.enabled && Self.isSupported {
            startWatcher(config)
            capture.setUser("translate", active: true)
        } else {
            stopWatcher()
            capture.setUser("translate", active: false)
        }
    }

    func validate(_ value: Value) throws -> TranslateConfig {
        do { return try TranslateConfig.parse(value) } catch { throw UserMessage(i18n.message(error)) }
    }

    func save(_ value: Value) throws -> String {
        let candidate = try validate(value)
        if candidate.enabled && !Self.isSupported { throw i18n.failure("翻译需要 macOS 15 或更高版本") }
        config = candidate
        apply(candidate)
        store.set(.translate, candidate.value)
        capture.refreshConfig()
        return i18n.t("翻译设置已保存")
    }

    func clearMemory() -> String {
        memory = [:]
        store.set(.translateMemory, [:])
        capture.refreshConfig()
        return i18n.t("已清除记住的翻译方向")
    }

    private func remember(_ event: Value) {
        guard config.remember, let source = event["source"].string, let target = event["target"].string,
              source.utf8.count <= 16, target.utf8.count <= 16 else { return }
        memory[source] = target
        store.set(.translateMemory, .object(memory.mapValues(Value.string)))
        capture.refreshConfig()
    }

    private func replace(_ event: Value) {
        guard let text = event["text"].string, !text.isEmpty else { return }
        let saved = Self.savePasteboard()
        clipboard.suspend(2)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        Self.keystroke(9)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [clipboard] in
            Self.restorePasteboard(saved)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { clipboard.resume() }
        }
    }

    func snapshot() -> Value {
        ["config": config.value, "supported": .bool(Self.isSupported), "remembered": .object(memory.mapValues(Value.string))]
    }
}
