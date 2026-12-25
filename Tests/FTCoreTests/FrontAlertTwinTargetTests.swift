import XCTest
@testable import FTCore

/// 前面のシステムアラートと裏のアプリの両方に同じ条件の要素が在るとき、裏のアプリの側を押さない。
/// in-app の注入は覆われていても届くので、押すと人には不可能な操作が成功になる
final class FrontAlertTwinTargetTests: XCTestCase {

    private let title = "“App”が写真へのアクセスを求めています"

    private func button(ref: Int, _ label: String, enabled: Bool = true) -> ElementInfo {
        ElementInfo(ref: ref, type: "button", identifier: nil, label: label, value: nil, placeholder: nil,
                    enabled: enabled, frame: FTRect(x: 10, y: 100, width: 100, height: 40), depth: 1)
    }

    private func alertTree() -> [ElementInfo] {
        [ElementInfo(ref: 100, type: "alert", identifier: nil, label: title, value: nil, placeholder: nil,
                     enabled: true, frame: FTRect(x: 0, y: 0, width: 300, height: 400), depth: 0),
         button(ref: 9, "許可")]
    }

    private var front: SystemAlertProbeResponse {
        SystemAlertProbeResponse(present: true, title: title, buttons: ["許可"])
    }

    private var clear: SystemAlertProbeResponse { SystemAlertProbeResponse(present: false, title: nil, buttons: []) }

    private func makeExecutor(log: CallLog, primary: [[ElementInfo]], alert: [SystemAlertProbeResponse],
                              registered: Bool) -> StepExecutor {
        let app = FakeAppDriver(name: "primary", log: log, snapshotElements: primary)
        let board = FakeAppDriver(name: "fallback", log: log, snapshotElements: [alertTree()])
        board.systemAlertFrames = alert
        let executor = StepExecutor(driver: app, fallbackDriver: board, isAndroid: false, tunables: RunTunables())
        if registered { executor.systemAlertWatchlist.register(SystemAlertRule(alert: "*位置情報*", button: "許可しない")) }
        return executor
    }

    private func taps(_ log: CallLog) -> [String] { log.entries.filter { $0.contains(".tap") } }

    private let tap = FlowStep(action: "tap", locator: FlowLocator(label: "許可"), timeout: 1)

    private func assertPassed(_ outcome: StepOutcome, line: UInt = #line) {
        if case .failed(let message) = outcome.status { XCTFail(message, line: line) }
    }

    func testPressesTheAlertAndNotTheTwinBehindIt() async {
        let log = CallLog()
        let outcome = await makeExecutor(log: log, primary: [[button(ref: 1, "許可")]], alert: [front], registered: true)
            .execute(tap)
        assertPassed(outcome)
        XCTAssertEqual(taps(log).count, 1, "\(log.entries)")
        XCTAssertTrue(taps(log).first?.hasPrefix("fallback.tap") == true, "裏のアプリを押した: \(log.entries)")
    }

    /// 起動直後の最初の操作は登録が無くても1回聞くので、同じ事実を持っている
    func testTheFirstTapAfterLaunchAlsoPressesTheAlert() async {
        let log = CallLog()
        let executor = makeExecutor(log: log, primary: [[button(ref: 1, "許可")]], alert: [front], registered: false)
        executor.systemAlertProbePending = true
        assertPassed(await executor.execute(tap))
        XCTAssertTrue(taps(log).first?.hasPrefix("fallback.tap") == true, "裏のアプリを押した: \(log.entries)")
    }

    /// アラートが無ければ、同じ名前でもアプリの側を押す(次のステップへ印を持ち越さない)
    func testPressesTheAppOnceTheAlertIsGone() async {
        let log = CallLog()
        let executor = makeExecutor(log: log, primary: [[button(ref: 1, "許可")]], alert: [front, clear], registered: true)
        _ = await executor.execute(tap)
        _ = await executor.execute(tap)
        XCTAssertTrue(taps(log).first?.hasPrefix("fallback.tap") == true, "\(log.entries)")
        XCTAssertTrue(taps(log).last?.hasPrefix("primary.tap") == true, "\(log.entries)")
    }

    /// 有効になるのを待った相手はアプリの要素。待つ間に同じ名前を持つアラートが出たら、どちらも押さずに落とす
    func testDoesNotTapWhenTheAlertCameUpDuringTheWait() async {
        for registered in [true, false] {
            let log = CallLog()
            let outcome = await makeExecutor(log: log,
                                             primary: [[button(ref: 1, "許可", enabled: false)], [button(ref: 1, "許可")]],
                                             alert: registered ? [clear, front] : [front], registered: registered).execute(tap)
            XCTAssertEqual(outcome.failureKind, .systemUICovered, "registered=\(registered): \(outcome.status)")
            XCTAssertEqual(taps(log), [], "registered=\(registered): \(log.entries)")
            guard case .failed(let message) = outcome.status else { XCTFail("\(outcome.status)"); continue }
            XCTAssertTrue(message.contains("checked after the tool had waited for or scrolled to"), message)
        }
    }

