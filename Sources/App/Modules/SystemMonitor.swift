import AppKit
import SystemConfiguration

final class SystemMonitor: NSObject, NSMenuDelegate {
    private(set) var config: SystemConfig
    private let store: Store
    private var meter = NetworkMeter()
    private var cpuPrevious: CPUTicks?
    private var lunar = "N/A"
    private var timer: Timer?
    private var interval: TimeInterval?
    private var paused = false
    private var locked = false
    private var drawn: String?
    private var statusItem: NSStatusItem?
    private var observers: [(NotificationCenter, NSObjectProtocol)] = []
    var openSettings: () -> Void = {}

    private static let prefixes = ["CPU": "cpu", "MEM": "memory", "Disk": "disk", "LAN": "ipv4", "IPv6": "ipv6", "Date": "date", "Lunar": "lunar"]
    private static let labels = ["cpu": "CPU 使用率", "memory": "内存使用率", "disk": "磁盘使用率", "ipv4": "局域网 IPv4", "ipv6": "IPv6 地址",
                                 "date": "公历与星期", "lunar": "农历"]

    init(store: Store) {
        self.store = store
        config = (try? SystemConfig.parse(store.get(.system))) ?? .defaults
        super.init()
    }

    func start() {
        cpuPrevious = Self.cpuTicks()?.overall
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.autosaveName = "NivletSystemInfo"
        item.button?.title = "▲ — / ▼ —"
        let menu = NSMenu()
        menu.delegate = self
        item.menu = menu
        statusItem = item
        refreshTooltip()
        draw()
        scan()
        schedule()
        watchPower()
    }

    func refreshTooltip() {
        statusItem?.button?.toolTip = i18n.t("Nivlet 系统信息")
    }

    func validate(_ value: Value) throws -> SystemConfig {
        do { return try SystemConfig.parse(value) } catch { throw UserMessage(i18n.message(error)) }
    }

    func save(_ value: Value) throws -> String {
        config = try validate(value)
        store.set(.system, config.value)
        draw()
        if timer != nil { schedule() }
        return i18n.t("系统信息设置已保存")
    }

    private static func cpuTicks() -> (overall: CPUTicks, cores: Int)? {
        var count: natural_t = 0
        var info: processor_info_array_t?
        var infoCount: mach_msg_type_number_t = 0
        guard host_processor_info(mach_host_self(), PROCESSOR_CPU_LOAD_INFO, &count, &info, &infoCount) == KERN_SUCCESS, let info else { return nil }
        defer { vm_deallocate(mach_task_self_, vm_address_t(bitPattern: info), vm_size_t(Int(infoCount) * MemoryLayout<integer_t>.stride)) }
        var user = 0.0, system = 0.0, idle = 0.0, nice = 0.0
        for core in 0..<Int(count) {
            let base = core * Int(CPU_STATE_MAX)
            user += Double(info[base + Int(CPU_STATE_USER)])
            system += Double(info[base + Int(CPU_STATE_SYSTEM)])
            idle += Double(info[base + Int(CPU_STATE_IDLE)])
            nice += Double(info[base + Int(CPU_STATE_NICE)])
        }
        return (CPUTicks(active: user + nice + system, total: user + nice + system + idle), Int(count))
    }

