// DSL の配線: home() / back() / appSwitcher() の前の iosAlertHandler の門と、openURL が起こし直した事実の記録

import XCTest
@testable import FTCore
@testable import FTDSL

final class DirectOperationAlertGateTests: XCTestCase {
    private final class StubDriver: AppDriver, @unchecked Sendable {
        /// true の間は SpringBoard のアラートが前面(登録のボタンを押すと消える)
        var alertUp = false
        var relaunchesOnOpenURL = false
        private(set) var sent: [String] = []
        func status() async throws -> StatusResponse {
            StatusResponse(ready: true, device: "stub", osVersion: "-", sessionBundleID: nil)
        }
        func install(packagePath: String) async throws -> String? { nil }
        func uninstall(bundleID: String) async throws {}
        func isAppForeground(bundleID: String) async throws -> Bool { true }
        func launch(bundleID: String) async throws {}
        func systemAlert() async -> Probe<SystemAlertProbeResponse> {
            .value(SystemAlertProbeResponse(present: alertUp, title: "写真ライブラリへのアクセス", buttons: ["許可しない"]))
        }
        func snapshot() async throws -> SnapshotResponse {
            SnapshotResponse(
                sessionBundleID: "com.example.app", screen: FTRect(x: 0, y: 0, width: 400, height: 800),
                elements: !alertUp ? [] : [
                    ElementInfo(ref: 100, type: "alert", identifier: nil, label: "写真ライブラリへのアクセス", value: nil,
                                placeholder: nil, enabled: true, frame: FTRect(x: 0, y: 0, width: 300, height: 200), depth: 0),
                    ElementInfo(ref: 9, type: "button", identifier: nil, label: "許可しない", value: nil, placeholder: nil,
                                enabled: true, frame: FTRect(x: 1, y: 1, width: 10, height: 10), depth: 1)],
                truncatedCount: 0)
        }
        func tap(ref: Int) async throws { sent.append("tap"); alertUp = false }
        func tap(x: Double, y: Double) async throws {}
        func type(ref: Int?, text: String) async throws {}
        func swipe(_ direction: FTSwipeDirection) async throws {}
        func press(ref: Int, duration: Double) async throws {}
        func screenshot() async throws -> Data { Data() }
        func terminate() async throws {}
        func home() async throws { sent.append("home") }
        func back() async throws { sent.append("back") }
        func openAppSwitcher() async throws { sent.append("appSwitcher") }
        func openURL(_ url: String, bundleID: String?) async throws {
            if relaunchesOnOpenURL { OpenURLRelaunchSink.current?.noteRelaunchAfterRefusal() }
        }
    }

    private func run(_ driver: StubDriver, _ body: () -> Void) -> FTDriveCore {
        let core = FTDriveCore(driver: driver, platform: "ios", app: "com.example.app",
                               scenarioID: "T.S0010", scenarioTitle: "t",
                               delegate: nil, healingEnabled: false, tunables: RunTunables(),
                               fmTextVisibilityCheckEnabled: false, occlusionOCREnabled: false, dryRun: false,
                               fingerprintCacheURL: URL(fileURLWithPath: NSTemporaryDirectory())
                                   .appendingPathComponent("ft-direct-alert-gate-test.json"),
                               fallbackDriver: driver,
                               emit: { _ in })
        FTRuntime.bootstrap(core: core, dslThread: Thread.current)
        defer { FTRuntime.tearDown() }
        body()
        return core
    }

    func testRegisteredAlertIsPressedBeforeHomeBackAndAppSwitcher() {
        for (name, command) in [("home", { home() }), ("back", { back() }), ("appSwitcher", { appSwitcher() })]
            as [(String, () -> Void)] {
            let driver = StubDriver()
            _ = run(driver) {
                launchApp()
                iosAlertHandler(alert: "*写真*", button: "許可しない")
                driver.alertUp = true
                command()
            }
            XCTAssertEqual(driver.sent, ["tap", name], name)
        }
    }

    func testWithoutRegistrationNoButtonIsPressed() {
        let driver = StubDriver()
        _ = run(driver) {
            driver.alertUp = true
            home()
        }
        XCTAssertEqual(driver.sent, ["home"])
    }

    private func absent(relaunches: Bool, launched: Bool = true, between: () -> Void = {}) -> String? {
        let driver = StubDriver()
        driver.relaunchesOnOpenURL = relaunches
        return run(driver) {
            if launched { launchApp() }
            between()
            openURL("ftexample://x")
        }.appAbsentBeforeCommand
    }

    func testOpenURLThatRelaunchedTheAppIsRecorded() {
        XCTAssertEqual(absent(relaunches: true), "openURL")
    }

    func testNotRecordedWithoutARelaunchOrWhenTheScenarioExplainsIt() {
        XCTAssertNil(absent(relaunches: false))
        XCTAssertNil(absent(relaunches: true, launched: false))
        XCTAssertNil(absent(relaunches: true, between: { terminateApp() }))
    }

    /// 起こし直しを立てるのは in-app のドライバ(接続を断られた回・別のアプリが開きうる URL でない回だけ)
    func testInAppDriverReportsTheRelaunchOnlyForItsOwnURL() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let source = try String(contentsOf: root.appendingPathComponent("Sources/FTBridgeClient/InAppDriver.swift"), encoding: .utf8)
        XCTAssertTrue(source.contains("relaunchedAfterRefusal = lastLaunchTimingValue?.inAppBridgeRefusedBeforeLaunch == true"))
        XCTAssertTrue(source.contains("} else if relaunchedAfterRefusal {"))
        XCTAssertTrue(source.contains("OpenURLRelaunchSink.current?.noteRelaunchAfterRefusal()"))
    }
}
