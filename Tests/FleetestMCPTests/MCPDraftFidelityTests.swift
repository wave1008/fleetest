// 下書きに残る情報(対象・上限・宛先・失敗の印・起動前の準備)と、対象なしの ft_type の入れ先が、MCP で実際にした手とずれないこと。
// **端末への往復が増えないことも同じ手順で固定する** —— 記録の直しは手元の木だけで済ませる(読みを足すと実施済みの高速化を打ち消す)。

import XCTest
import FTCore
import FTBridgeClient
@testable import fleetest_mcp

final class MCPDraftFidelityTests: XCTestCase {

    private var driver: FakeDriver!
    private var server: MCPServer!

    override func setUp() {
        super.setUp()
        reset()
    }

    private func reset() {
        driver = FakeDriver()
        let fake = driver!
        server = MCPServer(write: { _ in }, makeDriver: { _ in fake }, recordSnapshot: { _, _, _ in })
        server.settleWaitSeconds = 0
        driver.snapshotResponse = screen(focusOn: 1)
    }

    /// [1] 欄A / [2] 欄B / [3] 欄Cの容器 / [4] その中の欄 / [5] ボタン
    private func screen(focusOn: Int) -> SnapshotResponse {
        func el(_ ref: Int, _ type: String, _ id: String?, _ y: Double) -> ElementInfo {
            ElementInfo(ref: ref, type: type, identifier: id, label: nil, value: nil, placeholder: nil, enabled: true,
                        frame: FTRect(x: 16, y: y, width: 300, height: 40), depth: 1, focused: focusOn == ref)
        }
        return SnapshotResponse(sessionBundleID: "com.example.app", screen: FTRect(x: 0, y: 0, width: 390, height: 844),
                                elements: [el(1, "textField", "field_a", 100), el(2, "textField", "field_b", 160),
                                           el(3, "other", "wrap_c", 220), el(4, "textField", nil, 220),
                                           el(5, "button", "go", 300)], truncatedCount: 0)
    }

    @discardableResult
    private func call(_ tool: String, _ args: [String: Any] = [:]) async throws -> String {
        try await server.call(tool: tool, args: args).compactMap { $0["text"] as? String }.joined(separator: "\n")
    }

    private func callFailing(_ tool: String, _ args: [String: Any] = [:]) async {
        do { _ = try await call(tool, args); XCTFail("\(tool) should have failed") } catch {}
    }

    private func draftLines(_ args: [String: Any] = [:]) async throws -> [String] {
        try await call("ft_draft_scenario", args.merging(["commentLanguage": "en"]) { given, _ in given })
            .split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
    }

    private var unknown: DriverError {
        .deliveryUnknown(context: DriverErrorContext(bridge: .iosXCUITest, physicalDevice: false), detail: "timed out")
    }

    private func index(_ lines: [String], _ prefix: String, file: StaticString = #filePath, line: UInt = #line) throws -> Int {
        try XCTUnwrap(lines.firstIndex { $0.hasPrefix(prefix) }, "\(prefix) not in:\n" + lines.joined(separator: "\n"),
                      file: file, line: line)
    }

    // MARK: - 対象なしの ft_type の入れ先

    private func typeAfterTap(then between: (tool: String, args: [String: Any])?) async throws -> (typed: [String], reads: Int) {
        try await call("ft_snapshot")
        try await call("ft_tap", ["selector": "#wrap_c"])
        if let between { try await call(between.tool, between.args) }
        let before = driver.calls.count
        try await call("ft_type", ["text": "x"])
        let sent = driver.calls[before...]
        return (sent.filter { $0.hasPrefix("type(") }, sent.filter { $0.hasPrefix("snapshot") }.count)
    }

    /// 対照: 間に何も無ければ、叩いた容器の中の欄へ入れる救済が効いたまま
    func testTypeRightAfterTheTapStillGoesIntoTheTappedContainer() async throws {
        let result = try await typeAfterTap(then: nil)
        XCTAssertEqual(result.typed, ["type(ref:4,text:x)"], "\(driver.calls)")
    }

