// iOS の遅いドラッグ(見切れの寄せ・ヒント跳躍)の始点は、画面の下端の帯(ホームインジケータ)を切った枠の中で選ぶ。
// 破ると: 押せる行が隙間なく並ぶ全画面の一覧で、行を避ける始点が y=866/874 へ置かれ、ホームインジケータの払いになって
// 直前に使ったアプリへ切り替わった(E2EY-CMP の折りたたみヘッダとタブ・xcuitest)

import XCTest
@testable import FTCore

private final class DragPointDriver: AppDriver {
    private(set) var starts: [Double] = []
    func drag(fromX: Double, fromY: Double, toX: Double, toY: Double, pressSeconds: Double, durationSeconds: Double) async throws {
        starts.append(fromY)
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

final class IOSBottomBandDragStartTests: XCTestCase {
    private let screen = FTRect(x: 0, y: 0, width: 402, height: 874)

    /// 隙間なく並ぶ押せる行(62〜862)。避ける先の候補は最後の行の下 866 だけ = 帯を切らないとそこへ置かれる(観測と同じ座標)
    private var rows: [ElementInfo] {
        (0..<8).map { i in
            ElementInfo(ref: i + 1, type: "button", identifier: "post_\(i)", label: nil, value: nil, placeholder: nil,
                        enabled: true, frame: FTRect(x: 0, y: 62 + Double(i) * 100, width: 402, height: 100), depth: 2)
        }
    }

    func testClipRecoveryDragStartStaysAboveTheHomeIndicatorBandOnIOS() async throws {
        let driver = DragPointDriver()
        let sut = StepExecutor(driver: driver, typeDriver: driver, isAndroid: false, tunables: RunTunables())
        var phase = StepExecutor.PhaseAccumulator()
        let sent = await sut.slowDrag(jump: 76, container: screen, screen: screen,
                                      avoidingPressablesIn: rows, refusingStartBesidePressables: false, phase: &phase)
        XCTAssertTrue(sent)
        let start = try XCTUnwrap(driver.starts.first)
        XCTAssertLessThan(start, 874 - ScrollGeometry.bottomUncoveredBand, "ホームインジケータの帯から始めない")
    }

    /// 枠が丸ごと帯の中なら撃たない(呼び手は別の経路へ)
    func testDragIsNotSentWhenTheAreaLiesInsideTheBand() async {
        let driver = DragPointDriver()
        let sut = StepExecutor(driver: driver, typeDriver: driver, isAndroid: false, tunables: RunTunables())
        var phase = StepExecutor.PhaseAccumulator()
        let shelf = FTRect(x: 0, y: 830, width: 402, height: 44)
        let sent = await sut.slowDrag(jump: 150, container: shelf, screen: screen, vertical: false, phase: &phase)
        XCTAssertFalse(sent)
        XCTAssertTrue(driver.starts.isEmpty)
    }

    func testAreasAreCutAtTheBandTopAndUntouchedAboveIt() {
        let above = FTRect(x: 0, y: 100, width: 402, height: 500)
        let cut = ScrollGeometry.areas([above, screen], above: 826)
        XCTAssertEqual(cut, [above, FTRect(x: 0, y: 0, width: 402, height: 826)])
        XCTAssertNil(ScrollGeometry.areas([FTRect(x: 0, y: 826, width: 402, height: 48)], above: 826))
    }
}
