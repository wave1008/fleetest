// iosAlertHandler の押す要求が届いたか分からないまま失敗した回は、同じ題名のアラートを押し直さない(DR-136)。
// 閉じたら1枚に数えて進み、残れば「届いたか分からない」と言って落ちる。押していないと分かる断りは従来どおり押し直す。

import XCTest
@testable import FTCore

final class SystemAlertUnknownPressTests: XCTestCase {
    private let title = "“マップ”に位置情報の使用を許可しますか?"
    private let other = "“マップ”に連絡先へのアクセスを許可しますか?"
    private let lost = DriverError.bridgeUnreachable(context: DriverErrorContext(bridge: .iosXCUITest, physicalDevice: false), detail: "the request timed out")

    private func element(_ ref: Int, _ type: String, _ label: String?, id: String? = nil) -> ElementInfo {
        ElementInfo(ref: ref, type: type, identifier: id, label: label, value: nil, placeholder: nil, enabled: true,
                    frame: FTRect(x: 20, y: 100, width: 100, height: 40), depth: 0)
    }

    private func alert(_ title: String, ref: Int = 9) -> [ElementInfo] { [element(1, "alert", title), element(ref, "button", "許可しない")] }

    /// `fronts` = 照会の答えの列(nil = アラート無し)・`trees` = 木の列。どちらも尽きたら最後を繰り返す
    private func run(errors: [Error], fronts: [String?], trees: [[ElementInfo]], times: Int = 2, window: Duration = .seconds(1),
                     assert: Bool, timeout: Double = 3, tapDelay: Duration? = nil, primaryTrees: [[ElementInfo]]? = nil) async -> (outcome: StepOutcome, log: [String], executor: StepExecutor, notes: [String]) {
        let log = CallLog(), notes = LockedValue<[String]>([])
        let primary = FakeAppDriver(name: "primary", log: log, snapshotElements: primaryTrees ?? [[element(1, "button", "対象", id: "target")]])
        let fallback = FakeAppDriver(name: "fallback", log: log, snapshotElements: trees)
        fallback.tapDelay = tapDelay
        fallback.tapErrors = errors
        fallback.systemAlertFrames = fronts.map { SystemAlertProbeResponse(present: $0 != nil, title: $0, buttons: $0 == nil ? [] : ["許可しない"]) }
        let executor = StepExecutor(driver: primary, fallbackDriver: fallback, isAndroid: false, tunables: RunTunables())
        executor.alertClosingWindow = window
        executor.onSystemAlertDismissed = { note in notes.withLock { $0.append(note) } }
        executor.systemAlertWatchlist.register(SystemAlertRule(alert: "*位置情報*||*連絡先*", button: "許可しない", times: times))
        let step = assert ? FlowStep(assert: "exists", locator: FlowLocator(id: "target"), timeout: timeout)
            : FlowStep(action: "tap", locator: FlowLocator(id: "target"), timeout: timeout)
        let outcome = await executor.execute(step)
        return (outcome, log.entries, executor, notes.withLock { $0 })
    }

    private func taps(_ log: [String]) -> [String] { log.filter { $0.hasPrefix("fallback.tap") } }

    /// 押し直さず、閉じたら進む。`times: 1` の登録はその1枚で外れる
    func testAPressWithoutAnAnswerIsNotSentAgain() async {
        for assert in [false, true] {
            let (outcome, log, executor, notes) = await run(errors: [lost], fronts: [title, title, title, nil], trees: [alert(title)], times: 1, assert: assert)
            guard case .passed = outcome.status else { XCTFail("assert=\(assert) \(outcome.status)"); continue }
            XCTAssertEqual(taps(log), ["fallback.tap(ref:9)"], "assert=\(assert)")
            XCTAssertNil(executor.uncertainAlertPress)
            XCTAssertFalse(executor.systemAlertWatchlist.isWatching, "閉じた1枚を数えていない")
            XCTAssertEqual(notes.count, 1)
            XCTAssertTrue(notes.first?.contains("whether it reached the alert is unknown") ?? false, "\(notes)")
        }
    }

