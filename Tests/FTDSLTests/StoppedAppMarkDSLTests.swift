// 31周目: 「このシナリオが止めた」の印の寿命(アプリを起こしうる操作だけが消す)・iOS 実機(照会なし)の back / tapAppIcon の門・
// removeApp の後の案内(installApp)・止めたコマンドの取り違え。偽ドライバで production の DSL の経路を通す。

import XCTest
import FTCore
import FTTestSupport
@testable import FTDSL

final class StoppedAppMarkDSLTests: XCTestCase {

    private final class FakeDriver: AppDriver, @unchecked Sendable {
        // テストのスレッドと DSL の FTSync の間で順に触るだけ(同時には触らない)
        var elements: [ElementInfo] = [ElementInfo(ref: 1, type: "button", identifier: "a", label: nil, value: nil,
                                                   placeholder: nil, enabled: true,
                                                   frame: FTRect(x: 10, y: 10, width: 100, height: 40), depth: 0)]
        private(set) var launched: [String] = []
        private(set) var backCount = 0
        private(set) var tappedRefs: [Int] = []
        func status() async throws -> StatusResponse {
            StatusResponse(ready: true, device: "stub", osVersion: "-", sessionBundleID: nil)
        }
        func install(packagePath: String) async throws -> String? { nil }
        func uninstall(bundleID: String) async throws {}
        func clearAppData(bundleID: String) async throws {}
        func isAppForeground(bundleID: String) async throws -> Bool { true }
        var launchError: Error?
        func launch(bundleID: String) async throws {
            if let launchError { throw launchError }
            launched.append(bundleID)
        }
        func openURL(_ url: String, bundleID: String?) async throws {}
        func snapshot() async throws -> SnapshotResponse {
            SnapshotResponse(sessionBundleID: "com.example.app", screen: FTRect(x: 0, y: 0, width: 400, height: 800),
                             elements: elements, truncatedCount: 0)
        }
        func tap(ref: Int) async throws { tappedRefs.append(ref) }
        func tap(x: Double, y: Double) async throws {}
        func press(ref: Int, duration: Double) async throws {}
        func type(ref: Int?, text: String) async throws {}
        func swipe(_ direction: FTSwipeDirection) async throws {}
        func screenshot() async throws -> Data { Data([0x01]) }
        func terminate() async throws {}
        func back() async throws { backCount += 1 }
    }

    private static let bundle = "com.example.app"
    private static let iconName = "Example"

    private func androidCore(_ driver: FakeDriver, events: LockedValue<[ScenarioEvent]>) -> FTDriveCore {
        let core = FTDriveCore(driver: driver, platform: "android", app: Self.bundle,
                               scenarioID: "T.S0010", scenarioTitle: "t",
                               delegate: nil, healingEnabled: false, tunables: RunTunables(),
                               fmTextVisibilityCheckEnabled: false, occlusionOCREnabled: false, dryRun: false,
                               fingerprintCacheURL: URL(fileURLWithPath: NSTemporaryDirectory())
                                   .appendingPathComponent("ft-stopped-mark-test.json"),
                               emit: { event in events.withLock { $0.append(event) } })
        core.appProcessEvidence = { _ in ["process not running"] }
        return core
    }

    /// inapp-boost モードの組み立て。alive == nil かつ probe == false なら照会そのものが無い(実機)
    private func iosCore(primary: FakeDriver, springBoard: FakeDriver, probe: (@Sendable (String) async -> Bool?)?,
                         events: LockedValue<[ScenarioEvent]>) -> FTDriveCore {
        let core = FTDriveCore(driver: primary, platform: "ios", app: Self.bundle,
                               scenarioID: "T.S0010", scenarioTitle: "t",
                               delegate: nil, healingEnabled: false, tunables: RunTunables(), dryRun: false,
                               fingerprintCacheURL: URL(fileURLWithPath: NSTemporaryDirectory())
                                   .appendingPathComponent("ft-stopped-mark-test.json"),
                               fallbackDriver: springBoard, primaryCaptureOmitsSystemUI: true,
                               typeDriver: FakeDriver(), emit: { event in events.withLock { $0.append(event) } })
        core.appDisplayName = Self.iconName
        core.appAliveProbe = probe
        return core
    }

