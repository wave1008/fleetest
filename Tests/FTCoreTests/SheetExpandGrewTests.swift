// シートを広げるドラッグの後に一覧が伸びたかは、前後とも画面と重なる部分で比べる。
// 破ると: 画面の下へはみ出した一覧(E2EY-RN の半分のシートの #list_queue 568..1176)が広がらなくても「伸びた」になり、
// 失敗文が事実と違う「the sheet was expanded by a drag」を言う

import XCTest
@testable import FTCore

final class SheetExpandGrewTests: XCTestCase {
    private let screen = FTRect(x: 0, y: 0, width: 402, height: 874)
    private let visibleBefore = FTRect(x: 0, y: 568, width: 402, height: 306)

    func testListOverflowingTheScreenThatDidNotMoveDidNotGrow() {
        XCTAssertFalse(SheetGeometry.sheetExpandGrew(before: visibleBefore, after: FTRect(x: 0, y: 568, width: 402, height: 608),
                                                    screen: screen))
    }

    func testListThatMovedUpGrew() {
        XCTAssertTrue(SheetGeometry.sheetExpandGrew(before: visibleBefore, after: FTRect(x: 0, y: 168, width: 402, height: 900),
                                                   screen: screen))
    }
}
