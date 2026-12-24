// 失敗の証跡は、シナリオが最後に起こしたアプリの生死を訊き、どのアプリのことかを言う。偽ドライバで production の DSL の経路を通す。

import XCTest
import FTCore
import FTTestSupport
@testable import FTDSL

final class AppProcessEvidenceTargetTests: XCTestCase {

    private static let app = "com.example.app"
    private static let other = "com.example.other"

    private final class FakeDriver: AppDriver, @unchecked Sendable {
        func status() async throws -> StatusResponse {
            StatusResponse(ready: true, device: "stub", osVersion: "-", sessionBundleID: nil)
        }
        func install(packagePath: String) async throws -> String? { nil }
        func uninstall(bundleID: String) async throws {}
        func clearAppData(bundleID: String) async throws {}
        func isAppForeground(bundleID: String) async throws -> Bool { true }
        func launch(bundleID: String) async throws {}
        func openURL(_ url: String, bundleID: String?) async throws {}
        func snapshot() async throws -> SnapshotResponse {
            SnapshotResponse(sessionBundleID: nil, screen: FTRect(x: 0, y: 0, width: 400, height: 800),
                             elements: [ElementInfo(ref: 1, type: "button", identifier: "a", label: nil, value: nil,
                                                    placeholder: nil, enabled: true,
                                                    frame: FTRect(x: 10, y: 10, width: 100, height: 40), depth: 0)],
                             truncatedCount: 0)
        }
        func tap(ref: Int) async throws {}
        func tap(x: Double, y: Double) async throws {}
        func press(ref: Int, duration: Double) async throws {}
        func type(ref: Int?, text: String) async throws {}
        func swipe(_ direction: FTSwipeDirection) async throws {}
        func screenshot() async throws -> Data { Data([0x01]) }
        func terminate() async throws {}
        let terminated = LockedValue<[String]>([])
        func terminate(bundleID: String) async throws { terminated.withLock { $0.append(bundleID) } }
        func back() async throws {}
    }

    /// `gone` に入れたアプリだけ「居ない」と答える。戻り値 = 訊いた問い合わせと出たログ
    private func run(gone: Set<String>, platform: String = "android", driver: FakeDriver = FakeDriver(), _ body: () -> Void) -> (asked: [AppProcessEvidenceRequest], logs: String) {
        let events = LockedValue<[ScenarioEvent]>([])
        let asked = LockedValue<[AppProcessEvidenceRequest]>([])
        let core = FTDriveCore(driver: driver, platform: platform, app: Self.app,
                               scenarioID: "T.S0010", scenarioTitle: "t",
                               delegate: nil, healingEnabled: false, tunables: RunTunables(),
                               fmTextVisibilityCheckEnabled: false, occlusionOCREnabled: false, dryRun: false,
                               fingerprintCacheURL: URL(fileURLWithPath: NSTemporaryDirectory())
                                   .appendingPathComponent("ft-process-target-test.json"),
                               emit: { event in events.withLock { $0.append(event) } })
        core.appProcessEvidence = { request in
            asked.withLock { $0.append(request) }
            return gone.contains(request.bundleID) ? ["process not running"] : []
        }
        FTRuntime.bootstrap(core: core, dslThread: Thread.current)
        defer { FTRuntime.tearDown() }
        body()
        let logs = events.withLock { $0 }.filter { $0.kind == "log" }.compactMap(\.message).joined(separator: "\n")
        return (asked.withLock { $0 }, logs)
    }

    func testAnotherAppIsAskedInsteadOfTheNeverLaunchedAppUnderTest() {
        let result = run(gone: [Self.app]) {
            launchApp(Self.other); exist("#gone", waitSeconds: 0)
        }
        XCTAssertEqual(result.asked, [AppProcessEvidenceRequest(bundleID: Self.other, mayRecordProcessGone: false)])
        XCTAssertFalse(result.logs.contains("may have crashed"), result.logs)
    }

    func testTheGoneAppIsNamed() {
        let result = run(gone: [Self.other]) {
            launchApp(Self.other); exist("#gone", waitSeconds: 0)
        }
        XCTAssertTrue(result.logs.contains("may have crashed: process not running (\(Self.other))"), result.logs)
    }

    func testTheLaunchedAppUnderTestIsStillAskedAfterSwitching() {
        let result = run(gone: [Self.app]) {
            launchApp(); launchApp(Self.other); exist("#gone", waitSeconds: 0)
        }
        XCTAssertEqual(result.asked, [AppProcessEvidenceRequest(bundleID: Self.app, mayRecordProcessGone: true),
                                      AppProcessEvidenceRequest(bundleID: Self.other, mayRecordProcessGone: false)])
        XCTAssertTrue(result.logs.contains("process not running (\(Self.app))"), result.logs)
    }

    func testOnlyTheAppUnderTestIsAskedWhenItWasLaunchedLast() {
        let result = run(gone: [Self.app]) {
            launchApp(Self.other); launchApp(); exist("#gone", waitSeconds: 0)
        }
        XCTAssertEqual(result.asked, [AppProcessEvidenceRequest(bundleID: Self.app, mayRecordProcessGone: true)])
        XCTAssertTrue(result.logs.contains("process not running (\(Self.app))"), result.logs)
    }

