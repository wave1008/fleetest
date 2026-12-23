// 画面が読めない(Android の窓の遷移・アプリの終了)・古い ref の断り・送り込まれて隠れた対象の扱い

import XCTest
@testable import FTCore

private func element(_ ref: Int, _ type: String = "button", id: String? = nil, label: String? = nil,
                     y: Double = 100, height: Double = 40) -> ElementInfo {
    ElementInfo(ref: ref, type: type, identifier: id, label: label, value: nil, placeholder: nil,
                enabled: true, frame: FTRect(x: 10, y: y, width: 100, height: height), depth: 1)
}

private let noWindow = DriverError.badResponse(status: 422, body: AndroidBridgeErrorPrefix.noActiveWindowRoot + " x")

final class UnreadableWindowRereadTests: XCTestCase {
    private func make(errors: [Error], running: Bool) -> (StepExecutor, FakeAppDriver) {
        let driver = FakeAppDriver(name: "d", log: CallLog(), snapshotElements: [[element(1, id: "ok")]])
        driver.snapshotErrors = errors
        let executor = StepExecutor(driver: driver, isAndroid: true, tunables: RunTunables())
        executor.launchedBundleID = "com.example.app"
        executor.appProcessRunning = { _ in running }
        return (executor, driver)
    }

    func testReadOnlyAssertRereadsWithinItsWait() async {
        let (executor, _) = make(errors: [noWindow, noWindow], running: true)
        let outcome = await executor.execute(FlowStep(assert: "exists", locator: FlowLocator(id: "ok"), timeout: 5))
        guard case .passed = outcome.status else { return XCTFail("\(outcome.status)") }
        // 2回のやり直しの待ち(100ms + 200ms)が所要に入る
        XCTAssertGreaterThanOrEqual(outcome.timing?.waitMs ?? 0, 300)
        XCTAssertGreaterThanOrEqual(outcome.timing?.durationMs ?? 0, 300)
    }

    func testGoneProcessIsReportedWithoutRereading() async {
        let (executor, driver) = make(errors: [noWindow, noWindow], running: false)
        let outcome = await executor.execute(FlowStep(assert: "exists", locator: FlowLocator(id: "ok"), timeout: 5))
        guard case .failed(let message) = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertTrue(message.contains("the app process (com.example.app) is not running"), message)
        XCTAssertEqual(driver.snapshotErrors.count, 1, "読み直している")
    }

    /// 操作は撃ち直さない
    func testActionIsNotRerun() async {
        let (executor, driver) = make(errors: [noWindow, noWindow], running: true)
        let outcome = await executor.execute(FlowStep(action: "tap", locator: FlowLocator(id: "ok"), timeout: 5))
        guard case .failed = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertEqual(driver.snapshotErrors.count, 1)
    }
}

final class StaleRefRefusalTextTests: XCTestCase {
    func testTextOnlyChangeIsNamedAndMovementIsNot() {
        let stored = element(1, label: "残り 5 秒")
        let moved = "it moved"
        XCTAssertEqual(StaleRefGuard.refusalWhy(stored, in: [element(2, label: "残り 4 秒")], otherwise: moved),
                       "\(StaleRefGuard.textChangedMarker) from \"残り 5 秒\" to \"残り 4 秒\"")
        // 控えた文字が他所に在る = 動いた / 同じ枠に何も無い = 動いた / id のある要素は文字を見ない
        XCTAssertEqual(StaleRefGuard.refusalWhy(stored, in: [element(2, label: "別"), element(3, label: "残り 5 秒", y: 300)],
                                                otherwise: moved), moved)
        XCTAssertEqual(StaleRefGuard.refusalWhy(stored, in: [element(2, label: "別", y: 300)], otherwise: moved), moved)
        XCTAssertEqual(StaleRefGuard.refusalWhy(element(1, id: "a", label: "x"), in: [element(2, label: "y")],
                                                otherwise: moved), moved)
    }

    func testDSLTextDropsTheSnapshotAdviceAndOffersSettleFalseOnlyForTaps() {
        let detail = "reference [7] (\(StaleRefGuard.textChangedMarker) from \"a\" to \"b\");"
            + " nothing was sent — take a new snapshot and resolve the target again"
        let tap = StepExecutor.staleRefFailureText(detail: detail, step: FlowStep(action: "tap"))
        XCTAssertFalse(tap.lowercased().contains("take a new snapshot"), tap)
        XCTAssertTrue(tap.contains("settle: false") && tap.contains("#id"), tap)
        let type = StepExecutor.staleRefFailureText(detail: detail, step: FlowStep(action: "type"))
        XCTAssertFalse(type.contains("settle: false"), type)
        let movedText = StepExecutor.staleRefFailureText(detail: "reference [7] (it moved)", step: FlowStep(action: "tap"))
        XCTAssertFalse(movedText.contains("settle: false"), movedText)
    }

    func testRetriedRefusalIsKeptInTheTrace() async {
        let driver = FakeAppDriver(name: "d", log: CallLog(), snapshotElements: [[element(1, id: "ok")]])
        driver.tapErrors = [DriverError.staleRef(detail: "it moved; nothing was sent — take a new snapshot")]
        let executor = StepExecutor(driver: driver, isAndroid: false, tunables: RunTunables())
        let outcome = await executor.execute(FlowStep(action: "tap", locator: FlowLocator(id: "ok"), timeout: 5))
        guard case .passed = outcome.status else { return XCTFail("\(outcome.status)") }
        let entry = outcome.trace.first { $0.stage == StepTraceStage.undeliveredRetry.rawValue }
        XCTAssertEqual(entry?.facts["detail"], "it moved", "\(outcome.trace)")
    }
}

