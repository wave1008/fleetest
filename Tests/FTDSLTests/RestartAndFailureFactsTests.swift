// restartApp が止めるのは名指しのアプリだけ・システムアラートの下の失敗は背面の要素一覧を載せない・失敗の素性

import XCTest
@testable import FTCore
@testable import FTDSL

final class RestartAndFailureFactsTests: XCTestCase {
    private final class Driver: AppDriver, @unchecked Sendable {
        var alertUp = false
        var homeFails = false
        var screenshotFails = false
        private(set) var launched: [String] = []
        private(set) var terminateCalls = 0
        func status() async throws -> StatusResponse {
            StatusResponse(ready: true, device: "stub", osVersion: "-", sessionBundleID: nil)
        }
        func install(packagePath: String) async throws -> String? { nil }
        func uninstall(bundleID: String) async throws {}
        func isAppForeground(bundleID: String) async throws -> Bool { true }
        func launch(bundleID: String) async throws { launched.append(bundleID) }
        func systemAlert() async -> Probe<SystemAlertProbeResponse> {
            .value(SystemAlertProbeResponse(present: alertUp, title: "写真ライブラリへのアクセス", buttons: ["許可しない"]))
        }
        func snapshot() async throws -> SnapshotResponse {
            SnapshotResponse(
                sessionBundleID: "com.example.app", screen: FTRect(x: 0, y: 0, width: 400, height: 800),
                elements: [ElementInfo(ref: 1, type: "button", identifier: "behind", label: "behind", value: nil,
                                       placeholder: nil, enabled: true,
                                       frame: FTRect(x: 1, y: 1, width: 100, height: 40), depth: 0)],
                truncatedCount: 0)
        }
        func tap(ref: Int) async throws {}
        func tap(x: Double, y: Double) async throws {}
        func type(ref: Int?, text: String) async throws {}
        func swipe(_ direction: FTSwipeDirection) async throws {}
        func press(ref: Int, duration: Double) async throws {}
        func screenshot() async throws -> Data {
            if screenshotFails {
                throw DriverError.bridgeUnreachable(
                    context: DriverErrorContext(bridge: .android, physicalDevice: false), detail: "gone")
            }
            return Data()
        }
        func terminate() async throws { terminateCalls += 1 }
        func home() async throws {
            if homeFails { throw DriverError.badResponse(status: 422, body: "no") }
        }
    }

    private func run(_ driver: Driver, events: LockedValue<[ScenarioEvent]> = LockedValue([]),
                     _ body: () -> Void) -> FTDriveCore {
        let core = FTDriveCore(driver: driver, platform: "ios", app: "com.example.app",
                               scenarioID: "T.S0010", scenarioTitle: "t",
                               delegate: nil, healingEnabled: false, tunables: RunTunables(),
                               fmTextVisibilityCheckEnabled: false, occlusionOCREnabled: false, dryRun: false,
                               fingerprintCacheURL: URL(fileURLWithPath: NSTemporaryDirectory())
                                   .appendingPathComponent("ft-restart-failure-facts.json"),
                               fallbackDriver: driver,
                               emit: { event in events.withLock { $0.append(event) } })
        FTRuntime.bootstrap(core: core, dslThread: Thread.current)
        defer { FTRuntime.tearDown() }
        body()
        return core
    }

    func testRestartAppDoesNotTerminateTheRememberedApp() {
        let driver = Driver()
        _ = run(driver) {
            launchApp()
            restartApp("com.example.other")
        }
        XCTAssertEqual(driver.launched, ["com.example.app", "com.example.other"])
        XCTAssertEqual(driver.terminateCalls, 0)
    }

    private func failedScene(alertUp: Bool, _ body: () -> Void) -> SceneRecordData? {
        let driver = Driver()
        driver.homeFails = true
        let core = run(driver) {
            scenario {
                scene(1, "s") {
                    action {
                        driver.alertUp = alertUp
                        body()
                    }
                }
            }
        }
        return core.finalRecord.scenes.first
    }

    func testFailureUnderASystemAlertOmitsTheElementsBehindIt() {
        let commands: [(String, () -> Void)] = [
            ("registered handler that cannot press", {
                iosAlertHandler(alert: "*写真*", button: "no such button")
                tap("#not_in_the_alert")
            }),
            ("home refused by the driver", { home() }),
        ]
        for (name, command) in commands {
            let hidden = failedScene(alertUp: true, command)
            XCTAssertNil(hidden?.failureElements, name)
            XCTAssertEqual(hidden?.failureUnderSystemAlert, true, name)
        }
        // 対照: アラートが無い失敗は一覧を載せる
        let shown = failedScene(alertUp: false) { home() }
        XCTAssertNotNil(shown?.failureElements)
        XCTAssertEqual(shown?.failureUnderSystemAlert, false)
    }

    func testScreenshotAndStubDeclarationFailuresCarryAKind() {
        let cases: [(String, String, () -> Void)] = [
            ("screenshot", "driver-unreachable", { screenshot() }),
            ("stub", "argument-rejected", { stub("not a request", status: 200) }),
        ]
        for (name, expected, command) in cases {
            let driver = Driver()
            driver.screenshotFails = true
            let events = LockedValue<[ScenarioEvent]>([])
            _ = run(driver, events: events) { scenario { scene(1, "s") { action { command() } } } }
            let failed = events.value.first { $0.kind == "step" && $0.status == "failed" }
            XCTAssertEqual(failed?.failureKind, expected, name)
        }
    }

    func testAlertHandlerDeclarationsRecordNoStep() {
        let events = LockedValue<[ScenarioEvent]>([])
        _ = run(Driver(), events: events) {
            scenario {
                scene(1, "s") {
                    action {
                        iosAlertHandler(alert: "*写真*", button: "許可しない")
                        irregularHandler("#promo", dismiss: "#close")
                        disableHandler()
                        enableHandler()
                    }
                }
            }
        }
        XCTAssertEqual(events.value.filter { $0.kind == "step" }.compactMap(\.description), [])
    }
}
