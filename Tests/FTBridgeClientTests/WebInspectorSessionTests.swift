// 張ったままの検査の接続(`WebInspectorSession`)を、socketpair の向こうに立てた偽の webinspectord で確かめる。
// 形(セレクタ名・キー・Target 包み)は iOS 27.3 のシミュレータで採ったもの。

import XCTest
import Darwin
import FTCore
@testable import FTBridgeClient

/// @unchecked の根拠: 書き込みは `lock` の下・読みは自分のスレッドだけ
final class FakeInspector: @unchecked Sendable {
    let clientSocket: Int32
    private let socket: Int32
    private let lock = NSLock()
    private var received: [(selector: String, argument: [String: Any])] = []
    /// 受けた式 → 返す文字列。nil = 答えない
    private let answer: @Sendable (_ target: String, _ expression: String) -> String?

    init(answer: @escaping @Sendable (String, String) -> String?) {
        var pair: [Int32] = [0, 0]
        precondition(socketpair(AF_UNIX, SOCK_STREAM, 0, &pair) == 0)
        clientSocket = pair[0]
        socket = pair[1]
        self.answer = answer
        Thread { [self] in serve() }.start()
    }

    func push(_ selector: String, _ argument: [String: Any]) {
        guard let body = try? SafariWebInspector.encodePlistMessage(selector: selector, argument: argument) else { return }
        let frame = SafariWebInspector.encodeFrame(body)
        lock.lock()
        defer { lock.unlock() }
        _ = frame.withUnsafeBytes { write(socket, $0.baseAddress, $0.count) }
    }

    func pushPages(_ pages: [Int], app: String) {
        push("_rpc_applicationSentListing:", ["WIRApplicationIdentifierKey": app, "WIRListingKey": Dictionary(
            uniqueKeysWithValues: pages.map { ("\($0)", ["WIRTypeKey": "WIRTypeWebPage", "WIRPageIdentifierKey": $0] as [String: Any]) })])
    }

    func pushTarget(_ object: [String: Any], to sender: String) {
        push("_rpc_applicationSentData:", ["WIRDestinationKey": sender,
                                           "WIRMessageDataKey": try! JSONSerialization.data(withJSONObject: object)])
    }

    func sender() -> String? {
        lock.lock()
        defer { lock.unlock() }
        return received.last { $0.selector == "_rpc_forwardSocketSetup:" }?.argument["WIRSenderKey"] as? String
    }

    func count(of selector: String) -> Int {
        lock.lock()
        defer { lock.unlock() }
        return received.filter { $0.selector == selector }.count
    }

    func hangUp() { shutdown(socket, SHUT_RDWR) }

    private func serve() {
        var buffer = Data(), chunk = [UInt8](repeating: 0, count: 65536)
        while true {
            let count = read(socket, &chunk, chunk.count)
            guard count > 0 else { break }
            buffer.append(contentsOf: chunk[0..<count])
            while let (body, rest) = SafariWebInspector.extractFrame(from: buffer) {
                buffer = rest
                guard let message = try? SafariWebInspector.decodePlistMessage(body) else { continue }
                lock.lock()
                received.append(message)
                lock.unlock()
                handle(message.selector, message.argument)
            }
        }
        close(socket)
    }

    private func handle(_ selector: String, _ argument: [String: Any]) {
        switch selector {
        case "_rpc_getConnectedApplications:":
            push("_rpc_reportConnectedApplicationList:", ["WIRApplicationDictionaryKey": ["PID:7": ["WIRApplicationNameKey": "App"]]])
        case "_rpc_forwardGetListing:":
            pushPages([1], app: "PID:7")
        case "_rpc_forwardSocketSetup:":
            pushTarget(["method": "Target.targetCreated", "params": ["targetInfo": ["targetId": "page-\(argument["WIRPageIdentifierKey"] as! Int)", "type": "page"]]],
                       to: argument["WIRSenderKey"] as! String)
        case "_rpc_forwardSocketData:":
            guard let data = argument["WIRSocketDataKey"] as? Data,
                  let envelope = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let params = envelope["params"] as? [String: Any], let text = params["message"] as? String,
                  let target = params["targetId"] as? String,
                  let inner = try? JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any],
                  let expression = (inner["params"] as? [String: Any])?["expression"] as? String else { return }
            let sender = argument["WIRSenderKey"] as! String
            // 封筒の受領が先に来る(中身の答えと取り違えない)
            pushTarget(["id": inner["id"]!, "result": [String: Any]()], to: sender)
            guard let value = answer(target, expression) else { return }
            let reply = try! JSONSerialization.data(withJSONObject: ["id": inner["id"]!, "result": ["result": ["type": "string", "value": value]]])
            pushTarget(["method": "Target.dispatchMessageFromTarget",
                        "params": ["targetId": target, "message": String(decoding: reply, as: UTF8.self)]], to: sender)
        default: break
        }
    }
}

