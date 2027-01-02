import AppKit
import ApplicationServices

final class BrowserRouter: NSObject {
    private(set) var config: BrowserConfig
    private let store: Store
    private var clearing: Timer?
    private var started = false
    private var waiting: [(url: String, source: String?)] = []
    private static let safariHistoryMenus = [
        ["历史记录", "清除历史记录…"], ["历史记录", "清除历史记录..."], ["History", "Clear History…"], ["History", "Clear History..."],
        ["瀏覽記錄", "清除瀏覽記錄…"], ["瀏覽記錄", "清除瀏覽記錄..."], ["瀏覽記錄", "清除瀏覽記錄"],
        ["履歴", "履歴を消去…"], ["履歴", "履歴を消去..."], ["履歴", "履歴を消去"],
    ]

    init(store: Store) {
        self.store = store
        config = (try? BrowserConfig.parse(store.get(.browser))) ?? .defaults
        super.init()
    }

    /// macOS delivers the link that launches the app before applicationDidFinishLaunching, so this runs in
    /// applicationWillFinishLaunching and links wait for start().
    func listen() {
        NSAppleEventManager.shared().setEventHandler(self, andSelector: #selector(handleURLEvent(_:reply:)),
                                                     forEventClass: AEEventClass(kInternetEventClass), andEventID: AEEventID(kAEGetURL))
    }

    func start() {
        started = true
        let links = waiting
        waiting = []
        for link in links { route(link.url, source: link.source) }
    }

    @objc private func handleURLEvent(_ event: NSAppleEventDescriptor, reply: NSAppleEventDescriptor) {
        guard let url = event.paramDescriptor(forKeyword: keyDirectObject)?.stringValue else { return }
        let pid = event.attributeDescriptor(forKeyword: keySenderPIDAttr).map { pid_t($0.int32Value) } ?? -1
        let source = pid > 0 ? NSRunningApplication(processIdentifier: pid)?.bundleIdentifier : nil
        route(url, source: source)
    }

    func openFiles(_ urls: [URL]) {
        for url in urls where url.isFileURL && LocalHTML.extensions.contains(url.pathExtension.lowercased()) {
            route(URL(fileURLWithPath: url.path, isDirectory: false).absoluteString, source: nil)
        }
    }

    func openWebpage(_ url: URL) {
        route(url.absoluteString, source: nil)
    }

    private func route(_ url: String, source: String?) {
        guard started else { return waiting.append((url, source)) }
        do { _ = try open(url, source: source) } catch { Alert.show(i18n.message(error)) }
    }

