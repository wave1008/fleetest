// 起こしたアプリのプロセスが居ないのに、木の持ち主が別のアプリ(同じ id を持つ)になっている形を、
// DSL(StepExecutor)も MCP(同じ executor)も撃たず・通さずに断る。判定は FTCore の `AppProcessGone` の1箇所。
// 前面が別アプリというだけ(プロセスは居る・判定できない)では断らない = openURL・権限ダイアログへ移る正しいシナリオを赤にしない。

import XCTest
@testable import FTCore

final class AppProcessGoneTests: XCTestCase {

    private let app = "com.example.app"
    private let other = "com.example.other"

    // MARK: - 判定

    func testGoneOnlyWhenTheOwnerDiffersAndTheProcessIsKnownToBeAbsent() async {
        let gone = await AppProcessGone.isGone(launched: app, owner: other, processRunning: { false })
        XCTAssertTrue(gone)
        let running = await AppProcessGone.isGone(launched: app, owner: other, processRunning: { true })
        XCTAssertFalse(running, "プロセスが居る = 別アプリへ移っただけ")
        let unknown = await AppProcessGone.isGone(launched: app, owner: other, processRunning: { nil })
        XCTAssertFalse(unknown, "判定できないときは断らない")
    }

    func testDoesNotAskWhenTheOwnerIsTheLaunchedAppOrASystemSurface() async {
        let asked = LockedBox()
        for owner in [app, ForegroundState.springboard, "com.android.systemui", nil] as [String?] {
            let gone = await AppProcessGone.isGone(launched: app, owner: owner, processRunning: { asked.hit(); return false })
            XCTAssertFalse(gone, "\(owner ?? "nil")")
        }
        XCTAssertEqual(asked.count, 0, "通常の呼び出しや結論の変わらない持ち主で adb を払わない")
    }

    final class LockedBox: @unchecked Sendable {
        private(set) var count = 0
        func hit() { count += 1 }
    }

    // MARK: - StepExecutor(DSL と MCP が共有する門)

    private func element(_ id: String) -> ElementInfo {
        ElementInfo(ref: 1, type: "button", identifier: id, label: nil, value: nil, placeholder: nil,
                    enabled: true, frame: FTRect(x: 10, y: 10, width: 100, height: 40), depth: 1)
    }

    private func make(owner: String, running: Bool?, launched: String? = "com.example.app")
        -> (StepExecutor, FakeAppDriver, CallLog) {
        let log = CallLog()
        let driver = FakeAppDriver(name: "primary", log: log, snapshotElements: [[element("btn_back")]])
        driver.sessionBundleIDs = [owner]
        let executor = StepExecutor(driver: driver, isAndroid: true, tunables: RunTunables())
        executor.launchedBundleID = launched
        executor.appProcessRunning = { _ in running }
        return (executor, driver, log)
    }

    func testTapOnAnotherAppsTreeIsRefusedBeforeFiringWhenTheProcessIsGone() async {
        let (executor, _, log) = make(owner: other, running: false)
        let outcome = await executor.execute(FlowStep(action: "tap", locator: FlowLocator(id: "btn_back")))
        guard case .failed(let reason) = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertTrue(reason.contains("is not running"), reason)
        XCTAssertTrue(reason.contains(other), reason)
        XCTAssertTrue(reason.contains("nothing was sent"), reason)
        XCTAssertFalse(log.entries.contains { $0.hasPrefix("primary.tap") }, "\(log.entries)")
    }

    func testTypeWithASelectorIsRefusedToo() async {
        let (executor, _, log) = make(owner: other, running: false)
        let outcome = await executor.execute(FlowStep(action: "type", locator: FlowLocator(id: "btn_back"), text: "x"))
        guard case .failed = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertFalse(log.entries.contains { $0.hasPrefix("primary.type") }, "\(log.entries)")
    }

    func testExistThatWouldPassOnAnotherAppsTreeFails() async {
        let (executor, _, _) = make(owner: other, running: false)
        let outcome = await executor.execute(FlowStep(assert: "exists", locator: FlowLocator(id: "btn_back"), timeout: 1))
        guard case .failed(let reason) = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertTrue(reason.contains("is not running"), reason)
    }

    func testScrollToOnAnotherAppsTreeIsRefusedWithoutSwiping() async {
        let (executor, _, log) = make(owner: other, running: false)
        let outcome = await executor.execute(FlowStep(action: "scrollTo", locator: FlowLocator(id: "missing"), direction: "down"))
        guard case .failed(let reason) = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertTrue(reason.contains("is not running"), reason)
        XCTAssertFalse(log.entries.contains { $0.hasPrefix("primary.swipe") }, "\(log.entries)")
    }

