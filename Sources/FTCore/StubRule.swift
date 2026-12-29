// StubRule.swift
// サーバーの代役(`stub("GET /path", …)`・`fake("/path*", …)`)の宣言・照合・台の表。純粋(ソケット・時刻に触れない)。中継(StubProxy)と制御の口(StubControl)が使う。

import Foundation

/// `"GET /api/v1/orders*"` を読んだもの。
public struct StubEndpoint: Codable, Sendable, Equatable {
    /// 大文字。`*` = どのメソッドでも
    public let method: String
    /// 末尾の `*` を外したパス(とクエリ)。`normalized` の形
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
        // `/a%2*` は、当てたい文字が決まらない(黙って当たらない指定になる)
        guard !isPrefix || !path.suffix(2).contains("%") else {
            return .failure(.init("\"*\" cannot follow an unfinished % escape: \"\(parts[1])\" (write a literal % as %25)"))
        }
        guard !path.contains("#") else { return .failure(.init("a path cannot contain \"#\": \"\(parts[1])\"")) }
        return .success(StubEndpoint(method: method, path: normalized(Array(path.utf8)), isPrefix: isPrefix))
    }

    /// `target` = リクエスト行の2つ目(`/path?query`)。宣言に `?` が無ければクエリは見ない
    public func matches(method requestMethod: String, target: String) -> Bool {
        guard method == "*" || method == requestMethod.uppercased() else { return false }
        let compared = path.contains("?") ? target : Self.pathOnly(target)
        // リクエスト行は ISO 8859-1 で読んである(`StubRequestHead`)= 符号化せずに送られた UTF-8 を元のバイトへ戻す
        let subject = Self.normalized(Array(compared.data(using: .isoLatin1) ?? Data(compared.utf8)))
        return isPrefix ? subject.hasPrefix(path) : subject == path
    }

    /// % の符号の書き方(`/検索` と `/%E6%A4%9C%E7%B4%A2`・`%7E` と `~`・大文字と小文字)をそろえる。そろえないと、`fake` の範囲のリクエストが本物へ流れる。
    /// 符号を解くと意味が変わる文字(パスの `%2F` `%3F`・クエリの `%26` `%3D` `%2B`・`%25` `%23`)は残す
    static func normalized(_ bytes: [UInt8]) -> String {
        func isUnreserved(_ byte: UInt8) -> Bool {
            switch byte {
            case 0x30...0x39, 0x41...0x5A, 0x61...0x7A, 0x2D, 0x2E, 0x5F, 0x7E: true
            default: false
            }
        }
        func hex(_ index: Int) -> UInt8? {
            index < bytes.count ? Character(UnicodeScalar(bytes[index])).hexDigitValue.map(UInt8.init) : nil
        }
        let plainInPath = Set("!$&'()+,;=:@".utf8), plainInQuery = Set("!$&'()*+,;=:@/?".utf8), separators = Set("&=+".utf8)
        var output = "", isQuery = false, index = 0
        while index < bytes.count {
            var byte = bytes[index], isEscaped = false
            if byte == 0x25, let high = hex(index + 1), let low = hex(index + 2) {
                byte = high << 4 | low
                isEscaped = true
                index += 2
            }
            index += 1
            let isPlain: Bool
            if isUnreserved(byte) { isPlain = true }
            else if isQuery { isPlain = plainInQuery.contains(byte) && !(isEscaped && separators.contains(byte)) }
            else if byte == 0x2F || byte == 0x3F { isPlain = !isEscaped }
            else { isPlain = plainInPath.contains(byte) }
            if isPlain, byte == 0x3F { isQuery = true }
            output += isPlain ? String(UnicodeScalar(byte)) : "%" + (byte < 16 ? "0" : "") + String(byte, radix: 16, uppercase: true)
        }
        return output
    }

    /// 利用者に見せる形。符号を解くと別のパスに見えるもの(`%2F` など)はそのまま
    var shownPath: String {
        let decoded = path.removingPercentEncoding ?? path
        return (Self.normalized(Array(decoded.utf8)) == path ? decoded : path) + (isPrefix ? "*" : "")
    }

    /// どちらにも当たるパスがあるか(メソッドは見ない)
    public func overlaps(_ other: StubEndpoint) -> Bool {
        switch (isPrefix, other.isPrefix) {
        case (true, true): return path.hasPrefix(other.path) || other.path.hasPrefix(path)
        case (true, false): return other.path.hasPrefix(path)
        case (false, true): return path.hasPrefix(other.path)
        case (false, false): return path == other.path
        }
    }

    /// 相手のパスを全部覆うか(メソッドは見ない)
    public func covers(_ other: StubEndpoint) -> Bool {
        isPrefix ? other.path.hasPrefix(path) : !other.isPrefix && other.path == path
    }

    public static func pathOnly(_ target: String) -> String {
        target.firstIndex(of: "?").map { String(target[..<$0]) } ?? target
    }
}

