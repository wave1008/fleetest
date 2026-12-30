// ServerMessages.swift
// `stub` の加工・`fake`・`receivedRequests` が渡すリクエストと応答(公開の型)。

import Foundation
import FTCore

/// ブロックの中・受け取ったリクエストの読み取りで起きた誤りの行き先。
/// ブロックの中 = その処理の記録(処理の後にシナリオを失敗にする)/ 外 = その場でシナリオを失敗にする
enum ServerStandInProblem {
    /// 処理1回ぶん。作ったスレッドの上だけで使う
    final class Scope {
        private(set) var problems: [String] = []
        /// アプリが応答を待たずに切った。応答は届かないので、後の誤り(502 の本文を JSON として読んだ等)は積まない
        fileprivate(set) var isAbandoned = false

        func add(_ problem: String) { if !isAbandoned { problems.append(problem) } }
        /// 内側の処理に積まれた分。切られた後の誤りは内側が既に除いている
        func merge(_ inner: Scope) { problems += inner.problems }

        /// 外側の処理(`stub` のブロックの中の `fake.update` 等)も同じリクエストに答えている
        func abandon() {
            isAbandoned = true
            outer?.abandon()
        }
        /// 実行中の fake(同じ fake の `state` を処理の中から読む誤りを見分ける)
        weak var fake: AnyObject?
        fileprivate(set) var outer: Scope?

        func isInside(_ fake: AnyObject) -> Bool { self.fake === fake || outer?.isInside(fake) == true }
    }
    private static let key = "fleetest.serverStandIn"

    static var current: Scope? { Thread.current.threadDictionary[key] as? Scope }

    static func scoped<Value>(_ scope: Scope, _ body: () -> Value) -> Value {
        let outer = current
        scope.outer = outer
        if outer?.isAbandoned == true { scope.isAbandoned = true }
        Thread.current.threadDictionary[key] = scope
        defer { Thread.current.threadDictionary[key] = outer; scope.outer = nil }
        return body()
    }

    static func report(_ message: String) {
        if let scope = current { scope.add(message) } else { FTRuntime.currentCore?.failServerValue(message) }
    }
}

/// HTTP のヘッダ。名前の大文字と小文字は区別しない(`headers["Content-Type"]` と `headers["content-type"]` は同じ)
public struct HTTPHeaders: Sendable {
    /// 書き換えていないものは元の並び・綴り・重複(Set-Cookie)のまま
    var raw: [StubHeader]

    /// 同じ名前が複数あれば `, ` でつないで返す。代入はその名前を1つに置き換え、nil の代入は消す
    public subscript(name: String) -> String? {
        get {
            let found = raw.filter { $0.name.lowercased() == name.lowercased() }.map(\.value)
            return found.isEmpty ? nil : found.joined(separator: ", ")
        }
        set {
            let index = raw.firstIndex { $0.name.lowercased() == name.lowercased() }
            raw.removeAll { $0.name.lowercased() == name.lowercased() }
            if let newValue { raw.insert(StubHeader(name, newValue), at: index ?? raw.count) }
        }
    }

    /// 届いた綴りの名前(届いた順)
    public var names: [String] { raw.map(\.name) }
}

/// アプリが送ったリクエスト
public struct AppRequest: Sendable {
    let raw: StubHTTPRequest