    /// 残り続けるなら、閉じる窓を過ぎても押し直さずに落とし、分からないことを言う
    func testAnAlertThatStaysFailsWithoutASecondPress() async {
        for assert in [false, true] {
            let (outcome, log, _, _) = await run(errors: [lost], fronts: [title], trees: [alert(title)], window: .milliseconds(50), assert: assert, timeout: 1)
            guard case .failed(let text) = outcome.status else { XCTFail("assert=\(assert) \(outcome.status)"); continue }
            XCTAssertEqual(outcome.failureKind, .systemUICovered)
            XCTAssertEqual(taps(log).count, 1, "assert=\(assert)")
            XCTAssertFalse(log.contains { $0.hasPrefix("primary.tap") }, "\(log)")
            XCTAssertTrue(text.contains("whether it reached the alert is unknown"), text)
            XCTAssertTrue(text.contains("It was not pressed again"), text)
        }
    }

    /// 応答待ちだけで予算を使い切っても、閉じたアラートを赤にしない
    func testTheBudgetSpentOnTheLostAnswerDoesNotFailAClosedAlert() async {
        for assert in [false, true] {
            let (outcome, log, _, _) = await run(errors: [lost], fronts: [title, title, nil], trees: [alert(title)], assert: assert, timeout: 0.2, tapDelay: .milliseconds(400))
            guard case .passed = outcome.status else { XCTFail("assert=\(assert) \(outcome.status) \(log)"); continue }
            XCTAssertEqual(taps(log).count, 1)
        }
        var budget = AlertGateBudget(deadline: .now, window: .seconds(1))
        let pressed = ContinuousClock.now.advanced(by: .seconds(10))
        budget.noteUncertainPress(at: pressed)
        XCTAssertEqual(budget.deadline, pressed.advanced(by: .seconds(1)))
        budget.noteUncertainPress(at: pressed.advanced(by: .seconds(-5)))
        XCTAssertEqual(budget.deadline, pressed.advanced(by: .seconds(1)), "縮めない")
    }

    /// 閉じた後に出た別の題名は押す。数は2枚
    func testTheNextAlertWithAnotherTitleIsPressed() async {
        for assert in [false, true] {
            let (outcome, log, executor, _) = await run(errors: [lost], fronts: [title, other, other, nil],
                                                        trees: [alert(title), alert(other, ref: 8), []], assert: assert)
            guard case .passed = outcome.status else { XCTFail("assert=\(assert) \(outcome.status) \(log)"); continue }
            XCTAssertEqual(taps(log), ["fallback.tap(ref:9)", "fallback.tap(ref:8)"])
            XCTAssertFalse(executor.systemAlertWatchlist.isWatching, "2枚とも数える")
        }
    }

    /// 応答待ちで予算を使い切った後に出た別の題名も、閉じ終わるのを見る間に押す
    func testTheNextAlertIsPressedEvenAfterTheBudgetRanOut() async {
        for assert in [false, true] {
            let (outcome, log, _, _) = await run(errors: [lost], fronts: [title, other, other, nil], trees: [alert(title), alert(other, ref: 8), []],
                                                 assert: assert, timeout: 0.2, tapDelay: .milliseconds(400))
            guard case .passed = outcome.status else { XCTFail("assert=\(assert) \(outcome.status) \(log)"); continue }
            XCTAssertEqual(taps(log), ["fallback.tap(ref:9)", "fallback.tap(ref:8)"])
        }
    }

    /// 前面が別の題名に替わっても、押した相手が木に残っていれば閉じたと読まない(照会は最前面の1枚しか返さない)
    func testAnAlertLeftBehindAnotherOneIsNotPressedAgain() async {
        for assert in [false, true] {
            let both = [element(3, "alert", other), element(8, "button", "あとで")] + alert(title)
            let (outcome, log, executor, _) = await run(errors: [lost], fronts: [title, other], trees: [alert(title), both], window: .milliseconds(50),
                                                        assert: assert, timeout: 1)
            XCTAssertEqual(outcome.failureKind, .systemUICovered, "\(outcome.status)")
            XCTAssertEqual(taps(log), ["fallback.tap(ref:9)"], "assert=\(assert)")
            XCTAssertNotNil(executor.uncertainAlertPress)
        }
    }

