// スワイプの高速化の実効値(`RestingDrag.fastSwipeEffective` = プロファイル && (ステップ ?? true))と、slowDrag へ渡る形。
// 破ると: プロファイルの false が1コマンドの true で破られる(常に無効の約束)か、ステップの false が効かない
import XCTest
@testable import FTCore

private final class ShapeRecordingDriver: AppDriver {
    private(set) var shapes: [RestingDrag.Shape] = []
    func drag(fromX: Double, fromY: Double, toX: Double, toY: Double, pressSeconds: Double, durationSeconds: Double) async throws {
        shapes.append(RestingDrag.shape)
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

final class FastSwipeFoldingTests: XCTestCase {
    private let screen = FTRect(x: 0, y: 0, width: 402, height: 874)
    private let list = FTRect(x: 0, y: 100, width: 402, height: 700)

    func testProfileFalseIsAlwaysOffEvenIfTheStepSaysTrue() {
        XCTAssertFalse(RestingDrag.fastSwipeEffective(profile: false, step: true))
        XCTAssertFalse(RestingDrag.fastSwipeEffective(profile: false, step: nil))
        XCTAssertFalse(RestingDrag.fastSwipeEffective(profile: false, step: false))
    }

    func testProfileTrueFollowsTheStepAndDefaultsToOn() {
        XCTAssertTrue(RestingDrag.fastSwipeEffective(profile: true, step: nil))
        XCTAssertTrue(RestingDrag.fastSwipeEffective(profile: true, step: true))
        XCTAssertFalse(RestingDrag.fastSwipeEffective(profile: true, step: false))
    }

    /// 既定はリテラルで固定する(実行器の既定 = 有効)
    func testExecutorDefaultIsOn() {
        let sut = StepExecutor(driver: ShapeRecordingDriver(), typeDriver: nil, isAndroid: false, tunables: RunTunables())
        XCTAssertTrue(sut.fastSwipe)
        XCTAssertTrue(sut.fastSwipeThisStep)
    }

    func testSlowDragSendsTheFastShapeWhenOn() async {
        let driver = ShapeRecordingDriver()
        let sut = StepExecutor(driver: driver, typeDriver: nil, isAndroid: false, tunables: RunTunables(),
                               uiFramework: .compose, fastSwipe: true)
        var phase = StepExecutor.PhaseAccumulator()
        let sent = await sut.slowDrag(jump: 200, container: list, screen: screen, phase: &phase)
        XCTAssertTrue(sent)
        XCTAssertEqual(driver.shapes, [RestingDrag.Shape.fast(for: .compose, android: false)])
        XCTAssertNotEqual(driver.shapes, [RestingDrag.Shape.standard])
        XCTAssertEqual(RestingDrag.shape, .standard, "形はそのドラッグの間だけ")
    }

    func testSlowDragSendsTheStandardShapeWhenOff() async {
        let driver = ShapeRecordingDriver()
        let sut = StepExecutor(driver: driver, typeDriver: nil, isAndroid: false, tunables: RunTunables(),
                               uiFramework: .compose, fastSwipe: false)
        var phase = StepExecutor.PhaseAccumulator()
        let sent = await sut.slowDrag(jump: 200, container: list, screen: screen, phase: &phase)
        XCTAssertTrue(sent)
        XCTAssertEqual(driver.shapes, [.standard])
    }

    /// ステップの `fastSwipe: false` が入口の畳みで効く(`execute` を通す)
    func testStepFalseTurnsItOffThroughExecute() async {
        let driver = ShapeRecordingDriver()
        let sut = StepExecutor(driver: driver, typeDriver: nil, isAndroid: false, tunables: RunTunables(),
                               uiFramework: .compose, fastSwipe: true)
        _ = await sut.execute(FlowStep(action: "swipe", direction: "up", fastSwipe: false))
        XCTAssertFalse(sut.fastSwipeThisStep)
        _ = await sut.execute(FlowStep(action: "swipe", direction: "up"))
        XCTAssertTrue(sut.fastSwipeThisStep)
    }

    func testProfileFalseSurvivesAStepThatSaysTrueThroughExecute() async {
        let sut = StepExecutor(driver: ShapeRecordingDriver(), typeDriver: nil, isAndroid: false, tunables: RunTunables(),
                               fastSwipe: false)
        _ = await sut.execute(FlowStep(action: "swipe", direction: "up", fastSwipe: true))
        XCTAssertFalse(sut.fastSwipeThisStep)
    }
}
