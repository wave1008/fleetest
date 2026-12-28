// StubProxy.swift
// `x-fleetest-stub: true` のサービスの公開ポートで待ち受け、本物のサーバーへ流す中継。宣言(StubTable)に当たったリクエストだけ応答を差し替える。
// 1接続1リクエスト: リクエストの `Connection` を `close` に書き換える(つなぎっぱなしの2本目以降は見えず、宣言が効かない)。
// HTTP/1.x と読めないもの(TLS・HTTP/2)と WebSocket は手を加えずに流す。

import Darwin
import Foundation

// @unchecked: 格納プロパティは不変(`acceptor` は init の中で1回だけ書く)。可変は LockedValue の中だけ
public final class StubProxy: @unchecked Sendable {
    public let listenPort: UInt16
    private let upstreamPort: UInt16
    private let control: StubControl
    private let findOwner: OwnerFinder
    private var acceptor: AcceptLoop?
    private let stopped = LockedValue(false)
    /// 中継中の接続の fd(client と upstream)。閉じる側は一覧から外してから閉じる = stop() は閉じた番号に触らない
    private let active = LockedValue<Set<Int32>>([])

    /// (接続元のポート, 待ち受けのポート) → 接続を張ったプロセス
    typealias OwnerFinder = @Sendable (UInt16, UInt16) -> ConnectionOwner

    private static let chunkBytes = 64 * 1024
    /// リクエストの行とヘッダの上限(バイト)。サーバーの既定は 8〜16 KB。超えたら中身を見ずにそのまま流す(壊さない)
    static let headLimitBytes = 64 * 1024
    /// 応答を送り終えた後、相手の送り残しを読み捨てる上限(秒)。読まずに閉じると RST で応答ごと捨てられる
    private static let lingerSeconds = 2

    /// `listenAddress:listenPort` で待ち受け、`127.0.0.1:upstreamPort` へ流す。bind できなければ throw
    public convenience init(listenAddress: String, listenPort: UInt16, upstreamPort: UInt16, control: StubControl) throws {
        try self.init(listenAddress: listenAddress, listenPort: listenPort, upstreamPort: upstreamPort, control: control,
                      findOwner: { ConnectionOwner.find(clientPort: $0, serverPort: $1) })
    }

