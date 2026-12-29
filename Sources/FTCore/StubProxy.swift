// StubProxy.swift
// `x-fleetest-stub: true` のサービスの公開ポートで待ち受け、本物のサーバーへ流す中継。宣言(StubTable)に当たったリクエストだけ応答を差し替える。
// 応答を作るブロック(stub の加工・fake)はシナリオのプロセスにあり、ここは問い合わせて待つだけ(状態を持たない)。`x-fleetest-fakes` の待ち受けの本物は、`forwardTo` の外部のサーバーか、無し。
// 1接続1リクエスト: リクエストの `Connection` を `close` に書き換える(つなぎっぱなしの2本目以降は見えず、宣言が効かない)。
// HTTP/1.x と読めないもの(TLS・HTTP/2)は手を加えずに流す。WebSocket も宣言に当たらなければ流す(`stub` に当たれば握手への応答を差し替え、`fake` に当たれば `serveSocket` が応える)。

import Darwin
import Foundation

// @unchecked: 格納プロパティは不変(`acceptor` は init の中で1回だけ書く)。可変は LockedValue の中だけ
public final class StubProxy: @unchecked Sendable {
    public let listenPort: UInt16
    /// 手元の本物のサーバー(コンテナの公開ポート)
    private let upstreamPort: UInt16?
    /// 外部の HTTPS のサーバー(`upstreamPort` とどちらか一方)
    private let external: ExternalUpstream?
    /// 外部のサーバーへ流さなかった・つなげなかった理由
    private let onUnreachable: @Sendable (String) -> Void
    private var hasServer: Bool { upstreamPort != nil || external != nil }
    private let control: StubControl
    private let findOwner: OwnerFinder
    private let serverSilenceSeconds: Int
    private var acceptor: AcceptLoop?
    private let stopped = LockedValue(false)
    /// 中継中の接続の fd(client と upstream)。閉じる側は一覧から外してから閉じる = stop() は閉じた番号に触らない
    private let active = LockedValue<Set<Int32>>([])

    /// (接続元のポート, 待ち受けのポート) → 接続を張ったプロセス
    typealias OwnerFinder = @Sendable (UInt16, UInt16) -> ConnectionOwner

    private static let chunkBytes = 64 * 1024
    /// リクエストの行とヘッダの上限(バイト)。サーバーの既定は 8〜16 KB。超えたら中身を見ずにそのまま流す(壊さない。宣言にも記録にも当たらない)
    static let headLimitBytes = 64 * 1024
    /// 応答を送り終えた後、相手の送り残しを読み捨てる上限(秒)。読まずに閉じると RST で応答ごと捨てられる
    private static let lingerSeconds = 2
    /// `forward()` の先の本物のサーバーが黙っている・外部のサーバーがリクエストを受け取らないのを待つ上限(秒)。`StubControl.answerSeconds` より短くして、
    /// 「ブロックが答えない」ではなく「サーバーが答えない」と言う
    static let serverSilenceSeconds = 25

    /// `listenAddress:listenPort` で待ち受け、`127.0.0.1:upstreamPort` へ流す。bind できなければ throw
    public convenience init(listenAddress: String, listenPort: UInt16, upstreamPort: UInt16?, external: ExternalUpstream? = nil, control: StubControl,
                            onUnreachable: @escaping @Sendable (String) -> Void = { _ in }) throws {
        try self.init(listenAddress: listenAddress, listenPort: listenPort, upstreamPort: upstreamPort, external: external, control: control, onUnreachable: onUnreachable,
                      findOwner: { ConnectionOwner.find(clientPort: $0, serverPort: $1) })
    }

