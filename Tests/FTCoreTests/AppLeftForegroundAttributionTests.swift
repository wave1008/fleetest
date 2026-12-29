// inapp-boost モードでアプリが前面を離れた後のステップ(17周目の探索):
// ①背面で iOS に一時停止された in-app ブリッジの無応答を「ブリッジ不達」と言わず、アプリが背面にあると言う(iultra F1・im4 F1)
// ②appSwitcher() の後、スイッチャーが前面の間はアプリを読む・触るステップを撃たずに断る(ilocal F1)

import XCTest
import FTTestSupport
@testable import FTCore

/// in-app ブリッジの役。読みも操作も「届かない」で投げる(一時停止されたアプリの中のブリッジ)か、成功する
private final class SuspendableInAppDriver: AppDriver {
    var suspended = false
    /// true = プロセスが居ない(報告より先に落ちた形)。InAppDriver は生きていると確かめられないので appFate を付けない
    var crashed = false
    private(set) var taps = 0
    private func unreachable() -> DriverError {
        .bridgeUnreachable(context: DriverErrorContext(bridge: .iosInApp, physicalDevice: false,
                                                       appFate: crashed ? nil : .aliveButNotAnswering), detail: "timed out")
    }
    func status() async throws -> StatusResponse {
        StatusResponse(ready: true, device: "fake", osVersion: "-", sessionBundleID: nil)
    }
    func install(packagePath: String) async throws -> String? { nil }
    func uninstall(bundleID: String) async throws {}
    func launch(bundleID: String) async throws {}
    func isAppForeground(bundleID: String) async throws -> Bool { true }
    func terminate() async throws {}
    func screenshot() async throws -> Data { Data() }
    func type(ref: Int?, text: String) async throws {}
    func tap(ref: Int) async throws { if suspended { throw unreachable() }; taps += 1 }
    func tap(x: Double, y: Double) async throws { if suspended { throw unreachable() }; taps += 1 }
    func press(ref: Int, duration: Double) async throws {}
    func swipe(_ direction: FTSwipeDirection) async throws {}
    func drag(fromX: Double, fromY: Double, toX: Double, toY: Double,
              pressSeconds: Double, durationSeconds: Double) async throws {}
    func snapshot() async throws -> SnapshotResponse {
        if suspended { throw unreachable() }
        return SnapshotResponse(
            sessionBundleID: "com.example.app", screen: FTRect(x: 0, y: 0, width: 400, height: 800),
            elements: [ElementInfo(ref: 1, type: "button", identifier: "btn", label: "Go", value: nil, placeholder: nil,
                                   enabled: true, frame: FTRect(x: 16, y: 40, width: 100, height: 56), depth: 0)],
            truncatedCount: 0)
    }
}

/// XCUITest ブリッジの役。前面のアプリと SpringBoard の覆いを答える
private final class ForegroundAnsweringDriver: AppDriver {
    var appInFront: Bool?
    var front: String?
    var covering: Probe<SystemUICoveringResponse> = .notAnswerable
    func status() async throws -> StatusResponse {
        StatusResponse(ready: true, device: "fake", osVersion: "-", sessionBundleID: nil)
    }
    func install(packagePath: String) async throws -> String? { nil }
    func uninstall(bundleID: String) async throws {}
    func launch(bundleID: String) async throws {}
    func isAppForeground(bundleID: String) async throws -> Bool {
        guard let appInFront else { throw DriverError.badResponse(status: 500, body: "no answer") }
        return appInFront
    }
    func foregroundAppID() async -> Probe<String> { front.map { .value($0) } ?? .notAnswerable }
    func systemUICovering() async -> Probe<SystemUICoveringResponse> { covering }
    func terminate() async throws {}
    func screenshot() async throws -> Data { Data() }
    func type(ref: Int?, text: String) async throws {}
    func tap(ref: Int) async throws {}
    func tap(x: Double, y: Double) async throws {}
    func press(ref: Int, duration: Double) async throws {}
    func swipe(_ direction: FTSwipeDirection) async throws {}
    func drag(fromX: Double, fromY: Double, toX: Double, toY: Double,
              pressSeconds: Double, durationSeconds: Double) async throws {}
    func snapshot() async throws -> SnapshotResponse {
        SnapshotResponse(sessionBundleID: "com.apple.springboard", screen: FTRect(x: 0, y: 0, width: 400, height: 800),
                         elements: [], truncatedCount: 0)
    }
}

final class AppLeftForegroundAttributionTests: XCTestCase {
    private func make() -> (StepExecutor, SuspendableInAppDriver, ForegroundAnsweringDriver) {
        let inApp = SuspendableInAppDriver()
        let xcuitest = ForegroundAnsweringDriver()
        let executor = StepExecutor(driver: inApp, fallbackDriver: xcuitest, isAndroid: false, tunables: RunTunables())
        executor.noteAppLaunched(bundleID: "com.example.app")
        return (executor, inApp, xcuitest)
    }

    // MARK: - ① 背面で一時停止された in-app ブリッジ

    /// home の後(launchedBundleID は消える)でも、XCUITest が前面に無いと答えたら背面と言い、ブリッジ不達にしない
    func testUnreachableInAppBridgeOfABackgroundedAppIsAttributedToTheBackground() async {
        let (executor, inApp, xcuitest) = make()
        executor.launchedBundleID = nil
        inApp.suspended = true
        xcuitest.appInFront = false
        xcuitest.front = "com.apple.mobilesafari"
        let outcome = await executor.execute(FlowStep(action: "tap", locator: FlowLocator(id: "btn"), timeout: 1))
        guard case .failed(let message) = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertEqual(outcome.failureKind, .appInBackground)
        XCTAssertTrue(message.contains("is in the background, so iOS suspended it"), message)
        XCTAssertFalse(message.contains("bridge up"), message)
    }

