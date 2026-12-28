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
        init(reply: String = "HTTP/1.1 200 OK\r\nContent-Length: 4\r\nConnection: close\r\n\r\nreal", after delay: Double = 0) throws {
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
                    received.withLock { $0.append(String(decoding: bytes, as: UTF8.self)) }
                    Thread.sleep(forTimeInterval: delay)
                    _ = RunLockLineChannel.writeAll(client, Data(reply.utf8))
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
            StubAccess.resolve(projectRoot: root, connection: connection, socketExists: { _ in exists })
        }
        let ios = DriverConnection(platform: "ios", udid: "abc"), android = DriverConnection(platform: "android", serial: "emulator-5554")
        let path = StubControl.socketPath(projectRoot: root)
        XCTAssertEqual(resolve(ios), .socket(path: path, device: .simulator(udid: "ABC")))
        XCTAssertEqual(resolve(android), .socket(path: path, device: .emulator(serial: "emulator-5554")))
        XCTAssertEqual(resolve(ios, exists: false), .unavailable(reason: StubAccess.notRunning))
        XCTAssertEqual(resolve(DriverConnection(platform: "ios", udid: "abc", physical: true)), .unavailable(reason: StubAccess.physicalDevice))
        XCTAssertEqual(resolve(DriverConnection(platform: "android", serial: "93MAY0CY1M")), .unavailable(reason: StubAccess.physicalDevice))
    }

    func testTheSocketPathFitsAUnixSocketAndDiffersPerProject() {
        let first = StubControl.socketPath(projectRoot: URL(fileURLWithPath: "/a/one"))
        XCTAssertNotEqual(first, StubControl.socketPath(projectRoot: URL(fileURLWithPath: "/a/two")))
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
}