    init(listenAddress: String, listenPort: UInt16, upstreamPort: UInt16?, external: ExternalUpstream? = nil, control: StubControl,
         onUnreachable: @escaping @Sendable (String) -> Void = { _ in },
         serverSilenceSeconds: Int = StubProxy.serverSilenceSeconds, findOwner: @escaping OwnerFinder) throws {
        self.serverSilenceSeconds = serverSilenceSeconds
        self.upstreamPort = upstreamPort
        self.external = external
        self.onUnreachable = onUnreachable
        self.control = control
        self.findOwner = findOwner
        if external != nil { control.noteForwardsOutside() }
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

    /// 中継中の接続の数(client と upstream)
    var connectionCount: Int { active.withLock { $0.count } }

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
        guard let head = Self.readHead(client, into: &received) else {
            if !received.isEmpty { forward(client, first: received, onAnswered: {}) }  // HTTP/1.x ではない = そのまま流す
            return
        }
        let rest = Array(received[head.byteCount...])
        if external != nil, !Self.namesThisMac(head) {
            let reason = "refused a request whose Host is not an IP address or localhost (\(head.value(of: "host") ?? "")); point the app at 127.0.0.1 or 10.0.2.2"
            onUnreachable(reason)
            Self.write(client, Self.response(status: 403, body: "fleetest: \(reason)", head: head))
            return linger(client)
        }

        if let token = StubControl.probeToken(target: head.target) {
            control.recordProbe(token: token, owner: owner(of: client))
            Self.write(client, Self.response(status: 204, body: nil, head: head))
            linger(client)
            return
        }
        // 宣言しているシナリオが居なければ、持ち主を調べない(中継の費用は往復だけ)
        guard control.hasSessions else { return forwardUntouched(client, head: head, rest: rest) }
        switch owner(of: client) {
        case .device(let device, _):
            guard let route = control.route(device: device, method: head.method, target: head.target) else {
                return forwardUntouched(client, head: head, rest: rest)
            }
            serve(client, head: head, rest: rest, route: route)
        case .other: forwardUntouched(client, head: head, rest: rest)
        case .notFound:
            // 誰のものか言えないまま本物へ流すと、代役が効かなかった事実が消える(誤った緑)
            control.noteDropped()
        }
    }

    private func forwardUntouched(_ client: Int32, head: StubRequestHead, rest: [UInt8], session: Int? = nil) {
        guard hasServer else {
            Self.write(client, Self.response(status: 502, body: Self.noServerBody, head: head))
            linger(client)
            return
        }
        var head = head
        if !head.isWebSocket { head.closeAfterResponse() }
        forward(client, first: head.bytes + rest, head: head, session: session, onAnswered: { if let session { control.noteReal(session) } })
    }

    private static let noServerBody = "fleetest: no stub or fake answers this request, and this address has no real server (x-fleetest-fakes without forwardTo)"

