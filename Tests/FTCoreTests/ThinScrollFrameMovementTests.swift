// 画面の縁にわずかにかかった横の棚を払った後の「動いたか」。中心が枠に入る要素が前後とも無いときは、枠と重なる要素で比べる。
// 実測(Pixel 3a・E2EY-CMP の入れ子): `#shelf_6`(0,2171 1080x5)を払い、カードは x=44 → 0 へ動いたのに、カードの中心(y 約 2195)が
// 枠の外で比べる中身が空どうしになり、ft_swipe が「nothing on the screen moved」と言った

import XCTest
@testable import FTCore

final class ThinScrollFrameMovementTests: XCTestCase {

    private func el(_ ref: Int, _ id: String, _ frame: FTRect, scrollable: Bool? = nil) -> ElementInfo {
        ElementInfo(ref: ref, type: scrollable == true ? "other" : "clickable", identifier: id, label: nil, value: nil,
                    placeholder: nil, enabled: true, frame: frame, depth: 1, scrollable: scrollable)
    }

    private func snapshot(firstCardX: Double) -> SnapshotResponse {
        SnapshotResponse(sessionBundleID: nil, screen: FTRect(x: 0, y: 0, width: 1080, height: 2220), elements: [
            el(1, "shelf_6", FTRect(x: 0, y: 2171, width: 1080, height: 5), scrollable: true),
            el(2, "card_6_00", FTRect(x: firstCardX, y: 2171, width: 385, height: 49)),
            el(3, "card_6_01", FTRect(x: firstCardX + 407, y: 2171, width: 385, height: 49)),
        ], truncatedCount: 0)
    }

    private var step: FlowStep {
        var s = FlowStep(action: "swipe", direction: "left")
        s.scrollFrame = FlowLocator(id: "shelf_6")
        return s
    }

    func testMovedCardsUnderAThinFrameAreNotSameContent() {
        XCTAssertFalse(StepExecutor.sameContentInSearchRegion(step, snapshot(firstCardX: 44), snapshot(firstCardX: 0)),
                       "カードは動いた = 「何も動かなかった」と言わない")
    }

    func testUnmovedCardsUnderAThinFrameAreSameContent() {
        XCTAssertTrue(StepExecutor.sameContentInSearchRegion(step, snapshot(firstCardX: 44), snapshot(firstCardX: 44)),
                      "動いていなければ同じ(端に着いた)")
    }
}
