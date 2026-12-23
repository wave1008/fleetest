// 枠を書かない横の探索の払いが画面ごと替えた(戻る身振りになった)ら止めて赤にする。ページ送りは止めない。

import XCTest
@testable import FTCore

final class HorizontalSwipeBackTests: XCTestCase {
    private func element(_ ref: Int, _ type: String, id: String? = nil, label: String? = nil, frame: FTRect) -> ElementInfo {
        ElementInfo(ref: ref, type: type, identifier: id, label: label, value: nil, placeholder: nil,
                    enabled: true, frame: frame, depth: 1)
    }

    private func screen(title: String, content: [String]) -> [ElementInfo] {
        [element(1, "navigationBar", id: title, frame: FTRect(x: 0, y: 62, width: 390, height: 54)),
         element(2, "staticText", id: "txt_screen_title", label: title, frame: FTRect(x: 100, y: 75, width: 190, height: 17))]
            + content.enumerated().map { index, id in
                element(10 + index, "button", id: id, label: id, frame: FTRect(x: 20, y: 200 + Double(index) * 60, width: 300, height: 44))
            }
    }

    private func run(_ trees: [[ElementInfo]], step: FlowStep) async -> (StepOutcome, Int) {
        let driver = FakeAppDriver(name: "primary", log: CallLog(), snapshotElements: trees)
        driver.advancesOnSends = true
        let outcome = await StepExecutor(driver: driver, isAndroid: false, tunables: RunTunables(defaultTimeout: 0.2)).execute(step)
        return (outcome, driver.swipeDirections.count)
    }

    private func absence(finger: String = "right") -> FlowStep {
        FlowStep(assert: "notExists", locator: FlowLocator(id: "no_such"), direction: finger, maxSwipes: 4)
    }

    private func reason(_ outcome: StepOutcome) -> String {
        if case .failed(let reason) = outcome.status { return reason }
        return ""
    }

    func testAbsenceSearchStopsWhenTheSwipeWentBack() async {
        let (outcome, swipes) = await run([screen(title: "Stepper", content: ["btn_plus"]),
                                           screen(title: "Home", content: ["nav_pager"])], step: absence())
        XCTAssertTrue(reason(outcome).contains("the swipe changed the screen"), "\(outcome.status)")
        XCTAssertTrue(reason(outcome).contains("absence not verified: "), reason(outcome))
        XCTAssertEqual(swipes, 1, "画面が替わった後に払いを続けた")
    }

    func testPagingUnderTheSameBarKeepsSearching() async {
        let (outcome, _) = await run([screen(title: "Pager", content: ["page_1"]),
                                      screen(title: "Pager", content: ["page_2"])], step: absence())
        XCTAssertFalse(reason(outcome).contains("the swipe changed the screen"), "\(outcome.status)")
    }

    func testPagingThatRetitlesTheBarButKeepsItsControlsKeepsSearching() async {
        let (outcome, _) = await run([screen(title: "Page 1", content: ["btn_next", "page_1"]),
                                      screen(title: "Page 2", content: ["btn_next", "page_2"])], step: absence())
        XCTAssertFalse(reason(outcome).contains("the swipe changed the screen"), "\(outcome.status)")
    }

    /// 先へ送る向き(指が左)は戻る身振りにならない。題も中身もページごとに替わるページャを止めない
    func testPagingForwardThatReplacesEverythingKeepsSearching() async {
        let (outcome, _) = await run([screen(title: "Page 1", content: ["page_1"]),
                                      screen(title: "Page 2", content: ["page_2"])], step: absence(finger: "left"))
        XCTAssertFalse(reason(outcome).contains("the swipe changed the screen"), "\(outcome.status)")
    }

    func testScreensWithoutANavigationBarAreNotJudged() {
        func snapshot(_ elements: [ElementInfo]) -> SnapshotResponse {
            SnapshotResponse(sessionBundleID: nil, screen: FTRect(x: 0, y: 0, width: 390, height: 844),
                             elements: elements, truncatedCount: 0)
        }
        // バーと題(両画面で同じ id)を外し、共通の id を残さない = 断る理由が「バーが無い」だけの形
        let before = snapshot(Array(screen(title: "A", content: ["a"]).dropFirst(2)))
        let after = snapshot(Array(screen(title: "B", content: ["b"]).dropFirst(2)))
        XCTAssertFalse(ScrollSearchVerdict.horizontalSwipeReplacedScreen(before: before, after: after))
    }
}