    /// 代役を使うシナリオが居るデバイスからのリクエスト
    private func serve(_ client: Int32, head original: StubRequestHead, rest: [UInt8], route: StubRoute) {
        var head = original
        // 本文を待たせたまま許可を待つ相手(`Expect: 100-continue`)には、先に許可を返す(読み終えてから行き先へ渡すため)
        if head.value(of: "expect")?.lowercased() == "100-continue" {
            Self.write(client, Data("HTTP/1.1 100 Continue\r\n\r\n".utf8))
            head.remove(["expect"])
        }
        let isUntouched = route.rule == nil && route.fake == nil
        let body = head.isWebSocket ? nil : StubBodyReader(client, first: rest, framing: head.bodyFraming)
        let isUnreadable = body.map { $0.isTooLarge || $0.isMalformed } ?? false
        if let body, !body.isComplete, !isUnreadable { return }  // 送り終える前に切れた
        control.record(StubHTTPRequest(method: head.method, target: head.target, headers: head.headers, body: body?.decoded ?? Data(),
                                       bodyOmitted: isUnreadable), in: route.session)
        let raw = body?.raw ?? rest

        if isUntouched {
            // 本物が無い待ち受けで stub だけを使うとき、確認に応えないとページは本番のリクエストを送らない
            if !hasServer, let allowed = StubHTTPRequest(
                method: head.method, target: head.target, headers: head.headers, body: Data()).preflightReply {
                Self.write(client, StubHTTPMessage.encode(allowed, for: head))
                return linger(client)
            }
            if !hasServer { control.noteUnserved(route.session, method: head.method, target: head.target) }
            return forwardUntouched(client, head: head, rest: raw, session: route.session)
        }
        // 終わったシナリオの応答を次のシナリオへ届けない: シナリオの接続が閉じたら、この接続も切る
        guard let detach = control.attach(client, to: route.session) else { return }
        defer { detach() }

        let what = "\(head.method) \(StubTable.hidingQueryValues(head.target))"
        let delay = route.rule?.delaySeconds ?? 0
        func finish(_ reply: StubHTTPReply, isFake: Bool, note: String) {
            sleep(delay, session: route.session)
            guard control.isOpen(route.session) else { return }
            var facts = [note]
            if delay > 0 { facts.append("delayed \(FTSeconds.format(delay))s") }
            let shown = facts.filter { !$0.isEmpty }.joined(separator: ", ")
            // 書く前に知らせる: 応答を見て次へ進んだステップより後に届くと、次のステップの下に出る
            control.note(StubExchange(isFake: isFake, text: "\(what) → \(reply.disconnect ? "disconnected" : String(reply.status))"
                                      + (shown.isEmpty ? "" : " (\(shown))")), to: route.session)
            if reply.disconnect { return Self.reset(client) }
            Self.write(client, StubHTTPMessage.encode(reply, for: head))
            linger(client)
        }
        func ask(_ handler: Int, fetch: @escaping () -> Result<StubHTTPReply, StubDeclarationError>) -> StubHTTPReply? {
            if body?.isTooLarge == true {
                control.reportProblem("\(what): the request body is larger than \(StubBodyReader.limitBytes / 1_048_576) MiB,"
                                      + " which a block or a fake cannot receive", to: route.session)
                return StubHTTPReply(status: 413)
            }
            if body?.isMalformed == true {
                control.reportProblem("\(what): the request body has broken chunked encoding", to: route.session)
                return StubHTTPReply(status: 400)
            }
            let request = StubHTTPRequest(method: head.method, target: head.target, headers: head.headers, body: body?.decoded ?? Data())
            return control.ask(StubCall(handler: handler, request: request), session: route.session, what: what, fetch: fetch)
        }
        func askFake(_ fake: StubFake) -> StubHTTPReply? {
            control.noteConsulted(fake, in: route.session)
            return ask(fake.handler) { .failure(.init("a fake has no real server to forward to")) }
        }

        // 応答を変えない(遅らせるだけの)stub は、つながるのを遅らせる
        if head.isWebSocket, let fake = route.fake, route.rule.map({ $0.replyStatus == nil && $0.handler == nil && !$0.disconnect }) ?? true {
            sleep(delay, session: route.session)
            if route.rule != nil { control.noteConsulted(fake, in: route.session) }
            return serveSocket(client, head: head, first: rest, fake: fake, session: route.session)
        }
        guard let rule = route.rule else {
            guard let fake = route.fake, let reply = askFake(fake) else { return }
            control.note(StubExchange(isFake: true, text: "\(fake.name) \(what) → \(reply.disconnect ? "disconnected" : String(reply.status))"),
                         to: route.session)
            if reply.disconnect { return Self.reset(client) }
            Self.write(client, StubHTTPMessage.encode(reply, for: head))
            linger(client)
            return
        }
        if rule.disconnect {
            return finish(StubHTTPReply(status: 0, disconnect: true), isFake: false, note: "not sent to the server")
        }
        if let status = rule.replyStatus {
            return finish(Self.fixedReply(status: status, body: rule.body), isFake: false, note: "fixed, not sent to the server")
        }
        let source = route.fake == nil ? "real response" : "\(route.fake!.name) fake's response"
        if let handler = rule.handler {
            let fetched = LockedValue(false), abandoned = LockedValue(false)
            // `ask` は fetch をこのスレッドで動かす(fake への問い合わせも入れ子で同じ)
            guard let reply = ask(handler, fetch: {
                fetched.value = true
                if let fake = route.fake {
                    if head.isWebSocket { return .failure(.init("a stub cannot change a WebSocket that the fake \(fake.name) answers")) }
                    return askFake(fake).map(Result.success) ?? .failure(.init("the fake \(fake.name) did not answer"))
                }
                let result = self.fetch(client, head: head, body: raw, session: route.session)
                if case .failure(let error) = result, error.isAbandoned { abandoned.value = true }
                return result
            }) else { return }
            if abandoned.value {
                return control.note(StubExchange(isFake: false, text: "\(what) → no response (the app closed the connection first)"), to: route.session)
            }
            let note = switch (fetched.value, reply.disconnect) {
            case (true, true): route.fake == nil ? "the server answered, but the response was dropped" : "the \(route.fake!.name) fake's response was dropped"
            case (true, false): "\(source) modified"
            case (false, true): "not sent to the server"
            case (false, false): "made by the block, not sent to the server"
            }
            return finish(reply, isFake: false, note: note)
        }
        // 遅延だけ
        if let fake = route.fake {
            guard let reply = askFake(fake) else { return }
            return finish(reply, isFake: false, note: source)
        }
        guard hasServer else {
            control.noteUnserved(route.session, method: head.method, target: head.target)
            return finish(Self.fixedReply(status: 502, body: Self.noServerBody), isFake: false, note: "no real server")
        }
        if !head.isWebSocket { head.closeAfterResponse() }
        forward(client, first: head.bytes + raw, head: head, holdingResponse: delay, session: route.session, onAbandoned: { reason in
            control.note(StubExchange(isFake: false, text: "\(what) → no response (\(reason))"), to: route.session)
        }, onAnswered: {
            control.note(StubExchange(isFake: false, text: "\(what) → the real response, delayed \(FTSeconds.format(delay))s"), to: route.session)
        })
    }

