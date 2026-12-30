// maxSwipes を使い切った読みで、対象が一覧の枠の外(描かれていない)なら見つかったにしない。近ければ寄せを続ける。
// 寸法は E2E-CMP の横向き「スクロール」(一覧 78,186 718x48・行の高さ 56・#row_17 が y=362 で found になった)

import XCTest
@testable import FTCore

final class PastBudgetRecoveryTests: XCTestCase {
    private let box = FTRect(x: 78, y: 186, width: 718, height: 48)

    func testGapIsMeasuredOnlyWhenNothingOfTheTargetShows() {
        func gap(_ y: Double, x: Double = 78, vertical: Bool = true) -> Double? {
            PastBudgetRecovery.gap(FTRect(x: x, y: y, width: 718, height: 56), outside: box, vertical: vertical)
        }
        XCTAssertEqual(gap(362), 128)
        XCTAssertEqual(gap(100), 30, "上へ行き過ぎた")
        XCTAssertNil(gap(220), "枠に掛かって見えている")
        XCTAssertNil(gap(150))
        XCTAssertNil(gap(362, x: 900), "直交する向きにも外れている")
        XCTAssertNil(gap(362, vertical: false))
    }

    func testTheExtraSwipesAreLimited() {
        XCTAssertEqual(PastBudgetRecovery.limit, 8)
        XCTAssertTrue(PastBudgetRecovery.mayReach(gap: 128, extent: 48, sent: 0), "1本 24pt で 6 本")
        XCTAssertTrue(PastBudgetRecovery.mayReach(gap: 128, extent: 48, sent: 2))
        XCTAssertFalse(PastBudgetRecovery.mayReach(gap: 128, extent: 48, sent: 3))
        XCTAssertFalse(PastBudgetRecovery.mayReach(gap: 466, extent: 48, sent: 0), "遠い")
        XCTAssertFalse(PastBudgetRecovery.mayReach(gap: 0, extent: 48, sent: 8))
        XCTAssertFalse(PastBudgetRecovery.mayReach(gap: 10, extent: 0, sent: 0))
    }

    /// 1本で `step` ずつ上がる一覧。対象は `start` から始まり、本数は 2
    /// `stopsAfter` = この本数の後は動かない・`appearsAfter` = この本数までは対象が木に居ない
    private func search(from start: Double, step: Double, screenHeight: Double, action: String? = "scrollTo", maxSwipes: Int = 2,
                        stopsAfter: Int = .max, appearsAfter: Int = 0) async -> (outcome: StepOutcome, y: Double, swipes: Int) {
        var sent = 0
        func tree(_ y: Double) -> [ElementInfo] {
            func row(_ ref: Int, _ id: String, _ y: Double) -> ElementInfo {
                ElementInfo(ref: ref, type: "button", identifier: id, label: id, value: nil, placeholder: nil, enabled: true,
                            frame: FTRect(x: 78, y: y, width: 718, height: 56), depth: 2)
            }
            let list = ElementInfo(ref: 1, type: "other", identifier: "list", label: nil, value: nil, placeholder: nil, enabled: true,
                                   frame: box, depth: 1, scrollable: true)
            return [list, row(2, "row_16", y - 56)] + (sent >= appearsAfter ? [row(3, "row_17", y)] : [])
        }
        let driver = FakeAppDriver(name: "primary", log: CallLog(), snapshotElements: [tree(start)])
        driver.screenOverride = FTRect(x: 0, y: 0, width: 874, height: screenHeight)
        var y = start
        driver.onSwipe = { [unowned driver] _ in
            if sent < stopsAfter { y -= step }
            sent += 1
            driver.snapshotElements = [tree(y)]
        }
        let outcome = await StepExecutor(driver: driver, isAndroid: false, tunables: RunTunables(defaultTimeout: 0.3))
            .execute(FlowStep(action: action, assert: action == nil ? "notExists" : nil, locator: FlowLocator(id: "row_17"), direction: "up", maxSwipes: maxSwipes, occlusionGuard: false,
                              scrollFrame: FlowLocator(id: "list")))
        return (outcome, y, driver.swipePaths.count)
    }

    /// 近い: 本数を使い切っても寄せ、枠の中に見えてから見つかったにする
    func testANearbyRowIsBroughtIntoViewPastMaxSwipes() async {
        let result = await search(from: 320, step: 24, screenHeight: 402)
        guard case .passed = result.outcome.status else { return XCTFail("\(result.outcome.status)") }
        XCTAssertLessThan(result.y, 234, "一覧の下端より上に出ている")
        XCTAssertGreaterThan(result.swipes, 2)
    }

