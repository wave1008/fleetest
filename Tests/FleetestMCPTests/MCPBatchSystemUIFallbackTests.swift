// ft_batch の手がシステムアラート(SpringBoard)のボタンも文字で引けること。
// DSL の xcuitest モードは fallbackDriver に SystemUIDriver を渡す(ScenarioRunnerMain)ので `tap '許可しない'` が通るが、
// ft_batch は渡しておらず同じ行が「見つからない」で止まった(Apple マップの起動直後の位置情報のアラート)。

import XCTest
@testable import FTCore
@testable import fleetest_mcp

final class MCPBatchSystemUIFallbackTests: XCTestCase {
    /// XCUITest のセッションだけ繋いだポートへ向ける(in-app のポートは SpringBoard を読めない・未接続は向けない)
    func testFallbackPortOnlyForXCUITestSessions() {
        XCTAssertEqual(MCPServer.systemUIFallbackPort(bridge: "xcuitest", connectedPort: 8100), 8100)
        XCTAssertNil(MCPServer.systemUIFallbackPort(bridge: "inapp", connectedPort: 8100))
        XCTAssertNil(MCPServer.systemUIFallbackPort(bridge: "android", connectedPort: 8100))
        XCTAssertNil(MCPServer.systemUIFallbackPort(bridge: nil, connectedPort: 8100))
        XCTAssertNil(MCPServer.systemUIFallbackPort(bridge: "xcuitest", connectedPort: nil))
    }

    /// ft_batch の StepExecutor が予備のドライバを受け取っている(外すとシステムアラートの手が黙って外れに戻る)ソース走査
    func testBatchExecutorReceivesTheSystemUIFallback() throws {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("Sources/fleetest-mcp/MCPServer+Batch.swift")
        let source = try String(contentsOf: url, encoding: .utf8)
        XCTAssertTrue(source.contains("StepExecutor(driver: batchDriver, fallbackDriver: systemUIFallbackDriver(args, isAndroid: isAndroid)"),
                      "ft_batch は DSL の xcuitest モードと同じく SpringBoard 参照のドライバを fallbackDriver に渡す")
    }
}

/// ft_batch の押した手の行に、押した要素と点(`tap-point-stack` の足跡)を添える測る口
final class MCPBatchPressedPointNoteTests: XCTestCase {
    func testNamesTargetPointAndTopmostElement() {
        let trace = [StepTraceEntry(stage: "tap-point-stack",
                                    facts: ["target": "button \"経路\"", "point": "201,640", "n": "3",
                                            "c1": "other #VKPointFeature (180,620 40x40)"])]
        XCTAssertEqual(MCPServer.pressedPointNote(trace),
                       " (pressed button \"経路\" at 201,640; topmost other element there: other #VKPointFeature (180,620 40x40))")
    }

    func testOmitsTopmostWhenNothingElseIsAtThePoint() {
        let trace = [StepTraceEntry(stage: "tap-point-stack", facts: ["target": "#ok", "point": "10,20", "n": "0"])]
        XCTAssertEqual(MCPServer.pressedPointNote(trace), " (pressed #ok at 10,20)")
    }

    /// 足跡が無い押し方では何も足さない(別の段の足跡を読まない)
    func testNothingWithoutTheTapPointTrace() {
        XCTAssertNil(MCPServer.pressedPointNote([]))
        XCTAssertNil(MCPServer.pressedPointNote([StepTraceEntry(stage: "container-outside", facts: ["target": "#a", "point": "1,2"])]))
    }
}

/// ft_batch の行に、断られて引き直した事実・止まるのを待った時間・アラートへの手段を出す
final class MCPBatchStepFactsTests: XCTestCase {
    private func batch(_ driver: FakeDriver, _ steps: String) async throws -> String {
        driver.foregroundBundleID = "com.example.app"
        let server = MCPServer(write: { _ in }, makeDriver: { _ in driver }, recordSnapshot: { _, _, _ in })
        do {
            return try await server.call(tool: "ft_batch", args: ["steps": steps]).compactMap { $0["text"] as? String }.joined(separator: "\n")
        } catch { return error.localizedDescription }
    }

    func testARefusedAndResentTapSaysSoOnItsOkLine() async throws {
        let driver = FakeDriver()
        var refused = false
        driver.onTapThrowing = {
            if !refused { refused = true; throw DriverError.staleRef(detail: "it moved after the last snapshot") }
            StepTraceSink.record(.touchSettleWait, ["ms": "1240"])
        }
        let text = try await batch(driver, "tap '#login_btn'")
        XCTAssertTrue(text.contains("ok ("), text)
        XCTAssertTrue(text.contains("refused once without being performed: the target had moved or changed"), text)
        XCTAssertTrue(text.contains("re-read the screen and sent it; the refused try took "), text)
        XCTAssertTrue(text.contains("of this step's time, 1.2s was waiting for the screen to stop changing before the touch"), text)
    }

    func testAPlainOkLineSaysNeither() async throws {
        let text = try await batch(FakeDriver(), "tap '#login_btn'")
        XCTAssertTrue(text.contains("ok ("), text)
        XCTAssertFalse(text.contains("refused"), text)
        XCTAssertFalse(text.contains("waiting for the screen"), text)
    }