public struct StubDeclarationError: Error, Sendable, Equatable {
    public let message: String
    /// 送り終える前にアプリが切っただけ(サーバーの不調は、アプリが先に切っていても失敗のまま)。シナリオの失敗にしない
    public let isAbandoned: Bool
    public init(_ message: String, isAbandoned: Bool = false) { self.message = message; self.isAbandoned = isAbandoned }
}

/// 検査済みの宣言1つ。`status`・`body`・`handler` が全部 nil で `disconnect` でもない = 応答は本物のサーバーのまま(`delaySeconds` だけ遅らせる)
public struct StubRule: Codable, Sendable, Equatable {
    /// 書いたとおりの綴り(報告に使う)
    public let text: String
    public let endpoint: StubEndpoint
    public let status: Int?
    public let body: String?
    public let delaySeconds: Double
    public let times: Int?
    /// 応答を返さずに接続を切る
    public let disconnect: Bool
    /// 応答を作るシナリオのブロックの番号
    public let handler: Int?

    /// 応答を差し替えるなら、その状態コード
    public var replyStatus: Int? { status ?? (body == nil ? nil : 200) }

    /// 宣言の検査(dry-run と実行で同じ)
    public static func make(_ text: String, status: Int?, body: String?, delaySeconds: Double,
                            times: Int?, disconnect: Bool = false, handler: Int? = nil) -> Result<StubRule, StubDeclarationError> {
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
        if disconnect, status != nil || body != nil {
            return .failure(.init("disconnect returns no response, so it cannot be combined with status or body"))
        }
        guard status != nil || body != nil || delaySeconds > 0 || disconnect || handler != nil else {
            return .failure(.init("nothing to change: give status, body, delaySeconds, disconnect or a block"))
        }
        if let body, looksLikeJSON(body), !isJSON(body) {
            return .failure(.init("body starts like JSON but is not valid JSON"))
        }
        return .success(StubRule(text: text, endpoint: endpoint, status: status, body: body,
                                 delaySeconds: delaySeconds, times: times,
                                 disconnect: disconnect, handler: handler))
    }

    static func looksLikeJSON(_ body: String) -> Bool {
        guard let first = body.first(where: { !$0.isWhitespace }) else { return false }
        return first == "{" || first == "["
    }

    static func isJSON(_ body: String) -> Bool {
        (try? JSONSerialization.jsonObject(with: Data(body.utf8), options: [.fragmentsAllowed])) != nil
    }

    /// `GET /x → 500, delayed 3s, first 1 request(s) only`
    public var summary: String {
        var parts = [disconnect ? "disconnect" : handler != nil ? "made by the block" : replyStatus.map { "\($0)" } ?? "same response"]
        if delaySeconds > 0 { parts.append("delayed \(FTSeconds.format(delaySeconds))s") }
        if let times { parts.append("first \(times) request(s) only") }
        return "\(text) → " + parts.joined(separator: ", ")
    }
}

/// `fake` の宣言1つ(範囲だけ。処理と状態はシナリオのプロセスが持つ)
public struct StubFake: Codable, Sendable, Equatable {
    public let name: String
    /// 書いたとおりの綴り
    public let paths: [String]
    public let ranges: [StubEndpoint]
    public let handler: Int

