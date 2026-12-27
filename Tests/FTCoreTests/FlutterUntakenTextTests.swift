import XCTest
@testable import FTCore

/// Android の Flutter の欄が打った文字を1文字も受け取らなかったかを、アプリの VM サービスのダンプで決める(DR-315)
final class FlutterUntakenTextTests: XCTestCase {
    /// 実測(E2EX-Flutter「入力の種類」・Android 17)のダンプの形。`value` は受け取ったときだけ出る
    private func dump(value: String?, length: Int?) -> String {
        """
        SemanticsNode#0
         │ Rect.fromLTRB(0.0, 0.0, 426.7, 952.0)
         ├─SemanticsNode#136
         │ │     Rect.fromLTRB(0.0, 0.0, 394.7, 56.0)
         │ │     actions: focus, setSelection, setText, tap
         │ │     flags: hasEnabledState, isEnabled, isFocused, isFocusable,
         │ │       isTextField
         │ │     label: "数量"
        \(value.map { " │ │     value: \"\($0)\"\n" } ?? "") │ │     textDirection: ltr
        \(length.map { " │ │     currentValueLength: \($0)\n" } ?? "") │ │     inputType: text
         └─SemanticsNode#138
               flags: isTextField
               value: "other"
               currentValueLength: 5
        """
    }

    private func element(_ ref: Int, _ type: String, label: String? = nil, value: String? = nil, focused: Bool? = nil,
                         y: Double) -> ElementInfo {
        ElementInfo(ref: ref, type: type, identifier: nil, label: label, value: value, placeholder: nil, enabled: true,
                    frame: FTRect(x: 0, y: y, width: 100, height: 40), depth: 1, focused: focused)
    }

    private func answer(value: String?, length: Int?, cy: Double = 120) -> SemanticsOrderResponse {
        SemanticsOrderResponse(dump: dump(value: value, length: length),
                               nodes: [.init(ref: 1, semanticsId: 136, cx: 50, cy: cy)], reason: nil)
    }

    private func judge(_ answers: [SemanticsOrderResponse?], echo: String = "number=", lateEcho: String? = nil,
                       typed: String = "abc") async -> (FlutterUntakenText.Verdict, Int) {
        let driver = FakeAppDriver(name: "android", log: CallLog())
        driver.semanticsOrderQueue = answers
        driver.semanticsOrderAnswer = answers.last ?? nil
        let before = [element(1, "textField", value: nil, y: 100), element(2, "staticText", label: "number=", y: 0)]
        func tree(_ echo: String) -> [ElementInfo] {
            [element(1, "textField", value: "abc", focused: true, y: 100), element(2, "staticText", label: echo, y: 0)]
        }
        let after = SnapshotResponse(sessionBundleID: "app", screen: FTRect(x: 0, y: 0, width: 400, height: 800),
                                     elements: tree(echo), truncatedCount: 0)
        driver.snapshotElements = [tree(lateEcho ?? echo)]
        let verdict = await FlutterUntakenText.judge(driver: driver, before: before, after: after, value: typed, grace: .milliseconds(1))
        return (verdict, driver.semanticsOrderCalls)
    }

    func testTheAppsOwnValueDecides() async {
        let none = await judge([answer(value: nil, length: 0)])
        XCTAssertEqual(none.0, .untaken)
        XCTAssertEqual(none.1, 2, "1回の答えでは決めず、描き直しを待って聞き直す")
        let took = await judge([answer(value: "abc", length: 3)])
        XCTAssertEqual(took.0, .taken)
        // 描き直しが遅れた1回目の「空」では決めない
        let late = await judge([answer(value: nil, length: 0), answer(value: "abc", length: 3)])
        XCTAssertEqual(late.0, .taken)
    }

    func testAnswersThatCannotBeTrustedAreUnknown() async {
        let undeclared = await judge([answer(value: nil, length: nil)])
        XCTAssertEqual(undeclared.0, .unknown(reason: "unusable-answer"), "長さを申告しない欄は空と言えない")
        let elsewhere = await judge([answer(value: nil, length: 0, cy: 300)])
        XCTAssertEqual(elsewhere.0, .unknown(reason: "unusable-answer"), "別の木の答え")
        let release = await judge([SemanticsOrderResponse(dump: nil, nodes: nil, reason: "no-vm-service")])
        XCTAssertEqual(release.0, .unknown(reason: "no-vm-service"))
    }

    /// 受け取ってすぐ欄を空にする作り(チップ・確認コード)は、欄が空でも入らなかったのではない
    func testAFieldTheAppEmptiedAfterTakingTheTextIsNotUntaken() async {
        let reacted = await judge([answer(value: nil, length: 0)], echo: "tag: abc")
        XCTAssertEqual(reacted.0, .emptyButAppReacted)
        // 遅い台: 受け取った表示が、打った直後の木より後に出る(E2EY-Flutter の確認コード・M4Max)
        let late = await judge([answer(value: nil, length: 0)], lateEcho: "otp=abc")
        XCTAssertEqual(late.0, .emptyButAppReacted)
    }

    /// 欄が空のままというアプリの答えは type を赤にする(OCR が off の回)
    func testAnUntakenTextFailsTheTypeStep() async {
        func field(value: String?, focused: Bool?) -> ElementInfo {
            ElementInfo(ref: 1, type: "textField", identifier: "qty", label: nil, value: value, placeholder: nil, enabled: true,
                        frame: FTRect(x: 0, y: 100, width: 100, height: 40), depth: 1, focused: focused)
        }
        let driver = FakeAppDriver(name: "android", log: CallLog(), snapshotElements: [[field(value: nil, focused: nil)]])
        driver.onMutatingCall = { driver.snapshotElements = [[field(value: "abc", focused: true)]] }
        driver.semanticsOrderQueue = [answer(value: nil, length: 0)]
        driver.semanticsOrderAnswer = answer(value: nil, length: 0)
        let executor = StepExecutor(driver: driver, occlusionOCRMode: .off, isAndroid: true,
                                    tunables: RunTunables(defaultTimeout: 0.2), uiFramework: .flutter)
        let outcome = await executor.execute(FlowStep(action: "type", locator: FlowLocator(id: "qty"), text: "abc", occlusionGuard: false))
        guard case .failed(let message) = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertTrue(message.contains(TypedEchoOCRCheck.nothingTakenFailure), message)
    }

    func testReadsOnlyTheNamedNode() {
        let text = dump(value: nil, length: 0)
        XCTAssertEqual(FlutterSemanticsDump.textFieldIsEmpty(dump: text, semanticsId: 136), true, "flags は折り返した行まで読む")
        XCTAssertEqual(FlutterSemanticsDump.textFieldIsEmpty(dump: text, semanticsId: 138), false)
        XCTAssertNil(FlutterSemanticsDump.textFieldIsEmpty(dump: text, semanticsId: 0), "入力欄でない")
        XCTAssertNil(FlutterSemanticsDump.textFieldIsEmpty(dump: text, semanticsId: 999))
    }
}
