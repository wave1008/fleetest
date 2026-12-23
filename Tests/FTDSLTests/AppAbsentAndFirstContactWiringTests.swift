// DSL の配線: launchApp() の直前に居なかった事実の拾い方・起動前の前面の確かめを解くコマンド・back() の戻るボタンの門

import XCTest
@testable import FTCore
@testable import FTDSL

final class AppAbsentAndFirstContactWiringTests: XCTestCase {
    private final class StubDriver: AppDriver, @unchecked Sendable {
        var refusedBeforeLaunch = false
        var stackDepth = 1
        /// in-app の木に自前の戻るボタンがあるか
        var hasOwnBackButton = false
        private(set) var backButtonSkipped: Bool?
        private(set) var lastLaunchTiming: LaunchTiming?
        func status() async throws -> StatusResponse {
            StatusResponse(ready: true, device: "stub", osVersion: "-", sessionBundleID: nil)
        }
        func install(packagePath: String) async throws -> String? { nil }
        func uninstall(bundleID: String) async throws {}
        func isAppForeground(bundleID: String) async throws -> Bool { true }
        func launch(bundleID: String) async throws {
            lastLaunchTiming = LaunchTiming(actionMs: 1, waitMs: 1, inAppBridgeRefusedBeforeLaunch: refusedBeforeLaunch)
        }
        func snapshot() async throws -> SnapshotResponse {
            SnapshotResponse(sessionBundleID: "com.example.app", screen: FTRect(x: 0, y: 0, width: 400, height: 800),
                             elements: [ElementInfo(ref: 1, type: "button", identifier: hasOwnBackButton ? "BackButton" : "btn_ok", label: "OK",
                                                    value: nil, placeholder: nil, enabled: true,
                                                    frame: FTRect(x: 0, y: 50, width: 80, height: 44), depth: 1)],
                             truncatedCount: 0)
        }
        func inAppBackGesture() async -> BackGestureFactsResponse? {
            BackGestureFactsResponse(stacks: [.init(depth: stackDepth, popEnabled: true)], leftEdgeRecognizers: [],
                                     flutterSurface: false)
        }
        func back() async throws { backButtonSkipped = await BackGestureGate.current?.skipsBackButton() }
        func home() async throws {}
        func tap(ref: Int) async throws {}
        func tap(x: Double, y: Double) async throws {}
        func type(ref: Int?, text: String) async throws {}
        func swipe(_ direction: FTSwipeDirection) async throws {}
        func press(ref: Int, duration: Double) async throws {}
        func screenshot() async throws -> Data { Data() }
        func terminate() async throws {}
    }

    private func run(_ driver: StubDriver = StubDriver(), _ body: (FTDriveCore) -> Void) -> FTDriveCore {
        let core = FTDriveCore(driver: driver, platform: "ios", app: "com.example.app",
                               scenarioID: "T.S0010", scenarioTitle: "t",
                               delegate: nil, healingEnabled: false, tunables: RunTunables(),
                               fmTextVisibilityCheckEnabled: false, occlusionOCREnabled: false, dryRun: false,
                               fingerprintCacheURL: URL(fileURLWithPath: NSTemporaryDirectory())
                                   .appendingPathComponent("ft-app-absent-wiring-test.json"),
                               emit: { _ in })
        FTRuntime.bootstrap(core: core, dslThread: Thread.current)
        defer { FTRuntime.tearDown() }
        body(core)
        return core
    }

    private func absent(refused: Bool, between: () -> Void = {}, second: () -> Void = { launchApp() }) -> Bool {
        let driver = StubDriver()
        return run(driver) { _ in
            launchApp()
            driver.refusedBeforeLaunch = refused
            between()
            second()
        }.appAbsentBeforeLaunch
    }

    func testAppThatWentAwayBeforeLaunchAppIsRecorded() {
        XCTAssertTrue(absent(refused: true))
    }

    func testNotRecordedWhenTheScenarioExplainsTheAbsenceOrNothingWasRefused() {
        XCTAssertFalse(absent(refused: false))
        XCTAssertFalse(absent(refused: true, between: { terminateApp() }))
        XCTAssertFalse(absent(refused: true, second: { restartApp() }))
        let driver = StubDriver()
        driver.refusedBeforeLaunch = true
        XCTAssertFalse(run(driver) { _ in launchApp() }.appAbsentBeforeLaunch, "最初の起動は居ないのが当然")
    }

    func testInstallSinceTheLastLaunchIsNotReported() {
        XCTAssertFalse(UnobservedAppProcessLoss.shouldNoteAbsentBeforeLaunch(
            command: "launchApp", launchedBundleID: "a", target: "a", lifeBeforeLaunch: .launched,
            installedSinceLaunch: true, bridgeRefused: true))
        XCTAssertFalse(UnobservedAppProcessLoss.shouldNoteAbsentBeforeLaunch(
            command: "launchApp", launchedBundleID: "other", target: "a", lifeBeforeLaunch: .launched,
            installedSinceLaunch: false, bridgeRefused: true))
    }

    func testCommandsThatChooseAScreenEndTheFirstContactCheck() {
        for command in [{ launchApp() }, { home() }, { terminateApp() }, { clearAppData() }] as [() -> Void] {
            let core = run { core in
                core.checkForegroundBeforeFirstContact()
                command()
            }
            XCTAssertFalse(core.executor.checksForegroundBeforeFirstContact)
        }
        let core = run { core in
            core.checkForegroundBeforeFirstContact()
            FTDSL.wait(0)
        }
        XCTAssertTrue(core.executor.checksForegroundBeforeFirstContact)
    }

    func testBackPassesTheStackRootFactToTheDriver() {
        for (depth, ownButton, skipped) in [(1, false, true), (2, false, false), (1, true, false)] {
            let driver = StubDriver()
            driver.stackDepth = depth
            driver.hasOwnBackButton = ownButton
            _ = run(driver) { _ in back() }
            XCTAssertEqual(driver.backButtonSkipped, skipped, "depth \(depth) ownButton \(ownButton)")
        }
    }
}
