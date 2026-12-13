// 落ちた・外から止められたアプリの後の分岐(DR-317)と、起こす手が失敗した後の失敗の証跡。
// 偽ドライバで production の DSL(ifCanSelect / repeatWhileCanSelect / launchApp)の経路を通す。

import XCTest
import FTCore
import FTTestSupport
@testable import FTDSL

final class AppGoneBranchDSLTests: XCTestCase {

    private static let bundle = "com.example.app"
    private static let launcher = "com.google.android.apps.nexuslauncher"

    private final class FakeDriver: AppDriver, @unchecked Sendable {
        // テストのスレッドと DSL の FTSync の間で順に触るだけ(同時には触らない)
        var owner: String? = "com.example.app"
        var launchError: Error?
        func element(_ label: String) -> ElementInfo {
            ElementInfo(ref: 1, type: "button", identifier: nil, label: label, value: nil, placeholder: nil, enabled: true,
                        frame: FTRect(x: 10, y: 10, width: 100, height: 40), depth: 0)
        }
        func status() async throws -> StatusResponse {
            StatusResponse(ready: true, device: "stub", osVersion: "-", sessionBundleID: nil)
        }
        func install(packagePath: String) async throws -> String? { nil }
        func uninstall(bundleID: String) async throws {}
        func isAppForeground(bundleID: String) async throws -> Bool { true }
        func launch(bundleID: String) async throws { if let launchError { throw launchError } }
        func openURL(_ url: String, bundleID: String?) async throws {}
        func snapshot() async throws -> SnapshotResponse {
            let label = owner == "com.example.app" ? "Home" : "Chrome"
            return SnapshotResponse(sessionBundleID: owner, screen: FTRect(x: 0, y: 0, width: 400, height: 800),
                                    elements: [element(label)], truncatedCount: 0)
        }
        func tap(ref: Int) async throws {}
        func tap(x: Double, y: Double) async throws {}
        func press(ref: Int, duration: Double) async throws {}
        func type(ref: Int?, text: String) async throws {}
        func swipe(_ direction: FTSwipeDirection) async throws {}
        func screenshot() async throws -> Data { Data([0x01]) }
        func terminate() async throws {}
        func back() async throws {}
    }

    private func makeCore(_ driver: FakeDriver, events: LockedValue<[ScenarioEvent]>) -> FTDriveCore {
        let core = FTDriveCore(driver: driver, platform: "android", app: Self.bundle,
                               scenarioID: "T.S0010", scenarioTitle: "t",
                               delegate: nil, healingEnabled: false, tunables: RunTunables(),
                               fmTextVisibilityCheckEnabled: false, occlusionOCREnabled: false, dryRun: false,
                               fingerprintCacheURL: URL(fileURLWithPath: NSTemporaryDirectory())
                                   .appendingPathComponent("ft-app-gone-branch-test.json"),
                               emit: { event in events.withLock { $0.append(event) } })
        core.appProcessEvidence = { _ in [] }
        return core
    }

    private func failedDetails(_ events: LockedValue<[ScenarioEvent]>) -> [String] {
        events.withLock { $0.filter { $0.kind == "step" && $0.status == "failed" }.compactMap(\.detail) }
    }

    /// ランチャーにある文字で成立させず、プロセスが居ないことで赤にする(ブロックを実行しない)
    func testIfCanSelectOnTheLauncherAfterTheAppProcessIsGoneFailsInsteadOfBranching() {
        let driver = FakeDriver()
        let events = LockedValue<[ScenarioEvent]>([])
        let core = makeCore(driver, events: events)
        core.appProcessRunning = { _ in false }
        FTRuntime.bootstrap(core: core, dslThread: Thread.current)
        defer { FTRuntime.tearDown() }
        launchApp()
        driver.owner = Self.launcher  // クラッシュ後の前面
        var ran = false
        ifCanSelect("Chrome", waitSeconds: 0) { ran = true }
        XCTAssertFalse(ran, "別のアプリの木で分岐を決めた")
        let details = failedDetails(events)
        XCTAssertTrue(details.contains { $0.contains("is not running") && $0.contains(Self.launcher) }, "\(details)")
    }