    func testABatchAfterTheTapEndsTheTapThenTypeIntent() async throws {
        let result = try await typeAfterTap(then: ("ft_batch", ["steps": "tap '#field_a'"]))
        XCTAssertEqual(result.typed, ["type(ref:nil,text:x)"], "\(driver.calls)")
        reset()
        let rescued = try await typeAfterTap(then: nil)
        XCTAssertLessThanOrEqual(result.reads, rescued.reads, "forgetting the tap must not add a read")
    }

    /// キーボードを閉じた後の対象なし type も、叩いた容器の中の欄へ入る(捨てると前に焦点のあった欄 1 へ打つ)
    func testHidingTheKeyboardInABatchKeepsTheTapThenTypeIntent() async throws {
        var shown = screen(focusOn: 1)
        shown.keyboardFrame = FTRect(x: 0, y: 500, width: 390, height: 344)
        driver.snapshotResponse = shown
        let hides = { [driver] in
            if driver!.calls.contains(where: { $0.hasPrefix("tap(x") || $0.hasPrefix("home") }) { driver!.snapshotResponse = self.screen(focusOn: 1) }
        }
        driver.onSnapshot = hides
        let result = try await typeAfterTap(then: ("ft_batch", ["steps": "hideKeyboard"]))
        XCTAssertEqual(result.typed, ["type(ref:4,text:x)"], "\(driver.calls)")
    }

    /// 救済の欄がキーボードで動いて「送っていない」と断られたら、読み直して1回だけ打つ(消したまま終わらない)
    func testAStaleRefusalOfTheRescuedFieldIsRetriedOnce() async throws {
        try await call("ft_snapshot")
        try await call("ft_tap", ["selector": "#wrap_c"])
        try await call("ft_batch", ["steps": "hideKeyboard"])
        let fake = driver!
        fake.typeError = DriverError.staleRef(detail: "moved")
        fake.onSnapshot = { if fake.calls.contains(where: { $0.hasPrefix("type(") }) { fake.typeError = nil } }
        try await call("ft_type", ["text": "x"])
        XCTAssertEqual(fake.calls.filter { $0.hasPrefix("type(") }, ["type(ref:4,text:x)", "type(ref:4,text:x)"], "\(fake.calls)")
    }

    /// やり直しは1回だけ・読み直した木で引き直した ref で打つ。何も消していない回は「消した」と言わない
    func testTheRetryOfTheRescuedFieldUsesTheNewTreeAndStopsAfterOne() async throws {
        func stale(_ args: [String: Any], after: @escaping (FakeDriver) -> Void) async throws -> (typed: [String], error: String?) {
            reset()
            try await call("ft_snapshot")
            try await call("ft_tap", ["selector": "#wrap_c"])
            let fake = driver!
            fake.typeError = DriverError.staleRef(detail: "original reason")
            fake.onSnapshot = { if fake.calls.contains(where: { $0.hasPrefix("type(") }) { after(fake) } }
            var message: String?
            do { try await call("ft_type", args) } catch { message = error.localizedDescription }
            return (fake.calls.filter { $0.hasPrefix("type(") }, message)
        }
        let renumbered = { (fake: FakeDriver) in
            fake.typeError = nil
            var tree = self.screen(focusOn: 1)
            tree.elements = tree.elements.map { var e = $0; e.ref += 10; return e }
            fake.snapshotResponse = tree
        }
        let moved = try await stale(["text": "x", "replace": false], after: renumbered)
        XCTAssertEqual(moved.typed, ["type(ref:4,text:x)", "type(ref:14,text:x)"])
        let still = try await stale(["text": "x"], after: { _ in })
        XCTAssertEqual(still.typed.count, 2)
        XCTAssertNotNil(still.error)
        let lost = try await stale(["text": "x"], after: { $0.snapshotResponse.elements = [] })
        XCTAssertTrue(lost.error?.contains("moved again after it was cleared") == true, lost.error ?? "nil")
        let gone = try await stale(["text": "x", "replace": false], after: { $0.snapshotResponse.elements = [] })
        XCTAssertEqual(gone.typed.count, 1)
        XCTAssertTrue(gone.error?.contains("original reason") == true, gone.error ?? "nil")
        XCTAssertFalse(gone.error?.contains("cleared") == true, gone.error ?? "nil")
    }

