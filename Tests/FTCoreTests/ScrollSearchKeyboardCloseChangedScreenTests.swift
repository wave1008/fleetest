import XCTest
@testable import FTCore

/// 探索の「キーボードを閉じるタップ」の後に、キーボードの上にあった要素が消えて裏の対象が戻ったら、探索を止めて押さない
/// (入力つきダイアログを開いたまま `tap(裏のボタン, scroll:)` が、閉じるタップでダイアログを閉じて裏のボタンを押して ✅ だった)
final class ScrollSearchKeyboardCloseChangedScreenTests: XCTestCase {
    private func el(_ ref: Int, _ id: String, y: Double, type: String = "button") -> ElementInfo {
        ElementInfo(ref: ref, type: type, identifier: id, label: nil, value: nil, placeholder: nil, enabled: true,
                    frame: FTRect(x: 100, y: y, width: 200, height: 48), depth: 2)
    }

    private func run(dialogCloses: Bool, assertion: String? = nil) async -> (StepOutcome, FakeAppDriver) {
        let log = CallLog()
        let dialog = [el(1, "field_prompt", y: 236, type: "textField"), el(2, "btn_save", y: 308)]
        let behind = el(3, "btn_fullscreen", y: 330)
        let primary = FakeAppDriver(name: "primary", log: log, snapshotElements: [dialog])
        primary.keyboardFrame = FTRect(x: 0, y: 538, width: 402, height: 336)
        primary.tapProbeAnswer = TapProbeResponse(background: true, receiver: "UIView", reason: nil)
        primary.afterCoordinateTap = { [unowned primary] in
            primary.keyboardFrame = nil
            // 閉じる: ダイアログが消えて裏が戻る / 閉じない画面: 要素はそのまま残り、キーボードの下にあった対象が現れる
            primary.snapshotElements = [dialogCloses ? [behind] : dialog + [behind]]
        }
        let executor = StepExecutor(driver: primary, isAndroid: false, tunables: RunTunables(defaultTimeout: 0.3), uiFramework: .flutter)
        let step = assertion.map { FlowStep(assert: $0, locator: FlowLocator(id: "btn_fullscreen"), direction: "down", maxSwipes: 4, occlusionGuard: false) }
            ?? FlowStep(action: "tap", locator: FlowLocator(id: "btn_fullscreen"), direction: "down", maxSwipes: 4, occlusionGuard: false)
        return (await executor.execute(step), primary)
    }

    func testDialogClosedByTheKeyboardCloseTapIsNotFollowedByAPressOnTheElementBehindIt() async {
        let (outcome, primary) = await run(dialogCloses: true)
        guard case .failed(let message) = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertEqual(primary.coordinateTaps.count, 1, "押したのはキーボードを閉じるタップ1回だけ(裏の対象を押さない)")
        XCTAssertTrue(message.description.contains("the target was not touched"), message.description)
        XCTAssertTrue(message.description.contains("#field_prompt"), message.description)
    }

    /// notExist は同じ止まりでも文頭を「element not found」にしない(不在を確かめていない形の文頭)
    func testNotExistStopHeadlineIsNotElementNotFound() async {
        let (outcome, _) = await run(dialogCloses: true, assertion: "notExists")
        guard case .failed(let message) = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertTrue(message.description.hasPrefix("absence not verified:"), message.description)
        XCTAssertFalse(message.description.contains("element not found"), message.description)
    }

    /// 陽性対照: 消えた要素が無ければ従来どおり閉じて探索をやり直し、対象を押す
    func testKeyboardCloseThatLeavesTheScreenIntactStillRestartsTheSearch() async {
        let (outcome, _) = await run(dialogCloses: false)
        guard case .passed = outcome.status else { return XCTFail("\(outcome.status)") }
    }
}