final class WebInspectorSessionTests: XCTestCase {

    private func soon(_ seconds: Double = 3) -> Date { Date().addingTimeInterval(seconds) }

    private static let page = #"{"readyState":"complete","viewport":{"offsetLeft":0,"offsetTop":0,"scale":1,"width":400,"height":700,"pageLeft":0,"pageTop":0},"nodes":[{"role":"text","label":"A","x":0,"y":0,"width":10,"height":10}]}"#

    /// 見えているページだけを読む。ずっと答えないページは裏で止まったものと読む(読む時間は別に残る)
    func testReadsTheShownPageEvenWhenAnotherPageStaysSilent() throws {
        let fake = FakeInspector { target, expression in
            guard expression == AppWebViewInspector.showsPageExpression else { return target == "page-3" ? Self.page : nil }
            return ["page-2": "hidden", "page-3": "shown"][target]
        }
        let (session, _) = try connected(fake)
        defer { session.end() }
        fake.pushPages([1, 2, 3], app: "PID:7")
        XCTAssertTrue(session.wait(until: soon()) { session.pages(where: { _ in true }).count == 3 })
        let reading = try AppWebViewInspector.readShownPage(over: session, of: { $0 == "PID:7" }).get()
        XCTAssertEqual(reading.page.id, 3)
        XCTAssertEqual(reading.payload.nodes?.first?.label, "A")
    }

    /// 少し遅れて「見えている」と答えるページがあるのに、先に答えた方を今の画面と決めない
    func testDoesNotSettleOnOnePageWhileAnotherHasNotAnswered() throws {
        let asked = LockedValue(0)
        let fake = FakeInspector { target, expression in
            guard expression == AppWebViewInspector.showsPageExpression else { return Self.page }
            guard target == "page-2" else { return "shown" }
            return asked.withLock { $0 += 1; return $0 > 1 ? "shown" : nil }
        }
        let (session, _) = try connected(fake)
        defer { session.end() }
        fake.pushPages([1, 2], app: "PID:7")
        XCTAssertTrue(session.wait(until: soon()) { session.pages(where: { _ in true }).count == 2 })
        guard case .failure(.severalPages) = AppWebViewInspector.readShownPage(over: session, of: { $0 == "PID:7" }) else {
            return XCTFail("裏のページを今の画面と決めた")
        }
    }

    func testDefaultLimitsArePinned() {
        XCTAssertEqual(AppWebViewInspector.firstAnswerSeconds, 2)
        XCTAssertEqual(AppWebViewInspector.pageListSeconds, 1)
        XCTAssertEqual(AppWebViewInspector.evaluationSeconds, 1.5)
        XCTAssertEqual(AppWebViewInspector.visibilityAnswerSeconds, 0.3)
        XCTAssertEqual(WebViewDOM.pageOriginTolerance, 2)
    }

    func testSaysWhyThePageWasNotRead() throws {
        let fake = FakeInspector { _, _ in "shown" }
        let (session, _) = try connected(fake)
        defer { session.end() }
        func reason() -> AppWebViewInspector.Unread? {
            guard case .failure(let why) = AppWebViewInspector.readShownPage(over: session, of: { $0 == "PID:7" }) else { return nil }
            return why
        }
        XCTAssertEqual(reason(), .notReadable, "ページの中身でない答え")
        fake.pushPages([1, 2], app: "PID:7")
        XCTAssertTrue(session.wait(until: soon()) { session.pages(where: { _ in true }).count == 2 })
        XCTAssertEqual(reason(), .severalPages)
        fake.pushPages([], app: "PID:7")
        XCTAssertTrue(session.wait(until: soon()) { session.pages(where: { _ in true }).isEmpty })
        XCTAssertEqual(reason(), .notInspectable)
        fake.hangUp()
        XCTAssertTrue(session.wait(until: soon()) { session.isEnded } || session.isEnded)
        XCTAssertEqual(reason(), .noInspector)
    }