    public static func make(paths: [String], name: String, handler: Int) -> Result<StubFake, StubDeclarationError> {
        guard !paths.isEmpty else { return .failure(.init("give at least one path, for example fake(\"/api/v1/cart*\", state: …)")) }
        var ranges: [StubEndpoint] = []
        for path in paths {
            guard !path.contains(where: \.isWhitespace) else {
                return .failure(.init("write the path only, without the method: \"\(path)\" (a fake answers every method of its paths)"))
            }
            guard !path.contains("?") else { return .failure(.init("a fake's path cannot contain a query: \"\(path)\"")) }
            switch StubEndpoint.parse("* " + path) {
            case .success(let range): ranges.append(range)
            case .failure(let error): return .failure(error)
            }
        }
        return .success(StubFake(name: name, paths: paths, ranges: ranges, handler: handler))
    }

    func answers(target: String) -> Bool { ranges.contains { $0.matches(method: "*", target: target) } }
}

/// シナリオの終わりに返す事実。
public struct StubReport: Codable, Sendable, Equatable {
    public struct Entry: Codable, Sendable, Equatable {
        public let rule: StubRule
        public let used: Int
        public init(rule: StubRule, used: Int) { self.rule = rule; self.used = used }
    }
    public struct FakeEntry: Codable, Sendable, Equatable {
        public let fake: StubFake
        /// 直接応えた回数
        public let replies: Int
        /// 応答を求められた回数(`stub` の下で使われた分を含む)
        public let consulted: Int
    }
    /// 宣言の順(解除した分も含む)
    public var entries: [Entry] = []
    public var fakes: [FakeEntry] = []
    /// このデバイスから来たリクエスト(重複なし・来た順の末尾 `StubTable.seenLimit` 件。クエリの値は伏せる)
    public var seen: [String] = []
    /// どのデバイスのものか分からず、応答せずに切った接続の数
    public var dropped = 0
    /// 手を加えずに本物のサーバーへ流した数
    public var real = 0
    /// 本物のサーバーが無い待ち受けで、何にも当たらず 502 を返したリクエスト(重複なし)
    public var unserved: [String] = []
    /// 外部のサーバー(`forwardTo`)につなげず 502 を返したリクエストと理由(重複なし)
    public var unreachable: [String] = []
    public init() {}

    /// 宣言が無ければ nil
    public var usage: StubUsage? {
        guard !entries.isEmpty || !fakes.isEmpty else { return nil }
        return StubUsage(stubs: entries.count, fakes: fakes.map(\.fake.name),
                         stubReplies: entries.reduce(0) { $0 + $1.used }, fakeReplies: fakes.reduce(0) { $0 + $1.replies },
                         realReplies: real)
    }
}

/// 1つのリクエストの行き先。`rule` が先に応え、`fake` はその下で本物のサーバーの代わりをする
struct StubRoute: Equatable {
    let session: Int
    var rule: StubRule?
    var fake: StubFake?
}

/// デバイスごとの宣言と実績。スレッド安全性は持ち主(`LockedValue`)が守る
struct StubTable {
    /// 報告に載せるリクエストの種類の上限(件)。使われなかったスタブの綴りの誤りを見比べられる量で、画面1〜2枚ぶんの API を覆う。
    /// 超えたら古いものから落とす
    static let seenLimit = 20
    /// 1シナリオで控える本文の合計の上限(バイト)。`receivedRequests` の1行(`StubLineChannel.lineLimitBytes`)に base64 で収まる量。
    /// 超えた分は本文だけを控えない(`bodyOmitted`。読むとシナリオが失敗する)
    static let recordedBytesLimit = 32 * 1024 * 1024

    private struct Active { let rule: StubRule; var used = 0; var cleared = false }
    private struct ActiveFake { let fake: StubFake; var replies = 0; var consulted = 0 }
    private struct Session {
        let device: StubDevice
        var rules: [Active] = [], fakes: [ActiveFake] = []
        var seen: [String] = [], unserved: [String] = [], unreachable: [String] = []
        var dropped = 0, real = 0
        var recorded: [StubHTTPRequest] = [], recordedBytes = 0
    }
    private var sessions: [Int: Session] = [:]
    private var nextID = 1

    var hasSessions: Bool { !sessions.isEmpty }
    func isOpen(_ id: Int) -> Bool { sessions[id] != nil }

