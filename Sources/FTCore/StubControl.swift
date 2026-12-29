// StubControl.swift
// シナリオのプロセス(StubClient)が中継(StubProxy)へ宣言を伝え、中継がシナリオのブロックへ問い合わせる口。サービスを起こしたプロセス
// (run / `services up` の常駐)が unix ソケットで待つ。ワイヤは StubWire.swift。**接続が閉じたら宣言は消える**
// (シナリオが途中で死んでも、次のシナリオへ残らない)。
// ソケットのパスはワークスペースから決まる(`socketPath(workspaceRoot:)`)= 同じサーバーを使う別のプロジェクト・別のプロセスが起こしたサービスにも届く。

import CryptoKit
import Darwin
import Foundation

/// 子へ渡す「スタブの口」(`DeviceSessionHandoff.stubs`)。
public enum StubAccess: Codable, Sendable, Equatable {
    case socket(path: String, device: StubDevice)
    /// `stub` を呼んだ行で、この理由(英語)で失敗にする
    case unavailable(reason: String)

    public static let notRunning = "no stub relay is running for this workspace."
        + " Add `x-fleetest-stub: true` to the service (or x-fleetest-fakes for an address without a server in compose.yaml; its forwardTo sends the rest to an external HTTPS server; besides GET, HEAD and OPTIONS, only what forwardWrites lists) in scripts/compose.yaml; the relay runs while the services are up"
        + " (a run starts them; when running one scenario on its own, start them first with `fleetest services up`)"
    public static let physicalDevice = "stub and fake work only on iOS Simulators and Android Emulators (this is a physical device)."
        + " Exclude physical devices from this test with @ExcludesDevice(.physical)"

    public static func resolve(workspaceRoot: URL, connection: DriverConnection,
                               socketExists: (String) -> Bool = { FileManager.default.fileExists(atPath: $0) }) -> StubAccess {
        if connection.physical { return .unavailable(reason: physicalDevice) }
        let device: StubDevice
        if connection.platform == "android" {
            guard let serial = connection.serial, serial.hasPrefix("emulator-") else { return .unavailable(reason: physicalDevice) }
            device = .emulator(serial: serial)
        } else {
            guard let udid = connection.udid else {
                return .unavailable(reason: "the Simulator's UDID is unknown on this launch path; run with a profile or with --udid")
            }
            device = .simulator(udid: udid.uppercased())
        }
        let path = StubControl.socketPath(workspaceRoot: workspaceRoot)
        return socketExists(path) ? .socket(path: path, device: device) : .unavailable(reason: notRunning)
    }

    var socketPath: String? { if case .socket(let path, _) = self { return path } else { return nil } }
}

/// 宣言の表と、シナリオからの接続を受ける口。
public final class StubControl: Sendable {
    /// Emulator のゲストから中継へ、この番号のポートの `probeTarget(token)` を1回要求する。届けられなければ理由(英語)
    public typealias EmulatorProbe = @Sendable (_ serial: String, _ port: UInt16, _ target: String) -> String?

    private let table = LockedValue(StubTable())
    private let probes = LockedValue<[String: ConnectionOwner]>([:])
    /// 通信元を見分けられると確かめた Emulator(シリアル → qemu の pid)。起動し直すと pid が変わる = 確かめ直す
    private let verified = LockedValue<[String: pid_t]>([:])
    private let emulatorProbe: EmulatorProbe
    private let ports = LockedValue<[UInt16]>([])
    private let listener = LockedValue<(loop: AcceptLoop, path: String)?>(nil)
    private let connections = LockedValue<Set<Int32>>([])

    /// ブロック・fake の1回の答えを待つ上限(秒)。本物のサーバーの応答を取り寄せる時間を含む。アプリの通信の時間切れ(実例 10 秒・iOS の既定 60 秒)
    /// の間で、これより長く黙る処理は書き間違いとみなす。尽きたら接続を切り、シナリオを失敗にする
    public static let answerSeconds: Double = 30

    /// 1シナリオの接続。`calls` = 答えを待っている問い合わせ
    private final class Session: Sendable {
        let channel: StubLineChannel
        let calls = LockedValue<[Int: Mailbox]>([:])
        let nextCall = LockedValue(0)
        /// このシナリオの代役が応えている途中のアプリの接続。**閉じる前に外す**(`detach`)= ここにある番号は生きている
        let clients = LockedValue<Set<Int32>?>([])
        /// fake が応えている WebSocket(接続したときの送信を終えたもの)
        let sockets = LockedValue<[ObjectIdentifier: StubSocketConnection]>([:])
        init(channel: StubLineChannel) { self.channel = channel }
    }

