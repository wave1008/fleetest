// 慣性を出さないドラッグ(`slowDrag` と、近い対象への `hintDrag` = HintJumpOvershootTests)だけが止めて終える形を頼む(`RestingDrag.requested`)。破ると: Android の寄せ・逆走査が一定の遅さの
// 3 秒へ戻る(頼み忘れ)か、端への跳躍など他のドラッグまで減速の形になって距離・速さが変わる(頼みすぎ)
import XCTest
@testable import FTCore

private final class RestingRecordingDriver: AppDriver {
    private(set) var requested: [Bool] = []
    func drag(fromX: Double, fromY: Double, toX: Double, toY: Double, pressSeconds: Double, durationSeconds: Double) async throws {
        requested.append(RestingDrag.requested)
    }
    func snapshot() async throws -> SnapshotResponse {
        SnapshotResponse(sessionBundleID: nil, screen: FTRect(x: 0, y: 0, width: 402, height: 874), elements: [],
                         truncatedCount: 0, keyboardShown: false, keyboardFrame: nil)
    }
    func snapshot(bypassingCache: Bool) async throws -> SnapshotResponse { try await snapshot() }
    func status() async throws -> StatusResponse { StatusResponse(ready: true, device: "fake", osVersion: "-", sessionBundleID: nil) }
    func install(packagePath: String) async throws -> String? { nil }
    func uninstall(bundleID: String) async throws {}
    func launch(bundleID: String) async throws {}
    func isAppForeground(bundleID: String) async throws -> Bool { true }
    func tap(ref: Int) async throws {}
    func tap(x: Double, y: Double) async throws {}
    func type(ref: Int?, text: String) async throws {}
    func press(ref: Int, duration: Double) async throws {}
    func screenshot() async throws -> Data { Data() }
    func terminate() async throws {}
    func swipe(_ direction: FTSwipeDirection) async throws {}
}

final class SlowDragRequestsRestingDragTests: XCTestCase {
    private let screen = FTRect(x: 0, y: 0, width: 402, height: 874)
    private let list = FTRect(x: 0, y: 100, width: 402, height: 700)

    func testSlowDragRequestsTheRestingShape() async {
        let driver = RestingRecordingDriver()
        let sut = StepExecutor(driver: driver, typeDriver: nil, isAndroid: false, tunables: RunTunables())
        var phase = StepExecutor.PhaseAccumulator()
        let sent = await sut.slowDrag(jump: 200, container: list, screen: screen, phase: &phase)
        XCTAssertTrue(sent)
        XCTAssertEqual(driver.requested, [true])
        XCTAssertFalse(RestingDrag.requested)   // 頼みはそのドラッグの間だけ
    }

    func testAJumpToTheEdgeDoesNotRequestIt() async {
        let driver = RestingRecordingDriver()
        let sut = StepExecutor(driver: driver, typeDriver: nil, isAndroid: false, tunables: RunTunables())
        var phase = StepExecutor.PhaseAccumulator()
        let sent = await sut.hintDrag(jump: 200, container: list, viewport: list, screen: screen, stopsAtTarget: false, phase: &phase)
        XCTAssertEqual(sent, StepExecutor.HintDragSent(coasts: true, drags: 1))
        XCTAssertEqual(driver.requested, [false])
    }
}
