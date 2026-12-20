// `withoutFastSwipe { }` の土台(`FTDriveCore.effectiveFastSwipe` / `runWithFastSwipe`)。解決順は明示 > ブロック > nil(containerInference と同じ)。
// 「プロファイルが false なら常に無効」は実行器の畳み(`RestingDrag.fastSwipeEffective`。FTCoreTests/FastSwipeFoldingTests)
import XCTest
@testable import FTDSL
import FTCore

final class FastSwipeScopeTests: XCTestCase {

    /// FTDriveCore を作るだけの最小ドライバ(このテストではデバイス操作を一切発火しない)
    private final class StubDriver: AppDriver {
        func status() async throws -> StatusResponse {
            StatusResponse(ready: true, device: "stub", osVersion: "-", sessionBundleID: nil)
        }
        func install(packagePath: String) async throws -> String? { nil }
        func uninstall(bundleID: String) async throws {}
        func isAppForeground(bundleID: String) async throws -> Bool { false }
        func launch(bundleID: String) async throws {}
        func snapshot() async throws -> SnapshotResponse {
            SnapshotResponse(sessionBundleID: nil,
                             screen: FTRect(x: 0, y: 0, width: 400, height: 800),
                             elements: [], truncatedCount: 0)
        }
        func tap(ref: Int) async throws {}
        func tap(x: Double, y: Double) async throws {}
        func type(ref: Int?, text: String) async throws {}
        func swipe(_ direction: FTSwipeDirection) async throws {}
        func press(ref: Int, duration: Double) async throws {}
        func screenshot() async throws -> Data { Data() }
        func terminate() async throws {}
    }

    private func makeCore() -> FTDriveCore {
        FTDriveCore(driver: StubDriver(), platform: "ios", app: "com.example.app",
                    scenarioID: "T.S0010", scenarioTitle: "t",
                    delegate: nil, healingEnabled: false, tunables: RunTunables(), dryRun: true,
                    fingerprintCacheURL: URL(fileURLWithPath: NSTemporaryDirectory())
                        .appendingPathComponent("ft-container-inference-test.json"),
                    emit: { _ in })
    }

    func testDefaultDefersToProfile() {
        XCTAssertNil(makeCore().effectiveFastSwipe(nil))
    }

    func testBlockContextAppliesInsideAndClearsAfter() {
        let core = makeCore()
        core.runWithFastSwipe(false) {
            XCTAssertEqual(core.effectiveFastSwipe(nil), false)
            XCTAssertEqual(core.effectiveFastSwipe(true), true, "明示引数はブロックより優先")
        }
        XCTAssertNil(core.effectiveFastSwipe(nil))
    }

    func testWithoutFastSwipeDSLPushesAndPops() {
        let core = makeCore()
        FTRuntime.bootstrap(core: core, dslThread: Thread.current)
        defer { FTRuntime.tearDown() }
        var insideValue: Bool?
        scenario {
            scene(1, "s") {
                action {
                    withoutFastSwipe {
                        insideValue = core.effectiveFastSwipe(nil)
                    }
                }
            }
        }
        XCTAssertEqual(insideValue, false)
        XCTAssertNil(core.effectiveFastSwipe(nil))
    }
}
