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

    // MARK: 残像(⚠️scroll-leftover)は動きの材料にしない

    private func row(_ id: String, y: Double, ref: Int) -> ElementInfo {
        ElementInfo(ref: ref, type: "staticText", identifier: id, label: id, value: nil, placeholder: nil, enabled: true,
                    frame: FTRect(x: 16, y: y, width: 300, height: 40), depth: 1)
    }
    private func leftover(_ label: String, ref: Int) -> ElementInfo {
        // 画面(402x874)の外へ寄せられた id の無い文字
        ElementInfo(ref: ref, type: "staticText", identifier: nil, label: label, value: nil, placeholder: nil, enabled: true,
                    frame: FTRect(x: 16, y: 1200, width: 300, height: 20), depth: 1)
    }
    /// 申告されたスクロール容器(0,100 402x600)の子に行と、容器の外(画面の外)へ寄せられた残像を置く
    private func snap(_ children: [ElementInfo]) -> SnapshotResponse {
        var scroller = ElementInfo(ref: 90, type: "scrollView", identifier: "list", label: nil, value: nil, placeholder: nil, enabled: true,
                                   frame: FTRect(x: 0, y: 100, width: 402, height: 600), depth: 0)
        scroller.scrollable = true
        return SnapshotResponse(sessionBundleID: nil, screen: FTRect(x: 0, y: 0, width: 402, height: 874),
                                elements: [scroller] + children, truncatedCount: 0)
    }

    /// 残像の文字だけが入れ替わった2枚は動いていない。破ると: 先頭で上向きの探索が maxSwipes を使い切る
    func testLeftoverTextChangeAloneIsNotMovement() {
        let rows = [row("row_01", y: 200, ref: 1), row("row_02", y: 260, ref: 2)]
        let a = snap(rows + [leftover("行 12", ref: 3)]), b = snap(rows + [leftover("行 32", ref: 3)])
        guard SnapshotGhostFlags.ghostRefs(a).contains(3) else { return XCTFail("fixture is not a ghost") }
        XCTAssertFalse(ScrollMotionEvidence.moved(before: a, after: b, pointScale: 1))
    }

    /// 反対側: 本当に送れた回は残像でない行の位置が変わる = 残像を外しても動いたと言う
    func testRealRowShiftWithLeftoverIsStillMovement() {
        let a = snap([row("row_01", y: 200, ref: 1), leftover("行 12", ref: 3)])
        let b = snap([row("row_01", y: 140, ref: 1), leftover("行 32", ref: 3)])
        XCTAssertTrue(ScrollMotionEvidence.moved(before: a, after: b, pointScale: 1))
    }

    /// 実測の形(E2E-iOS のスクロール画面の上端・xcuitest): 画面の外の行の文字は容器の**内側**の上端の同じ矩形へ寄せられ、読むたびに顔ぶれが変わる
    /// (`ghostRefs` では捕まらず、積み重なり `stackedRefs` で捕まる)。破ると: 上端で上向きの探索が maxSwipes を使い切る
    private func clamped(_ label: String, ref: Int) -> ElementInfo {
        ElementInfo(ref: ref, type: "staticText", identifier: nil, label: label, value: nil, placeholder: nil, enabled: true,
                    frame: FTRect(x: 16, y: 100, width: 350, height: 56), depth: 2)
    }

    func testClampedTextInsideTheContainerIsNotMovement() {
        let rows = [row("row_01", y: 100, ref: 1), row("row_02", y: 160, ref: 2)]
        let a = snap(rows + [clamped("行 11", ref: 3), clamped("行 12", ref: 4), clamped("行 14", ref: 5)])
        let b = snap(rows + [clamped("行 32", ref: 3), clamped("行 12", ref: 4), clamped("行 34", ref: 5), clamped("行 09", ref: 6)])
        XCTAssertTrue(SnapshotGhostFlags.ghostRefs(a).isEmpty, "fixture: 容器の内側なので ghostRefs では捕まらない形")
        XCTAssertFalse(ScrollMotionEvidence.moved(before: a, after: b, pointScale: 1))
        XCTAssertEqual(ContentSignature.of(ScrollMotionEvidence.comparable(a)), ContentSignature.of(ScrollMotionEvidence.comparable(b)),
                       "探索の署名(端の判定)も同じ材料を使う")
    }

    func testRealRowShiftWithClampedTextIsStillMovement() {
        let a = snap([row("row_01", y: 100, ref: 1), clamped("行 11", ref: 3), clamped("行 12", ref: 4), clamped("行 14", ref: 5)])
        let b = snap([row("row_01", y: 40, ref: 1), clamped("行 32", ref: 3), clamped("行 12", ref: 4), clamped("行 34", ref: 5)])
        XCTAssertTrue(ScrollMotionEvidence.moved(before: a, after: b, pointScale: 1))
    }

    /// 残像しか違わない木は比較の材料から外れる
    func testComparableDropsGhosts() {
        let s = snap([row("row_01", y: 200, ref: 1), row("row_02", y: 260, ref: 2), leftover("行 12", ref: 3)])
        guard SnapshotGhostFlags.ghostRefs(s).contains(3) else { return XCTFail("fixture is not a ghost") }
        XCTAssertEqual(ScrollMotionEvidence.comparable(s).map(\.ref), [90, 1, 2])
    }
}