    /// 前面にいるのに答えない(本当に固まった in-app ブリッジ)はブリッジ不達のまま
    func testUnreachableInAppBridgeOfAForegroundAppStaysDriverUnreachable() async {
        let (executor, inApp, xcuitest) = make()
        inApp.suspended = true
        xcuitest.appInFront = true
        let outcome = await executor.execute(FlowStep(action: "tap", locator: FlowLocator(id: "btn"), timeout: 1))
        XCTAssertEqual(outcome.failureKind, .driverUnreachable)
    }

    /// プロセスが生きていると確かめられていない(落ちた・実機)なら、前面に無くても背面とは言わない
    func testAppNotKnownToBeAliveIsNotCalledBackgrounded() async {
        let (executor, inApp, xcuitest) = make()
        inApp.suspended = true
        inApp.crashed = true
        xcuitest.appInFront = false
        let outcome = await executor.execute(FlowStep(action: "tap", locator: FlowLocator(id: "btn"), timeout: 1))
        XCTAssertEqual(outcome.failureKind, .driverUnreachable)
    }

    /// 同じシナリオにブリッジ不達があれば、run はそちら(生存プローブ・振り直し)を優先する
    func testDriverUnreachableOutranksBackground() {
        XCTAssertEqual(ScenarioRunner.outcome(passed: false, frozen: false, environmentFault: false,
                                              driverUnreachable: true, notApplicable: false, appInBackground: true),
                       .driverUnreachable)
    }

    /// XCUITest が答えない(照会の失敗)ときは推測しない = ブリッジ不達のまま
    func testNoForegroundAnswerKeepsDriverUnreachable() async {
        let (executor, inApp, xcuitest) = make()
        inApp.suspended = true
        xcuitest.appInFront = nil
        let outcome = await executor.execute(FlowStep(action: "tap", locator: FlowLocator(id: "btn"), timeout: 1))
        XCTAssertEqual(outcome.failureKind, .driverUnreachable)
    }

    /// run は背面の失敗を振り直さず、赤のまま残す(ブリッジ不達として再キューしない)
    func testRunKeepsTheBackgroundFailureRed() {
        let outcome = ScenarioRunner.outcome(passed: false, frozen: false, environmentFault: false,
                                             driverUnreachable: false, notApplicable: false, appInBackground: true)
        XCTAssertEqual(outcome, .appInBackground)
        XCTAssertFalse(ScenarioRunner.requeuesWithoutRetiring(outcome: outcome))
        XCTAssertEqual(StepFailureKind.appInBackground.rawValue, "app-in-background")
    }

    // MARK: - ② アプリスイッチャー

    func testStepsAreRefusedWhileTheAppSwitcherIsInFront() async {
        let (executor, inApp, xcuitest) = make()
        executor.noteAppSwitcher(opened: true)
        xcuitest.covering = .value(SystemUICoveringResponse(covering: true, marker: "SBSwitcherWindow:Main"))
        let tap = await executor.execute(FlowStep(action: "tap", locator: FlowLocator(id: "btn"), timeout: 1))
        guard case .failed(let message) = tap.status else { return XCTFail("スイッチャーの間に撃った: \(tap.status)") }
        XCTAssertTrue(message.contains("the app switcher is in front"), message)
        XCTAssertEqual(tap.failureKind, .systemUICovered)
        XCTAssertEqual(inApp.taps, 0)
        let read = await executor.execute(FlowStep(assert: "exists", locator: FlowLocator(id: "btn"), timeout: 1))
        guard case .failed = read.status else { return XCTFail("スイッチャーの間に読んで緑: \(read.status)") }
    }

    /// スイッチャーが閉じたと答えたら印を落とし、以後は照会しない
    /// 覆いの照会が失敗しても印は残す(次のステップでスイッチャーを見たら断る)
    func testSwitcherMarkSurvivesAFailedProbe() async {
        let (executor, _, xcuitest) = make()
        executor.noteAppSwitcher(opened: true)
        xcuitest.covering = .failed("busy")
        _ = await executor.execute(FlowStep(action: "tap", locator: FlowLocator(id: "btn"), timeout: 1))
        xcuitest.covering = .value(SystemUICoveringResponse(covering: true, marker: "SBSwitcherWindow:Main"))
        let next = await executor.execute(FlowStep(action: "tap", locator: FlowLocator(id: "btn"), timeout: 1))
        XCTAssertEqual(next.failureKind, .systemUICovered)
    }

    func testStepsRunOnceTheSwitcherIsGone() async {
        let (executor, inApp, xcuitest) = make()
        executor.noteAppSwitcher(opened: true)
        xcuitest.covering = .value(SystemUICoveringResponse(covering: false, marker: nil))
        let tap = await executor.execute(FlowStep(action: "tap", locator: FlowLocator(id: "btn"), timeout: 1))
        XCTAssertTrue(tap.status.isSuccess, "\(tap.status)")
        XCTAssertEqual(inApp.taps, 1)
        xcuitest.covering = .value(SystemUICoveringResponse(covering: true, marker: "SBSwitcherWindow:Main"))
        let again = await executor.execute(FlowStep(action: "tap", locator: FlowLocator(id: "btn"), timeout: 1))
        XCTAssertTrue(again.status.isSuccess, "閉じた後も照会している: \(again.status)")
    }

    /// appSwitcher() を撃っていなければ照会もしない(通知センター等の覆いはこの門の対象外)
    func testNoRefusalWithoutAppSwitcher() async {
        let (executor, inApp, xcuitest) = make()
        xcuitest.covering = .value(SystemUICoveringResponse(covering: true, marker: "SBSwitcherWindow:Main"))
        let tap = await executor.execute(FlowStep(action: "tap", locator: FlowLocator(id: "btn"), timeout: 1))
        XCTAssertTrue(tap.status.isSuccess, "\(tap.status)")
        XCTAssertEqual(inApp.taps, 1)
    }
}