    /// fake が応える WebSocket を、どちらかが閉じるまで受け持つ
    private func serveSocket(_ client: Int32, head: StubRequestHead, first: [UInt8], fake: StubFake, session: Int) {
        let path = StubTable.hidingQueryValues(head.target), what = "WebSocket \(path)"
        func note(_ text: String) { control.note(StubExchange(isFake: true, text: "\(fake.name) \(what) → \(text)"), to: session) }
        func ask(_ event: StubSocketEvent) -> StubHTTPReply? {
            let request = StubHTTPRequest(method: head.method, target: head.target, headers: head.headers, body: Data(), socket: event)
            return control.ask(StubCall(handler: fake.handler, request: request), session: session, what: what) {
                .failure(.init("a fake has no real server to forward to"))
            }
        }
        guard let handshake = StubSocketCodec.handshake(for: head) else {
            control.reportProblem("\(what): the app's request to open a WebSocket is not valid", to: session)
            Self.write(client, Self.response(status: 400, body: "fleetest: not a valid WebSocket handshake", head: head))
            return linger(client)
        }
        guard let opened = ask(.opened) else { return }
        guard opened.status == 101 else {
            note("\(opened.status)")
            Self.write(client, StubHTTPMessage.encode(opened, for: head))
            return linger(client)
        }
        let socket = StubSocketConnection(client, target: head.target)
        defer { socket.invalidate() }
        /// ログに出す件数。閉じる合図は数えない
        func answer(_ event: String, _ messages: [StubSocketMessage]) {
            let count = messages.filter { $0 != .close && $0 != .disconnect }.count
            let end = messages.contains(.disconnect) ? ", disconnected" : messages.contains(.close) ? ", closed" : ""
            note("\(event), sent \(count) message(s)\(end)")
            let unsent = messages.filter { !socket.send($0) }.count
            if unsent > 0 { note("\(unsent) message(s) could not be sent (the app closed the connection or stopped reading)") }
        }
        guard Self.write(client, handshake) else { return }
        answer("connected", opened.messages)
        // 接続したときのメッセージより前に、シナリオからの送信を割り込ませない
        guard let detach = control.attach(socket, to: session) else { return }
        defer { detach() }
        var reader = StubSocketReader(client, first: first)
        while true {
            switch reader.next() {
            case .end: return
            case .ping(let payload): socket.write(StubSocketCodec.frame(.pong, payload))
            case .close(let code):
                socket.write(StubSocketCodec.closeFrame(code), ends: true)  // 同じ番号を返す(ページの CloseEvent.code になる)。こちらから閉じた後なら何も書かない
                return linger(client)
            case .violation(let code, let reason):
                if !socket.hasEnded { control.reportProblem("\(what): \(reason)", to: session) }
                socket.write(StubSocketCodec.closeFrame(code), ends: true)
                return linger(client)
            case .message(let event):
                if socket.hasEnded { continue }
                guard let reply = ask(event) else { return }
                guard reply.status == 101 else {  // 処理の中の誤り(シナリオの失敗として報告済み)
                    socket.write(StubSocketCodec.closeFrame(1011), ends: true)
                    return linger(client)
                }
                answer("received a message", reply.messages)
            }
        }
    }

