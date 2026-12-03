// 探索の対象が木に居て覆いの下のままだった回の失敗文は、「見つからない」・シートを伸ばせ・モーダルを閉じよを言わない。
// 破ると: 半分のシートの裏の行に「element not found」と「シートの中の一覧ならシートを伸ばせ」(伸ばすと逆に深く潜る)を並べる

import XCTest
@testable import FTCore

final class CoveredTargetSearchMessageTests: XCTestCase {
    private func result() -> StepExecutor.ScrollSearchResult {
        var result = StepExecutor.ScrollSearchResult(found: false, fallback: nil, viaXCUITest: false, hintJumps: 0,
                                                     swipes: 7, stoppedUnmoving: true, contentEverMoved: true)
        result.containerIsPartialHeight = true
        result.reverseSweepRan = true
        result.reverseSweepReachedStart = true
        result.reverseSweepDrags = 7
        result.coverHint = " (a modal view or popup layer is open; close the modal first)"
        return result
    }

    func testCoveredTargetDropsTheSheetAndModalAdviceAndSaysTheSweepDidNotUncoverIt() {
        let step = FlowStep(action: "tap", locator: FlowLocator(id: "row_main_38"), direction: "up")
        let message = StepExecutor.scrollNotFoundMessage(step, result(), defaultMaxSwipes: 8,
                                                         headline: "element stayed covered", targetStayedCovered: true)
        XCTAssertTrue(message.hasPrefix("element stayed covered"), message)
        XCTAssertFalse(message.contains(StepExecutor.halfOpenSheetHint), message)
        XCTAssertFalse(message.contains("close the modal"), message)
        XCTAssertTrue(message.contains("did not bring it out from under the cover"), message)
        XCTAssertFalse(message.contains("also found nothing"), message)
    }

    /// 覆いの下でない見つからない回は従来どおり(シートの案内・覆いの申告・逆走査の「見つからなかった」)
    func testUncoveredMissKeepsTheHints() {
        let step = FlowStep(action: "tap", locator: FlowLocator(id: "row_main_38"), direction: "up")
        let message = StepExecutor.scrollNotFoundMessage(step, result(), defaultMaxSwipes: 8)
        XCTAssertTrue(message.hasPrefix("element not found"), message)
        XCTAssertTrue(message.contains(StepExecutor.halfOpenSheetHint), message)
        XCTAssertTrue(message.contains("close the modal"), message)
        XCTAssertTrue(message.contains("also found nothing"), message)
    }
}