    func testAnotherAppStoppedByTheScenarioIsNotSuspected() {
        let stops: [() -> Void] = [{ clearAppData(Self.other) }, { removeApp(Self.other) }]
        for stop in stops {
            let result = run(gone: [Self.other]) {
                launchApp(Self.other); stop(); exist("#gone", waitSeconds: 0)
            }
            XCTAssertEqual(result.asked, [])
            XCTAssertFalse(result.logs.contains("may have crashed"), result.logs)
        }
        // terminateApp() が止めるのは最後に起こしたアプリ。止めた印を消す手(openURL)の後でも疑わない
        let terminated = run(gone: [Self.other]) {
            launchApp(Self.other); terminateApp(); openURL("https://example.com/"); exist("#gone", waitSeconds: 0)
        }
        XCTAssertFalse(terminated.asked.map(\.bundleID).contains(Self.other), "\(terminated.asked)")
        let relaunched = run(gone: [Self.other]) {
            launchApp(Self.other); clearAppData(Self.other); launchApp(Self.other); exist("#gone", waitSeconds: 0)
        }
        XCTAssertEqual(relaunched.asked.map(\.bundleID), [Self.other])
    }

    /// 別のアプリを起こした後の terminateApp() が止めるのは別のアプリ。対象アプリを「このシナリオが止めた」と数えない
    func testTerminateAfterLaunchingAnotherAppDoesNotMarkTheAppUnderTestStopped() {
        let result = run(gone: [Self.app]) {
            launchApp(); launchApp(Self.other); terminateApp(); exist("#gone", waitSeconds: 0)
        }
        XCTAssertEqual(result.asked.map(\.bundleID), [Self.app])
        XCTAssertTrue(result.logs.contains("process not running (\(Self.app))"), result.logs)
        let own = run(gone: [Self.app]) { launchApp(); terminateApp(); exist("#gone", waitSeconds: 0) }
        XCTAssertEqual(own.asked, [], "対象アプリを止めたのなら疑わない")
    }

    /// terminateApp() は止める相手を名指しする(Android のドライバは控えが無いと何も止めずに成功する)
    func testTerminateNamesTheAppItStops() {
        let cases: [([String], () -> Void)] = [
            ([Self.app], { terminateApp() }),
            ([Self.app], { launchApp(); terminateApp() }),
            ([Self.other], { launchApp(Self.other); terminateApp() }),
            ([Self.app], { launchApp(Self.other); openURL("example://x"); terminateApp() }),
        ]
        for (index, (expected, body)) in cases.enumerated() {
            let driver = FakeDriver()
            _ = run(gone: [], driver: driver, body)
            XCTAssertEqual(driver.terminated.withLock { $0 }, expected, "\(index)")
        }
    }

    /// iOS: 別のアプリを止めた後に openURL で対象アプリへ入ったら、次の terminateApp() の相手は対象アプリ
    func testTerminateAfterStoppingAnotherAppAndOpeningAURLOnIOS() {
        let returned = FakeDriver()
        _ = run(gone: [], platform: "ios", driver: returned) {
            launchApp(); launchApp(Self.other); terminateApp(); openURL("example://x"); terminateApp()
        }
        XCTAssertEqual(returned.terminated.withLock { $0 }, [Self.other, Self.app])
        // 止めていなければ iOS のセッションは別のアプリのまま
        let kept = FakeDriver()
        _ = run(gone: [], platform: "ios", driver: kept) { launchApp(Self.other); openURL("example://x"); terminateApp() }
        XCTAssertEqual(kept.terminated.withLock { $0 }, [Self.other])
    }

    /// afterEach の中の起動は、scene の中に書いても描画崩壊の区切りにしない(片付けの起動を飛ばさない)
    func testLaunchInsideASceneInAfterEachIsNotARenderCheckpoint() {
        func failures(_ wrap: @escaping (() -> Void) -> Void) -> [String] {
            let core = FTDriveCore(driver: FakeDriver(), platform: "android", app: Self.app,
                                   scenarioID: "T.S0020", scenarioTitle: "t",
                                   delegate: nil, healingEnabled: false, tunables: RunTunables(),
                                   fmTextVisibilityCheckEnabled: false, occlusionOCREnabled: false, dryRun: false,
                                   fingerprintCacheURL: URL(fileURLWithPath: NSTemporaryDirectory())
                                       .appendingPathComponent("ft-render-after-each-test.json"),
                                   emit: { _ in })
            core.executor.renderCollapseCheckEnabled = true
            core.executor.renderCollapseInjected = true
            FTRuntime.bootstrap(core: core, dslThread: Thread.current)
            defer { FTRuntime.tearDown() }
            wrap { scene(1, "s") { action { exist("#a", waitSeconds: 0); launchApp() } } }
            return core.finalRecord.scenes.flatMap(\.steps).compactMap {
                if case .failed(let reason) = $0.status { return reason } else { return nil }
            }
        }
        XCTAssertEqual(failures { ftRunAfterEach($0) }, [])
        XCTAssertEqual(failures { $0() }.count, 1, "陽性対照: 本文の起動は区切り")
    }

    /// 別のアプリの後に openURL で対象アプリへ入ったら、terminateApp() が止めるのは対象アプリ(Android のドライバの相手が替わる)
    func testTerminateAfterReturningByURLStopsTheAppUnderTest() {
        let result = run(gone: [Self.other]) {
            launchApp(); launchApp(Self.other); openURL("example://x"); terminateApp(); exist("#gone", waitSeconds: 0)
        }
        // 1回だけ = openURL の後の確かめ。対象アプリを止めた後の失敗では訊かない(別のアプリの停止と数えると対象アプリをもう1回訊く)
        XCTAssertEqual(result.asked.map(\.bundleID), [Self.app])
    }

    func testSpringBoardIsNotAsked() {
        XCTAssertEqual(FTDriveCore.processEvidenceBundleIDs(
            lastLaunched: ForegroundState.springboard, appUnderTest: Self.app, life: .notLaunched,
            otherAppsStopped: []), [])
    }
}
