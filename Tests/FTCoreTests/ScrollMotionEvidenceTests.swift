// 探索の失敗文の「まだ動いていた」「戻した」の材料は、止まる間際の 1〜2px の揺れを数えない。
// 破ると: E2EX-CMP の Android の横ページャで端のページのまま「still moving … raise maxSwipes」「swept back」と言う

import XCTest
@testable import FTCore

final class ScrollMotionEvidenceTests: XCTestCase {
    private func el(_ id: String?, x: Double, label: String? = nil) -> ElementInfo {
        ElementInfo(ref: 1, type: "button", identifier: id, label: label, value: nil, placeholder: nil, enabled: true,
                    frame: FTRect(x: x, y: 500, width: 300, height: 120), depth: 0)
    }
    private let density = 3.0

    /// 実測の形(Pixel 10 Pro): `ids -0 +0 moved=2/max2`
    func testTwoPixelJitterIsNotMovement() {
        let before = [el("btn_page_4", x: 100), el(nil, x: 100, label: "page=4")]
        let after = [el("btn_page_4", x: 102), el(nil, x: 101, label: "page=4")]
        XCTAssertFalse(ScrollMotionEvidence.moved(before: before, after: after, pointScale: density))
    }

    func testAPageTurnIsMovement() {
        XCTAssertTrue(ScrollMotionEvidence.moved(before: [el("btn_page_3", x: 100)], after: [el("btn_page_4", x: 100)], pointScale: density))
    }

    func testAShiftOfFourDpIsMovement() {
        XCTAssertTrue(ScrollMotionEvidence.moved(before: [el("btn_page_4", x: 100)], after: [el("btn_page_4", x: 112)], pointScale: density))
    }

    func testUnlabelledRowsThatScrollAreMovement() {
        let header = el("txt_header", x: 0)
        XCTAssertTrue(ScrollMotionEvidence.moved(before: [header, el(nil, x: 0, label: "row 1")],
                                                 after: [header, el(nil, x: 0, label: "row 9")], pointScale: density))
    }

    func testIdenticalReadsAreNotMovement() {
        let tree = [el("a", x: 0), el(nil, x: 10)]
        XCTAssertFalse(ScrollMotionEvidence.moved(before: tree, after: tree, pointScale: density))
    }

    func testTheFloorIsPinned() {
        XCTAssertEqual(ScrollMotionEvidence.minimumShiftDp, 4)
    }
}
