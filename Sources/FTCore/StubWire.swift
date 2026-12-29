// StubWire.swift
// シナリオのプロセス(StubClient)と中継(StubControl)の間のワイヤ。1接続 = 1シナリオ・1行 = JSON 1つ・**両方向とも番号で対応を取る**:
//   シナリオ → 中継: 要求(request。返事は response)と、中継からの問い合わせへの答え(answer)・本物の応答の取り寄せ(fetch。返事は fetched)
//   中継 → シナリオ: 問い合わせ(call = 加工のブロック・fake の処理を1回動かす)・差し替えた事実(exchange)・シナリオを失敗にする事実(problem)
// 両端は同じ版の fleetest(版の読み替えは置かない)

import Foundation

public struct StubHeader: Codable, Sendable, Equatable {
    public let name: String
    public let value: String
    public init(_ name: String, _ value: String) { self.name = name; self.value = value }
}

/// アプリが送ったリクエスト(本文は転送の区切りを解いたもの)
public struct StubHTTPRequest: Codable, Sendable, Equatable {
    public let method: String
    /// リクエスト行の2つ目(`/path?query`)
    public let target: String
    public let headers: [StubHeader]
    public let body: Data
    /// 本文が大きすぎて控えていない(`body` は空)
    public let bodyOmitted: Bool
    /// fake の WebSocket の出来事。そのとき他の欄は接続したときのリクエスト
    public let socket: StubSocketEvent?

    public init(method: String, target: String, headers: [StubHeader], body: Data, bodyOmitted: Bool = false, socket: StubSocketEvent? = nil) {
        self.method = method
        self.target = target
        self.headers = headers
        self.body = body
        self.bodyOmitted = bodyOmitted
        self.socket = socket
    }

    public var path: String { StubEndpoint.pathOnly(target) }
}

/// アプリへ返す応答(中継が Content-Length 等を付ける)
public struct StubHTTPReply: Codable, Sendable, Equatable {
    public var status: Int
    public var headers: [StubHeader]
    public var body: Data
    /// 応答を返さずに接続を切る
    public var disconnect: Bool
    /// WebSocket の出来事への答え(`status` 101 のときだけ送る)
    public var messages: [StubSocketMessage] = []

    public init(status: Int, headers: [StubHeader] = [], body: Data = Data(), disconnect: Bool = false) {
        self.status = status
        self.headers = headers
        self.body = body
        self.disconnect = disconnect
    }
}

/// 差し替えた1回の事実(ログの1行)。本文・クエリの値は持たない
public struct StubExchange: Codable, Sendable, Equatable {
    public let isFake: Bool
    /// `GET /api/v1/products/12 → 200 (real response modified)`・fake は名前が前に付く
    public let text: String
    public init(isFake: Bool, text: String) { self.isFake = isFake; self.text = text }
    public var line: String { "\(isFake ? StubUsage.fakeMark : StubUsage.stubMark) \(text)" }
}

enum StubRequest: Codable, Equatable {
    case open(device: StubDevice)
    /// 代役を宣言していない間も、`forwardWrites` に無くて送らなかった書き込みを知らせてもらう(`problem` で届く)。何度送ってもよい
    case watch(device: StubDevice)
    case add(StubRule)
    case addFake(StubFake)
    case clear
    case received(StubEndpoint)
    case report
    /// つながっている WebSocket のうち、どれかのパスに当たるもの全部へ送る
    case push(StubSocketMessage, to: [StubEndpoint])
}

struct StubResponse: Codable, Equatable {
    /// 断った理由(英語)。nil = 受け付けた
    var error: String?
    var report: StubReport?
    var received: [StubHTTPRequest]?
    /// `received` と一緒に返す。送り主が分からず切った数(件数に入っていない)
    var dropped: Int?
    /// `push` が当たった、つながっている接続の数と、そのうち書けた数
    var open: Int?
    var pushed: Int?
    /// `watch` への答え。true = 外部のサーバーへ流す中継がある
    var isWatching: Bool?
}

/// 中継がシナリオに処理を頼む1回
struct StubCall: Codable, Equatable {
    /// 加工のブロック・fake の番号(宣言した側が付ける)
    let handler: Int
    let request: StubHTTPRequest
}

enum StubClientLine: Codable {
    case request(id: Int, StubRequest)
    case fetch(call: Int)
    case answer(call: Int, StubHTTPReply)
}

enum StubRelayLine: Codable {
    case response(id: Int, StubResponse)
    case call(id: Int, StubCall)
    /// `reply` が nil なら `error`(英語)
    case fetched(call: Int, reply: StubHTTPReply?, error: String?)
    /// `fetched` の代わり: アプリが先に切ったので取り寄せなかった
    case abandoned(call: Int)
    case exchange(StubExchange)
    case problem(String)
}

/// 行の読み書き。書く側は複数のスレッドから呼べる(1行ずつ直列)。読む側は1つのスレッドだけ。
/// @unchecked: 可変の `pending` は読む側のスレッドだけ、`isInvalid` は `writeLock` の下だけで触る
final class StubLineChannel: @unchecked Sendable {
    private let descriptor: Int32
    private let writeLock = NSLock()
    private var pending = Data()
    private var isInvalid = false
    /// 1行の上限(バイト)。控えたリクエスト(`StubTable.recordedBytesLimit`)を base64 で運んでも収まる量。超えたら接続を終える
    static let lineLimitBytes = 64 * 1024 * 1024

    init(_ descriptor: Int32) { self.descriptor = descriptor }

    @discardableResult
    func send(_ value: some Encodable) -> Bool {
        guard var data = try? JSONEncoder().encode(value) else { return false }
        data.append(0x0A)
        return writeLock.withLock { !isInvalid && RunLockLineChannel.writeAll(descriptor, data) }
    }

    /// fd を閉じる前に呼ぶ(閉じた番号は再利用される = 遅れて書くと無関係の相手へ届く)
    func invalidate() { writeLock.withLock { isInvalid = true } }

    /// nil = 相手が閉じた・上限を超えた
    func readLine() -> Data? {
        var buffer = [UInt8](repeating: 0, count: 65536)
        var searched = 0
        while true {
            if let newline = pending[(pending.startIndex + searched)...].firstIndex(of: 0x0A) {
                let line = Data(pending[..<newline])
                pending = Data(pending[(newline + 1)...])
                return line
            }
            searched = pending.count
            guard searched <= Self.lineLimitBytes else { return nil }
            let count = read(descriptor, &buffer, buffer.count)
            if count < 0, errno == EINTR { continue }
            guard count > 0 else { return nil }
            pending.append(contentsOf: buffer[..<count])
        }
    }
}