/// ③ 前面を離れたかもしれない後(home 等)だけ、撃つ前に XCUITest へ前面かを聞き、前面に無ければ待たずに断る
final class BackgroundedAppPreFireTests: XCTestCase {
    private final class CountingForeground: AppDriver {
        var appInFront: Bool? = false
        private(set) var asks = 0
        var alert: Probe<SystemAlertProbeResponse> = .notAnswerable
        var elements: [ElementInfo] = []
        func systemAlert() async -> Probe<SystemAlertProbeResponse> { alert }
        func status() async throws -> StatusResponse {
            StatusResponse(ready: true, device: "fake", osVersion: "-", sessionBundleID: nil)
        }
        func install(packagePath: String) async throws -> String? { nil }
        func uninstall(bundleID: String) async throws {}
        func launch(bundleID: String) async throws {}
        func isAppForeground(bundleID: String) async throws -> Bool {
            asks += 1
            guard let appInFront else { throw DriverError.badResponse(status: 500, body: "no answer") }
            return appInFront
        }
        func foregroundAppID() async -> Probe<String> { .value("com.apple.springboard") }
        func terminate() async throws {}
        func screenshot() async throws -> Data { Data() }
        func type(ref: Int?, text: String) async throws {}
        func tap(ref: Int) async throws {}
        func tap(x: Double, y: Double) async throws {}
        func press(ref: Int, duration: Double) async throws {}
        func swipe(_ direction: FTSwipeDirection) async throws {}
        func drag(fromX: Double, fromY: Double, toX: Double, toY: Double,
                  pressSeconds: Double, durationSeconds: Double) async throws {}
        func snapshot() async throws -> SnapshotResponse {
            SnapshotResponse(sessionBundleID: nil, screen: FTRect(x: 0, y: 0, width: 400, height: 800),
                             elements: elements, truncatedCount: 0)
        }
    }

    private final class InApp: AppDriver {
        private(set) var reads = 0
        var appState: String?
        private(set) var stateAsks = 0
        func inAppApplicationState() async -> String? { stateAsks += 1; return appState }
        func waitForSettle(_ request: WaitForSettleRequest, timeoutSeconds: Double) async throws -> WaitForSettleResponse {
            WaitForSettleResponse(settled: true, elapsedMs: request.quietMs, frames: 2)
        }
        func status() async throws -> StatusResponse {
            StatusResponse(ready: true, device: "fake", osVersion: "-", sessionBundleID: nil)
        }
        func install(packagePath: String) async throws -> String? { nil }
        func uninstall(bundleID: String) async throws {}
        func launch(bundleID: String) async throws {}
        func isAppForeground(bundleID: String) async throws -> Bool { true }
        func terminate() async throws {}
        func screenshot() async throws -> Data { Data() }
        func type(ref: Int?, text: String) async throws {}
        func tap(ref: Int) async throws {}
        func tap(x: Double, y: Double) async throws {}
        func press(ref: Int, duration: Double) async throws {}
        func swipe(_ direction: FTSwipeDirection) async throws {}
        func drag(fromX: Double, fromY: Double, toX: Double, toY: Double,
                  pressSeconds: Double, durationSeconds: Double) async throws {}
        func snapshot() async throws -> SnapshotResponse {
            reads += 1
            return SnapshotResponse(
                sessionBundleID: "com.example.app", screen: FTRect(x: 0, y: 0, width: 400, height: 800),
                elements: [ElementInfo(ref: 1, type: "button", identifier: "btn", label: "Go", value: nil, placeholder: nil,
                                       enabled: true, frame: FTRect(x: 16, y: 40, width: 100, height: 56), depth: 0)],
                truncatedCount: 0)
        }
    }

    private func make() -> (StepExecutor, InApp, CountingForeground) {
        let inApp = InApp()
        let xcuitest = CountingForeground()
        let executor = StepExecutor(driver: inApp, fallbackDriver: xcuitest, isAndroid: false, tunables: RunTunables())
        executor.noteAppLaunched(bundleID: "com.example.app")
        return (executor, inApp, xcuitest)
    }

    func testRefusesBeforeReadingWhenTheAppLeft() async {
        let (executor, inApp, _) = make()
        executor.noteAppMayHaveLeft(true)
        let outcome = await executor.execute(FlowStep(action: "tap", locator: FlowLocator(id: "btn"), timeout: 1))
        guard case .failed(let message) = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertEqual(outcome.failureKind, .appInBackground)
        XCTAssertTrue(message.contains("not in the foreground, so this step did not read or touch it"), message)
        XCTAssertEqual(inApp.reads, 0, "断る前に in-app を読んだ")
    }

    /// **rotateTo は背面でも門に断られない**(端末の向きはアプリを触らない操作。付け直さずランナーの端末の向きの口を撃つ =
    /// `AppAttachDriver.rotate`。34周目 ilocal F1 の「背面のアプリを黙って前面へ戻す」はそちらで止める)。
    /// 撃った先の結果(この偽の in-app は回転を持たず 501)は別の失敗で、背面の断りではない
    func testRotateIsNotRefusedByTheBackgroundGate() async {
        let (executor, _, _) = make()
        executor.noteAppMayHaveLeft(true)
        let outcome = await executor.execute(FlowStep(action: "rotateTo", direction: "landscape", timeout: 0.1))
        XCTAssertNotEqual(outcome.failureKind, .appInBackground, "\(outcome.status)")
    }

    /// **背面と断った後の失敗の証跡は、停止中のアプリの木を読まない**ための問い(19周目 phys F1: 読むと 45 秒返らない)。
    /// 印が残っていて前面に無いと答えたときだけ true。印が無い・前面・答えないなら false(証跡は撮る)
    func testAppStillInBackgroundOnlyWhenMarkedAndAnsweredNotInFront() async {
        let (executor, _, xcuitest) = make()
        let unmarked = await executor.appStillInBackground()
        XCTAssertFalse(unmarked, "印が無いのに背面と言った")
        executor.noteAppMayHaveLeft(true)
        let marked = await executor.appStillInBackground()
        XCTAssertTrue(marked)
        xcuitest.appInFront = nil
        let unanswered = await executor.appStillInBackground()
        XCTAssertFalse(unanswered, "答えないのに背面と言った")
        xcuitest.appInFront = true
        let front = await executor.appStillInBackground()
        XCTAssertFalse(front)
    }