    mutating func open(device: StubDevice) -> Int {
        defer { nextID += 1 }
        sessions[nextID] = Session(device: device)
        return nextID
    }

    mutating func close(_ id: Int) { sessions[id] = nil }
    mutating func add(_ rule: StubRule, to id: Int) { sessions[id]?.rules.append(Active(rule: rule)) }
    mutating func add(_ fake: StubFake, to id: Int) { sessions[id]?.fakes.append(ActiveFake(fake: fake)) }

    /// `stub` だけをやめる(fake とその状態は残る)
    mutating func clear(_ id: Int) {
        guard let count = sessions[id]?.rules.count else { return }
        for index in 0..<count { sessions[id]?.rules[index].cleared = true }
    }

    func report(_ id: Int) -> StubReport {
        var report = StubReport()
        guard let session = sessions[id] else { return report }
        report.entries = session.rules.map { .init(rule: $0.rule, used: $0.used) }
        report.fakes = session.fakes.map { .init(fake: $0.fake, replies: $0.replies, consulted: $0.consulted) }
        report.seen = session.seen
        report.dropped = session.dropped
        report.real = session.real
        report.unserved = session.unserved
        report.unreachable = session.unreachable
        return report
    }

    /// nil = このデバイスのシナリオが居ない。`stub` は後から宣言したものが先(`times` を使い切ったもの・解除したものは飛ばす)。
    /// 通常は1台に1シナリオ。同じ台に複数居れば新しいシナリオのものだけを見る(控えも混ぜない)
    mutating func route(device: StubDevice, method: String, target: String) -> StubRoute? {
        guard let id = sessions.keys.filter({ sessions[$0]?.device == device }).max(), let session = sessions[id] else { return nil }
        Self.note("\(method) " + Self.hidingQueryValues(target), in: &sessions[id]!.seen)
        var route = StubRoute(session: id)
        route.fake = session.fakes.first { $0.fake.answers(target: target) }?.fake
        for (index, active) in session.rules.enumerated().reversed() {
            guard !active.cleared, active.used < (active.rule.times ?? .max),
                  active.rule.endpoint.matches(method: method, target: target) else { continue }
            sessions[id]?.rules[index].used += 1
            route.rule = active.rule
            break
        }
        if let fake = route.fake, route.rule == nil, let index = session.fakes.firstIndex(where: { $0.fake == fake }) {
            sessions[id]?.fakes[index].replies += 1
        }
        return route
    }

    mutating func noteConsulted(_ fake: StubFake, in id: Int) {
        guard let index = sessions[id]?.fakes.firstIndex(where: { $0.fake == fake }) else { return }
        sessions[id]?.fakes[index].consulted += 1
    }

    mutating func noteReal(_ id: Int) { sessions[id]?.real += 1 }
    mutating func noteUnserved(_ id: Int, method: String, target: String) {
        guard sessions[id] != nil else { return }
        Self.note("\(method) " + Self.hidingQueryValues(target), in: &sessions[id]!.unserved)
    }
    mutating func noteUnreachable(_ id: Int, method: String, target: String, reason: String) {
        guard sessions[id] != nil else { return }
        Self.note("\(method) " + Self.hidingQueryValues(target) + " (\(reason))", in: &sessions[id]!.unreachable)
    }
    mutating func noteDropped() { for id in sessions.keys { sessions[id]?.dropped += 1 } }

    mutating func record(_ request: StubHTTPRequest, in id: Int) {
        guard let used = sessions[id]?.recordedBytes else { return }
        if used + request.body.count > Self.recordedBytesLimit {
            sessions[id]?.recorded.append(StubHTTPRequest(method: request.method, target: request.target, headers: request.headers,
                                                          body: Data(), bodyOmitted: true))
        } else {
            sessions[id]?.recordedBytes += request.body.count
            sessions[id]?.recorded.append(request)
        }
    }

    func received(_ endpoint: StubEndpoint, in id: Int) -> [StubHTTPRequest] {
        (sessions[id]?.recorded ?? []).filter { endpoint.matches(method: $0.method, target: $0.target) }
    }

    private static func note(_ line: String, in list: inout [String]) {
        guard !list.contains(line) else { return }
        list.append(line)
        if list.count > seenLimit { list.removeFirst() }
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
