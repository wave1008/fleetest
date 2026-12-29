// JSONValue.swift
// `stub` の加工・`fake`・`receivedRequests` で読み書きする JSON。fleetest 独自(Shirates に無い)。
// 無い項目を読む・無い項目へ代入する・型が違う、は黙って通さず `ServerStandInProblem` へ知らせる(綴りの誤りが誤った緑になる)。
// 数は元の綴りのまま持つ = 触らない項目は 19.90 も大きな整数も変わらずに戻る。

import Foundation
import FTCore

public struct JSONValue: Equatable, Sendable {
    enum Storage: Equatable, Sendable {
        case object([(key: String, value: JSONValue)])
        case array([JSONValue])
        case string(String)
        /// 元の綴り
        case number(String)
        case bool(Bool)
        case null
        /// 無い項目。中身は読んだ位置(`items[0].stock`)
        case missing(String)

        static func == (left: Storage, right: Storage) -> Bool {
            switch (left, right) {
            case (.object(let a), .object(let b)):
                func covers(_ a: [(key: String, value: JSONValue)], _ b: [(key: String, value: JSONValue)]) -> Bool {
                    a.allSatisfy { entry in b.contains { $0.key == entry.key && $0.value == entry.value } }
                }
                guard a.count == b.count, covers(a, b) else { return false }
                // 同じ名前が2つある JSON だけ逆向きも見る(いつも見ると入れ子の段ごとに2倍になる)
                return Set(a.map(\.key)).count == a.count || covers(b, a)
            case (.array(let a), .array(let b)): return a == b
            case (.string(let a), .string(let b)): return a == b
            case (.number(let a), .number(let b)): 
                if a == b { return true }
                guard let a = Decimal(string: a), let b = Decimal(string: b) else { return false }  // 範囲の外は両方 nil
                return a == b
            case (.bool(let a), .bool(let b)): return a == b
            case (.null, .null), (.missing, .missing): return true
            default: return false
            }
        }
    }

    var storage: Storage
    /// 失敗の文に出す位置
    var path: String

    init(_ storage: Storage, path: String = "") { self.storage = storage; self.path = path }

    /// 無い項目との比較は常に false で済ませず失敗にする(書き間違えた項目名が `!=` や if で黙って通る)
    public static func == (left: JSONValue, right: JSONValue) -> Bool {
        for value in [left, right] where !value.exists { _ = value.wrong("a value", 0) }
        return left.storage == right.storage
    }

    public static let null = JSONValue(.null)

    /// Swift の値(数・文字列・真偽・配列・辞書・`Encodable`・nil)から作る
    public init(_ value: Any) { self = Self.convert(value) }

    // MARK: 読む

    /// 項目。無い項目は `exists` が false の値を返し、その中身を読むとシナリオの失敗になる。
    /// 代入は既にある項目だけ(新しい項目は `add`)
    public subscript(key: String) -> JSONValue {
        get {
            let position = path.isEmpty ? key : "\(path).\(key)"
            guard case .object(let entries) = storage, let found = entries.last(where: { $0.key == key }) else {
                return JSONValue(.missing(missingReason(position)), path: position)
            }
            return JSONValue(found.value.storage, path: position)
        }
        set {
            guard case .object(var entries) = storage, let index = entries.lastIndex(where: { $0.key == key }) else {
                ServerStandInProblem.report("cannot set json[\"\(key)\"]: " + missingReason(path.isEmpty ? key : "\(path).\(key)")
                                            + "; to add a new key, use add(\"\(key)\", value)")
                return
            }
            entries[index].value = newValue
            storage = .object(entries)
        }
    }

    public subscript(index: Int) -> JSONValue {
        get {
            let position = "\(path)[\(index)]"
            guard case .array(let items) = storage, items.indices.contains(index) else {
                return JSONValue(.missing(missingReason(position)), path: position)
            }
            return JSONValue(items[index].storage, path: position)
        }
        set {
            guard case .array(var items) = storage, items.indices.contains(index) else {
                ServerStandInProblem.report("cannot set json\(path)[\(index)]: " + missingReason("\(path)[\(index)]"))
                return
            }
            items[index] = newValue
            storage = .array(items)
        }
    }

    public var exists: Bool { if case .missing = storage { return false } else { return true } }
    /// 値が JSON の null か。項目が無いのは null ではない(シナリオの失敗。有無は `exists`)
    public var isNull: Bool {
        if !exists { return wrong("a value", false) }
        return storage == .null
    }

    public var string: String {
        if case .string(let value) = storage { return value }
        return wrong("a string", "")
    }
    public var int: Int {
        if case .number(let text) = storage {
            if let value = Int(text) { return value }
            if let value = Double(text), value.rounded() == value, let exact = Int(exactly: value) { return exact }
        }
        return wrong("an integer", 0)
    }
    public var double: Double {
        if case .number(let text) = storage, let value = Double(text) { return value }
        return wrong("a number", 0)
    }
    public var bool: Bool {
        if case .bool(let value) = storage { return value }
        return wrong("true or false", false)
    }
    public var array: [JSONValue] {
        if case .array(let items) = storage {
            return items.enumerated().map { JSONValue($0.element.storage, path: "\(path)[\($0.offset)]") }
        }
        return wrong("an array", [])
    }
    /// 配列の要素数・オブジェクトの項目数
    public var count: Int {
        switch storage {
        case .array(let items): return items.count
        case .object(let entries): return entries.count
        default: return wrong("an array or an object", 0)
        }
    }
    /// オブジェクトの項目名(元の並び)
    public var keys: [String] {
        if case .object(let entries) = storage { return entries.map(\.key) }
        return wrong("an object", [])
    }

