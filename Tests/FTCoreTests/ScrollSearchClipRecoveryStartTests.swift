// 見切れの寄せが何も動かさなかったら、次の1本は始点を容器の中ほどへ移す(始点の下に払いを受けない面がある画面)

import XCTest
@testable import FTCore

/// 容器(y 100..800)の上の端で切れた行。始点が y 300 より上のドラッグは伸びた見出し(木に無い)が受けて何も動かない
private final class OpaqueHeaderDriver: AppDriver {
    private(set) var dragStarts: [Double] = []
    private var moved = false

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
              pressSeconds: Double, durationSeconds: Double) async throws {
        dragStarts.append(fromY)
        if fromY > 300 { moved = true }
    }
    func snapshot() async throws -> SnapshotResponse {
        let list = ElementInfo(ref: 1, type: "scrollView", identifier: "list", label: nil, value: nil,
                               placeholder: nil, enabled: true,
                               frame: FTRect(x: 0, y: 100, width: 402, height: 700), depth: 1, scrollable: true)
        let row = ElementInfo(ref: 2, type: "clickable", identifier: "target", label: nil, value: nil,
                              placeholder: nil, enabled: true,
                              frame: FTRect(x: 16, y: moved ? 140 : 80, width: 370, height: 56), depth: 2)
        return SnapshotResponse(sessionBundleID: nil, screen: FTRect(x: 0, y: 0, width: 402, height: 874),
                                elements: [list, row], truncatedCount: 0)
    }
}

final class ScrollSearchClipRecoveryStartTests: XCTestCase {
    func testTheDragAfterAnUnmovedRecoveryStartsNearTheMiddle() async {
        let driver = OpaqueHeaderDriver()
        var step = FlowStep(action: "scrollTo", locator: FlowLocator(id: "target"), direction: "down", maxSwipes: 8)
        step.scrollFrame = FlowLocator(id: "list")

        let outcome = await StepExecutor(driver: driver, releasesScrollTouch: true,
                                         isAndroid: false, tunables: RunTunables()).execute(step)

        guard case .passed = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertGreaterThanOrEqual(driver.dragStarts.count, 2, "\(driver.dragStarts)")
        XCTAssertLessThan(driver.dragStarts.first ?? .infinity, 300, "1本目の始点は変えない")
        XCTAssertGreaterThan(driver.dragStarts.dropFirst().first ?? 0, 450)
    }
}
