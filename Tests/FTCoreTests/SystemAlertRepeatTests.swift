// `iosAlertHandler` の登録が1枚押した後も残るとき(`times`・DR-372)の実行器の振る舞い:
// 閉じる途中の同じアラートを2枚目と読んで押さないこと・閉じないまま残るなら押すこと・失敗文が観測していないことを言わないこと。

import XCTest
@testable import FTCore

final class SystemAlertRepeatTests: XCTestCase {
    private let title = "“マップ”に位置情報の使用を許可しますか?"

    private func element(_ ref: Int, _ type: String, _ label: String?, id: String? = nil) -> ElementInfo {
        ElementInfo(ref: ref, type: type, identifier: id, label: label, value: nil, placeholder: nil, enabled: true,
                    frame: FTRect(x: 20, y: 100, width: 100, height: 40), depth: 0)
    }

    private func alert(ref: Int = 9) -> [ElementInfo] { [element(1, "alert", title), element(ref, "button", "許可しない")] }

    private func run(trees: [[ElementInfo]], probes: [Bool], max: Int = 2, window: Duration = .seconds(1), assert: Bool = false,
                     timeout: Double = 3) async -> (outcome: StepOutcome, taps: [String], executor: StepExecutor) {
        let log = CallLog()
        let primary = FakeAppDriver(name: "primary", log: log, snapshotElements: [[element(1, "button", "対象", id: "target")]])
        let fallback = FakeAppDriver(name: "fallback", log: log, snapshotElements: trees)
        fallback.systemAlertFrames = probes.map { SystemAlertProbeResponse(present: $0, title: $0 ? title : nil, buttons: $0 ? ["許可しない"] : []) }
        let executor = StepExecutor(driver: primary, fallbackDriver: fallback, isAndroid: false, tunables: RunTunables())
        executor.alertClosingWindow = window
        executor.systemAlertWatchlist.register(SystemAlertRule(alert: "*位置情報*", button: "許可しない", times: max))
        let step = assert ? FlowStep(assert: "exists", locator: FlowLocator(id: "target"), timeout: timeout)
            : FlowStep(action: "tap", locator: FlowLocator(id: "target"), timeout: timeout)
        let outcome = await executor.execute(step)
        return (outcome, log.entries.filter { $0.hasPrefix("fallback.tap") }, executor)
    }

    private func reason(_ outcome: StepOutcome) -> String {
        if case .failed(let message) = outcome.status { return message }
        return "失敗していない: \(outcome.status)"
    }

    /// 押した直後の照会と木にまだ写る同じアラートは押し直さず、消えたら進む(操作でも検証でも)
    func testTheClosingAlertIsNotPressedAgain() async {
        for assert in [false, true] {
            let (outcome, taps, executor) = await run(trees: [alert(), alert(), alert(), []], probes: [true, true, false],
                                                      window: .seconds(5), assert: assert)
            guard case .passed = outcome.status else { return XCTFail("\(outcome.status)") }
            XCTAssertEqual(taps, ["fallback.tap(ref:9)"], "assert=\(assert)")
            XCTAssertTrue(executor.systemAlertWatchlist.isWatching, "1枚目だけなので登録は残る")
        }
    }

    /// 窓を過ぎても同じ題名が前面なら、次の1枚(または閉じなかった)として押す
    func testTheSameTitleIsPressedAgainAfterTheWindow() async {
        let (outcome, taps, executor) = await run(trees: [alert(), alert(ref: 8), []], probes: [true, true, false], window: .zero)
        guard case .passed = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertEqual(taps, ["fallback.tap(ref:9)", "fallback.tap(ref:8)"])
        XCTAssertFalse(executor.systemAlertWatchlist.isWatching)
    }

    /// 閉じたか同じ題名の次の1枚かは観測していないので、「別のアラート」とも「一致しない」とも言わない
    func testAnAlertStillInFrontAfterThePressIsNotCalledAnotherAlert() async {
        for (max, usedUp) in [(1, true), (2, false)] {
            let (outcome, taps, _) = await run(trees: [alert()], probes: [true], max: max, window: .seconds(5), timeout: 0.5)
            let text = reason(outcome)
            XCTAssertEqual(outcome.failureKind, .systemUICovered)
            XCTAssertEqual(taps.count, 1, text)
            XCTAssertTrue(text.contains("it did not close, or another one with that title opened"), text)
            XCTAssertFalse(text.contains("this is another alert"), text)
            XCTAssertFalse(text.contains("None of the registered"), text)
            XCTAssertEqual(text.contains("already been used up"), usedUp, text)
        }
    }