    /// 検証・操作が対象を探している途中で押し、応答を失っている間に閉じた回は、押す前の画面で「見つからない」と落とさない
    func testAPressDuringTheSearchIsFollowedByAFreshLook() async {
        for assert in [false, true] {
            // 照会は入口では「無し」。対象はアラートが閉じてから現れる
            let waiting = [element(5, "staticText", "読み込み中")]
            let log = CallLog()
            let primary = FakeAppDriver(name: "primary", log: log, snapshotElements: [waiting])
            let fallback = FakeAppDriver(name: "fallback", log: log, snapshotElements: [alert(title)])
            fallback.tapErrors = [lost]
            fallback.tapDelay = .milliseconds(400)
            fallback.beforeTapReturns = { [target = element(1, "button", "対象", id: "target")] in primary.snapshotElements = [[target]] }
            fallback.systemAlertFrames = [SystemAlertProbeResponse(present: false)]
            let executor = StepExecutor(driver: primary, fallbackDriver: fallback, isAndroid: false, tunables: RunTunables())
            executor.systemAlertWatchlist.register(SystemAlertRule(alert: "*位置情報*", button: "許可しない"))
            let outcome = await executor.execute(assert ? FlowStep(assert: "exists", locator: FlowLocator(id: "target"), timeout: 0.3)
                                                 : FlowStep(action: "tap", locator: FlowLocator(id: "target"), timeout: 0.3))
            guard case .passed = outcome.status else { XCTFail("assert=\(assert) \(outcome.status) \(log.entries)"); continue }
            XCTAssertEqual(taps(log.entries).count, 1)
        }
    }

    /// 押した後の照会も失敗し続ける回は「覆われていない」と読まず、裏のアプリの対象を操作しない・緑にもしない
    func testAFailedProbeAfterTheLostPressDoesNotLetTheStepGoOn() async {
        for step in [FlowStep(action: "tap", locator: FlowLocator(id: "target"), timeout: 0.3), FlowStep(action: "tap", locator: FlowLocator(id: "target"), timeout: 0),
                     FlowStep(action: "type", locator: FlowLocator(id: "target"), text: "a", timeout: 0.3),
                     FlowStep(assert: "exists", locator: FlowLocator(id: "target"), timeout: 1)] {
            let log = CallLog()
            let primary = FakeAppDriver(name: "primary", log: log, snapshotElements: [[element(5, "staticText", "読み込み中")]])
            let fallback = FakeAppDriver(name: "fallback", log: log, snapshotElements: [alert(title)])
            fallback.tapErrors = [lost]
            fallback.beforeTapReturns = { [target = element(1, "textField", "対象", id: "target")] in primary.snapshotElements = [[target]] }
            fallback.systemAlertFrames = [SystemAlertProbeResponse(present: false)]
            fallback.systemAlertFailsAfter = step.assert == nil ? 1 : 0
            let executor = StepExecutor(driver: primary, fallbackDriver: fallback, isAndroid: false, tunables: RunTunables())
            executor.alertClosingWindow = .milliseconds(100)
            executor.systemAlertWatchlist.register(SystemAlertRule(alert: "*位置情報*", button: "許可しない"))
            let outcome = await executor.execute(step)
            XCTAssertEqual(outcome.failureKind, .systemUICovered, "\(outcome.status) \(log.entries)")
            XCTAssertEqual(taps(log.entries).count, 1)
            XCTAssertFalse(log.entries.contains { $0.hasPrefix("primary.tap") || $0.hasPrefix("primary.type") }, "\(log.entries)")
        }
    }

    private func probe(_ title: String?) -> SystemAlertProbeResponse {
        SystemAlertProbeResponse(present: title != nil, title: title, buttons: title == nil ? [] : ["許可しない"])
    }

    /// 検証の門: 1枚を普通に押した後、同じ題名の次の1枚で応答を失い、照会も落ちた回を「消えた」と読んで緑にしない
    func testTheGateDoesNotPassWhenTheSecondPressIsLostAndTheProbeFails() async {
        let log = CallLog()
        let primary = FakeAppDriver(name: "primary", log: log, snapshotElements: [[element(1, "button", "対象", id: "target")]])
        let fallback = FakeAppDriver(name: "fallback", log: log, snapshotElements: [alert(title)])
        fallback.beforeTapReturns = { [lost] in if log.entries.filter({ $0.hasPrefix("fallback.tap") }).count == 2 { fallback.tapErrors = [lost] } }
        fallback.systemAlertFrames = [probe(title), probe(title)]
        fallback.systemAlertFailsAfter = 2
        let executor = StepExecutor(driver: primary, fallbackDriver: fallback, isAndroid: false, tunables: RunTunables())
        executor.alertClosingWindow = .zero
        executor.systemAlertWatchlist.register(SystemAlertRule(alert: "*位置情報*", button: "許可しない"))
        let outcome = await executor.execute(FlowStep(assert: "exists", locator: FlowLocator(id: "target"), timeout: 1))
        XCTAssertEqual(taps(log.entries).count, 2, "2枚目まで押していない = 狙った経路を通っていない \(log.entries)")
        XCTAssertNotNil(executor.uncertainAlertPress)
        XCTAssertEqual(outcome.failureKind, .systemUICovered, "\(outcome.status)")
    }