    private func logs(_ events: LockedValue<[ScenarioEvent]>) -> [String] {
        events.withLock { $0.filter { $0.kind == "log" }.compactMap(\.message) }
    }

    private func failedDetails(_ events: LockedValue<[ScenarioEvent]>) -> [String] {
        events.withLock { $0.filter { $0.kind == "step" && $0.status == "failed" }.compactMap(\.detail) }
    }

    /// 止めた後に断ったステップの失敗に、前面の窓を「吸った」と言わない(何も送っていない。33周目 phys F1・36周目 phys)
    func testWindowsInFrontAfterTheScenarioStoppedTheAppAreNotSaidToSwallow() {
        let events = LockedValue<[ScenarioEvent]>([])
        let core = androidCore(FakeDriver(), events: events)
        core.foregroundOverlays = { _ in ["com.android.systemui/NotificationShade"] }
        FTRuntime.bootstrap(core: core, dslThread: Thread.current)
        defer { FTRuntime.tearDown() }
        launchApp()
        terminateApp()
        tap("#nav_missing")
        let all = logs(events).joined(separator: "\n")
        XCTAssertTrue(all.contains("Another window is in front of the app"), all)
        XCTAssertFalse(all.contains("swallowed"), all)
    }

    /// 解決できずに撃っていない手(notFound)の赤に「操作が吸われたかも」を付けない(窓の事実は言う)
    func testWindowsInFrontAfterAnUnresolvedStepAreNotSaidToSwallow() {
        let events = LockedValue<[ScenarioEvent]>([])
        let core = androidCore(FakeDriver(), events: events)
        core.foregroundOverlays = { _ in ["com.android.systemui/NotificationShade"] }
        FTRuntime.bootstrap(core: core, dslThread: Thread.current)
        defer { FTRuntime.tearDown() }
        launchApp()
        tap("#nav_missing", waitSeconds: 0)
        let all = logs(events).joined(separator: "\n")
        XCTAssertTrue(all.contains("Another window is in front of the app"), all)
        XCTAssertFalse(all.contains("swallowed"), all)
        // notFound は撃っていないと確かめたときだけ撃っていない側(探索の払いを撃った後の notFound は吸われうる)
        XCTAssertTrue(FTDriveCore.nothingToSwallow(kind: .notFound, nothingFiredThisStep: true, precedingTap: false))
        XCTAssertFalse(FTDriveCore.nothingToSwallow(kind: .notFound, nothingFiredThisStep: false, precedingTap: false))
        XCTAssertTrue(FTDriveCore.nothingToSwallow(kind: .selectorSyntax, nothingFiredThisStep: false, precedingTap: false))
        XCTAssertFalse(FTDriveCore.nothingToSwallow(kind: .driverError, nothingFiredThisStep: true, precedingTap: false))
        // その前の tap が残っていれば、このステップが撃っていなくても(構文の断りも)吸われた可能性は言う
        XCTAssertFalse(FTDriveCore.nothingToSwallow(kind: .notFound, nothingFiredThisStep: true, precedingTap: true))
        XCTAssertFalse(FTDriveCore.nothingToSwallow(kind: .selectorSyntax, nothingFiredThisStep: false, precedingTap: true))
    }

    /// ifCanSelect の構文誤りの赤(撃っていない)にも「操作が吸われたかも」を付けない(handleFailure へ failureKind を渡す)
    func testWindowsInFrontAfterAnIfCanSelectSyntaxErrorAreNotSaidToSwallow() {
        let events = LockedValue<[ScenarioEvent]>([])
        let core = androidCore(FakeDriver(), events: events)
        core.foregroundOverlays = { _ in ["com.android.systemui/NotificationShade"] }
        FTRuntime.bootstrap(core: core, dslThread: Thread.current)
        defer { FTRuntime.tearDown() }
        launchApp()
        ifCanSelect("#a:rigth(x)") { }
        let all = logs(events).joined(separator: "\n")
        XCTAssertTrue(all.contains("Another window is in front of the app"), all)
        XCTAssertFalse(all.contains("swallowed"), all)
    }

