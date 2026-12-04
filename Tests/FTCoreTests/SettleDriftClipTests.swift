// 空打ちの後に流れて進む側の縁で切られた行の戻し量。破ると: 見出しの帯の下に潜った行を押して何も起きない ✅(E2EX-CMP のホーム・実機 xcuitest)
import XCTest
@testable import FTCore

final class SettleDriftClipTests: XCTestCase {
    private func r(_ y: Double, _ h: Double) -> FTRect { FTRect(x: 0, y: y, width: 375, height: h) }

    /// 実測の形: 見つけた 0,144 h56 → 止まった 0,60 h39(上端が切られた)= 見つけた位置へ 101 戻す(指を下 = −)
    func testRowThatFlowedUpAndWasClippedIsReturnedToWhereItWasFound() {
        XCTAssertEqual(SettleDriftClip.backJump(found: r(144, 56), settled: r(60, 39), finger: .up, ownTravel: 32, textLost: false), -101)
    }

    /// 指が下 = 中身が下へ流れて下端が切られた: 見つけた 500..556 → 剛体なら 600..656 のところ 600..640
    func testRowThatFlowedDownAndWasClippedIsReturned() {
        XCTAssertEqual(SettleDriftClip.backJump(found: r(500, 56), settled: r(600, 40), finger: .down, ownTravel: 32, textLost: false), 100)
    }

    func testRowThatFlowedButKeptItsHeightIsLeftAlone() {
        XCTAssertNil(SettleDriftClip.backJump(found: r(144, 56), settled: r(60, 56), finger: .up, ownTravel: 32, textLost: false))
    }

    /// その場で下から縮んだ行(伸縮する一覧)は流れたと読まない
    func testRowThatShrankInPlaceIsLeftAlone() {
        XCTAssertNil(SettleDriftClip.backJump(found: r(144, 56), settled: r(144, 40), finger: .up, ownTravel: 32, textLost: false))
    }

    /// 縮んだのが流れた側でない(指が下なのに中身が上へ動いて縮んだ)
    func testClipAgainstTheSearchDirectionIsLeftAlone() {
        XCTAssertNil(SettleDriftClip.backJump(found: r(144, 56), settled: r(100, 40), finger: .down, ownTravel: 32, textLost: false))
    }

    /// 空打ち自身の送り(32)だけで縁に掛かった行は戻さない(指を逆へ動かすと隠れるバーを戻す)
    func testClipCausedOnlyByTheEmptyDragItselfIsLeftAlone() {
        XCTAssertNil(SettleDriftClip.backJump(found: r(80, 56), settled: r(60, 50), finger: .up, ownTravel: 32, textLost: false))
    }

    /// 流れた量が空打ちの送りちょうど(26 = 26)なら戻さない(境界は「超えた」とき)
    func testDriftEqualToTheEmptyDragIsLeftAlone() {
        XCTAssertNil(SettleDriftClip.backJump(found: r(80, 56), settled: r(60, 50), finger: .up, ownTravel: 26, textLost: false))
        XCTAssertEqual(SettleDriftClip.backJump(found: r(80, 56), settled: r(60, 50), finger: .up, ownTravel: 25, textLost: false), -26)
    }

    /// 指が下でも、空打ちの送りだけで下端に掛かった行は戻さない
    func testDownwardClipCausedOnlyByTheEmptyDragIsLeftAlone() {
        XCTAssertNil(SettleDriftClip.backJump(found: r(500, 56), settled: r(520, 40), finger: .down, ownTravel: 32, textLost: false))
    }

    func testHorizontalSearchIsLeftAlone() {
        XCTAssertNil(SettleDriftClip.backJump(found: r(144, 56), settled: r(60, 39), finger: .left, ownTravel: 32, textLost: false))
    }

    func testRoundingDifferencesAreNotAClip() {
        XCTAssertNil(SettleDriftClip.backJump(found: r(144, 56), settled: r(60, 55.5), finger: .up, ownTravel: 32, textLost: false))
    }

    // MARK: 枠は縮まずに文字だけ潰れた・消えた形(textLost)

    /// 実測(伸縮するヘッダ): 見つけた 0,209 → 止まった 0,104 h56(文字 2pt)= 105 戻す
    func testRowWhoseTextCollapsedWithoutShrinkingIsReturned() {
        XCTAssertEqual(SettleDriftClip.backJump(found: r(209, 56), settled: r(104, 56), finger: .up, ownTravel: 32, textLost: true), -105)
    }

