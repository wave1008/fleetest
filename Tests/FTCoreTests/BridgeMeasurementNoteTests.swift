// 測る口の注記を利用者の注記欄(driverFallback)へ載せない振り分け

import XCTest
@testable import FTCore

final class BridgeMeasurementNoteTests: XCTestCase {
    func testMeasurementNotesStayInTheTrace() {
        XCTAssertTrue(BridgeMeasurementNote.isTraceOnly("in-app swipe moved: target UIScrollView (0,52 874x349) offset 0,0>0,280 content 874x2000"))
        XCTAssertTrue(BridgeMeasurementNote.isTraceOnly("in-app swipe moved nothing: target UIScrollView (0,52 874x349) offset 0,0>0,0 content 874x349"))
        XCTAssertTrue(BridgeMeasurementNote.isTraceOnly("in-app pressEnter: focused receiver FlutterTextInputView keyboardType=4"))
    }

    func testOtherBridgeNotesReachTheNotes() {
        XCTAssertFalse(BridgeMeasurementNote.isTraceOnly("fell back to XCUITest"))
        XCTAssertFalse(BridgeMeasurementNote.isTraceOnly("in-app tap landed on a different element"))
        XCTAssertFalse(BridgeMeasurementNote.isTraceOnly("note: in-app swipe moved"), "書き出しの一致だけ")
    }
}