    /// 登録が残っていても、別のアラートのボタンを相手にした scroll 付きの手は裏のアプリを払わない(DR-359)・待ち切らずに押す
    func testAnotherAlertsButtonIsPressedWithoutScrollingTheAppBehindIt() async {
        let log = CallLog()
        let primary = FakeAppDriver(name: "primary", log: log, snapshotElements: [[element(1, "button", "地図")]])
        let fallback = FakeAppDriver(name: "fallback", log: log, snapshotElements: [[element(1, "alert", "通知の送信"), element(7, "button", "あとで")]])
        fallback.systemAlertFrames = [SystemAlertProbeResponse(present: true, title: "通知の送信", buttons: ["あとで"])]
        let executor = StepExecutor(driver: primary, fallbackDriver: fallback, isAndroid: false, tunables: RunTunables())
        executor.systemAlertWatchlist.register(SystemAlertRule(alert: "*位置情報*", button: "許可しない"))
        let started = ContinuousClock.now
        let outcome = await executor.execute(FlowStep(action: "tap", locator: FlowLocator(label: "あとで"), direction: "down", timeout: 8))
        guard case .passed = outcome.status else { return XCTFail("\(outcome.status) \(log.entries)") }
        XCTAssertFalse(log.entries.contains { $0.hasPrefix("primary.swipe") || $0.hasPrefix("primary.drag") || $0.hasPrefix("primary.scroll") }, "\(log.entries)")
        XCTAssertLessThan(ContinuousClock.now - started, .seconds(4))
    }

    /// 検証: 押しても消えないアラートは、枚数が大きくても予算で落ちる
    func testAnAssertionGivesUpWithinItsBudget() async {
        let started = ContinuousClock.now
        let (outcome, _, _) = await run(trees: [alert()], probes: [true], max: 100_000, window: .zero, assert: true, timeout: 0.5)
        XCTAssertEqual(outcome.failureKind, .systemUICovered)
        XCTAssertLessThan(ContinuousClock.now - started, .seconds(5))
    }

    /// 検証: 1枚目が閉じ終わった直後に出た登録済みの2枚目を、照合せずに「一致しない」と落とさない
    func testAnAssertionGoesOnToTheNextRegisteredAlert() async {
        for timeout in [3.0, 0] { await assertGoesOnToTheNextRegisteredAlert(timeout: timeout) }
    }

    /// 押さずに待ちの上限で終わった回は、登録が当たるのに「一致しない」と言わない
    func testAMatchingRegistrationIsNotCalledUnmatched() {
        let text = SystemUIGate.failureMessage(covering: title, actualButtons: ["許可しない"], declaredButtons: ["許可しない"], pressFailure: nil,
                                               suppressed: false, matchesFront: true, pressed: .anotherTitle, landscapeRemedy: nil, inAppBridge: true)
        XCTAssertFalse(text.contains("None of the registered"), text)
        XCTAssertTrue(text.contains("wait ended before its button was pressed"), text)
    }

    /// 覆われたまま照会が落ちた回を「消えた」と読んで緑・裏へのタップにしない(何も押していない回と、1枚押した後に別のアラートが前面の回)
    func testAFailedProbeIsNotReadAsTheAlertBeingGone() async {
        let other = SystemAlertProbeResponse(present: true, title: "通知の送信", buttons: ["あとで"])
        let mine = SystemAlertProbeResponse(present: true, title: title, buttons: ["許可しない"])
        for assert in [false, true] {
            for (frames, trees) in [([other], [[]]), ([mine, other], [alert(), []])] {
                let log = CallLog()
                let primary = FakeAppDriver(name: "primary", log: log, snapshotElements: [[element(1, "button", "対象", id: "target")]])
                let fallback = FakeAppDriver(name: "fallback", log: log, snapshotElements: trees)
                fallback.systemAlertFrames = frames
                fallback.systemAlertFailsAfter = frames.count
                let executor = StepExecutor(driver: primary, fallbackDriver: fallback, isAndroid: false, tunables: RunTunables())
                executor.systemAlertWatchlist.register(SystemAlertRule(alert: "*位置情報*", button: "許可しない"))
                let step = assert ? FlowStep(assert: "exists", locator: FlowLocator(id: "target"), timeout: 0.5)
                    : FlowStep(action: "tap", locator: FlowLocator(id: "target"), timeout: 0.5)
                let outcome = await executor.execute(step)
                XCTAssertEqual(outcome.failureKind, .systemUICovered, "assert=\(assert) frames=\(frames.count) \(outcome.status)")
                XCTAssertFalse(log.entries.contains { $0.hasPrefix("primary.tap") }, "\(log.entries)")
            }
        }
    }

