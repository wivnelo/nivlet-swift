import AppKit

final class CaptureService {
    private(set) var config: CaptureConfig
    private(set) var permission: Bool?
    private let store: Store
    private let shortcuts: ShortcutBook
    private let hotkeys = HotkeyGroup()
    private let feedback = Feedback(style: .capture, duration: 1.6)
    private var helper: Process?
    private var input: FileHandle?
    private var buffer = Data()
    private var ready = false
    private var queue: [Value] = []
    private var users = Set<String>()
    private var permissionWaiters: [(Bool?) -> Void] = []
    private var permissionQuery: ((Bool) -> Void)?
    private var checking = false
    var handlers: [String: (Value) -> Void] = [:]
    var onCopied: () -> Void = {}
    var onPermission: () -> Void = {}
    var appearance: () -> String = { "system" }
    var translatePrefs: () -> Value = { ["enabled": false] }

    private static let strings: [String: String] = [
        "rect": "矩形", "arrow": "箭头", "pen": "画笔", "text": "文字", "mosaic": "马赛克", "undo": "撤销", "redo": "重做", "save": "保存", "cancel": "取消",
        "copy": "复制", "pixelate": "像素化", "blackout": "涂黑", "copyColorHint": "C 复制颜色", "ocr": "识别文字", "qr": "识别二维码",
        "recognizing": "正在识别…", "preparing": "首次使用需要准备识别模型，请稍候…", "ocrTitle": "识别到的文字", "qrTitle": "二维码",
        "noText": "没有识别到文字", "noCode": "没有找到二维码", "recognizeFailed": "识别失败，请重试", "copyClose": "复制并关闭", "openLink": "打开链接",
        "close": "关闭", "joinLines": "合并为一行", "copied": "已复制", "pin": "钉到桌面", "opacity": "透明度", "actualSize": "原始大小",
        "closeAllPins": "关闭全部贴图", "translating": "正在翻译…", "translateFailed": "翻译失败，请重试", "pairUnsupported": "系统翻译不支持这两种语言",
        "openLanguageSettings": "打开语言设置", "replaceSource": "替换原文", "copySource": "复制原文", "copyTranslation": "复制译文", "pinCard": "钉住",
        "translateTruncated": "内容较长，只翻译了前面一部分。", "needsMacOS15": "翻译需要 macOS 15 或更高版本", "translateAction": "翻译",
    ]

    init(store: Store, shortcuts: ShortcutBook) {
        self.store = store
        self.shortcuts = shortcuts
        config = (try? CaptureConfig.parse(store.get(.capture))) ?? .defaults
    }

    func start() {
        if let message = apply(config) { Alert.show(message) }
    }

    func stop() {
        hotkeys.clear()
        stopHelper()
    }

    private static let helper = Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/capture-helper")

    private var isRunning: Bool { helper?.isRunning == true }

    @discardableResult
    private func send(_ command: Value) -> Bool {
        guard isRunning, let input else { return false }
        let line = command.json()
        input.write(Data((line + "\n").utf8))
        return true
    }

    private func sendConfig() {
        send(["cmd": "config", "saveDirectory": .string(config.saveDirectory), "format": .string(config.format), "snapWindows": .bool(config.snapWindows),
              "loupe": .bool(config.loupe), "strings": .object(Self.strings.mapValues { .string(i18n.t($0)) }), "appearance": .string(appearance()),
              "language": .string(i18n.language), "translate": translatePrefs()])
    }

    private func handle(_ event: Value) {
        switch event["event"].string {
        case "ready":
            ready = true
            if let granted = event["permission"].bool { permission = granted }
            sendConfig()
            let queued = queue
            queue = []
            queued.forEach { send($0) }
        case "copied", "textCopied":
            onCopied()
        case "saved":
            feedback.show(i18n.t("截图已保存：") + (event["path"].string.map { ($0 as NSString).lastPathComponent } ?? ""))
        case "color":
            onCopied()
            feedback.show(i18n.t("已复制颜色 ") + (event["value"].string ?? event["value"].json()))
        case "permissionStatus":
            let query = permissionQuery
            permissionQuery = nil
            query?(event["granted"] == true)
        case "recognitionError":
            NSLog("Nivlet capture recognition error: %@", event["detail"].string ?? "")
        case let kind? where handlers[kind] != nil:
            handlers[kind]!(event)
        case "pinned", "pinnedCapture":
            break
        case "permission":
            permission = false
            feedback.show(i18n.t("截图需要屏幕录制权限。请在系统设置中允许 Nivlet，然后再按一次快捷键。"))
            onPermission()
        case "error":
            let messages = ["save": "截图保存失败，请检查保存位置", "copy": "截图复制失败，请重试", "capture": "截屏失败，请重试", "noImage": "剪贴板里没有图片"]
            feedback.show(i18n.t(messages[event["message"].string ?? ""] ?? "截图失败，请重试"))
        default:
            break
        }
    }

