// 横に抜く空打ちは、行の幅が広くても短い距離で抜く。行の中心から外まで引くと(横向きの幅 750pt の行で 379pt)、
// 縦の一覧を載せた横のページャが隣のページへ替わる(`EmptyDragGeometry.sidewaysTravelThatTurnsPagesPt`)
import XCTest
@testable import FTCore

final class EmptyDragSidewaysTravelTests: XCTestCase {
    private let screen = FTRect(x: 0, y: 0, width: 874, height: 402)

    private func el(_ ref: Int, _ type: String, _ f: FTRect) -> ElementInfo {
        ElementInfo(ref: ref, type: type, identifier: "e\(ref)", label: nil, value: nil, placeholder: nil, enabled: true, frame: f, depth: 1)
    }
    private func stroke(_ element: ElementInfo, with others: [ElementInfo] = [])
        throws -> (from: (x: Double, y: Double), to: (x: Double, y: Double)) {
        try XCTUnwrap(EmptyDragGeometry.emptyDragStroke(of: element, x: element.frame.centerX, y: element.frame.centerY,
                                                        searching: "up", in: [element] + others, screen: screen))
    }

    func testAWideRowIsLeftByAShortDragStartingInsideIt() throws {
        let row = el(1, "button", FTRect(x: 62, y: 200, width: 750, height: 48))
        let made = try stroke(row)
        XCTAssertEqual(made.from.x, 790)
        XCTAssertEqual(made.to.x, 816)
        XCTAssertEqual(made.from.y, made.to.y)
        XCTAssertTrue(row.frame.containsClosed(x: made.from.x, y: made.from.y), "行の中から始める = 押し始めは対象が受ける")
    }

    func testARowTouchingTheRightEdgeIsLeftOnTheLeft() throws {
        let made = try stroke(el(1, "button", FTRect(x: 62, y: 200, width: 812, height: 48)))
        XCTAssertEqual(made.from.x, 84)
        XCTAssertEqual(made.to.x, 58)
    }

    /// 縁の近くに値の部品・手前の要素があれば、そこから引かない(元の始点)
    func testTheStartStaysWhenTheEdgeHoldsAnotherControl() throws {
        let row = el(1, "button", FTRect(x: 62, y: 200, width: 750, height: 48))
        for type in ["switch", "slider", "button"] {
            let made = try stroke(row, with: [el(2, type, FTRect(x: 750, y: 204, width: 56, height: 40))])
            XCTAssertEqual(made.from.x, 437, type)
        }
    }

    func testValuesArePinned() {
        XCTAssertEqual(EmptyDragGeometry.sidewaysShortTravelPt, 26)
        XCTAssertEqual(EmptyDragGeometry.sidewaysTravelThatTurnsPagesPt, 46)
        XCTAssertGreaterThan(EmptyDragGeometry.sidewaysShortTravelPt, EmptyDragGeometry.emptyDragMinAlongAxisTravelPt)
    }
}