    /// 前の答え(もう前面に無いアラート)を保った回は、聞き直さずに落とさない
    func testAStaleFrontIsAskedAgainBeforeFailing() async {
        let log = CallLog()
        let primary = FakeAppDriver(name: "primary", log: log, snapshotElements: [[element(1, "button", "対象", id: "target")]])
        let fallback = FakeAppDriver(name: "fallback", log: log, snapshotElements: [alert(), []])
        fallback.systemAlertFrames = [SystemAlertProbeResponse(present: true, title: "通知の送信", buttons: ["あとで"]),
                                      SystemAlertProbeResponse(present: false), SystemAlertProbeResponse(present: false)]
        fallback.systemAlertFailingCalls = [2]
        let executor = StepExecutor(driver: primary, fallbackDriver: fallback, isAndroid: false, tunables: RunTunables())
        executor.systemAlertWatchlist.register(SystemAlertRule(alert: "*位置情報*", button: "許可しない"))
        let outcome = await executor.execute(FlowStep(action: "tap", locator: FlowLocator(id: "target"), timeout: 3))
        guard case .passed = outcome.status else { return XCTFail("\(outcome.status)") }
    }

    /// 押したアラートが前面のまま照会が落ちた回は、閉じたと読んで進む(従来どおり)
    func testAFailedProbeRightAfterThePressIsReadAsClosed() {
        let mine = SystemAlertProbeResponse(present: true, title: title, buttons: ["許可しない"])
        XCTAssertNil(SystemUIGate.frontAfter(nil, last: mine, pressedTitle: title))
        XCTAssertEqual(SystemUIGate.frontAfter(nil, last: mine, pressedTitle: nil)?.title, title)
        XCTAssertEqual(SystemUIGate.frontAfter(SystemAlertProbeResponse(present: false), last: mine, pressedTitle: nil)?.present, false)
    }

    private func assertGoesOnToTheNextRegisteredAlert(timeout: Double) async {
        let contacts = "“マップ”に連絡先へのアクセスを許可しますか?"
        let log = CallLog()
        let primary = FakeAppDriver(name: "primary", log: log, snapshotElements: [[element(1, "button", "対象", id: "target")]])
        let second = [element(1, "alert", contacts), element(8, "button", "許可しない")]
        let fallback = FakeAppDriver(name: "fallback", log: log, snapshotElements: timeout == 0 ? [alert(), second, []] : [alert(), alert(), [], second, []])
        // 0 秒の回は、押さない周を挟むので木の枚数が違う
        fallback.systemAlertFrames = [title, title, contacts].map { SystemAlertProbeResponse(present: true, title: $0, buttons: ["許可しない"]) }
            + [SystemAlertProbeResponse(present: false)]
        let executor = StepExecutor(driver: primary, fallbackDriver: fallback, isAndroid: false, tunables: RunTunables())
        executor.systemAlertWatchlist.register(SystemAlertRule(alert: "*位置情報*||*連絡先*", button: "許可しない"))
        let outcome = await executor.execute(FlowStep(assert: "exists", locator: FlowLocator(id: "target"), timeout: timeout))
        guard case .passed = outcome.status else { return XCTFail("\(outcome.status) \(log.entries)") }
        XCTAssertEqual(log.entries.filter { $0.hasPrefix("fallback.tap") }, ["fallback.tap(ref:9)", "fallback.tap(ref:8)"])
    }