    /// Return で焦点が次の欄へ移った後の対象なし type は、移る前の欄へ戻さない
    func testATypeThatEndsWithReturnEndsTheTapThenTypeIntent() async throws {
        let result = try await typeAfterTap(then: ("ft_type", ["text": "first\n"]))
        XCTAssertEqual(result.typed, ["type(ref:nil,text:x)"], "\(driver.calls)")
    }

    /// 届いたか分からない改行付きの入力も同じ(届いていれば焦点は移っている)
    func testAnUncertainTypeWithReturnEndsTheTapThenTypeIntent() async throws {
        try await call("ft_snapshot")
        try await call("ft_tap", ["selector": "#wrap_c"])
        driver.typeError = unknown
        await callFailing("ft_type", ["text": "x\n"])
        driver.typeError = nil
        let before = driver.calls.count
        try await call("ft_type", ["text": "y"])
        XCTAssertEqual(driver.calls[before...].filter { $0.hasPrefix("type(") }, ["type(ref:nil,text:y)"], "\(driver.calls)")
    }

    func testSelectingInABatchKeepsTheTapThenTypeIntent() async throws {
        let result = try await typeAfterTap(then: ("ft_batch", ["steps": "select '#go'"]))
        XCTAssertEqual(result.typed, ["type(ref:4,text:x)"], "\(driver.calls)")
    }

    /// 失敗した対象なし type をやり直しても、入れ先は変わらない
    func testAFailedTypeWithoutATargetKeepsTheTapThenTypeIntent() async throws {
        try await call("ft_snapshot")
        try await call("ft_tap", ["selector": "#wrap_c"])
        driver.typeError = unknown
        await callFailing("ft_type", ["text": "x"])
        driver.typeError = nil
        let before = driver.calls.count
        try await call("ft_type", ["text": "x"])
        XCTAssertEqual(driver.calls[before...].filter { $0.hasPrefix("type(") }, ["type(ref:4,text:x)"], "\(driver.calls)")
        let lines = try await draftLines()
        XCTAssertEqual(lines.filter { $0.contains("may or may not have reached the app (type \"x\"") }.count, 1, lines.joined(separator: "\n"))
    }

    /// 画面に触らない手と、手前のアラートを払う手では「叩いた欄へ入れる」意図が続く
    func testWhichEntriesEndTheTapThenTypeIntent() {
        func ends(_ action: String, locator: String? = nil) -> Bool {
            MCPServer.endsTapThenType(.init(step: FlowStep(action: action, locator: locator.map { FTSelector.parse($0).primary }), unresolved: nil))
        }
        XCTAssertFalse(ends("type"))
        XCTAssertFalse(ends("waitForSettle"))
        XCTAssertFalse(ends("waitForSettle", locator: "#list"))
        XCTAssertFalse(ends("select", locator: "#x"))
        XCTAssertFalse(ends("hideKeyboard"))
        XCTAssertFalse(ends("clearInput"))
        XCTAssertTrue(ends("clearInput", locator: "#a"))
        XCTAssertFalse(ends("irregularHandler", locator: "#d"))
        XCTAssertFalse(ends("iosAlertHandler"))
        XCTAssertTrue(ends("type", locator: "#a"))
        XCTAssertTrue(MCPServer.endsTapThenType(.init(step: FlowStep(action: "type", text: "x\n"), unresolved: nil)))
        XCTAssertTrue(MCPServer.endsTapThenType(.init(step: FlowStep(action: "type", text: "a\nb"), unresolved: nil)))
        for action in ["tap", "scrollTo", "swipe", "pressEnter", "back"] { XCTAssertTrue(ends(action), action) }
        XCTAssertTrue(MCPServer.endsTapThenType(.init(step: nil, unresolved: "x")))
    }

    // MARK: - Enter