    // MARK: 書く

    /// 項目を足す(既にあれば書き換える)
    public mutating func add(_ key: String, _ value: Any) {
        guard case .object(var entries) = storage else { _ = wrong("an object", 0); return }
        let made = JSONValue(value)
        if let index = entries.lastIndex(where: { $0.key == key }) { entries[index].value = made } else { entries.append((key, made)) }
        storage = .object(entries)
    }

    /// 配列の末尾に足す
    public mutating func append(_ value: Any) {
        guard case .array(let items) = storage else { _ = wrong("an array", 0); return }
        storage = .array(items + [JSONValue(value)])
    }

    /// 項目を消す
    public mutating func remove(_ key: String) {
        guard case .object(let entries) = storage, entries.contains(where: { $0.key == key }) else {
            ServerStandInProblem.report("cannot remove json[\"\(key)\"]: " + missingReason(path.isEmpty ? key : "\(path).\(key)"))
            return
        }
        storage = .object(entries.filter { $0.key != key })
    }

    // MARK: 失敗の文

    private func missingReason(_ position: String) -> String {
        switch storage {
        case .missing(let reason): return reason
        case .object(let entries):
            let shown = entries.prefix(20).map(\.key).joined(separator: ", ")
            return "\"\(position)\" does not exist (\(entries.isEmpty ? "the object is empty" : "keys here: \(shown)"))"
        case .array(let items): return "\"\(position)\" does not exist (an array of \(items.count))"
        default: return "\"\(position)\" does not exist (\"\(path.isEmpty ? "the body" : path)\" is \(kind))"
        }
    }

    private var kind: String {
        switch storage {
        case .object: return "an object"
        case .array: return "an array"
        case .string: return "a string"
        case .number: return "a number"
        case .bool: return "true or false"
        case .null: return "null"
        case .missing: return "missing"
        }
    }

    private func wrong<Value>(_ expected: String, _ fallback: Value) -> Value {
        if case .missing(let reason) = storage { ServerStandInProblem.report("json: " + reason) }
        else { ServerStandInProblem.report("json: \"\(path.isEmpty ? "the body" : path)\" is \(kind), not \(expected)") }
        return fallback
    }

    // MARK: 変換

    private static func convert(_ value: Any) -> JSONValue {
        switch value {
        case let value as JSONValue: return JSONValue(value.storage)
        case let value as String: return JSONValue(.string(value))
        case is NSNull: return .null
        case let value as NSNumber:  // Swift の数・真偽もここへ来る
            return CFGetTypeID(value) == CFBooleanGetTypeID() ? JSONValue(.bool(value.boolValue)) : number(value.stringValue)
        case let value as Bool: return JSONValue(.bool(value))
        case let value as any BinaryInteger: return JSONValue(.number("\(value)"))
        case let value as Decimal: return JSONValue(.number("\(value)"))
        case let value as any BinaryFloatingPoint: return number("\(value)")
        case let value as [String: Any]:
            return JSONValue(.object(value.sorted { $0.key < $1.key }.map { ($0.key, convert($0.value)) }))
        case let value as [Any]: return JSONValue(.array(value.map(convert)))
        default: break
        }
        let mirror = Mirror(reflecting: value)
        if mirror.displayStyle == .optional { return mirror.children.first.map { convert($0.value) } ?? .null }
        if let value = value as? any Encodable, let data = try? JSONEncoder().encode(value),
           let text = String(data: data, encoding: .utf8), let parsed = parse(text) { return parsed }
        ServerStandInProblem.report("cannot turn a \(type(of: value)) into JSON (use numbers, strings, Bool, arrays, dictionaries or Codable types)")
        return .null
    }

    /// nan・inf は JSON に無い
    private static func number(_ text: String) -> JSONValue {
        guard Double(text)?.isFinite == true else {
            ServerStandInProblem.report("JSON cannot hold the number \(text)")
            return .null
        }
        return JSONValue(.number(text))
    }

    /// JSON の文字列
    public var text: String {
        switch storage {
        case .object(let entries):
            return "{" + entries.map { Self.quote($0.key) + ":" + $0.value.text }.joined(separator: ",") + "}"
        case .array(let items): return "[" + items.map(\.text).joined(separator: ",") + "]"
        case .string(let value): return Self.quote(value)
        case .number(let value): return value
        case .bool(let value): return value ? "true" : "false"
        case .null: return "null"
        case .missing:
            _ = wrong("a value", 0)
            return "null"
        }
    }