    /// 本物のサーバーの応答を1つ受け取る(加工のため)
    private func fetch(_ client: Int32, head original: StubRequestHead, body: [UInt8], session: Int) -> Result<StubHTTPReply, StubDeclarationError> {
        guard hasServer else { return .failure(.init("this address has no real server (x-fleetest-fakes), so there is nothing to forward to")) }
        if let reason = external?.refusal(method: original.method, target: original.target) { return .failure(.init("the relay \(reason)")) }
        let started = ProcessInfo.processInfo.systemUptime
        let upstream: Int32, failure: LockedValue<String?>
        switch connectUpstream() {
        case .success(let connected): (upstream, failure) = connected
        case .failure(let error): return .failure(error)
        }
        // つなぐのにかかった分も黙っている時間に数える(`StubControl.answerSeconds` に近づけない)。本文を送る時間は数えていない
        let silence = max(1, serverSilenceSeconds - Int(ProcessInfo.processInfo.systemUptime - started))
        defer { untrackAndClose(upstream) }
        // シナリオが終わったら、黙っているサーバーを待つのもやめる
        guard let detach = control.attach(upstream, to: session) else { return .failure(.init("the scenario has ended")) }
        defer { detach() }
        var limit = timeval(tv_sec: silence, tv_usec: 0)
        setsockopt(upstream, SOL_SOCKET, SO_RCVTIMEO, &limit, socklen_t(MemoryLayout<timeval>.size))
        var head = original
        head.closeAfterResponse()
        // 圧縮された本文・「変わっていない」(304)では加工する中身が無い
        head.remove(["accept-encoding", "if-none-match", "if-modified-since"])
        let request = head.bytes + body
        func readReply() throws -> StubHTTPReply {
            var reply = try StubHTTPMessage.readReply(upstream, method: head.method)
            reply.headers.removeAll { StubHTTPMessage.cacheHeaders.contains($0.name.lowercased()) }
            return reply
        }
        let abandoned = StubDeclarationError("the app closed the connection before the request was sent", isAbandoned: true)
        if external != nil, Self.hasClosed(client) { return .failure(abandoned) }
        let isSent = external != nil ? Self.write(upstream, request[...], whileOpen: client, stallSeconds: silence) : Self.write(upstream, request)
        if !isSent {
            let unsent = StubDeclarationError("cannot send the request to the real server")
            guard external != nil else { return .failure(unsent) }
            // サーバーの側から切れたのなら、アプリも閉じていてもサーバーの不調として言う
            if failure.value == nil, Self.hasClosed(client) { return .failure(abandoned) }
            // 本文を読み切らずに答えた相手の応答は、もう届いている
            limit = timeval(tv_sec: 1, tv_usec: 0)
            setsockopt(upstream, SOL_SOCKET, SO_RCVTIMEO, &limit, socklen_t(MemoryLayout<timeval>.size))
            return (try? readReply()).map(Result.success) ?? .failure(unsent)
        }
        do {
            return .success(try readReply())
        } catch StubHTTPMessage.ReplyError.message(let reason) {
            return .failure(.init(failure.value.map { "\(reason) (\($0))" } ?? reason))
        } catch { return .failure(.init("\(error)")) }
    }

    /// 応答を返さずに切る(RST)。FIN で閉じると、空の応答と読むクライアントがある
    static func reset(_ client: Int32) {
        var option = Darwin.linger(l_onoff: 1, l_linger: 0)
        setsockopt(client, SOL_SOCKET, SO_LINGER, &option, socklen_t(MemoryLayout<Darwin.linger>.size))
    }

    static func fixedReply(status: Int, body: String?) -> StubHTTPReply {
        let type = body.map { StubHeader("Content-Type", StubRule.looksLikeJSON($0) ? "application/json" : "text/plain; charset=utf-8") }
        return StubHTTPReply(status: status, headers: [type].compactMap { $0 }, body: Data((body ?? "").utf8))
    }

