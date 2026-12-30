// screenshot() は、空・途中で切れた絵(`UnreadableScreenshot`)のときだけ1回撮り直す。撮り直しても読めなければ赤。
import XCTest
@testable import FTDSL
import FTCore

final class ScreenshotRetakeTests: XCTestCase {
    private final class ShotDriver: AppDriver {
        /// 撮影ごとの答え(尽きたら最後を繰り返す)
        let shots: [Result<Data, Error>]
        private(set) var count = 0
        init(_ shots: [Result<Data, Error>]) { self.shots = shots }

        func status() async throws -> StatusResponse {
            StatusResponse(ready: true, device: "stub", osVersion: "-", sessionBundleID: nil)
        }
        func install(packagePath: String) async throws -> String? { nil }
        func uninstall(bundleID: String) async throws {}
        func isAppForeground(bundleID: String) async throws -> Bool { true }
        func launch(bundleID: String) async throws {}
        func snapshot() async throws -> SnapshotResponse {
            SnapshotResponse(sessionBundleID: nil, screen: FTRect(x: 0, y: 0, width: 400, height: 800),
                             elements: [], truncatedCount: 0)
        }
        func tap(ref: Int) async throws {}
        func tap(x: Double, y: Double) async throws {}
        func type(ref: Int?, text: String) async throws {}
        func swipe(_ direction: FTSwipeDirection) async throws {}
        func press(ref: Int, duration: Double) async throws {}
        func screenshot() async throws -> Data {
            defer { count += 1 }
            return try shots[min(count, shots.count - 1)].get()
        }
        func terminate() async throws {}
    }

    /// 記録された screenshot のステップと、そのステップが終わった時点の撮影回数(失敗の後は証跡のためにまた撮る)
    private func takeScreenshot(_ driver: ShotDriver) throws -> (step: DSLStepRecord, countAtStep: Int) {
        let countAtStep = LockedValue<Int?>(nil)
        let core = FTDriveCore(driver: driver, platform: "ios", app: "com.example.app",
                               scenarioID: "T.S0010", scenarioTitle: "t",
                               delegate: nil, healingEnabled: false, tunables: RunTunables(), dryRun: false,
                               fingerprintCacheURL: URL(fileURLWithPath: NSTemporaryDirectory())
                                   .appendingPathComponent("ft-shot-retake-\(UUID().uuidString).json"),
                               emit: { event in
                                   guard event.kind == "step" else { return }
                                   countAtStep.withLock { $0 = $0 ?? driver.count }
                               })
        FTRuntime.bootstrap(core: core, dslThread: Thread.current)
        defer { FTRuntime.tearDown() }
        scenario { scene(1, "s") { action { screenshot() } } }
        return (try XCTUnwrap(core.finalRecord.scenes.flatMap(\.steps).first), try XCTUnwrap(countAtStep.value))
    }

    func testAnUnreadableImageIsTakenOnceMore() throws {
        let png = Data([0xAA, 0xBB])
        let (step, count) = try takeScreenshot(ShotDriver([.failure(UnreadableScreenshot(byteCount: 0)), .success(png)]))
        guard case .passed = step.status else { return XCTFail("\(step.status)") }
        XCTAssertEqual(step.screenshotData, png)
        XCTAssertEqual(count, 2)
    }

    func testTheStepFailsWhenTheRetakeIsUnreadableToo() throws {
        let unreadable = UnreadableScreenshot(byteCount: 0)
        let (step, count) = try takeScreenshot(ShotDriver([.failure(unreadable)]))
        guard case .failed(let reason) = step.status else { return XCTFail("空の絵のまま通った: \(step.status)") }
        XCTAssertTrue(reason.contains(try XCTUnwrap(unreadable.errorDescription)), reason)
        XCTAssertNil(step.screenshotData)
        XCTAssertEqual(count, 2, "撮り直しは1回だけ")
    }

    /// ほかの失敗(ブリッジが答えない等)は撮り直さない
    func testOtherFailuresAreNotRetaken() throws {
        let (step, count) = try takeScreenshot(ShotDriver([.failure(DriverError.badResponse(status: 500, body: "boom"))]))
        guard case .failed = step.status else { return XCTFail("\(step.status)") }
        XCTAssertEqual(count, 1)
    }

    func testRetakeDelayIsPinned() {
        XCTAssertEqual(FTDriveCore.unreadableScreenshotRetryDelay, .milliseconds(500))
    }
}
