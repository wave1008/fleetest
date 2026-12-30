// ページが末尾に着いているのに「まだ動いている・maxSwipes を増やせ」と言わない。ページの中のまだ送れる一覧を名指す

import XCTest
@testable import FTCore

final class EndedPageWordingTests: XCTestCase {
    private func message(_ areas: [String]?, action: String = "scrollTo") -> String {
        var result = ScrollSearchResult(found: false, fallback: nil, viaXCUITest: false, hintJumps: 0, swipes: 8)
        result.endedPageInnerAreas = areas
        result.exhaustedWhileMoving = areas == nil
        let step = FlowStep(action: action, locator: FlowLocator(id: "missing"), direction: "up", maxSwipes: 8)
        return StepExecutor.scrollNotFoundMessage(step, result, defaultMaxSwipes: 8)
    }

    func testAnEndedPageNamesTheAreaInside() {
        let text = message(["#list"])
        XCTAssertTrue(text.contains("the web page reached its end"), text)
        XCTAssertTrue(text.contains("name #list with scrollFrame:"), text)
        XCTAssertFalse(text.contains("still moving"), text)
        XCTAssertFalse(text.contains("Raise maxSwipes"), text)
        XCTAssertTrue(message(["#list"], action: "tap").contains("withScrollDown(scrollFrame: …)"))
    }

    func testWithoutAnInnerAreaItOnlySaysTheEnd() {
        let text = message([])
        XCTAssertTrue(text.contains("the web page reached its end"), text)
        XCTAssertFalse(text.contains("Raise maxSwipes"), text)
        XCTAssertFalse(text.contains("of its own"), text)
    }

    /// 反例: 答えが無い回は従来どおり
    func testWithoutAnAnswerTheOldWordingStays() {
        XCTAssertTrue(message(nil).contains("Raise maxSwipes (now 8)"))
    }

    private static func area(_ ref: Int, _ id: String, _ frame: FTRect, depth: Int, type: String = "other",
                             actions: [String] = ["forward", "down"]) -> ElementInfo {
        ElementInfo(ref: ref, type: type, identifier: id, label: nil, value: nil, placeholder: nil, enabled: true,
                    frame: frame, depth: depth, scrollable: true, scrollActions: actions)
    }
    private static func tree(_ elements: [ElementInfo]) -> SnapshotResponse {
        SnapshotResponse(sessionBundleID: nil, screen: FTRect(x: 0, y: 0, width: 1280, height: 2800), elements: elements, truncatedCount: 0)
    }

    /// 送った後に画面の外へ出た一覧も、始めの木から名指す。ページ自身・もう送れない一覧・ページの外の一覧は数えない
    func testInnerAreasAreThoseThatCanStillMove() {
        let page = Self.area(1, "page", FTRect(x: 0, y: 300, width: 1280, height: 2400), depth: 1, type: "webView")
        let list = Self.area(2, "list", FTRect(x: 0, y: 400, width: 1280, height: 1000), depth: 2)
        let done = Self.area(3, "done", FTRect(x: 0, y: 1500, width: 1280, height: 600), depth: 2, actions: ["backward", "up"])
        let native = Self.area(4, "native", FTRect(x: 0, y: 2200, width: 1280, height: 400), depth: 1)
        XCTAssertEqual(WebPageLane.innerAreas(movingToward: .up, in: [Self.tree([page, list, done, native]), Self.tree([page])]), ["#list"])
        XCTAssertEqual(WebPageLane.innerAreas(movingToward: .up, in: [Self.tree([page, done])]), [])
    }
}
