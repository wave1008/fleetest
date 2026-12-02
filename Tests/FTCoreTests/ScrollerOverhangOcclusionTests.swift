import XCTest
@testable import FTCore

/// 自分のスクロール容器から少しだけはみ出した対象は、容器の中に描かれる部分で「包むか・内側の入れ物か」を見る。
/// 座標は Apple マップの地図モードの実測(ボタンが #MapStylePicker から右へ 2pt・上へ 1pt はみ出し、台を囲む #Toolbar を覆いと名指しした。
/// タップは届いて checked になった)
final class ScrollerOverhangOcclusionTests: XCTestCase {
    private let screen = FTRect(x: 0, y: 0, width: 402, height: 874)

    private func node(_ ref: Int, _ type: String, _ id: String?, _ label: String?, depth: Int, scroll: Bool = false,
                      _ x: Double, _ y: Double, _ w: Double, _ h: Double) -> ElementInfo {
        var e = ElementInfo(ref: ref, type: type, identifier: id, label: label, value: nil, placeholder: nil,
                            enabled: true, frame: FTRect(x: x, y: y, width: w, height: h), depth: depth)
        if scroll { e.scrollable = true }
        return e
    }

    private var mapModes: (button: ElementInfo, elements: [ElementInfo]) {
        let header = node(43, "scrollView", "MapModesHeader", nil, depth: 2, scroll: true, 8, 641, 386, 240)
        let picker = node(44, "scrollView", "MapStylePicker", nil, depth: 3, scroll: true, 8, 709, 386, 153)
        let button = node(58, "button", nil, "航空写真", depth: 4, 278, 708, 118, 106)
        let sibling = node(57, "button", nil, "地図", depth: 4, 20, 709, 118, 106)
        let toolbar = node(63, "toolbar", "Toolbar", "ツールバー", depth: 1, 8, 641, 386, 224)
        return (button, [header, picker, sibling, button, toolbar])
    }

    func testToolbarHoldingTheButtonsScrollerIsNotAnOccluder() {
        let (button, elements) = mapModes
        XCTAssertNil(OcclusionGeometry.occluder(of: button, in: elements, screen: screen))
    }

    func testDrawnPartIsTheFrameClippedByTheNearestScroller() {
        let (button, elements) = mapModes
        let drawn = OcclusionGeometry.drawnWithinOwnScroller(button, in: elements, paintOrderIsReal: false).frame
        XCTAssertEqual(drawn, FTRect(x: 278, y: 709, width: 116, height: 105))
    }

    /// 本物の覆い: 一覧の行に下のバーが掛かる形(バーは行の容器を囲まない)は今までどおり覆い
    func testBottomBarOverAListRowStillCovers() {
        let list = node(10, "scrollView", "List", nil, depth: 2, scroll: true, 0, 100, 402, 774)
        let row = node(11, "button", "Row", "行", depth: 3, 0, 800, 402, 44)
        let bar = node(20, "tabBar", "TabBar", "タブバー", depth: 1, 0, 790, 402, 84)
        XCTAssertEqual(OcclusionGeometry.occluder(of: row, in: [list, row, bar], screen: screen)?.ref, 20)
    }

    /// 大半が容器の外へ出た行(細い帯だけ描かれる)は切らない = 帯の中の背景を内側の入れ物に数えない
    func testMostlyScrolledOutRowIsNotClipped() {
        let list = node(10, "scrollView", "List", nil, depth: 2, scroll: true, 0, 100, 402, 700)
        let row = node(11, "button", "Row", "行", depth: 3, 0, 790, 402, 50)
        XCTAssertEqual(OcclusionGeometry.drawnWithinOwnScroller(row, in: [list, row], paintOrderIsReal: false).frame, row.frame)
    }

    /// 深さだけで復元した偽の祖先(容器の中にその深さの兄弟が1つも居ない = 間引きで繋がっただけ)では切らない
    func testUnconfirmedScrollerAncestorIsNotUsedForClipping() {
        let picker = node(44, "scrollView", "MapStylePicker", nil, depth: 3, scroll: true, 8, 709, 386, 153)
        let button = node(58, "button", nil, "航空写真", depth: 4, 278, 708, 118, 106)
        // button だけでは picker の中の d4 の兄弟が1つ(自分)= 裏が取れない
        XCTAssertEqual(OcclusionGeometry.drawnWithinOwnScroller(button, in: [picker, button], paintOrderIsReal: false).frame, button.frame)
    }

    func testThresholdIsPinned() {
        XCTAssertEqual(OcclusionGeometry.drawnShareForClipping, 0.5)
    }
}