    /// 問い合わせ1回の受け箱
    private final class Mailbox: Sendable {
        enum Letter: Sendable { case fetch, answer(StubHTTPReply), closed }
        private let letters = LockedValue<[Letter]>([])
        private let arrived = DispatchSemaphore(value: 0)
        func post(_ letter: Letter) { letters.withLock { $0.append(letter) }; arrived.signal() }
        /// nil = 期限切れ
        func next(until deadline: DispatchTime) -> Letter? {
            arrived.wait(timeout: deadline) == .success ? letters.withLock { $0.removeFirst() } : nil
        }
    }

    private let links = LockedValue<[Int: Session]>([:])
    /// 送らなかった書き込みを知らせる相手(代役を宣言していないシナリオを含む)
    private let watchers = LockedValue<[ObjectIdentifier: (device: StubDevice, channel: StubLineChannel)]>([:])
    private let forwardsOutside = LockedValue(false)

    public init(emulatorProbe: @escaping EmulatorProbe) { self.emulatorProbe = emulatorProbe }

    /// ユーザーごとの一時フォルダ(環境変数 TMPDIR に依らない = ターミナル・MCP・ssh のどこから見ても同じ)
    public static func socketPath(workspaceRoot: URL) -> String {
        var buffer = [CChar](repeating: 0, count: Int(PATH_MAX))
        let length = confstr(_CS_DARWIN_USER_TEMP_DIR, &buffer, buffer.count)
        let base = length > 0 ? String(cString: buffer) : "/tmp/"
        let real = realpath(workspaceRoot.path, nil).map { pointer -> String in
            defer { free(pointer) }
            return String(cString: pointer)
        } ?? workspaceRoot.path
        let digest = SHA256.hash(data: Data(real.utf8)).map { String(format: "%02x", $0) }.joined().prefix(12)
        return base + "fleetest-stub-\(digest).sock"
    }

    // MARK: 中継から

    var hasSessions: Bool { table.withLock { $0.hasSessions } }
    func isOpen(_ session: Int) -> Bool { table.withLock { $0.isOpen(session) } }
    func route(device: StubDevice, method: String, target: String) -> StubRoute? {
        table.withLock { $0.route(device: device, method: method, target: target) }
    }
    func noteDropped() { table.withLock { $0.noteDropped() } }
    func noteReal(_ session: Int) { table.withLock { $0.noteReal(session) } }
    func noteUnserved(_ session: Int, method: String, target: String) {
        table.withLock { $0.noteUnserved(session, method: method, target: target) }
    }
    func noteUnreachable(_ session: Int, method: String, target: String, reason: String) {
        table.withLock { $0.noteUnreachable(session, method: method, target: target, reason: reason) }
    }
    func noteConsulted(_ fake: StubFake, in session: Int) { table.withLock { $0.noteConsulted(fake, in: session) } }
    func record(_ request: StubHTTPRequest, in session: Int) { table.withLock { $0.record(request, in: session) } }
    func note(_ exchange: StubExchange, to session: Int) { link(session)?.channel.send(StubRelayLine.exchange(exchange)) }
    func reportProblem(_ message: String, to session: Int) { link(session)?.channel.send(StubRelayLine.problem(message)) }

    /// 外部のサーバーへ流す中継がある(`StubProxy` が作られるときに呼ぶ)
    func noteForwardsOutside() { forwardsOutside.value = true }
    var hasWatchers: Bool { watchers.withLock { !$0.isEmpty } }
    /// 代役を宣言していないシナリオへ知らせる(宣言しているシナリオには `reportProblem(_:to:)`)
    func reportProblem(_ message: String, on device: StubDevice) {
        for watcher in watchers.withLock({ $0.values.filter { $0.device == device } }) { watcher.channel.send(StubRelayLine.problem(message)) }
    }

    private func link(_ session: Int) -> Session? { links.withLock { $0[session] } }

    /// シナリオが終わったら切るアプリの接続を預ける。戻り値は**番号を閉じる前に**呼んで外す(閉じた番号は再利用される)。nil = もう終わっている
    func attach(_ client: Int32, to session: Int) -> (() -> Void)? {
        guard let session = link(session) else { return nil }
        let attached = session.clients.withLock { clients in
            clients?.insert(client)
            return clients != nil
        }
        return attached ? { session.clients.withLock { _ = $0?.remove(client) } } : nil
    }