    private static func memory() -> (used: Double, total: Double)? {
        var total: UInt64 = 0
        var size = MemoryLayout<UInt64>.size
        guard sysctlbyname("hw.memsize", &total, &size, nil, 0) == 0, total > 0 else { return nil }
        var stats = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &stats) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &count) }
        }
        guard result == KERN_SUCCESS else { return nil }
        let free = Double(UInt64(stats.external_page_count) + UInt64(stats.free_count)) * Double(vm_kernel_page_size)
        return (max(0, Double(total) - free), Double(total))
    }

    private static func disk() -> (available: Double, total: Double)? {
        for path in ["/System/Volumes/Data", "/"] {
            guard let values = try? URL(fileURLWithPath: path).resourceValues(forKeys: [.volumeTotalCapacityKey, .volumeAvailableCapacityKey]),
                  let total = values.volumeTotalCapacity, total > 0, let available = values.volumeAvailableCapacity else { continue }
            return (Double(available), Double(total))
        }
        return nil
    }

    private static func interfaceCounters() -> [String: InterfaceCounters] {
        var mib: [Int32] = [CTL_NET, PF_ROUTE, 0, AF_UNSPEC, NET_RT_IFLIST2, 0]
        var size = 0
        guard sysctl(&mib, 6, nil, &size, nil, 0) == 0, size > 0 else { return [:] }
        var buffer = [UInt8](repeating: 0, count: size)
        guard sysctl(&mib, 6, &buffer, &size, nil, 0) == 0 else { return [:] }
        var result: [String: InterfaceCounters] = [:]
        buffer.withUnsafeBytes { raw in
            var offset = 0
            while offset + MemoryLayout<rt_msghdr>.size <= size {
                let header = raw.load(fromByteOffset: offset, as: rt_msghdr.self)
                let length = Int(header.rtm_msglen)
                if length == 0 || offset + length > size { break }
                if Int32(header.rtm_type) == RTM_IFINFO2 && length >= MemoryLayout<if_msghdr2>.size {
                    let info = raw.loadUnaligned(fromByteOffset: offset, as: if_msghdr2.self)
                    var name = [CChar](repeating: 0, count: Int(IF_NAMESIZE))
                    if if_indextoname(UInt32(info.ifm_index), &name) != nil {
                        result[String(cString: name)] = InterfaceCounters(rx: info.ifm_data.ifi_ibytes, tx: info.ifm_data.ifi_obytes)
                    }
                }
                offset += length
            }
        }
        return result
    }

    private static func dynamicStore(_ key: String) -> [String: Any]? {
        guard let store = SCDynamicStoreCreate(nil, "Nivlet" as CFString, nil, nil) else { return nil }
        return SCDynamicStoreCopyValue(store, key as CFString) as? [String: Any]
    }

    private static func primaryInterface() -> String? {
        (dynamicStore("State:/Network/Global/IPv4")?["PrimaryInterface"] ?? dynamicStore("State:/Network/Global/IPv6")?["PrimaryInterface"]) as? String
    }

    private func scan() {
        let primary = Self.primaryInterface()
        meter.accept(Self.interfaceCounters(), primary: primary, now: Date().timeIntervalSince1970)
        lunar = SystemReadings.lunar(Date())
        draw()
    }

    private func readings() -> [(title: String, copy: String?)] {
        var items: [(String, String?)] = []
        if let cpu = Self.cpuTicks() {
            let percentage = SystemReadings.cpuPercentage(previous: cpuPrevious, current: cpu.overall)
            cpuPrevious = cpu.overall
            items.append((percentage.map { String(format: "CPU: %.0f%% / %d Core", $0, cpu.cores) } ?? "CPU: N/A", nil))
        }
        if let memory = Self.memory() {
            items.append((String(format: "MEM: %.0f%% / %.0f GB", memory.used / memory.total * 100, memory.total / 1_073_741_824), nil))
        }
        if let disk = Self.disk() {
            items.append((String(format: "Disk: %.0f%% / %.0f GB", 100 * (1 - disk.available / disk.total), disk.total / 1_073_741_824), nil))
        } else {
            items.append(("Disk: N/A", nil))
        }
        if let interface = Self.primaryInterface() {
            for (kind, label) in [("IPv4", "LAN"), ("IPv6", "IPv6")] {
                let addresses = Self.dynamicStore("State:/Network/Interface/\(interface)/\(kind)")?["Addresses"] as? [String] ?? []
                items += addresses.map { ("\(label): \($0)", $0) }
            }
        }
        let weekdays = ["周日", "周一", "周二", "周三", "周四", "周五", "周六"].map(i18n.t)
        let now = Date()
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        items.append(("Date: " + formatter.string(from: now) + " " + weekdays[Calendar.current.component(.weekday, from: now) - 1], "date"))
        items.append(("Lunar: " + lunar, lunar))
        return items
    }

    private static func split(_ title: String) -> (field: String, value: String)? {
        guard let range = title.range(of: ": "), let field = prefixes[String(title[..<range.lowerBound])] else { return nil }
        return (field, String(title[range.upperBound...]))
    }

    func snapshot() -> Value {
        // The timer slows to 60 s while the menu bar hides network speed, too slow for the settings page.
        if config.shown["network"] != true { scan() }
        var values: [String: String] = [:]
        for item in readings() {
            guard let (field, value) = Self.split(item.title) else { continue }
            values[field] = values[field].map { $0 + "\n" + value } ?? value
        }
        values["network"] = meter.display(now: Date().timeIntervalSince1970)
        var result: [String: Value] = [:]
        for field in SystemConfig.fields { result[field] = .string(values[field] ?? "N/A") }
        return .object(result)
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        menu.autoenablesItems = false
        var shown = 0
        for item in readings() {
            guard let (field, value) = Self.split(item.title), config.shown[field] == true else { continue }
            let text = field == "cpu" ? value.replacingOccurrences(of: #"(\d+) Core"#, with: "$1 " + i18n.t("核心"), options: .regularExpression) : value
            let title = i18n.t(Self.labels[field]!) + ": " + text
            if let copy = item.copy {
                menu.addItem(ClosureMenuItem(title: title) {
                    let pasteboard = NSPasteboard.general
                    pasteboard.clearContents()
                    if copy == "date" {
                        let formatter = DateFormatter()
                        formatter.locale = Locale(identifier: "en_US_POSIX")
                        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
                        pasteboard.setString(formatter.string(from: Date()), forType: .string)
                    } else {
                        pasteboard.setString(copy, forType: .string)
                    }
                })
            } else {
                let disabled = NSMenuItem(title: title, action: nil, keyEquivalent: "")
                disabled.isEnabled = false
                menu.addItem(disabled)
            }
            shown += 1
        }
        if shown == 0 {
            let empty = NSMenuItem(title: i18n.t("未选择显示信息"), action: nil, keyEquivalent: "")
            empty.isEnabled = false
            menu.addItem(empty)
        }
        menu.addItem(.separator())
        menu.addItem(ClosureMenuItem(title: i18n.t("系统信息设置…")) { [weak self] in self?.openSettings() })
    }

    private func draw(force: Bool = false) {
        guard let button = statusItem?.button else { return }
        guard config.shown["network"] == true else {
            drawn = nil
            button.image = nil
            button.title = "ⓘ"
            return
        }
        let text = "▲ " + SystemReadings.speed(meter.tx) + "\n▼ " + SystemReadings.speed(meter.rx)
        if text == drawn && !force { return }
        drawn = text
        let attributes: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 9), .foregroundColor: NSColor.black]
        let width = ceil((text as NSString).boundingRect(with: NSSize(width: 90, height: 22), options: .usesLineFragmentOrigin, attributes: attributes).width) + 2
        let image = NSImage(size: NSSize(width: width, height: 22), flipped: true) { _ in
            (text as NSString).draw(in: NSRect(x: 0, y: 0, width: width, height: 22), withAttributes: attributes)
            return true
        }
        image.isTemplate = true
        button.title = ""
        button.image = image
    }

    private func schedule() {
        guard !paused else { return }
        let next: TimeInterval = config.shown["network"] == true ? 2 : 60
        if timer != nil && interval == next { return }
        timer?.invalidate()
        interval = next
        timer = Timer.scheduledTimer(withTimeInterval: next, repeats: true) { [weak self] _ in self?.scan() }
    }

    private func pause() {
        paused = true
        timer?.invalidate()
        timer = nil
    }

    private func resume() {
        guard paused else { return }
        paused = false
        interval = nil
        scan()
        schedule()
    }

    private func watchPower() {
        let workspace = NSWorkspace.shared.notificationCenter
        let distributed = DistributedNotificationCenter.default()
        let events: [(NotificationCenter, Notification.Name, () -> Void)] = [
            (workspace, NSWorkspace.screensDidSleepNotification, { [weak self] in self?.pause() }),
            (workspace, NSWorkspace.willSleepNotification, { [weak self] in self?.pause() }),
            (workspace, NSWorkspace.screensDidWakeNotification, { [weak self] in if self?.locked == false { self?.resume() } }),
            (workspace, NSWorkspace.didWakeNotification, { [weak self] in self?.resume() }),
            (distributed, Notification.Name("com.apple.screenIsLocked"), { [weak self] in self?.pause(); self?.locked = true }),
            (distributed, Notification.Name("com.apple.screenIsUnlocked"), { [weak self] in self?.resume(); self?.locked = false }),
        ]
        observers = events.map { center, name, handler in
            (center, center.addObserver(forName: name, object: nil, queue: .main) { _ in handler() })
        }
    }
}