    /// シナリオの書き方(括弧のある iosAlertHandler)でなく、ft_batch で書ける手段を言う
    func testASystemAlertRefusalPointsAtBatchMeans() async throws {
        let driver = FakeDriver()
        driver.tapError = DriverError.systemAlertBlocked(
            detail: "a system alert is in front of the app" + SystemUIGate.bridgeAlertHandlerAdvice)
        let text = try await batch(driver, "tap '#login_btn'")
        XCTAssertTrue(text.contains("FAILED"), text)
        XCTAssertTrue(text.contains("alertButton: \"<button>\""), text)
        XCTAssertTrue(text.contains("tap '<button>' as a step"), text)
        XCTAssertFalse(text.contains("iosAlertHandler("), text)
    }

    /// 失敗文に添える助言(登録の無いアラート)も同じ言い方
    func testTheUnregisteredAlertAdviceUsesBatchMeans() {
        let advice = SystemUIGate.unregisteredAdvice("\"Allow?\"", inAppBridge: false, guidance: MCPServer.batchAlertGuidance)
        XCTAssertTrue(advice.contains("a system alert (\"Allow?\") is in front of the app"), advice)
        XCTAssertTrue(advice.contains("alertButton"), advice)
        XCTAssertFalse(advice.contains("iosAlertHandler("), advice)
        XCTAssertTrue(advice.contains("declare iosAlertHandler alert:"), advice)
        // 既に載っている文には重ねない・別の失敗には足さない
        let blocked = DriverError.systemAlertBlocked(detail: "x")
        XCTAssertEqual(MCPServer.batchAlertAdvice(advice, thrown: blocked), advice)
        XCTAssertEqual(MCPServer.batchAlertAdvice("other", thrown: nil), "other")
        XCTAssertEqual(MCPServer.batchAlertAdvice("covered" + SystemUIGate.bridgeAlertHandlerAdvice, thrown: nil), "covered",
                       "覆いの説明がある回は、書けない宣言の句だけ外す")
        XCTAssertEqual(MCPServer.batchAlertAdvice("other", thrown: .badResponse(status: 422, body: "other")), "other")
    }

    /// `/tap` 以外の断りは素の 422 で来る。届いたかを言い切るのは断りの case だけ
    func testAnAlertRefusalOfAnotherActionIsRewordedToo() {
        let body = "a system alert is in front of the app" + SystemUIGate.bridgeAlertHandlerAdvice
        let other = MCPServer.batchAlertAdvice(body, thrown: .badResponse(status: 422, body: body))
        XCTAssertTrue(other.contains("alertButton"), other)
        XCTAssertFalse(other.contains("iosAlertHandler("), other)
        XCTAssertFalse(other.contains("was not performed"), other)
        let tap = MCPServer.batchAlertAdvice(body, thrown: .systemAlertBlocked(detail: body))
        XCTAssertTrue(tap.contains("This step was not performed, so include it."), tap)
    }

    func testTheSameNameAdviceUsesBatchMeans() {
        let body = "blocked. " + SystemUIGate.sameNameInAppFact + "\n" + SystemUIGate.sameNameInAppRemedy
        let text = MCPServer.batchAlertAdvice(body, thrown: .systemAlertBlocked(detail: "x"))
        XCTAssertTrue(text.contains("alertButton"), text)
        XCTAssertFalse(text.contains("iosAlertHandler"), text)
        XCTAssertFalse(text.contains("tap '<button>' as a step"), text)
    }

    func testTheSheetAdviceUsesBatchMeans() {
        XCTAssertEqual(MCPServer.batchWritableAdvice("Answer such a prompt " + SystemUIGate.denyButtonAdvice + " or close it"),
                       "Answer such a prompt with its deny button (alertButton) or close it")
    }

    /// 横向きのアラートのボタンは alertButton でも押せないので勧めない
    func testALandscapeAlertDoesNotGetTheButtonAdvice() {
        let body = "blocked" + SystemUIGate.bridgeAlertHandlerAdvice + "\n" + StepExecutor.landscapeAlertRemedy
        let text = MCPServer.batchAlertAdvice(body, thrown: .systemAlertBlocked(detail: "x"))
        XCTAssertTrue(text.contains("Call rotateTo .portrait first"), text)
        XCTAssertTrue(text.hasSuffix("raise it in portrait"), text)
        for unusable in ["iosAlertHandler", "alertButton", "rotateTo("] { XCTAssertFalse(text.contains(unusable), text) }
    }

    /// 単発のツールの断りも同じ(`/tap` 以外は素の 422 で来る)
    func testASingleToolRefusalPointsAtAlertButton() async throws {
        let driver = FakeDriver()
        let body = "a system alert is in front of the app" + SystemUIGate.bridgeAlertHandlerAdvice
        driver.tapError = DriverError.badResponse(status: 422, body: body)
        let server = MCPServer(write: { _ in }, makeDriver: { _ in driver }, recordSnapshot: { _, _, _ in })
        do {
            _ = try await server.call(tool: "ft_tap", args: ["x": 10.0, "y": 10.0])
            XCTFail("断られるはず")
        } catch {
            XCTAssertTrue(error.localizedDescription.contains("alertButton"), error.localizedDescription)
            XCTAssertFalse(error.localizedDescription.contains("iosAlertHandler"), error.localizedDescription)
        }
    }

    /// ドライバを差し替えるとアラートの照会の経路が無いので、配線はソースで固定する
    func testTheBatchExecutorGetsTheBatchGuidance() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let source = try String(contentsOf: root.appendingPathComponent("Sources/fleetest-mcp/MCPServer+Batch.swift"), encoding: .utf8)
        XCTAssertTrue(source.contains("executor.unregisteredAlertGuidance = Self.batchAlertGuidance"))
    }
}