    init(listenAddress: String, listenPort: UInt16, upstreamPort: UInt16, control: StubControl, findOwner: @escaping OwnerFinder) throws {
        self.upstreamPort = upstreamPort
        self.control = control
        self.findOwner = findOwner
        // 0.0.0.0 の bind は、別のプロセスが 127.0.0.1 の同じポートで待っていても成功し、Simulator の通信はそちらへ行く
        if listenAddress == "0.0.0.0", listenPort != 0, Self.isAnswering(port: listenPort) { throw POSIXError(.EADDRINUSE) }
        let fd = socket(AF_INET, SOCK_STREAM, 0)
        guard fd >= 0 else { throw POSIXError(.init(rawValue: errno) ?? .EIO) }
        var one: Int32 = 1
        // 待ち受けに付けて継がせる: accept の前に相手が切った接続は、後からでは付けられず(EINVAL)、書いた時に SIGPIPE で落ちる
        setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &one, socklen_t(MemoryLayout<Int32>.size))
        setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &one, socklen_t(MemoryLayout<Int32>.size))
        var address = Self.address(listenAddress, listenPort)
        let bound = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { Darwin.bind(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) }
        }
        guard bound == 0, Darwin.listen(fd, 128) == 0 else {
            let code = errno
            close(fd)
            throw POSIXError(.init(rawValue: code) ?? .EIO)
        }
        self.listenPort = listenPort == 0 ? Self.name(fd, getsockname)?.port ?? 0 : listenPort
        do {
            acceptor = try AcceptLoop(listener: fd, name: "fleetest-stub-proxy-\(self.listenPort)") { [weak self] client in
                guard let self else { close(client); return false }
                guard self.track(client) else { close(client); return false }
                Thread.detachNewThread { [weak self] in
                    guard let self else { close(client); return }
                    self.serve(client)
                    self.untrackAndClose(client)
                }
                return true
            }
        } catch {
            close(fd)
            throw error
        }
    }

    deinit { requestStop(); acceptor?.requestStop() }

    public func stop() {
        requestStop()
        acceptor?.stop()
    }

    private func requestStop() {
        stopped.withLock { $0 = true }
        active.withLock { for fd in $0 { shutdown(fd, SHUT_RDWR) } }
    }

    private func track(_ fd: Int32) -> Bool {
        var one: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &one, socklen_t(MemoryLayout<Int32>.size))
        return stopped.withLock { isStopped in
            if isStopped { return false }
            active.withLock { _ = $0.insert(fd) }
            return true
        }
    }

    private func untrackAndClose(_ fd: Int32) {
        active.withLock { _ = $0.remove(fd) }
        close(fd)
    }

    // MARK: 1接続

    private func serve(_ client: Int32) {
        var received: [UInt8] = []
        guard var head = Self.readHead(client, into: &received) else {
            if !received.isEmpty { forward(client, first: received) }  // HTTP/1.x ではない = そのまま流す
            return
        }
        let rest = Array(received[head.byteCount...])

        if let token = StubControl.probeToken(target: head.target) {
            control.recordProbe(token: token, owner: owner(of: client))
            Self.write(client, Self.response(status: 204, body: nil, head: head))
            linger(client)
            return
        }
        var delay: Double = 0
        switch decide(client, head) {
        case .drop: return
        case .forward: break
        case .apply(let rule):
            if let status = rule.replyStatus {
                sleep(rule.delaySeconds)
                Self.write(client, Self.response(status: status, body: rule.body, head: head))
                linger(client)
                return
            }
            delay = rule.delaySeconds
        }
        if !head.isWebSocket { head.closeAfterResponse() }
        forward(client, first: head.bytes + rest, holdingResponse: delay)
    }

    private enum Action { case forward, apply(StubRule), drop }

    private func decide(_ client: Int32, _ head: StubRequestHead) -> Action {
        // 宣言しているシナリオが居なければ、持ち主を調べない(中継の費用は往復だけ)
        guard control.hasSessions else { return .forward }
        switch owner(of: client) {
        case .device(let device, _):
            if case .apply(let rule) = control.decide(device: device, method: head.method, target: head.target) { return .apply(rule) }
            return .forward
        case .other: return .forward
        case .notFound:
            // 誰のものか言えないまま本物へ流すと、スタブが効かなかった事実が消える(誤った緑)
            control.noteDropped()
            return .drop
        }
    }

    private func owner(of client: Int32) -> ConnectionOwner {
        guard let peer = Self.name(client, getpeername) else { return .notFound }
        // この Mac の外から(実機)。プロセスは探せない。相手と自分の側が同じアドレス = この Mac から LAN のアドレスでつないだもの
        guard peer.isLoopback || peer.address == Self.name(client, getsockname)?.address else { return .other(process: "another machine") }
        let found = findOwner(peer.port, listenPort)
        // プロセスの一覧を読む間に起きた・終わったものを取りこぼすことがある。相手は応答を待っているのでもう1度だけ見る
        return found == .notFound ? findOwner(peer.port, listenPort) : found
    }

    /// 止められたら早く戻る
    private func sleep(_ seconds: Double) {
        let deadline = ProcessInfo.processInfo.systemUptime + seconds
        while !stopped.value {
            let left = deadline - ProcessInfo.processInfo.systemUptime
            if left <= 0 { return }
            Thread.sleep(forTimeInterval: min(left, 0.1))
        }
    }

    // MARK: 流す

    /// `holdingResponse`: 応答だけを遅らせる秒数。リクエストはすぐ届ける(遅らせると、アプリが諦めた後やシナリオの終わった後に
    /// 注文などが本物のサーバーへ届く)
    private func forward(_ client: Int32, first: [UInt8], holdingResponse delay: Double = 0) {
        let upstream = socket(AF_INET, SOCK_STREAM, 0)
        guard upstream >= 0 else { return }
        guard track(upstream) else { close(upstream); return }
        defer { untrackAndClose(upstream) }
        var address = Self.address("127.0.0.1", upstreamPort)
        let connected = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(upstream, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) }
        }
        guard connected == 0, Self.write(upstream, first) else { return }
        let requestDone = DispatchSemaphore(value: 0)
        Thread.detachNewThread {
            Self.pump(from: client, to: upstream)
            requestDone.signal()
        }
        sleep(delay)
        Self.pump(from: upstream, to: client)
        // サーバーは終えた。相手が閉じるのを待ち続けない(shutdown で読みの途中の pump を起こす)
        if requestDone.wait(timeout: .now() + .seconds(Self.lingerSeconds)) == .timedOut {
            shutdown(client, SHUT_RDWR)
            requestDone.wait()
        }
    }

    private func linger(_ client: Int32) {
        shutdown(client, SHUT_WR)
        var limit = timeval(tv_sec: Self.lingerSeconds, tv_usec: 0)
        setsockopt(client, SOL_SOCKET, SO_RCVTIMEO, &limit, socklen_t(MemoryLayout<timeval>.size))
        var buffer = [UInt8](repeating: 0, count: Self.chunkBytes)
        while read(client, &buffer, buffer.count) > 0 {}
    }

    private static func pump(from source: Int32, to sink: Int32) {
        var buffer = [UInt8](repeating: 0, count: chunkBytes)
        while true {
            let count = read(source, &buffer, buffer.count)
            if count < 0, errno == EINTR { continue }
            guard count > 0 else { shutdown(sink, SHUT_WR); return }
            guard write(sink, buffer[0..<count]) else { shutdown(source, SHUT_RDWR); return }
        }
    }

    @discardableResult
    private static func write(_ fd: Int32, _ bytes: some Collection<UInt8>) -> Bool {
        RunLockLineChannel.writeAll(fd, Data(bytes))
    }

    /// nil = HTTP/1.x のリクエストではない・途中で閉じた(読んだ分は `received`)
    private static func readHead(_ client: Int32, into received: inout [UInt8]) -> StubRequestHead? {
        var buffer = [UInt8](repeating: 0, count: chunkBytes)
        while received.count < headLimitBytes {
            let count = read(client, &buffer, buffer.count)
            if count < 0, errno == EINTR { continue }
            guard count > 0 else { return nil }
            received += buffer[0..<count]
            guard StubRequestHead.couldBeHTTP(received) else { return nil }
            if let head = StubRequestHead(received) { return head }
            if StubRequestHead.endOfHead(received) != nil { return nil }
        }
        return nil
    }

    static func response(status: Int, body: String?, head: StubRequestHead) -> Data {
        let content = Data((body ?? "").utf8)
        var lines = ["HTTP/1.1 \(status) \(HTTPURLResponse.localizedString(forStatusCode: status).capitalized)",
                     "Connection: close"]
        if status != 204, status != 304 {
            if let body {
                let isJSON = StubRule.looksLikeJSON(body)
                lines.append("Content-Type: \(isJSON ? "application/json" : "text/plain; charset=utf-8")")
            }
            lines.append("Content-Length: \(content.count)")
        }
        // 別の origin のページ(WebView)からの呼び出しは、この印が無いと状態コードがページに届かず「通信の失敗」に化ける
        if let origin = head.value(of: "origin") {
            lines += ["Access-Control-Allow-Origin: \(origin)", "Access-Control-Allow-Credentials: true", "Vary: Origin"]
        }
        var data = Data((lines.joined(separator: "\r\n") + "\r\n\r\n").utf8)
        if status != 204, status != 304, head.method != "HEAD" { data.append(content) }
        return data
    }

    // MARK: アドレス

    private static func address(_ host: String, _ port: UInt16) -> sockaddr_in {
        var address = sockaddr_in()
        address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        address.sin_family = sa_family_t(AF_INET)
        address.sin_port = port.bigEndian
        address.sin_addr.s_addr = inet_addr(host)
        return address
    }

    private static func name(_ fd: Int32, _ get: (Int32, UnsafeMutablePointer<sockaddr>, UnsafeMutablePointer<socklen_t>) -> Int32)
        -> (port: UInt16, address: UInt32, isLoopback: Bool)? {
        var address = sockaddr_in()
        var length = socklen_t(MemoryLayout<sockaddr_in>.size)
        let result = withUnsafeMutablePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { get(fd, $0, &length) }
        }
        guard result == 0 else { return nil }
        return (UInt16(bigEndian: address.sin_port), address.sin_addr.s_addr, UInt32(bigEndian: address.sin_addr.s_addr) >> 24 == 127)
    }

    private static func isAnswering(port: UInt16) -> Bool {
        let fd = socket(AF_INET, SOCK_STREAM, 0)
        guard fd >= 0 else { return false }
        defer { close(fd) }
        var target = address("127.0.0.1", port)
        return withUnsafePointer(to: &target) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) }
        } == 0
    }
}

