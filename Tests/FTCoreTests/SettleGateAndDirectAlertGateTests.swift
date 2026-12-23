// waitForSettle も「対象アプリが前面に居ない・居なくなった」の門を通ること、FlowStep を通らない操作の前の
// iosAlertHandler の門、登録を使い切った後の失敗文、openURL の起こし直しの記録の判定

import XCTest
@testable import FTCore

final class SettleGateAndDirectAlertGateTests: XCTestCase {
    private func alertTree() -> [ElementInfo] {
        [ElementInfo(ref: 100, type: "alert", identifier: nil, label: "写真ライブラリへのアクセス", value: nil,
                     placeholder: nil, enabled: true, frame: FTRect(x: 0, y: 0, width: 300, height: 200), depth: 0),
         ElementInfo(ref: 9, type: "button", identifier: nil, label: "許可しない", value: nil, placeholder: nil,
                     enabled: true, frame: FTRect(x: 1, y: 1, width: 10, height: 10), depth: 1)]
    }

    private let settle = FlowStep(action: "waitForSettle", timeout: 1)

    // MARK: - waitForSettle の前面の門

    private func ios(inFront: Bool) -> (StepExecutor, CallLog) {
        let log = CallLog()
        let primary = FakeAppDriver(name: "primary", log: log, snapshotElements: [[]])
        let fallback = FakeAppDriver(name: "fallback", log: log, snapshotElements: [[]])
        fallback.appForeground = inFront
        let executor = StepExecutor(driver: primary, fallbackDriver: fallback, isAndroid: false, tunables: RunTunables())
        executor.noteAppLaunched(bundleID: "com.example.app")
        executor.noteAppMayHaveLeft(true)
        return (executor, log)
    }

    func testWaitForSettleIsRefusedWhileTheAppIsNotInFront() async {
        let (executor, log) = ios(inFront: false)
        let outcome = await executor.execute(settle)
        guard case .failed(let message) = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertEqual(outcome.failureKind, .appInBackground)
        XCTAssertTrue(message.contains("not in the foreground"), message)
        XCTAssertFalse(log.entries.contains { $0.contains("waitForSettle") || $0.contains("snapshot") }, "\(log.entries)")
    }

    func testWaitForSettleRunsWhenTheAppIsInFront() async {
        let (executor, _) = ios(inFront: true)
        let outcome = await executor.execute(settle)
        guard case .passed = outcome.status else { return XCTFail("\(outcome.status)") }
    }

    private func android(running: Bool) -> StepExecutor {
        let driver = FakeAppDriver(name: "primary", log: CallLog(), snapshotElements: [[]])
        driver.sessionBundleIDs = ["com.example.launcher"]
        let executor = StepExecutor(driver: driver, isAndroid: true, tunables: RunTunables())
        executor.noteAppLaunched(bundleID: "com.example.app")
        executor.launchedBundleID = "com.example.app"
        executor.appProcessRunning = { _ in running }
        return executor
    }

    /// Android: 止めていないのにプロセスが居ない = 前面の別のアプリの静止で ✅ にしない
    func testAndroidBareWaitForSettleIsRefusedWhenTheAppProcessIsGone() async {
        let outcome = await android(running: false).execute(settle)
        guard case .failed(let message) = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertTrue(message.contains("is not running"), message)
    }

    func testAndroidBareWaitForSettleRunsOverAnotherAppWhileTheProcessIsAlive() async {
        let outcome = await android(running: true).execute(settle)
        guard case .passed = outcome.status else { return XCTFail("\(outcome.status)") }
    }

    // MARK: - FlowStep を通らない操作の前の登録の門