    func testRepeatWhileCanSelectOnTheLauncherAfterTheAppProcessIsGoneDoesNotLoop() {
        let driver = FakeDriver()
        let events = LockedValue<[ScenarioEvent]>([])
        let core = makeCore(driver, events: events)
        core.appProcessRunning = { _ in false }
        FTRuntime.bootstrap(core: core, dslThread: Thread.current)
        defer { FTRuntime.tearDown() }
        launchApp()
        driver.owner = Self.launcher
        var loops = 0
        repeatWhileCanSelect("Chrome", maxLoopCount: 3, waitSeconds: 0) { loops += 1 }
        XCTAssertEqual(loops, 0)
        XCTAssertFalse(failedDetails(events).isEmpty)
    }

    /// 待ちを書いた条件でも、プロセスが居ないと分かった時点で待たずに返る(待っても戻らない = 起こし直すのはシナリオ)
    func testCanSelectWithAWaitReturnsAtOnceWhenTheAppProcessIsGone() {
        let driver = FakeDriver()
        let events = LockedValue<[ScenarioEvent]>([])
        let core = makeCore(driver, events: events)
        core.appProcessRunning = { _ in false }
        FTRuntime.bootstrap(core: core, dslThread: Thread.current)
        defer { FTRuntime.tearDown() }
        launchApp()
        driver.owner = Self.launcher
        var loops = 0
        let start = Date()
        repeatWhileCanSelect("Chrome", maxLoopCount: 3, waitSeconds: 3) { loops += 1 }
        XCTAssertEqual(loops, 0)
        XCTAssertLessThan(Date().timeIntervalSince(start), 2, "waitSeconds の終わりまで読み続けた")
    }

    /// 陰性対照: プロセスが居る(別のアプリへ移っただけ)なら従来どおり分岐を決める
    func testIfCanSelectStillBranchesWhenTheProcessRuns() {
        let driver = FakeDriver()
        let events = LockedValue<[ScenarioEvent]>([])
        let core = makeCore(driver, events: events)
        core.appProcessRunning = { _ in true }
        FTRuntime.bootstrap(core: core, dslThread: Thread.current)
        defer { FTRuntime.tearDown() }
        launchApp()
        driver.owner = Self.launcher
        var ran = false
        ifCanSelect("Chrome", waitSeconds: 0) { ran = true }
        XCTAssertTrue(ran)
        XCTAssertTrue(failedDetails(events).isEmpty, "\(failedDetails(events))")
    }

    // MARK: - 起こす手が失敗した後の証跡

    /// 止めた後の launchApp() が失敗したら、失敗の証跡は「どのステップも起動していない」と言わない
    func testFailedLaunchAfterAStopDoesNotSayNoStepStartedTheApp() {
        struct Boom: Error, LocalizedError { var errorDescription: String? { "the app process exited before the in-app bridge answered" } }
        let driver = FakeDriver()
        let events = LockedValue<[ScenarioEvent]>([])
        let core = makeCore(driver, events: events)
        FTRuntime.bootstrap(core: core, dslThread: Thread.current)
        defer { FTRuntime.tearDown() }
        launchApp()
        terminateApp()
        driver.launchError = Boom()
        launchApp()
        let logs = events.withLock { $0.filter { $0.kind == "log" }.compactMap(\.message) }.joined(separator: "\n")
        XCTAssertFalse(logs.contains("no later step started it again"), logs)
        XCTAssertTrue(logs.contains("a later launch attempt failed"), logs)
    }

    /// 陰性対照: 起こす手が1度も失敗していなければ従来の文
    func testFailureAfterAStopWithoutALaunchAttemptStillSaysNoStepStartedTheApp() {
        let driver = FakeDriver()
        let events = LockedValue<[ScenarioEvent]>([])
        let core = makeCore(driver, events: events)
        core.appProcessRunning = { _ in false }
        FTRuntime.bootstrap(core: core, dslThread: Thread.current)
        defer { FTRuntime.tearDown() }
        launchApp()
        terminateApp()
        tap("#missing", waitSeconds: 0)
        let logs = events.withLock { $0.filter { $0.kind == "log" }.compactMap(\.message) }.joined(separator: "\n")
        XCTAssertTrue(logs.contains("no later step started it again"), logs)
    }
}
