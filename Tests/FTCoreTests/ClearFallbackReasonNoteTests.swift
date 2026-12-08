import XCTest
@testable import FTCore

/// clearInput が in-app から XCUITest へ回った理由が注記に残ること。
/// 409 で断られた回り(理由と診断の本文を載せる)と、200 の後に消え残りを読んだ回り(文字数だけ載せる)を言い分ける
final class ClearFallbackReasonNoteTests: XCTestCase {
    private let body = "tapping the target did not land focus. Diagnostics: receiver=(10,20) frame=(0,0,100,40)"
    private let refusal = "in-app clear refused (HTTP 409): "

    private func field(value: String?, focused: Bool? = nil) -> ElementInfo {
        ElementInfo(ref: 1, type: "textView", identifier: "field_multiline", label: "Multiline", value: value,
                    placeholder: nil, enabled: true, frame: FTRect(x: 0, y: 100, width: 300, height: 80), depth: 0,
                    focused: focused)
    }

    private func executor(primary: FakeAppDriver, td: FakeAppDriver) -> StepExecutor {
        StepExecutor(driver: primary, typeDriver: td, isAndroid: false, tunables: RunTunables())
    }

    func testRefClearRefusedWith409NamesTheBridgeReason() async {
        let log = CallLog()
        let primary = FakeAppDriver(name: "primary", log: log, snapshotElements: [[field(value: "abc")]])
        primary.clearInputError = DriverError.badResponse(status: 409, body: body)
        let td = FakeAppDriver(name: "td", log: log, snapshotElements: [[field(value: nil)]])
        let outcome = await executor(primary: primary, td: td)
            .execute(FlowStep(action: "clearInput", locator: FlowLocator(id: "field_multiline")))
        guard case .passed = outcome.status else { XCTFail("\(outcome.status) \(log.entries)"); return }
        XCTAssertEqual(outcome.driverFallback, "fell back to XCUITest / \(refusal)\(body)")
    }

    func testRefClearThatLeftTextNamesTheResidualCount() async {
        let log = CallLog()
        let primary = FakeAppDriver(name: "primary", log: log, snapshotElements: [[field(value: "abc")]])
        let td = FakeAppDriver(name: "td", log: log, snapshotElements: [[field(value: nil)]])
        let outcome = await executor(primary: primary, td: td)
            .execute(FlowStep(action: "clearInput", locator: FlowLocator(id: "field_multiline")))
        guard case .passed = outcome.status else { XCTFail("\(outcome.status) \(log.entries)"); return }
        XCTAssertEqual(outcome.driverFallback, "fell back to XCUITest / in-app clear returned success but left 3 characters")
    }

    func testFocusedClearRefusedWith409NamesTheBridgeReason() async {
        let log = CallLog()
        let primary = FakeAppDriver(name: "primary", log: log, snapshotElements: [[field(value: "abc", focused: true)]])
        primary.clearInputError = DriverError.badResponse(status: 409, body: body)
        let td = FakeAppDriver(name: "td", log: log, snapshotElements: [[field(value: nil, focused: true)]])
        let outcome = await executor(primary: primary, td: td).execute(FlowStep(action: "clearInput"))
        guard case .passed = outcome.status else { XCTFail("\(outcome.status) \(log.entries)"); return }
        XCTAssertEqual(outcome.driverFallback, "fell back to XCUITest / \(refusal)\(body)")
    }

    func testFocusedClearThatLeftTextNamesTheResidualCount() async {
        let log = CallLog()
        let primary = FakeAppDriver(name: "primary", log: log, snapshotElements: [[field(value: "abcd", focused: true)]])
        let td = FakeAppDriver(name: "td", log: log, snapshotElements: [[field(value: nil, focused: true)]])
        let outcome = await executor(primary: primary, td: td).execute(FlowStep(action: "clearInput"))
        guard case .passed = outcome.status else { XCTFail("\(outcome.status) \(log.entries)"); return }
        XCTAssertEqual(outcome.driverFallback, "fell back to XCUITest / in-app clear returned success but left 4 characters")
    }

    func testLongRefusalBodyIsTruncatedAndEmptyBodyKeepsStatus() {
        let long = String(repeating: "x", count: StepExecutor.inAppClearRefusalBodyLimit + 50)
        let note = StepExecutor.inAppClearRefusedNote(DriverError.badResponse(status: 409, body: long), appIsFlutter: false)
        XCTAssertEqual(note, refusal + String(repeating: "x", count: StepExecutor.inAppClearRefusalBodyLimit) + "…")
        XCTAssertEqual(StepExecutor.inAppClearRefusedNote(DriverError.badResponse(status: 422, body: ""), appIsFlutter: false),
                       "in-app clear refused (HTTP 422)")
    }

    /// ブリッジの 409 の形(断りの文 — 長い案内. Diagnostics: 診断)は案内を落として断りと診断を残す(全文を切ると診断が落ちた)
    func testRefusalKeepsTheReasonAndTheDiagnosticsButNotTheAdvice() {
        let body = "no focused input field — tap the target field first. " + String(repeating: "advice ", count: 80)
            + " Diagnostics: firstResponder=nil window=UIWindow"
        let note = StepExecutor.inAppClearRefusedNote(DriverError.badResponse(status: 409, body: body), appIsFlutter: false)
        XCTAssertEqual(note, "in-app clear refused (HTTP 409): no focused input field Diagnostics: firstResponder=nil window=UIWindow")
    }

    /// Flutter アプリでは in-app ブリッジが設計で消さない(409 の本文「焦点のある欄が無い」は事実と違う)= 本文を載せず設計の事実を言う。
    /// 反例は上の testRefClearRefusedWith409NamesTheBridgeReason(フレームワーク不明なら本文を載せる)
    func testFlutterAppRefusalStatesTheDesignInsteadOfTheBridgeBody() async {
        let log = CallLog()
        let primary = FakeAppDriver(name: "primary", log: log, snapshotElements: [[field(value: "abc")]])
        primary.clearInputError = DriverError.badResponse(status: 409, body: "no focused input field — tap the target field first. Diagnostics: firstResponder=FlutterTextInputView")
        let td = FakeAppDriver(name: "td", log: log, snapshotElements: [[field(value: nil)]])
        let outcome = await StepExecutor(driver: primary, typeDriver: td, isAndroid: false, tunables: RunTunables(), uiFramework: .flutter)
            .execute(FlowStep(action: "clearInput", locator: FlowLocator(id: "field_multiline")))
        guard case .passed = outcome.status else { XCTFail("\(outcome.status) \(log.entries)"); return }
        XCTAssertEqual(outcome.driverFallback, "fell back to XCUITest / the in-app bridge does not clear fields in Flutter apps")
    }

    func testResidualNoteCarriesTheCountNotTheValue() {
        let note = StepExecutor.inAppClearLeftNote("secret")
        XCTAssertFalse(note.contains("secret"))
    }
}
