// Android の遅いドラッグで、押せる行を避けた始点が下端のジェスチャ帯へ下がったら、帯を切った枠で始点を選び直す。
// 破ると: 最後の砦が始点を帯の上端の 1px 上へ戻し、戻した先が行の上 = ドラッグがその行の押下に化けうる(避けた意味が消える)

import XCTest
@testable import FTCore

private final class BandDragDriver: AppDriver {
    private(set) var starts: [Double] = []
    private(set) var bandQueries = 0
    var bottomBand: Double = 84
    var pointScale: Double { 2.625 }
    func backGestureEdgeWidths() async -> (left: Double, right: Double, bottom: Double)? {
        bandQueries += 1
        return (0, 0, bottomBand)
    }
    func backGestureBandReadFailure() -> String? { nil }
    func drag(fromX: Double, fromY: Double, toX: Double, toY: Double, pressSeconds: Double, durationSeconds: Double) async throws {
        starts.append(fromY)
    }
    func snapshot() async throws -> SnapshotResponse {
        SnapshotResponse(sessionBundleID: nil, screen: FTRect(x: 0, y: 0, width: 1080, height: 2424), elements: [],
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

final class AndroidBandDragStartReselectTests: XCTestCase {
    private let screen = FTRect(x: 0, y: 0, width: 1080, height: 2424)  // 帯 84px = 2340 から下

    /// 行は 140〜1500 と 1520〜2380(間に 20px の隙間 1500〜1520)。避ける前の始点 2060 は行の上・帯の上限(2298)より上なので
    /// 最初は帯を問い合わせない。避ける先の最寄りは最後の行の下 2384(帯の中)= 最後の砦が 2339(最後の行の上)へ戻していた
    private var rows: [FTRect] {
        [FTRect(x: 0, y: 140, width: 1080, height: 340), FTRect(x: 0, y: 480, width: 1080, height: 340),
         FTRect(x: 0, y: 820, width: 1080, height: 340), FTRect(x: 0, y: 1160, width: 1080, height: 340),
         FTRect(x: 0, y: 1520, width: 1080, height: 287), FTRect(x: 0, y: 1807, width: 1080, height: 287),
         FTRect(x: 0, y: 2094, width: 1080, height: 286)]
    }
    private var elements: [ElementInfo] {
        rows.enumerated().map { i, f in
            ElementInfo(ref: i + 1, type: "button", identifier: "row_\(i)", label: nil, value: nil, placeholder: nil,
                        enabled: true, frame: f, depth: 2)
        }
    }

    func testStartPushedIntoTheBandIsReselectedInsideTheClippedArea() async throws {
        let driver = BandDragDriver()
        let sut = StepExecutor(driver: driver, typeDriver: nil, isAndroid: true, tunables: RunTunables())
        var phase = StepExecutor.PhaseAccumulator()
        let sent = await sut.slowDrag(jump: 200, container: screen, screen: screen,
                                      avoidingPressablesIn: elements, phase: &phase)
        XCTAssertTrue(sent)
        let start = try XCTUnwrap(driver.starts.first)
        XCTAssertLessThan(start, 2340, "帯の外")
        XCTAssertFalse(rows.contains { start >= $0.y && start <= $0.y + $0.height }, "行の上から始めない(始点 \(start))")
    }

    /// 最初に帯を切った枠(下端の短い一覧 2100〜2424 = 避ける前の始点 2375 で問い合わせた)は、選び直しで問い合わせ直さない
    /// (切った枠の始点 2304 も帯の上限 2298 より下なので、条件が無いと選び直しのためにもう一度 dumpsys で読む)
    func testAreaAlreadyClippedIsNotQueriedAgain() async throws {
        let driver = BandDragDriver()
        let sut = StepExecutor(driver: driver, typeDriver: nil, isAndroid: true, tunables: RunTunables())
        var phase = StepExecutor.PhaseAccumulator()
        let sent = await sut.slowDrag(jump: 200, container: FTRect(x: 0, y: 2100, width: 1080, height: 324), screen: screen,
                                      avoidingPressablesIn: [], phase: &phase)
        XCTAssertTrue(sent)
        XCTAssertLessThan(try XCTUnwrap(driver.starts.first), 2340)
        XCTAssertEqual(driver.bandQueries, 2, "最初の切り落とし + 撃つ前の最後の砦(`clearingBottomGestureBand`)の2回だけ")
    }

    /// 帯が無い(3 ボタンのナビ = 帯 0)とき、避ける処理が始点を動かさなかったなら問い合わせ直さない
    /// (枠は切られないまま = `container == rawContainer` だけでは同じ問い合わせをもう一度撃つ)
    func testUnmovedStartIsNotQueriedAgainWhenThereIsNoBand() async throws {
        let driver = BandDragDriver()
        driver.bottomBand = 0
        let sut = StepExecutor(driver: driver, typeDriver: nil, isAndroid: true, tunables: RunTunables())
        var phase = StepExecutor.PhaseAccumulator()
        let sent = await sut.slowDrag(jump: 200, container: FTRect(x: 0, y: 2100, width: 1080, height: 324), screen: screen,
                                      avoidingPressablesIn: [], phase: &phase)
        XCTAssertTrue(sent)
        XCTAssertEqual(driver.bandQueries, 2, "最初の切り落とし + 撃つ前の最後の砦の2回だけ")
    }

    /// 避けた後の始点が帯の上限より上なら問い合わせない(篩いは今までどおり = 全画面の一覧のドラッグのたびに問い合わせない)
    func testNoBandQueryWhenTheChosenStartIsWellAboveTheBand() async {
        let driver = BandDragDriver()
        let sut = StepExecutor(driver: driver, typeDriver: nil, isAndroid: true, tunables: RunTunables())
        var phase = StepExecutor.PhaseAccumulator()
        let sent = await sut.slowDrag(jump: 200, container: screen, screen: screen, avoidingPressablesIn: [], phase: &phase)
        XCTAssertTrue(sent)
        XCTAssertEqual(driver.bandQueries, 0)
    }
}