    /// ブラウザーの Web ページが、自分の名前の向き先を 127.0.0.1 に変えて外部のサーバーの応答を読むのを防ぐ(DNS リバインディング)。
    /// そのときの Host はページの名前になる
    static func namesThisMac(_ head: StubRequestHead) -> Bool {
        guard let host = head.value(of: "host"), !host.isEmpty else { return true }
        guard let name = URLComponents(string: "http://" + host)?.host?.lowercased() else { return false }
        return name == "localhost" || ProxyDestinationPolicy.parseAddress(name.trimmingCharacters(in: ["[", "]"])) != nil
    }

    private func owner(of client: Int32) -> ConnectionOwner {
        guard let peer = Self.name(client, getpeername) else { return .notFound }
        // この Mac の外から(実機)。プロセスは探せない。相手と自分の側が同じアドレス = この Mac から LAN のアドレスでつないだもの
        guard peer.isLoopback || peer.address == Self.name(client, getsockname)?.address else { return .other(process: "another machine") }
        let found = findOwner(peer.port, listenPort)
        // プロセスの一覧を読む間に起きた・終わったものを取りこぼすことがある。相手は応答を待っているのでもう1度だけ見る
        return found == .notFound ? findOwner(peer.port, listenPort) : found
    }

    /// 止められたら・待たせたシナリオが終わったら早く戻る
    private func sleep(_ seconds: Double, session: Int? = nil) {
        let deadline = ProcessInfo.processInfo.systemUptime + seconds
        while !stopped.value, session.map(control.isOpen) ?? true {
            let left = deadline - ProcessInfo.processInfo.systemUptime
            if left <= 0 { return }
            Thread.sleep(forTimeInterval: min(left, 0.1))
        }
    }

    // MARK: 流す

    /// `onAnswered`: 応答の最初のバイトが届いた後・アプリへ書く前に呼ぶ。`holdingResponse`: 応答だけを遅らせる秒数。リクエストはすぐ届ける(遅らせると、アプリが諦めた後やシナリオの終わった後に
    /// 注文などが本物のサーバーへ届く)
    private func forward(_ client: Int32, first: [UInt8], head: StubRequestHead? = nil, holdingResponse delay: Double = 0, session: Int? = nil,
                         onAbandoned: (String) -> Void = { _ in }, onAnswered: () -> Void) {
        if external != nil, head == nil {  // 外部へは送れない(Host を書き換えられない)
            // ヘッダの途中で閉じただけ
            if StubRequestHead.couldBeHTTP(first), first.count < Self.headLimitBytes, StubRequestHead.endOfHead(first) == nil { return }
            return onUnreachable("cannot forward a connection that is not readable as HTTP/1.x"
                                 + " (point the app at http://, not https://; headers are limited to \(Self.headLimitBytes / 1024) KiB)")
        }
        if let external, let head, let reason = external.refusal(method: head.method, target: head.target) {
            if let session { control.reportProblem("the relay \(reason)", to: session) }
            // 送り主を調べるのは止めたときだけ(流すリクエストの費用は増えない)
            else if control.hasWatchers, case .device(let device, _) = owner(of: client) { control.reportProblem("the relay \(reason)", on: device) }
            onUnreachable("\(reason); the app got 403")
            Self.write(client, Self.response(status: 403, body: "fleetest: \(reason)", head: head))
            return linger(client)
        }
        // 外部のサーバーから応答が無かったことは、理由を 502 で言う(手元のサーバーが居なければ閉じるだけ = 拒否と同じ見え方)
        func answerUnreachable(_ reason: String) {
            if stopped.value { return }
            if let session, let head { control.noteUnreachable(session, method: head.method, target: head.target, reason: reason) }
            guard !Self.hasClosed(client) else { return onUnreachable(reason) }
            onUnreachable("\(reason); the app got 502")
            if let head { Self.write(client, Self.response(status: 502, body: "fleetest: \(reason)", head: head)) }
            linger(client)
        }
        let upstream: Int32, failure: LockedValue<String?>
        switch connectUpstream() {
        case .success(let connected): (upstream, failure) = connected
        case .failure(let error):
            if external != nil { answerUnreachable(error.message) }
            return
        }
        defer { untrackAndClose(upstream) }
        // 外部へつなぐ間(最大で数秒)に、シナリオが終わった・アプリが諦めたリクエストは送らない(後から注文などが届く)
        if external != nil, !(session.map(control.isOpen) ?? true) || Self.hasClosed(client) {
            onAbandoned("the app closed the connection first")
            return
        }
        let isExternal = external != nil, stallSeconds = serverSilenceSeconds
        guard isExternal || Self.write(upstream, first) else { return }
        let requestDone = DispatchSemaphore(value: 0)
        Thread.detachNewThread {
            // 外部の相手は、本文を読み切らずに答えることがある(413 など) → 送りながら応答を読む
            if !isExternal || Self.write(upstream, first[...], whileOpen: client, stallSeconds: stallSeconds) {
                Self.pump(from: client, to: upstream, stallSeconds: isExternal ? stallSeconds : nil)
            } else {
                shutdown(upstream, SHUT_RDWR)
            }
            requestDone.signal()
        }
        sleep(delay, session: session)
        let isAnswered = Self.pump(from: upstream, to: client, closesEmpty: !isExternal, onFirst: onAnswered)
        if isExternal, !isAnswered, Self.hasClosed(client) { onAbandoned("the app had closed the connection before a response arrived") }  // どちらが先に切ったかは分からない
        else if let external, !isAnswered, session.map(control.isOpen) ?? true {
            // 再送はしない(届いたかもしれない)
            // どちらの側から切れたか(受け取られずにこちらが諦めた場合もある)は言わない
            answerUnreachable("the connection to \(external.origin) ended without a response (\(failure.value ?? "no reason given"));"
                              + " the request may have reached it")
        }
        // サーバーは終えた。相手が閉じるのを待ち続けない(shutdown で読みの途中の pump を起こす)
        if requestDone.wait(timeout: .now() + .seconds(Self.lingerSeconds)) == .timedOut {
            shutdown(client, SHUT_RDWR)
            requestDone.wait()
        }
    }

