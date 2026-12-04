// 空打ちの後に流れて進む側の縁で切られた行の戻し量(OI-557)。破ると: 見出しの帯の下に潜った行を押して何も起きない ✅(E2EX-CMP のホーム・実機 xcuitest 10 回中 6 回)
import XCTest
@testable import FTCore

final class SettleDriftClipTests: XCTestCase {
    private func r(_ y: Double, _ h: Double) -> FTRect { FTRect(x: 0, y: y, width: 375, height: h) }

    /// 実測の形: 見つけた 0,144 h56 → 止まった 0,60 h39(上端が切られた)= 見つけた位置へ 101 戻す(指を下 = −)
    func testRowThatFlowedUpAndWasClippedIsReturnedToWhereItWasFound() {
        XCTAssertEqual(SettleDriftClip.backJump(found: r(144, 56), settled: r(60, 39), finger: .up, ownTravel: 32), -101)
    }

    /// 指が下 = 中身が下へ流れて下端が切られた: 見つけた 500..556 → 剛体なら 600..656 のところ 600..640
    func testRowThatFlowedDownAndWasClippedIsReturned() {
        XCTAssertEqual(SettleDriftClip.backJump(found: r(500, 56), settled: r(600, 40), finger: .down, ownTravel: 32), 100)
    }

    func testRowThatFlowedButKeptItsHeightIsLeftAlone() {
        XCTAssertNil(SettleDriftClip.backJump(found: r(144, 56), settled: r(60, 56), finger: .up, ownTravel: 32))
    }

    /// その場で下から縮んだ行(伸縮する一覧)は流れたと読まない
    func testRowThatShrankInPlaceIsLeftAlone() {
        XCTAssertNil(SettleDriftClip.backJump(found: r(144, 56), settled: r(144, 40), finger: .up, ownTravel: 32))
    }

    /// 縮んだのが流れた側でない(指が下なのに中身が上へ動いて縮んだ)
    func testClipAgainstTheSearchDirectionIsLeftAlone() {
        XCTAssertNil(SettleDriftClip.backJump(found: r(144, 56), settled: r(100, 40), finger: .down, ownTravel: 32))
    }

    /// 空打ち自身の送り(32)だけで縁に掛かった行は戻さない(指を逆へ動かすと隠れるバーを戻す)
    func testClipCausedOnlyByTheEmptyDragItselfIsLeftAlone() {
        XCTAssertNil(SettleDriftClip.backJump(found: r(80, 56), settled: r(60, 50), finger: .up, ownTravel: 32))
    }

    /// 流れた量が空打ちの送りちょうど(26 = 26)なら戻さない(境界は「超えた」とき)
    func testDriftEqualToTheEmptyDragIsLeftAlone() {
        XCTAssertNil(SettleDriftClip.backJump(found: r(80, 56), settled: r(60, 50), finger: .up, ownTravel: 26))
        XCTAssertEqual(SettleDriftClip.backJump(found: r(80, 56), settled: r(60, 50), finger: .up, ownTravel: 25), -26)
    }

    /// 指が下でも、空打ちの送りだけで下端に掛かった行は戻さない
    func testDownwardClipCausedOnlyByTheEmptyDragIsLeftAlone() {
        XCTAssertNil(SettleDriftClip.backJump(found: r(500, 56), settled: r(520, 40), finger: .down, ownTravel: 32))
    }

    func testHorizontalSearchIsLeftAlone() {
        XCTAssertNil(SettleDriftClip.backJump(found: r(144, 56), settled: r(60, 39), finger: .left, ownTravel: 32))
    }

    func testRoundingDifferencesAreNotAClip() {
        XCTAssertNil(SettleDriftClip.backJump(found: r(144, 56), settled: r(60, 55.5), finger: .up, ownTravel: 32))
    }
}
