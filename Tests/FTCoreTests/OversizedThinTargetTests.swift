// 枠より大きい行が、押す側の床に届かない厚みだけ見えた所(`TapTargetGeometry.isThinSliverOfOversizedTarget`)。
// 寸法は E2EZ-Flutter の五十音の一覧(高さ 46.9pt)と行(48pt)の実測

import XCTest
@testable import FTCore

final class OversizedThinTargetTests: XCTestCase {
    private let screen = FTRect(x: 0, y: 0, width: 402, height: 874)
    private let box = FTRect(x: 32, y: 793.4, width: 288, height: 46.9)

    private func tree(targetY: Double, height: Double = 48) -> [ElementInfo] {
        func row(_ ref: Int, _ label: String, _ y: Double, _ height: Double) -> ElementInfo {
            ElementInfo(ref: ref, type: "button", identifier: nil, label: label, value: nil, placeholder: nil, enabled: true,
                        frame: FTRect(x: 33, y: y, width: 286, height: height), depth: 3, web: true)
        }
        let page = ElementInfo(ref: 4, type: "webView", identifier: nil, label: nil, value: nil, placeholder: nil, enabled: true,
                               frame: FTRect(x: 0, y: 110, width: 402, height: 764), depth: 1)
        let list = ElementInfo(ref: 1, type: "other", identifier: "box_kana", label: nil, value: nil, placeholder: nil, enabled: true,
                               frame: box, depth: 2, web: true, scrollable: true)
        return [page, list, row(2, "千歳屋", targetY - 48, 48), row(3, "鶴屋", targetY, height)]
    }

    private func isThin(targetY: Double, height: Double = 48, vertical: Bool = true) -> Bool {
        let elements = tree(targetY: targetY, height: height)
        return TapTargetGeometry.isThinSliverOfOversizedTarget(elements[3], viewport: box, vertical: vertical, in: elements, inferring: true, scale: 1)
    }

    func testOnlyAnOversizedRowBelowThePressFloorIsThin() {
        XCTAssertTrue(isThin(targetY: 833.8))
        XCTAssertTrue(isThin(targetY: 751.4), "行き過ぎて上の縁に 6pt だけ残った")
        XCTAssertFalse(isThin(targetY: 830), "床(8pt)以上見えている = 押せる")
        XCTAssertFalse(isThin(targetY: 793))
        XCTAssertFalse(isThin(targetY: 833.8, height: 40), "枠に収まる行は見切れの寄せが見る")
        XCTAssertFalse(isThin(targetY: 833.8, vertical: false), "横の送りでは増えない")
    }

    /// 枠と全く重ならない行(E2E-CMP の横向き: 高さ 48 の一覧の 2 行外で「見つかった」にして、scrollTo が描かれていない行で通った)
    func testAnOversizedRowWhollyOutsideAlongTheAxisIsNotShown() {
        XCTAssertTrue(isThin(targetY: 860))
        XCTAssertTrue(isThin(targetY: 700), "行き過ぎて上へ出た")
        XCTAssertFalse(isThin(targetY: 860, height: 40), "枠に収まる行は見切れの寄せが見る")
        var beside = tree(targetY: 860)[3]
        beside.frame.x = 330
        XCTAssertFalse(TapTargetGeometry.isThinSliverOfOversizedTarget(beside, viewport: box, vertical: true, in: tree(targetY: 860),
                                                                        inferring: true, scale: 1), "横にも外れていれば縦の送りでは出ない")
    }

    func testTheSearchKeepsSendingWhileTheOversizedRowIsWhollyOutside() async {
        let result = await search(movesBy: 10, from: 845)
        guard case .passed = result.outcome.status else { return XCTFail("\(result.outcome.status)") }
        XCTAssertEqual(result.swipes, 2, "845 → 835(5pt だけ見える)→ 825")
    }

    private func search(movesBy step: Double, from start: Double = 833.8) async -> (outcome: StepOutcome, swipes: Int) {
        let driver = FakeAppDriver(name: "primary", log: CallLog(), snapshotElements: [tree(targetY: start)])
        driver.screenOverride = screen
        var y = start
        driver.onSwipe = { [unowned driver] _ in
            y -= step
            driver.snapshotElements = [self.tree(targetY: y)]
        }
        let outcome = await StepExecutor(driver: driver, isAndroid: false, tunables: RunTunables(defaultTimeout: 0.3))
            .execute(FlowStep(action: "scrollTo", locator: FlowLocator(label: "鶴屋"), direction: "up", maxSwipes: 8, occlusionGuard: false,
                              scrollFrame: FlowLocator(id: "box_kana")))
        return (outcome, driver.swipePaths.count)
    }

    func testTheSearchSendsOnceMoreUntilTheRowCanBePressed() async {
        let result = await search(movesBy: 24)
        guard case .passed = result.outcome.status else { return XCTFail("\(result.outcome.status)") }
        XCTAssertEqual(result.swipes, 1)
    }

    /// 端で増えない一覧は、今までどおり見つかったで返す(本数を使い切らない)
    func testAListThatDoesNotMoveIsLeftAsFound() async {
        let result = await search(movesBy: 0)
        guard case .passed = result.outcome.status else { return XCTFail("\(result.outcome.status)") }
        XCTAssertGreaterThan(result.swipes, 0)
        XCTAssertLessThan(result.swipes, 8)
    }
}
