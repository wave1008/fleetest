// 待ち付きの手の相手が**登録の無い**システムアラートのボタンなら、アプリの木を `waitSeconds` いっぱい探さずに待ちを打ち切り、
// SpringBoard の木で押す。実測(Apple マップの起動直後 `tap '許可しない' waitSeconds: 10`): 打ち切りが無いと 12 秒。
// 照会は前面にアラートがあるときだけ木を読む・1 秒に1問まで(`unregisteredAlertCheckInterval`)

import XCTest
@testable import FTCore

final class UnregisteredAlertTargetEarlyExitTests: XCTestCase {
    private func button(ref: Int, _ label: String) -> ElementInfo {
        ElementInfo(ref: ref, type: "button", identifier: nil, label: label, value: nil,
                    placeholder: nil, enabled: true,
                    frame: FTRect(x: 10, y: 100, width: 100, height: 40), depth: 1)
    }

    private func makeExecutor(log: CallLog, alertInFront: Bool, registered: Bool = false) -> StepExecutor {
        let primary = FakeAppDriver(name: "primary", log: log, snapshotElements: [[button(ref: 1, "地図")]])
        let fallback = FakeAppDriver(name: "fallback", log: log,
                                     snapshotElements: [alertInFront ? [button(ref: 7, "許可しない")] : []])
        fallback.systemAlertFrames = [SystemAlertProbeResponse(present: alertInFront, title: "位置情報", buttons: ["許可しない"])]
        let executor = StepExecutor(driver: primary, fallbackDriver: fallback, isAndroid: false, tunables: RunTunables())
        if registered { executor.systemAlertWatchlist.register(SystemAlertRule(alert: "*写真*", button: "許可")) }
        return executor
    }

    /// アラートのボタンが相手: 待ちを打ち切って SpringBoard 側で押す(10 秒待たない)
    func testWaitEndsEarlyAndTapsTheAlertButton() async throws {
        let log = CallLog()
        let executor = makeExecutor(log: log, alertInFront: true)
        let step = FlowStep(action: "tap", locator: FlowLocator(label: "許可しない"), timeout: 10)

        let started = ContinuousClock.now
        let outcome = await executor.execute(step)
        let elapsed = ContinuousClock.now - started

        guard case .passed = outcome.status else { return XCTFail("\(outcome.status) \(log.entries)") }
        XCTAssertTrue(log.entries.contains { $0.hasPrefix("fallback.tap") }, "\(log.entries)")
        XCTAssertLessThan(elapsed, .seconds(3), "待ちを打ち切っていない: \(elapsed)")
    }

    /// アラートが無ければ打ち切らない(相手が後から出る本物の待ちを縮めない)。照会は 1 秒に1問まで
    func testWithoutAnAlertTheWaitRunsAndProbesAreThrottled() async throws {
        let log = CallLog()
        let executor = makeExecutor(log: log, alertInFront: false)
        let step = FlowStep(action: "tap", locator: FlowLocator(label: "許可しない"), timeout: 2.5)

        let started = ContinuousClock.now
        let outcome = await executor.execute(step)
        let elapsed = ContinuousClock.now - started

        guard case .failed = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertGreaterThanOrEqual(elapsed, .seconds(2.5), "待ちを縮めた: \(elapsed)")
        // 待ちの間の照会は 2.5 秒で 3 問まで(+ 失敗時の1問)。毎周(0.1 秒刻み)聞くと 10 を超える
        let probes = log.entries.filter { $0 == "fallback.systemAlert" }.count
        XCTAssertLessThanOrEqual(probes, 5, "\(log.entries)")
    }