    func testEnterOnATargetKeepsTheTapThatFocusesIt() async throws {
        try await call("ft_launch", ["bundleId": "com.example.app"])
        let before = driver.calls.count
        try await call("ft_type", ["selector": "#field_b", "pressEnter": true])
        XCTAssertEqual(driver.calls[before...].filter { $0.hasPrefix("tap") || $0 == "pressEnter" }, ["tap(ref:2)", "pressEnter"], "\(driver.calls)")
        let lines = try await draftLines()
        XCTAssertEqual(try index(lines, "tap(\"#field_b\")") + 2, try index(lines, "pressEnter()"), lines.joined(separator: "\n"))
    }

    func testEnterWithTextNeedsNoExtraTapLine() async throws {
        try await call("ft_launch", ["bundleId": "com.example.app"])
        try await call("ft_type", ["selector": "#field_b", "text": "q", "pressEnter": true])
        let lines = try await draftLines()
        XCTAssertFalse(lines.contains { $0.hasPrefix("tap(") }, lines.joined(separator: "\n"))
        XCTAssertLessThan(try index(lines, "type(\"#field_b\", \"q\")"), try index(lines, "pressEnter()"))
    }

    func testAFailedEnterIsATodoSoTheRetryIsTheOnlyEnterLine() async throws {
        try await call("ft_launch", ["bundleId": "com.example.app"])
        driver.failing = ["pressEnter"]
        await callFailing("ft_type", ["pressEnter": true])
        driver.failing = []
        try await call("ft_type", ["pressEnter": true])
        let lines = try await draftLines()
        XCTAssertEqual(lines.filter { $0.hasPrefix("pressEnter()") }.count, 1, lines.joined(separator: "\n"))
        XCTAssertTrue(lines.contains { $0.contains("may or may not have reached the app (pressEnter)") }, lines.joined(separator: "\n"))
    }

    func testAFailedClearIsATodo() async throws {
        try await call("ft_launch", ["bundleId": "com.example.app"])
        driver.failing = ["clearInput"]
        await callFailing("ft_clear_input", ["selector": "#field_b"])
        let lines = try await draftLines()
        XCTAssertFalse(lines.contains { $0.hasPrefix("clearInput(") }, lines.joined(separator: "\n"))
        XCTAssertTrue(lines.contains { $0.contains("may or may not have reached the app (clearInput") }, lines.joined(separator: "\n"))
    }

    // MARK: - 起動の前の準備

    func testDataClearedRightBeforeTheLaunchIsWrittenBeforeLaunchApp() async throws {
        try await call("ft_launch", ["bundleId": "com.example.app"])
        try await call("ft_tap", ["selector": "#go"])
        try await call("ft_clear_app_data", ["bundleId": "com.example.app"])
        try await call("ft_launch", ["bundleId": "com.example.app"])
        try await call("ft_tap", ["selector": "#field_a"])
        let lines = try await draftLines()
        XCTAssertLessThan(try index(lines, "clearAppData(\"com.example.app\")"), try index(lines, "launchApp()"))
        XCTAssertLessThan(try index(lines, "launchApp()"), try index(lines, "tap(\"#field_a\")"))
        XCTAssertFalse(lines.contains { $0.hasPrefix("tap(\"#go\")") }, "the earlier exploration must stay out")
        XCTAssertFalse(lines.contains { $0.contains("launched the app again") }, lines.joined(separator: "\n"))
    }

    func testRotationBeforeTheLaunchIsKeptAndATerminateIsNotWritten() async throws {
        try await call("ft_rotate", ["orientation": "landscape"])
        try await call("ft_terminate", ["bundleId": "com.example.app"])
        try await call("ft_launch", ["bundleId": "com.example.app"])
        try await call("ft_tap", ["selector": "#go"])
        let lines = try await draftLines()
        XCTAssertLessThan(try index(lines, "launchApp()"), try index(lines, "rotateTo(.landscape)"))
        XCTAssertLessThan(try index(lines, "rotateTo(.landscape)"), try index(lines, "tap(\"#go\")"))
        XCTAssertFalse(lines.contains { $0.hasPrefix("terminateApp()") }, lines.joined(separator: "\n"))
    }

