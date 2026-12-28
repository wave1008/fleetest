// 画面が読めずに赤になった ifCanSelect も、起こしたアプリが前面だと確かめられた回だけその事実を言う(検証・操作と同じ文)

import XCTest
import FTCore
@testable import FTDSL

final class UnreadableAppInFrontBranchTests: XCTestCase {
    private static let app = "com.example.app"
    private static let bridgeText = "It clears on its own once an app is in the foreground again."

    private final class FakeDriver: AppDriver, @unchecked Sendable {
        // テストのスレッドと DSL の FTSync の間で順に触るだけ(同時には触らない)
        var unreadable = false
        let front: String
        init(front: String) { self.front = front }
        func status() async throws -> StatusResponse {
            StatusResponse(ready: true, device: "stub", osVersion: "-", sessionBundleID: nil)
        }
        func install(packagePath: String) async throws -> String? { nil }
        func uninstall(bundleID: String) async throws {}
        func isAppForeground(bundleID: String) async throws -> Bool { true }
        func foregroundAppID() async -> Probe<String> { .value(front) }
        func systemUIHoldsInputFocus() async -> Probe<Bool> { .value(false) }
        func launch(bundleID: String) async throws {}
        func snapshot() async throws -> SnapshotResponse {
            if unreadable {
                throw DriverError.badResponse(status: 422, body: AndroidBridgeErrorPrefix.noActiveWindowRoot + " " + UnreadableAppInFrontBranchTests.bridgeText)
            }
            let label = ElementInfo(ref: 1, type: "button", identifier: nil, label: "Here", value: nil, placeholder: nil, enabled: true,
                                    frame: FTRect(x: 10, y: 10, width: 100, height: 40), depth: 0)
            return SnapshotResponse(sessionBundleID: UnreadableAppInFrontBranchTests.app, screen: FTRect(x: 0, y: 0, width: 400, height: 800),
                                    elements: [label], truncatedCount: 0)
        }
        func tap(ref: Int) async throws {}
        func tap(x: Double, y: Double) async throws {}
        func press(ref: Int, duration: Double) async throws {}
        func type(ref: Int?, text: String) async throws {}
        func swipe(_ direction: FTSwipeDirection) async throws {}
        func screenshot() async throws -> Data { Data([0x01]) }
        func terminate() async throws {}
    }

    private func branchStep(front: String) -> ScenarioEvent? {
        let driver = FakeDriver(front: front)
        let events = LockedValue<[ScenarioEvent]>([])
        let core = FTDriveCore(driver: driver, platform: "android", app: Self.app, scenarioID: "T.S0010", scenarioTitle: "t",
                               delegate: nil, healingEnabled: false, tunables: RunTunables(),
                               fmTextVisibilityCheckEnabled: false, occlusionOCREnabled: false, dryRun: false,
                               fingerprintCacheURL: URL(fileURLWithPath: NSTemporaryDirectory())
                                   .appendingPathComponent("ft-unreadable-in-front-test.json"),
                               emit: { event in events.withLock { $0.append(event) } })
        core.appProcessEvidence = { _ in [] }
        core.appProcessRunning = { _ in true }
        FTRuntime.bootstrap(core: core, dslThread: Thread.current)
        defer { FTRuntime.tearDown() }
        launchApp()
        driver.unreadable = true
        ifCanSelect("Here", waitSeconds: 0) { XCTFail("読めないのに成立した") }
        return events.withLock { $0.last { $0.kind == "step" && $0.command == "ifCanSelect" } }
    }

    func testUnreadConditionNamesTheAppConfirmedInFront() {
        let step = branchStep(front: Self.app)
        XCTAssertEqual(step?.status, "failed")
        XCTAssertEqual(step?.failureKind, StepFailureKind.driverError.rawValue)
        let detail = step?.detail ?? ""
        XCTAssertTrue(detail.contains("\(Self.app) is in front, but"), detail)
        XCTAssertFalse(detail.contains(Self.bridgeText), detail)
    }

    func testUnreadConditionKeepsTheBridgeTextWhenAnotherAppIsInFront() {
        let detail = branchStep(front: "com.example.launcher")?.detail ?? ""
        XCTAssertTrue(detail.contains(Self.bridgeText), detail)
        XCTAssertFalse(detail.contains("is in front, but"), detail)
    }
}
