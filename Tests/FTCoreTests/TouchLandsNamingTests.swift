import XCTest
@testable import FTCore

/// 撃つ前の当たり判定の断りが失敗文で名指す要素の選び方(断るかどうかは `touchLandsOnUnrelatedElement` のまま)
final class TouchLandsNamingTests: XCTestCase {
    private func el(_ ref: Int, _ id: String, _ x: Double, _ y: Double, _ w: Double, _ h: Double) -> ElementInfo {
        ElementInfo(ref: ref, type: "other", identifier: id, label: nil, value: nil, placeholder: nil, enabled: true,
                    frame: FTRect(x: x, y: y, width: w, height: h), depth: 1)
    }

    private let centre = (x: 437.0, y: 70.7)

    func testPrefersTheReachedElementWhoseFrameContainsTheCentre() {
        let back = el(2, "BackButton", 38, 24, 44, 44)
        let bar = el(3, "navigationBar", 0, 24, 874, 54)
        let answer = TouchLandsResponse(receiver: nil, lands: [2, 3], unresolved: [])
        let asked = [back, bar]
        // 断りの根拠は中心を含まない BackButton のまま
        XCTAssertEqual(TapTargetGeometry.touchLandsOnUnrelatedElement(answer, target: 1, centre: centre, asked: asked)?.ref, 2)
        let named = TapTargetGeometry.landedNameTarget(answer, asked: asked, centre: centre, decided: back)
        XCTAssertEqual(named.identifier, "navigationBar")
    }

    func testFallsBackToTheDecidedElementWhenNoReachedFrameContainsTheCentre() {
        let grabber = el(2, "grabber", 100, 10, 51, 3)
        let bar = el(3, "navigationBar", 0, 24, 874, 54)
        let answer = TouchLandsResponse(receiver: nil, lands: [2], unresolved: [])
        let named = TapTargetGeometry.landedNameTarget(answer, asked: [grabber, bar], centre: centre, decided: grabber)
        XCTAssertEqual(named.identifier, "grabber", "届いていない相手(bar)は名指さない")
        XCTAssertEqual(TapTargetGeometry.landedNameTarget(nil, asked: [bar], centre: centre, decided: grabber).identifier, "grabber")
    }
}