    /// 一覧の launch だけを落としても、データの消去は launchApp() の前・止めた手は出ない
    func testDroppingOnlyTheLaunchKeepsThePreparationBeforeLaunchApp() async throws {
        try await call("ft_terminate", ["bundleId": "com.example.app"])
        try await call("ft_clear_app_data", ["bundleId": "com.example.app"])
        try await call("ft_launch", ["bundleId": "com.example.app"])
        try await call("ft_tap", ["selector": "#go"])
        for all in [false, true] {
            let lines = try await draftLines(["drop": [3], "all": all])
            XCTAssertLessThan(try index(lines, "clearAppData(\"com.example.app\")"), try index(lines, "launchApp()"))
            XCTAssertFalse(lines.contains { $0.hasPrefix("terminateApp()") }, lines.joined(separator: "\n"))
        }
    }

    /// 届いたか分からない回転が挟まっても、その前のデータの消去を落とさない
    func testAnUncertainRotationDoesNotCutOffTheDataClear() async throws {
        try await call("ft_clear_app_data", ["bundleId": "com.example.app"])
        driver.failing = ["rotate"]
        await callFailing("ft_rotate", ["orientation": "landscape"])
        driver.failing = []
        try await call("ft_rotate", ["orientation": "landscape"])
        try await call("ft_launch", ["bundleId": "com.example.app"])
        let lines = try await draftLines()
        XCTAssertLessThan(try index(lines, "clearAppData(\"com.example.app\")"), try index(lines, "launchApp()"))
        XCTAssertEqual(lines.filter { $0.hasPrefix("rotateTo(") }.count, 1, lines.joined(separator: "\n"))
        XCTAssertEqual(lines.filter { $0.contains("may or may not have reached") }.count, 1, lines.joined(separator: "\n"))
    }

    func testPreparationOfAnotherAppIsNotWrittenAsALine() async throws {
        driver.statusResponse.sessionBundleID = "com.other"  // ランナーは名指しのアプリに付いている
        try await call("ft_terminate", ["bundleId": "com.other"])
        try await call("ft_clear_app_data", ["bundleId": "com.other"])
        try await call("ft_launch", ["bundleId": "com.example.app"])
        try await call("ft_tap", ["selector": "#go"])
        let lines = try await draftLines()
        XCTAssertFalse(lines.contains { $0.hasPrefix("clearAppData(") }, lines.joined(separator: "\n"))
        XCTAssertEqual(lines.filter { $0.contains("cleared the data of another app (com.other)") }.count, 1, lines.joined(separator: "\n"))
        XCTAssertFalse(lines.contains { $0.contains("stopped another app") }, lines.joined(separator: "\n"))
    }

    // MARK: - 指定が落ちないこと

    func testSelectorAlternativesReachTheDraft() async throws {
        try await call("ft_launch", ["bundleId": "com.example.app"])
        try await call("ft_tap", ["selector": "#renamed||#go"])
        let lines = try await draftLines()
        XCTAssertNoThrow(try index(lines, "tap(\"#renamed||#go\")"))
    }

    func testScrollToKeepsItsLimitsAndAlternatives() async throws {
        try await call("ft_launch", ["bundleId": "com.example.app"])
        try await call("ft_scroll_to", ["selector": "#renamed||#go", "maxSwipes": 20, "waitSeconds": 3.0])
        try await call("ft_scroll_to", ["selector": "#go"])
        let lines = try await draftLines()
        XCTAssertNoThrow(try index(lines, "scrollTo(\"#renamed||#go\", waitSeconds: 3, maxSwipes: 20)"))
        XCTAssertNoThrow(try index(lines, "scrollTo(\"#go\")"))
    }

