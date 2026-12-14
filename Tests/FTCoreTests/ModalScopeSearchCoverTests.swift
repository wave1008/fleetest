// 塗り順の無い木(SwiftUI)の探索は、ブリッジが申告したモーダルの枠(modalScope.frames)の裏に中心がある物を見つかったにしない。
// 木は E2EY-iOS の A9 の実物の形(in-app・iPhone 18 Pro)。
// 破ると: 畳んだシートの裏の本文の行への tap(scroll: .down) が送らずに見つかったにし、撃つ前に「lands on Sheet Grabber」で赤

import XCTest
@testable import FTCore

final class ModalScopeSearchCoverTests: XCTestCase {
    private let screen = FTRect(x: 0, y: 0, width: 402, height: 874)

    private func snapshot(modal: FTRect) -> SnapshotResponse {
        var s = SnapshotResponse(sessionBundleID: nil, screen: screen, elements: [], truncatedCount: 0,
                                 keyboardShown: false, keyboardFrame: nil)
        s.modalScope = ModalScopeCover(droppedCount: 1, frames: [modal])
        return s
    }

    private func el(_ id: String, _ frame: FTRect) -> ElementInfo {
        ElementInfo(ref: 1, type: "button", identifier: id, label: id, value: nil, placeholder: nil, enabled: true, frame: frame, depth: 12)
    }

    func testBodyRowBehindTheCollapsedSheetIsCovered() {
        let modal = FTRect(x: 28, y: 791, width: 346, height: 55)
        XCTAssertEqual(ModalCoverGeometry.modalScopeCovering(el("row_main_08", FTRect(x: 0, y: 755, width: 402, height: 74)),
                                                       in: snapshot(modal: modal)), modal)
    }

    func testRowInsideTheSheetIsNotCovered() {
        let modal = FTRect(x: 8, y: 415, width: 386, height: 451)
        XCTAssertNil(ModalCoverGeometry.modalScopeCovering(el("queue_row_02", FTRect(x: 8, y: 607, width: 386, height: 71)),
                                                     in: snapshot(modal: modal)))
    }

    func testRowWhoseCentreIsAboveTheSheetIsNotCovered() {
        let modal = FTRect(x: 28, y: 791, width: 346, height: 55)
        XCTAssertNil(ModalCoverGeometry.modalScopeCovering(el("row_main_07", FTRect(x: 0, y: 681, width: 402, height: 74)),
                                                     in: snapshot(modal: modal)))
    }

    func testOnlyTheSearchDirectionThatLeavesTheBottomSheetCounts() {
        let modal = FTRect(x: 28, y: 791, width: 346, height: 55)
        XCTAssertTrue(ModalCoverGeometry.searchLeavesCover(modal, step: FlowStep(action: "tap", direction: "up"), screen: screen))
        XCTAssertFalse(ModalCoverGeometry.searchLeavesCover(modal, step: FlowStep(action: "tap", direction: "down"), screen: screen))
    }
}
