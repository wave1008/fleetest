// StubHTTPMessage.swift
// HTTP/1.x の本文を最後まで読む・応答を組み立てる(中継が、ブロックへ渡す・控えるときだけ使う。手を加えない通信は読まずに流す)。

import Darwin
import Foundation

/// 本文の読み取り。`raw` は受けたままのバイト(本物へ流す分)、`decoded` は chunked を解いたもの
struct StubBodyReader {
    /// ブロックへ渡す・控える本文の上限(バイト)。JSON の API と画像1枚を覆う。超えたら `isTooLarge`
    static let limitBytes = 8 * 1024 * 1024

    private(set) var raw: [UInt8]
    private(set) var decoded = Data()
    private(set) var isTooLarge = false
    /// chunked の枠が壊れている
    private(set) var isMalformed = false
    /// 相手が期限(`SO_RCVTIMEO`)まで黙った
    private(set) var timedOut = false
    /// 終わりまで読めた(途中で閉じた・上限を超えたら false)
    private(set) var isComplete = false

    enum Framing: Equatable { case none, length(Int), chunked, untilClose }

    /// `first` = ヘッダと一緒に届いた分
    init(_ descriptor: Int32, first: [UInt8], framing: Framing) {
        raw = first
        var buffer = [UInt8](repeating: 0, count: 64 * 1024)
        while true {
            switch framing {
            case .none:
                isComplete = true
                return
            case .length(let length):
                if length > Self.limitBytes { isTooLarge = true; return }
                if raw.count >= length { decoded = Data(raw[0..<length]); isComplete = true; return }
            case .chunked:
                switch Self.decodeChunks(raw) {
                case .complete(let data): decoded = data; isComplete = true; return
                case .incomplete: break
                case .tooLarge: isTooLarge = true; return
                case .malformed: isMalformed = true; return
                }
            case .untilClose: break
            }
            // chunked は枠の分だけ長くなるので、受けた量で見る
            if raw.count > Self.limitBytes { isTooLarge = true; return }
            let count = read(descriptor, &buffer, buffer.count)
            if count < 0, errno == EINTR { continue }
            guard count > 0 else {
                timedOut = count < 0 && errno == EAGAIN
                if count == 0, framing == .untilClose { decoded = Data(raw); isComplete = true }
                return
            }
            raw += buffer[0..<count]
        }
    }

    enum Chunks: Equatable { case complete(Data), incomplete, tooLarge, malformed }

    static func decodeChunks(_ bytes: [UInt8]) -> Chunks {
        var output = Data(), index = 0
        while true {
            guard let end = lineEnd(bytes, from: index) else { return .incomplete }
            let sizeText = String(decoding: bytes[index..<end], as: UTF8.self).split(separator: ";", omittingEmptySubsequences: false)
                .first.map { $0.trimmingCharacters(in: .whitespaces) } ?? ""
            guard !sizeText.isEmpty, sizeText.allSatisfy(\.isHexDigit) else { return .malformed }
            guard let size = Int(sizeText, radix: 16), size <= limitBytes else { return .tooLarge }
            index = end + 2
            if size == 0 {
                // 末尾のヘッダ(trailer)を空行まで飛ばす
                while let next = lineEnd(bytes, from: index) {
                    if next == index { return .complete(output) }
                    index = next + 2
                }
                return .incomplete
            }
            guard bytes.count >= index + size + 2 else { return .incomplete }
            guard bytes[index + size] == 0x0D, bytes[index + size + 1] == 0x0A else { return .malformed }
            output.append(contentsOf: bytes[index..<(index + size)])
            index += size + 2
        }
    }

    private static func lineEnd(_ bytes: [UInt8], from start: Int) -> Int? {
        var index = start
        while index + 1 < bytes.count {
            if bytes[index] == 0x0D, bytes[index + 1] == 0x0A { return index }
            index += 1
        }
        return nil
    }
}

/// 本文を溜めずに流しながら、1リクエストの終わりを見つける
struct StubBodyCutter {
    private enum State { case length(Int), size(Int?, isExtension: Bool), data(Int), dataEnd(Int), trailer(lineLength: Int), unlimited, done }
    private var state: State
    var isDone: Bool { if case .done = state { return true } else { return false } }

