// doubleTap も tap と同じく撃った要素の記録(recordInteraction)を残す。記録が無いと
// noteCoverSuspect が覆いの疑いを控えられず、後続の赤が覆いを名指せない。

import XCTest
import FTTestSupport
@testable import FTCore

final class DoubleTapInteractionRecordTests: XCTestCase {
    func testDoubleTapRecordsTheTargetBeforeThePreTouchPlan() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        let source = try SplitSource.read("Sources/FTCore/StepExecutor+Actions.swift", root: root)
        let marker = "if action == \"doubleTap\" {\n                // tap と同じく"
        guard let start = source.range(of: marker) else { return XCTFail("doubleTap の記録の分岐が無い") }
        let tail = String(source[start.lowerBound...].prefix(1000))
        let record = tail.range(of: "recordInteraction(step: step, element: element, in: snapshot)")
        let plan = tail.range(of: "coveredTouchPlan(")
        XCTAssertNotNil(record, "doubleTap が撃った要素の記録を残していない")
        XCTAssertNotNil(plan)
        if let record, let plan { XCTAssertLessThan(record.lowerBound, plan.lowerBound, "記録は覆いの控えより前") }
    }
}
