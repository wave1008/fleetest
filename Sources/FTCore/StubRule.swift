// StubRule.swift
// スタブ(`stub("GET /path", …)`)の宣言・照合・台の表。純粋(ソケット・時刻に触れない)。中継(StubProxy)と制御の口(StubControl)が使う。

import Foundation

/// `"GET /api/v1/orders*"` を読んだもの。
public struct StubEndpoint: Codable, Sendable, Equatable {
    /// 大文字。`*` = どのメソッドでも
    public let method: String
    /// 末尾の `*` を外したパス(とクエリ)
    public let path: String
    public let isPrefix: Bool

    /// 失敗の理由は利用者が読む英語。
    public static func parse(_ text: String) -> Result<StubEndpoint, StubDeclarationError> {
        let parts = text.split(separator: " ", omittingEmptySubsequences: true).map(String.init)
        guard parts.count == 2 else {
            return .failure(.init("\"\(text)\" must be \"<METHOD> <path>\", for example \"GET /api/v1/orders\""))
        }
        let method = parts[0].uppercased()
        guard method == "*" || method.allSatisfy({ $0.isASCII && $0.isLetter }) else {
            return .failure(.init("\"\(parts[0])\" is not an HTTP method (write GET, POST, … or * for any method)"))
        }
        var path = parts[1]
        guard path.hasPrefix("/") else {
            return .failure(.init("the path \"\(path)\" must start with \"/\" (write the path only, without the scheme and host)"))
        }
        let isPrefix = path.hasSuffix("*")
        if isPrefix { path.removeLast() }
        guard !path.contains("*") else {
            return .failure(.init("\"*\" is allowed only at the end of the path: \"\(parts[1])\""))
        }
        guard !path.contains("#") else { return .failure(.init("a path cannot contain \"#\": \"\(parts[1])\"")) }
        return .success(StubEndpoint(method: method, path: path, isPrefix: isPrefix))
    }

    /// `target` = リクエスト行の2つ目(`/path?query`)。宣言に `?` が無ければクエリは見ない
    public func matches(method requestMethod: String, target: String) -> Bool {
        guard method == "*" || method == requestMethod.uppercased() else { return false }
        let subject = path.contains("?") ? target : Self.pathOnly(target)
        return isPrefix ? subject.hasPrefix(path) : subject == path
    }

    static func pathOnly(_ target: String) -> String {
        target.firstIndex(of: "?").map { String(target[..<$0]) } ?? target
    }
}

public struct StubDeclarationError: Error, Sendable, Equatable {
    public let message: String
    init(_ message: String) { self.message = message }
}

/// 検査済みの宣言1つ。`status` と `body` が両方 nil = 応答は本物のサーバーのまま(`delaySeconds` だけ遅らせる)
public struct StubRule: Codable, Sendable, Equatable {
    /// 書いたとおりの綴り(報告に使う)
    public let text: String
    public let endpoint: StubEndpoint
    public let status: Int?
    public let body: String?
    public let delaySeconds: Double
    public let times: Int?

    /// 応答を差し替えるなら、その状態コード
    public var replyStatus: Int? { status ?? (body == nil ? nil : 200) }

    /// 宣言の検査(dry-run と実行で同じ)
    public static func make(_ text: String, status: Int?, body: String?, delaySeconds: Double,
                            times: Int?) -> Result<StubRule, StubDeclarationError> {
        let endpoint: StubEndpoint
        switch StubEndpoint.parse(text) {
        case .success(let value): endpoint = value
        case .failure(let error): return .failure(error)
        }
        // 1xx は最終の応答ではない(返すとアプリは続きを待つ)
        if let status, !(200...599).contains(status) {
            return .failure(.init("status must be 200-599 (got \(status))"))
        }
        guard delaySeconds.isFinite, delaySeconds >= 0 else {
            return .failure(.init("delaySeconds must be 0 or greater"))
        }
        if let times, times < 1 { return .failure(.init("times must be 1 or greater (got \(times))")) }
        guard status != nil || body != nil || delaySeconds > 0 else {
            return .failure(.init("nothing to change: give status, body or delaySeconds"))
        }
        if let body, looksLikeJSON(body), !isJSON(body) {
            return .failure(.init("body starts like JSON but is not valid JSON"))
        }
        return .success(StubRule(text: text, endpoint: endpoint, status: status, body: body,
                                 delaySeconds: delaySeconds, times: times))
    }

    static func looksLikeJSON(_ body: String) -> Bool {
        guard let first = body.first(where: { !$0.isWhitespace }) else { return false }
        return first == "{" || first == "["
    }