    /// 登録が残っていても、そのどれも閉じないアラートは失敗文が名前を言う(操作の途中で出た形)
    func testAFailureNamesTheAlertNoRegistrationCloses() async {
        let log = CallLog()
        let primary = FakeAppDriver(name: "primary", log: log, snapshotElements: [[element(1, "button", "地図")]])
        let fallback = FakeAppDriver(name: "fallback", log: log, snapshotElements: [[]])
        fallback.systemAlertFrames = [SystemAlertProbeResponse(present: false), SystemAlertProbeResponse(present: true, title: "通知の送信", buttons: ["あとで"])]
        let executor = StepExecutor(driver: primary, fallbackDriver: fallback, isAndroid: false, tunables: RunTunables())
        executor.systemAlertWatchlist.register(SystemAlertRule(alert: "*位置情報*", button: "許可しない"))
        let text = reason(await executor.execute(FlowStep(action: "tap", locator: FlowLocator(id: "none"), timeout: 0.3)))
        XCTAssertTrue(text.contains("通知の送信"), text)
        XCTAssertTrue(text.contains("no iosAlertHandler is registered for it"), text)
    }

    /// 検証の門より前(本体のポーリング・ifCanSelect)で押したばかりのアラートが閉じる途中でも、「一致しない」と落とさず待つ。
    /// 登録を使い切った最後の1枚・`waitSeconds: 0` でも同じ
    func testAnAssertionWaitsForAnAlertPressedBeforeTheGate() async {
        for used in [false, true] {
            let log = CallLog()
            let primary = FakeAppDriver(name: "primary", log: log, snapshotElements: [[element(1, "button", "対象", id: "target")]])
            let fallback = FakeAppDriver(name: "fallback", log: log, snapshotElements: [alert(), alert(), []])
            fallback.systemAlertFrames = [true, true, true, false].map {
                SystemAlertProbeResponse(present: $0, title: $0 ? title : nil, buttons: $0 ? ["許可しない"] : []) }
            let executor = StepExecutor(driver: primary, fallbackDriver: fallback, isAndroid: false, tunables: RunTunables())
            executor.alertClosingWindow = .seconds(5)
            executor.systemAlertWatchlist.register(SystemAlertRule(alert: used ? "*連絡先*" : "*位置情報*", button: "許可しない"))
            executor.lastPressedAlert = (title, ContinuousClock.now)
            let outcome = await executor.execute(FlowStep(assert: "exists", locator: FlowLocator(id: "target"), timeout: 0))
            guard case .passed = outcome.status else { return XCTFail("used=\(used) \(outcome.status)") }
            XCTAssertFalse(log.entries.contains { $0.hasPrefix("fallback.tap") }, "\(log.entries)")
        }
    }

    func testTheLastRegisteredPressIsWaitedForInAnAssertion() async {
        let (outcome, taps, executor) = await run(trees: [alert()], probes: [true, true, true, false], max: 1, window: .seconds(5),
                                                  assert: true, timeout: 0)
        guard case .passed = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertEqual(taps.count, 1)
        XCTAssertFalse(executor.systemAlertWatchlist.isWatching)
    }

    /// 使い切った登録があり別の登録が残るとき・抑止中は、「登録が無い」でなくその事実を言う
    func testTheGuidanceSaysWhyTheMatchingRegistrationDidNotPress() {
        let probe = SystemAlertProbeResponse(present: true, title: title, buttons: ["許可しない"])
        var watchlist = SystemAlertWatchlist()
        watchlist.register(SystemAlertRule(alert: "*位置情報*", button: "許可しない", times: 1))
        watchlist.register(SystemAlertRule(alert: "*連絡先*", button: "許可しない"))
        let guidance = SystemUIGate.AlertGuidance.scenario
        XCTAssertTrue(guidance.describing(probe, watchlist: watchlist, suppressed: true).registration.contains("suppressed"))
        watchlist.notePressed(0)
        XCTAssertTrue(watchlist.isWatching)
        XCTAssertTrue(guidance.describing(probe, watchlist: watchlist, suppressed: false).registration.contains("as many times as its times allows"))
        let other = SystemAlertProbeResponse(present: true, title: "通知の送信", buttons: ["あとで"])
        XCTAssertEqual(guidance.describing(other, watchlist: watchlist, suppressed: false), guidance)
    }