    /// 失敗の証跡は背面のとき木を読まない(配線のソース走査。FTRuntime.handleFailure は本物のデバイス無しでは通せない)
    func testFailureEvidenceSkipsTheTreeWhileTheAppIsInBackground() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let source = try String(contentsOf: root.appendingPathComponent("Sources/FTDSL/FTRuntime+FailureEvidence.swift"), encoding: .utf8)
        guard let start = source.range(of: "func handleFailure(stepDescription:"),
              let end = source.range(of: "if let (screenshot, evidenceBlank, elementsText, secureKeyboard, screenOff) = context", range: start.upperBound..<source.endIndex)
        else { return XCTFail("走査の範囲が見つからない") }
        let body = String(source[start.upperBound..<end.lowerBound])
        XCTAssertTrue(body.contains("executor.appStillInBackground()"), "背面かを聞いていない")
        XCTAssertTrue(body.contains("appInBackground ? nil : try? await driver.snapshot()"), "背面でも木を読む")
    }

    /// **Android は主ドライバに前面を聞く**(副ドライバが無い)。外すと `home()` の後の否定の検証がランチャーの木の上で黙って
    /// 通った(23周目 amax F1)。断るのは前面に無いと答えたときだけ・前面と答えたら撃つ
    func testAndroidAsksItsPrimaryDriverWhetherTheAppIsInFront() async {
        let android = CountingForeground()
        let executor = StepExecutor(driver: android, fallbackDriver: nil, isAndroid: true, tunables: RunTunables())
        executor.noteAppLaunched(bundleID: "com.example.app")
        executor.noteAppMayHaveLeft(true)
        let refused = await executor.execute(FlowStep(assert: "notExists", locator: FlowLocator(id: "btn"), timeout: 0.1))
        XCTAssertEqual(refused.failureKind, .appInBackground, "\(refused.status)")
        XCTAssertGreaterThan(android.asks, 0, "主ドライバに前面を聞いていない")
        // 肯定の操作は断らない(Android の木は前面の画面そのもの。ランチャーを押すのは人にもできる = 24周目 amax F1)
        let asksBefore = android.asks
        let tap = await executor.execute(FlowStep(action: "tap", locator: FlowLocator(id: "btn"), timeout: 0.1))
        XCTAssertNotEqual(tap.failureKind, .appInBackground, "Android の tap を背面と断った: \(tap.status)")
        // 聞くのは見つからなかった後の失敗文の1回だけ(`leftForegroundHint`。待てとは言わず戻し方を言う)
        XCTAssertEqual(android.asks, asksBefore + 1, "肯定の操作の前に前面を聞いた")
        guard case .failed(let message) = tap.status else { return XCTFail("\(tap.status)") }
        XCTAssertTrue(message.contains("Bring the app back first"), message)
        XCTAssertFalse(message.contains("waitSeconds:"), message)
        let iosWithoutFallback = StepExecutor(driver: CountingForeground(), fallbackDriver: nil, isAndroid: false, tunables: RunTunables())
        iosWithoutFallback.noteAppLaunched(bundleID: "com.example.app")
        iosWithoutFallback.noteAppMayHaveLeft(true)
        let iosOutcome = await iosWithoutFallback.execute(FlowStep(assert: "notExists", locator: FlowLocator(id: "btn"), timeout: 0.1))
        XCTAssertNotEqual(iosOutcome.failureKind, .appInBackground, "iOS の in-app に自分が背面かを聞いた")
    }

    /// **門は「テスト対象のアプリか最後に起こしたアプリのどちらかが前面」で通す**(`launchApp("com.android.settings")` →
    /// `back()` で対象へ戻った後の否定を、設定が前面に無いと断っていた = 25周目 amax F2)
    func testGatePassesWhenTheAppUnderTestIsInFrontAfterLaunchingAnotherApp() async {
        final class FrontIs: AppDriver {
            let front: String
            init(_ front: String) { self.front = front }
            func status() async throws -> StatusResponse { StatusResponse(ready: true, device: "f", osVersion: "-", sessionBundleID: nil) }
            func install(packagePath: String) async throws -> String? { nil }
            func uninstall(bundleID: String) async throws {}
            func launch(bundleID: String) async throws {}
            func isAppForeground(bundleID: String) async throws -> Bool { bundleID == front }
            func terminate() async throws {}
            func screenshot() async throws -> Data { Data() }
            func type(ref: Int?, text: String) async throws {}
            func tap(ref: Int) async throws {}
            func tap(x: Double, y: Double) async throws {}
            func press(ref: Int, duration: Double) async throws {}
            func swipe(_ direction: FTSwipeDirection) async throws {}
            func drag(fromX: Double, fromY: Double, toX: Double, toY: Double, pressSeconds: Double, durationSeconds: Double) async throws {}
            func snapshot() async throws -> SnapshotResponse {
                SnapshotResponse(sessionBundleID: nil, screen: FTRect(x: 0, y: 0, width: 400, height: 800), elements: [], truncatedCount: 0)
            }
        }
        let executor = StepExecutor(driver: FrontIs("com.example.app"), fallbackDriver: nil, isAndroid: true, tunables: RunTunables())
        executor.appUnderTestBundleID = "com.example.app"
        executor.noteAppLaunched(bundleID: "com.android.settings")
        executor.noteAppMayHaveLeft(true)
        let outcome = await executor.execute(FlowStep(assert: "notExists", locator: FlowLocator(id: "btn"), timeout: 0.1))
        XCTAssertNotEqual(outcome.failureKind, .appInBackground, "対象のアプリが前面なのに断った: \(outcome.status)")
        let elsewhere = StepExecutor(driver: FrontIs("com.android.launcher"), fallbackDriver: nil, isAndroid: true, tunables: RunTunables())
        elsewhere.appUnderTestBundleID = "com.example.app"
        elsewhere.noteAppLaunched(bundleID: "com.android.settings")
        elsewhere.noteAppMayHaveLeft(true)
        let refused = await elsewhere.execute(FlowStep(assert: "notExists", locator: FlowLocator(id: "btn"), timeout: 0.1))
        XCTAssertEqual(refused.failureKind, .appInBackground, "どちらも前面に無いのに通した")
    }

    /// ツールの待ち(有効待ち awaitEnabledBeforeTap・ロケータの再試行)の後・撃つ前に、システムアラートの門(waitOutSystemUI)をもう一度通す。
    /// 偽ドライバでは inapp-boost の「待ちの間に湧いた権限アラート」を再現できないのでソース走査
    func testSystemUIGateRunsAgainAfterEnabledWait() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let source = try SplitSource.read("Sources/FTCore/StepExecutor+Actions.swift", root: root)
        guard let wait = source.range(of: "try await awaitEnabledBeforeTap("),
              let again = source.range(of: "try await recheckSystemUIAfterToolWait(", range: wait.upperBound..<source.endIndex),
              let entrance = source.range(of: "let entrance = PreTouchEntrance.entrancePlan(", range: wait.upperBound..<source.endIndex)
        else { return XCTFail("有効待ち・再確認・撃つ前の入口のどれかが無い") }
        XCTAssertLessThan(again.lowerBound, entrance.lowerBound, "再確認は撃つ前の入口より前")
        let helperFile = try String(contentsOf: root.appendingPathComponent("Sources/FTCore/StepExecutor+SystemUIWait.swift"), encoding: .utf8)
        guard let helper = helperFile.range(of: "func recheckSystemUIAfterToolWait("),
              let gate = helperFile.range(of: "try await waitOutSystemUI(step: step, phase: &phase)", range: helper.upperBound..<helperFile.endIndex)
        else { return XCTFail("再確認の関数が門(waitOutSystemUI)を通らない") }
        XCTAssertLessThan(helper.lowerBound, gate.lowerBound)
    }

    /// `scroll:` の探索が払いを撃った後の指の操作も、撃つ前のアラートの確かめ(recheckSystemUIAfterToolWait)の契機に数える(DR-298)
    func testScrollSearchGesturesTriggerTheAlertRecheck() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let source = try SplitSource.read("Sources/FTCore/StepExecutor+Actions.swift", root: root)
        XCTAssertTrue(source.contains("searchSentSwipes = result.swipes > 0 || result.hintJumps > 0 || result.reverseSweepDrags > 0\n            toolWaitedForTarget = searchSentSwipes"), "探索の払いを契機に立てる行が無い")
        // 契機は探索の前に1回だけ宣言する(後ろで宣言し直すと探索の払いが消える)
        XCTAssertEqual(source.components(separatedBy: "var toolWaitedForTarget").count - 1, 1, "契機の宣言が1つでない")
    }

    /// 登録(iosAlertHandler)があるとき、openURL 後の inactive の断りは登録の門へ渡し「登録せよ」と言わない
    func testInactiveRefusalDefersToRegisteredAlertGate() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let source = try String(contentsOf: root.appendingPathComponent("Sources/FTCore/StepExecutor+AppLeftRefusal.swift"), encoding: .utf8)
        guard let watch = source.range(of: "systemAlertWatchlist.isWatching,\n                       case .value(let probe) = await fallback.systemAlert()"),
              let refuse = source.range(of: "register\"")
        else { return XCTFail("登録の分岐か断りの文が無い") }
        XCTAssertLessThan(watch.lowerBound, refuse.lowerBound)
    }

    /// `back()` は撃つ前に門を通り、撃った後に印を立てる(iOS の inapp-boost の back が背面のアプリを前面へ引き戻して ✅ だった
    /// = 25周目 im4 F2・iultra F1)。ソース走査(performCustom の本体はデバイス無しでは通せない)
    func testBackIsGatedBeforeAndMarksAfter() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let source = try String(contentsOf: root.appendingPathComponent("Sources/FTDSL/CommandsAppControl.swift"), encoding: .utf8)
        guard let start = source.range(of: "public func back(settle: Bool = true"),
              let gate = source.range(of: "executor.appLeftRefusal(step: FlowStep(action: \"back\"))", range: start.upperBound..<source.endIndex),
              let fire = source.range(of: "try await driver.back()", range: start.upperBound..<source.endIndex),
              let mark = source.range(of: "executor.noteAppMayHaveLeft(true)", range: start.upperBound..<source.endIndex)
        else { return XCTFail("門・撃つ・印のどれかが無い") }
        XCTAssertLessThan(gate.lowerBound, fire.lowerBound, "門が撃った後")
        XCTAssertLessThan(fire.lowerBound, mark.lowerBound, "印を撃つ前に立てた(門が先に落とす)")
    }

    /// DR-297: iOS で止めたアプリの読みが app-stopped-by-session で落ちても、否定の検証だけは「無い」で通す。肯定の検証・操作は通さない
    func testAbsenceHoldsOnStoppedAppOnlyForNegatives() {
        let kind = StepFailureKind.appStoppedBySession
        XCTAssertTrue(AbsenceStep.holdsOnStoppedApp(step: FlowStep(assert: "notExists", locator: FlowLocator(id: "a")), thrownKind: kind, stopped: true))
        var zero = FlowStep(assert: "count", locator: FlowLocator(id: "a")); zero.expectedCount = 0
        XCTAssertTrue(AbsenceStep.holdsOnStoppedApp(step: zero, thrownKind: kind, stopped: true))
        var one = FlowStep(assert: "count", locator: FlowLocator(id: "a")); one.expectedCount = 1
        XCTAssertFalse(AbsenceStep.holdsOnStoppedApp(step: one, thrownKind: kind, stopped: true))
        XCTAssertTrue(AbsenceStep.holdsOnStoppedApp(step: FlowStep(assert: "keyboardNotShown"), thrownKind: kind, stopped: true), "DR-301")
        XCTAssertFalse(AbsenceStep.holdsOnStoppedApp(step: FlowStep(assert: "keyboardShown"), thrownKind: kind, stopped: true))
        XCTAssertFalse(AbsenceStep.holdsOnStoppedApp(step: FlowStep(assert: "exists", locator: FlowLocator(id: "a")), thrownKind: kind, stopped: true))
        XCTAssertFalse(AbsenceStep.holdsOnStoppedApp(step: FlowStep(action: "tap", locator: FlowLocator(id: "a")), thrownKind: kind, stopped: true))
        XCTAssertFalse(AbsenceStep.holdsOnStoppedApp(step: FlowStep(assert: "notExists", locator: FlowLocator(id: "a")), thrownKind: .notFound, stopped: true),
                       "止めたことが原因の読みの失敗だけ")
        XCTAssertFalse(AbsenceStep.holdsOnStoppedApp(step: FlowStep(assert: "notExists", locator: FlowLocator(id: "a")), thrownKind: kind, stopped: false),
                       "実行器が止めた記録を持たない(起動し直した後等)ときはドライバの判定だけで緑にしない")
        XCTAssertTrue(StepExecutor.absenceReadWhileStoppedText(appUnderTest: "com.x", owner: nil, command: "terminateApp")
            .contains("shows no screen and the absence holds"))
    }

    /// 「無い」で通る側の判定(Android の門の対象): notExist・countIs 0・条件の判定の門のステップ。countIs 1 や tap は対象外
    func testPassesOnAbsenceCoversOnlyNegativesAndConditionals() {
        XCTAssertTrue(AbsenceStep.passes(FlowStep(assert: "notExists", locator: FlowLocator(id: "a"))))
        var zero = FlowStep(assert: "count", locator: FlowLocator(id: "a")); zero.expectedCount = 0
        XCTAssertTrue(AbsenceStep.passes(zero))
        var one = FlowStep(assert: "count", locator: FlowLocator(id: "a")); one.expectedCount = 1
        XCTAssertFalse(AbsenceStep.passes(one))
        XCTAssertTrue(AbsenceStep.passes(FlowStep(assert: "keyboardNotShown")), "keyboardIsNotShown は否定の検証(DR-301)")
        XCTAssertFalse(AbsenceStep.passes(FlowStep(assert: "keyboardShown")))
        XCTAssertTrue(AbsenceStep.passes(FlowStep(locator: FlowLocator(id: "a"))), "canSelect の門のステップ")
        XCTAssertTrue(AbsenceStep.passes(FlowStep(action: "select", locator: FlowLocator(id: "a"))),
                      "select は .isEmpty で「無い」側に使われる(25周目 amax F1)")
        XCTAssertFalse(AbsenceStep.passes(FlowStep(action: "tap", locator: FlowLocator(id: "a"))))
        XCTAssertFalse(AbsenceStep.passes(FlowStep(assert: "exists", locator: FlowLocator(id: "a"))))
    }

    /// Android で止めたまま home 等で前面を離れても、前面の門は断らない(stoppedAppRefusal 側が扱う)。止めていなければ断る(対照)
    func testAndroidStoppedAppIsNotRefusedAsBackgrounded() async {
        let stopped = StepExecutor(driver: CountingForeground(), fallbackDriver: nil, isAndroid: true, tunables: RunTunables())
        stopped.noteAppLaunched(bundleID: "com.example.app")
        stopped.appUnderTestBundleID = "com.example.app"
        stopped.appUnderTestLife.noteStopped(by: "terminateApp")
        stopped.noteAppMayHaveLeft(true)
        for step in [FlowStep(assert: "notExists", locator: FlowLocator(id: "x"), timeout: 0.1), FlowStep(assert: "keyboardNotShown", timeout: 0.1)] {
            let refusal = await stopped.appLeftRefusal(step: step)
            XCTAssertNil(refusal?.message, "止めたまま home した後の否定の検証を背面と断った")
        }
        let notStopped = StepExecutor(driver: CountingForeground(), fallbackDriver: nil, isAndroid: true, tunables: RunTunables())
        notStopped.noteAppLaunched(bundleID: "com.example.app")
        notStopped.noteAppMayHaveLeft(true)
        let refused = await notStopped.appLeftRefusal(step: FlowStep(assert: "keyboardNotShown", timeout: 0.1))
        XCTAssertEqual(refused?.kind, .appInBackground, "keyboardIsNotShown は否定の検証として前面の門で断る")
    }

    /// openURL の後アラートが前面で inactive のとき、ステップの対象がそのアラートのボタンなら断らない。アプリの要素なら従来どおり断る
    func testAlertButtonTargetIsNotRefusedWhileInactiveBehindTheAlert() async {
        let (executor, inApp, xcuitest) = make()
        executor.noteAppMayHaveLeft(true)
        executor.noteOpenedURL()
        xcuitest.appInFront = true
        xcuitest.alert = .value(SystemAlertProbeResponse(present: true, title: "写真へのアクセス", buttons: ["許可しない"]))
        xcuitest.elements = [ElementInfo(ref: 1, type: "button", identifier: nil, label: "許可しない", value: nil, placeholder: nil,
                                         enabled: true, frame: FTRect(x: 16, y: 40, width: 100, height: 56), depth: 0)]
        inApp.appState = "inactive"
        let button = await executor.appLeftRefusal(step: FlowStep(action: "tap", locator: FlowLocator(label: "許可しない"), timeout: 0.6))
        XCTAssertNil(button, "アラート自身のボタンへの操作を断った")
        let appElement = await executor.appLeftRefusal(step: FlowStep(action: "tap", locator: FlowLocator(id: "btn"), timeout: 0.6))
        XCTAssertEqual(appElement?.kind, .systemUICovered)
        XCTAssertTrue(appElement?.message.contains("tap(\"<button>\")") == true, appElement?.message ?? "")
    }

    /// 前面と答えたら印を落とし、以後は聞かない
    func testStopsAskingOnceTheAppIsBack() async {
        let (executor, _, xcuitest) = make()
        executor.noteAppMayHaveLeft(true)
        xcuitest.appInFront = true
        _ = await executor.execute(FlowStep(action: "tap", locator: FlowLocator(id: "btn"), timeout: 1))
        _ = await executor.execute(FlowStep(action: "tap", locator: FlowLocator(id: "btn"), timeout: 1))
        XCTAssertEqual(xcuitest.asks, 1)
    }

    /// 照会が失敗したら断らないが、印は残して次のステップで聞き直す(1回の失敗で門を外さない)
    func testAFailedProbeIsAskedAgainNextStep() async {
        let (executor, _, xcuitest) = make()
        executor.noteAppMayHaveLeft(true)
        xcuitest.appInFront = nil
        let first = await executor.execute(FlowStep(action: "tap", locator: FlowLocator(id: "btn"), timeout: 1))
        XCTAssertTrue(first.status.isSuccess, "\(first.status)")
        xcuitest.appInFront = false
        let second = await executor.execute(FlowStep(action: "tap", locator: FlowLocator(id: "btn"), timeout: 0.1))
        XCTAssertEqual(second.failureKind, .appInBackground)
    }

    /// 前面へ戻る途中は断らない: 待ちの間に前面と答えれば撃つ
    func testWaitsForTheAppToComeBackWithinTheStepWait() async {
        let (executor, _, xcuitest) = make()
        executor.noteAppMayHaveLeft(true)
        let late = UncheckedTransfer(xcuitest)
        Task { try? await Task.sleep(for: .milliseconds(700)); late.value.appInFront = true }
        let outcome = await executor.execute(FlowStep(action: "tap", locator: FlowLocator(id: "btn"), timeout: 3))
        XCTAssertTrue(outcome.status.isSuccess, "\(outcome.status)")
    }

    /// 落ちたアプリ(Simulator の生死の照会が「居ない」)は背面と言わずに従来の経路へ渡す
    func testCrashedAppIsNotRefusedAsBackgrounded() async {
        let (executor, inApp, _) = make()
        executor.noteAppMayHaveLeft(true)
        executor.appAliveProbe = { _ in false }
        let outcome = await executor.execute(FlowStep(action: "tap", locator: FlowLocator(id: "btn"), timeout: 0.1))
        XCTAssertNotEqual(outcome.failureKind, .appInBackground)
        XCTAssertGreaterThan(inApp.reads, 0, "従来の経路(in-app の読み)へ渡していない")
    }

    /// openURL の後、前面と答えても in-app が inactive の間は撃たず、背面へ移ったら背面と断る(設定が立ち上がる途中の
    /// 対象アプリは inactive のまま前面と答え、in-app の tap が届いて押されていた)
    func testWaitsWhileInactiveAfterOpenURLAndRefusesOnceItLeaves() async {
        let (executor, inApp, xcuitest) = make()
        executor.noteAppMayHaveLeft(true)
        executor.noteOpenedURL()
        xcuitest.appInFront = true
        inApp.appState = "inactive"
        let late = UncheckedTransfer((xcuitest, inApp))
        Task { try? await Task.sleep(for: .milliseconds(700)); late.value.0.appInFront = false; late.value.1.appState = nil }
        let outcome = await executor.execute(FlowStep(action: "tap", locator: FlowLocator(id: "btn"), timeout: 3))
        XCTAssertEqual(outcome.failureKind, .appInBackground, "\(outcome.status)")
        XCTAssertEqual(inApp.reads, 0, "断る前に in-app を読んだ")
    }

    /// 上限まで inactive のままなら断る(開く途中の画面には人も触れない)
    func testRefusesWhenStillInactiveAtTheStepWait() async {
        let (executor, inApp, xcuitest) = make()
        executor.noteAppMayHaveLeft(true)
        executor.noteOpenedURL()
        xcuitest.appInFront = true
        inApp.appState = "inactive"
        let outcome = await executor.execute(FlowStep(action: "tap", locator: FlowLocator(id: "btn"), timeout: 0.6))
        guard case .failed(let message) = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertEqual(outcome.failureKind, .appInBackground)
        XCTAssertTrue(message.contains("still inactive after openURL"), message)
        XCTAssertEqual(inApp.reads, 0)
    }

    /// 上限まで inactive の理由がシステムアラートなら、「別のアプリが開く途中」と言わずアラートを名指す
    /// (種類も system-ui-covered。アプリは背面ではない)。アラートが無いときは上の従来の文(対照)
    func testNamesTheSystemAlertWhenInactiveAfterOpenURLBehindAnAlert() async {
        let (executor, inApp, xcuitest) = make()
        executor.noteAppMayHaveLeft(true)
        executor.noteOpenedURL()
        xcuitest.appInFront = true
        xcuitest.alert = .value(SystemAlertProbeResponse(present: true, title: "写真へのアクセス", buttons: ["許可しない"]))
        inApp.appState = "inactive"
        let outcome = await executor.execute(FlowStep(action: "tap", locator: FlowLocator(id: "btn"), timeout: 0.6))
        guard case .failed(let message) = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertEqual(outcome.failureKind, .systemUICovered)
        XCTAssertTrue(message.contains("写真へのアクセス"), message)
        XCTAssertFalse(message.contains("another app is opening over it —"), message)
    }

    /// 範囲なしの waitForSettle は、inactive の理由がシステムアラートなら通す。範囲つき・背面・前面でないと確定した回は断る
    func testBareWaitForSettlePassesBehindASystemAlertAfterOpenURL() async {
        func run(_ step: FlowStep, state: String = "inactive", inFront: Bool = true, alert: Bool = true) async -> StepOutcome {
            let (executor, inApp, xcuitest) = make()
            executor.noteAppMayHaveLeft(true)
            executor.noteOpenedURL()
            xcuitest.appInFront = inFront
            xcuitest.alert = .value(SystemAlertProbeResponse(present: alert, title: "写真へのアクセス", buttons: ["許可しない"]))
            inApp.appState = state
            return await executor.execute(step)
        }
        let bare = FlowStep(action: "waitForSettle", timeout: 0.6)
        let passed = await run(bare)
        XCTAssertTrue(passed.status.isSuccess, "\(passed.status)")
        let scoped = FlowStep(action: "waitForSettle", locator: FlowLocator(id: "btn"), timeout: 0.6)
        for refused in [await run(scoped), await run(bare, state: "background"), await run(bare, inFront: false),
                        await run(bare, alert: false)] {
            XCTAssertFalse(refused.status.isSuccess, "\(refused.status)")
        }
    }

    /// active へ戻れば撃ち、印も落とす(自アプリのディープリンク・同意を断った後)
    func testFiresOnceTheAppIsActiveAgainAfterOpenURL() async {
        let (executor, inApp, xcuitest) = make()
        executor.noteAppMayHaveLeft(true)
        executor.noteOpenedURL()
        xcuitest.appInFront = true
        inApp.appState = "inactive"
        let late = UncheckedTransfer(inApp)
        Task { try? await Task.sleep(for: .milliseconds(700)); late.value.appState = "active" }
        let outcome = await executor.execute(FlowStep(action: "tap", locator: FlowLocator(id: "btn"), timeout: 3))
        XCTAssertTrue(outcome.status.isSuccess, "\(outcome.status)")
        let asks = inApp.stateAsks
        _ = await executor.execute(FlowStep(action: "tap", locator: FlowLocator(id: "btn"), timeout: 1))
        XCTAssertEqual(inApp.stateAsks, asks, "印を落とさず次のステップでも聞いた")
    }

    /// in-app が先に background と答え、前面の照会が追いつかない間も撃たない(撃つと in-app が 423 で断り、門の失敗の種類にならない)
    func testDoesNotFireWhileInAppAlreadyAnswersBackground() async {
        let (executor, inApp, xcuitest) = make()
        executor.noteAppMayHaveLeft(true)
        executor.noteOpenedURL()
        xcuitest.appInFront = true
        inApp.appState = "background"
        let outcome = await executor.execute(FlowStep(action: "tap", locator: FlowLocator(id: "btn"), timeout: 0.6))
        guard case .failed(let message) = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertEqual(outcome.failureKind, .appInBackground)
        XCTAssertTrue(message.contains("not in the foreground"), message)
        XCTAssertEqual(inApp.reads, 0)
    }

    /// openURL でない印(home 等)では in-app の状態を聞かない(スイッチャーの inactive は別の門が断る)
    func testInactiveIsNotWaitedOnWithoutOpenURL() async {
        let (executor, inApp, xcuitest) = make()
        executor.noteAppMayHaveLeft(true)
        xcuitest.appInFront = true
        inApp.appState = "inactive"
        let outcome = await executor.execute(FlowStep(action: "tap", locator: FlowLocator(id: "btn"), timeout: 1))
        XCTAssertTrue(outcome.status.isSuccess, "\(outcome.status)")
        XCTAssertEqual(inApp.stateAsks, 0)
    }

    /// 離れた印が無ければ聞かない(通常のステップに照会を足さない)
    func testDoesNotAskWithoutTheMark() async {
        let (executor, _, xcuitest) = make()
        let outcome = await executor.execute(FlowStep(action: "tap", locator: FlowLocator(id: "btn"), timeout: 1))
        XCTAssertTrue(outcome.status.isSuccess, "\(outcome.status)")
        XCTAssertEqual(xcuitest.asks, 0)
    }
}

