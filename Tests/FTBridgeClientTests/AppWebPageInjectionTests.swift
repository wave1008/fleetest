// 自作アプリの WebView の中を、ページから読んだ要素で置き換える(`BridgeClient.injectAppWebPageIfApplicable`)。
// 読み手は差し替え、入力の前後でページに聞く先は socketpair の偽の webinspectord(`FakeInspector`)

import XCTest
@testable import FTBridgeClient
import FTCore

final class AppWebPageInjectionTests: XCTestCase {

    private static let payload = #"""
        {"readyState":"complete","viewport":{"offsetLeft":0,"offsetTop":0,"scale":1,"width":400,"height":700,"pageLeft":0,"pageTop":0},
         "nodes":[{"role":"textField","identifier":"name","label":"名前","x":20,"y":10,"width":300,"height":40},
                  {"role":"textField","identifier":"date","label":"日付","x":20,"y":60,"width":300,"height":40}]}
        """#

    /// ランナー自身の注記。ページの事情として出してはいけない
    private static let runnerNote = "snapshot taken before the screen settled (budget)"

    private func element(_ ref: Int, _ type: String, _ y: Double, _ height: Double, depth: Int, focused: Bool? = nil) -> ElementInfo {
        var one = ElementInfo(ref: ref, type: type, identifier: nil, label: nil, value: nil, placeholder: nil, enabled: true,
                              frame: FTRect(x: type == "webView" ? 0 : 20, y: y, width: type == "webView" ? 400 : 300, height: height), depth: depth)
        one.focused = focused
        return one
    }

    private struct Setup {
        let stub: RecordingStubServer
        let client: BridgeClient
        let session: WebInspectorSession
        let snapshot: SnapshotResponse
        func tearDown() { stub.stop(); session.end() }
    }

    /// 木 = WebView(100〜800)の中に、焦点の立った a11y の欄が1つ(ページの「名前」と同じ所)。「日付」に当たる欄は無い
    private func arrange(webViews: Int = 1, bundleID: String = "com.example.app", enabled: Bool = true,
                       fixedBehind: Bool = false, outcome: AppWebViewInspector.Unread? = nil,
                       answer: @escaping @Sendable (String) -> String? = { _ in nil }) async throws -> Setup {
        let fake = FakeInspector { _, expression in answer(expression) }
        let session = WebInspectorSession(connectedSocket: fake.clientSocket)
        XCTAssertTrue(session.wait(until: Date().addingTimeInterval(3)) { !session.pages(where: { _ in true }).isEmpty })
        let elements = [element(1, "webView", 100, 700, depth: 1), element(2, "textField", 110, 40, depth: 2, focused: true)]
            + (1..<webViews).map { element(2 + $0, "webView", 800, 50, depth: 1) }
        let raw = SnapshotResponse(sessionBundleID: bundleID, screen: FTRect(x: 0, y: 0, width: 400, height: 900),
                                   elements: elements, truncatedCount: 0, note: Self.runnerNote)
        let stub = try RecordingStubServer(body: String(decoding: try JSONEncoder().encode(raw), as: UTF8.self))
        let client = BridgeClient(port: stub.port, timeoutSeconds: 5, token: "", simulatorUDID: "SIM")
        let reading = AppWebViewInspector.Reading(payload: try WebViewDOM.decode(fixedBehind
                                                    ? Self.payload.replacingOccurrences(of: #""scale":1"#, with: #""scale":1,"fixedBehind":true"#) : Self.payload),
                                                  page: .init(app: "PID:7", id: 1), session: session)
        client.mutable.withLock { $0.readAppWebPage = { _, _ in outcome.map { .failure($0) } ?? .success(reading) } }
        if enabled { client.readAppWebViewsFromPage() }
        let snapshot = try await client.snapshot()
        return Setup(stub: stub, client: client, session: session, snapshot: snapshot)
    }

    func testThePageReplacesWhatAccessibilityListed() async throws {
        let setup = try await arrange()
        defer { setup.tearDown() }
        XCTAssertEqual(setup.snapshot.webViewPath, WebViewPath.domInterop)
        let name = try XCTUnwrap(setup.snapshot.elements.first { $0.identifier == "name" })
        XCTAssertEqual(name.frame.y, 110)
        XCTAssertEqual(name.focused, true, "a11y の欄の焦点を写していない")
        XCTAssertNotEqual(setup.snapshot.elements.first { $0.identifier == "date" }?.focused, true)
        XCTAssertFalse(setup.snapshot.elements.contains { $0.ref == 2 }, "a11y の欄が残っている")
    }

    func testSaysWhenFixedElementsMayBeListedWhereTheyWere() async throws {
        let setup = try await arrange(fixedBehind: true), plain = try await arrange()
        defer { setup.tearDown(); plain.tearDown() }
        XCTAssertEqual(setup.snapshot.note, WebViewDOM.fixedBehindNote)
        XCTAssertNil(plain.snapshot.note)
    }

    /// どのシミュレータか分からなかった1回を控えない(控えると、以後ずっとページを読まない)
    func testAsksAgainWhichSimulatorItIsAfterAFailure() async throws {
        let stub = try RecordingStubServer(body: "broken")
        defer { stub.stop() }
        let client = BridgeClient(port: stub.port, timeoutSeconds: 5, token: "")
        _ = await client.browserDOMTarget()
        _ = await client.browserDOMTarget()
        XCTAssertEqual(stub.paths.filter { $0 == "GET /status" }.count, 2)
    }

    func testAccessibilityStaysWithTheReasonWhenThePageIsNotUsable() async throws {
        for (setup, why) in [(try await arrange(outcome: .notInspectable), AppWebViewInspector.Unread.notInspectable),
                             (try await arrange(webViews: 2), .severalPages)] {
            defer { setup.tearDown() }
            XCTAssertEqual(setup.snapshot.webViewPath, WebViewPath.accessibility)
            XCTAssertEqual(setup.snapshot.note, why.rawValue)
            XCTAssertTrue(setup.snapshot.elements.contains { $0.ref == 2 })
            XCTAssertTrue(setup.client.mutable.withLock { $0.domBridgeRefs.isEmpty && $0.appWebPage == nil })
        }
    }

    /// 頼まれていないクライアント(シナリオの xcuitest モード)とブラウザでは、木も申告も変えない
    func testLeavesOtherTreesAlone() async throws {
        for setup in [try await arrange(enabled: false), try await arrange(bundleID: "com.android.chrome")] {
            defer { setup.tearDown() }
            XCTAssertNil(setup.snapshot.webViewPath)
            XCTAssertTrue(setup.snapshot.elements.contains { $0.ref == 2 })
        }
    }

    /// 次の画面へ前のページの対応表を持ち越さない
    func testForgetsThePageOnTheNextScreen() async throws {
        let setup = try await arrange()
        defer { setup.tearDown() }
        XCTAssertFalse(setup.client.mutable.withLock { $0.domBridgeRefs.isEmpty })
        let native = SnapshotResponse(sessionBundleID: "com.example.app", screen: FTRect(x: 0, y: 0, width: 400, height: 900),
                                      elements: [element(1, "textField", 0, 40, depth: 1)], truncatedCount: 0)
        setup.stub.setBody(String(decoding: try JSONEncoder().encode(native), as: UTF8.self))
        _ = try await setup.client.snapshot()
        XCTAssertTrue(setup.client.mutable.withLock { $0.domBridgeRefs.isEmpty && $0.appWebPage == nil })
    }

    private func ref(_ id: String, _ setup: Setup) throws -> Int {
        try XCTUnwrap(setup.snapshot.elements.first { $0.identifier == id }).ref
    }

    /// MCP と同じく `SessionRecoveryDriver` で包んで呼ぶ(包まれてもページの答えが理由として残る)
    private func assertRefused(_ setup: Setup, status expected: Int, sent: [String], _ body: (AppDriver) async throws -> Void) async {
        let before = setup.stub.paths.count
        do {
            try await body(SessionRecoveryDriver(base: setup.client, appIsRunning: { _ in nil }, openURLAttachWaitSeconds: nil))
            XCTFail("断らなかった")
        } catch DriverError.badResponse(let status, let body) {
            XCTAssertEqual(status, expected)
            XCTAssertFalse(DriverError.isClearInputFallback(DriverError.badResponse(status: status, body: body)),
                           "ref 無しの消去へ進む = 断った別の欄を消す")
            XCTAssertTrue(body.contains("web page"), body)
        } catch { XCTFail("\(error)") }
        XCTAssertEqual(Array(setup.stub.paths.dropFirst(before)), sent)
    }

    /// a11y に無い欄: 焦点が移ったとページが答えたときだけ打つ
    func testTypesOnlyAfterThePageSaysTheFocusMoved() async throws {
        let moved = try await arrange { $0 == WebViewDOM.focusMovedJavaScript ? "moved" : "marked" }
        defer { moved.tearDown() }
        moved.stub.setBody(#"{"ok":true}"#)
        try await moved.client.type(ref: try ref("date", moved), text: "x")
        XCTAssertEqual(moved.stub.paths.suffix(2), ["POST /tap", "POST /type"])

        let stayed = try await arrange { $0 == WebViewDOM.focusMovedJavaScript ? "stayed" : "marked" }
        defer { stayed.tearDown() }
        stayed.stub.setBody(#"{"ok":true}"#)
        let date = try ref("date", stayed)
        await assertRefused(stayed, status: 412, sent: ["POST /tap"]) { try await $0.type(ref: date, text: "x") }
    }

    /// 押す点の欄をページが確かめられなければ、何も送らない(答えない・要素が無い)
    func testSendsNothingWhenThePageCannotConfirmTheField() async throws {
        for answer in ["none", nil] as [String?] {
            let setup = try await arrange { _ in answer }
            defer { setup.tearDown() }
            setup.stub.setBody(#"{"ok":true}"#)
            let date = try ref("date", setup)
            await assertRefused(setup, status: 400, sent: []) { try await $0.clearInput(ref: date) }
        }
    }

    /// 解決した後に読み直して番号がずれた ref は、座標で撃つ前に断る
    func testRefusesAWebElementThatIsNoLongerTheResolvedOne() async throws {
        let setup = try await arrange()
        defer { setup.tearDown() }
        setup.stub.setBody(#"{"ok":true}"#)
        let name = try ref("name", setup), before = setup.stub.paths.count
        for act in [{ try await setup.client.tap(ref: name) }, { try await setup.client.press(ref: name, duration: 0.5) },
                    { try await setup.client.type(ref: name, text: "x") }] as [() async throws -> Void] {
            do {
                try await RefExpectationScope.$expected.withValue(RefExpectation(identifier: "date", type: "textField")) { try await act() }
                XCTFail("断らなかった")
            } catch { guard case DriverError.staleRef? = error as? DriverError else { return XCTFail("\(error)") } }
        }
        XCTAssertEqual(setup.stub.paths.count, before)
    }
}
