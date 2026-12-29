import Network
import Security
import XCTest
@testable import FTCore

/// 外部の HTTPS のサーバーへ流す中継。相手は手元に立てた TLS のサーバー(証明書はその場で作る)
final class ExternalUpstreamTests: XCTestCase {
    private static let device = StubDevice.simulator(udid: "11111111-2222-3333-4444-555555555555")

    // MARK: 転送先の書き方と許可

    func testOnlyAnHTTPSOriginIsADestination() {
        XCTAssertEqual(ExternalUpstream.destination(of: "https://api.example.com")?.port, 443)
        XCTAssertEqual(ExternalUpstream.destination(of: "https://api.example.com:8443/")?.port, 8443)
        for url in ["http://api.example.com", "api.example.com", "https://", "https://a.example.com/v1", "https://a.example.com?x=1",
                    "https://user:pw@a.example.com", "https://a.example.com:0", "https://a.example.com:70000"] {
            XCTAssertNil(ExternalUpstream.destination(of: url), url)
        }
    }

    func testAnIPv6AddressIsAllowedAndNamedWithBrackets() throws {
        let upstream = try ExternalUpstream(url: "https://[2001:db8::1]:8443", allowedDomains: ["[2001:db8::1]:8443"], writes: [])
        XCTAssertThrowsError(try ExternalUpstream(url: "https://[2001:db8::1]:8443", allowedDomains: [], writes: [])) {
            XCTAssertTrue($0.localizedDescription.contains("Add \"[2001:db8::1]:8443\""), $0.localizedDescription)
        }
        XCTAssertEqual(upstream.authority, "[2001:db8::1]:8443")
        XCTAssertEqual(upstream.responseLines(["HTTP/1.1 302 Found", "Location: https://[2001:db8::1]:8443/a"], appOrigin: "http://127.0.0.1:1")[1],
                       "Location: http://127.0.0.1:1/a")
    }

    /// 利用者の経路(public の init)は、名前がループバックを指す相手へつながない
    func testTheDefaultPolicyRefusesThisMac() throws {
        let server = try TLSServer(reply: ok)
        defer { server.stop() }
        let external = try ExternalUpstream(url: "https://localhost:\(server.port)", allowedDomains: ["localhost"], writes: [])
        guard case .failure(let error) = external.open() else { return XCTFail("connected") }
        XCTAssertTrue(error.message.contains("of this machine"), error.message)
    }

    func testADestinationThatThisMacDoesNotAllowIsRefused() throws {
        XCTAssertNoThrow(try ExternalUpstream(url: "https://api.example.com", allowedDomains: ["api.example.com:443"], writes: []))
        for allowed in [[], ["other.example.com"], ["api.example.com:8443"]] {
            XCTAssertThrowsError(try ExternalUpstream(url: "https://api.example.com", allowedDomains: allowed, writes: [])) {
                XCTAssertTrue($0.localizedDescription.contains("Add \"api.example.com:443\" to sandbox.allowedDomains"), $0.localizedDescription)
            }
        }
    }

    // MARK: ヘッダの書き換え

    private func upstream(_ url: String = "https://api.example.com") throws -> ExternalUpstream {
        try ExternalUpstream(url: url, allowedDomains: ["*.example.com"], writes: [])
    }

    func testTheRequestIsAddressedToTheRealServer() throws {
        let lines = ["GET / HTTP/1.1", "Host: 127.0.0.1:8090", "Origin: http://127.0.0.1:8090", "Referer: http://127.0.0.1:8090/cart", "Authorization: Bearer t"]
        XCTAssertEqual(try upstream("https://api.example.com:8443").requestLines(lines, appOrigin: "http://127.0.0.1:8090"),
                       ["GET / HTTP/1.1", "Host: api.example.com:8443", "Origin: https://api.example.com:8443",
                        "Referer: https://api.example.com:8443/cart", "Authorization: Bearer t"])
        XCTAssertEqual(try upstream().requestLines(["POST / HTTP/1.1", "Content-Length: 5", "Transfer-Encoding: gzip", "Transfer-Encoding: chunked"], appOrigin: ""),
                       ["POST / HTTP/1.1", "Transfer-Encoding: gzip", "Transfer-Encoding: chunked"], "長さの指定は1通りだけ")
        XCTAssertEqual(try upstream().requestLines(["POST / HTTP/1.1", "Content-Length: 5"], appOrigin: ""), ["POST / HTTP/1.1", "Content-Length: 5"])
        let others = ["GET / HTTP/1.1", "Origin: http://127.0.0.1:80901", "Referer: http://127.0.0.1:80901/"]
        XCTAssertEqual(try upstream().requestLines(others, appOrigin: "http://127.0.0.1:8090"), others, "別の origin は触らない")
    }

    func testARedirectToTheSameServerComesBackThroughTheRelay() throws {
        func location(_ value: String, _ url: String = "https://api.example.com") throws -> String {
            try upstream(url).responseLines(["HTTP/1.1 302 Found", "Location: \(value)"], appOrigin: "http://10.0.2.2:8090")[1]
        }
        XCTAssertEqual(try location("https://api.example.com/a?b=1#c"), "Location: http://10.0.2.2:8090/a?b=1#c")
        XCTAssertEqual(try location("https://API.example.com:443"), "Location: http://10.0.2.2:8090")
        XCTAssertEqual(try location("//api.example.com/a"), "Location: http://10.0.2.2:8090/a")
        XCTAssertEqual(try location("https://xn--wgv71a119e.example.com/a", "https://xn--wgv71a119e.example.com"), "Location: http://10.0.2.2:8090/a", "日本語のドメイン")
        for other in ["https://login.example.com/a", "https://api.example.com:8443/a", "http://api.example.com/a", "/a"] {
            XCTAssertEqual(try location(other), "Location: \(other)")
        }
    }

