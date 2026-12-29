// `fake` が応える WebSocket。アプリの役は URLSession の本物の WebSocket クライアントと、生のソケット。

import XCTest
@testable import FTCore
@testable import FTDSL

private struct Chat { var log: [String] = []; var connections = 0 }

final class FakeWebSocketTests: XCTestCase {
    private let events = LockedValue<[ScenarioEvent]>([])
    private var control: StubControl!
    private var proxy: StubProxy!
    private var path = ""
    private let session = URLSession(configuration: .ephemeral)

    override func setUpWithError() throws {
        control = StubControl { _, _, _ in "not used" }
        proxy = try StubProxy(listenAddress: "127.0.0.1", listenPort: 0, upstreamPort: nil, control: control,
                              findOwner: { _, _ in .device(.simulator(udid: "A"), pid: 1) })
        path = NSTemporaryDirectory() + "ws-\(UUID().uuidString.prefix(8)).sock"
        try control.start(path: path, ports: [proxy.listenPort])
    }

    override func tearDown() {
        session.invalidateAndCancel()
        FTRuntime.tearDown()
        control.stop()
        proxy.stop()
    }

    @discardableResult
    private func start(dryRun: Bool = false, fakes: Bool = true) -> FTDriveCore {
        let core = FTDriveCore(driver: NoDriver(), platform: "ios", app: "com.example.app", scenarioID: "T.S0010", scenarioTitle: "t",
                               delegate: nil, healingEnabled: false, tunables: RunTunables(), dryRun: dryRun,
                               fingerprintCacheURL: URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("ft-ws.json"),
                               emit: { [events] event in events.withLock { $0.append(event) } })
        core.stubs.configure(.socket(path: path, device: .simulator(udid: "A")))
        core.fakesEnabled = fakes
        core.currentSection = "action"
        FTRuntime.bootstrap(core: core, dslThread: Thread.current)
        return core
    }

    private func failures(_ core: FTDriveCore) -> [String] {
        core.settleServerStandIns()
        return core.finalRecord.scenes.flatMap(\.steps).compactMap { if case .failed(let reason) = $0.status { return reason } else { return nil } }
    }
    /// 中継からの知らせは別の線で届く。報告の1往復で、それより前の分が揃う
    private func settledFailures(_ core: FTDriveCore) -> [String] {
        _ = core.stubs.report()
        return failures(core)
    }

    private func chat() -> Fake<Chat> {
        fake("/ws/*", "/api/rooms", state: Chat()) { f in
            f.on("GET /api/rooms") { _, _ in .json(["rooms": ["a"]]) }
            f.onConnect("/ws/chat") { request, state in
                state.connections += 1
                return [.json(["hello": request.query["name"] ?? ""]), .text("2")]
            }
            f.onMessage("/ws/chat") { message, state in
                state.log.append(message.json["text"].string)
                return [.json(["count": state.log.count])]
            }
            f.onMessage("/ws/raw") { message, _ in
                switch message.text {
                case "bye": return [.text("last"), .close]
                case "cut": return [.disconnect]
                case "none": return []
                default: return [.data(message.data)]
                }
            }
        }
    }

    // MARK: アプリの役

    private func open(_ path: String, protocols: [String] = []) -> URLSessionWebSocketTask {
        let task = session.webSocketTask(with: URL(string: "ws://127.0.0.1:\(proxy.listenPort)\(path)")!, protocols: protocols)
        task.maximumMessageSize = 16 << 20
        task.resume()
        return task
    }
    private func send(_ task: URLSessionWebSocketTask, _ message: URLSessionWebSocketTask.Message) {
        let done = expectation(description: "sent")
        task.send(message) { _ in done.fulfill() }
        wait(for: [done], timeout: 10)
    }
    /// nil = 閉じた・切れた
    private func receive(_ task: URLSessionWebSocketTask) -> URLSessionWebSocketTask.Message? {
        let result = LockedValue<URLSessionWebSocketTask.Message?>(nil), done = expectation(description: "received")
        task.receive { outcome in
            result.value = try? outcome.get()
            done.fulfill()
        }
        wait(for: [done], timeout: 10)
        return result.value
    }
    private func text(_ task: URLSessionWebSocketTask) -> String? {
        if case .string(let text)? = receive(task) { return text } else { return nil }
    }

    // MARK: -

