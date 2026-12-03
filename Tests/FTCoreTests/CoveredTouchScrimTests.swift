// 対象を丸ごと包む全面の暗幕(塗り順が本物の木で対象より手前)を覆いに数える。破ると、残った片の中心が暗幕の上に落ち、
// 暗幕を押してドロワーが閉じるのに ✅ になる
import XCTest
@testable import FTCore

final class CoveredTouchScrimTests: XCTestCase {
    private let screen = FTRect(x: 0, y: 0, width: 1280, height: 2532)

    private func el(_ ref: Int, _ type: String, _ id: String, _ r: FTRect, z: Int?, depth: Int = 2) -> ElementInfo {
        ElementInfo(ref: ref, type: type, identifier: id, label: id, value: nil, placeholder: nil, enabled: true,
                    frame: r, depth: depth, z: z)
    }

    /// 対象(z26)の中心をドロワーの項目(z32)が覆い、全面の暗幕(z28)が対象を包んで手前にある
    private func tree(scrimZ: Int?) -> (ElementInfo, [ElementInfo]) {
        let target = el(2, "staticText", "txt_drawer_state", FTRect(x: 400, y: 600, width: 600, height: 80), z: scrimZ == nil ? nil : 26)
        let scrim = el(3, "button", "Close drawer", FTRect(x: 0, y: 324, width: 1280, height: 2532), z: scrimZ)
        let item = el(4, "button", "drawer_item_inbox", FTRect(x: 0, y: 580, width: 900, height: 120), z: scrimZ == nil ? nil : 32)
        return (target, [target, scrim, item])
    }

    func testFullScreenScrimInFrontIsSubtractedWhenPaintOrderIsReal() {
        let (target, elements) = tree(scrimZ: 28)
        let r = TapTargetGeometry.coveredTouch(for: target, in: elements, screen: screen, inferring: true, scale: 1, zIsPaintOrder: true)
        guard case .tooThin(_, _, let over)? = r else { return XCTFail("暗幕とドロワーが全部覆うので撃たない: \(String(describing: r))") }
        XCTAssertEqual(over.identifier, "drawer_item_inbox")
    }

    func testWrapperBehindTheTargetIsStillNotACover() {
        let (target, elements) = tree(scrimZ: 20)   // 包む相手が対象より奥 = 入れ物
        if case .tooThin? = TapTargetGeometry.coveredTouch(for: target, in: elements, screen: screen, inferring: true, scale: 1, zIsPaintOrder: true) {
            // ドロワーの項目の外(x>900)が残る = 見えている部分を押す
            XCTFail("奥の入れ物は引かない")
        }
    }

    func testWithoutPaintOrderTheEnclosingRelationStaysAWrapper() {
        let (target, elements) = tree(scrimZ: nil)
        if case .tooThin? = TapTargetGeometry.coveredTouch(for: target, in: elements, screen: screen, inferring: true, scale: 1, zIsPaintOrder: false) {
            XCTFail("塗り順でない木では包む相手を引かない(従来どおり)")
        }
    }
}
