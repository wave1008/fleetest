// Android で対象アプリが前面を離れた後の条件判定・back() の注記(合否は変えない)。偽ドライバで production の DSL を通す。

import XCTest
import FTCore
import FTTestSupport
@testable import FTDSL

final class OtherAppInFrontDSLTests: XCTestCase {

    private static let app = "com.example.app"
    private static let settings = "com.android.settings"

    private final class FakeDriver: AppDriver, @unchecked Sendable {
        // テストのスレッドと DSL の FTSync の間で順に触るだけ(同時には触らない)
        var owner = "com.example.app"
        var ownerAfterBack: String?
        func status() async throws -> StatusResponse {
            StatusResponse(ready: true, device: "stub", osVersion: "-", sessionBundleID: nil)
        }
        func install(packagePath: String) async throws -> String? { nil }
        func uninstall(bundleID: String) async throws {}
        func isAppForeground(bundleID: String) async throws -> Bool { true }
        func launch(bundleID: String) async throws {}
        func openURL(_ url: String, bundleID: String?) async throws {}
        func snapshot() async throws -> SnapshotResponse {
            let label = ElementInfo(ref: 1, type: "button", identifier: nil, label: "Here", value: nil, placeholder: nil, enabled: true,
                                    frame: FTRect(x: 10, y: 10, width: 100, height: 40), depth: 0)
            return SnapshotResponse(sessionBundleID: owner, screen: FTRect(x: 0, y: 0, width: 400, height: 800),
                                    elements: [label], truncatedCount: 0)
        }
        func tap(ref: Int) async throws {}
        func tap(x: Double, y: Double) async throws {}
        func press(ref: Int, duration: Double) async throws {}
        func type(ref: Int?, text: String) async throws {}
        func swipe(_ direction: FTSwipeDirection) async throws {}
        func screenshot() async throws -> Data { Data([0x01]) }
        func terminate() async throws {}
        func back() async throws { if let ownerAfterBack { owner = ownerAfterBack } }
    }

    /// launchApp() の後に前面を `owner` へ替えて `body` を回し、`command` のステップの記録を返す
    private func steps(_ command: String, owner: String, ownerAfterBack: String? = nil, body: () -> Void) -> [ScenarioEvent] {
        let driver = FakeDriver()
        let events = LockedValue<[ScenarioEvent]>([])
        let core = FTDriveCore(driver: driver, platform: "android", app: Self.app, scenarioID: "T.S0010", scenarioTitle: "t",
                               delegate: nil, healingEnabled: false, tunables: RunTunables(),
                               fmTextVisibilityCheckEnabled: false, occlusionOCREnabled: false, dryRun: false,
                               fingerprintCacheURL: URL(fileURLWithPath: NSTemporaryDirectory())
                                   .appendingPathComponent("ft-other-app-in-front-test.json"),
                               emit: { event in events.withLock { $0.append(event) } })
        core.appProcessEvidence = { _ in [] }
        core.appProcessRunning = { _ in true }
        FTRuntime.bootstrap(core: core, dslThread: Thread.current)
        defer { FTRuntime.tearDown() }
        launchApp()
        driver.owner = owner
        driver.ownerAfterBack = ownerAfterBack
        body()
        XCTAssertFalse(core.scenarioAborted, "合否は変えない")
        return events.withLock { $0.filter { $0.kind == "step" && $0.command == command } }
    }

    private func noted(_ event: ScenarioEvent?, _ note: StepNote) -> Bool { event?.notes?.contains(note.rawValue) == true }

    func testUnmetConditionsOnAnotherAppCarryTheAbsenceNote() {
        let branch = steps("ifCanSelect", owner: Self.settings) { ifCanSelect("#missing", waitSeconds: 0) { XCTFail("成立した") } }
        XCTAssertTrue(noted(branch.last, .absenceCheckedOnAnotherApp), "\(branch)")
        let loop = steps("repeatWhileCanSelect", owner: Self.settings) { repeatWhileCanSelect("#missing", waitSeconds: 0) {} }
        XCTAssertTrue(noted(loop.last, .absenceCheckedOnAnotherApp), "\(loop)")
    }

    func testConditionsOnTheAppItselfAndMetConditionsAreNotNoted() {
        let own = steps("ifCanSelect", owner: Self.app) { ifCanSelect("#missing", waitSeconds: 0) {} }
        XCTAssertEqual(own.count, 1)
        XCTAssertFalse(noted(own.last, .absenceCheckedOnAnotherApp), "\(own)")
        let loop = steps("repeatWhileCanSelect", owner: Self.app) { repeatWhileCanSelect("#missing", waitSeconds: 0) {} }
        XCTAssertEqual(loop.count, 1)
        XCTAssertFalse(noted(loop.last, .absenceCheckedOnAnotherApp), "\(loop)")
        let met = steps("ifCanSelect", owner: Self.settings) { ifCanSelect("Here", waitSeconds: 0) {} }
        XCTAssertEqual(met.count, 1)
        XCTAssertFalse(noted(met.last, .absenceCheckedOnAnotherApp), "\(met)")
    }

    func testBackThatStaysOutsideTheAppIsNotedAndBackThatReturnsIsNot() {
        let away = steps("back", owner: Self.settings) { back() }
        XCTAssertTrue(noted(away.last, .actedOnOtherApp), "\(away)")
        let returned = steps("back", owner: Self.settings, ownerAfterBack: Self.app) { back() }
        XCTAssertEqual(returned.count, 1)
        XCTAssertFalse(noted(returned.last, .actedOnOtherApp), "\(returned)")
        let own = steps("back", owner: Self.app) { back() }
        XCTAssertEqual(own.count, 1)
        XCTAssertFalse(noted(own.last, .actedOnOtherApp), "\(own)")
        let dialog = steps("back", owner: "com.google.android.permissioncontroller") { back() }
        XCTAssertFalse(noted(dialog.last, .actedOnOtherApp), "\(dialog)")
    }

    func testAnUnmetConditionOnAnotherAppIsNotCountedAsAStaleSelector() {
        var outcome = FTDriveCore.CanSelectOutcome(found: false, dismissed: nil)
        XCTAssertTrue(outcome.countsForStaleSelectorTally)
        outcome.onOtherApp = .absenceCheckedOnAnotherApp
        XCTAssertFalse(outcome.countsForStaleSelectorTally)
    }
}
