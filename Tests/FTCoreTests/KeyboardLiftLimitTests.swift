// キーボードの下から出す送りは、1本目で動いた量から見積もった本数まで撃つ(固定の3本で諦めると iPad の下の欄が赤)

import XCTest
@testable import FTCore

/// ドラッグ1本ごとに対象が 40pt 上がる画面。キーボードは y 541 から
private final class KeyboardLiftDriver: AppDriver {
    private(set) var dragCount = 0
    let stuck: Bool
    init(stuck: Bool = false) { self.stuck = stuck }

    func status() async throws -> StatusResponse {
        StatusResponse(ready: true, device: "fake", osVersion: "-", sessionBundleID: nil)
    }
    func install(packagePath: String) async throws -> String? { nil }
    func uninstall(bundleID: String) async throws {}
    func launch(bundleID: String) async throws {}
    func isAppForeground(bundleID: String) async throws -> Bool { true }
    func terminate() async throws {}
    func screenshot() async throws -> Data { Data() }
    func type(ref: Int?, text: String) async throws {}
    func tap(ref: Int) async throws {}
    func tap(x: Double, y: Double) async throws {}
    func press(ref: Int, duration: Double) async throws {}
    func swipe(_ direction: FTSwipeDirection) async throws {}
    func drag(fromX: Double, fromY: Double, toX: Double, toY: Double,
              pressSeconds: Double, durationSeconds: Double) async throws { dragCount += 1 }
    func snapshot() async throws -> SnapshotResponse {
        let list = ElementInfo(ref: 1, type: "scrollView", identifier: "list", label: nil, value: nil,
                               placeholder: nil, enabled: true,
                               frame: FTRect(x: 0, y: 100, width: 402, height: 774), depth: 1, scrollable: true)
        let target = ElementInfo(ref: 2, type: "button", identifier: "target", label: "送信", value: nil,
                                 placeholder: nil, enabled: true,
                                 frame: FTRect(x: 16, y: 780 - (stuck ? 0 : Double(dragCount) * 40), width: 370, height: 44),
                                 depth: 2)
        return SnapshotResponse(sessionBundleID: nil, screen: FTRect(x: 0, y: 0, width: 402, height: 874),
                                elements: [list, target], truncatedCount: 0, keyboardShown: true,
                                keyboardFrame: FTRect(x: 0, y: 541, width: 402, height: 333))
    }
}

final class KeyboardLiftLimitTests: XCTestCase {
    private let step = FlowStep(action: "tap", locator: FlowLocator(id: "target"))

    func testLiftsAsManyTimesAsTheFirstMovementCallsFor() async {
        let driver = KeyboardLiftDriver()
        let outcome = await StepExecutor(driver: driver, isAndroid: false, tunables: RunTunables()).execute(step)
        guard case .passed = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertEqual(driver.dragCount, 7)
    }

    /// 反例: 1本目で動かなければ、そこで諦める
    func testDoesNotKeepDraggingWhenNothingMoves() async {
        let driver = KeyboardLiftDriver(stuck: true)
        _ = await StepExecutor(driver: driver, isAndroid: false, tunables: RunTunables()).execute(step)
        XCTAssertEqual(driver.dragCount, 1)
    }
}