// launchApp() の前の最初の手: 対象アプリが前面に無いと答えたら、launchApp() を案内して断る(inapp-boost だけ)
extension AppLeftForegroundAttributionTests {
    private func makeUnlaunched(inAppBoost: Bool = true, opted: Bool = true)
        -> (StepExecutor, SuspendableInAppDriver, ForegroundAnsweringDriver) {
        let inApp = SuspendableInAppDriver()
        let xcuitest = ForegroundAnsweringDriver()
        let executor = StepExecutor(driver: inApp, fallbackDriver: xcuitest, primaryCaptureOmitsSystemUI: inAppBoost,
                                    isAndroid: false, tunables: RunTunables())
        executor.appUnderTestBundleID = "com.example.app"
        executor.checksForegroundBeforeFirstContact = opted
        return (executor, inApp, xcuitest)
    }

    private var firstStep: FlowStep {
        var step = FlowStep(action: "tap")
        step.timeout = 0
        return step
    }

    func testFirstContactWithABackgroundedAppIsRefusedUntilItIsLaunched() async {
        let (executor, _, xcuitest) = makeUnlaunched()
        xcuitest.appInFront = false
        let refusal = await executor.appLeftRefusal(step: firstStep)
        XCTAssertEqual(refusal?.kind, .appInBackground)
        XCTAssertTrue(refusal?.message.contains("launchApp()") == true, "\(refusal?.message ?? "nil")")
        let again = await executor.appLeftRefusal(step: firstStep)
        XCTAssertNotNil(again, "断った後の手も同じ")
        let still = await executor.appStillInBackground()
        XCTAssertTrue(still, "失敗の証跡で停止中のアプリの木を読みに行かない")
    }