    private func sheet(offset: Double, expanded: Bool) -> SnapshotResponse {
        func row(_ ref: Int, _ id: String, _ y: Double) -> ElementInfo {
            ElementInfo(ref: ref, type: "button", identifier: id, label: nil, value: nil, placeholder: nil, enabled: true,
                        frame: FTRect(x: 16, y: y, width: 368, height: 40), depth: 1)
        }
        let top: Double = expanded ? 100 : 550
        var elements = [ElementInfo(ref: 1, type: "scrollView", identifier: "sheet_list", label: nil, value: nil, placeholder: nil,
                                    enabled: true, frame: FTRect(x: 0, y: top, width: 400, height: 800 - top), depth: 0, scrollable: true),
                        row(2, "row_a", top + 20 - offset), row(3, "row_b", top + 90 - offset), row(4, "row_c", top + 160 - offset),
                        ElementInfo(ref: 5, type: "other", identifier: "sheet_grabber", label: nil, value: nil, placeholder: nil,
                                    enabled: true, frame: FTRect(x: 170, y: top - 10, width: 60, height: 12), depth: 1)]
        if expanded { elements.append(row(6, "row_target", 600)) }
        return SnapshotResponse(sessionBundleID: "com.example.app", screen: FTRect(x: 0, y: 0, width: 400, height: 800),
                                elements: elements, truncatedCount: 0)
    }

    /// 半開きのシートの画面。ドラッグすると伸び、スワイプでは畳まれる
    private func openPartlyOpenSheet() async throws {
        let fake = driver!
        fake.snapshotResponse = sheet(offset: 0, expanded: false)
        fake.foregroundBundleID = "com.example.app"
        try await call("ft_launch", ["bundleId": "com.example.app"])
        fake.onSnapshot = {
            let dragged = fake.calls.contains { $0.hasPrefix("drag(") }
            let swiped = fake.calls.contains { $0.hasPrefix("swipe(") }
            fake.snapshotResponse = self.sheet(offset: swiped && !dragged ? 60 : 0, expanded: dragged)
        }
    }

    /// 広げた直後の木が読めない回も、動かしたドラッグは残る
    func testTheExpandingDragStaysWhenTheScreenCannotBeReadAfterIt() async throws {
        try await openPartlyOpenSheet()
        driver.snapshotsFailAfterCallPrefix = "drag("
        await callFailing("ft_scroll_to", ["selector": "#row_target"])
        let lines = try await draftLines()
        XCTAssertEqual(lines.filter { $0.hasPrefix("swipePointToPoint(startX: 200") }.count, 1, lines.joined(separator: "\n"))
    }

    /// ft_scroll_to がシートを広げて届いた回: DSL の scrollTo に同じ救済は無いので、広げたドラッグが自分の行を持つ
    func testTheDragThatExpandedTheSheetIsWrittenBeforeTheScrollTo() async throws {
        try await openPartlyOpenSheet()
        let answer = try await call("ft_scroll_to", ["selector": "#row_target"])
        XCTAssertTrue(answer.contains("was dragged up to expand it"), answer)
        let lines = try await draftLines()
        let drag = try index(lines, "swipePointToPoint(startX: 200")
        XCTAssertTrue(lines[drag].contains(DraftNotes.expandsSheet), lines[drag])
        XCTAssertLessThan(drag, try index(lines, "scrollTo(\"#row_target\")"))
    }

    func testAURLForAnotherAppOnAndroidLeavesATodo() async throws {
        let android: [String: Any] = ["platform": "android"]
        try await call("ft_launch", android.merging(["bundleId": "com.example.app"]) { a, _ in a })
        try await call("ft_open_url", android.merging(["url": "https://a.example", "bundleId": "com.browser"]) { a, _ in a })
        try await call("ft_open_url", android.merging(["url": "myapp://b"]) { a, _ in a })
        let lines = try await draftLines()
        XCTAssertEqual(lines.filter { $0.contains("delivered this URL to com.browser") }.count, 1, lines.joined(separator: "\n"))
        XCTAssertEqual(lines.filter { $0.contains("delivered this URL to") }.count, 1, lines.joined(separator: "\n"))
    }

    // MARK: - 届いたか分からない送信

    func testASendThatMayHaveArrivedLeavesATodo() async throws {
        try await call("ft_launch", ["bundleId": "com.example.app"])
        driver.tapError = unknown
        await callFailing("ft_tap", ["selector": "#go"])
        driver.tapError = nil
        try await call("ft_tap", ["selector": "#field_a"])
        let lines = try await draftLines()
        let todo = try XCTUnwrap(lines.firstIndex { $0.contains("may or may not have reached the app") && $0.contains("#go") },
                                 lines.joined(separator: "\n"))
        XCTAssertLessThan(todo, try index(lines, "tap(\"#field_a\")"))
    }

