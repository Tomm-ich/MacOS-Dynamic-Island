import Foundation

/// A piece of JSON of which nobody knows beforehand what is in it.
public enum JSONValue: Equatable, Sendable {
    case null
    case bool(Bool)
    case number(Double)
    case string(String)
    case array([JSONValue])
    case object([String: JSONValue])

    public init(_ any: Any?) {
        switch any {
        case let number as NSNumber:
            // By itself an NSNumber does not say whether it is a number, or yes and no.
            self = CFGetTypeID(number) == CFBooleanGetTypeID() ? .bool(number.boolValue) : .number(number.doubleValue)
        case let string as String: self = .string(string)
        case let array as [Any]: self = .array(array.map { JSONValue($0) })
        case let object as [String: Any]: self = .object(object.mapValues { JSONValue($0) })
        default: self = .null
        }
    }

    public init?(data: Data) {
        guard let any = try? JSONSerialization.jsonObject(with: data, options: .fragmentsAllowed) else { return nil }
        self.init(any)
    }

    private var plain: Any {
        switch self {
        case .null: return NSNull()
        case .bool(let value): return NSNumber(value: value)
        // Home Assistant wants whole numbers without a point.
        case .number(let value): return value.rounded() == value && abs(value) < 1e15 ? NSNumber(value: Int64(value)) : NSNumber(value: value)
        case .string(let value): return value
        case .array(let value): return value.map(\.plain)
        case .object(let value): return value.mapValues(\.plain)
        }
    }

    public var data: Data { (try? JSONSerialization.data(withJSONObject: plain, options: .fragmentsAllowed)) ?? Data() }
    public var text: String { String(decoding: data, as: UTF8.self) }

    /// nil when it is not there, and when it is there but empty.
    public subscript(_ key: String) -> JSONValue? {
        guard case .object(let object) = self, let value = object[key], value != .null else { return nil }
        return value
    }

    public var string: String? { if case .string(let value) = self { value } else { nil } }
    public var bool: Bool? { if case .bool(let value) = self { value } else { nil } }
    public var array: [JSONValue]? { if case .array(let value) = self { value } else { nil } }
    public var object: [String: JSONValue]? { if case .object(let value) = self { value } else { nil } }
    public var strings: [String]? { array?.compactMap(\.string) }
    /// Some integrations send their numbers as text.
    public var number: Double? {
        let value: Double? = switch self {
        case .number(let value): value
        case .string(let value): Double(value)
        default: nil
        }
        return value?.isFinite == true ? value : nil
    }
    public var int: Int? { number.flatMap { abs($0) < 1e15 ? Int($0) : nil } }
}

extension JSONValue: ExpressibleByStringLiteral, ExpressibleByBooleanLiteral, ExpressibleByFloatLiteral, ExpressibleByIntegerLiteral,
                     ExpressibleByArrayLiteral, ExpressibleByDictionaryLiteral {
    public init(stringLiteral value: String) { self = .string(value) }
    public init(booleanLiteral value: Bool) { self = .bool(value) }
    public init(floatLiteral value: Double) { self = .number(value) }
    public init(integerLiteral value: Int) { self = .number(Double(value)) }
    public init(arrayLiteral elements: JSONValue...) { self = .array(elements) }
    public init(dictionaryLiteral elements: (String, JSONValue)...) { self = .object(Dictionary(elements, uniquingKeysWith: { _, last in last })) }
}