    private static func quote(_ text: String) -> String {
        var result = "\""
        for scalar in text.unicodeScalars {
            switch scalar {
            case "\"": result += "\\\""
            case "\\": result += "\\\\"
            case "\n": result += "\\n"
            case "\r": result += "\\r"
            case "\t": result += "\\t"
            case _ where scalar.value < 0x20: result += String(format: "\\u%04x", scalar.value)
            default: result.unicodeScalars.append(scalar)
            }
        }
        return result + "\""
    }

    /// nil = JSON ではない
    static func parse(_ text: String) -> JSONValue? {
        var parser = Parser(Array(text.utf8))
        return parser.document()
    }

    /// 三項演算子の失敗側は `.none` と書く: `nil` は JSONValue の null と解釈され、壊れた JSON が null として通る
    private struct Parser {
        /// 入れ子の上限(段)。再帰で読むので、壊れた入力でスタックを使い切らないため(JSONSerialization の上限と同じ 512)
        static let depthLimit = 512
        let bytes: [UInt8]
        var index = 0
        init(_ bytes: [UInt8]) { self.bytes = bytes }

        mutating func document() -> JSONValue? {
            guard let value = value(0) else { return nil }
            skipSpace()
            return index == bytes.count ? value : .none
        }

        private mutating func skipSpace() {
            while index < bytes.count, [0x20, 0x09, 0x0A, 0x0D].contains(bytes[index]) { index += 1 }
        }
        private mutating func take(_ character: Character) -> Bool {
            skipSpace()
            guard index < bytes.count, bytes[index] == character.asciiValue else { return false }
            index += 1
            return true
        }
        private mutating func word(_ text: String) -> Bool {
            guard bytes[index...].starts(with: text.utf8) else { return false }
            index += text.utf8.count
            return true
        }

        private mutating func value(_ depth: Int) -> JSONValue? {
            skipSpace()
            guard index < bytes.count, depth < Self.depthLimit else { return nil }
            switch bytes[index] {
            case UInt8(ascii: "{"):
                index += 1
                var entries: [(key: String, value: JSONValue)] = []
                if take("}") { return JSONValue(.object([])) }
                repeat {
                    skipSpace()
                    guard let key = string(), take(":"), let value = value(depth + 1) else { return nil }
                    entries.append((key, value))
                } while take(",")
                return take("}") ? JSONValue(.object(entries)) : .none
            case UInt8(ascii: "["):
                index += 1
                var items: [JSONValue] = []
                if take("]") { return JSONValue(.array([])) }
                repeat {
                    guard let value = value(depth + 1) else { return nil }
                    items.append(value)
                } while take(",")
                return take("]") ? JSONValue(.array(items)) : .none
            case UInt8(ascii: "\""): return string().map { JSONValue(.string($0)) }
            case UInt8(ascii: "t"): return word("true") ? JSONValue(.bool(true)) : .none
            case UInt8(ascii: "f"): return word("false") ? JSONValue(.bool(false)) : .none
            case UInt8(ascii: "n"): return word("null") ? .null : .none
            default:
                let start = index
                while index < bytes.count, "+-0123456789.eE".utf8.contains(bytes[index]) { index += 1 }
                let text = String(decoding: bytes[start..<index], as: UTF8.self)
                return Double(text) != nil ? JSONValue(.number(text)) : .none
            }
        }

        private mutating func string() -> String? {
            guard index < bytes.count, bytes[index] == UInt8(ascii: "\"") else { return nil }
            let start = index
            index += 1
            var hasEscape = false
            while index < bytes.count, bytes[index] != UInt8(ascii: "\"") {
                if bytes[index] == UInt8(ascii: "\\") { hasEscape = true; index += 1 }
                index += 1
            }
            guard index < bytes.count else { return nil }
            index += 1
            if !hasEscape { return String(bytes: bytes[(start + 1)..<(index - 1)], encoding: .utf8) }
            return (try? JSONSerialization.jsonObject(with: Data(bytes[start..<index]), options: [.fragmentsAllowed])) as? String
        }
    }
}

extension JSONValue: ExpressibleByStringLiteral, ExpressibleByIntegerLiteral, ExpressibleByFloatLiteral, ExpressibleByBooleanLiteral,
                     ExpressibleByNilLiteral, ExpressibleByArrayLiteral, ExpressibleByDictionaryLiteral {
    public init(stringLiteral value: String) { self.init(.string(value)) }
    public init(integerLiteral value: Int) { self.init(.number("\(value)")) }
    public init(floatLiteral value: Double) { self.init(.number("\(value)")) }
    public init(booleanLiteral value: Bool) { self.init(.bool(value)) }
    public init(nilLiteral: ()) { self.init(.null) }
    public init(arrayLiteral elements: JSONValue...) { self.init(.array(elements)) }
    public init(dictionaryLiteral elements: (String, JSONValue)...) { self.init(.object(elements.map { (key: $0.0, value: $0.1) })) }
}

extension JSONValue: CustomStringConvertible {
    /// 無い項目の埋め込みは失敗にする(`text` が報告する)
    public var description: String { text }
}