    /// シナリオから送れるようにする。戻り値で外す。nil = もう終わっている
    func attach(_ socket: StubSocketConnection, to session: Int) -> (() -> Void)? {
        guard let session = link(session) else { return nil }
        session.sockets.withLock { $0[ObjectIdentifier(socket)] = socket }
        return { session.sockets.withLock { _ = $0.removeValue(forKey: ObjectIdentifier(socket)) } }
    }

    /// シナリオのブロックを1回動かして答えを待つ。`fetch` = ブロックが `forward()` を呼んだときに、呼んだこのスレッドで動かす。
    /// nil = 答えが無い(シナリオが終わった・時間切れ)= 接続を切る
    func ask(_ call: StubCall, session id: Int, what: String,
             fetch: () -> Result<StubHTTPReply, StubDeclarationError>) -> StubHTTPReply? {
        guard let session = link(id) else { return nil }
        let number = session.nextCall.withLock { $0 += 1; return $0 }
        let mailbox = Mailbox()
        session.calls.withLock { $0[number] = mailbox }
        defer { session.calls.withLock { $0[number] = nil } }
        // 閉じる処理が受け箱を起こし終えた後に登録すると、期限まで待つことになる
        guard link(id) != nil, session.channel.send(StubRelayLine.call(id: number, call)) else { return nil }
        let deadline = DispatchTime.now() + Self.answerSeconds
        while true {
            switch mailbox.next(until: deadline) {
            case .answer(let reply): return reply
            case .closed: return nil
            case .fetch:
                switch fetch() {
                case .success(let reply): session.channel.send(StubRelayLine.fetched(call: number, reply: reply, error: nil))
                case .failure(let error) where error.isAbandoned: session.channel.send(StubRelayLine.abandoned(call: number))
                case .failure(let error): session.channel.send(StubRelayLine.fetched(call: number, reply: nil, error: error.message))
                }
            case nil:
                reportProblem("\(what): the block did not answer within \(Int(Self.answerSeconds))s, so the connection was cut", to: id)
                return nil
            }
        }
    }

    private static let probePrefix = "/__fleetest_stub_probe/"
    static func probeTarget(_ token: String) -> String { probePrefix + token }
    static func probeToken(target: String) -> String? {
        target.hasPrefix(probePrefix) ? String(target.dropFirst(probePrefix.count)) : nil
    }
    func recordProbe(token: String, owner: ConnectionOwner) { probes.withLock { $0[token] = owner } }

    // MARK: 待ち受け

    /// `ports` = 中継の待ち受け。同じパスで生きている待ち受けがあれば投げる(横取りすると相手の宣言が届かなくなる)
    public func start(path: String, ports: [UInt16]) throws {
        if let existing = try? UnixSocket.connect(path: path, closeOnExec: true) {
            close(existing)
            throw StubDeclarationError("another stub relay of this workspace is already running (\(path))")
        }
        self.ports.value = ports
        let fd = try UnixSocket.listen(path: path)
        do {
            let loop = try AcceptLoop(listener: fd, name: "fleetest-stub-control") { [weak self] client in
                guard let self else { close(client); return false }
                self.connections.withLock { _ = $0.insert(client) }
                Thread.detachNewThread { [weak self] in
                    self?.serve(client)
                    self?.connections.withLock { _ = $0.remove(client) }
                    close(client)
                }
                return true
            }
            listener.withLock { $0 = (loop, path) }
        } catch {
            close(fd)
            unlink(path)
            throw error
        }
    }

    public func stop() {
        let current = listener.withLock { value in
            defer { value = nil }
            return value
        }
        guard let current else { return }
        unlink(current.path)
        current.loop.stop()
        connections.withLock { for fd in $0 { shutdown(fd, SHUT_RDWR) } }
    }

    private func serve(_ client: Int32) {
        let channel = StubLineChannel(client)
        var session: Int?
        defer {
            if let session { closeSession(session) }
            watchers.withLock { _ = $0.removeValue(forKey: ObjectIdentifier(channel)) }
            channel.invalidate()
        }
        while let line = channel.readLine() {
            guard let message = try? JSONDecoder().decode(StubClientLine.self, from: line) else { return }  // 番号が読めない = 返事のしようが無い
            switch message {
            case .fetch(let call): post(.fetch, to: call, session: session)
            case .answer(let call, let reply): post(.answer(reply), to: call, session: session)
            case .request(let id, .push(let message, let endpoints)):
                // 受け取らないアプリを待つ間も、他の問い合わせの答えを読み続ける
                let sockets = session.flatMap(link)?.sockets.withLock { Array($0.values) } ?? []
                Thread.detachNewThread {
                    channel.send(StubRelayLine.response(id: id, Self.push(message, to: endpoints, among: sockets)))
                }
            case .request(let id, let request):
                guard channel.send(StubRelayLine.response(id: id, respond(to: request, session: &session, channel: channel))) else { return }
            }
        }
    }

