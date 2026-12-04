// 枠なしの探索の払い(Android のブリッジ既定の始点)が、比べている背面の一覧ではなく半分に開いたシートの一覧の上から始まるなら、
// 背面の一覧の見えている上の部分から払う。破ると: シートの一覧だけが送られ、その末尾で「端に着いた」と読んで赤(E2EY-Flutter の Pixel 3a・4a)

import XCTest
@testable import FTCore

final class UnframedSwipeAvoidsOtherScrollableTests: XCTestCase {
    private let screen = FTRect(x: 0, y: 0, width: 1080, height: 2220)

    private func el(_ ref: Int, _ id: String?, _ y: Double, _ h: Double, depth: Int, scrollable: Bool? = nil,
                    scrollActions: [String]? = nil) -> ElementInfo {
        ElementInfo(ref: ref, type: "view", identifier: id, label: nil, value: nil, placeholder: nil, enabled: true,
                    frame: FTRect(x: 0, y: y, width: 1080, height: h), depth: depth, scrollable: scrollable,
                    scrollActions: scrollActions)
    }

    /// Pixel 3a の実測の枠: 背面 `scrollView (0,385 1080x1791)`・シートの一覧 `#list_queue (0,1281 1080x895)`。シートの見出しは 1180 から
    private func halfSheet(sheetList: Bool = true, shelfAtStart: Bool = false, nestedListAtStart: Bool = false) -> SnapshotResponse {
        var elements = [el(1, nil, 385, 1791, depth: 1, scrollable: true)]
        for i in 0..<12 { elements.append(el(2 + i, "row_main_\(i)", 385 + Double(i) * 150, 140, depth: 2)) }
        if nestedListAtStart { elements.append(el(15, "nested_list", 1450, 300, depth: 2, scrollable: true)) }
        if shelfAtStart {
            elements.append(el(20, "shelf", 1500, 200, depth: 2, scrollable: true, scrollActions: ["left", "right"]))
        }
        elements.append(el(30, "sheet", 1180, 996, depth: 1))
        elements.append(el(31, "txt_mini_title", 1180, 100, depth: 2))
        if sheetList { elements.append(el(32, "list_queue", 1281, 895, depth: 2, scrollable: true)) }
        return SnapshotResponse(sessionBundleID: nil, screen: screen, elements: elements, truncatedCount: 0,
                                keyboardShown: false, keyboardFrame: nil)
    }

    private func sut() -> StepExecutor {
        StepExecutor(driver: FakeAppDriver(name: "primary", log: CallLog(), snapshotElements: []), typeDriver: nil, isAndroid: true, tunables: RunTunables())
    }

    private var step: FlowStep {
        var step = FlowStep(action: "tap")
        step.direction = FTSwipeDirection.up.rawValue
        return step
    }

    func testSwipeStartsAboveTheSheetInsideTheComparedList() throws {
        let path = try XCTUnwrap(sut().unframedSwipeAvoidingOtherScrollable(step: step, intent: .search, in: halfSheet()))
        XCTAssertGreaterThan(path.fromY, 385)
        XCTAssertLessThan(path.fromY, 1180, "\(path)")
        XCTAssertLessThan(path.toY, path.fromY)
    }

    func testWithoutAnotherListUnderTheDefaultStartTheBridgeDefaultStays() {
        XCTAssertNil(sut().unframedSwipeAvoidingOtherScrollable(step: step, intent: .search, in: halfSheet(sheetList: false)))
    }

    func testAHorizontalShelfUnderTheStartIsNotAnotherList() {
        XCTAssertNil(sut().unframedSwipeAvoidingOtherScrollable(step: step, intent: .search,
                                                                in: halfSheet(sheetList: false, shelfAtStart: true)))
    }

    /// 比べる一覧の中の縦に送れる子(入れ子の一覧・複数行の欄)は別の一覧ではない
    func testAVerticalChildOfTheComparedListIsNotAnotherList() {
        XCTAssertNil(sut().unframedSwipeAvoidingOtherScrollable(step: step, intent: .search,
                                                                in: halfSheet(sheetList: false, nestedListAtStart: true)))
    }

    func testIOSIsLeftAlone() {
        let ios = StepExecutor(driver: FakeAppDriver(name: "primary", log: CallLog(), snapshotElements: []), typeDriver: nil, isAndroid: false, tunables: RunTunables())
        XCTAssertNil(ios.unframedSwipeAvoidingOtherScrollable(step: step, intent: .search, in: halfSheet()))
    }
}