    /// 届いていないと確定した断りは、画面を変えていない = 下書きに残さない
    func testARefusedSendLeavesNothing() async throws {
        try await call("ft_launch", ["bundleId": "com.example.app"])
        driver.tapError = DriverError.systemAlertBlocked(detail: "an alert is in front")
        await callFailing("ft_tap", ["x": 100.0, "y": 300.0])
        // 狭すぎる枠のピンチは、指を置く前に手元で断られる
        do {
            _ = try await server.sendingStep("pinch", args: [:]) {
                try PinchGesture.ios(frame: FTRect(x: 0, y: 0, width: 2, height: 2), scale: 2, durationSeconds: 0.5)
            }
            XCTFail("the region should be too narrow")
        } catch { XCTAssertTrue(error is PinchGesture.FrameTooNarrow, "\(error)") }
        let lines = try await draftLines()
        XCTAssertFalse(lines.contains { $0.contains("may or may not have reached") }, lines.joined(separator: "\n"))
    }

    func testEveryOtherSendThatMayHaveArrivedLeavesATodo() async throws {
        try await call("ft_launch", ["bundleId": "com.example.app"])
        driver.failing = ["back", "home", "openAppSwitcher", "rotate", "swipe"]
        await callFailing("ft_navigate", ["target": "back"])
        await callFailing("ft_navigate", ["target": "home"])
        await callFailing("ft_rotate", ["orientation": "landscape"])
        await callFailing("ft_swipe", ["finger": "up"])
        let lines = try await draftLines()
        for what in ["(back)", "(home)", "(rotateTo .landscape)", "(swipe up)"] {
            XCTAssertEqual(lines.filter { $0.contains("may or may not have reached the app \(what)") }.count, 1,
                           what + "\n" + lines.joined(separator: "\n"))
        }
    }

    func testOnlyRefusalsMadeBeforeSendingCountAsNotArrived() {
        func arrived(_ status: Int, android: Bool = false, exit: Bool = false) -> Bool {
            MCPServer.mayHaveArrived(DriverError.badResponse(status: status, body: ""), isAndroid: android, exitStatusIsARefusal: exit)
        }
        XCTAssertFalse(arrived(409))
        XCTAssertTrue(arrived(409, android: true), "the Android bridge also answers 409 after it tried to clear a field")
        XCTAssertFalse(MCPServer.mayHaveArrived(StoppedAppRefusal(message: ""), isAndroid: false))
        for status in [400, 501] { XCTAssertFalse(arrived(status), "\(status)"); XCTAssertFalse(arrived(status, android: true), "\(status)") }
        XCTAssertFalse(arrived(503))
        XCTAssertTrue(arrived(503, android: true))
        for status in [422, 500] { XCTAssertTrue(arrived(status), "\(status)") }
        XCTAssertTrue(arrived(1, android: true))
        XCTAssertFalse(arrived(1, android: true, exit: true))
        XCTAssertTrue(arrived(500, android: true, exit: true))
        XCTAssertTrue(MCPServer.mayHaveArrived(unknown, isAndroid: false))
        XCTAssertFalse(MCPServer.mayHaveArrived(DriverError.staleRef(detail: ""), isAndroid: false))
    }

    // MARK: - 宣言の範囲

    func testAnUnlimitedDeclarationSaysItOutlivesTheBatch() async throws {
        try await call("ft_launch", ["bundleId": "com.example.app"])
        try await call("ft_batch", ["steps": "irregularHandler '#promo' dismiss: '#close'; tap '#go'"])
        try await call("ft_batch", ["steps": "irregularHandler '#once' dismiss: '#close' times: 1; tap '#go'"])
        let lines = try await draftLines()
        let marked = lines.filter { $0.contains(DraftNotes.declarationOutlivesTheBatch) }
        XCTAssertEqual(marked.count, 1, lines.joined(separator: "\n"))
        XCTAssertTrue(marked[0].hasPrefix("irregularHandler(\"#promo\""), marked[0])
    }
}