    /// 検証の途中で押した相手は閉じたが、門の最初の照会が落ち、登録の無い別のアラートが前面の回を緑にしない
    func testAnotherAlertBehindAFailedProbeIsNotPassedOver() async {
        let log = CallLog()
        let primary = FakeAppDriver(name: "primary", log: log, snapshotElements: [[element(5, "staticText", "読み込み中")]])
        let fallback = FakeAppDriver(name: "fallback", log: log, snapshotElements: [alert(title)])
        fallback.tapErrors = [lost]
        fallback.beforeTapReturns = { [target = element(1, "button", "対象", id: "target"), after = [element(3, "alert", "通知の送信"), element(8, "button", "あとで")]] in
            primary.snapshotElements = [[target]]
            fallback.snapshotElements = [after]
        }
        fallback.systemAlertFrames = [SystemAlertProbeResponse(present: true, title: "通知の送信", buttons: ["あとで"])]
        fallback.systemAlertFailingCalls = [1]
        let executor = StepExecutor(driver: primary, fallbackDriver: fallback, isAndroid: false, tunables: RunTunables())
        executor.systemAlertWatchlist.register(SystemAlertRule(alert: "*位置情報*", button: "許可しない"))
        let outcome = await executor.execute(FlowStep(assert: "exists", locator: FlowLocator(id: "target"), timeout: 1))
        XCTAssertEqual(taps(log.entries).count, 1, "\(log.entries)")
        XCTAssertEqual(outcome.failureKind, .systemUICovered, "\(outcome.status)")
    }

    /// 対象探しの途中で押した相手が残り、対象が並んで出た別のアラートのボタンの回は、そのボタンだけを押す(同じ指定の裏のアプリの要素は押さない)
    func testATargetOnAnotherAlertIsTakenFromTheAlertTree() async {
        let log = CallLog()
        let primary = FakeAppDriver(name: "primary", log: log, snapshotElements: [[element(5, "staticText", "読み込み中")]])
        let fallback = FakeAppDriver(name: "fallback", log: log, snapshotElements: [alert(title)])
        fallback.tapErrors = [lost]
        fallback.beforeTapReturns = { [behind = element(1, "button", "あとで通知"),
                                       both = [element(3, "alert", "通知の送信"), element(8, "button", "あとで通知")] + alert(title)] in
            primary.snapshotElements = [[behind]]
            fallback.snapshotElements = [both]
        }
        fallback.systemAlertFrames = [probe(nil), probe(title)]
        let executor = StepExecutor(driver: primary, fallbackDriver: fallback, isAndroid: false, tunables: RunTunables())
        executor.systemAlertWatchlist.register(SystemAlertRule(alert: "*位置情報*", button: "許可しない"))
        let outcome = await executor.execute(FlowStep(action: "tap", locator: FlowLocator(label: "あとで", labelMatch: .contains), timeout: 1))
        guard case .passed = outcome.status else { return XCTFail("\(outcome.status) \(log.entries)") }
        XCTAssertEqual(taps(log.entries), ["fallback.tap(ref:9)", "fallback.tap(ref:8)"])
        XCTAssertFalse(log.entries.contains { $0.hasPrefix("primary.tap") }, "\(log.entries)")
    }

