import Foundation

struct InterfaceCounters: Equatable {
    let rx: UInt64
    let tx: UInt64
}

struct NetworkMeter {
    private struct Sample { let interface: String; let counters: InterfaceCounters; let time: Double }

    private var previous: Sample?
    private(set) var rx: Double = 0
    private(set) var tx: Double = 0
    private(set) var ready = false
    private(set) var lastSample: Double?

    mutating func accept(_ interfaces: [String: InterfaceCounters], primary: String?, now: Double) {
        lastSample = now
        let sample = primary.flatMap { name in interfaces[name].map { Sample(interface: name, counters: $0, time: now) } }
        rx = 0
        tx = 0
        ready = false
        if let sample, let previous, previous.interface == sample.interface, now > previous.time {
            let elapsed = now - previous.time
            ready = sample.counters.rx >= previous.counters.rx && sample.counters.tx >= previous.counters.tx
            rx = Double(sample.counters.rx >= previous.counters.rx ? sample.counters.rx - previous.counters.rx : 0) / elapsed
            tx = Double(sample.counters.tx >= previous.counters.tx ? sample.counters.tx - previous.counters.tx : 0) / elapsed
        }
        previous = sample
    }

    func display(now: Double) -> String {
        guard ready, let lastSample, now - lastSample < 6 else { return "N/A" }
        return "↑ " + SystemReadings.speed(tx) + "  ↓ " + SystemReadings.speed(rx)
    }
}

struct CPUTicks {
    let active: Double
    let total: Double
}

enum SystemReadings {
    static func speed(_ bytes: Double) -> String {
        if bytes < 1024 { return String(format: "%.0f B/s", bytes) }
        if bytes < 1_048_576 { return String(format: "%.1f KB/s", bytes / 1024) }
        return String(format: "%.1f MB/s", bytes / 1_048_576)
    }

    static func cpuPercentage(previous: CPUTicks?, current: CPUTicks) -> Double? {
        guard let previous, current.total > previous.total else { return nil }
        return 100 * (current.active - previous.active) / (current.total - previous.total)
    }

    private static let months = ["正月", "二月", "三月", "四月", "五月", "六月", "七月", "八月", "九月", "十月", "冬月", "腊月"]
    private static let days = ["初一", "初二", "初三", "初四", "初五", "初六", "初七", "初八", "初九", "初十", "十一", "十二", "十三", "十四", "十五",
                               "十六", "十七", "十八", "十九", "二十", "廿一", "廿二", "廿三", "廿四", "廿五", "廿六", "廿七", "廿八", "廿九", "三十"]
    private static let stems = ["甲", "乙", "丙", "丁", "戊", "己", "庚", "辛", "壬", "癸"]
    private static let branches = ["子", "丑", "寅", "卯", "辰", "巳", "午", "未", "申", "酉", "戌", "亥"]

    static func lunar(_ date: Date) -> String {
        let calendar = Calendar(identifier: .chinese)
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        guard let year = parts.year, let month = parts.month, let day = parts.day, (1...12).contains(month), (1...30).contains(day), year >= 1 else { return "N/A" }
        return stems[(year - 1) % 10] + branches[(year - 1) % 12] + "年 " + (parts.isLeapMonth == true ? "闰" : "") + months[month - 1] + days[day - 1]
    }
}
