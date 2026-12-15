import XCTest
@testable import FTCore

/// 撃つ前の OCR が覆いの文字を読んだ後に押す、覆いの外の帯(DR-333)。形は E2EY の A13(デバイスの木の枠そのまま)
final class DrawnCoverClearPartTests: XCTestCase {
    private let screen = FTRect(x: 0, y: 0, width: 402, height: 874)

    private func element(_ ref: Int, _ type: String, _ id: String?, _ label: String?, _ frame: FTRect, depth: Int = 1,
                         scrollable: Bool? = nil) -> ElementInfo {
        var e = ElementInfo(ref: ref, type: type, identifier: id, label: label, value: nil, placeholder: nil, enabled: true,
                            frame: frame, depth: depth)
        e.scrollable = scrollable
        return e
    }

    private var row: ElementInfo { element(2, "button", "row_q_03", "行 Q03", FTRect(x: 0, y: 374, width: 402, height: 56)) }
    private var cover: ElementInfo { element(3, "button", "btn_partial_cover", "覆うボタン", FTRect(x: 16, y: 398, width: 370, height: 40)) }

    func testA13PressesTheBandAboveTheCover() {
        let part = TapTargetGeometry.drawnCoverClearPart(of: row, cover: cover, in: [row, cover], screen: screen,
                                                         inferring: true, scale: 1)
        XCTAssertEqual(part, FTRect(x: 0, y: 374, width: 402, height: 24))
    }

    func testBandThinnerThanTheFloorIsNotPressed() {
        // 覆いが行の上端から 6pt 下まで = 残る帯は 6pt(床 8pt 未満)・左右の 16pt の帯は高さ 50pt だが、行の左右に掛かる文字の要素で塞ぐ
        let low = element(3, "button", "btn_partial_cover", "覆うボタン", FTRect(x: 16, y: 380, width: 370, height: 60))
        let left = element(4, "button", "btn_left", "左", FTRect(x: 0, y: 380, width: 16, height: 60))
        let right = element(5, "button", "btn_right", "右", FTRect(x: 386, y: 380, width: 16, height: 60))
        XCTAssertNil(TapTargetGeometry.drawnCoverClearPart(of: row, cover: low, in: [row, low, left, right], screen: screen,
                                                           inferring: true, scale: 1))
    }

    func testFloorIsInTreeUnits() {
        // px の木(scale 3)では床が 24px = 24px の帯は押せ、20px の帯は押さない
        let rowPx = element(2, "button", "row_q_03", "行 Q03", FTRect(x: 0, y: 1000, width: 1200, height: 150))
        let coverAt = { (y: Double) in self.element(3, "button", "btn_partial_cover", "覆うボタン",
                                                     FTRect(x: 0, y: y, width: 1200, height: 1150 - y)) }
        XCTAssertNotNil(TapTargetGeometry.drawnCoverClearPart(of: rowPx, cover: coverAt(1024), in: [rowPx, coverAt(1024)],
                                                              screen: FTRect(x: 0, y: 0, width: 1200, height: 2600),
                                                              inferring: true, scale: 3))
        XCTAssertNil(TapTargetGeometry.drawnCoverClearPart(of: rowPx, cover: coverAt(1020), in: [rowPx, coverAt(1020)],
                                                           screen: FTRect(x: 0, y: 0, width: 1200, height: 2600),
                                                           inferring: true, scale: 3))
    }

    func testOwnTextChildDoesNotEatTheBand() {
        // 行の中の自分の文字(行に収まる子孫)は引かない = 帯を塞がない
        let ownText = element(4, "staticText", nil, "行 Q03", FTRect(x: 16, y: 378, width: 80, height: 20), depth: 2)
        let part = TapTargetGeometry.drawnCoverClearPart(of: row, cover: cover, in: [row, ownText, cover], screen: screen,
                                                         inferring: true, scale: 1)
        XCTAssertEqual(part, FTRect(x: 0, y: 374, width: 402, height: 24))
    }