    /// 抑止中(suppressHandler / disableHandler)は登録のボタンを押さない。覆いの門は残り、失敗文は抑止のせいだと言う(DR-373)
    func testSuppressedRegistrationIsNotPressed() async {
        for assert in [false, true] {
            let log = CallLog()
            let primary = FakeAppDriver(name: "primary", log: log, snapshotElements: [[element(1, "button", "対象", id: "target")]])
            let fallback = FakeAppDriver(name: "fallback", log: log, snapshotElements: [alert()])
            fallback.systemAlertFrames = [SystemAlertProbeResponse(present: true, title: title, buttons: ["許可しない"])]
            let executor = StepExecutor(driver: primary, fallbackDriver: fallback, isAndroid: false, tunables: RunTunables())
            executor.systemAlertWatchlist.register(SystemAlertRule(alert: "*位置情報*", button: "許可しない"))
            executor.handlersDisabled = true
            let step = assert ? FlowStep(assert: "exists", locator: FlowLocator(id: "target"), timeout: 0.3)
                : FlowStep(action: "tap", locator: FlowLocator(id: "target"), timeout: 0.3)
            let outcome = await executor.execute(step)
            let text = reason(outcome)
            XCTAssertEqual(outcome.failureKind, .systemUICovered, text)
            XCTAssertFalse(log.entries.contains { $0.contains(".tap") }, "assert=\(assert) \(log.entries)")
            XCTAssertTrue(text.contains("Automatic closing is suppressed here"), text)
            XCTAssertFalse(text.contains("None of the registered"), text)
            XCTAssertTrue(executor.systemAlertWatchlist.isWatching, "押していないのに登録が減った")
        }
    }

    /// 抑止中は押せないと決まっているので、検証は期限まで待たずに失敗する
    func testASuppressedAssertionDoesNotWaitOutItsTimeout() async {
        let primary = FakeAppDriver(name: "primary", log: CallLog(), snapshotElements: [[element(1, "button", "対象", id: "target")]])
        let fallback = FakeAppDriver(name: "fallback", log: CallLog(), snapshotElements: [alert()])
        fallback.systemAlertFrames = [SystemAlertProbeResponse(present: true, title: title, buttons: ["許可しない"])]
        let executor = StepExecutor(driver: primary, fallbackDriver: fallback, isAndroid: false, tunables: RunTunables())
        executor.systemAlertWatchlist.register(SystemAlertRule(alert: "*位置情報*", button: "許可しない"))
        executor.handlersDisabled = true
        let start = ContinuousClock.now
        let outcome = await executor.execute(FlowStep(assert: "exists", locator: FlowLocator(id: "target"), timeout: 20))
        XCTAssertEqual(outcome.failureKind, .systemUICovered, reason(outcome))
        XCTAssertLessThan(ContinuousClock.now - start, .seconds(10))
    }

    /// 横向きで出たアラートを縦へ戻した後の形(枠は実機 iPhone SE3 の実測): ボタンの上の 22pt だけがアラートの中に見えている
    private func hanging(_ button: FTRect = FTRect(x: 43, y: 499, width: 288, height: 48), buttonDepth: Int = 3) -> [ElementInfo] {
        func el(_ ref: Int, _ type: String, _ label: String, _ frame: FTRect, depth: Int) -> ElementInfo {
            ElementInfo(ref: ref, type: type, identifier: nil, label: label, value: nil, placeholder: nil, enabled: true, frame: frame, depth: depth)
        }
        return [el(1, "alert", title, FTRect(x: 27, y: 146, width: 320, height: 375), depth: 1), el(9, "button", "許可しない", button, depth: buttonDepth)]
    }
    private let portrait = FTRect(x: 0, y: 0, width: 375, height: 667), landscape = FTRect(x: 0, y: 0, width: 667, height: 667)

