// 測る口の注記を利用者の注記欄(driverFallback)へ載せない振り分け

import XCTest
@testable import FTCore

final class BridgeMeasurementNoteTests: XCTestCase {
    func testMeasurementNotesStayInTheTrace() {
        XCTAssertTrue(BridgeMeasurementNote.isTraceOnly("in-app swipe moved: target UIScrollView (0,52 874x349) offset 0,0>0,280 content 874x2000"))
        XCTAssertTrue(BridgeMeasurementNote.isTraceOnly("in-app swipe moved nothing: target UIScrollView (0,52 874x349) offset 0,0>0,0 content 874x349"))
        XCTAssertTrue(BridgeMeasurementNote.isTraceOnly("in-app pressEnter: focused receiver FlutterTextInputView keyboardType=4"))
    }

    /// 端に着いているだけの払いは足跡だけ・どの一覧も動かせない払いは注記へ(書き出しは in-app ブリッジと同じ関数が組む)
    func testSwipeAtTheEndIsTraceOnlyButASwipeNothingTakesIsNot() {
        XCTAssertTrue(BridgeMeasurementNote.isTraceOnly(
            FTSwipeDirection.inAppSwipeWithoutRoomNote(ended: "UITableView id=list", candidates: "UITableView id=list")))
        let none = FTSwipeDirection.inAppSwipeWithoutRoomNote(ended: nil, candidates: "UIScrollView id=tags")
        XCTAssertFalse(BridgeMeasurementNote.isTraceOnly(none))
        XCTAssertTrue(none.contains("no scroll view takes this path") && none.contains("id=tags"), none)
    }

    /// in-app ブリッジは「端」を、逆の向きなら動く一覧があるかで決める(無ければ ended = nil)
    func testTheInAppBridgeJudgesTheEndByTheOppositeDirection() throws {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("InAppBridge/Sources/InAppBridge.swift")
        let source = try String(contentsOf: url, encoding: .utf8)
        XCTAssertTrue(source.contains("Self.target(scrollViews, direction: req.direction.inContentSpace(flipX: true, flipY: true),"))
        XCTAssertTrue(source.contains("ended: ended.map { Self.describeScrollView($0, in: window) }"))
        for (direction, opposite) in [(FTSwipeDirection.up, FTSwipeDirection.down), (.down, .up), (.left, .right), (.right, .left)] {
            XCTAssertEqual(direction.inContentSpace(flipX: true, flipY: true), opposite)
        }
    }

    func testOtherBridgeNotesReachTheNotes() {
        XCTAssertFalse(BridgeMeasurementNote.isTraceOnly("fell back to XCUITest"))
        XCTAssertFalse(BridgeMeasurementNote.isTraceOnly("in-app tap landed on a different element"))
        XCTAssertFalse(BridgeMeasurementNote.isTraceOnly("note: in-app swipe moved"), "書き出しの一致だけ")
    }
}