/// リクエスト行とヘッダ。
struct StubRequestHead: Equatable {
    let method: String
    let target: String
    private(set) var lines: [String]
    /// 元の行とヘッダのバイト数(空行を含む)
    let byteCount: Int

    static func endOfHead(_ bytes: [UInt8]) -> Int? {
        Data(bytes).range(of: Data("\r\n\r\n".utf8))?.upperBound
    }

    /// 先頭がメソッド名らしいか。TLS(0x16)や HTTP/2 の前文(PRI)を、続きを待たずに見切る
    static func couldBeHTTP(_ bytes: [UInt8]) -> Bool {
        guard let first = bytes.first, (0x41...0x5A).contains(first) else { return false }
        return !bytes.starts(with: Array("PRI ".utf8))
    }

    init?(_ bytes: [UInt8]) {
        guard Self.couldBeHTTP(bytes), let end = Self.endOfHead(bytes),
              // ヘッダの値は ISO-8859-1 で来うる。1バイト1文字で読み書きして壊さない
              let text = String(bytes: bytes[0..<(end - 4)], encoding: .isoLatin1) else { return nil }
        let lines = text.components(separatedBy: "\r\n")
        let parts = lines[0].split(separator: " ")
        guard parts.count == 3, parts[2].hasPrefix("HTTP/1.") else { return nil }
        method = String(parts[0])
        target = String(parts[1])
        self.lines = lines
        byteCount = end
    }

    func value(of name: String) -> String? {
        for line in lines.dropFirst() {
            guard let colon = line.firstIndex(of: ":"), line[..<colon].lowercased() == name else { continue }
            return line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
        }
        return nil
    }

    var isWebSocket: Bool { value(of: "upgrade")?.lowercased() == "websocket" }

    /// 1リクエストで閉じさせる。`Upgrade: h2c` も外す(切り替わると以後のリクエストが読めない)
    mutating func closeAfterResponse() {
        let removed: Set<String> = ["connection", "keep-alive", "proxy-connection", "upgrade", "http2-settings"]
        lines = [lines[0]] + lines.dropFirst().filter { line in
            guard let colon = line.firstIndex(of: ":") else { return true }
            return !removed.contains(line[..<colon].lowercased())
        } + ["Connection: close"]
    }

    var bytes: [UInt8] { Array((lines.joined(separator: "\r\n") + "\r\n\r\n").data(using: .isoLatin1) ?? Data()) }
}