final class BuriedTargetBySearchTests: XCTestCase {
    private let row = element(1, id: "row", y: 100)
    private let over = element(2, id: "over", y: 100, height: 60)

    private func snapshot(_ elements: [ElementInfo]) -> SnapshotResponse {
        SnapshotResponse(sessionBundleID: nil, screen: FTRect(x: 0, y: 0, width: 400, height: 800),
                         elements: elements, truncatedCount: 0)
    }

    private func ask(target: HitTestAnswer, other: HitTestAnswer, previous: [ElementInfo],
                     now: [ElementInfo]) async -> (name: String?, queries: Int) {
        let driver = FakeAppDriver(name: "d", log: CallLog(), snapshotElements: [[]])
        driver.hitTestQueryByID = ["row": target, "over": other]
        let executor = StepExecutor(driver: driver, isAndroid: false, tunables: RunTunables())
        let name = await executor.unhittableUnderAnotherPressable(row, previous: snapshot(previous), in: snapshot(now))
        return (name, driver.hitTestQueryCount)
    }

    func testNamedOnlyWhenTargetIsFalseAndTheOtherIsTrue() async {
        let named = await ask(target: .hittable(false), other: .hittable(true), previous: [], now: [row, over])
        XCTAssertNotNil(named.name)
        let targetTrue = await ask(target: .hittable(true), other: .hittable(true), previous: [], now: [row, over])
        XCTAssertNil(targetTrue.name)
        let otherFalse = await ask(target: .hittable(false), other: .hittable(false), previous: [], now: [row, over])
        XCTAssertNil(otherFalse.name)
    }

    /// 送りで動かなかった対象(浮いたボタン)と、中心が重ならない対象は何も聞かない
    func testUnmovedOrUncoveredTargetIsNotAsked() async {
        let unmoved = await ask(target: .hittable(false), other: .hittable(true), previous: [row], now: [row, over])
        XCTAssertNil(unmoved.name)
        XCTAssertEqual(unmoved.queries, 0)
        let alone = await ask(target: .hittable(false), other: .hittable(true), previous: [],
                              now: [row, element(2, id: "over", y: 400)])
        XCTAssertEqual(alone.queries, 0)
    }

    /// 端に着いて最後の1本で動かなかった対象も、探索の始めから動いていれば聞く(直前の読みだけと比べると、覆いの下の対象を見つかったにする)
    func testTargetThatMovedSinceTheSearchStartedIsStillAskedAtTheEnd() async {
        let driver = FakeAppDriver(name: "d", log: CallLog(), snapshotElements: [[]])
        driver.hitTestQueryByID = ["row": .hittable(false), "over": .hittable(true)]
        let executor = StepExecutor(driver: driver, isAndroid: false, tunables: RunTunables())
        let now = snapshot([row, over])
        let moved = await executor.unhittableUnderAnotherPressable(row, previous: now, start: snapshot([element(1, id: "row", y: 700), over]), in: now)
        XCTAssertNotNil(moved)
        let still = await executor.unhittableUnderAnotherPressable(row, previous: snapshot([]), start: now, in: now)
        XCTAssertNil(still)
    }

    /// 探索の配線: 送った先で隠れていれば見つかったにせず、もう1本送る
    func testSearchKeepsSendingPastABuriedRead() async {
        let driver = FakeAppDriver(name: "d", log: CallLog(), snapshotElements: [
            [element(9, id: "first", y: 500)], [row, over], [element(1, id: "row", y: 400)]])
        driver.advancesOnSends = true
        driver.hitTestQueryByID = ["row": .hittable(false), "over": .hittable(true)]
        let executor = StepExecutor(driver: driver, isAndroid: false, tunables: RunTunables())
        let outcome = await executor.execute(FlowStep(action: "tap", locator: FlowLocator(id: "row"), direction: "up"))
        guard case .passed = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertEqual(outcome.scrollSwipes, 2)
    }

    /// 検証・探すだけの手には当たり判定を掛けない: 送り続けると対象が消え、notExist が緑・exist が赤になる
    private func verify(_ step: FlowStep) async -> (outcome: StepOutcome, queries: Int) {
        let driver = FakeAppDriver(name: "d", log: CallLog(), snapshotElements: [
            [element(9, id: "first", y: 500)], [row, over], [element(9, id: "last", y: 500)]])
        driver.advancesOnSends = true
        driver.hitTestQueryByID = ["row": .hittable(false), "over": .hittable(true)]
        let executor = StepExecutor(driver: driver, isAndroid: false, tunables: RunTunables())
        return (await executor.execute(step), driver.hitTestQueryCount)
    }

    func testExistAndScrollToAcceptTheTargetWithoutAskingTheHitTest() async {
        for step in [FlowStep(assert: "exists", locator: FlowLocator(id: "row"), direction: "up", timeout: 0, occlusionGuard: false),
                     FlowStep(action: "scrollTo", locator: FlowLocator(id: "row"), direction: "up")] {
            let result = await verify(step)
            guard case .passed = result.outcome.status else { return XCTFail("\(result.outcome.status)") }
            XCTAssertEqual(result.queries, 0)
        }
    }

    func testNotExistFailsOnATargetUnderAnotherElement() async {
        let result = await verify(FlowStep(assert: "notExists", locator: FlowLocator(id: "row"), direction: "up", timeout: 0))
        guard case .failed = result.outcome.status else { return XCTFail("\(result.outcome.status)") }
        XCTAssertEqual(result.queries, 0)
    }
}