    func testTheFakeGreetsAnswersKeepsStateAndTheScenarioCanSend() {
        let core = start(), chat = chat()
        let app = open("/ws/chat?name=taro")
        XCTAssertEqual(text(app), #"{"hello":"taro"}"#)
        XCTAssertEqual(text(app), "2")
        send(app, .string(#"{"text":"a"}"#))
        XCTAssertEqual(text(app), #"{"count":1}"#)
        send(app, .string(#"{"text":"b"}"#))
        XCTAssertEqual(text(app), #"{"count":2}"#)
        XCTAssertEqual(chat.state.log, ["a", "b"])
        chat.send(.text("news"), to: "/ws/chat")
        XCTAssertEqual(text(app), "news")
        chat.send(.json(["to": "all"]))
        XCTAssertEqual(text(app), #"{"to":"all"}"#)
        // アプリの再接続でも状態は続く
        app.cancel(with: .normalClosure, reason: nil)
        XCTAssertNotNil(text(open("/ws/chat")))
        XCTAssertEqual(chat.state.connections, 2)
        XCTAssertEqual(settledFailures(core), [])
        let logs = events.value.compactMap(\.message)
        XCTAssertTrue(logs.contains { $0.contains("[FAKE] Chat WebSocket /ws/chat?name=… → connected, sent 2 message(s)") }, "\(logs)")
        XCTAssertTrue(logs.contains { $0.contains("→ received a message, sent 1 message(s)") }, "\(logs)")
        XCTAssertFalse(logs.contains { $0.contains("taro") }, "クエリの値は出さない")
    }

    func testMessagesOfEverySizeAndKindArriveWhole() {
        let core = start()
        _ = chat()
        let app = open("/ws/raw")
        for size in [0, 125, 126, 65_535, 65_536, 3_000_000] {
            let data = Data((0..<size).map { UInt8(truncatingIfNeeded: $0 &* 7) })
            send(app, .data(data))
            guard case .data(let answer)? = receive(app) else { return XCTFail("\(size)") }
            XCTAssertEqual(answer, data, "\(size)")
        }
        let pong = expectation(description: "pong")
        app.sendPing { error in XCTAssertNil(error); pong.fulfill() }
        wait(for: [pong], timeout: 10)
        XCTAssertEqual(settledFailures(core), [])
    }

    func testTheFakeClosesOrCutsTheConnection() {
        let core = start(), chat = chat()
        let closed = open("/ws/raw")
        send(closed, .string("bye"))
        XCTAssertEqual(text(closed), "last")
        XCTAssertNil(receive(closed))
        XCTAssertEqual(closed.closeCode, .normalClosure)
        let cut = open("/ws/raw")
        send(cut, .string("cut"))
        XCTAssertNil(receive(cut))
        XCTAssertNotEqual(cut.closeCode, .normalClosure)
        // FIN で終わると、普通に閉じたと読むアプリがある
        let reset = raw("/ws/raw", frame(0x81, Array("cut".utf8)))
        defer { close(reset) }
        var byte: UInt8 = 0, ending = (count: 1, error: Int32(0))
        while ending.count > 0 {
            let count = Darwin.read(reset, &byte, 1)
            ending = (count, errno)
        }
        XCTAssertEqual(ending.count, -1)
        XCTAssertEqual(ending.error, ECONNRESET)
        let pushed = open("/ws/raw")
        chat.send(.disconnect)
        XCTAssertNil(receive(pushed))
        let last = open("/ws/raw")
        chat.send(.close)
        XCTAssertNil(receive(last))
        XCTAssertEqual(last.closeCode, .normalClosure)
        XCTAssertEqual(settledFailures(core), [])
        XCTAssertTrue(waitFor { proxy.connectionCount == 0 }, "接続を残さない")
    }

    func testTheOfferedSubprotocolIsAccepted() {
        start()
        _ = chat()
        let app = open("/ws/chat", protocols: ["v2.chat", "v1.chat"])
        XCTAssertNotNil(text(app))
        XCTAssertEqual((app.response as? HTTPURLResponse)?.value(forHTTPHeaderField: "Sec-WebSocket-Protocol"), "v2.chat")
    }

    func testSendingWaitsForTheAppToConnectAndFailsWhenItNeverDoes() {
        let core = start(), chat = chat()
        let started = Date()
        let app = LockedValue<URLSessionWebSocketTask?>(nil), me = UncheckedTransfer(self)
        DispatchQueue.global().asyncAfter(deadline: .now() + 0.5) { app.value = me.value.open("/ws/raw") }
        chat.send(.text("late"))
        XCTAssertGreaterThan(Date().timeIntervalSince(started), 0.4)
        XCTAssertEqual(text(app.value!), "late")
        XCTAssertEqual(settledFailures(core), [])
        chat.send(.text("x"), to: "/ws/chat", waitSeconds: 0.2)
        XCTAssertTrue(failures(core).first?.contains("no open WebSocket to /ws/chat (waited 0.2s)") == true, "\(failures(core))")
    }

    func testAMessageWithoutAHandlerAndAMistakeInABlockFailTheScenario() {
        var core = start()
        _ = fake("/ws", state: 0) { f in f.onConnect("/ws") { _, _ in [] } }
        var app = open("/ws")
        send(app, .string("x"))
        XCTAssertNil(receive(app))
        XCTAssertTrue(settledFailures(core).first?.contains("there is no onMessage(\"/ws\")") == true, "\(failures(core))")
        core.stubs.close()

        core = start()
        _ = chat()
        app = open("/ws/chat")
        _ = (text(app), text(app))
        send(app, .string(#"{"other":1}"#))
        XCTAssertNil(receive(app))
        XCTAssertEqual(app.closeCode, .internalServerError)
        XCTAssertTrue(settledFailures(core).first?.contains("text") == true, "\(failures(core))")
        core.stubs.close()

        core = start()
        _ = chat()
        XCTAssertNil(receive(open("/ws/unknown")))
        XCTAssertTrue(settledFailures(core).first?.contains("no onConnect or onMessage") == true, "\(failures(core))")
    }

    func testDeclarationMistakesFailAtTheLineEvenInDryRun() {
        for (define, expected) in [
            ({ $0.onMessage("/other") { _, _ in [] } }, "outside the paths"),
            ({ $0.onMessage("GET /ws") { _, _ in [] } }, "without the method"),
            ({ $0.onMessage("/ws") { _, _ in [] }; $0.onMessage("/ws") { _, _ in [] } }, "written twice"),
            ({ $0.onConnect("/ws") { _, _ in [] }; $0.onConnect("/ws") { _, _ in [] } }, "written twice"),
        ] as [((FakeRoutes<Int>) -> Void, String)] {
            let core = start(dryRun: true)
            _ = fake("/ws", state: 0, define)
            XCTAssertTrue(failures(core).first?.contains(expected) == true, "\(expected): \(failures(core))")
        }
        for (path, expected) in [("/elsewhere", "is not a WebSocket of the fake"), (nil, "has no WebSocket")] as [(String?, String)] {
            let core = start(dryRun: true)
            let made = path == nil ? fake("/a", state: 0) { $0.on("GET /a") { _, _ in .status(200) } } : fake("/ws", state: 0) { $0.onMessage("/ws") { _, _ in [] } }
            made.send(.text("x"), to: path)
            XCTAssertTrue(failures(core).first?.contains(expected) == true, "\(failures(core))")
        }
        let core = start(dryRun: true)
        chat().send(.text("x"))
        XCTAssertEqual(failures(core), [], "dry-run はつながない")
        let off = start(fakes: false)
        chat().send(.text("x"))
        XCTAssertTrue(failures(off).first?.contains("turned off") == true, "\(failures(off))")
    }

    func testAStubCanRefuseOrDelayTheConnection() {
        let core = start()
        _ = chat()
        stub("GET /ws/raw", status: 503, times: 1)
        let refused = open("/ws/raw")
        XCTAssertNil(receive(refused))
        XCTAssertEqual((refused.response as? HTTPURLResponse)?.statusCode, 503)
        stub("GET /ws/chat", delaySeconds: 0.4)
        let started = Date()
        XCTAssertNotNil(text(open("/ws/chat")))
        XCTAssertGreaterThan(Date().timeIntervalSince(started), 0.4)
        XCTAssertEqual(settledFailures(core), [])
        stub("GET /ws/raw") { $0.forward() }
        XCTAssertNil(receive(open("/ws/raw")))
        XCTAssertTrue(settledFailures(core).first?.contains("cannot change a WebSocket") == true, "\(failures(core))")
    }

    /// 握手から生のバイトで話す。最初のフレームを握手と同じ書き込みに載せる
    private func raw(_ path: String, _ bytes: [UInt8], receiveBuffer: Int32? = nil) -> Int32 {
        let fd = socket(AF_INET, SOCK_STREAM, 0)
        if var size = receiveBuffer { setsockopt(fd, SOL_SOCKET, SO_RCVBUF, &size, 4) }
        var limit = timeval(tv_sec: 10, tv_usec: 0)
        setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &limit, socklen_t(MemoryLayout<timeval>.size))
        var address = sockaddr_in()
        address.sin_family = sa_family_t(AF_INET)
        address.sin_addr.s_addr = inet_addr("127.0.0.1")
        address.sin_port = proxy.listenPort.bigEndian
        _ = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) }
        }
        let head = "GET \(path) HTTP/1.1\r\nHost: 127.0.0.1\r\nUpgrade: websocket\r\nConnection: Upgrade\r\n"
            + "Sec-WebSocket-Key: dGhlIHNhbXBsZSBub25jZQ==\r\nSec-WebSocket-Version: 13\r\n\r\n"
        _ = RunLockLineChannel.writeAll(fd, Data(head.utf8) + bytes)
        return fd
    }
    private func readAll(_ fd: Int32) -> [UInt8] {
        var bytes: [UInt8] = [], buffer = [UInt8](repeating: 0, count: 4096)
        while true {
            let count = read(fd, &buffer, buffer.count)
            guard count > 0 else { return bytes }
            bytes += buffer[0..<count]
        }
    }

    func testTheClosingCodeOfTheAppIsReturnedAndABrokenFrameFailsTheScenario() {
        let core = start()
        _ = chat()
        let closed = raw("/ws/raw", frame(0x81, Array("hi".utf8)) + frame(0x88, [0x0F, 0xA1]))
        let reply = readAll(closed)
        close(closed)
        // 握手の値は RFC 6455 の例
        XCTAssertTrue(String(decoding: reply, as: UTF8.self).contains("Sec-WebSocket-Accept: s3pPLMBiTxaQ9kYGzzhZRbK+xOo=\r\n"))
        XCTAssertEqual(Array(reply.suffix(8)), [0x82, 2, 104, 105, 0x88, 2, 0x0F, 0xA1], "4001 を返す")
        XCTAssertEqual(settledFailures(core), [])
        let broken = raw("/ws/raw", frame(0x81, [0xFF]))
        XCTAssertEqual(Array(readAll(broken).suffix(4)), [0x88, 2, 0x03, 0xEF], "1007")
        close(broken)
        XCTAssertTrue(settledFailures(core).first?.contains("not UTF-8") == true, "\(failures(core))")
    }

    func testEveryConnectionGetsTheMessageAndAnAppThatDoesNotReadDoesNotHoldTheOthers() {
        let core = start(), chat = chat()
        let apps = [open("/ws/raw"), open("/ws/raw")]
        for app in apps { send(app, .string("x")); XCTAssertNotNil(receive(app)) }
        chat.send(.text("all"))
        XCTAssertEqual(apps.map { text($0) }, ["all", "all"])
        for app in apps { app.cancel(with: .normalClosure, reason: nil) }
        XCTAssertTrue(waitFor { proxy.connectionCount == 0 })

        let stuck = raw("/ws/raw", [], receiveBuffer: 4096)
        defer { close(stuck) }
        let answered = LockedValue<Double?>(nil), me = UncheckedTransfer(self), started = Date()
        DispatchQueue.global().asyncAfter(deadline: .now() + 1) {
            let url = URL(string: "http://127.0.0.1:\(me.value.proxy.listenPort)/api/rooms")!
            if (try? Data(contentsOf: url)) != nil { answered.value = Date().timeIntervalSince(started) }
        }
        chat.send(.data(Data(count: 8_000_000)))
        XCTAssertLessThan(answered.value ?? 99, 3, "送信を待つ間も、他のリクエストに応える")
        XCTAssertTrue(failures(core).first?.contains("could not be sent") == true, "\(failures(core))")

        let other = start()
        let mixed = self.chat()
        let reading = open("/ws/raw")
        send(reading, .string("x"))
        XCTAssertNotNil(receive(reading))
        let silent = raw("/ws/raw", frame(0x81, Array("x".utf8)), receiveBuffer: 4096)
        defer { close(silent) }
        // 返事が届けば、送り先として登録済み
        var reply: [UInt8] = [], byte: UInt8 = 0
        while reply.suffix(3) != [0x82, 1, 0x78], Darwin.read(silent, &byte, 1) == 1 { reply.append(byte) }
        XCTAssertTrue(reply.suffix(3) == [0x82, 1, 0x78])
        let read = expectation(description: "read")
        reading.receive { _ in read.fulfill() }
        mixed.send(.data(Data(count: 8_000_000)))
        wait(for: [read], timeout: 10)
        XCTAssertEqual(settledFailures(other), [])
        XCTAssertTrue(events.value.compactMap(\.message).contains { $0.contains("could not be sent to 1 of 2 connections") })
    }

    func testAMessageAfterTheEndAndSendingInsideABlockFailTheScenario() {
        var core = start()
        _ = fake("/ws", state: 0) { f in f.onConnect("/ws") { _, _ in [.close, .text("bye")] } }
        XCTAssertNil(receive(open("/ws")))
        XCTAssertTrue(settledFailures(core).first?.contains("put it last") == true, "\(failures(core))")
        core.stubs.close()
        core = start()
        var chat: Fake<Int>?
        let box = LockedValue<UncheckedTransfer<Fake<Int>>?>(nil)
        chat = fake("/ws", state: 0) { f in f.onMessage("/ws") { _, _ in box.value?.value.send(.text("x")); return [] } }
        box.value = UncheckedTransfer(chat!)
        let app = open("/ws")
        send(app, .string("x"))
        XCTAssertNil(receive(app))
        XCTAssertTrue(settledFailures(core).first?.contains("inside the block") == true, "\(failures(core))")
    }

    func testTheEndOfTheScenarioCutsTheConnection() {
        let core = start()
        _ = chat()
        let app = open("/ws/chat")
        _ = (text(app), text(app))
        core.stubs.close()
        XCTAssertNil(receive(app))
        XCTAssertTrue(waitFor { proxy.connectionCount == 0 })
    }

    // MARK: フレームの読み取り

    private func frame(_ first: UInt8, _ payload: [UInt8]) -> [UInt8] {
        let mask: [UInt8] = [1, 2, 3, 4]
        return [first, 0x80 | UInt8(payload.count)] + mask + payload.enumerated().map { $1 ^ mask[$0 & 3] }
    }

    private func items(_ bytes: [UInt8], first: Int = 0, byteByByte: Bool = false) -> [StubSocketReader.Item] {
        var pair: [Int32] = [0, 0]
        socketpair(AF_UNIX, SOCK_STREAM, 0, &pair)
        defer { close(pair[0]) }
        for piece in byteByByte ? bytes[first...].map({ [$0] }) : [Array(bytes[first...])] { _ = RunLockLineChannel.writeAll(pair[1], Data(piece)) }
        close(pair[1])
        var reader = StubSocketReader(pair[0], first: Array(bytes[..<first])), items: [StubSocketReader.Item] = []
        while true {
            items.append(reader.next())
            switch items.last! {
            case .end, .violation, .close: return items
            default: continue
            }
        }
    }

    func testAMessageInPiecesIsPutTogetherWhereverTheBytesAreSplit() {
        // 日本語の文字の途中で分け、間に ping を挟む
        let text = Array("あい".utf8)
        let bytes = frame(0x01, Array(text[..<2])) + frame(0x89, [9]) + frame(0x00, Array(text[2..<4])) + frame(0x80, Array(text[4...])) + frame(0x88, [3, 232])
        let expected: [StubSocketReader.Item] = [.ping(Data([9])), .message(.text("あい")), .close(code: 1000)]
        for first in 0...bytes.count { XCTAssertEqual(items(bytes, first: first), expected, "\(first)") }
        XCTAssertEqual(items(bytes, byteByByte: true), expected)
        XCTAssertEqual(items(Array(bytes.dropLast())).last, .end)
    }

    func testFramesThatBreakTheProtocolAreRefused() {
        func code(_ bytes: [UInt8]) -> UInt16? { if case .violation(let code, _)? = items(bytes).last { return code } else { return nil } }
        XCTAssertEqual(code([0x81, 1, 65]), 1002, "マスクが無い")
        XCTAssertEqual(code(frame(0xC1, [65])), 1002, "使うと言っていない圧縮")
        XCTAssertEqual(code(frame(0x83, [65])), 1002, "知らない種類")
        XCTAssertEqual(code(frame(0x80, [65])), 1002, "始まっていない続き")
        XCTAssertEqual(code(frame(0x01, [65]) + frame(0x81, [65])), 1002, "終わる前の次のメッセージ")
        XCTAssertEqual(code(frame(0x09, [65])), 1002, "分割された ping")
        XCTAssertEqual(code(frame(0x88, [3])), 1002, "閉じる番号が半分")
        XCTAssertEqual(code(frame(0x88, [0x03, 0xED])), 1002, "通信に載せない番号(1005)")
        XCTAssertEqual(items(frame(0x88, [])), [.close(code: nil)])
        XCTAssertEqual(code(frame(0x81, [0xFF])), 1007, "UTF-8 ではない")
        XCTAssertEqual(code([0x82, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF]), 1009, "桁あふれする長さ")
        XCTAssertEqual(code([0x82, 0xFF, 0, 0, 0, 0, 0, 0x80, 0, 1]), 1009, "上限を1バイト超える")
    }

    private func waitFor(_ condition: () -> Bool) -> Bool {
        let deadline = Date(timeIntervalSinceNow: 10)
        while !condition() { if Date() > deadline { return false }; usleep(20_000) }
        return true
    }
}

private final class NoDriver: AppDriver, @unchecked Sendable {  // 状態を持たない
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
    func terminate(bundleID: String) async throws {}
}
