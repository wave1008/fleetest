// 画面の端に薄く見えている縦の一覧(枠 32,793 288x47)の探索。中心が枠に入るのは貼り付く見出しだけで、短い払いはタッチの遊びに吸われる。
// 破ると: 少し動いているのに「nothing moved at all」と言って2本で打ち切る
import XCTest
@testable import FTCore

final class ThinVerticalFrameSearchTests: XCTestCase {
    private let screen = FTRect(x: 0, y: 0, width: 402, height: 874)
    private let frame = FTRect(x: 32, y: 793, width: 288, height: 47)

    private func el(_ ref: Int, _ type: String, _ id: String, _ f: FTRect, depth: Int, scrollable: Bool? = nil) -> ElementInfo {
        ElementInfo(ref: ref, type: type, identifier: id, label: id, value: nil, placeholder: nil, enabled: true, frame: f,
                    depth: depth, scrollable: scrollable)
    }
    /// 一覧の外(兄弟)のティッカーは枠に掛かっている
    private func tree(rowY: Double, tickerY: Double = 830, list: FTRect? = nil) -> [ElementInfo] {
        [el(1, "other", "box", list ?? frame, depth: 0, scrollable: true),
         el(2, "staticText", "header", FTRect(x: 32, y: 793, width: 288, height: 32), depth: 1),
         el(3, "staticText", "row", FTRect(x: 32, y: rowY, width: 288, height: 40), depth: 1),
         el(4, "staticText", "ticker", FTRect(x: 32, y: tickerY, width: 288, height: 40), depth: 0)]
    }
    private func same(_ a: [ElementInfo], _ b: [ElementInfo]) -> Bool {
        var step = FlowStep(action: "scrollTo", direction: "up")
        step.scrollFrame = FlowLocator(id: "box")
        func snap(_ e: [ElementInfo]) -> SnapshotResponse {
            SnapshotResponse(sessionBundleID: nil, screen: screen, elements: e, truncatedCount: 0)
        }
        return SearchContentRegion.sameContent(step, snap(a), snap(b))
    }

    func testARowMovingUnderAPinnedHeaderIsMovement() {
        XCTAssertFalse(same(tree(rowY: 825), tree(rowY: 821)))
        XCTAssertTrue(same(tree(rowY: 825), tree(rowY: 825)), "動いていなければ端")
    }

    func testAnOutsideElementOverTheThinFrameIsNotMovement() {
        XCTAssertTrue(same(tree(rowY: 825), tree(rowY: 825, tickerY: 826)))
    }

    /// 行が収まる高さの枠では、はみ出した行を足さない(中の行で比べる)
    func testATallFrameKeepsComparingOnlyWhatIsInside() {
        let tall = FTRect(x: 32, y: 740, width: 288, height: 100)
        XCTAssertTrue(same(tree(rowY: 825, list: tall), tree(rowY: 821, list: tall)))
    }

    private func path(height: Double, isAndroid: Bool = false, framework: AppUIFramework = .uikit) throws -> FTSwipePath {
        let thin = FTRect(x: 32, y: 793, width: 288, height: height)
        let elements = [el(1, "scrollView", "box", thin, depth: 0, scrollable: true)]
        let log = CallLog()
        let executor = StepExecutor(driver: FakeAppDriver(name: "primary", log: log, snapshotElements: [elements]),
                                    isAndroid: isAndroid, tunables: RunTunables(), uiFramework: framework)
        let step = FlowStep(action: "scroll", direction: "up", scrollFrame: FlowLocator(id: "box"))
        return try XCTUnwrap(executor.scrollPath(step: step, intent: .search, in: SnapshotResponse(
            sessionBundleID: nil, screen: screen, elements: elements, truncatedCount: 0)))
    }

    /// 遊びを足した分だけ終点が先へ延び、始点は変わらず、枠の中に留まる
    func testAShortSwipeIsExtendedByTheTouchSlop() throws {
        XCTAssertEqual(ScrollGeometry.iosTouchSlopPt, 10)
        let extended = try path(height: 47), plain = try path(height: 47, framework: .flutter)
        XCTAssertLessThanOrEqual(plain.distance, ScrollGeometry.flutterTouchSlopPt, "前提: Flutter を指で送る構成はタップになる長さなので延ばさない")
        XCTAssertEqual(extended.fromY, plain.fromY)
        XCTAssertEqual(extended.distance, plain.distance + 10, accuracy: 0.01)
        XCTAssertGreaterThanOrEqual(extended.toY, frame.y)
    }
}