    /// `framing` nil = 終わりが無い(WebSocket)
    init(_ framing: StubBodyReader.Framing?) {
        state = switch framing {
        case nil, .untilClose: .unlimited
        case .none?: .done
        case .length(let length): .length(length)
        case .chunked: .size(nil, isExtension: false)
        }
    }

    /// `bytes` のうち、この本文に含まれる先頭のバイト数。chunked の枠が壊れていたら、そこで終わりにする
    mutating func take(_ bytes: ArraySlice<UInt8>) -> Int {
        var index = bytes.startIndex
        while index < bytes.endIndex {
            let byte = bytes[index], available = bytes.endIndex - index
            switch state {
            case .done: return index - bytes.startIndex
            case .unlimited: return bytes.count
            case .length(let left):
                let count = min(left, available)
                index += count
                state = left == count ? .done : .length(left - count)
            case .data(let left):
                let count = min(left, available)
                index += count
                state = left == count ? .dataEnd(2) : .data(left - count)
            case .dataEnd(let left):
                guard byte == (left == 2 ? 0x0D : 0x0A) else { state = .done; continue }
                index += 1
                state = left == 2 ? .dataEnd(1) : .size(nil, isExtension: false)
            case .size(let size, let isExtension):
                if byte == 0x0A {
                    guard let size else { state = .done; continue }
                    state = size == 0 ? .trailer(lineLength: 0) : .data(size)
                } else if isExtension || byte == 0x0D || byte == 0x20 || byte == 0x09 || byte == 0x3B {
                    state = .size(size, isExtension: isExtension || byte == 0x3B)
                } else {
                    guard let digit = Character(UnicodeScalar(byte)).hexDigitValue, size ?? 0 < 1 << 48 else { state = .done; continue }
                    state = .size((size ?? 0) * 16 + digit, isExtension: false)
                }
                index += 1
            case .trailer(let lineLength):
                index += 1
                state = byte == 0x0A ? (lineLength == 0 ? .done : .trailer(lineLength: 0)) : .trailer(lineLength: lineLength + (byte == 0x0D ? 0 : 1))
            }
        }
        return bytes.count
    }
}

enum StubHTTPMessage {
    /// 応答を作り直すと変わる・1つの接続だけに意味があるヘッダ
    private static let connectionHeaders: Set<String> = ["connection", "keep-alive", "proxy-connection", "transfer-encoding", "content-length",
                                                         "upgrade", "trailer"]

    /// `head` = アプリのリクエスト。`Origin` があれば、別の origin のページ(WebView)が読めるように許可の印を付ける(応答が自分で持つなら触らない)
    static func encode(_ reply: StubHTTPReply, for head: StubRequestHead) -> Data {
        let hasBody = reply.status != 204 && reply.status != 304
        var lines = ["HTTP/1.1 \(reply.status) \(HTTPURLResponse.localizedString(forStatusCode: reply.status).capitalized)", "Connection: close"]
        // 改行を含む値は応答を壊す(ヘッダを増やせてしまう)
        lines += reply.headers.filter { !connectionHeaders.contains($0.name.lowercased()) && !($0.name + $0.value).contains(where: \.isNewline) }
            .map { "\($0.name): \($0.value)" }
        // アプリのキャッシュに残ると、宣言をやめた後・次のシナリオでも代役の応答が出る
        if !reply.headers.contains(where: { $0.name.lowercased() == "cache-control" }) { lines.append("Cache-Control: no-store") }
        if head.method == "HEAD", reply.body.isEmpty {
            // 本文が無いので長さを数えられない。本物が名乗った値(`readReply` が残す)だけを返す
            if let length = reply.headers.first(where: { $0.name.lowercased() == "content-length" }) { lines.append("Content-Length: \(length.value)") }
        } else if hasBody { lines.append("Content-Length: \(reply.body.count)") }
        if let origin = head.value(of: "origin"), !reply.headers.contains(where: { $0.name.lowercased() == "access-control-allow-origin" }) {
            lines += ["Access-Control-Allow-Origin: \(origin)", "Access-Control-Allow-Credentials: true", "Vary: Origin"]
        }
        let text = lines.joined(separator: "\r\n") + "\r\n\r\n"
        var data = text.data(using: .isoLatin1) ?? Data(text.utf8)
        if hasBody, head.method != "HEAD" { data.append(reply.body) }
        return data
    }

