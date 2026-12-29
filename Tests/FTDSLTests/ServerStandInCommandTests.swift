// stub の加工・fake・receivedRequests の DSL 側。中継は本物のソケット・デバイスの見分けだけ差し替える。

import XCTest
@testable import FTCore
@testable import FTDSL

private struct Shop { var cart: [String: Int] = [:]; var orders: [String] = [] }

final class ServerStandInCommandTests: XCTestCase {
    private final class Sink: @unchecked Sendable {
        let events = LockedValue<[ScenarioEvent]>([])
        var logs: [String] { events.value.filter { $0.kind == "log" }.compactMap(\.message) }
    }

    private final class NullDriver: AppDriver, @unchecked Sendable {
        let terminated = LockedValue<[String]>([])
        func status() async throws -> StatusResponse { StatusResponse(ready: true, device: "stub", osVersion: "-", sessionBundleID: nil) }
        func install(packagePath: String) async throws -> String? { nil }
        func uninstall(bundleID: String) async throws {}
        func isAppForeground(bundleID: String) async throws -> Bool { false }
        func launch(bundleID: String) async throws {}
        func snapshot() async throws -> SnapshotResponse {
            SnapshotResponse(sessionBundleID: nil, screen: FTRect(x: 0, y: 0, width: 400, height: 800), elements: [], truncatedCount: 0)
        }
        func tap(ref: Int) async throws {}
        func tap(x: Double, y: Double) async throws {}
        func type(ref: Int?, text: String) async throws {}
        func swipe(_ direction: FTSwipeDirection) async throws {}
        func press(ref: Int, duration: Double) async throws {}
        func screenshot() async throws -> Data { Data() }
        func terminate() async throws {}
        func terminate(bundleID: String) async throws { terminated.withLock { $0.append(bundleID) } }
    }

    private let sink = Sink()
    private var driver = NullDriver()
    private var control: StubControl!
    private var proxy: StubProxy!
    private var path = ""

    override func setUpWithError() throws {
        control = StubControl { _, _, _ in "not used" }
        proxy = try StubProxy(listenAddress: "127.0.0.1", listenPort: 0, upstreamPort: nil, control: control,
                              findOwner: { _, _ in .device(.simulator(udid: "A"), pid: 1) })
        path = NSTemporaryDirectory() + "stand-\(UUID().uuidString.prefix(8)).sock"
        try control.start(path: path, ports: [proxy.listenPort])
    }

    override func tearDown() {
        FTRuntime.tearDown()
        control.stop()
        proxy.stop()
    }

    @discardableResult
    private func start(dryRun: Bool = false, fakes: Bool = true) -> FTDriveCore {
        let core = FTDriveCore(driver: driver, platform: "ios", app: "com.example.app", scenarioID: "T.S0010", scenarioTitle: "t",
                               delegate: nil, healingEnabled: false, tunables: RunTunables(), dryRun: dryRun,
                               fingerprintCacheURL: URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("ft-stand-in.json"),
                               emit: { [sink] event in sink.events.withLock { $0.append(event) } })
        core.stubs.configure(.socket(path: path, device: .simulator(udid: "A")))
        core.fakesEnabled = fakes
        core.currentSection = "action"
        FTRuntime.bootstrap(core: core, dslThread: Thread.current)
        return core
    }

    @discardableResult
    private func send(_ method: String, _ path: String, _ body: String? = nil, headers: [String: String] = [:]) -> HTTPResponse {
        let outcome = performHTTP(session: .init(configuration: .ephemeral), url: "http://127.0.0.1:\(proxy.listenPort)\(path)", method: method,
                                  headers: headers, body: body, timeout: 10)
        guard case .response(let response) = outcome else { return HTTPResponse(status: -1, headers: [:], data: Data()) }
        return response
    }

    private func steps(_ core: FTDriveCore) -> [DSLStepRecord] { core.finalRecord.scenes.flatMap(\.steps) }
    private func failures(_ core: FTDriveCore) -> [String] {
        steps(core).compactMap { if case .failed(let reason) = $0.status { return reason } else { return nil } }
    }