    func testFirstContactAsksOnlyOnce() async {
        let (executor, _, xcuitest) = makeUnlaunched()
        xcuitest.appInFront = true
        let first = await executor.appLeftRefusal(step: firstStep)
        XCTAssertNil(first)
        xcuitest.appInFront = false
        let second = await executor.appLeftRefusal(step: firstStep)
        XCTAssertNil(second)
    }

    func testFirstContactIsNotRefusedWithoutTheFacts() async {
        for (inAppBoost, opted, answer) in [(false, true, false), (true, false, false), (true, true, nil)] as [(Bool, Bool, Bool?)] {
            let (executor, _, xcuitest) = makeUnlaunched(inAppBoost: inAppBoost, opted: opted)
            xcuitest.appInFront = answer
            let refusal = await executor.appLeftRefusal(step: firstStep)
            XCTAssertNil(refusal, "inAppBoost=\(inAppBoost) opted=\(opted) answer=\(String(describing: answer))")
        }
    }

    func testFirstContactIsNotRefusedAfterTheScenarioChoseAScreen() async {
        let (executor, _, xcuitest) = makeUnlaunched()
        xcuitest.appInFront = false
        executor.noteScenarioChoseScreen()
        let refusal = await executor.appLeftRefusal(step: firstStep)
        XCTAssertNil(refusal)
    }
}
