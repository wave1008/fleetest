// 断られた起動に「落ちたかも」を付けない・verify の締めの失敗の行・clearAppData の WebView Cookie の注記を、偽ドライバで DSL の経路に通して固定する

import XCTest
import FTCore
import FTTestSupport
@testable import FTDSL

final class RefusedLaunchCookieNoteVerifyRowTests: XCTestCase {

    private static let app = "com.example.app"
    private static let other = "com.example.other"

    private final class FakeDriver: AppDriver, @unchecked Sendable {
        /// `other` の launch が投げる物(nil = 通る)
        var launchFailure: Error?
        /// clearAppData の後の注記(BridgeClient が残りうると言うとき)
        var noteAfterClear: String?
        var lastActionNote: String?
        func status() async throws -> StatusResponse {
            StatusResponse(ready: true, device: "stub", osVersion: "-", sessionBundleID: nil)
        }
        func install(packagePath: String) async throws -> String? { nil }
        func uninstall(bundleID: String) async throws {}
        func clearAppData(bundleID: String) async throws { lastActionNote = noteAfterClear }
        func isAppForeground(bundleID: String) async throws -> Bool { true }
        func launch(bundleID: String) async throws {
            if bundleID == "com.example.other", let launchFailure { throw launchFailure }
        }
        func openURL(_ url: String, bundleID: String?) async throws {}
        func snapshot() async throws -> SnapshotResponse {
            SnapshotResponse(sessionBundleID: nil, screen: FTRect(x: 0, y: 0, width: 400, height: 800),
                             elements: [], truncatedCount: 0)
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

    private func run(_ driver: FakeDriver, _ body: @escaping () -> Void)
        -> (steps: [DSLStepRecord], asked: [String], events: [ScenarioEvent]) {
        let events = LockedValue<[ScenarioEvent]>([])
        let asked = LockedValue<[String]>([])
        let core = FTDriveCore(driver: driver, platform: "ios", app: Self.app,
                               scenarioID: "T.S0010", scenarioTitle: "t",
                               delegate: nil, healingEnabled: false, tunables: RunTunables(),
                               fmTextVisibilityCheckEnabled: false, occlusionOCREnabled: false, dryRun: false,
                               fingerprintCacheURL: URL(fileURLWithPath: NSTemporaryDirectory())
                                   .appendingPathComponent("ft-refused-launch-\(UUID().uuidString).json"),
                               emit: { event in events.withLock { $0.append(event) } })
        core.appProcessEvidence = { request in
            asked.withLock { $0.append(request.bundleID) }
            return ["process not running"]
        }
        FTRuntime.bootstrap(core: core, dslThread: Thread.current)
        defer { FTRuntime.tearDown() }
        scenario { scene(1, "s") { action { body() } } }
        return (core.finalRecord.scenes.flatMap(\.steps), asked.withLock { $0 }, events.withLock { $0 })
    }

    func testARefusedLaunchIsNotAskedWhetherItCrashed() {
        let driver = FakeDriver()
        driver.launchFailure = DriverError.argumentRejected(detail: "not supported")
        let result = run(driver) { launchApp(); launchApp(Self.other) }
        XCTAssertEqual(result.asked, [Self.app])
    }

    /// 反例: 起動を試みて失敗した回(起動で落ちた形)は訊く
    func testAFailedLaunchIsStillAsked() {
        let driver = FakeDriver()
        driver.launchFailure = DriverError.badResponse(status: 500, body: "boom")
        let result = run(driver) { launchApp(); launchApp(Self.other) }
        XCTAssertTrue(result.asked.contains(Self.other), "\(result.asked)")
    }

    func testTheVerifyClosingRowOfAProcedureDoesNotRepeatTheProcedureName() {
        let result = run(FakeDriver()) {
            procedure("手順") {
                verify("合計") { "a".thisIs("b") }
            }
        }
        let inner = result.events.last { $0.kind == "step" && $0.command == "thisIs" }
        let closing = result.events.last { $0.kind == "step" && $0.command == "verify" }
        XCTAssertEqual(inner?.comment, "手順")
        XCTAssertEqual(closing?.status, "failed")
        XCTAssertNil(closing?.comment)
        XCTAssertEqual(closing?.description, "[手順] verify \"合計\"")
    }

    private func clearNotes(_ noteAfterClear: String?) -> [String] {
        let driver = FakeDriver()
        driver.noteAfterClear = noteAfterClear
        let result = run(driver) { clearAppData() }
        return result.events.first { $0.kind == "step" && $0.command == "clearAppData" }?.notes ?? []
    }

    func testClearAppDataNotesThatWebViewCookiesMayRemain() {
        XCTAssertEqual(clearNotes(StepNote.webViewCookiesKept.text), [StepNote.webViewCookiesKept.rawValue])
        XCTAssertEqual(clearNotes(nil), [])
    }
}
