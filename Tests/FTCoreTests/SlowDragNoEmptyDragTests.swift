// ゆっくりのドラッグ(見切れ寄せ・先頭の寄せ・画面内への引き込み)は止まってから離す = 慣性を残さないので、見つけた後の空打ちを撃たない
// (`leftInertia = false`。DR-347。例外は xcuitest モードの Compose = `restingDragMayLoseNextTouch`)。破ると: 慣性の無い所へ空打ちが飛び、Flutter では空打ち自身が慣性を作って次の操作を塞ぐ。
// 対照は普通の探索のスワイプ(空打ちが撃たれる)。これが無いと「空打ちがこの装置では元々出ない」緑と区別できない
// 先頭の寄せ・画面内への引き込みは専用の木が要るので、ここでは見切れ寄せだけを固定する
// inapp-boost の Compose の送りも空打ちを撃たない・送りが一覧の枠ごと動かした回だけ撃つ(DR-349)

import XCTest
@testable import FTCore

/// clippedTarget: 払う前から対象が見切れで木に居る(寄せのドラッグが出る)/ false: 払う前は木に居ない(スワイプで探す)。
/// 動いた(寄せのドラッグ・スワイプ)後は対象が完全に見える。空打ち(drag の所要が `emptyDragSeconds`)は中身を動かさない
private final class SlowDragRecordingDriver: AppDriver {
    private let clippedTarget: Bool
    private let listMovesWithSwipe: Bool
    private var moved = false
    private(set) var swipeCount = 0
    private(set) var dragDurations: [Double] = []

    /// listMovesWithSwipe: 払いが一覧の枠ごと動かす(入れ子の親 = シートが途中で止まった形。DR-349)
    init(clippedTarget: Bool, listMovesWithSwipe: Bool = false) {
        self.clippedTarget = clippedTarget; self.listMovesWithSwipe = listMovesWithSwipe
    }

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
    func swipe(_ direction: FTSwipeDirection) async throws { swipeCount += 1; moved = true }
    func swipe(_ direction: FTSwipeDirection, intent: FTSwipeIntent, path: FTSwipePath?) async throws {
        swipeCount += 1; moved = true
    }
    func drag(fromX: Double, fromY: Double, toX: Double, toY: Double,
              pressSeconds: Double, durationSeconds: Double) async throws {
        dragDurations.append(durationSeconds)
        if durationSeconds != StepExecutor.emptyDragSeconds { moved = true }
    }

    func snapshot() async throws -> SnapshotResponse {
        var elements = [
            ElementInfo(ref: 1, type: "scrollView", identifier: "list", label: nil, value: nil, placeholder: nil,
                        enabled: true, frame: FTRect(x: 0, y: moved && listMovesWithSwipe ? 60 : 100, width: 402, height: 700), depth: 1, scrollable: true),
        ]
        if clippedTarget || moved {
            // 見切れ: 中心(778)は容器内・下端 806 > 容器下端 800 = 片縁だけはみ出し(`oneEdgeCentreInside`)でドラッグの寄せになる。動いた後は完全に見える
            elements.append(ElementInfo(ref: 2, type: "clickable", identifier: "target", label: nil, value: nil,
                                        placeholder: nil, enabled: true,
                                        frame: FTRect(x: 16, y: moved ? 700 : 750, width: 370, height: 56), depth: 2))
        }
        return SnapshotResponse(sessionBundleID: nil, screen: FTRect(x: 0, y: 0, width: 402, height: 874),
                                elements: elements, truncatedCount: 0)
    }
}

final class SlowDragNoEmptyDragTests: XCTestCase {

    private func run(clippedTarget: Bool, inApp: Bool = false, listMovesWithSwipe: Bool = false,
                     framework: AppUIFramework = .compose) async -> (driver: SlowDragRecordingDriver, outcome: StepOutcome) {
        let driver = SlowDragRecordingDriver(clippedTarget: clippedTarget, listMovesWithSwipe: listMovesWithSwipe)
        var step = FlowStep(action: "scrollTo", locator: FlowLocator(id: "target"), direction: "up", maxSwipes: 4)
        step.scrollFrame = FlowLocator(id: "list")
        let outcome = await StepExecutor(driver: driver, primaryCaptureOmitsSystemUI: inApp, releasesScrollTouch: true, isAndroid: false,
                                         tunables: RunTunables(), uiFramework: framework).execute(step)
        return (driver, outcome)
    }

