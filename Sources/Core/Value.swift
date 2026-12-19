import Foundation

enum Value: Equatable {
    case null
    case bool(Bool)
    case number(Double)
    case string(String)
    case array([Value])
    case object([String: Value])

    subscript(key: String) -> Value {
        if case .object(let fields) = self { return fields[key] ?? .null }
        return .null
    }

    var bool: Bool? { if case .bool(let value) = self { return value }; return nil }
    var number: Double? { if case .number(let value) = self { return value }; return nil }
    var string: String? { if case .string(let value) = self { return value }; return nil }

    var isTable: Bool {
        switch self {
        case .array, .object: return true
        default: return false
        }
    }

    var isTruthy: Bool {
        switch self {
        case .null, .bool(false): return false
        default: return true
        }
    }

    var elements: [Value] {
        if case .array(let items) = self { return items }
        return []
    }

    var fields: [String: Value]? {
        switch self {
        case .object(let fields): return fields
        case .array(let items) where items.isEmpty: return [:]
        default: return nil
        }
    }

    var list: [Value]? {
        switch self {
        case .array(let items): return items
        case .object(let fields) where fields.isEmpty: return []
        default: return nil
        }
    }
}

extension Value: ExpressibleByNilLiteral, ExpressibleByBooleanLiteral, ExpressibleByIntegerLiteral,
    ExpressibleByFloatLiteral, ExpressibleByStringLiteral, ExpressibleByArrayLiteral, ExpressibleByDictionaryLiteral {
    init(nilLiteral: ()) { self = .null }
    init(booleanLiteral value: Bool) { self = .bool(value) }
    init(integerLiteral value: Int) { self = .number(Double(value)) }
    init(floatLiteral value: Double) { self = .number(value) }
    init(stringLiteral value: String) { self = .string(value) }
    init(arrayLiteral elements: Value...) { self = .array(elements) }
    init(dictionaryLiteral elements: (String, Value)...) {
        self = .object(Dictionary(elements, uniquingKeysWith: { _, last in last }))
    }
}

extension Value {
    init(foundation object: Any?) {
        switch object {
        case nil, is NSNull: self = .null
        case let number as NSNumber:
            self = CFGetTypeID(number) == CFBooleanGetTypeID() ? .bool(number.boolValue) : .number(number.doubleValue)
        case let text as String: self = .string(text)
        case let items as [Any]: self = .array(items.map(Value.init(foundation:)))
        case let fields as [String: Any]: self = .object(fields.mapValues(Value.init(foundation:)))
        default: self = .null
        }
    }

    var foundation: Any {
        switch self {
        case .null: return NSNull()
        case .bool(let value): return value as NSNumber
        case .number(let value): return value == value.rounded() && abs(value) < 1e15 ? NSNumber(value: Int64(value)) : NSNumber(value: value)
        case .string(let value): return value
        case .array(let items): return items.map(\.foundation)
        case .object(let fields): return fields.compactMapValues { $0 == .null ? nil : $0.foundation }
        }
    }

    init(json data: Data) throws {
        self.init(foundation: try JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]))
    }

    func json(pretty: Bool = false) -> String {
        var options: JSONSerialization.WritingOptions = [.fragmentsAllowed, .sortedKeys, .withoutEscapingSlashes]
        if pretty { options.insert(.prettyPrinted) }
        let data = try! JSONSerialization.data(withJSONObject: foundation, options: options)
        return String(decoding: data, as: UTF8.self)
    }
}
