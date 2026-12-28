// in-app の ref の tap で、中心が切り取られた要素の見えている部分を押す点(FocusLanding.visibleTouchPoint)

import XCTest
@testable import FTCore

final class ClippedCentreVisiblePartTests: XCTestCase {

    private let window = CGRect(x: 0, y: 0, width: 375, height: 667)
    private let sheet = CGRect(x: 8, y: 317, width: 359, height: 341)

    func testTheVisiblePartOfAButtonCutAtTheSheetEdgeIsTouched() {
        let button = CGRect(x: 23, y: 649, width: 76, height: 19)
        XCTAssertEqual(FocusLanding.visibleTouchPoint(frame: button, clip: sheet, window: window),
                       CGPoint(x: 61, y: 653.5))
    }

    func testASliverOrNothingVisibleIsNotTouched() {
        XCTAssertNil(FocusLanding.visibleTouchPoint(frame: CGRect(x: 23, y: 651, width: 76, height: 19), clip: sheet, window: window))
        XCTAssertNil(FocusLanding.visibleTouchPoint(frame: CGRect(x: 23, y: 660, width: 76, height: 19), clip: sheet, window: window))
        XCTAssertNil(FocusLanding.visibleTouchPoint(frame: CGRect(x: 400, y: 400, width: 76, height: 19), clip: .infinite, window: window))
    }
}
