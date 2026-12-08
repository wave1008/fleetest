// 暗幕の枠がシステムバーの帯を除いた形でも全面と数える。
// 破ると: 実機の View のボトムシートの暗幕を控えず、払いがシートを閉じて裏を押す(誤った緑) /
// 画面の一部だけの暗幕・アプリバーの下の本文まで全面と読んで、無関係の払いに注記・停止が付く

import XCTest
@testable import FTCore

final class ScrimWithoutSystemBarsTests: XCTestCase {
    private func scrim(_ frame: FTRect, screen: FTRect, clickable: Bool = true) -> SnapshotResponse {
        let e = ElementInfo(ref: 1, type: "view", identifier: "touch_outside", label: nil, value: nil, placeholder: nil, enabled: true,
                            frame: frame, depth: 1, scrollable: nil, clickable: clickable)
        return SnapshotResponse(sessionBundleID: nil, screen: screen, elements: [e], truncatedCount: 0)
    }

    private func covers(_ frame: FTRect, _ screen: FTRect) -> Bool { ScrollStartCover.coversScreenIgnoringSystemBars(frame, screen: screen) }

    /// 実機で観測した帯抜きの枠(Pixel 3a 縦・4a 縦・4a 横)
    func testObservedDeviceScrimFramesCoverTheScreen() {
        XCTAssertTrue(covers(FTRect(x: 0, y: 77, width: 1080, height: 2099), FTRect(x: 0, y: 0, width: 1080, height: 2220)))
        XCTAssertTrue(covers(FTRect(x: 0, y: 136, width: 1080, height: 2138), FTRect(x: 0, y: 0, width: 1080, height: 2340)))
        XCTAssertTrue(covers(FTRect(x: 136, y: 77, width: 2204, height: 937), FTRect(x: 0, y: 0, width: 2340, height: 1080)))
    }

    /// 帯抜きの暗幕は、枠なしの払いの始点の上の幕として控える(`coveringScrim`)
    func testBarlessScrimIsTheCoveringScrim() {
        let screen = FTRect(x: 0, y: 0, width: 1080, height: 2220)
        let tree = scrim(FTRect(x: 0, y: 77, width: 1080, height: 2099), screen: screen)
        let start = ScrollStartCover.androidDefaultSwipeStart(finger: .down, intent: .search, screen: screen)
        XCTAssertNotNil(ScrollStartCover.coveringScrim(in: tree, at: start))
        // シートの材料(DR-258 の引き金)には効かせない: 帯を除いた枠は厳密な全面でない
        XCTAssertFalse(ScrollStartCover.hasFullScreenTouchable(in: tree))
        XCTAssertFalse(ScrollStartCover.coversScreen(tree.elements[0].frame, screen: screen))
        XCTAssertFalse(SheetGeometry.hasSheetEvidence(in: tree), "帯抜きの暗幕だけでシートの証拠にしない")
    }

    /// 厳密な全面は両方で全面(DR-258 の材料は従来どおり)
    func testExactScrimStillFeedsSheetEvidence() {
        let screen = FTRect(x: 0, y: 0, width: 1080, height: 2220)
        XCTAssertTrue(ScrollStartCover.hasFullScreenTouchable(in: scrim(screen, screen: screen)))
    }

    /// 反例: 画面の一部だけの暗幕(3a の CMP 縦: 下半分だけ)・アプリバーの下から始まる本文・左右が大きく欠けた枠は全面でない
    func testPartialFramesAreNotFullScreen() {
        let screen = FTRect(x: 0, y: 0, width: 1080, height: 2220)
        XCTAssertFalse(covers(FTRect(x: 0, y: 1343, width: 1080, height: 877), screen))
        XCTAssertFalse(covers(FTRect(x: 0, y: 0, width: 1080, height: 1110), screen))
        XCTAssertFalse(covers(FTRect(x: 0, y: 231, width: 1080, height: 1945), screen))
        XCTAssertFalse(covers(FTRect(x: 150, y: 77, width: 780, height: 2099), screen))
        let tree = scrim(FTRect(x: 0, y: 1343, width: 1080, height: 877), screen: screen)
        XCTAssertFalse(ScrollStartCover.hasFullScreenTouchable(in: tree))
    }

    /// 四辺とも約7%(inset の上限 8% 以内)欠けても、面積が下限(0.8)に届かない枠は全面と数えない(面積 0.74)
    func testAFrameMissingAboutSevenPercentOnEverySideIsNotFullScreen() {
        let screen = FTRect(x: 0, y: 0, width: 1000, height: 1000)
        XCTAssertFalse(covers(FTRect(x: 70, y: 70, width: 860, height: 860), screen))
    }

    /// 厳密な全面(2px 以内)は従来どおり
    func testExactFullScreenStillCovers() {
        let screen = FTRect(x: 0, y: 0, width: 402, height: 874)
        XCTAssertTrue(covers(screen, screen))
        XCTAssertTrue(covers(FTRect(x: 0, y: 1, width: 402, height: 872), screen))
    }
}
