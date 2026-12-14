// Flutter の in-app の木は見切れた行の枠を見えている部分へ詰める。縁に付き背の高い兄弟がある形だけ、切られる前の枠を推定する

import XCTest
@testable import FTCore

final class FlushClipEstimateTests: XCTestCase {

    private let container = FTRect(x: 0, y: 186, width: 402, height: 616)

    private func row(_ ref: Int, y: Double, h: Double) -> ElementInfo {
        ElementInfo(ref: ref, type: "staticText", identifier: "msg_\(ref)", label: "m\(ref)", value: nil, placeholder: nil,
                    enabled: true, frame: FTRect(x: 0, y: y, width: 402, height: h), depth: 3)
    }

    /// 計測した形: 上端に付いた 22pt の行(兄弟は 56pt)
    func testSliceFlushAtTheTopIsEstimatedAsTallRowStickingOutAbove() throws {
        let slice = row(1, y: 186, h: 22)
        let elements = [slice, row(2, y: 208, h: 56), row(3, y: 264, h: 56), row(4, y: 320, h: 56)]
        let estimate = try XCTUnwrap(TapTargetGeometry.flushClipEstimate(of: container, element: slice, in: elements))
        XCTAssertEqual(estimate.frame.y, 186 - 34, accuracy: 0.001)
        XCTAssertEqual(estimate.frame.height, 56, accuracy: 0.001)
        XCTAssertEqual(TapTargetGeometry.flushClippedEdges(of: container, element: slice, in: elements)?.top, true)
        XCTAssertTrue(TapTargetGeometry.isClippedByViewport(estimate, screen: container))
        XCTAssertEqual(ScrollRecoveryGeometry.recoveryDirection(for: estimate, container: container, searching: .up), .down,
                       "欠けは上 = 内容を下へ戻す")
    }

    func testSliceFlushAtTheBottomIsEstimatedAsStickingOutBelow() throws {
        let slice = row(1, y: 780, h: 22)
        let elements = [row(2, y: 668, h: 56), row(3, y: 724, h: 56), slice, row(4, y: 612, h: 56)]
        let estimate = try XCTUnwrap(TapTargetGeometry.flushClipEstimate(of: container, element: slice, in: elements))
        XCTAssertEqual(estimate.frame.y, 780, accuracy: 0.001)
        XCTAssertEqual(estimate.frame.height, 56, accuracy: 0.001)
        XCTAssertEqual(ScrollRecoveryGeometry.recoveryDirection(for: estimate, container: container, searching: .down), .up)
        let jump = try XCTUnwrap(ScrollRecoveryGeometry.clipRecoveryJump(for: estimate, viewport: container, finger: .up))
        XCTAssertGreaterThanOrEqual(jump, 34, "欠けた高さ以上")
    }

    /// 反例: 兄弟と同じ高さの行が縁に付いただけ = 見切れではない
    func testFullHeightRowFlushAtTheTopIsNotClipped() {
        let full = row(1, y: 186, h: 56)
        let elements = [full, row(2, y: 242, h: 56), row(3, y: 298, h: 56), row(4, y: 354, h: 56)]
        XCTAssertNil(TapTargetGeometry.flushClipEstimate(of: container, element: full, in: elements))
        XCTAssertNil(TapTargetGeometry.flushClippedEdges(of: container, element: full, in: elements))
    }

    func testRowAwayFromTheEdgeIsNotClipped() {
        let mid = row(1, y: 400, h: 22)
        let elements = [mid, row(2, y: 208, h: 56), row(3, y: 264, h: 56)]
        XCTAssertNil(TapTargetGeometry.flushClipEstimate(of: container, element: mid, in: elements))
    }

    /// 枠を詰めて出す木は Flutter の in-app だけ。他では縁に付いた低い行を見切れと読まない(寄せのドラッグを撃たない)
    func testOnlyTheFlutterInAppTreeTrimsFrames() {
        func make(_ app: AppUIFramework?, inApp: Bool) -> StepExecutor {
            StepExecutor(driver: FakeAppDriver(name: "p", log: CallLog()), primaryCaptureOmitsSystemUI: inApp,
                         isAndroid: false, tunables: RunTunables(), uiFramework: app)
        }
        XCTAssertTrue(make(.flutter, inApp: true).treeTrimsFramesToVisibleSlice)
        XCTAssertFalse(make(.flutter, inApp: false).treeTrimsFramesToVisibleSlice)
        XCTAssertFalse(make(.uikit, inApp: true).treeTrimsFramesToVisibleSlice)
        XCTAssertFalse(make(.swiftUI, inApp: true).treeTrimsFramesToVisibleSlice)
        XCTAssertFalse(make(.compose, inApp: true).treeTrimsFramesToVisibleSlice)
        XCTAssertFalse(make(nil, inApp: true).treeTrimsFramesToVisibleSlice)
    }
}