    /// 照会が落ちる構成(実機の token 無し等): 待ちの後に通った手へ注記を残さず、その待ちの間はもう聞かない
    func testFailedCheckLeavesNoNoteAndStopsAsking() async throws {
        struct ProbeDown: Error, LocalizedError { var errorDescription: String? { "HTTP 401 unauthorized" } }
        let log = CallLog()
        var late = button(ref: 2, "経路")
        late.type = "textField"
        let primary = FakeAppDriver(name: "primary", log: log,
                                    snapshotElements: [[], [], [], [], [], [], [late]])
        let fallback = FakeAppDriver(name: "fallback", log: log, snapshotElements: [[]])
        fallback.systemAlertError = ProbeDown()
        let executor = StepExecutor(driver: primary, fallbackDriver: fallback, isAndroid: false, tunables: RunTunables())
        // 指で触る手は待ちの後に撃つ直前の1問(DR-298)が別にあり、そちらは落ちた跡を残す。ここは触らない手で見る
        let step = FlowStep(action: "type", locator: FlowLocator(label: "経路"), text: "x", timeout: 5)

        let outcome = await executor.execute(step)

        guard case .passed = outcome.status else { return XCTFail("\(outcome.status) \(log.entries)") }
        XCTAssertFalse(outcome.notes.contains(.systemAlertProbeFailed), "\(outcome.notes)")
        XCTAssertEqual(log.entries.filter { $0 == "fallback.systemAlert" }.count, 1, "\(log.entries)")
    }

    /// 登録が残っていても聞く(登録は1枚押した後も残る)。見るだけなので、登録のボタンも相手のボタンもここでは押さない
    func testRemainingRegistrationDoesNotHideTheTargetOnTheAlert() async throws {
        let log = CallLog()
        let executor = makeExecutor(log: log, alertInFront: true, registered: true)
        let hit = await executor.targetIsOnUnregisteredSystemAlert(
            step: FlowStep(action: "tap", locator: FlowLocator(label: "許可しない"), timeout: 10),
            action: "tap", phase: &dummyPhase)
        XCTAssertEqual(hit, true, "\(log.entries)")
        XCTAssertFalse(log.entries.contains { $0.hasPrefix("fallback.tap") }, "\(log.entries)")
    }

    /// select は掴むだけ = SpringBoard のセッションを張らない
    func testSelectIsNotChecked() async throws {
        let log = CallLog()
        let executor = makeExecutor(log: log, alertInFront: true)
        let hit = await executor.targetIsOnUnregisteredSystemAlert(
            step: FlowStep(action: "select", locator: FlowLocator(label: "許可しない"), timeout: 10),
            action: "select", phase: &dummyPhase)
        XCTAssertNil(hit)
        XCTAssertFalse(log.entries.contains("fallback.systemAlert"), "\(log.entries)")
    }

    /// `scroll:` 付きでも、始点の読みで相手がアラートの中なら1本も払わずに押す
    func testScrollSearchDoesNotSwipeBehindTheAlert() async throws {
        let log = CallLog()
        let executor = makeExecutor(log: log, alertInFront: true)
        let step = FlowStep(action: "tap", locator: FlowLocator(label: "許可しない"), direction: "up", timeout: 10)

        let outcome = await executor.execute(step)

        guard case .passed = outcome.status else { return XCTFail("\(outcome.status) \(log.entries)") }
        XCTAssertFalse(log.entries.contains { $0.hasPrefix("primary.swipe") || $0.hasPrefix("primary.drag") }, "\(log.entries)")
        XCTAssertTrue(log.entries.contains { $0.hasPrefix("fallback.tap") }, "\(log.entries)")
    }

    /// 対象がアプリの木に在る回は聞かない。`notExist` の前奏は対象外
    func testScrollSearchAsksOnlyWhenTheTargetIsMissingAndNotForNotExists() async throws {
        let log = CallLog()
        let executor = makeExecutor(log: log, alertInFront: true)
        _ = await executor.execute(FlowStep(assert: "exists", locator: FlowLocator(label: "地図"), direction: "up", timeout: 2))
        XCTAssertFalse(log.entries.contains("fallback.systemAlert"), "\(log.entries)")

        let absentLog = CallLog()
        let absent = makeExecutor(log: absentLog, alertInFront: false)
        _ = await absent.execute(FlowStep(assert: "notExists", locator: FlowLocator(label: "無い"), direction: "up",
                                          timeout: 0, maxSwipes: 1))
        XCTAssertTrue(absentLog.entries.contains { $0.hasPrefix("primary.swipe") }, "\(absentLog.entries)")
    }

    private var dummyPhase = StepExecutor.PhaseAccumulator()
}
