import XCTest
@testable import FTCore

/// OI-781 / OI-768: tap が覆いの疑いを立てた経路と、撃つ点を含む要素を足跡へ残す(判定は変えない)
final class TapCoverTraceTests: XCTestCase {
    private func run() async -> StepOutcome {
        let target = ElementInfo(ref: 1, type: "button", identifier: "btn_under_footer", label: "下端のボタン", value: nil,
                                 placeholder: nil, enabled: true, frame: FTRect(x: 0, y: 300, width: 400, height: 60), depth: 1)
        let cover = ElementInfo(ref: 2, type: "button", identifier: "tab_controls", label: "コントロール", value: nil,
                                placeholder: nil, enabled: true, frame: FTRect(x: 0, y: 320, width: 400, height: 60), depth: 1)
        let driver = FakeAppDriver(name: "d", log: CallLog(), snapshotElements: [[target, cover]])
        driver.tapDeliveryAnswer = .syntheticTouch
        return await StepExecutor(driver: driver, isAndroid: false, tunables: RunTunables())
            .execute(FlowStep(action: "tap", locator: FlowLocator(id: "btn_under_footer"), timeout: 0))
    }

    func testTapRecordsThePathAndTheSuspect() async {
        let outcome = await run()
        let entry = outcome.trace.first { $0.stage == StepTraceStage.coverSuspect.rawValue }
        XCTAssertEqual(entry?.facts["suspectId"], "tab_controls", "\(outcome.trace)")
        XCTAssertFalse(entry?.facts["path"]?.isEmpty ?? true, "\(outcome.trace)")
        XCTAssertEqual(entry?.facts["suspectType"], "button")
    }

    func testTapRecordsTheElementsAtTheFiringPoint() async {
        let outcome = await run()
        let entry = outcome.trace.first { $0.stage == StepTraceStage.tapPointStack.rawValue }
        XCTAssertEqual(entry?.facts["point"], "200,330", "\(outcome.trace)")
        XCTAssertEqual(entry?.facts["n"], "1")
        XCTAssertEqual(entry?.facts["c1"]?.hasPrefix("button #tab_controls 0,320 400x60"), true, "\(outcome.trace)")
    }
}