    private func receive(_ data: Data) {
        buffer.append(data)
        while let newline = buffer.firstIndex(of: 0x0A) {
            let line = buffer[buffer.startIndex..<newline]
            buffer.removeSubrange(buffer.startIndex...newline)
            if let event = try? Value(json: Data(line)), event.isTable { handle(event) }
        }
    }

    private func startHelper() -> String? {
        if isRunning { return nil }
        let executable = Self.helper
        guard FileManager.default.isExecutableFile(atPath: executable.path) else { return i18n.t("截图组件缺失，请重新安装 Nivlet") }
        ready = false
        buffer = Data()
        let process = Process()
        process.executableURL = executable
        process.arguments = ["--capture-helper"]
        let stdin = Pipe(), stdout = Pipe()
        process.standardInput = stdin
        process.standardOutput = stdout
        stdout.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            DispatchQueue.main.async { if !data.isEmpty { self?.receive(data) } }
        }
        process.terminationHandler = { [weak self] finished in
            DispatchQueue.main.async {
                guard let self, self.helper === finished else { return }
                self.helper = nil
                self.ready = false
            }
        }
        do { try process.run() } catch { return i18n.t("无法启动截图组件") }
        helper = process
        input = stdin.fileHandleForWriting
        return nil
    }

    private func stopHelper() {
        let process = helper
        helper = nil
        ready = false
        queue = []
        guard let process, process.isRunning else { return }
        input?.write(Data(#"{"cmd":"quit"}"#.utf8 + [0x0A]))
        try? input?.close()
        input = nil
    }

    func refreshConfig() {
        if isRunning && ready { sendConfig() }
    }

    func dispatch(_ command: Value) {
        if isRunning && ready {
            sendConfig()
            send(command)
            return
        }
        queue.append(command)
        if let message = startHelper() {
            queue = []
            feedback.show(message)
        }
    }

    func setUser(_ name: String, active: Bool) {
        if active { users.insert(name) } else { users.remove(name) }
        if !active && !config.enabled && users.isEmpty { stopHelper() }
    }

    func trigger() { dispatch(["cmd": "capture"]) }

    func pinFile(_ path: String, size: CGSize?) throws {
        guard config.enabled else { throw i18n.failure("请先在截图页启用截图") }
        var command: [String: Value] = ["cmd": "pinFile", "path": .string(path)]
        if let size {
            command["width"] = .number(size.width)
            command["height"] = .number(size.height)
        }
        dispatch(.object(command))
    }

    func releaseBindings() {
        hotkeys.clear()
    }

    private func install(_ config: CaptureConfig) -> String? {
        guard config.enabled, let shortcut = config.shortcut else { return nil }
        if shortcuts.conflict(shortcut, for: .capture) != nil { return i18n.t("截图快捷键与其他快捷键重复") }
        if !HotkeyCenter.shared.isBindable(shortcut) { return i18n.t("截图快捷键被系统占用或无法注册") }
        return hotkeys.bind(shortcut) { [weak self] in self?.trigger() } ? nil : i18n.t("截图快捷键注册失败")
    }

    private func apply(_ config: CaptureConfig) -> String? {
        hotkeys.clear()
        if let message = install(config) {
            hotkeys.clear()
            return message
        }
        if config.enabled {
            _ = startHelper()
            if ready { sendConfig() }
        } else if users.isEmpty {
            stopHelper()
        }
        return nil
    }

    func validate(_ value: Value) throws -> CaptureConfig {
        do { return try CaptureConfig.parse(value) } catch { throw UserMessage(i18n.message(error)) }
    }

    func save(_ value: Value) throws -> String {
        let candidate = try validate(value)
        let previous = config
        config = candidate
        if let message = apply(candidate) {
            config = previous
            let restored = apply(previous) == nil
            throw UserMessage(restored ? message : message + i18n.t("；旧快捷键也无法恢复，请重新配置"))
        }
        store.set(.capture, candidate.value)
        return i18n.t("截图设置已保存")
    }

    func checkPermission(_ callback: ((Bool?) -> Void)? = nil) {
        if let callback { permissionWaiters.append(callback) }
        if checking { return }
        checking = true
        let deliver: (Bool?) -> Void = { [weak self] value in
            guard let self else { return }
            if let value { permission = value }
            checking = false
            let waiters = permissionWaiters
            permissionWaiters = []
            waiters.forEach { $0(self.permission) }
        }
        let fresh = {
            let executable = Self.helper
            let process = Process()
            process.executableURL = executable
            process.arguments = ["--permission"]
            let output = Pipe()
            process.standardOutput = output
            process.terminationHandler = { _ in
                let answer = String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
                let granted: Bool? = answer.hasPrefix("granted") ? true : answer.hasPrefix("denied") ? false : nil
                DispatchQueue.main.async { deliver(granted) }
            }
            if (try? process.run()) == nil { deliver(nil) }
        }
        if isRunning && ready {
            permissionQuery = { granted in if granted { deliver(true) } else { fresh() } }
            send(["cmd": "permissionStatus"])
        } else {
            fresh()
        }
    }

    func requestPermission(_ callback: @escaping (Bool?) -> Void) {
        CGRequestScreenCaptureAccess()
        checkPermission(callback)
    }
}
