// 型だけの scrollFrame が縦の一覧に当たっても、横の探索の枠は横に送れる一致へ移る(flick と同じ `ScrollFrameResolution.resolve(_:in:vertical:)`)

import XCTest
@testable import FTCore

final class ScrollSearchFrameAxisTests: XCTestCase {

    private func el(_ ref: Int, id: String? = nil, frame: FTRect, actions: [String]) -> ElementInfo {
        ElementInfo(ref: ref, type: "other", identifier: id, label: nil, value: nil, placeholder: nil, enabled: true,
                    frame: frame, depth: 1, scrollable: true, scrollActions: actions, clickable: nil)
    }

    private var tree: SnapshotResponse {
        SnapshotResponse(sessionBundleID: nil, screen: FTRect(x: 0, y: 0, width: 400, height: 800), elements: [
            el(1, id: "list", frame: FTRect(x: 16, y: 150, width: 370, height: 700), actions: ["up", "down"]),
            el(2, id: "shelf", frame: FTRect(x: 16, y: 490, width: 370, height: 120), actions: ["left", "right"])],
            truncatedCount: 0)
    }

    private func step(_ direction: String) -> FlowStep {
        var s = FlowStep(action: "scrollTo", locator: FlowLocator(id: "x"), direction: direction)
        var f = FlowLocator(); f.type = "other"
        s.scrollFrame = f
        return s
    }

    func testSearchFrameFollowsTheAxis() {
        let executor = StepExecutor(driver: FakeAppDriver(name: "d", log: CallLog()), isAndroid: false,
                                    tunables: RunTunables(), uiFramework: .uikit)
        XCTAssertEqual(executor.scrollContainer(step: step("left"), in: tree, vertical: false)?.y, 490)
        XCTAssertEqual(executor.scrollContainer(step: step("up"), in: tree, vertical: true)?.y, 150)
        XCTAssertEqual(DeclaredScrollEdge.scrollContainerElement(step: step("left"), in: tree, vertical: false)?.ref, 2)
        XCTAssertEqual(StepExecutor.searchContentRegion(step("left"), in: tree), FTRect(x: 16, y: 490, width: 370, height: 120))
        XCTAssertEqual(StepExecutor.searchContentRegion(step("up"), in: tree), FTRect(x: 16, y: 150, width: 370, height: 700))
    }
}