    private func connected(_ fake: FakeInspector) throws -> (WebInspectorSession, WebInspectorSession.Page) {
        let session = WebInspectorSession(connectedSocket: fake.clientSocket)
        XCTAssertTrue(session.wait(until: soon()) { !session.pages(where: { $0 == "PID:7" }).isEmpty })
        return (session, try XCTUnwrap(session.pages(where: { $0 == "PID:7" }).first))
    }

    func testReadsTwiceOverOneConnectionWithOneSetup() throws {
        let fake = FakeInspector { target, expression in "\(target):\(expression)" }
        let (session, page) = try connected(fake)
        defer { session.end() }
        XCTAssertEqual(page, .init(app: "PID:7", id: 1))
        XCTAssertEqual(session.evaluate("a", on: page, by: soon()), "page-1:a")
        XCTAssertEqual(session.evaluate("b", on: page, by: soon()), "page-1:b")
        XCTAssertEqual(fake.count(of: "_rpc_forwardSocketSetup:"), 1, "読むたびに繋ぎ直している")
        XCTAssertTrue(session.pages(where: { $0 == "PID:8" }).isEmpty)
    }

    /// 別オリジンへ移ると相手が作り直される。確定の前は仮の相手へ送らない
    func testFollowsThePageToItsNewTarget() throws {
        let fake = FakeInspector { target, _ in target }
        let (session, page) = try connected(fake)
        defer { session.end() }
        XCTAssertEqual(session.evaluate("a", on: page, by: soon()), "page-1")
        let sender = try XCTUnwrap(fake.sender())
        fake.pushTarget(["method": "Target.targetCreated",
                         "params": ["targetInfo": ["targetId": "page-2", "type": "page", "isProvisional": true]]], to: sender)
        // 1回目の答えは仮の相手の知らせより後に届く = 2回目は知らせを受けた後の宛先
        for _ in 0..<2 { XCTAssertEqual(session.evaluate("a", on: page, by: soon()), "page-1") }
        fake.pushTarget(["method": "Target.didCommitProvisionalTarget",
                         "params": ["oldTargetId": "page-1", "newTargetId": "page-2"]], to: sender)
        fake.pushTarget(["method": "Target.targetDestroyed", "params": ["targetId": "page-1"]], to: sender)
        XCTAssertTrue(session.wait(until: soon()) { session.evaluate("a", on: page, by: self.soon()) == "page-2" })
    }

    func testForgetsPagesThatWentAway() throws {
        let fake = FakeInspector { _, _ in "x" }
        let (session, _) = try connected(fake)
        defer { session.end() }
        fake.pushPages([4], app: "PID:7")
        XCTAssertTrue(session.wait(until: soon()) { session.pages(where: { _ in true }) == [.init(app: "PID:7", id: 4)] })
        fake.push("_rpc_applicationDisconnected:", ["WIRApplicationIdentifierKey": "PID:7"])
        XCTAssertTrue(session.wait(until: soon()) { session.pages(where: { _ in true }).isEmpty })
    }

    /// 答えない相手を期限より長く待たない・切れたら期限を待たずに返る
    func testStopsWaitingAtTheDeadlineAndWhenTheConnectionEnds() throws {
        let fake = FakeInspector { _, _ in nil }
        let (session, page) = try connected(fake)
        var start = Date()
        XCTAssertNil(session.evaluate("a", on: page, by: soon(0.3)))
        XCTAssertLessThan(Date().timeIntervalSince(start), 2)
        start = Date()
        DispatchQueue.global().asyncAfter(deadline: .now() + 0.2) { fake.hangUp() }
        XCTAssertNil(session.evaluate("a", on: page, by: soon(20)))
        XCTAssertLessThan(Date().timeIntervalSince(start), 10)
        XCTAssertTrue(session.isEnded)
        XCTAssertFalse(session.isAnswering)
    }

    func testListsOnlyWebPages() {
        XCTAssertEqual(WebInspectorSession.webPages(in: [
            "1": ["WIRTypeKey": "WIRTypeWebPage", "WIRPageIdentifierKey": 1],
            "2": ["WIRTypeKey": "WIRTypeJavaScript", "WIRPageIdentifierKey": 2],
            "3": ["WIRTypeKey": "WIRTypeWebPage"],
        ]), [1, 3])
    }

    func testBundleIDComesFromTheProcessNotFromTheReportedName() {
        XCTAssertNil(AppWebViewInspector.bundleID(ofApplication: "com.example.app"))
        XCTAssertNil(AppWebViewInspector.bundleID(ofApplication: "PID:1"), "アプリでないプロセス")
    }
}