    /// `closes` = ボタンを押せばアラートが消える(false = 出たまま)
    private func gate(rule: SystemAlertRule?, closes: Bool = true) async throws -> ((message: String, kind: StepFailureKind)?, CallLog, StepExecutor) {
        let log = CallLog()
        let primary = FakeAppDriver(name: "primary", log: log, snapshotElements: [[]])
        let fallback = FakeAppDriver(name: "fallback", log: log, snapshotElements: [alertTree()])
        fallback.systemAlertFrames = [SystemAlertProbeResponse(present: true, title: "写真ライブラリへのアクセス", buttons: ["許可しない"]),
                                      SystemAlertProbeResponse(present: !closes, buttons: ["許可しない"])]
        var tunables = RunTunables()
        tunables.defaultTimeout = 0.3
        let executor = StepExecutor(driver: primary, fallbackDriver: fallback, isAndroid: false, tunables: tunables)
        if let rule { executor.systemAlertWatchlist.register(rule) }
        let refusal = try await executor.registeredAlertRefusalBeforeDirectOperation(action: "home")
        return (refusal, log, executor)
    }

    func testRegisteredAlertIsClosedBeforeADirectOperation() async throws {
        let (refusal, log, executor) = try await gate(rule: SystemAlertRule(alert: "*写真*", button: "許可しない"))
        XCTAssertNil(refusal?.message)
        XCTAssertTrue(log.entries.contains { $0.hasPrefix("fallback.tap") }, "\(log.entries)")
        XCTAssertEqual(executor.systemAlertWatchlist.pressedCount, 1)
    }

    func testUnmatchedRegistrationRefusesWithoutPressingAnything() async throws {
        let (refusal, log, _) = try await gate(rule: SystemAlertRule(alert: "*写真*", button: "フルアクセスを許可"),
                                               closes: false)
        XCTAssertEqual(refusal?.kind, .systemUICovered)
        XCTAssertFalse(log.entries.contains { $0.hasPrefix("fallback.tap") }, "\(log.entries)")
    }

    func testWithoutRegistrationNothingIsAskedOrPressed() async throws {
        let (refusal, log, _) = try await gate(rule: nil)
        XCTAssertNil(refusal?.message)
        XCTAssertEqual(log.entries, [])
    }

    // MARK: - 失敗文

    func testGuidanceAfterTheRegistrationWasUsedDoesNotSayNoneIsRegistered() {
        let guidance = SystemUIGate.AlertGuidance.scenario
        XCTAssertEqual(guidance.afterPresses(0), guidance)
        XCTAssertFalse(guidance.afterPresses(1).registration.contains("no iosAlertHandler is registered"))
        XCTAssertTrue(guidance.afterPresses(1).registration.contains("already pressed a button"))
        let other = SystemUIGate.AlertGuidance(registration: "", remedy: "x")
        XCTAssertEqual(other.afterPresses(1), other)
    }

    func testReasonlessRefusalDoesNotAdviseRegisteringToSomeoneWhoDid() {
        let refused = DriverError.badResponse(status: 422, body: "a system alert is in front" + SystemUIGate.bridgeAlertHandlerAdvice)
        func text(registered: Bool, used: Bool) -> String {
            StepExecutor.noteAlertRegistration(refused, registered: registered, used: used, canClose: true).localizedDescription
        }
        XCTAssertFalse(text(registered: true, used: false).contains("closes it automatically"))
        XCTAssertTrue(text(registered: true, used: false).contains("is registered, but"))
        XCTAssertFalse(text(registered: false, used: true).contains("closes it automatically"))
        XCTAssertTrue(text(registered: false, used: true).contains("already pressed a button"))
        XCTAssertTrue(text(registered: false, used: false).contains("closes it automatically"))
    }

    // MARK: - openURL の起こし直し

    func testOpenURLRelaunchCountsAsAnUnexplainedAbsenceOnlyForTheLaunchedTarget() {
        func note(_ command: String, started: String?, life: AppUnderTestLife) -> Bool {
            UnobservedAppProcessLoss.shouldNoteAbsentBeforeLaunch(
                command: command, launchedBundleID: started, target: "a", lifeBeforeLaunch: life,
                installedSinceLaunch: false, bridgeRefused: true)
        }
        XCTAssertTrue(note("openURL", started: "a", life: .launched))
        XCTAssertFalse(note("openURL", started: nil, life: .launched))
        XCTAssertFalse(note("restartApp", started: "a", life: .launched))
        XCTAssertTrue(UnobservedAppProcessLoss.absentBeforeLaunchNotice(bundleID: "a", command: "openURL")
            .contains("just before openURL()"))
    }
}