    static func isJSON(_ body: String) -> Bool {
        (try? JSONSerialization.jsonObject(with: Data(body.utf8), options: [.fragmentsAllowed])) != nil
    }

    /// `GET /x → 500, after 3s, first 1 request(s)`
    public var summary: String {
        var parts = [replyStatus.map { "\($0)" } ?? "the real response"]
        if delaySeconds > 0 { parts.append("after \(FTSeconds.format(delaySeconds))s") }
        if let times { parts.append("first \(times) request(s) only") }
        return "\(text) → " + parts.joined(separator: ", ")
    }
}

/// シナリオの終わりに返す事実。
public struct StubReport: Codable, Sendable, Equatable {
    public struct Entry: Codable, Sendable, Equatable {
        public let rule: StubRule
        public let used: Int
        public init(rule: StubRule, used: Int) { self.rule = rule; self.used = used }
    }
    /// 宣言の順(解除した分も含む)
    public var entries: [Entry] = []
    /// このデバイスから来たリクエスト(重複なし・来た順の末尾 `StubTable.seenLimit` 件。クエリの値は伏せる)
    public var seen: [String] = []
    /// どのデバイスのものか分からず、応答せずに切った接続の数
    public var dropped = 0
    public init() {}
}

/// デバイスごとの宣言と実績。スレッド安全性は持ち主(`LockedValue`)が守る
struct StubTable {
    /// 報告に載せるリクエストの種類の上限(件)。使われなかったスタブの綴りの誤りを見比べられる量で、画面1〜2枚ぶんの API を覆う。
    /// 超えたら古いものから落とす
    static let seenLimit = 20

    enum Decision: Equatable { case forward, apply(StubRule) }

    private struct Active { let rule: StubRule; var used = 0; var cleared = false }
    private struct Session { let device: StubDevice; var rules: [Active] = []; var seen: [String] = []; var dropped = 0 }
    private var sessions: [Int: Session] = [:]
    private var nextID = 1

    var hasSessions: Bool { !sessions.isEmpty }

    mutating func open(device: StubDevice) -> Int {
        defer { nextID += 1 }
        sessions[nextID] = Session(device: device)
        return nextID
    }

    mutating func close(_ id: Int) { sessions[id] = nil }
    mutating func add(_ rule: StubRule, to id: Int) { sessions[id]?.rules.append(Active(rule: rule)) }

    mutating func clear(_ id: Int) {
        guard let count = sessions[id]?.rules.count else { return }
        for index in 0..<count { sessions[id]?.rules[index].cleared = true }
    }

    func report(_ id: Int) -> StubReport {
        var report = StubReport()
        guard let session = sessions[id] else { return report }
        report.entries = session.rules.map { .init(rule: $0.rule, used: $0.used) }
        report.seen = session.seen
        report.dropped = session.dropped
        return report
    }

    /// 後から宣言したものが先。`times` を使い切ったもの・解除したものは飛ばす
    mutating func decide(device: StubDevice, method: String, target: String) -> Decision {
        var decision = Decision.forward
        for id in sessions.keys.sorted(by: >) where sessions[id]?.device == device {
            note(id, method: method, target: target)
            guard decision == .forward, let rules = sessions[id]?.rules else { continue }
            for index in rules.indices.reversed() {
                let active = rules[index]
                guard !active.cleared, active.used < (active.rule.times ?? .max),
                      active.rule.endpoint.matches(method: method, target: target) else { continue }
                sessions[id]?.rules[index].used += 1
                decision = .apply(active.rule)
                break
            }
        }
        return decision
    }

    mutating func noteDropped() { for id in sessions.keys { sessions[id]?.dropped += 1 } }

    private mutating func note(_ id: Int, method: String, target: String) {
        let line = "\(method) " + Self.hidingQueryValues(target)
        guard var seen = sessions[id]?.seen, !seen.contains(line) else { return }
        seen.append(line)
        if seen.count > Self.seenLimit { seen.removeFirst() }
        sessions[id]?.seen = seen
    }

    /// クエリの値はトークン等を含みうるので載せない(名前だけ残す)
    static func hidingQueryValues(_ target: String) -> String {
        guard let mark = target.firstIndex(of: "?") else { return target }
        let names = target[target.index(after: mark)...].split(separator: "&")
            .map { $0.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false).first.map(String.init) ?? "" }
        return String(target[..<mark]) + "?" + names.map { $0 + "=…" }.joined(separator: "&")
    }
}

/// スタブの対象のデバイス。
public enum StubDevice: Codable, Sendable, Hashable {
    case simulator(udid: String)
    case emulator(serial: String)

    public var label: String {
        switch self {
        case .simulator(let udid): return "Simulator \(udid)"
        case .emulator(let serial): return serial
        }
    }
}
