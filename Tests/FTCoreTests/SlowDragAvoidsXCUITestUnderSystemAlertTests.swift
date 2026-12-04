// 登録の無いシステムアラートが前面と分かっているステップでは、探索の遅いドラッグを XCUITest へ回さない。
// 破ると: 遮られた XCUITest のドラッグが約 7 秒待って投げ、送り1本ごとに 6.5 秒余計にかかる(E2E-iOS の写真の権限アラート)

import XCTest
@testable import FTCore

private final class DragRecordingDriver: AppDriver {
    let incapable: Bool
    private(set) var drags = 0
    init(incapable: Bool) { self.incapable = incapable }
    func drag(fromX: Double, fromY: Double, toX: Double, toY: Double, pressSeconds: Double, durationSeconds: Double) async throws {
        drags += 1
        if incapable { throw DriverError.badResponse(status: 501, body: "drag not supported") }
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

final class SlowDragAvoidsXCUITestUnderSystemAlertTests: XCTestCase {
    private let screen = FTRect(x: 0, y: 0, width: 402, height: 874)
    private let list = FTRect(x: 0, y: 100, width: 402, height: 700)

    func testAlertKnownToBeInFrontKeepsTheDragOffXCUITest() async {
        let inApp = DragRecordingDriver(incapable: true)
        let xcuitest = DragRecordingDriver(incapable: false)
        let sut = StepExecutor(driver: inApp, typeDriver: xcuitest, isAndroid: false, tunables: RunTunables())
        sut.noteCodesThisStep.insert(.systemAlertPresent)
        var phase = StepExecutor.PhaseAccumulator()
        let sent = await sut.slowDrag(jump: 200, container: list, screen: screen, phase: &phase)
        XCTAssertFalse(sent)
        XCTAssertEqual(xcuitest.drags, 0)
    }

    func testAlertKnownToBeInFrontKeepsALatchedDragOffXCUITest() async {
        let inApp = DragRecordingDriver(incapable: true)
        let xcuitest = DragRecordingDriver(incapable: false)
        let sut = StepExecutor(driver: inApp, typeDriver: xcuitest, isAndroid: false, tunables: RunTunables())
        sut.dragFallbackLatched = true
        sut.noteCodesThisStep.insert(.systemAlertPresent)
        var phase = StepExecutor.PhaseAccumulator()
        let sent = await sut.slowDrag(jump: 200, container: list, screen: screen, phase: &phase)
        XCTAssertFalse(sent)
        XCTAssertEqual(xcuitest.drags, 0)
    }

    func testWithoutTheAlertTheDragStillFallsBackToXCUITest() async {
        let inApp = DragRecordingDriver(incapable: true)
        let xcuitest = DragRecordingDriver(incapable: false)
        let sut = StepExecutor(driver: inApp, typeDriver: xcuitest, isAndroid: false, tunables: RunTunables())
        var phase = StepExecutor.PhaseAccumulator()
        let sent = await sut.slowDrag(jump: 200, container: list, screen: screen, phase: &phase)
        XCTAssertTrue(sent)
        XCTAssertEqual(xcuitest.drags, 1)
    }

    func testAnInAppDragThatWorksIsStillSentUnderTheAlert() async {
        let inApp = DragRecordingDriver(incapable: false)
        let xcuitest = DragRecordingDriver(incapable: false)
        let sut = StepExecutor(driver: inApp, typeDriver: xcuitest, isAndroid: false, tunables: RunTunables())
        sut.noteCodesThisStep.insert(.systemAlertPresent)
        var phase = StepExecutor.PhaseAccumulator()
        let sent = await sut.slowDrag(jump: 200, container: list, screen: screen, phase: &phase)
        XCTAssertTrue(sent)
        XCTAssertEqual(inApp.drags, 1)
        XCTAssertEqual(xcuitest.drags, 0)
    }
}