    /// 見えている部分があれば押す候補に入る。横向き・薄すぎる・重ならない・アラートの子孫でないものは入らない
    func testAButtonHangingOutOfItsAlertIsChosenOnlyWhenItsVisiblePartCanBePressed() {
        let rules = [SystemAlertRule(alert: "*位置情報*", button: "許可しない")]
        func chosen(_ tree: [ElementInfo], _ screen: FTRect?) -> Int? {
            SystemAlertDismissal.ruleToApply(in: tree, rules: rules, screen: screen)?.button.ref
        }
        XCTAssertEqual(chosen(hanging(), portrait), 9)
        XCTAssertNil(chosen(hanging(), landscape))
        XCTAssertNil(chosen(hanging(), nil))
        XCTAssertNil(chosen(hanging(FTRect(x: 43, y: 514, width: 288, height: 48)), portrait), "7pt しか見えていない")
        XCTAssertNil(chosen(hanging(FTRect(x: 43, y: 560, width: 288, height: 48)), portrait), "重ならない")
        XCTAssertNil(chosen(hanging(buttonDepth: 1), portrait), "アラートの子孫でない")
        let tree = hanging()
        let part = SystemAlertDismissal.pressableFrame(of: tree[1], inAlert: tree[0], isDescendant: true, screen: portrait)
        XCTAssertEqual(part, FTRect(x: 43, y: 499, width: 288, height: 22))
    }

    /// 実行器はランナーが直した枠を持つ ref で押す(座標へ直すと二重になる)。押せない形は、向きに合った事実を言う
    func testTheExecutorPressesAHangingButtonByRefAndExplainsTheOnesItCannotPress() async {
        func press(_ tree: [ElementInfo], _ screen: FTRect) async -> (label: String?, taps: [String], reason: String?) {
            let log = CallLog()
            let fallback = FakeAppDriver(name: "fallback", log: log, snapshotElements: [tree])
            fallback.screenOverride = screen
            let primary = FakeAppDriver(name: "primary", log: log, snapshotElements: [[]])
            let executor = StepExecutor(driver: primary, fallbackDriver: fallback, isAndroid: false, tunables: RunTunables())
            executor.systemAlertWatchlist.register(SystemAlertRule(alert: "*位置情報*", button: "許可しない"))
            let snapshot = SnapshotResponse(sessionBundleID: nil, screen: screen, elements: tree, truncatedCount: 0)
            let label = await executor.dismissSystemAlert(in: snapshot, via: fallback)
            return (label, log.entries.filter { $0.contains(".tap") }, executor.lastAlertPressFailure?.reason)
        }
        let pressed = await press(hanging(), portrait)
        XCTAssertEqual(pressed.label, "許可しない")
        XCTAssertEqual(pressed.taps, ["fallback.tap(ref:9)"])
        XCTAssertNil(pressed.reason)

        let thin = await press(hanging(FTRect(x: 43, y: 514, width: 288, height: 48)), portrait)
        XCTAssertEqual(thin.taps, [])
        XCTAssertTrue(thin.reason?.contains("too little of it is visible") == true, thin.reason ?? "nil")
        let sideways = await press(hanging(), landscape)
        XCTAssertEqual(sideways.taps, [])
        XCTAssertTrue(sideways.reason?.contains("extends beyond the alert's frame, so it was not tapped") == true, sideways.reason ?? "nil")
    }

    /// 登録が当たるのは、出ているアラートの題名とボタンの両方が一致したときだけ
    func testARuleAppliesOnlyWhenBothTheTitleAndAButtonMatch() {
        let rule = SystemAlertRule(alert: "*位置情報*", button: "許可しない")
        func applies(_ title: String?, _ buttons: [String], present: Bool = true) -> Bool {
            SystemAlertDismissal.ruleApplies(rule, to: SystemAlertProbeResponse(present: present, title: title, buttons: buttons))
        }
        XCTAssertTrue(applies("位置情報の利用", ["許可", "許可しない"]))
        XCTAssertFalse(applies("通知の送信", ["許可", "許可しない"]))
        XCTAssertFalse(applies(nil, ["許可しない"]))
        XCTAssertFalse(applies("位置情報の利用", ["許可"]))
        XCTAssertFalse(applies("位置情報の利用", ["許可しない"], present: false))
    }

    /// 閉じるアニメーションの窓の既定(リテラルで固定)
    func testTheClosingWindowDefault() {
        let driver = FakeAppDriver(name: "p", log: CallLog(), snapshotElements: [[]])
        XCTAssertEqual(StepExecutor(driver: driver, isAndroid: false, tunables: RunTunables()).alertClosingWindow, .seconds(1))
    }
}