    /// 実測(ホーム): 見つけた 0,158.5 → 止まった 0,-5 h56(文字の子もラベルも消えた)
    func testRowThatLostItsTextAfterFlowingPastTheTopIsReturned() {
        XCTAssertEqual(SettleDriftClip.backJump(found: r(158.5, 56), settled: r(-5, 56), finger: .up, ownTravel: 32, textLost: true), -163.5)
    }

    func testDownwardRowWhoseTextCollapsedIsReturned() {
        XCTAssertEqual(SettleDriftClip.backJump(found: r(400, 56), settled: r(500, 56), finger: .down, ownTravel: 32, textLost: true), 100)
    }

    /// 文字が潰れても空打ちの送り以下しか流れていなければ戻さない
    func testTextLostWithinTheEmptyDragTravelIsLeftAlone() {
        XCTAssertNil(SettleDriftClip.backJump(found: r(209, 56), settled: r(177, 56), finger: .up, ownTravel: 32, textLost: true))
        XCTAssertEqual(SettleDriftClip.backJump(found: r(209, 56), settled: r(176, 56), finger: .up, ownTravel: 32, textLost: true), -33)
    }

    /// 枠が育った行(展開した行)は文字が潰れても流れたと読まない
    func testTextLostOnARowThatGrewIsLeftAlone() {
        XCTAssertNil(SettleDriftClip.backJump(found: r(209, 56), settled: r(104, 120), finger: .up, ownTravel: 32, textLost: true))
    }

    private func row(_ y: Double, text: Double?) -> [ElementInfo] {
        let row = ElementInfo(ref: 1, type: "button", identifier: "row_c_37", label: text == nil ? nil : "行 C37", value: nil,
                              placeholder: nil, enabled: true, frame: r(y, 56), depth: 1)
        guard let text else { return [row] }
        let label = ElementInfo(ref: 2, type: "staticText", identifier: nil, label: "行 C37", value: nil, placeholder: nil,
                                enabled: true, frame: FTRect(x: 16, y: y + 16, width: 53, height: text), depth: 2)
        return [row, label]
    }

    private func textLost(found: [ElementInfo], settled: [ElementInfo], scale: Double = 1) -> Bool {
        SettleDriftClip.textLost(found: found[0], in: found, settled: settled[0], in: settled, scale: scale)
    }

    func testCollapsedTextChildIsTextLost() {
        XCTAssertTrue(textLost(found: row(209, text: 24), settled: row(104, text: 2)))
    }

    func testTextChildThatLeftTheTreeIsTextLost() {
        XCTAssertTrue(textLost(found: row(158.5, text: 24), settled: row(-5, text: nil)))
    }

    /// 床ちょうど(8)の文字は見えていると数える
    func testTextAtTheFloorIsNotLost() {
        XCTAssertFalse(textLost(found: row(209, text: 24), settled: row(104, text: 8)))
        XCTAssertTrue(textLost(found: row(209, text: 24), settled: row(104, text: 7.9)))
    }

    /// 見つけた時点で文字の子が無い・既に潰れていた行は材料が無いので言わない
    func testRowWithoutVisibleTextWhenFoundIsNotTextLost() {
        XCTAssertFalse(textLost(found: row(209, text: nil), settled: row(104, text: nil)))
        XCTAssertFalse(textLost(found: row(209, text: 4), settled: row(104, text: 2)))
    }

    /// 見つけた時点の文字がちょうど床(8)なら見えていたと数える
    func testFoundTextAtTheFloorCounts() {
        XCTAssertTrue(textLost(found: row(209, text: 8), settled: row(104, text: nil)))
        XCTAssertFalse(textLost(found: row(209, text: 7.9), settled: row(104, text: nil)))
    }

    /// 行の外(兄弟)の文字は行の文字に数えない: 止まった後に行の文字が消え、隣の行の文字だけが残っていても失ったと読む
    func testSiblingTextOutsideTheRowIsNotTheRowsText() {
        let sibling = ElementInfo(ref: 9, type: "staticText", identifier: nil, label: "行 C38", value: nil, placeholder: nil,
                                  enabled: true, frame: FTRect(x: 16, y: 176, width: 54, height: 24), depth: 1)
        XCTAssertTrue(textLost(found: row(209, text: 24), settled: row(104, text: nil) + [sibling]))
        XCTAssertFalse(textLost(found: [row(209, text: nil)[0], sibling], settled: row(104, text: nil)))
    }

    /// Android の px の木(scale 2.75): 床は 22px。14px に潰れた文字は失ったと読む
    func testFloorIsConvertedToTheTreeUnits() {
        XCTAssertTrue(textLost(found: row(600, text: 66), settled: row(300, text: 14), scale: 2.75))
        XCTAssertFalse(textLost(found: row(600, text: 66), settled: row(300, text: 22), scale: 2.75))
    }
}
