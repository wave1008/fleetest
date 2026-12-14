// 全面の窓の Android のボトムシート(全面の押せる幕 + `dismiss` を申告する要素)を、送る前の覆いとして控える(`FrontModalWatch.cover`)。
// 全面の押せる要素だけでは控えない(地図面が反例)。固定コーパスで新しい発火が0であることも固定する
import XCTest
import FTTestSupport
@testable import FTCore

final class FrontModalWatchFullScreenSheetTests: XCTestCase {
    private let screen = FTRect(x: 0, y: 0, width: 1280, height: 2856)

    private func el(_ ref: Int, _ id: String, _ frame: FTRect, clickable: Bool = false, dismiss: Bool = false) -> ElementInfo {
        var e = ElementInfo(ref: ref, type: "other", identifier: id, label: id, value: nil, placeholder: nil, enabled: true, frame: frame, depth: 2)
        if clickable { e.clickable = true }
        if dismiss { e.stateActions = ["expand", "dismiss"] }
        return e
    }
    private func tree(_ elements: [ElementInfo]) -> SnapshotResponse {
        SnapshotResponse(sessionBundleID: "app", screen: screen, elements: elements, truncatedCount: 0)
    }
    private var scrim: ElementInfo { el(1, "touch_outside", screen, clickable: true) }
    private var sheet: ElementInfo { el(2, "design_bottom_sheet", FTRect(x: 0, y: 1800, width: 1280, height: 1056), dismiss: true) }
    private var behind: ElementInfo { el(3, "txt_sheet_result", FTRect(x: 0, y: 200, width: 1280, height: 100)) }

    func testFullScreenScrimWithDismissIsRetained() {
        let before = tree([scrim, sheet])
        let cover = FrontModalWatch.cover(before: before, isAndroid: true)
        XCTAssertNotNil(cover)
        XCTAssertTrue(cover?.describe.contains("full-screen touchable") == true, cover?.describe ?? "")
    }

    func testGoneWhenBothDisappearAndBehindReturns() {
        let before = tree([scrim, sheet])
        XCTAssertNotNil(FrontModalWatch.closed(before: before, after: tree([behind]), isAndroid: true))
    }

    func testNotGoneWhenScrimStays() {
        let before = tree([scrim, sheet])
        XCTAssertNil(FrontModalWatch.closed(before: before, after: tree([scrim, sheet]), isAndroid: true))
    }

    /// 反例: 全面の押せる要素だけ(地図面)は覆いと読まない
    func testFullScreenTouchableAloneIsNotACover() {
        XCTAssertNil(FrontModalWatch.cover(before: tree([scrim, behind]), isAndroid: true))
    }

    /// 反例: `dismiss` だけ(全面の押せる要素なし。スナックバー等)も控えない
    func testDismissAloneIsNotACover() {
        XCTAssertNil(FrontModalWatch.cover(before: tree([sheet, behind]), isAndroid: true))
    }

    /// 反例: 全面でも scrollable な要素は幕ではない
    func testScrollableFullScreenIsNotAScrim() {
        var list = scrim; list.scrollable = true
        XCTAssertNil(FrontModalWatch.cover(before: tree([list, sheet]), isAndroid: true))
    }

    func testIOSDoesNotUseTheScrim() {
        XCTAssertNil(FrontModalWatch.cover(before: tree([scrim, sheet]), isAndroid: false))
    }

    /// 固定コーパスの新しい発火は0(実アプリ・自前 SUT の全数。全面の押せる要素を持つ木に `dismiss` の申告は無い)
    func testCorpusHasNoNewFires() throws {
        let fires = try RealAppSnapshotCorpus.all()
            .filter { ScrollStartCover.dismissibleFullScreenScrim(in: $0.snapshot) != nil }.map(\.name)
        XCTAssertEqual(fires, [], "新しい発火は1件ずつ見て真陽性だと確かめてから基準を変える")
    }
}
