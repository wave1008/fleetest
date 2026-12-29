import XCTest
@testable import FTCore

/// 本物のソケットで中継を通す。上流は受けたバイト列を控えて決まった応答を返すだけの偽のサーバー
final class StubProxyTests: XCTestCase {
    private static let device = StubDevice.simulator(udid: "11111111-2222-3333-4444-555555555555")

    /// 接続ごとにヘッダの終わりまで読み、`reply` を書いて閉じる
    private final class Upstream: @unchecked Sendable {
        let port: UInt16
        let received = LockedValue<[String]>([])
        private var loop: AcceptLoop?
        init(reply: String = "HTTP/1.1 200 OK\r\nContent-Length: 4\r\nConnection: close\r\n\r\nreal", after delay: Double = 0, holding: Double = 0) throws {
            let fd = socket(AF_INET, SOCK_STREAM, 0)
            var address = sockaddr_in()
            address.sin_family = sa_family_t(AF_INET)
            address.sin_addr.s_addr = inet_addr("127.0.0.1")
            var length = socklen_t(MemoryLayout<sockaddr_in>.size)
            _ = withUnsafeMutablePointer(to: &address) {
                $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { Darwin.bind(fd, $0, length); return getsockname(fd, $0, &length) }
            }
            listen(fd, 16)
            port = UInt16(bigEndian: address.sin_port)
            loop = try AcceptLoop(listener: fd, name: "stub-upstream") { [received] client in
                Thread.detachNewThread {
                    var bytes: [UInt8] = [], buffer = [UInt8](repeating: 0, count: 65536)
                    while StubRequestHead.endOfHead(bytes) == nil {
                        let count = read(client, &buffer, buffer.count)
                        if count <= 0 { break }
                        bytes += buffer[0..<count]
                        if bytes.first == 0x16 { break }
                    }
                    // 本文を読み残して閉じると RST になり、応答が相手へ届かない
                    if let head = StubRequestHead(bytes), case .length(let length) = head.bodyFraming {
                        while bytes.count < head.byteCount + length {
                            let count = read(client, &buffer, buffer.count)
                            if count <= 0 { break }
                            bytes += buffer[0..<count]
                        }
                    }
                    received.withLock { $0.append(String(decoding: bytes, as: UTF8.self)) }
                    Thread.sleep(forTimeInterval: delay)
                    _ = RunLockLineChannel.writeAll(client, Data(reply.utf8))
                    Thread.sleep(forTimeInterval: holding)
                    close(client)
                }
                return true
            }
        }
        func stop() { loop?.stop() }
    }

    private var upstream: Upstream!
    private var proxy: StubProxy!
    private var control: StubControl!
    private let owner = LockedValue<ConnectionOwner>(.device(StubProxyTests.device, pid: 1))
    private var socketPath = ""

    override func setUpWithError() throws {
        upstream = try Upstream()
        control = StubControl { _, _, _ in "not used" }
        proxy = try StubProxy(listenAddress: "127.0.0.1", listenPort: 0, upstreamPort: upstream.port, control: control,
                              findOwner: { [owner] _, _ in owner.value })
        socketPath = NSTemporaryDirectory() + "stub-\(UUID().uuidString.prefix(8)).sock"
        try control.start(path: socketPath, ports: [proxy.listenPort])
    }

    override func tearDown() {
        control.stop()
        proxy.stop()
        upstream.stop()
    }