    /// 起動に失敗したシナリオ(未インストール等)の赤に、前面の窓を言わない(アプリは一度も前面に出ていない)
    func testWindowsInFrontAreNotSaidWhenTheLaunchNeverSucceeded() {
        struct LaunchFailed: Error {}
        let events = LockedValue<[ScenarioEvent]>([])
        let driver = FakeDriver()
        driver.launchError = LaunchFailed()
        let core = androidCore(driver, events: events)
        core.foregroundOverlays = { _ in ["com.android.systemui/NotificationShade"] }
        FTRuntime.bootstrap(core: core, dslThread: Thread.current)
        defer { FTRuntime.tearDown() }
        launchApp()
        let all = logs(events).joined(separator: "\n")
        XCTAssertFalse(all.contains("Another window is in front of the app"), all)
    }

    // MARK: 1. 印の寿命

    /// Android の back / swipe(アプリを起こさない)を挟んでも印は残り、続く赤は「止めた」と言って「クラッシュしたかも」と言わない
    func testNonWakingStepsKeepTheStoppedMark() {
        let events = LockedValue<[ScenarioEvent]>([])
        let core = androidCore(FakeDriver(), events: events)
        FTRuntime.bootstrap(core: core, dslThread: Thread.current)
        defer { FTRuntime.tearDown() }

        launchApp()
        terminateApp()
        back()
        swipe(.up)
        XCTAssertTrue(core.appStoppedByScenario)
        XCTAssertEqual(core.appStoppedCommand, "terminateApp")
        exist("#gone", waitSeconds: 0)

        let lines = logs(events)
        XCTAssertTrue(lines.contains { $0.contains("stopped by this scenario's terminateApp()") }, "\(lines)")
        XCTAssertFalse(lines.contains { $0.contains("may have crashed") }, "\(lines)")
    }

    /// 反対の向き: アプリを起こしうる操作(tap・openURL・launchApp)は印を消し、続く赤は従来どおり死の証拠を言う
    func testWakingStepsClearTheStoppedMark() {
        for wake in [{ tap("#a") }, { openURL("myapp://x") }, { launchApp() }] as [() -> Void] {
            let events = LockedValue<[ScenarioEvent]>([])
            let core = androidCore(FakeDriver(), events: events)
            core.appProcessEvidence = { _ in [] }  // 起こせた(openURL の後に居なければ、openURL 自身が赤になる)
            FTRuntime.bootstrap(core: core, dslThread: Thread.current)
            defer { FTRuntime.tearDown() }

            launchApp()
            terminateApp()
            XCTAssertTrue(core.appStoppedByScenario)
            wake()
            XCTAssertFalse(core.appStoppedByScenario)
        }
    }

    /// 別のアプリを指した clearAppData / removeApp は対象アプリの停止に数えない(対象アプリが居ない赤に
    /// 「this scenario stopped it」と言った)。引数なし・対象アプリの ID を書いた形は従来どおり数える
    func testStoppingAnotherAppDoesNotMarkTheAppUnderTestStopped() {
        let cases: [(() -> Void, Bool)] = [
            ({ clearAppData("com.android.camera2") }, false),
            ({ removeApp("com.android.camera2") }, false),
            ({ clearAppData() }, true),
            ({ clearAppData(Self.bundle) }, true),
            ({ removeApp(Self.bundle) }, true),
        ]
        for (stop, stopsTarget) in cases {
            let events = LockedValue<[ScenarioEvent]>([])
            let core = androidCore(FakeDriver(), events: events)
            FTRuntime.bootstrap(core: core, dslThread: Thread.current)
            defer { FTRuntime.tearDown() }
            launchApp()
            stop()
            XCTAssertEqual(core.appStoppedByScenario, stopsTarget)
            XCTAssertEqual(core.executor.appUnderTestLife.isStopped, stopsTarget)
        }
    }

