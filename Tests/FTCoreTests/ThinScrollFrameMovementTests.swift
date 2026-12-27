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
        XCTAssertFalse(SearchContentRegion.sameContent(step, snapshot(firstCardX: 44), snapshot(firstCardX: 0)),
                       "カードは動いた = 「何も動かなかった」と言わない")
    }

    func testUnmovedCardsUnderAThinFrameAreSameContent() {
        XCTAssertTrue(SearchContentRegion.sameContent(step, snapshot(firstCardX: 44), snapshot(firstCardX: 44)),
                      "動いていなければ同じ(端に着いた)")
    }

    /// 領域は先の木で採って両方に使う。後の木で一覧の申告が落ちても、一覧の外の時計だけの変化を「動いた」と読まない
    func testTheRegionIsTakenFromTheEarlierTreeOnly() {
        func tree(clock: String, declares: Bool) -> SnapshotResponse {
            var time = el(9, "clock", FTRect(x: 0, y: 40, width: 200, height: 40))
            time.label = clock
            var list = el(1, "list", FTRect(x: 0, y: 200, width: 1080, height: 1800))
            list.scrollable = declares ? true : nil
            return SnapshotResponse(sessionBundleID: nil, screen: FTRect(x: 0, y: 0, width: 1080, height: 2220), elements: [
                time, list,
                el(2, "row", FTRect(x: 0, y: 1000, width: 1080, height: 200)),
            ], truncatedCount: 0)
        }
        let unframed = FlowStep(action: "swipe", direction: "up")
        XCTAssertTrue(SearchContentRegion.sameContent(unframed, tree(clock: "10:00", declares: true), tree(clock: "10:01", declares: false)))
        XCTAssertFalse(SearchContentRegion.sameContent(unframed, tree(clock: "10:00", declares: false), tree(clock: "10:01", declares: false)),
                       "領域の無い画面は木全体")
    }
}
