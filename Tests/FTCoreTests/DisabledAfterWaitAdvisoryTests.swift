import XCTest
@testable import FTCore

/// 有効待ちを待ち切れずに撃った回の説明は「効かない」と断言しない(待ちの終わりから撃つまでに有効になって効く回がある)
final class DisabledAfterWaitAdvisoryTests: XCTestCase {
    func testAfterWaitAdvisoryDoesNotAssert() {
        let t = TapTargetGeometry.disabledAfterWaitAdvisory(waitedMs: 1000)
        XCTAssertFalse(t.contains("almost certainly"))
        XCTAssertTrue(t.contains("1000ms") && t.contains("may have done nothing"))
    }

    /// 有効待ちの最後の読みで対象を引けなかったら撃たない(読んだ時点で ref の表が作り直され、待つ前の ref は別の要素を指しうる)
    func testTargetGoneOnTheLastReadIsNotTappedWithTheOldRef() async {
        let button = ElementInfo(ref: 7, type: "button", identifier: "btn_send", label: "Send", value: nil, placeholder: nil,
                                 enabled: false, frame: FTRect(x: 20, y: 200, width: 120, height: 44), depth: 1)
        let other = ElementInfo(ref: 7, type: "button", identifier: "btn_delete", label: "Delete", value: nil, placeholder: nil,
                                enabled: true, frame: FTRect(x: 20, y: 300, width: 120, height: 44), depth: 1)
        let log = CallLog()
        let driver = FakeAppDriver(name: "primary", log: log, snapshotElements: [[button], [other]])
        let outcome = await StepExecutor(driver: driver, isAndroid: false, tunables: RunTunables())
            .execute(FlowStep(action: "tap", locator: FlowLocator(id: "btn_send"), timeout: 1))
        XCTAssertFalse(log.entries.contains { $0.contains(".tap(") }, "\(log.entries)")
        guard case .failed(let message) = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertTrue(message.contains("no longer on the screen, so it was not tapped"), message)
    }
}
