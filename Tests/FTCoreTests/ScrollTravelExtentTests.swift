import XCTest
@testable import FTCore

/// 探索の記録の `moved N of M` の M(表示だけ)
final class ScrollTravelExtentTests: XCTestCase {
    private let screen = FTRect(x: 0, y: 0, width: 1000, height: 2856)
    private let window = FTRect(x: 100, y: 400, width: 800, height: 2000)
    private let list = FTRect(x: 100, y: 500, width: 800, height: 1848)

    func testNamedContainerWins() {
        let named = FTRect(x: 0, y: 0, width: 1000, height: 1000)
        XCTAssertEqual(ScrollTravelExtent.shown(vertical: true, container: named, window: window, region: list, screen: screen), 1000)
    }

    func testListInsideAFloatingWindowIsMeasuredByTheList() {
        XCTAssertEqual(ScrollTravelExtent.shown(vertical: true, container: nil, window: window, region: list, screen: screen), 1848)
    }

    func testWithoutAWindowTheScreenIsTheBase() {
        XCTAssertEqual(ScrollTravelExtent.shown(vertical: true, container: nil, window: nil, region: list, screen: screen), 2856)
    }

    func testRegionOutsideTheWindowIsNotUsed() {
        let behind = FTRect(x: 0, y: 2500, width: 1000, height: 300)
        XCTAssertEqual(ScrollTravelExtent.shown(vertical: true, container: nil, window: window, region: behind, screen: screen), 2856)
    }
}