    /// 門の木では対象が別のアラートに見えたが、撮り直した木では消えていた回は、同じ指定の裏のアプリの要素を操作しない
    func testATargetThatLeftTheAlertTreeIsNotTakenFromTheApp() async {
        let log = CallLog()
        let primary = FakeAppDriver(name: "primary", log: log, snapshotElements: [[element(5, "staticText", "読み込み中")]])
        let fallback = FakeAppDriver(name: "fallback", log: log, snapshotElements: [alert(title)])
        fallback.tapErrors = [lost]
        fallback.beforeTapReturns = { [behind = element(1, "button", "あとで"), mine = alert(title),
                                       both = [element(3, "alert", "通知の送信"), element(8, "button", "あとで")] + alert(title)] in
            primary.snapshotElements = [[behind]]
            fallback.snapshotElements = Array(repeating: mine, count: fallback.snapshotCallCount) + [both, mine]
        }
        fallback.systemAlertFrames = [probe(nil), probe(title)]
        let executor = StepExecutor(driver: primary, fallbackDriver: fallback, isAndroid: false, tunables: RunTunables())
        executor.systemAlertWatchlist.register(SystemAlertRule(alert: "*位置情報*", button: "許可しない"))
        let outcome = await executor.execute(FlowStep(action: "tap", locator: FlowLocator(label: "あとで"), timeout: 1))
        XCTAssertEqual(outcome.failureKind, .systemUICovered, "\(outcome.status) \(log.entries)")
        XCTAssertEqual(taps(log.entries), ["fallback.tap(ref:9)"])
        XCTAssertFalse(log.entries.contains { $0.hasPrefix("primary.tap") }, "\(log.entries)")
    }

    /// 検証の門: 応答を失った相手は閉じたが、その間に登録の無い別のアラートが出ていた回を、聞き直さずに緑にしない
    func testTheGateAsksAgainAfterTheLostPressIsSettled() async {
        let log = CallLog()
        let primary = FakeAppDriver(name: "primary", log: log, snapshotElements: [[element(1, "button", "対象", id: "target")]])
        let fallback = FakeAppDriver(name: "fallback", log: log, snapshotElements: [alert(title)])
        fallback.beforeTapReturns = { [lost, after = [element(3, "alert", "通知の送信"), element(8, "button", "あとで")]] in
            guard log.entries.filter({ $0.hasPrefix("fallback.tap") }).count == 2 else { return }
            fallback.tapErrors = [lost]
            fallback.snapshotElements = [after]
        }
        fallback.systemAlertFrames = [probe(title), probe(title), probe(title), SystemAlertProbeResponse(present: true, title: "通知の送信", buttons: ["あとで"])]
        fallback.systemAlertFailingCalls = [3]
        let executor = StepExecutor(driver: primary, fallbackDriver: fallback, isAndroid: false, tunables: RunTunables())
        executor.alertClosingWindow = .zero
        executor.systemAlertWatchlist.register(SystemAlertRule(alert: "*位置情報*", button: "許可しない", times: 3))
        let outcome = await executor.execute(FlowStep(assert: "exists", locator: FlowLocator(id: "target"), timeout: 1))
        XCTAssertEqual(taps(log.entries).count, 2, "\(log.entries)")
        XCTAssertNil(executor.uncertainAlertPress)
        XCTAssertEqual(outcome.failureKind, .systemUICovered, "\(outcome.status)")
    }

    /// `waitSeconds: 0` でも、すぐに切れた押しの相手が閉じ終わるのを待つ
    func testAZeroWaitStillSeesTheAlertClose() async {
        let log = CallLog()
        let primary = FakeAppDriver(name: "primary", log: log, snapshotElements: [[element(5, "staticText", "読み込み中")]])
        let fallback = FakeAppDriver(name: "fallback", log: log, snapshotElements: [alert(title)])
        fallback.tapErrors = [lost]
        fallback.beforeTapReturns = { [target = element(1, "button", "対象", id: "target")] in primary.snapshotElements = [[target]] }
        fallback.systemAlertFrames = [probe(nil), probe(title), probe(title), probe(nil)]
        let executor = StepExecutor(driver: primary, fallbackDriver: fallback, isAndroid: false, tunables: RunTunables())
        executor.systemAlertWatchlist.register(SystemAlertRule(alert: "*位置情報*", button: "許可しない"))
        let outcome = await executor.execute(FlowStep(action: "tap", locator: FlowLocator(id: "target"), timeout: 0))
        guard case .passed = outcome.status else { return XCTFail("\(outcome.status) \(log.entries)") }
        XCTAssertEqual(taps(log.entries).count, 1)
    }