    /// 遠い: 見つかったにせず、枠の外に居る事実と maxSwipes を言う
    func testAFarRowFailsAndNamesMaxSwipes() async {
        let result = await search(from: 740, step: 24, screenHeight: 874)
        guard case .failed(let message) = result.outcome.status else { return XCTFail("\(result.outcome.status)") }
        XCTAssertTrue(message.contains("still outside the visible part"), message)
        XCTAssertTrue(message.contains("maxSwipes"), message)
    }

    /// 最後の読みで初めて木に出た遠い対象は、寄せを1本も撃っていなくても見つかったにしない
    func testAFarRowThatFirstAppearsInTheLastReadFails() async {
        let result = await search(from: 740, step: 48, screenHeight: 874, maxSwipes: 1, appearsAfter: 1)
        guard case .failed(let message) = result.outcome.status else { return XCTFail("\(result.outcome.status)") }
        XCTAssertTrue(message.contains("still outside the visible part"), message)
    }

    func testWhetherTheTargetMovedWithTheLastSwipe() {
        func el(_ id: String, _ y: Double) -> ElementInfo {
            ElementInfo(ref: 1, type: "button", identifier: id, label: nil, value: nil, placeholder: nil, enabled: true,
                        frame: FTRect(x: 78, y: y, width: 718, height: 56), depth: 1)
        }
        func moved(_ previous: [ElementInfo]?) -> Bool {
            PastBudgetRecovery.movedWithLastSwipe(
                el("row_17", 362), step: FlowStep(action: "scrollTo", locator: FlowLocator(id: "row_17")),
                previous: previous.map { SnapshotResponse(sessionBundleID: nil, screen: FTRect(x: 0, y: 0, width: 874, height: 402),
                                                          elements: $0, truncatedCount: 0) }, vertical: true)
        }
        XCTAssertTrue(moved([el("row_16", 300)]), "払う前の木に居なかった")
        XCTAssertTrue(moved([el("row_17", 386)]))
        XCTAssertFalse(moved([el("row_17", 362)]), "動かない = 固定の要素")
        XCTAssertFalse(moved(nil), "比べる木が無い")
    }

    /// 枠を名指した探索は、前の木でも枠の中の一致と比べる(枠の外の同じ id と比べて、動いていない対象を動いたと言わない)
    func testTheSameIDOutsideTheNamedAreaIsNotCompared() {
        func el(_ ref: Int, _ id: String, _ frame: FTRect, depth: Int, scrollable: Bool? = nil) -> ElementInfo {
            ElementInfo(ref: ref, type: "button", identifier: id, label: nil, value: nil, placeholder: nil, enabled: true,
                        frame: frame, depth: depth, scrollable: scrollable)
        }
        let target = el(4, "row_17", FTRect(x: 78, y: 210, width: 718, height: 20), depth: 2)
        let previous = SnapshotResponse(sessionBundleID: nil, screen: FTRect(x: 0, y: 0, width: 874, height: 402), elements: [
            el(1, "row_17", FTRect(x: 78, y: 20, width: 718, height: 20), depth: 1),
            el(2, "list", box, depth: 1, scrollable: true), target], truncatedCount: 0)
        let step = FlowStep(action: "scrollTo", locator: FlowLocator(id: "row_17"), scrollFrame: FlowLocator(id: "list"))
        XCTAssertFalse(PastBudgetRecovery.movedWithLastSwipe(target, step: step, previous: previous, vertical: true))
    }

    /// 寄せで動かない対象(端に着いた一覧)は従来どおり見つかった。追加の寄せは1本で止まる
    func testATargetThatStopsMovingIsLeftAsFound() async {
        let result = await search(from: 320, step: 24, screenHeight: 402, stopsAfter: 2)
        guard case .passed = result.outcome.status else { return XCTFail("\(result.outcome.status)") }
        XCTAssertEqual(result.y, 272, "枠の外のまま")
        XCTAssertLessThanOrEqual(result.swipes, 4)
    }

    /// 少しずつしか動かない一覧でも、追加は8本で止まって赤
    func testTheExtraSwipesStopAtTheLimit() async {
        let result = await search(from: 270, step: 3, screenHeight: 402)
        guard case .failed(let message) = result.outcome.status else { return XCTFail("\(result.outcome.status)") }
        XCTAssertTrue(message.contains("maxSwipes"), message)
        XCTAssertEqual(result.swipes, 2 + 8)
    }

    /// notExist は、木に居る対象を外すと「無い」の緑になる = 枠の外でも見つかったのまま赤
    func testNotExistStillFailsForATargetOutsideTheList() async {
        for (start, height) in [(320.0, 402.0), (740.0, 874.0)] {
            let result = await search(from: start, step: 24, screenHeight: height, action: nil)
            guard case .failed(let message) = result.outcome.status else { XCTFail("\(start): \(result.outcome.status)"); continue }
            XCTAssertFalse(message.contains("still outside the visible part"), message)
            XCTAssertLessThanOrEqual(result.swipes, 2, "本数を使い切った後の寄せを撃たない")
        }
    }
}
