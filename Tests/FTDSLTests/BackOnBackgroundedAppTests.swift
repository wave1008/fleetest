// 外から背面へ回されたアプリへの back()(inapp-boost = XCUITest ブリッジが撃つ)の時間切れの帰属。
// 他の手と同じ StepExecutor.attributingBackgroundedApp が、プロセスの生死と前面の照会の2つを確かめた回だけ背面と言う

import XCTest
@testable import FTCore
@testable import FTDSL

final class BackOnBackgroundedAppTests: XCTestCase {
    private final class Bridge: AppDriver, @unchecked Sendable {
        var error: Error?
        var inFront: Bool? = false
        private(set) var backs = 0
        private(set) var homes = 0
        var foregroundAsks = 0
        func back() async throws { backs += 1; if let error { throw error } }
        func home() async throws { homes += 1; if let error { throw error } }
        func isAppForeground(bundleID: String) async throws -> Bool {
            foregroundAsks += 1
            guard let inFront else { throw DriverError.badResponse(status: 500, body: "no answer") }
            return inFront
        }
        func status() async throws -> StatusResponse {
            StatusResponse(ready: true, device: "stub", osVersion: "-", sessionBundleID: nil)
        }
        func install(packagePath: String) async throws -> String? { nil }
        func uninstall(bundleID: String) async throws {}
        func launch(bundleID: String) async throws {}
        func snapshot() async throws -> SnapshotResponse {
            SnapshotResponse(sessionBundleID: "com.example.app", screen: FTRect(x: 0, y: 0, width: 400, height: 800),
                             elements: [], truncatedCount: 0)
        }
        func tap(ref: Int) async throws {}
        func tap(x: Double, y: Double) async throws {}
        func press(ref: Int, duration: Double) async throws {}
        func type(ref: Int?, text: String) async throws {}
        func swipe(_ direction: FTSwipeDirection) async throws {}
        func screenshot() async throws -> Data { Data([0x01]) }
        func terminate() async throws {}
    }

    private static let timedOut = DriverError.bridgeUnreachable(
        context: DriverErrorContext(bridge: .iosXCUITest, physicalDevice: false), detail: "The request timed out.")

    /// 戻り値 = 失敗したステップ(無ければ nil)・XCUITest 側の役・生死を聞いた回数
    private func run(error: Error?, inFront: Bool?, alive: Bool?, _ command: () -> Void)
        -> (failed: ScenarioEvent?, bridge: Bridge, fallback: Bridge, aliveAsks: Int) {
        let events = LockedValue<[ScenarioEvent]>([]), asks = LockedValue(0)
        let primary = Bridge(), bridge = Bridge(), fallback = Bridge()
        primary.inFront = true
        bridge.error = error
        fallback.inFront = inFront
        let core = FTDriveCore(driver: primary, platform: "ios", app: "com.example.app",
                               scenarioID: "T.S0010", scenarioTitle: "t",
                               delegate: nil, healingEnabled: false, tunables: RunTunables(), dryRun: false,
                               fingerprintCacheURL: URL(fileURLWithPath: NSTemporaryDirectory())
                                   .appendingPathComponent("ft-back-background-test.json"),
                               fallbackDriver: fallback, primaryCaptureOmitsSystemUI: true,
                               typeDriver: bridge, emit: { event in events.withLock { $0.append(event) } })
        core.appAliveProbe = { _ in asks.withLock { $0 += 1 }; return alive }
        FTRuntime.bootstrap(core: core, dslThread: Thread.current)
        defer { FTRuntime.tearDown() }
        launchApp()
        let before = asks.value
        fallback.foregroundAsks = 0
        command()
        return (events.withLock { $0.first { $0.kind == "step" && $0.status == "failed" } }, bridge, fallback, asks.value - before)
    }

    func testTimedOutBackOnABackgroundedAppSaysSo() throws {
        let result = run(error: Self.timedOut, inFront: false, alive: true) { back() }
        let failed = try XCTUnwrap(result.failed)
        XCTAssertEqual(failed.failureKind, StepFailureKind.appInBackground.rawValue)
        let detail = failed.detail ?? ""
        XCTAssertTrue(detail.contains("The app under test is in the background"), detail)
        XCTAssertTrue(detail.contains("the bridge itself is fine"), detail)
        XCTAssertFalse(detail.contains("bridge up"), detail)
        XCTAssertEqual(result.bridge.backs, 1, "撃ち直さない")
    }

    /// どちらかを確かめられなければブリッジの不達のまま(前面・照会が失敗・プロセスが居ない・生死が分からない)
    func testWithoutBothFactsItStaysDriverUnreachable() throws {
        for (inFront, alive) in [(true, true), (nil, true), (false, false), (false, nil)] as [(Bool?, Bool?)] {
            let failed = try XCTUnwrap(run(error: Self.timedOut, inFront: inFront, alive: alive) { back() }.failed)
            XCTAssertEqual(failed.failureKind, StepFailureKind.driverUnreachable.rawValue, "\(String(describing: (inFront, alive)))")
        }
    }

    /// 緑の back は何も聞かない
    func testPassingBackAsksNothing() {
        let result = run(error: nil, inFront: false, alive: true) { back() }
        XCTAssertNil(result.failed)
        XCTAssertEqual(result.bridge.backs, 1)
        XCTAssertEqual(result.fallback.foregroundAsks, 0)
        XCTAssertEqual(result.aliveAsks, 0)
    }

    /// home は背面からも撃つ手 = 「先にアプリを前面へ」と言わない
    func testTimedOutHomeIsNotAttributedToTheBackground() throws {
        let result = run(error: Self.timedOut, inFront: false, alive: true) { home() }
        XCTAssertEqual(try XCTUnwrap(result.failed).failureKind, StepFailureKind.driverUnreachable.rawValue)
        XCTAssertEqual(result.bridge.homes, 1)
    }

    /// アプリが落ちた後の back() は、断りの型から app-not-running
    func testBackRefusedBecauseTheAppIsGoneIsAppNotRunning() throws {
        let failed = try XCTUnwrap(run(error: DriverError.appNotRunning(detail: "the target app is not running"),
                                       inFront: false, alive: false) { back() }.failed)
        XCTAssertEqual(failed.failureKind, StepFailureKind.appNotRunning.rawValue)
    }
}
