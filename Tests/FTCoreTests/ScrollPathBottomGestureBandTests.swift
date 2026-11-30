// スクロールの払いの始点が Android の下端のジェスチャ帯の中なら、帯の外へ寄せる(寄せられなければ撃たない)。
// 破ると: 画面の縁にかかった横の棚(Pixel 3a の帯 2132〜・E2EY-CMP の `#shelf_6` の中心 2173)を払うたびにアプリが切り替わる

import XCTest
@testable import FTCore

final class ScrollPathBottomGestureBandTests: XCTestCase {
    private let screen = FTRect(x: 0, y: 0, width: 1080, height: 2220)
    private let band = 88.0

    func testHorizontalSwipeInsideTheBandMovesToTheVisiblePartAboveIt() {
        let shelf = FTRect(x: 0, y: 2126, width: 1080, height: 94)
        let path = FTSwipePath(fromX: 918, fromY: 2173, toX: 162, toY: 2173, region: shelf)
        let cleared = ScrollGeometry.clearingBottomGestureBand(path: path, frame: path.region!, screen: screen, bottom: band)
        XCTAssertTrue(cleared.moved)
        XCTAssertEqual(cleared.path?.fromY, 2129)
        XCTAssertEqual(cleared.path?.toY, 2129)
        XCTAssertEqual(cleared.path?.fromX, 918)
    }

    func testFrameEntirelyInsideTheBandIsNotSwiped() {
        let shelf = FTRect(x: 0, y: 2140, width: 1080, height: 80)
        let path = FTSwipePath(fromX: 918, fromY: 2180, toX: 162, toY: 2180, region: shelf)
        let cleared = ScrollGeometry.clearingBottomGestureBand(path: path, frame: path.region!, screen: screen, bottom: band)
        XCTAssertTrue(cleared.moved)
        XCTAssertNil(cleared.path)
    }

    func testVerticalSwipeStartingInTheBandStartsJustAboveIt() {
        let path = FTSwipePath(fromX: 540, fromY: 2180, toX: 540, toY: 400, region: screen)
        let cleared = ScrollGeometry.clearingBottomGestureBand(path: path, frame: path.region!, screen: screen, bottom: band)
        XCTAssertEqual(cleared.path?.fromY, 2131)
        XCTAssertEqual(cleared.path?.toY, 400)
    }

    func testSwipeAboveTheBandIsUntouched() {
        let path = FTSwipePath(fromX: 918, fromY: 1500, toX: 162, toY: 1500, region: screen)
        let cleared = ScrollGeometry.clearingBottomGestureBand(path: path, frame: path.region!, screen: screen, bottom: band)
        XCTAssertFalse(cleared.moved)
        XCTAssertEqual(cleared.path, path)
    }
}

extension ScrollPathBottomGestureBandTests {
    /// flick の払いは region を載せない = 枠は呼び手が渡す。画面全体の帯の上へ動かすと枠の外を払う
    func testFrameIsTakenFromTheCallerNotFromTheRegion() {
        let shelf = FTRect(x: 0, y: 2126, width: 1080, height: 94)
        let path = FTSwipePath(fromX: 918, fromY: 2173, toX: 162, toY: 2173)
        let cleared = ScrollGeometry.clearingBottomGestureBand(path: path, frame: shelf, screen: screen, bottom: band)
        XCTAssertEqual(cleared.path?.fromY, 2129)
    }
}