    private static func push(_ message: StubSocketMessage, to endpoints: [StubEndpoint], among sockets: [StubSocketConnection]) -> StubResponse {
        let targets = sockets.filter { socket in
            endpoints.contains { $0.matches(method: "GET", target: socket.target) } && !socket.hasEnded
        }
        let pushed = LockedValue(0)
        // 順に書くと、受け取らない接続の数だけ待ちが延びる
        DispatchQueue.concurrentPerform(iterations: targets.count) { index in
            if targets[index].send(message) { pushed.withLock { $0 += 1 } }
        }
        var response = StubResponse()
        response.open = targets.count
        response.pushed = pushed.value
        return response
    }

    private func post(_ letter: Mailbox.Letter, to call: Int, session: Int?) {
        session.flatMap(link)?.calls.withLock { $0[call] }?.post(letter)
    }

    /// 宣言を消し、答えを待っている問い合わせを起こし、代役が応えている途中の接続を切る
    private func closeSession(_ id: Int) {
        table.withLock { $0.close(id) }
        guard let session = links.withLock({ $0.removeValue(forKey: id) }) else { return }
        for mailbox in session.calls.withLock({ Array($0.values) }) { mailbox.post(.closed) }
        session.clients.withLock { clients in
            for fd in clients ?? [] { shutdown(fd, SHUT_RDWR) }
            clients = nil
        }
    }

    private func respond(to request: StubRequest, session: inout Int?, channel: StubLineChannel) -> StubResponse {
        var response = StubResponse()
        if case .open(let device) = request {
            if let reason = refusal(device) { response.error = reason } else {
                if let session { closeSession(session) }  // 前の返事が時間切れになった後の開き直し
                let id = table.withLock { $0.open(device: device) }
                links.withLock { $0[id] = Session(channel: channel) }
                session = id
            }
            return response
        }
        if case .watch(let device) = request {
            let isWatching = forwardsOutside.value
            if isWatching { watchers.withLock { $0[ObjectIdentifier(channel)] = (device, channel) } }
            response.isWatching = isWatching
            return response
        }
        guard let session else { response.error = "no session"; return response }
        switch request {
        case .open, .watch: break
        case .add(let rule): table.withLock { $0.add(rule, to: session) }
        case .addFake(let fake): table.withLock { $0.add(fake, to: session) }
        case .clear: table.withLock { $0.clear(session) }
        case .received(let endpoint):
            table.withLock {
                response.received = $0.received(endpoint, in: session)
                response.dropped = $0.report(session).dropped
            }
        case .push: break  // `serve` が別のスレッドで答える
        case .report: response.report = table.withLock { $0.report(session) }
        }
        return response
    }

    // MARK: Emulator の通信元を見分けられるか

    /// nil = 見分けられる。**起動の引数ではなく実際の1往復で確かめる**(利用者・Android Studio が起動した台、Emulator の版の違いを問わない)
    private func refusal(_ device: StubDevice) -> String? {
        guard case .emulator(let serial) = device else { return nil }  // Simulator は親プロセスから必ず決まる
        if let pid = verified.withLock({ $0[serial] }), ProcessLiveness.isAlive(pid) { return nil }
        guard let port = ports.value.first else { return "the relay has no port" }
        let token = UUID().uuidString
        let failure = emulatorProbe(serial, port, Self.probeTarget(token))
        let owner = probes.withLock { $0.removeValue(forKey: token) }
        switch owner {
        case .device(let found, let pid)? where found == device:
            verified.withLock { $0[serial] = pid }
            return nil
        case .none:
            return "\(serial) could not reach the relay at 10.0.2.2:\(port)" + (failure.map { " (\($0))" } ?? "")
                + "; check that the Emulator's Wi-Fi is on"
        case let owner?:
            return "requests from \(serial) cannot be told apart from those of other Emulators"
                + " (they arrive from \(Self.describe(owner))). Restart this Emulator with fleetest"
                + " (`fleetest devices down --profile <run profile>`, then run again): fleetest starts Emulators with their own network"
        }
    }

    private static func describe(_ owner: ConnectionOwner) -> String {
        switch owner {
        case .device(let device, _): return device.label
        case .other("netsimd"): return "netsimd, the network process shared by the Emulators on this Mac"
        case .other(let process): return process
        case .notFound: return "an unknown process"
        }
    }
}