    func testBandOutsideTheScreenIsNotPressed() {
        // 行の上端が画面の外 = 覆いの上に残る帯は画面に無い
        let offTop = element(2, "button", "row_q_03", "行 Q03", FTRect(x: 0, y: -30, width: 402, height: 56))
        let topCover = element(3, "button", "btn_partial_cover", "覆うボタン", FTRect(x: 0, y: 0, width: 402, height: 40))
        XCTAssertNil(TapTargetGeometry.drawnCoverClearPart(of: offTop, cover: topCover, in: [offTop, topCover], screen: screen,
                                                           inferring: true, scale: 1))
    }

    func testScrimEnclosingTheRowLeavesNothingToPress() {
        // ダイアログの本文が行の中心に乗り、全画面の暗幕(ラベル無し・木で後ろ = 祖先ではない)が行を収める形 = 押す片が無い
        let body = element(3, "staticText", "dlg_body", "本文", FTRect(x: 16, y: 380, width: 370, height: 44))
        let scrim = element(4, "other", nil, nil, FTRect(x: 0, y: 0, width: 402, height: 874))
        XCTAssertNil(TapTargetGeometry.drawnCoverClearPart(of: row, cover: body, in: [row, body, scrim], screen: screen,
                                                           inferring: true, scale: 1))
    }

    func testUnlabelledDialogCardIsAvoided() {
        // 本文の枠の外でも、ラベルの無いダイアログの台(行の右側を覆う)の上は押さない = 台の外の左の片を押す
        let card = element(4, "other", nil, nil, FTRect(x: 100, y: 300, width: 302, height: 200))
        let body = element(3, "staticText", "dlg_body", "本文", FTRect(x: 120, y: 390, width: 260, height: 30))
        let part = TapTargetGeometry.drawnCoverClearPart(of: row, cover: body, in: [row, card, body], screen: screen,
                                                         inferring: true, scale: 1)
        // 片は引き算で分かれる(最大の片を押す)。言えるのは台の外 = x < 100 に収まること
        let picked = try? XCTUnwrap(part)
        XCTAssertNotNil(picked)
        XCTAssertLessThanOrEqual((picked?.x ?? 999) + (picked?.width ?? 0), 100)
    }

    func testHeadingInASiblingBranchIsAvoidedOnDeviceTrees() {
        // デバイスの木(全要素に keptDepth)。行は出さなかった入れ物の下で素の depth が 3、本当の親は一覧(kept 1)。
        // 直前の見出し(depth 2)を素の depth で祖先と読むと引き算から漏れ、見出しの下の帯を押していた
        func kept(_ e: ElementInfo, _ k: Int) -> ElementInfo { var e = e; e.keptDepth = k; return e }
        let root = kept(element(9, "application", nil, nil, screen, depth: 0), 0)  // デバイスの木は根(kept 0)から始まる = 無いと keptAncestors が nil
        let list = kept(element(1, "other", "list", nil, FTRect(x: 0, y: 100, width: 402, height: 700), depth: 1), 1)
        let heading = kept(element(4, "staticText", "hdr", "見出し", FTRect(x: 0, y: 374, width: 402, height: 24), depth: 2), 2)
        let target = kept(element(2, "button", "row_q_03", "行 Q03", FTRect(x: 0, y: 374, width: 402, height: 56), depth: 3), 2)
        let wide = kept(element(3, "button", "btn_partial_cover", "覆うボタン", FTRect(x: 0, y: 398, width: 402, height: 40), depth: 2), 2)
        XCTAssertNil(TapTargetGeometry.drawnCoverClearPart(of: target, cover: wide, in: [root, list, heading, target, wide], screen: screen,
                                                           inferring: false, scale: 1))
    }

    func testNeighbourRowsTouchingTheEdgesDoNotEatTheBand() {
        // 隣の行は辺で接するだけ(面積 0 の重なり)= 帯は削られない
        let above = element(5, "button", "row_q_02", "行 Q02", FTRect(x: 0, y: 318, width: 402, height: 56))
        let below = element(6, "button", "row_q_04", "行 Q04", FTRect(x: 0, y: 430, width: 402, height: 56))
        let part = TapTargetGeometry.drawnCoverClearPart(of: row, cover: cover, in: [above, row, cover, below], screen: screen,
                                                         inferring: true, scale: 1)
        XCTAssertEqual(part, FTRect(x: 0, y: 374, width: 402, height: 24))
    }
}