    private static func fileState(_ path: String) -> LocalFileState {
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory) else { return .missing }
        return !isDirectory.boolValue && FileManager.default.isReadableFile(atPath: path) ? .file : .unreadable
    }

    private static func isInstalledApp(_ id: String) -> Bool { AppCatalog.isInstalled(id) }

    func open(_ url: String, source: String?) throws -> String {
        let decision: RouteDecision
        do { decision = try BrowserRouting.resolve(url, source: source, config: config, fileState: Self.fileState) } catch { throw UserMessage(i18n.message(error)) }
        guard BrowserInfo.known(decision.browser) else { throw i18n.failure("目标浏览器无效，请调整规则") }
        let isFile = decision.url != url || url.lowercased().hasPrefix("file:")
        guard let browserURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: decision.browser),
              !isFile || Self.isInstalledApp(decision.browser) else { throw i18n.failure("目标浏览器未安装，请调整规则") }
        guard let target = URL(string: decision.url) else { throw i18n.failure("无法打开目标浏览器") }
        #if DEBUG
        if Self.record(target) { return "" }
        #endif
        NSWorkspace.shared.open([target], withApplicationAt: browserURL, configuration: NSWorkspace.OpenConfiguration()) { _, error in
            if error != nil { DispatchQueue.main.async { Alert.show(i18n.t("无法打开目标浏览器")) } }
        }
        return i18n.t("链接已交给指定浏览器")
    }

    #if DEBUG
    private static func record(_ url: URL) -> Bool {
        let arguments = CommandLine.arguments
        guard let index = arguments.firstIndex(of: "--record-links"), arguments.count > index + 1,
              let log = FileHandle(forWritingAtPath: arguments[index + 1]) else { return false }
        log.seekToEndOfFile()
        log.write(Data((url.absoluteString + "\n").utf8))
        return true
    }
    #endif

    func validate(_ value: Value) throws -> BrowserConfig {
        do { return try BrowserConfig.parse(value) } catch { throw UserMessage(i18n.message(error)) }
    }

    func save(_ value: Value) throws -> String {
        let candidate = try validate(value)
        guard AppCatalog.path(for: candidate.defaultBrowser) != nil else { throw i18n.failure("默认打开浏览器未安装") }
        guard candidate.rules.allSatisfy({ AppCatalog.path(for: $0.browser) != nil }) else { throw i18n.failure("规则中的浏览器未安装") }
        guard candidate.appRules.allSatisfy({ AppCatalog.path(for: $0.browser) != nil }) else { throw i18n.failure("来源应用规则中的浏览器未安装") }
        config = candidate
        store.set(.browser, candidate.value)
        return i18n.t("浏览器规则已保存")
    }

    static func installed() -> Value {
        .array(BrowserInfo.catalog.compactMap { browser in
            guard let path = AppCatalog.path(for: browser.id), isInstalledApp(browser.id) else { return nil }
            return ["id": .string(browser.id), "name": .string(AppCatalog.name(for: browser.id, fallback: browser.name, path: path)),
                    "capabilities": ["clearBrowsingData": .bool(browser.clearDataAdapter != nil)]]
        })
    }

    private static var ownID: String { Bundle.main.bundleIdentifier! }

    func requestDefault() {
        for scheme in ["http", "https"] {
            NSWorkspace.shared.setDefaultApplication(at: Bundle.main.bundleURL, toOpenURLsWithScheme: scheme) { _ in }
        }
    }

    var status: Value {
        let handlers = ["http://localhost", "https://localhost"].map { URL(string: $0).flatMap(NSWorkspace.shared.urlForApplication(toOpen:)) }
        return ["active": .bool(handlers.allSatisfy { $0.flatMap { Bundle(url: $0)?.bundleIdentifier }?.lowercased() == Self.ownID.lowercased() })]
    }

    func clearBrowsingData(_ id: String, done: @escaping (Bool, String) -> Void) {
        if clearing != nil { return done(false, i18n.t("正在打开浏览器，请稍候")) }
        guard let browser = BrowserInfo.named(id), let adapter = browser.clearDataAdapter, Self.isInstalledApp(id),
              let appURL = AppCatalog.path(for: id).map(URL.init(fileURLWithPath:)) else { return done(false, i18n.t("浏览器未安装或暂不支持")) }
        guard Permissions.isAccessibilityGranted else { return done(false, i18n.t("请在通用设置中检查并开启辅助功能权限")) }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        NSWorkspace.shared.openApplication(at: appURL, configuration: configuration, completionHandler: nil)
        var attempts = 0
        clearing = Timer.scheduledTimer(withTimeInterval: 0.2, repeats: true) { [weak self] timer in
            attempts += 1
            let finish = { (ok: Bool, message: String) in
                timer.invalidate()
                self?.clearing = nil
                done(ok, i18n.t(message))
            }
            if let app = NSWorkspace.shared.frontmostApplication, app.bundleIdentifier == id {
                if adapter != .safariHistory {
                    Self.pressClearShortcut(app.processIdentifier)
                    return finish(true, "已请求打开清除窗口，请在浏览器中确认")
                }
                if Self.safariHistoryMenus.contains(where: { AXMenu.select($0, in: app.processIdentifier) }) {
                    return finish(true, "已请求打开清除窗口，请在浏览器中确认")
                }
            }
            if attempts >= 25 { finish(false, "无法打开清除窗口，请在浏览器菜单中手动打开") }
        }
    }

    private static func pressClearShortcut(_ pid: pid_t) {
        let source = CGEventSource(stateID: .combinedSessionState)
        for down in [true, false] {
            let event = CGEvent(keyboardEventSource: source, virtualKey: 51, keyDown: down)
            event?.flags = [.maskCommand, .maskShift]
            event?.postToPid(pid)
        }
    }
}

enum AXMenu {
    private static func children(_ element: AXUIElement) -> [AXUIElement] {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXChildrenAttribute as CFString, &value) == .success else { return [] }
        return value as? [AXUIElement] ?? []
    }

    private static func title(_ element: AXUIElement) -> String? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXTitleAttribute as CFString, &value) == .success else { return nil }
        return value as? String
    }

    static func select(_ path: [String], in pid: pid_t) -> Bool {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(AXUIElementCreateApplication(pid), kAXMenuBarAttribute as CFString, &value) == .success,
              let menuBar = value else { return false }
        var current = menuBar as! AXUIElement
        for (index, name) in path.enumerated() {
            let candidates = index == 0 ? children(current) : children(current).flatMap(children)
            guard let match = candidates.first(where: { title($0) == name }) else { return false }
            current = match
        }
        var enabled: CFTypeRef?
        AXUIElementCopyAttributeValue(current, kAXEnabledAttribute as CFString, &enabled)
        guard enabled as? Bool != false else { return false }
        return AXUIElementPerformAction(current, kAXPressAction as CFString) == .success
    }
}