    public var method: String { raw.method }
    /// `/api/v1/orders/12`(クエリは含まない)
    public var path: String { raw.path }
    /// `["api", "v1", "orders", "12"]`(% の符号は解いてある)
    public var pathComponents: [String] {
        path.split(separator: "/").map { $0.removingPercentEncoding ?? String($0) }
    }
    /// クエリ(% の符号は解いてある。同じ名前が複数あれば最後のもの)
    public var query: [String: String] {
        guard let mark = raw.target.firstIndex(of: "?") else { return [:] }
        var result: [String: String] = [:]
        for pair in raw.target[raw.target.index(after: mark)...].split(separator: "&") {
            let parts = pair.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
                .map { $0.replacingOccurrences(of: "+", with: " ") }.map { $0.removingPercentEncoding ?? $0 }
            result[parts[0]] = parts.count > 1 ? parts[1] : ""
        }
        return result
    }
    public var headers: HTTPHeaders { HTTPHeaders(raw: raw.headers) }
    public var body: Data {
        if raw.bodyOmitted { ServerStandInProblem.report("the body of \(method) \(path) was not kept (over the size limit, or broken chunked encoding)") }
        return raw.body
    }
    /// 本文を UTF-8 として読んだもの。読めないバイトは U+FFFD(`HTTPResponse.text` と同じ)
    public var text: String { HTTPBodyText.read(body) }
    /// 本文の JSON。JSON でなければ、中身を読んだときにシナリオの失敗になる
    public var json: JSONValue { ServerJSON.read(body, of: "the body of \(method) \(path)") }
}

/// `stub` のブロックが受け取るリクエスト。`forward()` で本物のサーバーの応答を受け取れる
public struct StubbedRequest {
    /// アプリが送った内容
    public let app: AppRequest
    let fetch: () -> Result<StubHTTPReply, StubDeclarationError>

    public var method: String { app.method }
    public var path: String { app.path }
    public var pathComponents: [String] { app.pathComponents }
    public var query: [String: String] { app.query }
    public var headers: HTTPHeaders { app.headers }
    public var body: Data { app.body }
    public var text: String { app.text }
    public var json: JSONValue { app.json }

    /// このリクエストを本物のサーバーへ送り、応答を受け取る(`fake` の範囲なら、その fake の応答)。呼ぶたびに送る
    public func forward() -> ServerResponse {
        switch fetch() {
        case .success(let reply): return ServerResponse(reply)
        case .failure(let error):
            if error.isAbandoned, let scope = ServerStandInProblem.current {
                scope.abandon()
                return .status(502)
            }
            ServerStandInProblem.report("forward(): \(error.message)")
            return .status(502)
        }
    }
}

/// アプリへ返す応答
public struct ServerResponse: Sendable {
    var raw: StubHTTPReply
    init(_ raw: StubHTTPReply) { self.raw = raw }

    public var status: Int { get { raw.status } set { raw.status = newValue } }
    public var headers: HTTPHeaders { get { HTTPHeaders(raw: raw.headers) } set { raw.headers = newValue.raw } }
    public var body: Data { get { raw.body } set { raw.body = newValue } }
    /// 読めないバイトは U+FFFD(`HTTPResponse.text` と同じ)
    public var text: String { get { HTTPBodyText.read(raw.body) } set { raw.body = Data(newValue.utf8) } }
    public var json: JSONValue {
        get { ServerJSON.read(raw.body, of: "the response (\(raw.status))") }
        set {
            raw.body = Data(newValue.text.utf8)
            if headers["Content-Type"] == nil { headers["Content-Type"] = "application/json" }
        }
    }

    /// JSON の応答。辞書・配列・`JSONValue`・`Codable` の値を渡せる
    public static func json(_ value: [String: Any], status: Int = 200) -> ServerResponse { make(JSONValue(value), status) }
    public static func json(_ value: [Any], status: Int = 200) -> ServerResponse { make(JSONValue(value), status) }
    public static func json(_ value: JSONValue, status: Int = 200) -> ServerResponse { make(value, status) }
    public static func json(_ value: some Encodable, status: Int = 200) -> ServerResponse { make(JSONValue(value), status) }

    public static func text(_ value: String, status: Int = 200) -> ServerResponse {
        ServerResponse(StubHTTPReply(status: status, headers: [StubHeader("Content-Type", "text/plain; charset=utf-8")], body: Data(value.utf8)))
    }
    /// 本文の無い応答
    public static func status(_ status: Int) -> ServerResponse { ServerResponse(StubHTTPReply(status: status)) }
    /// 応答を返さずに接続を切る
    public static let disconnect = ServerResponse(StubHTTPReply(status: 0, disconnect: true))