    func testCookiesAndOriginsFitThePlainRelay() throws {
        let lines = ["HTTP/1.1 200 OK", "Set-Cookie: sid=a; Path=/; Domain=example.com; Secure; HttpOnly; SameSite=None; Partitioned", "Set-Cookie: secure=domain=x; SameSite=Lax",
                     "Strict-Transport-Security: max-age=1", "Alt-Svc: h3=\":443\"", "Access-Control-Allow-Origin: https://api.example.com"]
        XCTAssertEqual(try upstream().responseLines(lines, appOrigin: "http://127.0.0.1:8090"),
                       ["HTTP/1.1 200 OK", "Set-Cookie: sid=a; Path=/; HttpOnly", "Set-Cookie: secure=domain=x; SameSite=Lax",
                        "Access-Control-Allow-Origin: http://127.0.0.1:8090", "Connection: close"])
    }

    // MARK: 本物の TLS を通す

    private final class TLSServer: @unchecked Sendable {  // listener は init の後は変えない。received は LockedValue
        let certificate: Data
        let received = LockedValue<[String]>([])
        private let held = LockedValue<[NWConnection]>([])
        private let listener: NWListener
        var port: UInt16 { listener.port!.rawValue }

        /// `reply` はリクエストごとに分けて書く塊。空なら何も返さない。`reads` false = 送られたものを読まない・
        /// `answersEarly` = 本文を待たずに応えて、残りを読まない・`hangsUp` = 応えたら(`reply` が空なら応えずに)、読み残しがあっても接続を閉じる・
        /// `keepsOpen` = `Connection: close` に従わず、次のリクエストを待つ
        init(name: String = "localhost", reply: [String], reads: Bool = true, answersEarly: Bool = false, hangsUp: Bool = false, keepsOpen: Bool = false) throws {
            let directory = FileManager.default.temporaryDirectory.appendingPathComponent("tls-\(UUID().uuidString)")
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: directory) }
            let path = { (file: String) in directory.appendingPathComponent(file).path }
            try """
            [req]
            distinguished_name = dn
            x509_extensions = ext
            prompt = no
            [dn]
            CN = \(name)
            [ext]
            subjectAltName = DNS:\(name)
            extendedKeyUsage = serverAuth
            """.write(toFile: path("c.cnf"), atomically: true, encoding: .utf8)
            for arguments in [
                ["req", "-x509", "-newkey", "rsa:2048", "-nodes", "-days", "30", "-config", path("c.cnf"), "-keyout", path("k.pem"), "-out", path("c.pem")],
                ["x509", "-in", path("c.pem"), "-outform", "DER", "-out", path("c.der")],
                ["pkcs12", "-export", "-in", path("c.pem"), "-inkey", path("k.pem"), "-passout", "pass:t", "-out", path("i.p12")],
            ] {
                let result = try Shell.run(["/usr/bin/openssl"] + arguments, timeout: 30)
                guard result.status == 0 else { throw NSError(domain: "openssl: \(result.output)", code: 1) }
            }
            certificate = try Data(contentsOf: directory.appendingPathComponent("c.der"))
            var items: CFArray?
            // ログインのキーチェーンへ書かない
            let options = [kSecImportExportPassphrase: "t", kSecImportToMemoryOnly: true] as CFDictionary
            let status = SecPKCS12Import(try Data(contentsOf: directory.appendingPathComponent("i.p12")) as CFData, options, &items)
            guard status == errSecSuccess, let item = (items as? [[String: Any]])?.first else { throw NSError(domain: "pkcs12", code: Int(status)) }
            let tls = NWProtocolTLS.Options()
            sec_protocol_options_set_local_identity(tls.securityProtocolOptions, sec_identity_create(item[kSecImportItemIdentity as String] as! SecIdentity)!)
            let parameters = NWParameters(tls: tls)
            parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
            listener = try NWListener(using: parameters)
            let ready = DispatchSemaphore(value: 0)
            listener.stateUpdateHandler = { if case .ready = $0 { ready.signal() } }
            listener.newConnectionHandler = { [received, held] connection in
                connection.start(queue: .global())
                held.withLock { $0.append(connection) }
                guard reads else { return }
                Self.read(connection, Data(), headOnly: answersEarly) { request in
                    received.withLock { $0.append(request) }
                    if keepsOpen {
                        connection.send(content: Data(reply.joined().utf8), completion: .contentProcessed { _ in })
                        Self.read(connection, Data(), headOnly: true) { second in received.withLock { $0.append(second) } }
                    } else if !reply.isEmpty || hangsUp { Self.write(connection, reply[...], hangsUp: hangsUp) }
                }
            }
            listener.start(queue: DispatchQueue(label: "tls-server"))
            guard ready.wait(timeout: .now() + 10) == .success else { throw NSError(domain: "listener", code: 1) }
        }

        func stop() {
            listener.cancel()
            held.withLock { for connection in $0 { connection.cancel() } }
        }

        private static func read(_ connection: NWConnection, _ buffer: Data, headOnly: Bool, done: @escaping @Sendable (String) -> Void) {
            connection.receive(minimumIncompleteLength: 1, maximumLength: 65536) { data, _, _, error in
                let buffer = buffer + (data ?? Data())
                if let head = StubRequestHead(Array(buffer)) {
                    let length = head.value(of: "content-length").flatMap { Int($0) } ?? 0
                    if headOnly || buffer.count >= head.byteCount + length { return done(String(decoding: buffer, as: UTF8.self)) }
                }
                if error == nil, data != nil { read(connection, buffer, headOnly: headOnly, done: done) }
            }
        }

        private static func write(_ connection: NWConnection, _ parts: ArraySlice<String>, hangsUp: Bool) {
            guard let first = parts.first else {
                if hangsUp { return connection.cancel() }
                return connection.send(content: nil, contentContext: .finalMessage, isComplete: true, completion: .contentProcessed { _ in })
            }
            connection.send(content: Data(first.utf8), completion: .contentProcessed { _ in
                DispatchQueue.global().asyncAfter(deadline: .now() + 0.05) { write(connection, parts.dropFirst(), hangsUp: hangsUp) }
            })
        }
    }

    private struct Bench {
        let control: StubControl
        let proxy: StubProxy
        let external: ExternalUpstream
        let socketPath: String
        let unreachable: LockedValue<[String]>
        func stop() { control.stop(); proxy.stop() }
    }

    private func bench(port: UInt16, host: String = "localhost", trusting: [Data], writes: [String] = ["* /*"],
                       policy: @escaping @Sendable () -> ProxyDestinationPolicy = { .permissive }) throws -> Bench {
        let control = StubControl { _, _, _ in "not used" }
        let external = try ExternalUpstream(url: "https://\(host):\(port)", allowedDomains: [host], writes: writes, destinationPolicy: policy, extraAnchors: trusting)
        let unreachable = LockedValue<[String]>([])
        let proxy = try StubProxy(listenAddress: "127.0.0.1", listenPort: 0, upstreamPort: nil, external: external, control: control,
                                  onUnreachable: { reason in unreachable.withLock { $0.append(reason) } }, serverSilenceSeconds: 3,
                                  findOwner: { _, _ in .device(Self.device, pid: 1) })
        let path = NSTemporaryDirectory() + "stub-\(UUID().uuidString.prefix(8)).sock"
        try control.start(path: path, ports: [proxy.listenPort])
        return Bench(control: control, proxy: proxy, external: external, socketPath: path, unreachable: unreachable)
    }

    private func scenario(_ bench: Bench) -> StubScenarioState {
        let state = StubScenarioState()
        state.configure(.socket(path: bench.socketPath, device: Self.device))
        return state
    }

    private func get(_ bench: Bench, _ path: String = "/a", body: String? = nil, timeout: TimeInterval = 20) throws -> (status: Int, headers: [String: String], body: String) {
        var request = URLRequest(url: URL(string: "http://127.0.0.1:\(bench.proxy.listenPort)\(path)")!, timeoutInterval: timeout)
        request.httpBody = body.map { Data($0.utf8) }
        if body != nil { request.httpMethod = "POST" }
        let session = URLSession(configuration: .ephemeral)
        defer { session.invalidateAndCancel() }
        let result = LockedValue<(Data?, URLResponse?, Error?)>((nil, nil, nil)), done = DispatchSemaphore(value: 0)
        session.dataTask(with: request) { data, response, error in
            result.value = (data, response, error)
            done.signal()
        }.resume()
        done.wait()
        if let error = result.value.2 { throw error }
        let response = try XCTUnwrap(result.value.1 as? HTTPURLResponse)
        return (response.statusCode, response.allHeaderFields as? [String: String] ?? [:], String(decoding: result.value.0 ?? Data(), as: UTF8.self))
    }

    private let ok = ["HTTP/1.1 200 OK\r\nContent-Length: 4\r\nX-Real: 1\r\n\r\nreal"]

    func testRequestsGoToTheServerUnlessAStubOrAFakeAnswers() throws {
        let server = try TLSServer(reply: ok)
        defer { server.stop() }
        let bench = try bench(port: server.port, trusting: [server.certificate])
        defer { bench.stop() }
        XCTAssertEqual(try get(bench, body: "x=1").body, "real")
        let first = try XCTUnwrap(server.received.value.first)
        XCTAssertTrue(first.contains("Host: localhost:\(server.port)\r\n") && first.hasSuffix("x=1"), first)

        let state = scenario(bench)
        XCTAssertNil(state.addFake(paths: ["/pay*"], name: "Payment") { _, _ in StubHTTPReply(status: 201) })
        XCTAssertNil(state.add(try StubRule.make("GET /down", status: 503, body: nil, delaySeconds: 0, times: nil).get()))
        XCTAssertEqual(try get(bench, "/pay/1").status, 201)
        XCTAssertEqual(try get(bench, "/down").status, 503)
        XCTAssertEqual(server.received.value.count, 1, "代役が答えた分は送らない")
        XCTAssertEqual(try get(bench, "/other").body, "real")
        let report = try XCTUnwrap(try state.report()?.get())
        XCTAssertEqual(report.real, 1)
        XCTAssertEqual(report.unserved + report.unreachable, [])
    }

    func testWritesReachTheServerOnlyWhenListed() throws {
        let server = try TLSServer(reply: ok)
        defer { server.stop() }
        let bench = try bench(port: server.port, trusting: [server.certificate], writes: ["POST /login*"])
        defer { bench.stop() }
        XCTAssertEqual(try get(bench, "/orders").body, "real", "読み取りは書かなくても流す")
        XCTAssertEqual(try get(bench, "/login?next=1", body: "x=1").body, "real")
        let refused = try get(bench, "/orders?token=secret", body: "x=1")
        XCTAssertEqual(refused.status, 403)
        XCTAssertTrue(refused.body.contains("did not send POST /orders?token=… to https://localhost") && refused.body.contains("forwardWrites"), refused.body)
        XCTAssertEqual(bench.unreachable.value.count, 1, "代役を使うシナリオが居なくても run のログに出る")
        XCTAssertEqual(server.received.value.count, 2)

        let state = scenario(bench)
        XCTAssertNil(state.addFake(paths: ["/cart*"], name: "Cart") { _, _ in StubHTTPReply(status: 201) })
        XCTAssertNil(state.add(try StubRule.make("* /slow", status: nil, body: nil, delaySeconds: 0.1, times: nil).get()))
        let failure = LockedValue("")
        XCTAssertNil(state.add(handler: { _, fetch in
            if case .failure(let error) = fetch() { failure.value = error.message }
            return StubHTTPReply(status: 200)
        }) { StubRule.make("POST /block", status: nil, body: nil, delaySeconds: 0, times: nil, handler: $0) })
        XCTAssertEqual(try get(bench, "/cart", body: "x=1").status, 201, "代役が答える書き込みは関係ない")
        XCTAssertEqual(try get(bench, "/orders", body: "x=1").status, 403)
        XCTAssertEqual(try get(bench, "/slow", body: "x=1").status, 403, "遅らせるだけの指定は、流す許可にならない")
        XCTAssertEqual(try get(bench, "/block", body: "x=1").status, 200)
        XCTAssertTrue(failure.value.contains("did not send POST /block"), failure.value)
        var problems: [String] = []
        waitUntil("シナリオの失敗になる") {
            problems += state.takeEvents().problems
            return problems.count >= 2
        }
        XCTAssertTrue(problems.contains { $0.contains("POST /orders") } && problems.contains { $0.contains("POST /slow") }, "\(problems)")
        XCTAssertEqual(server.received.value.count, 2, "1つも届いていない")
        XCTAssertEqual(try XCTUnwrap(state.report()).get().real, 0)
    }

    /// 代役を宣言していないシナリオも知る。宣言した後は二重に知らせない
    func testAScenarioWithoutStandInsLearnsAboutARefusedWriteOnItsOwnDevice() throws {
        let bench = try bench(port: 1, trusting: [], writes: [])
        defer { bench.stop() }
        let mine = scenario(bench), other = StubScenarioState()
        other.configure(.socket(path: bench.socketPath, device: .simulator(udid: "another")))
        for state in [mine, other] {
            XCTAssertNil(state.watchRefusedWrites())
            XCTAssertTrue(state.isWatching)
            XCTAssertFalse(state.isOpen, "代役の記録は始まらない")
        }
        XCTAssertEqual(try get(bench, "/orders", body: "x=1").status, 403)
        XCTAssertNil(mine.watchRefusedWrites(), "もう1往復すると、それまでの知らせが届き終えている")
        XCTAssertNil(other.watchRefusedWrites())
        let problems = mine.takeEvents().problems
        XCTAssertEqual(problems.count, 1)
        XCTAssertTrue(problems.first?.contains("did not send POST /orders") ?? false, "\(problems)")
        XCTAssertEqual(other.takeEvents().problems, [], "別のデバイスの分は知らせない")

        XCTAssertNil(mine.startRecording())
        XCTAssertTrue(mine.isOpen)
        XCTAssertEqual(try get(bench, "/orders", body: "x=1").status, 403)
        XCTAssertNil(mine.watchRefusedWrites())
        XCTAssertEqual(mine.takeEvents().problems.count, 1)

        mine.close()
        other.close()
        waitUntil("終わったシナリオは一覧から外れる") { !bench.control.hasWatchers }
    }

    /// つなぎ直すと、見張れていなかった間に止めた書き込みを確かめられないまま緑になる
    func testStandInsDoNotStartOnARelayThatReplacedTheWatchedOne() throws {
        let bench = try bench(port: 1, trusting: [], writes: [])
        defer { bench.stop() }
        let state = scenario(bench)
        XCTAssertNil(state.watchRefusedWrites())
        bench.control.stop()
        waitUntil("切れたことに気づく") { state.watchRefusedWrites() != nil }
        try bench.control.start(path: bench.socketPath, ports: [bench.proxy.listenPort])
        XCTAssertNotNil(state.startRecording())
        XCTAssertFalse(state.isOpen)
        XCTAssertNotNil(state.watchRefusedWrites(), "終わりに、確かめられなかったと言える")
        state.close()
    }

    /// 開始の返事が時間切れになった後の開き直しで、前のセッションが残ると、次のシナリオへの知らせがそこへ消える
    func testOpeningTwiceOnOneConnectionLeavesNoSessionBehind() throws {
        let bench = try bench(port: 1, trusting: [], writes: [])
        defer { bench.stop() }
        let fd = try UnixSocket.connect(path: bench.socketPath, closeOnExec: true)
        let channel = StubLineChannel(fd)
        for id in [1, 2] {
            XCTAssertTrue(channel.send(StubClientLine.request(id: id, .open(device: Self.device))))
            XCTAssertNotNil(channel.readLine())
        }
        XCTAssertTrue(bench.control.hasSessions)
        channel.invalidate()
        close(fd)
        waitUntil("両方とも閉じる") { !bench.control.hasSessions }
    }

    func testAListedPrefixDoesNotAllowAPathThatClimbsOutOfIt() throws {
        let upstream = try ExternalUpstream(url: "https://api.example.com", allowedDomains: ["api.example.com"], writes: ["POST /auth/*"])
        for path in ["/auth/../orders", "/auth/%2e%2E/orders", "/auth/..%2Forders", "/auth/..%5corders", "/auth/..\\orders", "/auth/..;a=1/orders", "/auth/./x", "/auth/.."] {
            XCTAssertTrue(upstream.refusal(method: "POST", target: path)?.contains("can reach another path") ?? false, path)
            XCTAssertNil(upstream.refusal(method: "GET", target: path), path)
        }
        for path in ["/auth/login", "/auth/..a", "/auth/a..b/.well-known", "/auth/login?next=/../a"] {
            XCTAssertNil(upstream.refusal(method: "POST", target: path), path)
        }
        for method in ["GET", "HEAD", "OPTIONS"] { XCTAssertNil(upstream.refusal(method: method, target: "/orders"), method) }
        for method in ["PUT", "PATCH", "DELETE", "Get"] { XCTAssertNotNil(upstream.refusal(method: method, target: "/auth/login"), method) }
    }

    /// 切り替えに応じない相手は、WebSocket の続きのバイトを次のリクエストと読む
    func testBytesAfterAWebSocketHandshakeWaitForTheServerToSwitch() throws {
        for isSwitching in [false, true] {
            let server = try TLSServer(reply: [isSwitching ? "HTTP/1.1 101 Switching Protocols\r\nUpgrade: websocket\r\nConnection: Upgrade\r\n\r\n"
                                                           : "HTTP/1.1 200 OK\r\nContent-Length: 2\r\n\r\nno"], answersEarly: true, keepsOpen: true)
            defer { server.stop() }
            let bench = try bench(port: server.port, trusting: [server.certificate], writes: [])
            defer { bench.stop() }
            let client = try connected(to: bench.proxy.listenPort)
            defer { close(client) }
            let second = "POST /orders HTTP/1.1\r\nHost: a\r\nContent-Length: 0\r\n\r\n"
            let bytes = Array("GET /ws HTTP/1.1\r\nHost: 127.0.0.1\r\nConnection: Upgrade\r\nUpgrade: websocket\r\n\r\n\(second)".utf8)
            XCTAssertEqual(write(client, bytes, bytes.count), bytes.count)
            var buffer = [UInt8](repeating: 0, count: 4096)
            let count = read(client, &buffer, buffer.count)
            XCTAssertTrue(String(decoding: buffer[0..<max(0, count)], as: UTF8.self).hasPrefix("HTTP/1.1 \(isSwitching ? 101 : 200)"))
            if isSwitching {
                waitUntil("切り替えた後は届く") { server.received.value.count == 2 }
                XCTAssertEqual(server.received.value.last, second)
            } else {
                _ = Array(second.utf8).withUnsafeBytes { write(client, $0.baseAddress, $0.count) }
                Thread.sleep(forTimeInterval: 0.5)
                XCTAssertEqual(server.received.value.count, 1)
                XCTAssertFalse(server.received.value[0].contains("POST"))
            }
        }
    }

    private func connected(to port: UInt16) throws -> Int32 {
        let client = socket(AF_INET, SOCK_STREAM, 0)
        var address = sockaddr_in()
        address.sin_family = sa_family_t(AF_INET)
        address.sin_port = port.bigEndian
        address.sin_addr.s_addr = inet_addr("127.0.0.1")
        var limit = timeval(tv_sec: 10, tv_usec: 0), one: Int32 = 1
        setsockopt(client, SOL_SOCKET, SO_RCVTIMEO, &limit, socklen_t(MemoryLayout<timeval>.size))
        setsockopt(client, SOL_SOCKET, SO_NOSIGPIPE, &one, socklen_t(MemoryLayout<Int32>.size))
        let status = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(client, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) }
        }
        guard status == 0 else { close(client); throw NSError(domain: "connect", code: Int(errno)) }
        return client
    }

    func testOnlyRequestsThatAreNotAlwaysSentCanBeListed() {
        for text in ["POST /a", "* /*", "DELETE /a/*"] {
            XCTAssertNoThrow(try ExternalUpstream.write(from: text).get(), text)
        }
        for text in ["GET /a", "head /a", "OPTIONS /*", "/a", "POST a"] {
            XCTAssertThrowsError(try ExternalUpstream.write(from: text).get(), text)
        }
    }

    func testAFakeKeepsItsPathsFromTheServerHoweverTheyAreEncoded() throws {
        let server = try TLSServer(reply: ok)
        defer { server.stop() }
        let bench = try bench(port: server.port, trusting: [server.certificate])
        defer { bench.stop() }
        let state = scenario(bench)
        XCTAssertNil(state.addFake(paths: ["/検索*", "/users/@me"], name: "Search") { _, _ in StubHTTPReply(status: 201) })
        XCTAssertEqual(try get(bench, "/%E6%A4%9C%E7%B4%A2/1").status, 201)
        XCTAssertEqual(try get(bench, "/users/%40me").status, 201)
        XCTAssertEqual(server.received.value.count, 0, "fake の範囲は本物へ1つも流さない")
    }

    func testAnswersInPiecesAndInterimResponsesArePassedOn() throws {
        let server = try TLSServer(reply: ["HTTP/1.1 103 Early Hints\r\nLink: </a>\r\n\r\nHTTP/1.1 200 OK\r\nSet-Coo",
                                           "kie: a=1; Secure\r\nContent-Length: 6\r\n\r\nabc", "def"])
        defer { server.stop() }
        let bench = try bench(port: server.port, trusting: [server.certificate])
        defer { bench.stop() }
        let answer = try get(bench)
        XCTAssertEqual(answer.body, "abcdef")
        XCTAssertEqual(answer.headers["Set-Cookie"], "a=1")
    }

    func testAnUntrustedCertificateIsA502AndIsReportedNotCountedAsReal() throws {
        let server = try TLSServer(reply: ok)
        defer { server.stop() }
        let bench = try bench(port: server.port, trusting: [])
        defer { bench.stop() }
        let state = scenario(bench)
        XCTAssertNil(state.startRecording())
        let answer = try get(bench, "/a?token=secret")
        XCTAssertEqual(answer.status, 502)
        XCTAssertTrue(answer.body.contains("the certificate is not trusted"), answer.body)
        XCTAssertEqual(server.received.value, [])
        XCTAssertEqual(bench.unreachable.value.count, 1)
        let report = try XCTUnwrap(try state.report()?.get())
        XCTAssertEqual(report.real, 0)
        XCTAssertEqual(report.unreachable.count, 1)
        XCTAssertTrue(report.unreachable[0].hasPrefix("GET /a?") && !report.unreachable[0].contains("secret"), report.unreachable[0])
    }

    func testACertificateForAnotherNameIsRefused() throws {
        let server = try TLSServer(name: "other.example.com", reply: ok)
        defer { server.stop() }
        let bench = try bench(port: server.port, trusting: [server.certificate])
        defer { bench.stop() }
        XCTAssertEqual(try get(bench).status, 502)
        XCTAssertEqual(server.received.value, [])
    }

    private func waitUntil(_ what: String, _ condition: () -> Bool) {
        let deadline = Date().addingTimeInterval(10)
        while !condition(), Date() < deadline { Thread.sleep(forTimeInterval: 0.05) }
        XCTAssertTrue(condition(), what)
    }

    func testABlockCanForwardToTheServerAndADelayUsesItsResponse() throws {
        let server = try TLSServer(reply: ok)
        defer { server.stop() }
        let bench = try bench(port: server.port, trusting: [server.certificate])
        defer { bench.stop() }
        let state = scenario(bench)
        XCTAssertNil(state.add(handler: { _, fetch in
            guard case .success(var reply) = fetch() else { return StubHTTPReply(status: 500) }
            reply.body += Data("+".utf8)
            return reply
        }) { StubRule.make("GET /changed", status: nil, body: nil, delaySeconds: 0, times: nil, handler: $0) })
        XCTAssertNil(state.add(try StubRule.make("GET /slow", status: nil, body: nil, delaySeconds: 0.3, times: nil).get()))
        XCTAssertEqual(try get(bench, "/changed").body, "real+")
        let started = Date()
        XCTAssertEqual(try get(bench, "/slow").body, "real")
        XCTAssertGreaterThan(Date().timeIntervalSince(started), 0.3)
    }

    func testARequestGivenUpWhileConnectingIsNotSent() throws {
        let server = try TLSServer(reply: ok)
        defer { server.stop() }
        let isSlow = LockedValue(true)
        let bench = try bench(port: server.port, trusting: [server.certificate], policy: {
            if isSlow.value { Thread.sleep(forTimeInterval: 1) }  // つなぐのに時間のかかる相手
            return .permissive
        })
        defer { bench.stop() }
        XCTAssertThrowsError(try get(bench, "/order", body: "x=1", timeout: 0.3), "アプリが諦めた")
        waitUntil("後始末") { bench.proxy.connectionCount == 0 }

        let state = scenario(bench)
        XCTAssertNil(state.startRecording())
        let answered = expectation(description: "the app's request ends")
        Thread.detachNewThread { [self] in
            _ = try? get(bench, "/order", body: "x=2")
            answered.fulfill()
        }
        Thread.sleep(forTimeInterval: 0.4)
        state.close()  // シナリオが先に終わった
        wait(for: [answered], timeout: 10)

        let forwarding = scenario(bench)
        let isAbandoned = LockedValue(false)
        XCTAssertNil(forwarding.add(handler: { _, fetch in
            if case .failure(let error) = fetch() { isAbandoned.value = error.isAbandoned }
            return StubHTTPReply(status: 200)
        }) { StubRule.make("POST /order", status: nil, body: nil, delaySeconds: 0, times: nil, handler: $0) })
        XCTAssertThrowsError(try get(bench, "/order", body: "x=3", timeout: 0.3), "ブロックの forward() も同じ")
        waitUntil("後始末") { bench.proxy.connectionCount == 0 }
        waitUntil("ブロックが、失敗でなくアプリが切ったと知る") { isAbandoned.value }
        var events: (exchanges: [StubExchange], problems: [String]) = ([], [])
        waitUntil("切られたことの記録") {
            let new = forwarding.takeEvents()  // 取り出すと消える
            events.exchanges += new.exchanges
            events.problems += new.problems
            return !events.exchanges.isEmpty
        }
        XCTAssertEqual(events.exchanges.map(\.text), ["POST /order → no response (the app closed the connection first)"])
        XCTAssertEqual(events.problems, [])
        XCTAssertNil(forwarding.add(try StubRule.make("GET /slow", status: nil, body: nil, delaySeconds: 0.1, times: nil).get()))
        XCTAssertThrowsError(try get(bench, "/slow", timeout: 0.3))
        events = ([], [])
        waitUntil("遅らせるだけの stub も記録を残す") {
            events.exchanges += forwarding.takeEvents().exchanges
            return !events.exchanges.isEmpty
        }
        XCTAssertEqual(events.exchanges.map(\.text), ["GET /slow → no response (the app closed the connection first)"])
        forwarding.close()
        XCTAssertEqual(server.received.value, [])
        isSlow.value = false
        XCTAssertEqual(try get(bench).body, "real", "相手には届く状態だった")
    }

    func testAnAnswerBeforeTheWholeBodyIsReadReachesTheApp() throws {
        let server = try TLSServer(reply: ["HTTP/1.1 413 Too Large\r\nContent-Length: 3\r\n\r\nbig"], answersEarly: true)
        defer { server.stop() }
        let bench = try bench(port: server.port, trusting: [server.certificate])
        defer { bench.stop() }
        let body = String(repeating: "x", count: 6_000_000)
        XCTAssertEqual(try get(bench, body: body).status, 413)
        let state = scenario(bench)
        XCTAssertNil(state.startRecording())
        XCTAssertEqual(try get(bench, body: body).status, 413)
        XCTAssertNil(state.add(handler: { _, fetch in
            guard case .success(let reply) = fetch() else { return StubHTTPReply(status: 500) }
            return reply
        }) { StubRule.make("POST /block", status: nil, body: nil, delaySeconds: 0, times: nil, handler: $0) })
        XCTAssertEqual(try get(bench, "/block", body: body).status, 413)
    }

    func testAnAnswerInPiecesFromAServerThatHangsUpReachesTheApp() throws {
        let piece = String(repeating: "b", count: 100_000)
        let server = try TLSServer(reply: ["HTTP/1.1 413 Too Large\r\nContent-Length: 300000\r\n\r\n", piece, piece, piece], answersEarly: true, hangsUp: true)
        defer { server.stop() }
        let bench = try bench(port: server.port, trusting: [server.certificate])
        defer { bench.stop() }
        let answer = try get(bench, body: String(repeating: "x", count: 6_000_000))
        XCTAssertEqual(answer.status, 413)
        XCTAssertEqual(answer.body.count, 300_000)
    }

    func testAServerThatHangsUpWithoutAnsweringIsReportedAndNotCountedAsReal() throws {
        let server = try TLSServer(reply: [], hangsUp: true)
        defer { server.stop() }
        let bench = try bench(port: server.port, trusting: [server.certificate])
        defer { bench.stop() }
        let state = scenario(bench)
        XCTAssertNil(state.add(try StubRule.make("GET /slow", status: nil, body: nil, delaySeconds: 0.2, times: nil).get()))
        for path in ["/a", "/slow"] {
            let answer = try get(bench, path)
            XCTAssertEqual(answer.status, 502)
            XCTAssertTrue(answer.body.contains("ended without a response"), answer.body)
        }
        let report = try XCTUnwrap(state.report()).get()
        XCTAssertEqual(report.real, 0)
        XCTAssertEqual(report.unreachable.count, 2, "\(report.unreachable)")
        XCTAssertEqual(state.takeEvents().exchanges, [], "本物の応答を遅らせたとは言わない")
        XCTAssertEqual(server.received.value.count, 2, "再送しない")
    }

    func testAnInterimResponseAloneIsNotAnAnswer() throws {
        let server = try TLSServer(reply: ["HTTP/1.1 103 Early Hints\r\nLink: </a>\r\n\r\n"], hangsUp: true)
        defer { server.stop() }
        let bench = try bench(port: server.port, trusting: [server.certificate])
        defer { bench.stop() }
        let state = scenario(bench)
        XCTAssertNil(state.startRecording())
        XCTAssertEqual(try get(bench).status, 502)
        let report = try XCTUnwrap(state.report()).get()
        XCTAssertEqual(report.real, 0)
        XCTAssertEqual(report.unreachable.count, 1, "\(report.unreachable)")
    }

    func testASecondRequestOnTheSameConnectionDoesNotReachTheServer() throws {
        let server = try TLSServer(reply: ["HTTP/1.1 200 OK\r\nContent-Length: 4\r\nConnection: keep-alive\r\nKeep-Alive: timeout=5\r\n\r\nreal"], keepsOpen: true)
        defer { server.stop() }
        let bench = try bench(port: server.port, trusting: [server.certificate])
        defer { bench.stop() }
        let client = NWConnection(host: "127.0.0.1", port: .init(rawValue: bench.proxy.listenPort)!, using: .tcp)
        defer { client.cancel() }
        client.start(queue: .global())
        let answer = LockedValue(""), arrived = expectation(description: "the first response")
        client.send(content: Data("POST /a HTTP/1.1\r\nHost: 127.0.0.1\r\nContent-Length: 1\r\n\r\nx".utf8), completion: .contentProcessed { _ in })
        @Sendable func read() {
            client.receive(minimumIncompleteLength: 1, maximumLength: 65536) { data, _, _, _ in
                guard let data else { return }
                if answer.withLock({ $0 += String(decoding: data, as: UTF8.self); return $0.hasSuffix("real") }) { arrived.fulfill() } else { read() }
            }
        }
        read()
        wait(for: [arrived], timeout: 10)
        XCTAssertTrue(answer.value.contains("Connection: close\r\n"), answer.value)
        XCTAssertFalse(answer.value.lowercased().contains("keep-alive"), answer.value)
        client.send(content: Data("GET /fake/2 HTTP/1.1\r\nHost: 127.0.0.1\r\n\r\n".utf8), completion: .contentProcessed { _ in })
        Thread.sleep(forTimeInterval: 0.7)
        XCTAssertEqual(server.received.value.count, 1, "\(server.received.value)")
    }

    func testAPageThatPointsItsOwnNameAtTheRelayIsRefused() throws {
        func names(_ host: String) throws -> Bool {
            StubProxy.namesThisMac(try XCTUnwrap(StubRequestHead(Array("GET / HTTP/1.1\r\n\(host)\r\n\r\n".utf8))))
        }
        for host in ["Host: 127.0.0.1:8090", "Host: localhost:8090", "Host: LOCALHOST", "Host: 10.0.2.2:8090", "Host: [::1]:8090", "Accept: */*"] {
            XCTAssertTrue(try names(host), host)
        }
        for host in ["Host: evil.example:8090", "Host: localhost.evil.example", "Host: 127.0.0.1.evil.example", "Host: a@b c"] {
            XCTAssertFalse(try names(host), host)
        }
        let server = try TLSServer(reply: ok)
        defer { server.stop() }
        let bench = try bench(port: server.port, trusting: [server.certificate])
        defer { bench.stop() }
        let result = try Shell.run(["/usr/bin/curl", "-s", "-o", "/dev/null", "-w", "%{http_code}", "-H", "Host: evil.example",
                                    "http://127.0.0.1:\(bench.proxy.listenPort)/a"], timeout: 15)
        XCTAssertEqual(result.output, "403")
        XCTAssertEqual(server.received.value, [])
    }

    /// 名前をもう一度引いてつなぐと、断ったアドレスへ届きうる
    func testOnlyTheCheckedAddressesAreConnected() throws {
        let server = try TLSServer(reply: ok)
        defer { server.stop() }
        try XCTSkipUnless(Set(SandboxProxy.resolve("localhost") ?? []).isSuperset(of: ["127.0.0.1", "::1"]), "localhost が両方のアドレスを返さない")
        let bench = try bench(port: server.port, trusting: [server.certificate], policy: {
            ProxyDestinationPolicy(ownAddresses: ["127.0.0.1"], deniedNetworks: [], refuseSpecialAddresses: false)
        })
        defer { bench.stop() }
        XCTAssertEqual(try get(bench).status, 502)
        XCTAssertEqual(server.received.value, [])
    }

    private func raw(_ bench: Bench, _ request: String) throws -> String {
        let client = NWConnection(host: "127.0.0.1", port: .init(rawValue: bench.proxy.listenPort)!, using: .tcp)
        defer { client.cancel() }
        client.start(queue: .global())
        let answer = LockedValue(""), arrived = expectation(description: "the response")
        client.send(content: Data(request.utf8), completion: .contentProcessed { _ in })
        client.receive(minimumIncompleteLength: 1, maximumLength: 65536) { data, _, _, _ in
            answer.value = String(decoding: data ?? Data(), as: UTF8.self)
            arrived.fulfill()
        }
        wait(for: [arrived], timeout: 10)
        return answer.value
    }

    func testARequestSentTogetherWithTheFirstDoesNotReachTheServer() throws {
        let second = "GET /fake/2 HTTP/1.1\r\nHost: 127.0.0.1\r\n\r\n"
        for (headers, body) in [("Content-Length: 1", "x"), ("Transfer-Encoding: chunked", "3;a=b\r\nabc\r\n0\r\nT: 1\r\n\r\n"), ("Accept: */*", "")] {
            let server = try TLSServer(reply: ok, keepsOpen: true)
            defer { server.stop() }
            let bench = try bench(port: server.port, trusting: [server.certificate])
            defer { bench.stop() }
            let answer = try raw(bench, "POST /a HTTP/1.1\r\nHost: 127.0.0.1\r\n\(headers)\r\n\r\n\(body)\(second)")
            XCTAssertTrue(answer.hasPrefix("HTTP/1.1 200"), answer)
            Thread.sleep(forTimeInterval: 0.4)
            let all = server.received.value.joined()
            XCTAssertFalse(all.contains("/fake/2"), "\(headers): \(all)")
        }
    }

    func testALargeBodyArrivesWhole() throws {
        let server = try TLSServer(reply: ok)
        defer { server.stop() }
        let bench = try bench(port: server.port, trusting: [server.certificate])
        defer { bench.stop() }
        let body = String(repeating: "0123456789", count: 60_000)
        XCTAssertEqual(try get(bench, body: body).body, "real")
        XCTAssertEqual(server.received.value.first?.hasSuffix("\r\n\r\n" + body), true)
    }

    func testAServerThatDoesNotTakeTheBodyIsA502() throws {
        let server = try TLSServer(reply: [], reads: false)
        defer { server.stop() }
        let bench = try bench(port: server.port, trusting: [server.certificate])
        defer { bench.stop() }
        XCTAssertEqual(try get(bench, body: String(repeating: "x", count: 30_000_000)).status, 502)
        XCTAssertEqual(bench.unreachable.value.count, 1, "\(bench.unreachable.value)")
    }

    func testTheEndOfABodyIsFoundWhereverTheBytesAreSplit() {
        func cut(_ framing: StubBodyReader.Framing?, _ text: String, step: Int) -> (String, Bool) {
            var cutter = StubBodyCutter(framing), kept: [UInt8] = []
            let bytes = Array(text.utf8)
            for start in stride(from: 0, to: bytes.count, by: step) {
                let piece = bytes[start..<min(start + step, bytes.count)]
                kept += piece.prefix(cutter.take(piece))
            }
            return (String(decoding: kept, as: UTF8.self), cutter.isDone)
        }
        let chunks = "A ;x=1\r\n0123\r\n6789\r\n1\r\nz\r\n0\r\nT: v\r\n\r\n"
        for step in [1, 2, 3, 7, 100] {
            XCTAssertTrue(cut(.chunked, chunks + "GET /2", step: step) == (chunks, true), "\(step)")
            XCTAssertTrue(cut(.length(3), "abcdef", step: step) == ("abc", true), "\(step)")
            XCTAssertTrue(cut(.length(9), "abcdef", step: step) == ("abcdef", false), "\(step)")
            XCTAssertTrue(cut(StubBodyReader.Framing.none, "abc", step: step) == ("", true), "\(step)")
            XCTAssertTrue(cut(nil, "abc", step: step) == ("abc", false), "\(step)")
            XCTAssertTrue(cut(.chunked, "1\r\nab\r\n", step: step) == ("1\r\na", true), "枠が壊れている \(step)")
            XCTAssertTrue(cut(.chunked, "zz\r\n", step: step) == ("", true), "大きさが読めない \(step)")
        }
    }

    func testClosingTheAppsSideClosesTheConnectionToASilentServer() throws {
        for (server, body) in [(try TLSServer(reply: []), "x"), (try TLSServer(reply: [], reads: false), String(repeating: "x", count: 30_000_000))] {
            defer { server.stop() }
            let bench = try bench(port: server.port, trusting: [server.certificate])
            defer { bench.stop() }
            XCTAssertThrowsError(try get(bench, body: body, timeout: 1.5))
            waitUntil("相手との接続が残っている(本文 \(body.count) バイト)") { bench.external.connectionCount.value == 0 && bench.proxy.connectionCount == 0 }
        }
    }

    func testAConnectionThatIsNotHTTPIsNotForwardedAndIsReported() throws {
        let server = try TLSServer(reply: ok)
        defer { server.stop() }
        let bench = try bench(port: server.port, trusting: [server.certificate])
        defer { bench.stop() }
        let session = URLSession(configuration: .ephemeral), done = expectation(description: "fails")
        session.dataTask(with: URL(string: "https://127.0.0.1:\(bench.proxy.listenPort)/")!) { _, _, error in
            XCTAssertNotNil(error)
            done.fulfill()
        }.resume()
        wait(for: [done], timeout: 10)
        session.invalidateAndCancel()
        XCTAssertTrue(bench.unreachable.value.first?.contains("point the app at http://") == true, "\(bench.unreachable.value)")
        XCTAssertEqual(server.received.value, [])
    }
}
