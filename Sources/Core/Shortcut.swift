import Foundation

enum Modifier: String, CaseIterable {
    case ctrl, alt, cmd, shift
}

struct Shortcut: Hashable {
    let key: String
    let mods: [Modifier]

    static let sleep = Shortcut(key: "L", mods: [.cmd])
    static let defaultPopup = Shortcut(key: "V", mods: [.cmd, .shift])

    private static let aliases: [String: String] = [
        "LEFT": "left", "RIGHT": "right", "UP": "up", "DOWN": "down",
        "ARROWLEFT": "left", "ARROWRIGHT": "right", "ARROWUP": "up", "ARROWDOWN": "down",
        "←": "left", "→": "right", "↑": "up", "↓": "down",
        "ENTER": "return", "RETURN": "return", "↩": "return",
    ]
    private static let namedKeys: Set<String> = ["left", "right", "up", "down", "return", "=", "-"]

    var signature: String { (mods.map(\.rawValue) + [key]).joined(separator: "+") }

    var value: Value { ["key": .string(key), "mods": .array(mods.map { .string($0.rawValue) })] }

    static func parse(_ value: Value) throws -> Shortcut? {
        guard value.isTable, let rawKey = value["key"].string, value["mods"].isTable else { throw Failure("快捷键格式无效") }
        let upper = asciiUppercased(rawKey)
        let key = aliases[upper] ?? upper
        if key.isEmpty { return nil }
        guard isLetterOrDigit(key) || namedKeys.contains(key) else { throw Failure("快捷键支持字母、数字、方向键、Return、= 或 -") }
        var flags = Set<Modifier>()
        for item in value["mods"].elements {
            guard let modifier = item.string.flatMap(Modifier.init(rawValue:)) else { throw Failure("未知修饰键") }
            flags.insert(modifier)
        }
        guard !flags.isDisjoint(with: [.ctrl, .alt, .cmd]) else { throw Failure("至少选择 Control、Option 或 Command") }
        return Shortcut(key: key, mods: Modifier.allCases.filter(flags.contains))
    }

    private static func asciiUppercased(_ text: String) -> String {
        String(String.UnicodeScalarView(text.unicodeScalars.map { ("a"..."z").contains($0) ? Unicode.Scalar($0.value - 32)! : $0 }))
    }

    private static func isLetterOrDigit(_ key: String) -> Bool {
        guard key.unicodeScalars.count == 1, let scalar = key.unicodeScalars.first else { return false }
        return ("A"..."Z").contains(scalar) || ("0"..."9").contains(scalar)
    }
}

struct WindowsConfig: Equatable {
    var enabled: Bool
    var shortcuts: [WindowAction: Shortcut]

    static let defaults = WindowsConfig(enabled: false, shortcuts: [:])

    static func parse(_ value: Value) throws -> WindowsConfig {
        guard let enabled = value["enabled"].bool, let fields = value["shortcuts"].fields else { throw Failure("设置格式无效") }
        var shortcuts: [WindowAction: Shortcut] = [:]
        var used = Set<String>()
        for action in WindowAction.allCases {
            guard let item = fields[action.rawValue], item.isTruthy, let shortcut = try Shortcut.parse(item) else { continue }
            guard used.insert(shortcut.signature).inserted else { throw Failure("不同操作不能使用相同快捷键") }
            shortcuts[action] = shortcut
        }
        return WindowsConfig(enabled: enabled, shortcuts: shortcuts)
    }

    var value: Value {
        ["enabled": .bool(enabled), "shortcuts": .object(Dictionary(uniqueKeysWithValues: shortcuts.map { ($0.key.rawValue, $0.value.value) }))]
    }
}