    /// 見切れ寄せのドラッグが最後の送りで見つかった回は、空打ちを撃たない(xcuitest モードの Compose 以外)
    func testClipRecoveryDragIsNotFollowedByAnEmptyDrag() async {
        for (inApp, framework) in [(true, AppUIFramework.compose), (false, .flutter), (true, .flutter)] {
            let (driver, outcome) = await run(clippedTarget: true, inApp: inApp, framework: framework)
            guard case .passed = outcome.status else { return XCTFail("寄せた後に見つかるはず: \(outcome.status)") }
            XCTAssertEqual(driver.swipeCount, 0, "寄せはスワイプでなくドラッグのはず(この経路を通っていない)")
            XCTAssertFalse(driver.dragDurations.isEmpty, "寄せのドラッグが撃たれていない")
            XCTAssertFalse(driver.dragDurations.contains(StepExecutor.emptyDragSeconds),
                           "inApp=\(inApp) \(framework): ゆっくりのドラッグの後に空打ちが撃たれた: \(driver.dragDurations)")
        }
    }

    /// 例外: xcuitest モードの Compose は、寄せの直後のタップが容器に吸われる(E2EX-CMP の伸縮するヘッダ)ので空打ちを1本撃つ
    func testClipRecoveryDragOfComposeOverXCUITestIsFollowedByAnEmptyDrag() async {
        let (driver, outcome) = await run(clippedTarget: true)
        guard case .passed = outcome.status else { return XCTFail("寄せた後に見つかるはず: \(outcome.status)") }
        XCTAssertEqual(driver.swipeCount, 0, "寄せはスワイプでなくドラッグのはず(この経路を通っていない)")
        XCTAssertEqual(driver.dragDurations.filter { $0 == StepExecutor.emptyDragSeconds }.count, 1,
                       "寄せの後に空打ちが1本撃たれるはず: \(driver.dragDurations)")
        XCTAssertNotEqual(driver.dragDurations.first, StepExecutor.emptyDragSeconds, "先に撃つのは寄せのドラッグ")
    }

    /// 対照: 普通の探索のスワイプで見つかった回は空打ちを撃つ(同じ画面・同じ設定)
    func testOrdinarySwipeIsFollowedByAnEmptyDrag() async {
        let (driver, outcome) = await run(clippedTarget: false)
        guard case .passed = outcome.status else { return XCTFail("払った後に見つかるはず: \(outcome.status)") }
        XCTAssertGreaterThanOrEqual(driver.swipeCount, 1, "払いが撃たれていない")
        XCTAssertEqual(driver.dragDurations.filter { $0 == StepExecutor.emptyDragSeconds }.count, 1,
                       "スワイプの後に空打ちが1本撃たれるはず: \(driver.dragDurations)")
    }

    /// inapp-boost の Compose の送り(アクセシビリティの scroll = 慣性が無い)で見つかった回は空打ちを撃たない(DR-349)
    func testComposeInAppSwipeIsNotFollowedByAnEmptyDrag() async {
        let (driver, outcome) = await run(clippedTarget: false, inApp: true)
        guard case .passed = outcome.status else { return XCTFail("払った後に見つかるはず: \(outcome.status)") }
        XCTAssertGreaterThanOrEqual(driver.swipeCount, 1, "払いが撃たれていない")
        XCTAssertFalse(driver.dragDurations.contains(StepExecutor.emptyDragSeconds),
                       "Compose の in-app の送りの後に空打ちが撃たれた: \(driver.dragDurations)")
    }

    /// 例外: 送りが一覧の枠ごと動かした(シートが途中で止まった)回は空打ちでシートを確定させる(E2EY-CMP S0020 の形)
    func testComposeInAppSwipeThatMovedTheListFrameIsFollowedByAnEmptyDrag() async {
        let (driver, outcome) = await run(clippedTarget: false, inApp: true, listMovesWithSwipe: true)
        guard case .passed = outcome.status else { return XCTFail("払った後に見つかるはず: \(outcome.status)") }
        XCTAssertEqual(driver.dragDurations.filter { $0 == StepExecutor.emptyDragSeconds }.count, 1,
                       "枠が動いた回は空打ちが1本撃たれるはず: \(driver.dragDurations)")
    }

    /// 枠が動いた回の例外は Compose だけ: Flutter の in-app の送りは枠が動いても空打ちを撃たない(空打ちが慣性を作り操作を塞ぐ。FD-2.2)
    func testFlutterInAppSwipeThatMovedTheListFrameIsNotFollowedByAnEmptyDrag() async {
        let (driver, outcome) = await run(clippedTarget: false, inApp: true, listMovesWithSwipe: true, framework: .flutter)
        guard case .passed = outcome.status else { return XCTFail("払った後に見つかるはず: \(outcome.status)") }
        XCTAssertGreaterThanOrEqual(driver.swipeCount, 1, "払いが撃たれていない")
        XCTAssertFalse(driver.dragDurations.contains(StepExecutor.emptyDragSeconds),
                       "Flutter で枠が動いた回に空打ちが撃たれた: \(driver.dragDurations)")
    }
}