    /// 陰性対照: プロセスが居る(別アプリへ移っただけ)・判定できない・起こしていない・持ち主が同じ ときは通す
    func testStillPassesWhenTheProcessIsRunningUnknownOrNotTracked() async {
        for (running, launched) in [(Optional(true), Optional("com.example.app")), (nil, "com.example.app"),
                                    (false, nil)] {
            let (executor, _, log) = make(owner: other, running: running, launched: launched)
            let tap = await executor.execute(FlowStep(action: "tap", locator: FlowLocator(id: "btn_back")))
            XCTAssertTrue(StepExecutor.isSuccess(tap.status), "\(String(describing: running)) \(String(describing: launched)): \(tap.status)")
            XCTAssertTrue(log.entries.contains { $0.hasPrefix("primary.tap") }, "\(log.entries)")
        }
        let (same, _, _) = make(owner: app, running: false)
        let outcome = await same.execute(FlowStep(action: "tap", locator: FlowLocator(id: "btn_back")))
        XCTAssertTrue(StepExecutor.isSuccess(outcome.status), "持ち主が起こしたアプリなら照会しない: \(outcome.status)")
    }

    /// DR-283: 断り文の1行目は事実だけ・対処(起こし直し)は次の行
    func testRefusalMessagesPutTheRelaunchOnTheNextLine() {
        for text in [AppProcessGone.message(launched: "com.a", owner: "com.b"),
                     AppProcessGone.messageAfterSearch(launched: "com.a", owner: "com.b", sentSwipes: 2)] {
            let split = FailureTextLayout.splitRemedy(text)
            XCTAssertFalse(split.fact.contains("Relaunch"), split.fact)
            XCTAssertEqual(split.remedyLines, "\nRelaunch com.a before the next step", text)
        }
    }

    // MARK: - 落ちた検証の帰属(DR-317)

    /// 別アプリの木で「見つからない」と落ちる検証も、プロセスが居ない事実を言う(待ちの上限まで「element not found」と言わない)
    func testFailedExistOnAnotherAppsTreeSaysTheProcessIsGone() async {
        let (executor, _, _) = make(owner: other, running: false)
        let outcome = await executor.execute(FlowStep(assert: "exists", locator: FlowLocator(id: "missing"), timeout: 0.1))
        guard case .failed(let reason) = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertTrue(reason.contains("is not running") && reason.contains(other), reason)
        XCTAssertFalse(reason.contains("element not found"), reason)
    }

    /// 陰性対照: プロセスが居るなら従来の失敗文のまま
    func testFailedExistWhileTheProcessRunsKeepsTheNotFoundText() async {
        let (executor, _, _) = make(owner: other, running: true)
        let outcome = await executor.execute(FlowStep(assert: "exists", locator: FlowLocator(id: "missing"), timeout: 0.1))
        guard case .failed(let reason) = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertFalse(reason.contains("is not running"), reason)
    }

    // MARK: - 対象を持たない操作(DR-317)

    func testBackAndScrollsAreRefusedWithoutSendingWhenTheProcessIsGone() async {
        for step in [FlowStep(action: "back"), FlowStep(action: "scroll", direction: "down"),
                     FlowStep(action: "type", text: "x")] {
            let (executor, _, log) = make(owner: other, running: false)
            let outcome = await executor.execute(step)
            guard case .failed(let reason) = outcome.status else { return XCTFail("\(step.action ?? ""): \(outcome.status)") }
            XCTAssertTrue(reason.contains("is not running") && reason.contains("nothing was sent"), reason)
            XCTAssertNil(outcome.failureKind, "AppProcessGone は種別なし(検証・操作の断りと同じ)")
            XCTAssertFalse(log.entries.contains { $0.hasPrefix("primary.swipe") || $0.hasPrefix("primary.type") || $0.contains("back") }, "\(log.entries)")
        }
    }

    /// 陰性対照: 居る・答えられない・自分の画面なら従来どおり送る(back は届く)
    func testBackIsStillSentWhenTheProcessRunsOrCannotBeAsked() async {
        for running in [Optional(true), nil] {
            let (executor, _, _) = make(owner: other, running: running)
            let outcome = await executor.execute(FlowStep(action: "back"))
            if case .failed(let reason) = outcome.status { XCTAssertFalse(reason.contains("is not running"), reason) }
        }
        let (same, _, _) = make(owner: app, running: false)
        let outcome = await same.execute(FlowStep(action: "back"))
        if case .failed(let reason) = outcome.status { XCTAssertFalse(reason.contains("is not running"), reason) }
    }

    // MARK: - select の空要素の理由

    func testSelectEmptyReasonNamesTheStopWhenTheScenarioStoppedTheApp() async {
        let (executor, _, _) = make(owner: other, running: false)
        executor.appUnderTestLife.noteStopped(by: "terminateApp")
        executor.launchedBundleID = nil  // terminateApp の後は起こした印が無い(AppProcessGone の対象外 = 止めた側の経路)
        let outcome = await executor.execute(FlowStep(action: "select", locator: FlowLocator(id: "missing"), timeout: 0.1))
        guard case .skipped(let reason) = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertTrue(reason.contains("this scenario stopped it with terminateApp()"), reason)
        XCTAssertTrue(reason.contains("select returned an empty element"), reason)
        let (plain, _, _) = make(owner: app, running: true)
        let normal = await plain.execute(FlowStep(action: "select", locator: FlowLocator(id: "missing"), timeout: 0.1))
        guard case .skipped(let normalReason) = normal.status else { return XCTFail("\(normal.status)") }
        XCTAssertEqual(normalReason, StepExecutor.selectNotFoundReason)
    }
}