    /// 相手が閉じたか(送る側だけを閉じた場合も)。読み残しのバイトがあっても分かるように、読まずに見る
    static func hasClosed(_ fd: Int32) -> Bool {
        var state = pollfd(fd: fd, events: Int16(POLLIN), revents: 0)
        return poll(&state, 1, 0) > 0 && state.revents & Int16(POLLHUP | POLLERR | POLLNVAL) != 0
    }

    /// 外部の相手が受け取らない間も、`client` が閉じたら諦める(手元のサーバーと違い、相手の終わりを当てにできない)。
    /// `client` の送り残しがあると閉じた合図(FIN)がその後ろで止まって届かないので、1バイトも進まない時間にも上限を置く
    private static func write(_ fd: Int32, _ bytes: ArraySlice<UInt8>, whileOpen client: Int32, stallSeconds: Int) -> Bool {
        var left = bytes
        var progressed = ProcessInfo.processInfo.systemUptime
        // 閉じたことに気づくまでの遅れ(マイクロ秒)。macOS の send は MSG_DONTWAIT を付けても止まる(実測)ので、期限で戻らせる
        var limit = timeval(tv_sec: 0, tv_usec: 500_000)
        setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &limit, socklen_t(MemoryLayout<timeval>.size))
        while !left.isEmpty {
            let count = left.withUnsafeBytes { Darwin.write(fd, $0.baseAddress, $0.count) }
            if count > 0 {
                left = left.dropFirst(count)
                progressed = ProcessInfo.processInfo.systemUptime
                continue
            }
            guard count < 0, errno == EAGAIN || errno == EINTR else { return false }
            if hasClosed(client) || ProcessInfo.processInfo.systemUptime - progressed > Double(stallSeconds) { return false }
        }
        return true
    }

    /// 閉じるのは呼び手(`untrackAndClose`)
    private func connectUpstream() -> Result<(Int32, LockedValue<String?>), StubDeclarationError> {
        if let external {
            switch external.open() {
            case .success(let upstream):
                guard track(upstream.fd) else { close(upstream.fd); return .failure(.init("the relay has stopped")) }
                return .success((upstream.fd, upstream.failure))
            case .failure(let error): return .failure(error)
            }
        }
        let refused = StubDeclarationError("cannot connect to the real server")
        guard let upstreamPort else { return .failure(refused) }
        let upstream = socket(AF_INET, SOCK_STREAM, 0)
        guard upstream >= 0 else { return .failure(refused) }
        guard track(upstream) else { close(upstream); return .failure(refused) }
        var address = Self.address("127.0.0.1", upstreamPort)
        let connected = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(upstream, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) }
        }
        guard connected == 0 else { untrackAndClose(upstream); return .failure(refused) }
        return .success((upstream, LockedValue(nil)))
    }

    private func linger(_ client: Int32) {
        shutdown(client, SHUT_WR)
        var limit = timeval(tv_sec: Self.lingerSeconds, tv_usec: 0)
        setsockopt(client, SOL_SOCKET, SO_RCVTIMEO, &limit, socklen_t(MemoryLayout<timeval>.size))
        var buffer = [UInt8](repeating: 0, count: Self.chunkBytes)
        while read(client, &buffer, buffer.count) > 0 {}
    }

    /// 戻り値 = 1バイトでも流したか。`closesEmpty` false = 1バイトも流れずに終わったら `sink` を閉じない(呼び手が代わりに答える)
    @discardableResult
    private static func pump(from source: Int32, to sink: Int32, stallSeconds: Int? = nil, closesEmpty: Bool = true, onFirst: () -> Void = {}) -> Bool {
        var hasFlowed = false
        var buffer = [UInt8](repeating: 0, count: chunkBytes)
        while true {
            let count = read(source, &buffer, buffer.count)
            if count < 0, errno == EINTR { continue }
            guard count > 0 else {
                if hasFlowed || closesEmpty { shutdown(sink, SHUT_WR) }
                return hasFlowed
            }
            if !hasFlowed { hasFlowed = true; onFirst() }
            let written = stallSeconds.map { write(sink, buffer[0..<count], whileOpen: source, stallSeconds: $0) } ?? write(sink, buffer[0..<count])
            guard written else {
                // 外部の相手が受け取らない: 応答を待っている側を起こす(アプリへは、そちらが 502 を返す)
                shutdown(stallSeconds == nil ? source : sink, SHUT_RDWR)
                return hasFlowed
            }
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
        StubHTTPMessage.encode(fixedReply(status: status, body: body), for: head)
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

    var headers: [StubHeader] { Self.headers(in: lines) }

    static func headers(in lines: [String]) -> [StubHeader] {
        lines.dropFirst().compactMap { line in
            line.firstIndex(of: ":").map {
                StubHeader(String(line[..<$0]), line[line.index(after: $0)...].trimmingCharacters(in: .whitespaces))
            }
        }
    }

    /// `Transfer-Encoding` は複数の行に分けて書ける
    static func isChunked(_ lines: [String]) -> Bool {
        headers(in: lines).contains { $0.name.lowercased() == "transfer-encoding" && $0.value.lowercased().contains("chunked") }
    }

    var bodyFraming: StubBodyReader.Framing {
        if Self.isChunked(lines) { return .chunked }
        guard let length = value(of: "content-length").flatMap({ Int($0) }), length > 0 else { return .none }
        return .length(length)
    }

    /// `names` は小文字
    mutating func remove(_ names: Set<String>) {
        lines = [lines[0]] + lines.dropFirst().filter { line in
            guard let colon = line.firstIndex(of: ":") else { return true }
            return !names.contains(line[..<colon].lowercased())
        }
    }

    /// 1リクエストで閉じさせる。`Upgrade: h2c` も外す(切り替わると以後のリクエストが読めない)
    mutating func closeAfterResponse() {
        remove(["connection", "keep-alive", "proxy-connection", "upgrade", "http2-settings"])
        lines.append("Connection: close")
    }

    var bytes: [UInt8] { Array((lines.joined(separator: "\r\n") + "\r\n\r\n").data(using: .isoLatin1) ?? Data()) }
}