    /// 前のステップの押しが不明なまま残り、照会も失敗し続ける回は、アプリの木で解ける対象でも入口で止める
    func testTheNextStepIsStoppedWhileTheProbeKeepsFailing() async {
        let log = CallLog()
        let primary = FakeAppDriver(name: "primary", log: log, snapshotElements: [[element(1, "button", "対象", id: "target")]])
        let fallback = FakeAppDriver(name: "fallback", log: log, snapshotElements: [alert(title)])
        fallback.systemAlertFailsAfter = 0
        let executor = StepExecutor(driver: primary, fallbackDriver: fallback, isAndroid: false, tunables: RunTunables())
        executor.systemAlertWatchlist.register(SystemAlertRule(alert: "*位置情報*", button: "許可しない"))
        executor.uncertainAlertPress = (title, 0, .init(label: "許可しない", reason: "timed out", mayHaveLanded: true), ContinuousClock.now)
        let outcome = await executor.execute(FlowStep(action: "tap", locator: FlowLocator(id: "target"), timeout: 0.3))
        XCTAssertEqual(outcome.failureKind, .systemUICovered, "\(outcome.status)")
        XCTAssertFalse(log.entries.contains { $0.contains(".tap") }, "\(log.entries)")
    }

    /// 消えたと1度読めた後なら、同じ題名の次の1枚は押せる
    func testTheSameTitleIsPressedAfterItWasSeenGone() async throws {
        let (_, _, executor, _) = await run(errors: [lost], fronts: [title, nil], trees: [alert(title)], assert: false)
        XCTAssertNil(executor.uncertainAlertPress)
        executor.alertClosingWindow = .zero
        let fallback = FakeAppDriver(name: "f", log: CallLog(), snapshotElements: [alert(title)])
        let snapshot = try await fallback.snapshot()
        let pressed = await executor.dismissSystemAlert(in: snapshot, via: fallback)
        XCTAssertEqual(pressed, "許可しない")
    }

    /// 題名が読めない瞬間は「消えた」と読まない
    func testAnUnreadableTitleIsNotReadAsGone() async {
        let (_, _, executor, _) = await run(errors: [lost], fronts: [title], trees: [alert(title)], window: .milliseconds(50), assert: false, timeout: 0.3)
        executor.settleUncertainAlertPress(front: SystemAlertProbeResponse(present: true, title: nil, buttons: []))
        executor.settleUncertainAlertPress(front: SystemAlertProbeResponse(present: true, title: other, buttons: ["許可しない"]))
        XCTAssertNotNil(executor.uncertainAlertPress)
        executor.settleUncertainAlertPress(front: SystemAlertProbeResponse(present: false))
        XCTAssertNil(executor.uncertainAlertPress)
    }

    /// 押していないと分かる断りは、従来どおり次の周で押し直す
    func testARefusedPressIsTriedAgain() async {
        let (outcome, log, _, _) = await run(errors: [DriverError.badResponse(status: 422, body: "landscape")],
                                             fronts: [title, title, nil], trees: [alert(title)], assert: false)
        guard case .passed = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertEqual(taps(log).count, 2)
    }

    func testWhichFailuresMayHaveLanded() {
        for status in [500, 502, 504] { XCTAssertTrue(DriverError.systemAlertPressMayHaveLanded(DriverError.badResponse(status: status, body: "")), "\(status)") }
        for status in [400, 404, 409, 422, 503] { XCTAssertFalse(DriverError.systemAlertPressMayHaveLanded(DriverError.badResponse(status: status, body: "")), "\(status)") }
        XCTAssertTrue(DriverError.systemAlertPressMayHaveLanded(lost))
        XCTAssertTrue(DriverError.systemAlertPressMayHaveLanded(URLError(.timedOut)))
        XCTAssertFalse(DriverError.systemAlertPressMayHaveLanded(URLError(.cannotConnectToHost)))
    }

    /// `systemAlertPressMayHaveLanded` が 4xx・503 を「押していない」と読む根拠: ランナーの断りはタップより前にしか無い
    func testTheRunnerNeverRefusesAfterTheTap() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let source = try String(contentsOf: root.appendingPathComponent("Runner/FleetestRunnerUITests/BridgeRouter.swift"), encoding: .utf8)
        let start = try XCTUnwrap(source.range(of: "func handleSystemUITap("))
        let end = try XCTUnwrap(source.range(of: "\n    }\n", range: start.upperBound..<source.endIndex))
        let body = source[start.upperBound..<end.lowerBound]
        let tap = try XCTUnwrap(body.range(of: ".tap()"))
        XCTAssertTrue(body[..<tap.lowerBound].contains("throw "), "走査が断りに届いていない")
        let after = body[tap.upperBound...]
        for word in ["throw", "try", "status:", ".error("] { XCTAssertFalse(after.contains(word), "タップの後に断りうる: \(after)") }
    }
}
