// 半分に開いたシートの一覧を避けて後ろの一覧だけを払い、本数を使い切った探索の失敗文が、送っていない手前の一覧を名指す。
// 木は横向きの E2EY-Flutter(Android)の `#nav_player` の実測

import XCTest
@testable import FTCore

final class UnsentFrontListTests: XCTestCase {
    private func el(_ ref: Int, _ type: String, _ id: String?, _ y: Double, _ h: Double, depth: Int, scrollable: Bool? = nil) -> ElementInfo {
        ElementInfo(ref: ref, type: type, identifier: id, label: nil, value: nil, placeholder: nil, enabled: true,
                    frame: FTRect(x: 156, y: y, width: 2700, height: h), depth: depth, scrollable: scrollable)
    }

    /// 後ろの一覧(40 行)を `offset` 送った木
    private func tree(offset: Double, sheetList: Bool) -> [ElementInfo] {
        var elements = [el(1, "scrollView", nil, 492, 788, depth: 1, scrollable: true)]
        for n in 0..<40 {
            let top = max(492, 492 + Double(n) * 168 - offset), bottom = min(1280, 492 + Double(n + 1) * 168 - offset)
            if bottom > top { elements.append(el(10 + n, "button", String(format: "row_main_%02d", n), top, bottom - top, depth: 2)) }
        }
        elements.append(el(60, "other", "list_queue", 886, 394, depth: 1))
        if sheetList { elements.append(el(61, "scrollView", nil, 886, 394, depth: 2, scrollable: true)) }
        elements += [el(62, "button", "queue_row_00", 1078, 168, depth: 3), el(63, "button", "queue_row_01", 1246, 34, depth: 3)]
        return elements
    }

    private func search(sheetList: Bool) async throws -> (FlowStep, ScrollSearchResult) {
        let driver = FakeAppDriver(name: "primary", log: CallLog(), snapshotElements: (0..<20).map { tree(offset: Double($0) * 246, sheetList: sheetList) })
        driver.screenOverride = FTRect(x: 0, y: 0, width: 2856, height: 1280)
        driver.advancesOnSends = true
        let executor = StepExecutor(driver: driver, isAndroid: true, tunables: RunTunables())
        let step = FlowStep(action: "tap", locator: FlowLocator(id: "queue_row_09"), direction: "up", maxSwipes: 3)
        var phase = StepExecutor.PhaseAccumulator()
        return (step, try await executor.runScrollSearch(step: step, phase: &phase))
    }

    func testTheFailureNamesTheListThatWasNotScrolled() async throws {
        let (step, result) = try await search(sheetList: true)
        XCTAssertFalse(result.found)
        XCTAssertEqual(result.unsentFrontList?.selector, "#list_queue")
        let text = StepExecutor.scrollNotFoundMessage(step, result, defaultMaxSwipes: 8)
        XCTAssertTrue(text.contains("scrolled only the list behind #list_queue at (156,886 2700x394)"), text)
        XCTAssertTrue(text.contains("wrap the step in withScrollDown(scrollFrame: \"#list_queue\") { }"), text)
        XCTAssertTrue(text.contains("Raise maxSwipes (now 3)"), "後ろの一覧に居る場合の案内も残す: \(text)")
    }

    func testNothingIsNamedWithoutAListInFront() async throws {
        let (step, result) = try await search(sheetList: false)
        XCTAssertNil(result.unsentFrontList)
        XCTAssertFalse(StepExecutor.scrollNotFoundMessage(step, result, defaultMaxSwipes: 8).contains("scrolled only the list behind"))
    }

    func testScrollToTakesTheArgumentAndAnUnnamedListGetsNoRemedy() {
        let plain = SnapshotResponse(sessionBundleID: nil, screen: FTRect(x: 0, y: 0, width: 2856, height: 1280),
                                     elements: tree(offset: 0, sheetList: true), truncatedCount: 0)
        let list = plain.elements.first { $0.ref == 61 }!
        func remedy(_ snapshot: SnapshotResponse) -> String {
            var r = ScrollSearchResult(found: false, fallback: nil, viaXCUITest: false, hintJumps: 0, swipes: 3)
            r.exhaustedWhileMoving = true
            r.unsentFrontList = UnsentFrontList(list, in: snapshot)
            var stopped = "", remedy = "Raise maxSwipes."
            UnsentFrontList.add(r, step: FlowStep(action: "scrollTo"), finger: .up, stopped: &stopped, remedy: &remedy)
            XCTAssertTrue(stopped.contains("(156,886 2700x394)"), stopped)
            return remedy
        }
        XCTAssertEqual(remedy(plain), "If the element is inside #list_queue, pass scrollFrame: \"#list_queue\".\nRaise maxSwipes.")
        var unnamed = plain
        unnamed.elements.removeAll { $0.ref == 60 }
        XCTAssertEqual(remedy(unnamed), "Raise maxSwipes.")
    }
}