    enum ReplyError: Error { case message(String) }
    private static let silent = "the real server did not answer in time"

    /// 本物の応答をアプリのキャッシュへ残すヘッダ。加工した応答に付けたままだと、本物の印(ETag)で加工後の中身が使い回される
    static let cacheHeaders: Set<String> = ["etag", "last-modified", "expires", "cache-control", "age", "pragma"]

    /// 本物のサーバーの応答を最後まで読む(1xx は飛ばす)
    static func readReply(_ descriptor: Int32, method: String) throws -> StubHTTPReply {
        var received: [UInt8] = []
        var buffer = [UInt8](repeating: 0, count: 64 * 1024)
        while true {
            while StubRequestHead.endOfHead(received) == nil {
                guard received.count <= StubProxy.headLimitBytes else { throw ReplyError.message("the server's response headers are too large") }
                let count = read(descriptor, &buffer, buffer.count)
                if count < 0, errno == EINTR { continue }
                if count < 0, errno == EAGAIN { throw ReplyError.message(silent) }
                guard count > 0 else { throw ReplyError.message("the server closed the connection without a complete response") }
                received += buffer[0..<count]
            }
            guard let end = StubRequestHead.endOfHead(received),
                  let text = String(bytes: received[0..<(end - 4)], encoding: .isoLatin1) else {
                throw ReplyError.message("the server's response is not HTTP/1.x")
            }
            let lines = text.components(separatedBy: "\r\n")
            let parts = lines[0].split(separator: " ", maxSplits: 2)
            guard parts.count >= 2, parts[0].hasPrefix("HTTP/1."), let status = Int(parts[1]) else {
                throw ReplyError.message("the server's response is not HTTP/1.x")
            }
            received.removeFirst(end)
            if (100..<200).contains(status) { continue }
            let headers = StubRequestHead.headers(in: lines)
            func value(_ name: String) -> String? { headers.first { $0.name.lowercased() == name }?.value }
            let framing: StubBodyReader.Framing
            if method == "HEAD" || status == 204 || status == 304 { framing = .none }
            else if StubRequestHead.isChunked(lines) { framing = .chunked }
            else if let length = value("content-length").flatMap(Int.init) { framing = .length(max(0, length)) }
            else { framing = .untilClose }
            let body = StubBodyReader(descriptor, first: received, framing: framing)
            if body.isTooLarge { throw ReplyError.message("the server's response body is larger than \(StubBodyReader.limitBytes / 1_048_576) MiB") }
            if body.isMalformed { throw ReplyError.message("the server's response has broken chunked encoding") }
            if body.timedOut { throw ReplyError.message(silent) }
            guard body.isComplete else { throw ReplyError.message("the server closed the connection in the middle of the response") }
            return StubHTTPReply(status: status, headers: headers.filter {
                !connectionHeaders.contains($0.name.lowercased()) || (method == "HEAD" && $0.name.lowercased() == "content-length")
            }, body: body.decoded)
        }
    }
}

extension StubHTTPRequest {
    /// 別の origin のページ(WebView)が先に送る確認(CORS)への許可。その確認でなければ nil
    public var preflightReply: StubHTTPReply? {
        func value(_ name: String) -> String? { headers.first { $0.name.lowercased() == name }?.value }
        guard method == "OPTIONS", let asked = value("access-control-request-method") else { return nil }
        let names = value("access-control-request-headers").map { StubHeader("Access-Control-Allow-Headers", $0) }
        return StubHTTPReply(status: 204, headers: [StubHeader("Access-Control-Allow-Methods", asked)] + [names].compactMap { $0 })
    }
}