    private static func make(_ value: JSONValue, _ status: Int) -> ServerResponse {
        ServerResponse(StubHTTPReply(status: status, headers: [StubHeader("Content-Type", "application/json")], body: Data(value.text.utf8)))
    }
}

/// アプリが WebSocket で送ったメッセージ
public struct AppMessage: Sendable {
    /// 接続したときのリクエスト(パス・クエリ・ヘッダ)
    public let request: AppRequest
    let event: StubSocketEvent

    /// 文字列のメッセージか(false = バイナリ)
    public var isText: Bool { if case .text = event { return true } else { return false } }
    public var data: Data {
        switch event {
        case .text(let text): return Data(text.utf8)
        case .data(let data): return data
        case .opened: return Data()
        }
    }
    /// UTF-8 として読んだもの。読めないバイトは U+FFFD(`HTTPResponse.text` と同じ)
    public var text: String { HTTPBodyText.read(data) }
    /// JSON でなければ、中身を読んだときにシナリオの失敗になる
    public var json: JSONValue { ServerJSON.read(data, of: "the message sent to \(request.path)") }
}

/// WebSocket でアプリへ送るメッセージ
public struct ServerMessage: Sendable {
    let raw: StubSocketMessage

    /// JSON の文字列。辞書・配列・`JSONValue`・`Codable` の値を渡せる
    public static func json(_ value: [String: Any]) -> ServerMessage { .text(JSONValue(value).text) }
    public static func json(_ value: [Any]) -> ServerMessage { .text(JSONValue(value).text) }
    public static func json(_ value: JSONValue) -> ServerMessage { .text(value.text) }
    public static func json(_ value: some Encodable) -> ServerMessage { .text(JSONValue(value).text) }
    public static func text(_ value: String) -> ServerMessage { ServerMessage(raw: .text(value)) }
    public static func data(_ value: Data) -> ServerMessage { ServerMessage(raw: .data(value)) }
    /// 接続を正常に閉じる
    public static let close = ServerMessage(raw: .close)
    /// 閉じる合図を送らずに接続を切る(通信が途切れたときの形)
    public static let disconnect = ServerMessage(raw: .disconnect)
}

enum ServerJSON {
    static func read(_ body: Data, of what: String) -> JSONValue {
        if let text = String(data: body, encoding: .utf8), let value = JSONValue.parse(text) { return value }
        return JSONValue(.missing(body.isEmpty ? "\(what) is empty" : "\(what) is not JSON"), path: "")
    }
}

/// 届いたリクエスト(届いた順)。**`Collection` にしない**: 標準の Optional の `first` / `last` が残り、`first?.json…` と書いた検証が0件で静かに飛ぶ
public struct ReceivedRequests: Sequence, Sendable {
    let requests: [AppRequest]
    let endpoint: String

    public func makeIterator() -> IndexingIterator<[AppRequest]> { requests.makeIterator() }
    public var count: Int { requests.count }
    public var isEmpty: Bool { requests.isEmpty }
    public subscript(position: Int) -> AppRequest {
        guard requests.indices.contains(position) else {
            return missing("receivedRequests(\"\(endpoint)\")[\(position)] does not exist: \(requests.count) request(s) arrived")
        }
        return requests[position]
    }
    /// 1件も無ければシナリオの失敗になる
    public var first: AppRequest { requests.first ?? missing("no request to \(endpoint) has arrived") }
    /// 1件も無ければシナリオの失敗になる
    public var last: AppRequest { requests.last ?? missing("no request to \(endpoint) has arrived") }

    private func missing(_ reason: String) -> AppRequest {
        ServerStandInProblem.report(reason)
        return AppRequest(raw: StubHTTPRequest(method: "", target: "", headers: [], body: Data()))
    }
}
