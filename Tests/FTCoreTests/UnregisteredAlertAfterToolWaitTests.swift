import XCTest
@testable import FTCore

/// iosAlertHandler の登録が無いとき、ツールが対象を待った後(有効待ち・ロケータの再試行)だけ撃つ直前にアラートを1回聞き、
/// 前面なら撃たずに赤にする(DR-298)。待たなかったステップでは聞かない
final class UnregisteredAlertAfterToolWaitTests: XCTestCase {

    private func target(enabled: Bool) -> ElementInfo {
        ElementInfo(ref: 1, type: "button", identifier: "target", label: nil, value: nil, placeholder: nil,
                    enabled: enabled, frame: FTRect(x: 10, y: 10, width: 100, height: 40), depth: 0)
    }

    private let alert = SystemAlertProbeResponse(present: true, title: "“App”が写真へのアクセスを求めています",
                                                 buttons: ["許可しない", "フルアクセスを許可"])

    private func run(primaryFrames: [[ElementInfo]], alertFrames: [SystemAlertProbeResponse])
        async -> (outcome: StepOutcome, log: CallLog, fallback: FakeAppDriver) {
        let log = CallLog()
        let primary = FakeAppDriver(name: "primary", log: log, snapshotElements: primaryFrames)
        let fallback = FakeAppDriver(name: "fallback", log: log, snapshotElements: [[]])
        fallback.systemAlertFrames = alertFrames
        let executor = StepExecutor(driver: primary, fallbackDriver: fallback, isAndroid: false, tunables: RunTunables())
        let outcome = await executor.execute(FlowStep(action: "tap", locator: FlowLocator(id: "target"), timeout: 2))
        return (outcome, log, fallback)
    }

    private func taps(_ log: CallLog) -> [String] { log.entries.filter { $0.hasPrefix("primary.tap") } }

    func testAlertThatCameUpDuringTheEnabledWaitStopsTheTap() async {
        let (outcome, log, _) = await run(primaryFrames: [[target(enabled: false)], [target(enabled: true)]],
                                          alertFrames: [alert])
        XCTAssertEqual(outcome.failureKind, .systemUICovered, "\(outcome.status)")
        XCTAssertEqual(taps(log), [], "アラートの裏へ撃った: \(log.entries)")
        guard case .failed(let message) = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertTrue(message.contains("is in front of the app, so the step was not performed (checked after the tool had waited for or scrolled to"), message)
        XCTAssertTrue(message.contains("iosAlertHandler"), "失敗時の助言(題名と登録の案内)が添わない: \(message)")
    }

    func testAlertThatCameUpDuringTheLocatorRetryStopsTheTap() async {
        let (outcome, log, _) = await run(primaryFrames: [[], [target(enabled: true)]], alertFrames: [alert])
        XCTAssertEqual(outcome.failureKind, .systemUICovered, "\(outcome.status)")
        XCTAssertEqual(taps(log), [], "アラートの裏へ撃った: \(log.entries)")
    }

    func testNoAlertAfterTheWaitTaps() async {
        let (outcome, log, fallback) = await run(primaryFrames: [[], [target(enabled: true)]],
                                                 alertFrames: [SystemAlertProbeResponse(present: false)])
        XCTAssertTrue(outcome.status.isSuccess, "\(outcome.status)")
        XCTAssertEqual(taps(log), ["primary.tap(ref:1)"], "\(log.entries)")
        XCTAssertEqual(fallback.systemAlertCallCount, 1, "待った後に1回だけ聞く")
    }

    /// 待たなかったステップは聞かない(往復を増やさない)= 前面にアラートが居ても今までどおり撃つ
    func testStepThatDidNotWaitDoesNotAsk() async {
        let (outcome, log, fallback) = await run(primaryFrames: [[target(enabled: true)]], alertFrames: [alert])
        XCTAssertTrue(outcome.status.isSuccess, "\(outcome.status)")
        XCTAssertEqual(taps(log), ["primary.tap(ref:1)"], "\(log.entries)")
        XCTAssertEqual(fallback.systemAlertCallCount, 0, "待っていないのに聞いた")
    }
}
