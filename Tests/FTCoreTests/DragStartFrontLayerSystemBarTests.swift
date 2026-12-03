// 層の下端が「viewport の下端に届く」を、下端のシステムバー(ナビゲーションバー・ジェスチャ帯)を除いた帯で見る。
// 破ると: 横向きの Android でバーの分だけ画面の下端に届かないミニプレーヤーが窓から外れず、払いの始点がその上に落ちてシートを伸ばす
import XCTest
@testable import FTCore

final class DragStartFrontLayerSystemBarTests: XCTestCase {
    private func el(_ ref: Int, _ id: String, _ frame: FTRect, z: Int, depth: Int, scrollable: Bool? = nil) -> ElementInfo {
        var e = ElementInfo(ref: ref, type: "other", identifier: id, label: nil, value: nil, placeholder: nil, enabled: true,
                            frame: frame, depth: depth, scrollable: scrollable, z: z)
        e.keptDepth = depth
        return e
    }

    private let density = 2.625

    /// 横向き 2856x1280・バー 72px。list_main の下に、バーの分(72)だけ画面の下端に届かないミニプレーヤー
    private func landscape() -> (screen: FTRect, elements: [ElementInfo]) {
        (FTRect(x: 0, y: 0, width: 2856, height: 1280), [
            el(1, "list_main", FTRect(x: 156, y: 486, width: 2700, height: 722), z: 16, depth: 1, scrollable: true),
            el(2, "mini_player", FTRect(x: 156, y: 1016, width: 2700, height: 192), z: 23, depth: 1),
        ])
    }

    func testLandscapeAndroidCutsTheLayerThatStopsAtTheNavigationBar() {
        let (screen, elements) = landscape()
        let band = DragStartFrontLayer.bottomSystemBand(of: screen, screen: screen, isAndroid: true, pointScale: density)
        XCTAssertGreaterThanOrEqual(band, 72)
        let cut = DragStartFrontLayer.visibleViewport(screen, target: elements[0], in: elements, paintOrderIsReal: true, systemBottomBand: band)
        XCTAssertEqual(cut.y + cut.height, 1016, "ミニプレーヤーの上端で切る")
    }

    func testWithoutTheBandTheLayerShortOfTheBottomIsNotCut() {
        let (screen, elements) = landscape()
        let cut = DragStartFrontLayer.visibleViewport(screen, target: elements[0], in: elements, paintOrderIsReal: true)
        XCTAssertEqual(cut, screen, "従来の判定(帯 0)では下端に届かない層は外れない")
    }

    func testIOSHasNoSystemBand() {
        let (screen, _) = landscape()
        XCTAssertEqual(DragStartFrontLayer.bottomSystemBand(of: screen, screen: screen, isAndroid: false, pointScale: 3), 0)
    }

    func testPortraitAndroidAlsoCutsAndAViewportAboveTheBarHasNoBand() {
        let screen = FTRect(x: 0, y: 0, width: 1080, height: 2400)
        let elements = [
            el(1, "list_main", FTRect(x: 0, y: 200, width: 1080, height: 2100), z: 16, depth: 1, scrollable: true),
            el(2, "mini_player", FTRect(x: 0, y: 2100, width: 1080, height: 200), z: 23, depth: 1),   // 下端 2300 = バーの 100px 上
        ]
        let band = DragStartFrontLayer.bottomSystemBand(of: screen, screen: screen, isAndroid: true, pointScale: density)
        XCTAssertGreaterThanOrEqual(band, 100)
        XCTAssertEqual(DragStartFrontLayer.visibleViewport(screen, target: elements[0], in: elements, paintOrderIsReal: true,
                                                           systemBottomBand: band).height, 2100)
        let above = FTRect(x: 0, y: 200, width: 1080, height: 1000)
        XCTAssertEqual(DragStartFrontLayer.bottomSystemBand(of: above, screen: screen, isAndroid: true, pointScale: density), 0)
    }

    func testLayerFarAboveTheBarIsNotCut() {
        let (screen, _) = landscape()
        let elements = [
            el(1, "list_main", FTRect(x: 156, y: 486, width: 2700, height: 722), z: 16, depth: 1, scrollable: true),
            el(2, "banner", FTRect(x: 156, y: 700, width: 2700, height: 200), z: 23, depth: 1),   // 下端 900。バーから遠い
        ]
        let band = DragStartFrontLayer.bottomSystemBand(of: screen, screen: screen, isAndroid: true, pointScale: density)
        XCTAssertEqual(DragStartFrontLayer.visibleViewport(screen, target: elements[0], in: elements, paintOrderIsReal: true,
                                                           systemBottomBand: band), screen)
    }
}
