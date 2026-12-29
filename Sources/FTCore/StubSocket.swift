// StubSocket.swift
// `fake` が応える WebSocket(RFC 6455 のサーバー側)。中継がフレームを読み書きし、中身への答えはシナリオのプロセスに問い合わせる。
// 拡張(圧縮)は使わない = 握手の応答に Sec-WebSocket-Extensions を書かない。
// ping への返事・分割されたメッセージの組み立てはここで済ませる(シナリオには1つのメッセージとして渡す)。

import CryptoKit
import Darwin
import Foundation

/// 送る1つ。`disconnect` = 閉じる合図を送らずに切る
public enum StubSocketMessage: Codable, Sendable, Equatable { case text(String), data(Data), close, disconnect }

/// シナリオへ問い合わせる出来事
public enum StubSocketEvent: Codable, Sendable, Equatable { case opened, text(String), data(Data) }

enum StubSocketCodec {
    enum Opcode: UInt8 { case continuation = 0, text = 1, data = 2, close = 8, ping = 9, pong = 10 }

    /// 握手の応答。nil = WebSocket の握手として足りない
    static func handshake(for head: StubRequestHead) -> Data? {
        guard head.method == "GET", let key = head.value(of: "sec-websocket-key"), !key.isEmpty,
              head.value(of: "sec-websocket-version") == "13" else { return nil }
        let accept = Data(Insecure.SHA1.hash(data: Data((key + "258EAFA5-E914-47DA-95CA-C5AB0DC85B11").utf8))).base64EncodedString()
        var lines = ["HTTP/1.1 101 Switching Protocols", "Upgrade: websocket", "Connection: Upgrade", "Sec-WebSocket-Accept: \(accept)"]
        // 選ばずに返すと、サブプロトコルを名乗ったブラウザーは接続を失敗にする
        if let offered = head.value(of: "sec-websocket-protocol")?.split(separator: ",").first {
            lines.append("Sec-WebSocket-Protocol: \(offered.trimmingCharacters(in: .whitespaces))")
        }
        return Data((lines.joined(separator: "\r\n") + "\r\n\r\n").utf8)
    }

    /// サーバーからのフレームはマスクしない
    static func frame(_ opcode: Opcode, _ payload: Data) -> Data {
        var frame = Data([0x80 | opcode.rawValue])
        switch payload.count {
        case ..<126: frame.append(UInt8(payload.count))
        case ...0xFFFF: frame.append(126); withUnsafeBytes(of: UInt16(payload.count).bigEndian) { frame.append(contentsOf: $0) }
        default: frame.append(127); withUnsafeBytes(of: UInt64(payload.count).bigEndian) { frame.append(contentsOf: $0) }
        }
        return frame + payload
    }

    static func closeFrame(_ code: UInt16?) -> Data { frame(.close, code.map { withUnsafeBytes(of: $0.bigEndian) { Data($0) } } ?? Data()) }
}

/// アプリからのフレームを読む。1つのスレッドだけが使う
struct StubSocketReader {
    /// 1メッセージの上限(バイト)。本文の上限(`StubBodyReader.limitBytes`)と同じ
    static let limitBytes = StubBodyReader.limitBytes

    enum Item: Equatable {
        case message(StubSocketEvent), ping(Data)
        /// アプリが閉じる合図を送った。`code` = 書いてあれば閉じる理由の番号
        case close(code: UInt16?)
        /// 規格に合わない・大きすぎる。`code` = 閉じる理由の番号
        case violation(code: UInt16, reason: String)
        /// 合図なしに切れた
        case end
    }

    private let descriptor: Int32
    private var buffer: [UInt8]
    private var partial: (opcode: StubSocketCodec.Opcode, payload: [UInt8])?

    /// `first` = 握手と一緒に届いた分
    init(_ descriptor: Int32, first: [UInt8]) { self.descriptor = descriptor; buffer = first }