    /// 登録が閉じるアラートは登録どおりに答え、アプリの側を押す(セレクタが当たる別のボタンで答えない)
    func testARegistrationForTheAlertAnswersItAndTheAppIsTapped() async {
        let log = CallLog()
        let app = FakeAppDriver(name: "primary", log: log, snapshotElements: [[button(ref: 1, "許可")]])
        let board = FakeAppDriver(name: "fallback", log: log, snapshotElements: [alertTree() + [button(ref: 10, "許可しない")]])
        board.systemAlertFrames = [front, clear]
        let executor = StepExecutor(driver: app, fallbackDriver: board, isAndroid: false, tunables: RunTunables())
        executor.systemAlertWatchlist.register(SystemAlertRule(alert: "*写真*", button: "許可しない"))
        assertPassed(await executor.execute(tap))
        XCTAssertEqual(taps(log).count, 2, "\(log.entries)")
        XCTAssertTrue(taps(log).first?.contains("10") == true, "登録のボタンで閉じていない: \(log.entries)")
        XCTAssertTrue(taps(log).last?.hasPrefix("primary.tap") == true, "\(log.entries)")
    }

    /// 主ドライバが SpringBoard を見ているときは、当たるのは裏のアプリでなくアラートのボタン自身。登録のボタンで先に答えない
    func testANamedAlertButtonWinsOverTheRegistrationWhenTheSessionIsOnSpringBoard() async {
        let log = CallLog()
        let tree = alertTree() + [button(ref: 10, "許可しない")]
        let app = FakeAppDriver(name: "primary", log: log, snapshotElements: [tree])
        app.sessionBundleIDs = ["com.apple.springboard"]
        let board = FakeAppDriver(name: "fallback", log: log, snapshotElements: [tree])
        board.systemAlertFrames = [front, clear]
        let executor = StepExecutor(driver: app, fallbackDriver: board, isAndroid: false, tunables: RunTunables())
        executor.systemAlertWatchlist.register(SystemAlertRule(alert: "*写真*", button: "許可しない"))
        assertPassed(await executor.execute(tap))
        XCTAssertEqual(taps(log).count, 1, "\(log.entries)")
        XCTAssertFalse(taps(log).contains { $0.contains("10") }, "名指していない登録のボタンを押した: \(log.entries)")
    }

    /// 題名の文字・予備の節だけがアラートに当たる手と、押すだけでない手は、アプリの要素を指している = 覆われているので撃たない
    func testAMatchThatIsNotTheAlertsOwnButtonDoesNotPressAnything() async {
        let allow = [button(ref: 1, "許可"), button(ref: 2, "写真の一覧")]
        let steps: [(String, FlowStep)] = [
            ("題名", FlowStep(action: "tap", locator: FlowLocator(label: "写真", labelMatch: .contains), timeout: 1)),
            ("予備の節", FlowStep(action: "tap", locator: FlowLocator(label: "写真の一覧"),
                               fallbacks: [FlowLocator(label: "許可")], timeout: 1)),
            ("ダブルタップ", FlowStep(action: "doubleTap", locator: FlowLocator(label: "許可"), timeout: 1)),
        ]
        for (name, step) in steps {
            let log = CallLog()
            let outcome = await makeExecutor(log: log, primary: [allow], alert: [front], registered: true).execute(step)
            XCTAssertEqual(outcome.failureKind, .systemUICovered, "\(name): \(outcome.status)")
            XCTAssertFalse(log.entries.contains { $0.lowercased().contains("tap(") || $0.contains(".tap") }, "\(name): \(log.entries)")
        }
    }

    /// 押したばかりのアラートがまだ読める間の次の手は、閉じ終わるのを待ってアプリの側を押す
    func testDoesNotPressTheAlertThatIsStillClosing() async {
        let log = CallLog()
        let executor = makeExecutor(log: log, primary: [[button(ref: 1, "許可")]], alert: [front, front, clear], registered: true)
        assertPassed(await executor.execute(tap))
        assertPassed(await executor.execute(tap))
        XCTAssertEqual(taps(log).count, 2, "\(log.entries)")
        XCTAssertTrue(taps(log).last?.hasPrefix("primary.tap") == true, "閉じる途中のアラートを押した: \(log.entries)")
    }
}