    private func send(_ text: String, port: UInt16? = nil, host: String = "127.0.0.1", afterSending: (Int32) -> Void = { _ in }) -> String {
        let fd = socket(AF_INET, SOCK_STREAM, 0)
        defer { close(fd) }
        var limit = timeval(tv_sec: 5, tv_usec: 0)
        setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &limit, socklen_t(MemoryLayout<timeval>.size))
        var one: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &one, socklen_t(MemoryLayout<Int32>.size))
        var address = sockaddr_in()
        address.sin_family = sa_family_t(AF_INET)
        address.sin_addr.s_addr = inet_addr(host)
        address.sin_port = (port ?? proxy.listenPort).bigEndian
        let connected = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) }
        }
        guard connected == 0 else { return "connect failed" }
        _ = RunLockLineChannel.writeAll(fd, Data(text.utf8))
        afterSending(fd)
        var bytes: [UInt8] = [], buffer = [UInt8](repeating: 0, count: 65536)
        while true {
            let count = read(fd, &buffer, buffer.count)
            guard count > 0 else { return String(decoding: bytes, as: UTF8.self) }
            bytes += buffer[0..<count]
        }
    }

    /// 知らせはアプリの応答と別の線で届く。報告の1往復で、それより前に中継が送った分が揃う
    private func settledEvents(_ state: StubScenarioState) -> (exchanges: [StubExchange], problems: [String]) {
        _ = state.report()
        return state.takeEvents()
    }

    private func scenario() -> StubScenarioState {
        let state = StubScenarioState()
        state.configure(.socket(path: socketPath, device: Self.device))
        return state
    }

    private func rule(_ text: String, status: Int? = nil, body: String? = nil, delay: Double = 0, times: Int? = nil) throws -> StubRule {
        try StubRule.make(text, status: status, body: body, delaySeconds: delay, times: times).get()
    }

    private let get = "GET /a HTTP/1.1\r\nHost: x\r\nConnection: keep-alive\r\nAccept: */*\r\n\r\n"

    func testWithoutADeclarationTheRequestReachesTheServerAndTheConnectionIsNotReused() {
        XCTAssertTrue(send(get).hasSuffix("real"))
        let seen = upstream.received.value[0]
        XCTAssertTrue(seen.hasPrefix("GET /a HTTP/1.1\r\nHost: x\r\nAccept: */*\r\n"), seen)
        XCTAssertTrue(seen.contains("Connection: close"), seen)
        XCTAssertFalse(seen.contains("keep-alive"), seen)
    }

    func testADeclarationReplacesTheResponseTheGivenNumberOfTimesAndTheRestIsReal() throws {
        let state = scenario()
        XCTAssertNil(state.add(try rule("GET /a", status: 500, body: #"{"e":1}"#, times: 1)))
        let first = send(get)
        XCTAssertTrue(first.hasPrefix("HTTP/1.1 500 "), first)
        XCTAssertTrue(first.contains("Content-Type: application/json"), first)
        XCTAssertTrue(first.hasSuffix(#"{"e":1}"#), first)
        XCTAssertEqual(upstream.received.value, [], "差し替えたリクエストは本物へ届かない")
        XCTAssertTrue(send(get).hasSuffix("real"))
        XCTAssertEqual(try state.report()?.get().entries.map(\.used), [1])
    }

    func testARequestBodyLargerThanTheSocketBufferStillGetsTheReplacedResponse() throws {
        let state = scenario()
        XCTAssertNil(state.add(try rule("POST /a", status: 503)))
        let body = String(repeating: "x", count: 300_000)
        // 応答が出た後にも本文を送り続ける(読まずに閉じると RST で応答ごと捨てられる)
        let reply = send("POST /a HTTP/1.1\r\nHost: x\r\nContent-Length: \(body.count * 3)\r\n\r\n" + body) { fd in
            for _ in 0..<2 {
                usleep(200_000)
                _ = RunLockLineChannel.writeAll(fd, Data(body.utf8))
            }
            usleep(200_000)
        }
        XCTAssertTrue(reply.hasPrefix("HTTP/1.1 503 "), reply)
    }

    func testADelayOnlyDeclarationReturnsTheRealResponseLater() throws {
        let state = scenario()
        XCTAssertNil(state.add(try rule("GET /a", delay: 0.4)))
        let started = ContinuousClock().now
        XCTAssertTrue(send(get).hasSuffix("real"))
        XCTAssertGreaterThanOrEqual(ContinuousClock().now - started, .milliseconds(400))
    }

    /// リクエストまで遅らせると、アプリが諦めた後に本物のサーバーへ注文などが届く
    func testADelayHoldsTheResponseNotTheRequest() throws {
        let state = scenario()
        XCTAssertNil(state.add(try rule("POST /a", delay: 3)))
        let started = Date()
        _ = send("POST /a HTTP/1.1\r\nHost: x\r\nContent-Length: 0\r\n\r\n") { _ in
            while self.upstream.received.value.isEmpty, Date().timeIntervalSince(started) < 5 { usleep(10_000) }
            XCTAssertLessThan(Date().timeIntervalSince(started), 2)
        }
    }

    /// 実機に公開する run(0.0.0.0)で、この Mac のデバイスが LAN のアドレスでつないでも宣言が効く
    func testAConnectionThroughThisMacsOwnLANAddressIsIdentified() throws {
        guard let lan = Host.current().addresses.first(where: { $0.contains(".") && !$0.hasPrefix("127.") && !$0.hasPrefix("169.254.") }) else {
            throw XCTSkip("no LAN address")
        }
        let open = try StubProxy(listenAddress: "0.0.0.0", listenPort: 0, upstreamPort: upstream.port, control: control,
                                 findOwner: { [owner] _, _ in owner.value })
        defer { open.stop() }
        let state = scenario()
        XCTAssertNil(state.add(try rule("GET /a", status: 500)))
        let reply = send(get, port: open.listenPort, host: lan)
        // macOS のファイアウォールが、許可されていない xctest への LAN のアドレス宛ての接続を中継に渡さない機械がある
        if reply.isEmpty, upstream.received.value.isEmpty { throw XCTSkip("the connection never reached the relay") }
        XCTAssertTrue(reply.hasPrefix("HTTP/1.1 500 "), reply)
    }

    func testListeningOnAllAddressesIsRefusedWhenAnotherServerAnswersOnLoopback() {
        XCTAssertThrowsError(try StubProxy(listenAddress: "0.0.0.0", listenPort: upstream.port, upstreamPort: 1, control: control))
    }

    func testDeclarationsVanishWhenTheScenarioConnectionCloses() throws {
        var state: StubScenarioState? = scenario()
        XCTAssertNil(state?.add(try rule("GET /a", status: 500)))
        XCTAssertTrue(send(get).hasPrefix("HTTP/1.1 500 "))
        state = nil
        let deadline = Date().addingTimeInterval(5)
        while control.hasSessions, Date() < deadline { usleep(10_000) }
        XCTAssertFalse(control.hasSessions)
        XCTAssertTrue(send(get).hasSuffix("real"))
    }

    func testClearMakesTheRestReal() throws {
        let state = scenario()
        XCTAssertNil(state.add(try rule("GET /a", status: 500)))
        XCTAssertNil(state.clear())
        XCTAssertTrue(send(get).hasSuffix("real"))
    }

    func testAProcessThatIsNotADeviceGetsTheRealResponse() throws {
        let state = scenario()
        XCTAssertNil(state.add(try rule("GET /a", status: 500)))
        owner.value = .other(process: "curl")
        XCTAssertTrue(send(get).hasSuffix("real"))
    }

    /// 誰のものか言えないまま本物を返すと「スタブが効かなかった」が消える
    func testAnUnidentifiedConnectionIsCutAndCounted() throws {
        let state = scenario()
        XCTAssertNil(state.add(try rule("GET /a", status: 500)))
        owner.value = .notFound
        XCTAssertEqual(send(get), "")
        XCTAssertEqual(upstream.received.value, [])
        XCTAssertEqual(try state.report()?.get().dropped, 1)
    }

    func testBytesThatAreNotHTTP1PassUntouched() throws {
        let state = scenario()
        XCTAssertNil(state.add(try rule("* /*", status: 500)))
        XCTAssertTrue(send("PRI * HTTP/2.0\r\n\r\n").hasSuffix("real"))
        XCTAssertTrue(send("\u{16}\u{3}\u{1}hello").hasSuffix("real"))
        XCTAssertEqual(upstream.received.value, ["PRI * HTTP/2.0\r\n\r\n", "\u{16}\u{3}\u{1}hello"])
    }

    func testAWebSocketHandshakeKeepsItsHeadersAndOtherUpgradesAreRemoved() {
        _ = send("GET /ws HTTP/1.1\r\nConnection: Upgrade\r\nUpgrade: websocket\r\n\r\n")
        _ = send("GET /h2 HTTP/1.1\r\nConnection: Upgrade, HTTP2-Settings\r\nUpgrade: h2c\r\nHTTP2-Settings: x\r\n\r\n")
        XCTAssertEqual(upstream.received.value, [
            "GET /ws HTTP/1.1\r\nConnection: Upgrade\r\nUpgrade: websocket\r\n\r\n",
            "GET /h2 HTTP/1.1\r\nConnection: close\r\n\r\n",
        ])
    }

    /// 別の origin のページは、この印が無いと状態コードを読めない
    func testAReplacedResponseIsReadableFromAnotherOrigin() throws {
        let head = try XCTUnwrap(StubRequestHead(Array("GET /a HTTP/1.1\r\nOrigin: http://web\r\n\r\n".utf8)))
        let text = String(decoding: StubProxy.response(status: 500, body: nil, head: head), as: UTF8.self)
        XCTAssertTrue(text.contains("Access-Control-Allow-Origin: http://web\r\n"), text)
        XCTAssertTrue(text.contains("Content-Length: 0"), text)
    }

    func testNoBodyIsSentWhereHTTPForbidsIt() throws {
        let get = try XCTUnwrap(StubRequestHead(Array("GET /a HTTP/1.1\r\n\r\n".utf8)))
        let head = try XCTUnwrap(StubRequestHead(Array("HEAD /a HTTP/1.1\r\n\r\n".utf8)))
        XCTAssertFalse(String(decoding: StubProxy.response(status: 204, body: "x", head: get), as: UTF8.self).contains("Content-Length"))
        XCTAssertTrue(String(decoding: StubProxy.response(status: 200, body: "x", head: head), as: UTF8.self).hasSuffix("Content-Length: 1\r\nConnection: close\r\n\r\n")
                      || String(decoding: StubProxy.response(status: 200, body: "x", head: head), as: UTF8.self).hasSuffix("\r\n\r\n"))
    }

    func testAResponseSlowerThanTheLingerIsNotCut() throws {
        let slow = try Upstream(after: 2.5)
        let through = try StubProxy(listenAddress: "127.0.0.1", listenPort: 0, upstreamPort: slow.port, control: control)
        defer { through.stop(); slow.stop() }
        XCTAssertTrue(send(get, port: through.listenPort).hasSuffix("real"))
    }

    // MARK: 制御の口

    func testASecondControlOnTheSamePathIsRefusedWhileTheFirstLives() throws {
        let second = StubControl { _, _, _ in nil }
        XCTAssertThrowsError(try second.start(path: socketPath, ports: []))
        XCTAssertNil(scenario().add(try rule("GET /a", status: 500)), "先の口は生きたまま")
        control.stop()
        try second.start(path: socketPath, ports: [])
        second.stop()
        XCTAssertFalse(FileManager.default.fileExists(atPath: socketPath))
    }

    func testAnEmulatorWhoseTrafficCannotBeToldApartIsRefused() throws {
        let path = NSTemporaryDirectory() + "stub-\(UUID().uuidString.prefix(8)).sock"
        let port = proxy.listenPort
        for (answer, expected) in [(ConnectionOwner.other(process: "netsimd"), "shared by the Emulators"),
                                   (.device(.emulator(serial: "emulator-5554"), pid: 1), "emulator-5554)")] {
            let box = LockedValue<StubControl?>(nil)
            let control = StubControl { _, _, target in
                box.value?.recordProbe(token: StubControl.probeToken(target: target) ?? "", owner: answer)
                return nil
            }
            box.value = control
            try control.start(path: path, ports: [port])
            defer { control.stop(); box.value = nil }
            let state = StubScenarioState()
            state.configure(.socket(path: path, device: .emulator(serial: "emulator-5556")))
            let reason = try XCTUnwrap(state.add(try rule("GET /a", status: 500)))
            XCTAssertTrue(reason.contains(expected), reason)
        }
    }

    func testAnEmulatorIsVerifiedOnceWhileItsProcessLives() throws {
        let path = NSTemporaryDirectory() + "stub-\(UUID().uuidString.prefix(8)).sock"
        let probes = LockedValue(0)
        let box = LockedValue<StubControl?>(nil)
        let device = StubDevice.emulator(serial: "emulator-5554")
        let control = StubControl { _, _, target in
            probes.withLock { $0 += 1 }
            box.value?.recordProbe(token: StubControl.probeToken(target: target) ?? "", owner: .device(device, pid: getpid()))
            return nil
        }
        box.value = control
        try control.start(path: path, ports: [1])
        defer { control.stop(); box.value = nil }
        for _ in 0..<2 {
            let state = StubScenarioState()
            state.configure(.socket(path: path, device: device))
            XCTAssertNil(state.add(try rule("GET /a", status: 500)))
        }
        XCTAssertEqual(probes.value, 1)
    }

    func testAnUnreachableProbeSaysWhy() throws {
        let path = NSTemporaryDirectory() + "stub-\(UUID().uuidString.prefix(8)).sock"
        let control = StubControl { _, _, _ in "Network is unreachable" }
        try control.start(path: path, ports: [1])
        defer { control.stop() }
        let state = StubScenarioState()
        state.configure(.socket(path: path, device: .emulator(serial: "emulator-5554")))
        XCTAssertTrue(try XCTUnwrap(state.add(try rule("GET /a", status: 500))).contains("Network is unreachable"))
    }

    // MARK: 口の決まり方

    func testAccessIsRefusedForPhysicalDevicesAndWhenNothingIsRunning() {
        let root = URL(fileURLWithPath: NSTemporaryDirectory())
        func resolve(_ connection: DriverConnection, exists: Bool = true) -> StubAccess {
            StubAccess.resolve(workspaceRoot: root, connection: connection, socketExists: { _ in exists })
        }
        let ios = DriverConnection(platform: "ios", udid: "abc"), android = DriverConnection(platform: "android", serial: "emulator-5554")
        let path = StubControl.socketPath(workspaceRoot: root)
        XCTAssertEqual(resolve(ios), .socket(path: path, device: .simulator(udid: "ABC")))
        XCTAssertEqual(resolve(android), .socket(path: path, device: .emulator(serial: "emulator-5554")))
        XCTAssertEqual(resolve(ios, exists: false), .unavailable(reason: StubAccess.notRunning))
        XCTAssertEqual(resolve(DriverConnection(platform: "ios", udid: "abc", physical: true)), .unavailable(reason: StubAccess.physicalDevice))
        XCTAssertEqual(resolve(DriverConnection(platform: "android", serial: "93MAY0CY1M")), .unavailable(reason: StubAccess.physicalDevice))
    }

    func testTheSocketPathFitsAUnixSocketAndDiffersPerWorkspace() {
        let first = StubControl.socketPath(workspaceRoot: URL(fileURLWithPath: "/a/one"))
        XCTAssertNotEqual(first, StubControl.socketPath(workspaceRoot: URL(fileURLWithPath: "/a/two")))
        XCTAssertLessThan(first.utf8.count, 104, "sockaddr_un の上限")
    }

    // MARK: 持ち主の見分け

    func testOwnerFactsAreReadFromArgumentsAndPorts() {
        XCTAssertEqual(ConnectionOwner.simulatorUDID(inArguments:
            "launchd_sim /Users/x/Library/Developer/CoreSimulator/Devices/18ED0491-F9E6-4EB8-B3D6-DB731EEDB57F/data/var/run/launchd_bootstrap.plist"),
            "18ED0491-F9E6-4EB8-B3D6-DB731EEDB57F")
        XCTAssertNil(ConnectionOwner.simulatorUDID(inArguments: "launchd_sim"))
        XCTAssertEqual(ConnectionOwner.emulatorConsolePort(listening: [8554, 5571, 5570]), 5570)
        XCTAssertNil(ConnectionOwner.emulatorConsolePort(listening: [5555, 8080]))
    }

    /// 本物の libproc で、別のプロセスの接続の持ち主を言えること(このプロセス自身の接続は中継の側なので数えない)
    func testARealProcessIsFoundByItsConnection() throws {
        let seen = LockedValue<ConnectionOwner?>(nil)
        let live = try StubProxy(listenAddress: "127.0.0.1", listenPort: 0, upstreamPort: upstream.port, control: control,
                                 findOwner: { client, server in
                                     let found = ConnectionOwner.find(clientPort: client, serverPort: server)
                                     seen.value = found
                                     return found
                                 })
        defer { live.stop() }
        let state = scenario()
        XCTAssertNil(state.add(try rule("GET /a", status: 500)))
        let result = try Shell.run(["/usr/bin/curl", "-s", "--noproxy", "*", "http://127.0.0.1:\(live.listenPort)/a"], timeout: 10)
        XCTAssertEqual(result.output, "real")
        XCTAssertEqual(seen.value, .other(process: "curl"))
    }

    // MARK: 切断・加工・fake

    private func post(_ path: String, _ body: String) -> String {
        "POST \(path) HTTP/1.1\r\nHost: x\r\nContent-Length: \(body.utf8.count)\r\n\r\n\(body)"
    }

    func testDisconnectReturnsNothingAndDoesNotReachTheServer() throws {
        let state = scenario()
        XCTAssertNil(state.add(try StubRule.make("POST /a", status: nil, body: nil, delaySeconds: 0, times: nil, disconnect: true).get()))
        XCTAssertEqual(send(post("/a", "x")), "")
        XCTAssertEqual(upstream.received.value, [])
        XCTAssertEqual(settledEvents(state).exchanges.map(\.line), ["[STUB] POST /a → disconnected (not sent to the server)"])
    }

    private func addBlock(_ state: StubScenarioState, _ text: String, times: Int? = nil, _ handler: @escaping StubScenarioState.Handler) -> String? {
        state.add(handler: handler) { StubRule.make(text, status: nil, body: nil, delaySeconds: 0, times: times, handler: $0) }
    }

    func testTheLogSaysWhetherADroppedRequestReachedTheServer() throws {
        let state = scenario()
        XCTAssertNil(addBlock(state, "POST /reached") { _, fetch in _ = fetch(); return StubHTTPReply(status: 0, disconnect: true) })
        XCTAssertNil(addBlock(state, "POST /cut") { _, _ in StubHTTPReply(status: 0, disconnect: true) })
        XCTAssertEqual(send(post("/reached", "x")), "")
        XCTAssertEqual(send(post("/cut", "x")), "")
        XCTAssertEqual(upstream.received.value.count, 1)
        XCTAssertEqual(settledEvents(state).exchanges.map(\.line), [
            "[STUB] POST /reached → disconnected (the server answered, but the response was dropped)",
            "[STUB] POST /cut → disconnected (not sent to the server)",
        ])
    }

    func testABlockEditsTheRealResponse() throws {
        let state = scenario()
        XCTAssertNil(addBlock(state, "GET /a") { request, fetch in
            guard case .success(var reply) = fetch() else { return StubHTTPReply(status: 599) }
            reply.body = Data((String(decoding: reply.body, as: UTF8.self) + "+edited " + request.target).utf8)
            return reply
        })
        XCTAssertTrue(send("GET /a?q=1 HTTP/1.1\r\nHost: x\r\nAccept-Encoding: gzip\r\nIf-None-Match: \"1\"\r\n\r\n").hasSuffix("real+edited /a?q=1"))
        XCTAssertFalse(upstream.received.value[0].contains("gzip"), "圧縮された本文は加工できない")
        XCTAssertFalse(upstream.received.value[0].contains("If-None-Match"), "304 には加工する中身が無い")
        XCTAssertEqual(settledEvents(state).exchanges.map(\.line), ["[STUB] GET /a?q=… → 200 (real response modified)"])
    }

    func testABlockThatDoesNotForwardNeverReachesTheServer() throws {
        let state = scenario()
        XCTAssertNil(addBlock(state, "GET /a") { _, _ in StubHTTPReply(status: 201) })
        XCTAssertTrue(send(get).hasPrefix("HTTP/1.1 201 "))
        XCTAssertEqual(upstream.received.value, [])
        XCTAssertEqual(settledEvents(state).exchanges.map(\.text), ["GET /a → 201 (made by the block, not sent to the server)"])
    }

    func testAChunkedResponseIsDecodedBeforeTheBlock() throws {
        let chunked = try Upstream(reply: "HTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\nX-Real: 1\r\n\r\n3\r\nabc\r\n2;x=1\r\nde\r\n0\r\n\r\n")
        let through = try StubProxy(listenAddress: "127.0.0.1", listenPort: 0, upstreamPort: chunked.port, control: control,
                                    findOwner: { [owner] _, _ in owner.value })
        defer { through.stop(); chunked.stop() }
        let state = scenario()
        XCTAssertNil(addBlock(state, "GET /a") { _, fetch in (try? fetch().get()) ?? StubHTTPReply(status: 599) })
        let reply = send(get, port: through.listenPort)
        XCTAssertTrue(reply.hasSuffix("\r\n\r\nabcde"), reply)
        XCTAssertTrue(reply.contains("X-Real: 1"), reply)
        XCTAssertTrue(reply.contains("Content-Length: 5"), reply)
        XCTAssertFalse(reply.lowercased().contains("chunked"), reply)
    }

    func testAChunkedRequestBodyReachesTheBlockAndTheServer() throws {
        let state = scenario()
        let seen = LockedValue("")
        XCTAssertNil(addBlock(state, "POST /a") { request, fetch in
            seen.value = String(decoding: request.body, as: UTF8.self)
            return (try? fetch().get()) ?? StubHTTPReply(status: 599)
        })
        XCTAssertTrue(send("POST /a HTTP/1.1\r\nTransfer-Encoding: chunked\r\n\r\n3\r\nabc\r\n0\r\n\r\n").hasSuffix("real"))
        XCTAssertEqual(seen.value, "abc")
    }

    func testAFakeAnswersItsPathsKeepsStateAndNeverReachesTheServer() throws {
        let state = scenario()
        let count = LockedValue(0)
        XCTAssertNil(state.addFake(paths: ["/cart*"], name: "Shop") { _, _ in
            StubHTTPReply(status: 200, body: Data("\(count.withLock { $0 += 1; return $0 })".utf8))
        })
        XCTAssertTrue(send(post("/cart", "{}")).hasSuffix("\r\n\r\n1"))
        XCTAssertTrue(send("GET /cart/items HTTP/1.1\r\n\r\n").hasSuffix("\r\n\r\n2"))
        XCTAssertEqual(upstream.received.value, [])
        XCTAssertTrue(send(get).hasSuffix("real"), "範囲の外は本物")
        XCTAssertEqual(settledEvents(state).exchanges.map(\.line), ["[FAKE] Shop POST /cart → 200", "[FAKE] Shop GET /cart/items → 200"])
        XCTAssertEqual(try state.report()?.get().usage, StubUsage(stubs: 0, fakes: ["Shop"], stubReplies: 0, fakeReplies: 2, realReplies: 1))
    }

    /// 本物のサーバーへ流れないことが fake の約束(stub の forward / 遅延を重ねても)
    func testAStubOverAFakeUsesTheFakeNotTheServer() throws {
        let state = scenario()
        XCTAssertNil(state.addFake(paths: ["/cart*"], name: "Shop") { _, _ in StubHTTPReply(status: 200, body: Data("faked".utf8)) })
        XCTAssertNil(addBlock(state, "GET /cart") { _, fetch in
            var reply = (try? fetch().get()) ?? StubHTTPReply(status: 599)
            reply.status = 202
            return reply
        })
        XCTAssertNil(state.add(try rule("GET /cart/slow", delay: 0.1)))
        let edited = send("GET /cart HTTP/1.1\r\n\r\n")
        XCTAssertTrue(edited.hasPrefix("HTTP/1.1 202 ") && edited.hasSuffix("faked"), edited)
        XCTAssertTrue(send("GET /cart/slow HTTP/1.1\r\n\r\n").hasSuffix("faked"))
        XCTAssertEqual(upstream.received.value, [])
        XCTAssertEqual(settledEvents(state).exchanges.map(\.text), ["GET /cart → 202 (Shop fake's response modified)",
                                                                  "GET /cart/slow → 200 (Shop fake's response, delayed 0.1s)"])
    }

    func testOverlappingFakesAreRefused() {
        let state = scenario()
        XCTAssertNil(state.addFake(paths: ["/cart*"], name: "Shop") { _, _ in StubHTTPReply(status: 200) })
        XCTAssertTrue(state.addFake(paths: ["/x", "/cart/items"], name: "Other") { _, _ in StubHTTPReply(status: 200) }?.contains("overlaps") == true)
        XCTAssertNil(state.addFake(paths: ["/orders*"], name: "Orders") { _, _ in StubHTTPReply(status: 200) })
    }

    /// 1つの処理が待っていても、別のリクエストは応答を受け取る
    func testASlowBlockDoesNotHoldOtherRequests() throws {
        let state = scenario()
        let release = DispatchSemaphore(value: 0)
        XCTAssertNil(addBlock(state, "GET /slow") { _, _ in release.wait(); return StubHTTPReply(status: 200) })
        XCTAssertNil(addBlock(state, "GET /a") { _, _ in StubHTTPReply(status: 201) })
        let slow = expectation(description: "slow")
        let me = UncheckedTransfer(self)
        Thread.detachNewThread {
            XCTAssertTrue(me.value.send("GET /slow HTTP/1.1\r\n\r\n").hasPrefix("HTTP/1.1 200 "))
            slow.fulfill()
        }
        usleep(100_000)
        XCTAssertTrue(send(get).hasPrefix("HTTP/1.1 201 "))
        release.signal()
        wait(for: [slow], timeout: 5)
    }

    /// 前のシナリオの遅れた応答・途中の処理は、シナリオの終わりに切る
    func testClosingTheScenarioCutsWhatItsStandInsWereAnswering() throws {
        for prepare in [{ (state: StubScenarioState) in state.add(try! StubRule.make("GET /a", status: 500, body: nil, delaySeconds: 4, times: nil).get()) },
                        { (state: StubScenarioState) in state.addFake(paths: ["/a"], name: "F") { _, _ in Thread.sleep(forTimeInterval: 4); return StubHTTPReply(status: 200) } }] {
            let state = scenario()
            XCTAssertNil(prepare(state))
            let started = Date()
            let reply = send(get) { _ in usleep(200_000); state.close() }
            XCTAssertEqual(reply, "")
            XCTAssertLessThan(Date().timeIntervalSince(started), 2)
        }
        XCTAssertEqual(upstream.received.value, [])
    }

    func testTwoDevicesOnTheSamePathGetTheirOwnAnswers() throws {
        let second = StubDevice.simulator(udid: "B")
        let states = [Self.device, second].map { device -> StubScenarioState in
            let state = StubScenarioState()
            state.configure(.socket(path: socketPath, device: device))
            XCTAssertNil(state.addFake(paths: ["/a"], name: "F") { _, _ in StubHTTPReply(status: 200, body: Data(device.label.utf8)) })
            return state
        }
        for device in [Self.device, second, Self.device] {
            owner.value = .device(device, pid: 1)
            XCTAssertTrue(send(get).hasSuffix(device.label))
        }
        XCTAssertEqual(try states.map { try $0.received(StubEndpoint.parse("GET /a").get()).get().requests.count }, [2, 1])
    }

    // MARK: 記録・本物の無い待ち受け

    func testRecordingWithoutADeclarationKeepsTheBodyAndTheRealResponse() throws {
        let state = scenario()
        XCTAssertNil(state.startRecording())
        XCTAssertTrue(send(post("/orders?x=1", "{\"q\":2}")).hasSuffix("real"))
        let received = try state.received(StubEndpoint.parse("POST /orders").get()).get().requests
        XCTAssertEqual(received.map { String(decoding: $0.body, as: UTF8.self) }, ["{\"q\":2}"])
        XCTAssertTrue(upstream.received.value[0].contains("POST /orders?x=1"))
        XCTAssertNil(try state.report()?.get().usage, "記録だけでは代役を使ったことにならない")
    }

    func testAnUploadOverTheLimitStillReachesTheServerAndIsMarkedInTheRecord() throws {
        let state = scenario()
        XCTAssertNil(state.startRecording())
        let body = String(repeating: "x", count: StubBodyReader.limitBytes + 1)
        XCTAssertTrue(send(post("/orders", body)).hasSuffix("real"))
        XCTAssertEqual(try state.received(StubEndpoint.parse("POST /orders").get()).get().requests.map(\.bodyOmitted), [true])
    }

    func testAClientWaitingForPermissionToSendTheBodyIsServed() throws {
        let state = scenario()
        XCTAssertNil(state.startRecording())
        let reply = send("POST /a HTTP/1.1\r\nContent-Length: 2\r\nExpect: 100-continue\r\n\r\n") { fd in
            var buffer = [UInt8](repeating: 0, count: 200)
            XCTAssertGreaterThan(read(fd, &buffer, buffer.count), 0)
            XCTAssertTrue(String(decoding: buffer, as: UTF8.self).hasPrefix("HTTP/1.1 100 "))
            _ = RunLockLineChannel.writeAll(fd, Data("ok".utf8))
        }
        XCTAssertTrue(reply.hasSuffix("real"), reply)
    }

    func testAnAddressWithoutAServerAnswers502AndReportsIt() throws {
        let alone = try StubProxy(listenAddress: "127.0.0.1", listenPort: 0, upstreamPort: nil, control: control,
                                  findOwner: { [owner] _, _ in owner.value })
        defer { alone.stop() }
        XCTAssertTrue(send(get, port: alone.listenPort).hasPrefix("HTTP/1.1 502 "))
        let state = scenario()
        XCTAssertNil(state.addFake(paths: ["/pay*"], name: "Payment") { _, _ in StubHTTPReply(status: 201) })
        XCTAssertTrue(send("POST /pay HTTP/1.1\r\n\r\n", port: alone.listenPort).hasPrefix("HTTP/1.1 201 "))
        XCTAssertTrue(send(get, port: alone.listenPort).hasPrefix("HTTP/1.1 502 "))
        XCTAssertEqual(try state.report()?.get().unserved, ["GET /a"])
        XCTAssertEqual(try state.report()?.get().real, 0)
    }

    // MARK: キャッシュ・黙るサーバー・壊れた本文

    private func proxied(to server: Upstream, silence: Int = StubProxy.serverSilenceSeconds) throws -> StubProxy {
        try StubProxy(listenAddress: "127.0.0.1", listenPort: 0, upstreamPort: server.port, control: control, serverSilenceSeconds: silence,
                      findOwner: { [owner] _, _ in owner.value })
    }

    /// 本物の ETag が残ると、アプリは加工後の中身を本物として使い回す
    func testAnEditedResponseIsNotCachedByTheApp() throws {
        let cached = try Upstream(reply: "HTTP/1.1 200 OK\r\nETag: \"1\"\r\nCache-Control: max-age=600\r\nLast-Modified: x\r\nX-A: 1\r\nContent-Length: 2\r\n\r\nok")
        let proxy = try proxied(to: cached)
        defer { proxy.stop(); cached.stop() }
        let state = scenario()
        XCTAssertNil(addBlock(state, "GET /a", times: 1) { _, fetch in try! fetch().get() })
        let edited = send(get, port: proxy.listenPort)
        XCTAssertTrue(edited.contains("X-A: 1") && edited.contains("Cache-Control: no-store"), edited)
        XCTAssertFalse(edited.contains("ETag") || edited.contains("max-age") || edited.contains("Last-Modified"), edited)
        XCTAssertTrue(send(get, port: proxy.listenPort).contains("ETag"), "手を加えない応答はそのまま")
    }

    func testAServerThatStaysSilentIsNamedAndReleased() throws {
        let silent = try Upstream(after: 4)
        let proxy = try proxied(to: silent, silence: 1)
        defer { proxy.stop(); silent.stop() }
        let state = scenario()
        let reason = LockedValue("")
        XCTAssertNil(addBlock(state, "GET /a") { _, fetch in
            if case .failure(let error) = fetch() { reason.value = error.message }
            return StubHTTPReply(status: 504)
        })
        XCTAssertTrue(send(get, port: proxy.listenPort).hasPrefix("HTTP/1.1 504"))
        XCTAssertEqual(reason.value, "the real server did not answer in time")
        XCTAssertLessThan(Double(StubProxy.serverSilenceSeconds), StubControl.answerSeconds)
    }

    /// 本文の途中で黙る・chunk が壊れている応答も、理由を言って失敗にする
    func testAnIncompleteRealResponseSaysWhy() throws {
        for (reply, holding, reason) in [("HTTP/1.1 200 OK\r\nContent-Length: 9\r\n\r\nab", 3.0, "did not answer in time"),
                                         ("HTTP/1.1 200 OK\r\nContent-Length: 9\r\n\r\nab", 0, "in the middle of the response"),
                                         ("HTTP/1.1 200 OK\r\nTransfer-Encoding: chunked\r\n\r\nzz\r\n", 0, "broken chunked encoding")] {
            let broken = try Upstream(reply: reply, holding: holding)
            let proxy = try proxied(to: broken, silence: 1)
            let state = scenario()
            let found = LockedValue("")
            XCTAssertNil(addBlock(state, "GET /a") { _, fetch in
                if case .failure(let error) = fetch() { found.value = error.message }
                return StubHTTPReply(status: 504)
            })
            _ = send(get, port: proxy.listenPort)
            XCTAssertTrue(found.value.contains(reason), found.value)
            state.close(); proxy.stop(); broken.stop()
        }
    }

    /// シナリオが終わったら、黙っているサーバーへの接続も放す
    func testClosingTheScenarioReleasesTheConnectionToASilentServer() throws {
        let silent = try Upstream(after: 4)
        let proxy = try proxied(to: silent)
        defer { proxy.stop(); silent.stop() }
        let state = scenario()
        let ended = expectation(description: "forward() が戻る")
        XCTAssertNil(addBlock(state, "GET /a") { _, fetch in _ = fetch(); return StubHTTPReply(status: 200) })
        let me = UncheckedTransfer(self), text = get, port = proxy.listenPort
        Thread.detachNewThread { _ = me.value.send(text, port: port); ended.fulfill() }
        while silent.received.value.isEmpty { usleep(10_000) }
        let started = Date()
        state.close()
        wait(for: [ended], timeout: 3)
        // 中継の側で upstream を放した = 止めるのを待たない
        while proxy.connectionCount > 0, Date().timeIntervalSince(started) < 3 { usleep(10_000) }
        XCTAssertEqual(proxy.connectionCount, 0)
    }

    func testAHEADReplyDoesNotClaimAnEmptyBody() throws {
        let state = scenario()
        XCTAssertNil(addBlock(state, "HEAD /a") { _, fetch in try! fetch().get() })
        let reply = send("HEAD /a HTTP/1.1\r\nHost: x\r\n\r\n")
        XCTAssertTrue(reply.hasPrefix("HTTP/1.1 200"), reply)
        XCTAssertTrue(reply.contains("Content-Length: 4"), "本物が名乗った長さ: " + reply)
        XCTAssertNil(addBlock(state, "HEAD /a") { _, _ in StubHTTPReply(status: 200) })
        XCTAssertFalse(send("HEAD /a HTTP/1.1\r\nHost: x\r\n\r\n").contains("Content-Length"), "数えていない長さを 0 と名乗らない")
    }

    /// 本物が無い待ち受けで stub だけを使う WebView
    func testAPreflightToAnAddressWithoutAServerIsAllowed() throws {
        let alone = try StubProxy(listenAddress: "127.0.0.1", listenPort: 0, upstreamPort: nil, control: control, findOwner: { [owner] _, _ in owner.value })
        defer { alone.stop() }
        let state = scenario()
        XCTAssertNil(state.add(try rule("POST /pay", status: 201)))
        let head = "OPTIONS /pay HTTP/1.1\r\nHost: x\r\nOrigin: http://web\r\n"
        let allowed = send(head + "Access-Control-Request-Method: POST\r\n\r\n", port: alone.listenPort)
        XCTAssertTrue(allowed.hasPrefix("HTTP/1.1 204") && allowed.contains("Access-Control-Allow-Methods: POST"), allowed)
        XCTAssertTrue(send(head + "\r\n", port: alone.listenPort).hasPrefix("HTTP/1.1 502"), "確認でない OPTIONS は許さない")
    }

    func testRequestsCutBecauseOfAnUnknownSenderAreReportedWithTheRecord() throws {
        let state = scenario()
        XCTAssertNil(state.startRecording())
        owner.value = .notFound
        _ = send(get)
        let found = try state.received(try StubEndpoint.parse("GET /a").get()).get()
        XCTAssertEqual(found.requests.count, 0)
        XCTAssertEqual(found.dropped, 1)
    }

    func testAChunkOverTheLimitAndABrokenChunkSayWhy() throws {
        for (body, reason) in [("900000\r\nxx", "larger than 8 MiB"), ("zz\r\nxx\r\n", "broken chunked encoding"),
                               ("3\r\nabcXX0\r\n\r\n", "broken chunked encoding")] {
            let state = scenario()
            XCTAssertNil(addBlock(state, "POST /a") { _, _ in StubHTTPReply(status: 200) })
            _ = send("POST /a HTTP/1.1\r\nHost: x\r\nTransfer-Encoding: chunked\r\n\r\n" + body)
            XCTAssertTrue(settledEvents(state).problems.first?.contains(reason) == true, reason)
            state.close()
        }
    }
}