    // MARK: 2. iOS 実機(照会なし)





    // MARK: 4. removeApp の後の案内

    func testBackAfterRemoveAppPointsAtInstallAppNotLaunchApp() {
        let (primary, springBoard) = (FakeDriver(), FakeDriver())
        let events = LockedValue<[ScenarioEvent]>([])
        let core = iosCore(primary: primary, springBoard: springBoard, probe: nil, events: events)
        FTRuntime.bootstrap(core: core, dslThread: Thread.current)
        defer { FTRuntime.tearDown() }

        launchApp()
        removeApp()
        back()

        let details = failedDetails(events)
        XCTAssertTrue(details.contains { $0.contains("installApp()") && !$0.contains("Launch it first") }, "\(details)")
    }

    func testAndroidRefusalAfterRemoveAppPointsAtInstallApp() {
        let events = LockedValue<[ScenarioEvent]>([])
        let core = androidCore(FakeDriver(), events: events)
        core.appProcessRunning = { _ in false }
        FTRuntime.bootstrap(core: core, dslThread: Thread.current)
        defer { FTRuntime.tearDown() }

        launchApp()
        removeApp()
        tap("#missing", waitSeconds: 0)

        let details = failedDetails(events)
        XCTAssertTrue(details.contains { $0.contains("installApp()") }, "\(details)")
    }

    func testAndroidRefusalAfterTerminateAppStillSaysLaunchApp() {
        let events = LockedValue<[ScenarioEvent]>([])
        let core = androidCore(FakeDriver(), events: events)
        core.appProcessRunning = { _ in false }
        FTRuntime.bootstrap(core: core, dslThread: Thread.current)
        defer { FTRuntime.tearDown() }

        launchApp()
        terminateApp()
        tap("#missing", waitSeconds: 0)

        let details = failedDetails(events)
        XCTAssertTrue(details.contains { $0.contains("Launch it first (launchApp())") }, "\(details)")
    }

    // MARK: 5. 止めたコマンドの取り違え

    /// ドライバ層の「自分で止めた」の文は、止めたコマンドを名指さない(clearAppData でも terminateApp と言っていた)
    func testStoppedBySessionFateMessageNamesNoCommand() {
        let context = DriverErrorContext(bridge: .iosInApp, physicalDevice: false, appFate: .stoppedBySession)
        let text = DriverErrorMessage.unreachable(context: context, detail: "")
        XCTAssertTrue(text.contains("this session stopped it"), text)
        XCTAssertFalse(text.contains("terminateApp"), text)
    }

    /// 別のアプリを launchApp しても対象アプリは止まったまま(印を落とさない)。`AppUnderTestLifeRecord` の数え方と同じ
    func testLaunchingAnotherAppDoesNotClearTheStoppedMark() {
        let events = LockedValue<[ScenarioEvent]>([])
        let core = androidCore(FakeDriver(), events: events)
        XCTAssertFalse(core.wakesStoppedApp(command: "launchApp", launchedBundleID: "com.android.settings"))
        XCTAssertFalse(core.wakesStoppedApp(command: "restartApp", launchedBundleID: "com.android.settings"))
        XCTAssertFalse(core.wakesStoppedApp(command: "launchApp", launchedBundleID: nil))
        XCTAssertTrue(core.wakesStoppedApp(command: "launchApp", launchedBundleID: Self.bundle))
        XCTAssertTrue(core.wakesStoppedApp(command: "restartApp", launchedBundleID: Self.bundle))
        XCTAssertTrue(core.wakesStoppedApp(command: "tapAppIcon"), "アイコンを押して起こしうる操作は今のまま")
    }
}