    mutating func next() -> Item {
        while true {
            guard let start = take(2) else { return .end }
            guard start[0] & 0x70 == 0, let opcode = StubSocketCodec.Opcode(rawValue: start[0] & 0x0F), start[1] & 0x80 != 0 else {
                return .violation(code: 1002, reason: "the app sent a frame that does not follow the WebSocket protocol")
            }
            let isFinal = start[0] & 0x80 != 0, isControl = opcode.rawValue >= 8
            var length = UInt64(start[1] & 0x7F)
            if isControl, !isFinal || length > 125 {
                return .violation(code: 1002, reason: "the app sent a control frame that does not follow the WebSocket protocol")
            }
            if length >= 126 {
                guard let bytes = take(length == 126 ? 2 : 8) else { return .end }
                length = bytes.reduce(0) { $0 << 8 | UInt64($1) }
            }
            guard length <= UInt64(Self.limitBytes), Int(length) + (partial?.payload.count ?? 0) <= Self.limitBytes || isControl else {
                return .violation(code: 1009, reason: "the message is larger than \(Self.limitBytes / 1_048_576) MiB, which a fake cannot receive")
            }
            guard let mask = take(4), var payload = take(Int(length)) else { return .end }
            for index in payload.indices { payload[index] ^= mask[index & 3] }
            switch opcode {
            case .ping: return .ping(Data(payload))
            case .pong: continue
            case .close:
                if payload.isEmpty { return .close(code: nil) }
                let code = payload.count < 2 ? 0 : UInt16(payload[0]) << 8 | UInt16(payload[1])
                // 1004〜1006・1015 は通信に載せてはいけない番号、1016〜2999 は未定義(RFC 6455 7.4)
                guard (1000...1003).contains(code) || (1007...1014).contains(code) || (3000...4999).contains(code) else {
                    return .violation(code: 1002, reason: "the app closed the WebSocket with an invalid code")
                }
                return .close(code: code)
            case .text, .data:
                guard partial == nil else { return .violation(code: 1002, reason: "the app started a message before finishing the previous one") }
                partial = (opcode, payload)
            case .continuation:
                guard partial != nil else { return .violation(code: 1002, reason: "the app sent the rest of a message that was not started") }
                partial?.payload += payload
            }
            guard isFinal, let message = partial else { continue }
            partial = nil
            if message.opcode == .data { return .message(.data(Data(message.payload))) }
            guard let text = String(validatingUTF8Bytes: message.payload) else {
                return .violation(code: 1007, reason: "the app sent a text message that is not UTF-8")
            }
            return .message(.text(text))
        }
    }

    private mutating func take(_ count: Int) -> [UInt8]? {
        var chunk = [UInt8](repeating: 0, count: 64 * 1024)
        while buffer.count < count {
            let read = Darwin.read(descriptor, &chunk, chunk.count)
            if read < 0, errno == EINTR { continue }
            guard read > 0 else { return nil }
            buffer += chunk[0..<read]
        }
        defer { buffer.removeFirst(count) }
        return Array(buffer[0..<count])
    }
}

private extension String {
    init?(validatingUTF8Bytes bytes: [UInt8]) { self.init(bytes: bytes, encoding: .utf8) }
}

/// つながっている WebSocket の書く側。アプリの接続のスレッドと、シナリオからの送信の両方が書く(1フレームずつ直列)
final class StubSocketConnection: Sendable {
    let target: String
    private let descriptor: Int32
    /// true = もう書かない(閉じた・閉じる合図を送った)。**fd を閉じる前に `invalidate()`** = 再利用された番号へ書かない
    private let isEnded = LockedValue(false)
    /// 1フレームを書き終えるまでの上限(秒)。シナリオからの送信の返事(`StubScenarioState.replySeconds`)より短くし、
    /// 「中継が答えない」ではなく「アプリが受け取らない」と言う
    private static let writeSeconds = 5

    init(_ descriptor: Int32, target: String) {
        self.descriptor = descriptor
        self.target = target
        var limit = timeval(tv_sec: 1, tv_usec: 0)  // 進まない1回の write から戻る間隔
        setsockopt(descriptor, SOL_SOCKET, SO_SNDTIMEO, &limit, socklen_t(MemoryLayout<timeval>.size))
    }

    var hasEnded: Bool { isEnded.value }

    /// 戻り値 = 書けた
    @discardableResult
    func send(_ message: StubSocketMessage) -> Bool {
        switch message {
        case .text(let text): return write(StubSocketCodec.frame(.text, Data(text.utf8)))
        case .data(let data): return write(StubSocketCodec.frame(.data, data))
        case .close: return write(StubSocketCodec.closeFrame(1000), ends: true)
        case .disconnect:
            return isEnded.withLock { isEnded in
                if isEnded { return false }
                isEnded = true
                StubProxy.reset(descriptor)
                shutdown(descriptor, SHUT_RD)  // 読んでいるスレッドを起こす。書く側を閉じると RST でなく FIN になる
                return true
            }
        }
    }

    @discardableResult
    func write(_ frame: Data, ends: Bool = false) -> Bool {
        isEnded.withLock { isEnded in
            if isEnded { return false }
            let isWritten = writeWhole(frame)
            // 途中まで書いたフレームの後ろには何も書けない
            if !isWritten { shutdown(descriptor, SHUT_RDWR) }
            isEnded = ends || !isWritten
            return isWritten
        }
    }

    private func writeWhole(_ frame: Data) -> Bool {
        let deadline = ProcessInfo.processInfo.systemUptime + Double(Self.writeSeconds)
        return frame.withUnsafeBytes { raw in
            var offset = 0
            while offset < raw.count {
                // 小分けにする: 少しずつ読む相手への大きな write は、期限を見ないまま続く
                let count = Darwin.write(descriptor, raw.baseAddress! + offset, min(64 * 1024, raw.count - offset))
                if count > 0 { offset += count } else if errno != EINTR, errno != EAGAIN { return false }
                if offset < raw.count, ProcessInfo.processInfo.systemUptime > deadline { return false }
            }
            return true
        }
    }

    func invalidate() { isEnded.value = true }
}
