import XCTest
@testable import FTCore

/// 当たり判定の断りに足す「対象の枠が画面の端を越えている」事実。判定は変えない
final class TapTargetGeometryScreenEdgeTests: XCTestCase {
    private let screen = FTRect(x: 0, y: 0, width: 402, height: 874)

    private func element(y: Double, height: Double) -> ElementInfo {
        ElementInfo(ref: 1, type: "button", identifier: "btn_bottom_b", label: nil, value: nil, placeholder: nil, enabled: true,
                    frame: FTRect(x: 102, y: y, width: 100, height: height), depth: 1)
    }
    private let plain = FlowStep(action: "tap", locator: FlowLocator(id: "btn_bottom_b"))
    private let searched = FlowStep(action: "tap", locator: FlowLocator(id: "btn_bottom_b"), direction: "down")

    func testBottomOverrunNamesTheEdgeAndScrollDown() {
        XCTAssertEqual(TapTargetGeometry.screenEdgeOverrun(of: element(y: 844, height: 48).frame, screen: screen),
                       .below(edge: 892, screen: 874))
        let text = StepExecutor.screenEdgeOverrunSentence(element(y: 844, height: 48), screen: screen, step: plain)
        XCTAssertTrue(text.contains("bottom edge of the screen (its bottom 892 > 874)"), text)
        XCTAssertTrue(text.contains("scroll: .down"), text)
    }

    func testTopOverrunPointsAtScrollUp() {
        let text = StepExecutor.screenEdgeOverrunSentence(element(y: -20, height: 48), screen: screen, step: plain)
        XCTAssertTrue(text.contains("top edge of the screen (its top -20 < 0)"), text)
        XCTAssertTrue(text.contains("scroll: .up"), text)
    }

    func testInsideTheScreenAndRoundingSlackSayNothing() {
        XCTAssertEqual(StepExecutor.screenEdgeOverrunSentence(element(y: 800, height: 48), screen: screen, step: plain), "")
        XCTAssertEqual(StepExecutor.screenEdgeOverrunSentence(element(y: 826.5, height: 48), screen: screen, step: plain), "")
    }

    /// `scroll:` を書いた手は探索の後も越えたまま = 向きを勧めない(続く「scroll: で出なかった」と食い違う)。事実だけ言う
    func testAStepThatAlreadyScrolledGetsTheFactWithoutAdvice() {
        let text = StepExecutor.screenEdgeOverrunSentence(element(y: 844, height: 48), screen: screen, step: searched)
        XCTAssertTrue(text.contains("bottom edge of the screen (its bottom 892 > 874) even after the search."), text)
        XCTAssertFalse(text.contains("scroll:"), text)
    }

    /// 画面より高い対象は探索が寄せない(`isClippedByViewport` が false)= 勧めない
    func testATargetTallerThanTheScreenGetsNoAdvice() {
        let text = StepExecutor.screenEdgeOverrunSentence(element(y: 100, height: 900), screen: screen, step: plain)
        XCTAssertTrue(text.contains("bottom edge of the screen"), text)
        XCTAssertFalse(text.contains("scroll:"), text)
    }
}