    private func shop() -> Fake<Shop> {
        fake("/api/cart*", "/api/orders*", state: Shop()) { f in
            f.on("POST /api/cart") { request, state in
                state.cart[request.json["productId"].string, default: 0] += request.json["quantity"].int
                return .json(["items": state.cart], status: 201)
            }
            f.on("GET /api/cart") { _, state in .json(["items": state.cart]) }
            f.on("DELETE /api/cart/*") { request, state in
                state.cart[request.pathComponents.last ?? ""] = nil
                return .status(204)
            }
            f.on("POST /api/orders") { _, state in
                state.orders.append("o\(state.orders.count + 1)")
                state.cart = [:]
                return .json(["id": state.orders.last!])
            }
        }
    }

    func testAFakeKeepsStateAcrossRequestsAndTheScenarioSeesACopy() {
        let core = start()
        let shop = shop()
        XCTAssertEqual(send("POST", "/api/cart", #"{"productId":"p1","quantity":2}"#).status, 201)
        send("POST", "/api/cart", #"{"productId":"p1","quantity":1}"#)
        send("POST", "/api/cart", #"{"productId":"p2","quantity":1}"#)
        XCTAssertEqual(send("GET", "/api/cart").text, #"{"items":{"p1":3,"p2":1}}"#)
        XCTAssertEqual(send("DELETE", "/api/cart/p2").status, 204)
        XCTAssertEqual(shop.state.cart, ["p1": 3])
        shop.update { $0.cart["p9"] = 9 }
        XCTAssertEqual(send("GET", "/api/cart").text, #"{"items":{"p1":3,"p9":9}}"#)
        XCTAssertEqual(send("POST", "/api/orders").text, #"{"id":"o1"}"#)
        XCTAssertEqual(shop.state.cart, [:])
        XCTAssertEqual(failures(core), [])
    }

    /// 同時に届いても数え漏れない(読んで足して書く間に他の処理が割り込まない)
    func testRequestsArrivingTogetherAreAllCounted() {
        start()
        let counter = fake("/n", state: 0) { f in
            f.on("POST /n") { _, state in
                let before = state
                usleep(2_000)
                state = before + 1
                return .status(204)
            }
        }
        let me = UncheckedTransfer(self)
        DispatchQueue.concurrentPerform(iterations: 40) { _ in me.value.send("POST", "/n") }
        XCTAssertEqual(counter.state, 40)
    }

    func testARequestTheFakeDoesNotDefineFailsTheScenarioAtTheNextStep() {
        let core = start()
        _ = shop()
        XCTAssertEqual(send("PATCH", "/api/cart/1").status, 501)
        XCTAssertFalse(core.scenarioAborted)
        core.recordStep(description: "tap", status: .passed, file: "x.swift", line: 1, command: "tap")
        XCTAssertTrue(core.scenarioAborted)
        XCTAssertEqual(failures(core).count, 1)
        XCTAssertTrue(failures(core)[0].contains("[FAKE] Shop") && failures(core)[0].contains("PATCH /api/cart/1"), failures(core)[0])
    }

    func testAMissingKeyInTheRequestFailsTheScenarioAndNamesTheKeys() {
        let core = start()
        _ = shop()
        XCTAssertEqual(send("POST", "/api/cart", #"{"product_id":"p1","quantity":2}"#).status, 500)
        core.settleServerStandIns()
        XCTAssertTrue(failures(core).first?.contains("\"productId\" does not exist (keys here: product_id, quantity)") == true, "\(failures(core))")
    }

    func testAnErrorThrownInABlockFailsTheScenario() {
        struct Broken: Error {}
        let core = start()
        stub("GET /a") { _ in throw Broken() }
        XCTAssertEqual(send("GET", "/a").status, 500)
        core.settleServerStandIns()
        XCTAssertTrue(failures(core).first?.contains("threw an error") == true)
    }

    func testForwardingWhereThereIsNoRealServerFailsTheScenario() {
        let core = start()
        stub("GET /a") { $0.forward() }
        XCTAssertEqual(send("GET", "/a").status, 500)
        core.settleServerStandIns()
        XCTAssertTrue(failures(core).first?.contains("no real server") == true)
    }

    func testAnAppThatGaveUpDoesNotFailTheScenario() {
        func problems(isAbandoned: Bool) -> (reply: StubHTTPReply, problems: [String]) {
            var problems: [String] = []
            let request = StubbedRequest(app: AppRequest(raw: StubHTTPRequest(method: "GET", target: "/a", headers: [], body: Data()))) {
                .failure(.init("gone", isAbandoned: isAbandoned))
            }
            let reply = ServerStandInRun.reply("stub", scope: .init(), problems: { problems.append($0) }) {
                let response = request.forward()
                _ = response.json["items"]  // 502 には JSON が無い
                return response
            }
            return (reply, problems)
        }
        let abandoned = problems(isAbandoned: true)
        XCTAssertEqual(abandoned.problems, [])
        XCTAssertTrue(abandoned.reply.disconnect)
        XCTAssertFalse(problems(isAbandoned: false).problems.isEmpty)
    }

    func testAFailureBeforeTheAppGaveUpIsStillReported() {
        var results: [Result<StubHTTPReply, StubDeclarationError>] = [.failure(.init("no answer")), .failure(.init("gone", isAbandoned: true))]
        let request = StubbedRequest(app: AppRequest(raw: StubHTTPRequest(method: "GET", target: "/a", headers: [], body: Data()))) { results.removeFirst() }
        start()
        let counter = fake("/n", state: 0) { f in f.on("GET /n") { _, _ in .status(204) } }
        var problems: [String] = []
        _ = ServerStandInRun.reply("stub", scope: .init(), problems: { problems.append($0) }) {
            // 切られたことは外側の処理にも伝わり、内側で先に起きた失敗は残る
            counter.update { _ in _ = request.forward(); _ = request.forward() }
            return .json(ServerResponse.status(502).json)
        }
        XCTAssertEqual(problems, ["stub: forward(): no answer"])

        results = [.failure(.init("gone", isAbandoned: true))]
        problems = []
        _ = ServerStandInRun.reply("stub", scope: .init(), problems: { problems.append($0) }) {
            let response = request.forward()
            counter.update { $0 = response.json["count"].int }
            return response
        }
        XCTAssertEqual(problems, [], "切られた後に始めた処理の誤りは数えない")
    }

    func testCommandsInsideABlockAreRefused() {
        let core = start()
        stub("GET /a") { _ in home(); return .status(200) }
        send("GET", "/a")
        XCTAssertTrue(core.scenarioAborted)
        XCTAssertTrue(failures(core).contains { $0.contains("outside the DSL thread") }, "\(failures(core))")
    }

    func testReadingTheFakeInsideItselfIsReportedInsteadOfHanging() {
        let core = start()
        let box = LockedValue<Fake<Int>?>(nil)
        let counter = fake("/n", state: 7) { f in
            f.on("GET /n") { _, _ in .json(["n": box.value?.state ?? -1]) }
        }
        box.value = counter
        XCTAssertEqual(send("GET", "/n").status, 500)
        core.settleServerStandIns()
        XCTAssertTrue(failures(core).first?.contains("use the state given to on") == true)
    }

    func testReadingTheFakeInsideItsUpdateIsReportedInsteadOfHanging() {
        let core = start()
        let counter = fake("/n", state: 7) { f in f.on("GET /n") { _, state in .json(["n": state]) } }
        counter.update { $0 = counter.state + 1 }
        XCTAssertTrue(failures(core).first?.contains("use the state given to on(…) / update") == true, "\(failures(core))")
    }

    /// 最後のステップの後・終わりの確認の後に起きた誤りも緑にしない
    func testAProblemAfterTheLastStepStillFailsTheScenario() {
        let core = start()
        _ = shop()
        core.settleServerStandIns()
        send("PATCH", "/api/cart/1")
        core.reportStubs()
        XCTAssertFalse(core.finalRecord.passed)
        XCTAssertEqual(failures(core).count, 1)
    }

    /// 応答を返し終える前にシナリオが終わっても、ブロックの誤りを拾う
    func testAProblemInABlockStillRunningAtTheEndFailsTheScenario() {
        let core = start()
        let entered = DispatchSemaphore(value: 0)
        stub("GET /slow") { request in
            entered.signal()
            usleep(300_000)
            return .text(request.json["x"].string)
        }
        let me = UncheckedTransfer(self)
        Thread.detachNewThread { me.value.send("GET", "/slow") }
        entered.wait()
        core.reportStubs()
        XCTAssertEqual(failures(core).count, 1)
        XCTAssertFalse(core.finalRecord.passed)
    }

    func testAMistakeWhileReadingAValueDoesNotNameACommand() {
        let core = start()
        _ = JSONValue.parse("{}")!["x"].int
        XCTAssertEqual(steps(core).count, 1)
        XCTAssertNil(steps(core)[0].command)
    }

    func testDifferentValuesAreNotEqual() {
        for (left, right) in [("1e200", "2e200"), (#"{"a":1,"a":1}"#, #"{"a":1,"b":2}"#), ("1", "true"), ("[1]", "[1,2]")] {
            XCTAssertFalse(JSONValue.parse(left)! == JSONValue.parse(right)!, "\(left) \(right)")
        }
        XCTAssertTrue(JSONValue.parse("1.50")! == JSONValue.parse("1.5")!)
        XCTAssertTrue(JSONValue.parse(#"{"a":1,"b":2}"#)! == JSONValue.parse(#"{"b":2,"a":1}"#)!)
    }

    func testComparingAMissingKeyFailsInsteadOfBeingFalse() {
        for read in [{ $0["stokc"] == 0 }, { $0["stokc"] != 0 }, { $0["stokc"].isNull }, { "\($0["stokc"])" == "x" }] as [(JSONValue) -> Bool] {
            let core = start()
            _ = read(JSONValue.parse(#"{"stock":null}"#)!)
            XCTAssertTrue(failures(core).first?.contains("\"stokc\" does not exist (keys here: stock)") == true, "\(failures(core))")
        }
        let core = start()
        let value = JSONValue.parse(#"{"stock":null}"#)!
        XCTAssertTrue(value["stock"].isNull && value["stock"] == .null && value["stock"] != 0)
        XCTAssertEqual(failures(core), [])
    }

    func testNumbersJSONCannotHoldFail() {
        for number in [Double.nan as Any, Double.infinity, Float.nan, NSNumber(value: Double.nan)] {
            let core = start()
            XCTAssertEqual(JSONValue(number).text, "null")
            XCTAssertTrue(failures(core).first?.contains("JSON cannot hold the number") == true, "\(failures(core))")
        }
        XCTAssertEqual(JSONValue([true, 1, Float(0.5), UInt64.max, Decimal(string: "19.90")!] as [Any]).text, "[true,1,0.5,18446744073709551615,19.9]")
    }

    func testDeclarationMistakesFailAtTheLineEvenInDryRun() {
        for declare in [{ _ = fake("/a", state: 0) { _ in } },
                        { _ = fake("/a", state: 0) { f in f.on("GET /b") { _, _ in .status(200) } } },
                        { _ = fake("/a", state: 0) { f in f.on("GET /a") { _, _ in .status(200) }; f.on("GET /a") { _, _ in .status(200) } } },
                        { _ = fake("/a", state: NSMutableArray()) { f in f.on("GET /a") { _, _ in .status(200) } } },
                        { _ = fake("GET /a", state: 0) { f in f.on("GET /a") { _, _ in .status(200) } } },
                        { stub("GET /a", times: 0) { _ in .status(200) } },
                        { _ = receivedRequests("/a") }] {
            XCTAssertEqual(failures({ let core = start(dryRun: true); declare(); return core }()).count, 1)
        }
        let core = start(dryRun: true)
        _ = shop()
        receivedRequests("GET /a").last.json["x"].int.thisIs(1)
        XCTAssertEqual(failures(core), [], "dry-run では届くものが無い")
    }

    func testTheMostSpecificRouteAnswersWhateverTheOrder() {
        start()
        _ = fake("/o*", state: 0) { f in
            f.on("* /o*") { _, _ in .text("any") }
            f.on("GET /o/1") { _, _ in .text("exact") }
            f.on("GET /o/*") { _, _ in .text("item") }
        }
        XCTAssertEqual(["/o/1", "/o/2", "/o"].map { send("GET", $0).text }, ["exact", "item", "any"])
    }

    func testABrowserPreflightIsAnsweredWithoutADeclaration() {
        let core = start()
        _ = shop()
        let reply = send("OPTIONS", "/api/cart", headers: ["Origin": "http://web", "Access-Control-Request-Method": "POST",
                                                           "Access-Control-Request-Headers": "content-type"])
        XCTAssertEqual(reply.status, 204)
        XCTAssertEqual(reply.headers["access-control-allow-headers"], "content-type")
        core.settleServerStandIns()
        XCTAssertEqual(failures(core), [])
    }

    // MARK: 届いたリクエスト

    func testReceivedRequestsCountAndReadWhatWasSent() {
        let core = start()
        _ = shop()
        send("POST", "/api/orders?src=app%20x", #"{"quantity":2}"#, headers: ["X-Id": "7"])
        send("POST", "/api/orders", #"{"quantity":3}"#)
        let orders = receivedRequests("POST /api/orders")
        orders.count.thisIs(2)
        orders.last.json["quantity"].int.thisIs(3)
        XCTAssertEqual(orders.first.query, ["src": "app x"])
        XCTAssertEqual(orders.first.headers["x-id"], "7")
        XCTAssertEqual(orders.first.headers["X-ID"], "7")
        XCTAssertEqual(failures(core), [])
        orders.count.thisIs(1)
        XCTAssertEqual(failures(core).count, 1, "二重送信は赤になる")
    }

    func testReceivedRequestsBeforeRecordingFailsInsteadOfReturningZero() {
        let core = start()
        XCTAssertEqual(receivedRequests("POST /a").count, 0)
        XCTAssertTrue(failures(core).first?.contains("call recordRequests()") == true)
    }

    func testReadingARequestThatNeverArrivedFails() {
        let core = start()
        recordRequests()
        _ = receivedRequests("POST /a").last.json["quantity"].int
        XCTAssertTrue(failures(core).first?.contains("no request to POST /a") == true, "\(failures(core))")
    }

    /// `first?.` と書けると、0件のときに検証が飛んで緑になる
    func testTheFirstAndLastRequestAreNotOptional() {
        XCTAssertFalse(ReceivedRequests.self is any Collection.Type)
        start()
        recordRequests()
        send("POST", "/a", "1")
        send("POST", "/a", "2")
        XCTAssertEqual(receivedRequests("POST /a").map(\.text), ["1", "2"])
        XCTAssertEqual(receivedRequests("POST /a")[1].text, "2")
    }

    /// 名指しで止める(iOS のドライバの terminate は最後に起動した別のアプリを止める)
    func testTheNamedAppIsStoppedThroughTheGivenDoor() async {
        let core = start()
        stub("GET /a", status: 500)
        core.reportStubs()
        let stopped = LockedValue<[String]>([])
        core.stopAppByName = { id in stopped.withLock { $0.append(id) } }
        await core.endServerStandIns(keepsApp: false)
        XCTAssertEqual(stopped.value, ["com.example.app"])
        XCTAssertEqual(driver.terminated.value, [])
    }

    func testAFakeTurnedOffSaysWhyNothingWasRecorded() {
        let core = start(fakes: false)
        core.stubs.configure(.unavailable(reason: "the relay is not there"))
        _ = shop()
        _ = receivedRequests("GET /api/cart")
        XCTAssertTrue(failures(core).first?.contains("the relay is not there") == true, "\(failures(core))")
    }

    // MARK: 外す・終わり・ログ

    func testAFakeTurnedOffReachesTheServerAndItsStateCannotBeRead() {
        let core = start(fakes: false)
        let shop = shop()
        XCTAssertFalse(shop.isEnabled)
        XCTAssertEqual(send("GET", "/api/cart").status, 502, "この中継には本物が無い = 流れた")
        XCTAssertTrue(sink.logs.contains { $0.contains("turned off in this run (fakes: false)") }, "\(sink.logs)")
        XCTAssertEqual(receivedRequests("GET /api/cart").count, 1, "外しても記録は始まる")
        XCTAssertTrue(steps(core)[0].description.contains("turned off"))
        _ = shop.state
        XCTAssertEqual(failures(core).count, 1)
    }

    func testRequestsThatNoServerAnsweredAreWarnedAtTheEnd() throws {
        let external = try ExternalUpstream(url: "https://127.0.0.1:1", allowedDomains: ["127.0.0.1"], writes: [], destinationPolicy: { .permissive }, extraAnchors: [])
        let forwarding = try StubProxy(listenAddress: "127.0.0.1", listenPort: 0, upstreamPort: nil, external: external, control: control,
                                       findOwner: { _, _ in .device(.simulator(udid: "A"), pid: 1) })
        defer { forwarding.stop() }
        let core = start()
        recordRequests()
        send("GET", "/unserved")
        _ = performHTTP(session: .init(configuration: .ephemeral), url: "http://127.0.0.1:\(forwarding.listenPort)/unreachable", method: "GET",
                        headers: [:], body: nil, timeout: 10)
        core.reportStubs()
        let warnings = sink.logs.filter { $0.hasPrefix("⚠️") }
        XCTAssertTrue(warnings.contains { $0.contains("without a real server") && $0.contains("GET /unserved") }, "\(warnings)")
        XCTAssertTrue(warnings.contains { $0.contains("(forwardTo)") && $0.contains("GET /unreachable (cannot reach https://127.0.0.1:1") }, "\(warnings)")
    }

    func testRepliesAreShownUnderTheStepAndSummedAtTheEnd() throws {
        let core = start()
        _ = shop()
        stub("GET /images/*", status: 404)
        for index in 0..<3 { send("GET", "/images/a.png?token=\(index)") }
        send("GET", "/api/cart")
        core.recordStep(description: "tap", status: .passed, file: "x.swift", line: 1, command: "tap")
        let expected = ["[STUB] GET /images/a.png?token=… → 404 (fixed, not sent to the server) ×3", "[FAKE] Shop GET /api/cart → 200"]
        XCTAssertEqual(steps(core).last?.serverReplies, expected)
        XCTAssertEqual(sink.logs, expected.map { "      ↳ " + $0 })
        core.reportStubs()
        XCTAssertEqual(core.stubUsage, StubUsage(stubs: 1, fakes: ["Shop"], stubReplies: 3, fakeReplies: 1, realReplies: 0))
        XCTAssertTrue(sink.logs.contains("[STUB][FAKE] server replies: 3 by stub, 1 by fake (Shop), 0 by the real server (since the first stub / fake)"), "\(sink.logs)")
        let dir = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("stand-in-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        let report = try String(contentsOf: ScenarioReportWriter.write(record: core.finalRecord, to: dir, stubUsage: core.stubUsage), encoding: .utf8)
        XCTAssertTrue(report.contains("  - ↳ \\[FAKE\\] Shop GET /api/cart → 200") || report.contains("  - ↳ [FAKE] Shop GET /api/cart → 200"), report)
        XCTAssertTrue(report.contains("T.S0010 — t [STUB][FAKE]"), report)
    }

    func testAScenarioWithoutStandInsLogsNothing() async {
        let core = start()
        XCTAssertNil(core.stubs.watchRefusedWrites())
        XCTAssertFalse(core.stubs.isWatching, "外部のサーバーへ流す中継が無ければ、つなぎ続けない")
        core.recordStep(description: "tap", status: .passed, file: "x.swift", line: 1, command: "tap")
        core.reportStubs()
        await core.endServerStandIns(keepsApp: false)
        XCTAssertEqual(sink.logs, [])
        XCTAssertNil(core.stubUsage)
        XCTAssertEqual(driver.terminated.value, [])
    }

    /// 外部のサーバーへ送らなかった書き込みは、代役を宣言していなくても失敗。代役を使った扱い([STUB] の印・終わりのアプリの停止)にはしない
    func testAWriteKeptFromTheExternalServerFailsAScenarioWithoutStandIns() async throws {
        let external = try ExternalUpstream(url: "https://api.example.com", allowedDomains: ["api.example.com"], writes: [])
        let plain = proxy
        defer { plain?.stop() }
        proxy = try StubProxy(listenAddress: "127.0.0.1", listenPort: 0, upstreamPort: nil, external: external, control: control,
                              findOwner: { _, _ in .device(.simulator(udid: "A"), pid: 1) })
        let core = start()
        XCTAssertNil(core.stubs.watchRefusedWrites())
        core.recordStep(description: "tap", status: .passed, file: "x.swift", line: 1, command: "tap")
        XCTAssertEqual(send("POST", "/api/orders", "{}").status, 403)
        core.reportStubs()
        XCTAssertFalse(core.finalRecord.passed)
        XCTAssertEqual(failures(core).count, 1)
        XCTAssertTrue(failures(core).first?.contains("did not send POST /api/orders") ?? false, "\(failures(core))")
        XCTAssertNil(core.stubUsage)
        XCTAssertFalse(core.stubs.isWatching)
        await core.endServerStandIns(keepsApp: false)
        XCTAssertEqual(driver.terminated.value, [])
    }

    /// 中継が途中で居なくなっても、それまでの知らせは失敗にし、確認できなかったことを言う
    func testNoticesReceivedBeforeTheRelayWentAwayStillFailTheScenario() throws {
        control.noteForwardsOutside()
        let core = start()
        XCTAssertNil(core.stubs.watchRefusedWrites())
        control.reportProblem("the relay did not send POST /x", on: .simulator(udid: "A"))
        XCTAssertNil(core.stubs.watchRefusedWrites())
        control.stop()
        core.reportStubs()
        XCTAssertEqual(failures(core), ["the relay did not send POST /x"])
        XCTAssertTrue(sink.logs.contains { $0.contains("cannot tell whether a write was kept") }, "\(sink.logs)")
    }

    func testTheAppIsClosedAfterStandInsUnlessTheNextTestContinuesOnTheScreen() async {
        for (keeps, launched, expected) in [(false, true, ["com.example.app"]), (true, true, []), (false, false, ["com.example.app"])] {
            driver = NullDriver()
            let core = start()
            if launched { core.executor.appUnderTestLife.noteLaunched() }
            stub("GET /a", status: 500)
            core.reportStubs()
            await core.endServerStandIns(keepsApp: keeps)
            XCTAssertEqual(driver.terminated.value, expected)
            XCTAssertFalse(core.stubs.isOpen)
        }
    }

    // MARK: JSON

    func testJSONKeepsUntouchedPartsAndRefusesUnknownKeys() {
        let core = start()
        let source = #"{"b":19.90,"a":12345678901234567890,"items":[{"stock":3},{"stock":null}],"s":"é\n\"x\""}"#
        var value = JSONValue.parse(source)!
        XCTAssertEqual(value.text, #"{"b":19.90,"a":12345678901234567890,"items":[{"stock":3},{"stock":null}],"s":"é\n\"x\""}"#)
        for index in 0..<value["items"].count { value["items"][index]["stock"] = 0 }
        value.add("new", ["n": 1])
        value.remove("a")
        value["b"] = JSONValue(Optional(2.5) as Any)
        XCTAssertEqual(value.text, #"{"b":2.5,"items":[{"stock":0},{"stock":0}],"s":"é\n\"x\"","new":{"n":1}}"#)
        XCTAssertEqual(failures(core), [])
        XCTAssertFalse(value["stokc"].exists)
        value["stokc"] = 1
        XCTAssertTrue(failures(core).first?.contains("use add(\"stokc\", value)") == true, "\(failures(core))")
    }

    func testValuesOfEveryKindBecomeJSON() {
        struct Item: Codable { let id: Int; let ok: Bool }
        start()
        XCTAssertEqual(ServerResponse.json(["n": 1, "d": 1.5, "b": true, "s": "x", "z": NSNull(), "a": [1, 2], "o": Int?.none as Any]).text,
                       #"{"a":[1,2],"b":true,"d":1.5,"n":1,"o":null,"s":"x","z":null}"#)
        XCTAssertEqual(ServerResponse.json([Item(id: 1, ok: true)]).json[0]["ok"].bool, true)
        XCTAssertEqual(ServerResponse.json(Item(id: 1, ok: false)).json["id"].int, 1)
        XCTAssertEqual(ServerResponse.json([], status: 201).text, "[]")
        XCTAssertNil(JSONValue.parse("{\"a\":}"))
        XCTAssertNil(JSONValue.parse("[1] x"))
        XCTAssertNil(JSONValue.parse(String(repeating: "[", count: 5_000)))
    }

    func testHeadersThatAreNotTouchedStayAsTheyWere() {
        var response = ServerResponse(StubHTTPReply(status: 200, headers: [.init("Set-Cookie", "a=1"), .init("Set-Cookie", "b=2"), .init("X-A", "1")]))
        response.headers["x-a"] = "2"
        XCTAssertEqual(response.raw.headers, [.init("Set-Cookie", "a=1"), .init("Set-Cookie", "b=2"), .init("x-a", "2")])
        response.headers["set-cookie"] = nil
        XCTAssertEqual(response.raw.headers, [.init("x-a", "2")])
        var json = ServerResponse.json([:])
        json.headers["content-type"] = "application/problem+json"
        XCTAssertEqual(json.raw.headers, [.init("content-type", "application/problem+json")], "綴りが違っても2つにならない")
    }
}
