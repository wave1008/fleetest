import XCTest
@testable import FTCore

/// 見つかった探索の足跡にも `contentEverMoved` を載せる(撃つ前の断りの文が「送ったか」をこれで読む。載せないと常に false)
final class FoundSearchContentMovedTraceTests: XCTestCase {
    private func cell(_ ref: Int, _ id: String, y: Double) -> ElementInfo {
        ElementInfo(ref: ref, type: "cell", identifier: id, label: id, value: nil, placeholder: nil, enabled: true,
                    frame: FTRect(x: 0, y: y, width: 400, height: 60), depth: 1)
    }

    func testFoundAfterTheContentMovedTracesItMoved() async {
        var list = ElementInfo(ref: 100, type: "other", identifier: "list", label: nil, value: nil, placeholder: nil,
                               enabled: true, frame: FTRect(x: 0, y: 0, width: 400, height: 800), depth: 0)
        list.scrollable = true
        let driver = FakeAppDriver(name: "primary", log: CallLog(), snapshotElements: [
            [list, cell(1, "row_01", y: 100), cell(2, "row_02", y: 200)],
            [list, cell(1, "row_01", y: 100), cell(2, "row_02", y: 200)],
            [list, cell(1, "row_01", y: -300), cell(2, "row_02", y: -200), cell(3, "row_target", y: 300)],
        ])
        let executor = StepExecutor(driver: driver, isAndroid: false, tunables: RunTunables())
        let outcome = await executor.execute(FlowStep(action: "tap", locator: FlowLocator(id: "row_target"),
                                                      direction: "up", maxSwipes: 3, occlusionGuard: false))
        let end = outcome.trace.last { $0.stage == StepTraceStage.scrollSearchEnd.rawValue }
        XCTAssertEqual(end?.facts["reason"], "found", "\(outcome.trace)")
        XCTAssertEqual(end?.facts["contentEverMoved"], StepTraceFormat.bool(true), "\(outcome.trace)")
    }
}
