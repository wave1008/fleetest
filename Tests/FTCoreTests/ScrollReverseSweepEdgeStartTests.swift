// 順方向で1度も動かなかったスクロール探索は逆走査(飛び越しの救済)を撃たないことを固定する(端で打ち切る側と弾切れ側の両方)。

import XCTest
@testable import FTCore

/// 順方向のスワイプ(swipe)では絶対に動かず、逆走査の drag を1回でも受けたら位置が変わって
/// 目的の要素("row_target")が現れる偽ドライバ —— 「探索の開始位置が既にこの向きの端で、目的は反対側にある」。
/// **内容は「drag が来たか」だけで決める**(settledSignature の内部ポーリング回数に依存する台本は避ける)。
/// row_ghost は容器(list)の外に常駐させる —— ContainerGeometry.overflowingContainer が逆走査の容器を
/// 特定するための材料(clippingContainer の推測条件 = 同深さの子を2つ以上容器内に持つこと)
private final class EdgeStartTargetOnOtherSideDriver: AppDriver {
    private let screen: FTRect
    private(set) var drags = 0

    init(screen: FTRect) { self.screen = screen }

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
              pressSeconds: Double, durationSeconds: Double) async throws { drags += 1 }

    func snapshot() async throws -> SnapshotResponse {
        let offset: Double = drags == 0 ? 0 : 60
        var elements = [
            ElementInfo(ref: 1, type: "scrollView", identifier: "list", label: nil, value: nil,
                       placeholder: nil, enabled: true,
                       frame: FTRect(x: 0, y: 0, width: 400, height: 800), depth: 0,
                       scrollable: true),
            ElementInfo(ref: 2, type: "button", identifier: "row_01", label: nil, value: nil,
                       placeholder: nil, enabled: true,
                       frame: FTRect(x: 16, y: 40 - offset, width: 368, height: 56), depth: 1),
            ElementInfo(ref: 3, type: "button", identifier: "row_02", label: nil, value: nil,
                       placeholder: nil, enabled: true,
                       frame: FTRect(x: 16, y: 120 - offset, width: 368, height: 56), depth: 1),
            ElementInfo(ref: 4, type: "button", identifier: "row_ghost", label: nil, value: nil,
                       placeholder: nil, enabled: true,
                       frame: FTRect(x: 16, y: -1000, width: 368, height: 56), depth: 1)
        ]
        if drags > 0 {
            elements.append(ElementInfo(ref: 5, type: "button", identifier: "row_target", label: nil,
                                        value: nil, placeholder: nil, enabled: true,
                                        frame: FTRect(x: 16, y: 400, width: 368, height: 56), depth: 1))
        }
        return SnapshotResponse(sessionBundleID: nil, screen: screen, elements: elements,
                                truncatedCount: 0)
    }
}

final class ScrollReverseSweepEdgeStartTests: XCTestCase {
    /// **開始位置が既にこの向きの端なら、反対側を探さずに失敗する**(SE3 の探索で実測: 先頭で
    /// `scrollTo(direction: .up)` が逆走査で下の行を見つけて成功した = 「上にある」の確認にならない)。
    /// 逆走査は飛び越しの救済で、1度も動いていなければ何も通り過ぎていない
    func testNoReverseSweepWhenTheForwardSearchNeverMoved() async throws {
        let driver = EdgeStartTargetOnOtherSideDriver(
            screen: FTRect(x: 0, y: 0, width: 400, height: 800))
        let executor = StepExecutor(driver: driver, isAndroid: false, tunables: RunTunables())
        let step = FlowStep(action: "scrollTo", locator: FlowLocator(id: "row_target"),
                            direction: "up", maxSwipes: 6)
        var phase = StepExecutor.PhaseAccumulator()

        let result = try await executor.runScrollSearch(step: step, phase: &phase)

        XCTAssertFalse(result.found, "指定と逆の側にある要素を見つけて成功している")
        XCTAssertTrue(result.stoppedUnmoving)
        XCTAssertFalse(result.contentEverMoved, "順方向は1度も動いていないはず")
        XCTAssertEqual(driver.drags, 0, "1度も動かなかった探索で逆走査のドラッグを撃った")
        XCTAssertFalse(result.reverseSweepRan)

        let message = StepExecutor.scrollNotFoundMessage(step, result, defaultMaxSwipes: 8)
        XCTAssertTrue(message.contains("nothing moved at all"), message)
        XCTAssertTrue(message.contains("the opposite direction was not searched"), message)
        // 1本も動いていない回は、対象がどちら側に居るかの材料が無い = 逆の向きを探せと言わない
        XCTAssertFalse(message.contains("search with direction:"), message)
        // tap / exist の引数名は scroll:(direction: ではない)
        var tapStep = step
        tapStep.action = "tap"
        let tapMessage = StepExecutor.scrollNotFoundMessage(tapStep, result, defaultMaxSwipes: 8)
        XCTAssertFalse(tapMessage.contains("search with scroll:"), tapMessage)
        XCTAssertTrue(tapMessage.contains("starts on a row"), tapMessage)
        XCTAssertFalse(message.contains("reverse sweep"), message)
    }

    /// 弾切れ(maxSwipes を使い切った)側の逆走査も同じ条件で撃たない。maxSwipes: 1 は端で打ち切る側の guard
    /// (2周続けて動かない)へ届かずにこちらへ来る(最後の周回は直前の1本が動かしたかだけを比べる)
    func testNoReverseSweepWhenSwipesRunOutWithoutAnyMovement() async throws {
        let driver = EdgeStartTargetOnOtherSideDriver(
            screen: FTRect(x: 0, y: 0, width: 400, height: 800))
        let executor = StepExecutor(driver: driver, isAndroid: false, tunables: RunTunables())
        let step = FlowStep(action: "scrollTo", locator: FlowLocator(id: "row_target"),
                            direction: "up", maxSwipes: 1)
        var phase = StepExecutor.PhaseAccumulator()

        let result = try await executor.runScrollSearch(step: step, phase: &phase)

        XCTAssertFalse(result.found, "指定と逆の側にある要素を見つけて成功している")
        XCTAssertEqual(driver.drags, 0, "1度も動かなかった探索で逆走査のドラッグを撃った")
    }

    /// maxSwipes: 1 でその1本が動いて対象を通り過ぎたら、弾切れの逆走査で拾う(最後の1本の効果も比べる)
    func testSingleSwipeThatMovedPastTheTargetStillGetsTheReverseSweep() async throws {
        let driver = SwipedPastTargetDriver(screen: FTRect(x: 0, y: 0, width: 400, height: 800))
        let executor = StepExecutor(driver: driver, isAndroid: false, tunables: RunTunables())
        let step = FlowStep(action: "scrollTo", locator: FlowLocator(id: "row_target"),
                            direction: "up", maxSwipes: 1)
        var phase = StepExecutor.PhaseAccumulator()

        let result = try await executor.runScrollSearch(step: step, phase: &phase)

        XCTAssertEqual(driver.swipes, 1)
        XCTAssertGreaterThan(driver.drags, 0, "1本が動いたのに逆走査を撃たなかった")
        XCTAssertTrue(result.found, "通り過ぎた対象を逆走査で拾えていない")
        // 逆走査で拾った回も element を返す(nil だと DSL の scrollTo が空の要素を返す)
        XCTAssertEqual(result.element?.identifier, "row_target", "逆走査で拾ったのに element が空")
    }

    /// 1本が動いても前の読みと行1つぶん以上重なっていた(通り過ぎていない)探索は逆走査を撃たない(DR-337)。
    /// 戻したときだけ現れる対象(隠れるバーの中)は拾わない割り切りで、失敗文は撃たなかったことと逆向きの探索を言う
    func testMovementThatPassedNoRowGetsNoReverseSweep() async throws {
        let driver = SwipedPastTargetDriver(screen: FTRect(x: 0, y: 0, width: 400, height: 800), skipsRows: false)
        let executor = StepExecutor(driver: driver, isAndroid: false, tunables: RunTunables())
        let step = FlowStep(action: "scrollTo", locator: FlowLocator(id: "row_target"),
                            direction: "up", maxSwipes: 1)
        var phase = StepExecutor.PhaseAccumulator()

        let result = try await executor.runScrollSearch(step: step, phase: &phase)

        XCTAssertEqual(driver.swipes, 1)
        XCTAssertEqual(driver.drags, 0, "通り過ぎた根拠の無い探索で逆走査を撃った")
        XCTAssertFalse(result.found)
        XCTAssertTrue(result.reverseSweepWithheldNoOvershoot)
        let message = StepExecutor.scrollNotFoundMessage(step, result, defaultMaxSwipes: 8)
        XCTAssertTrue(message.contains("it did not sweep back the opposite way"), message)
        XCTAssertTrue(message.contains("search with direction: .up"), message)
        XCTAssertFalse(message.contains("reverse sweep of"), message)
    }

    /// 共通の行が残っていても、容器の外へ出ていれば重なりの証明にならない = 逆走査を撃つ(画面の長さで量ると「通り過ぎていない」と読んで撃たなかった。
    /// xcuitest で窓 395 に 692 動いて proven)
    func testCommonRowsThatLeftTheContainerStillGetTheReverseSweep() async throws {
        let driver = SwipedPastTargetDriver(screen: FTRect(x: 0, y: 0, width: 400, height: 800), leavesContainer: true)
        let executor = StepExecutor(driver: driver, isAndroid: false, tunables: RunTunables())
        let step = FlowStep(action: "scrollTo", locator: FlowLocator(id: "row_target"),
                            direction: "up", maxSwipes: 1)

        let outcome = await executor.execute(step)

        let end = outcome.trace.last { $0.stage == StepTraceStage.scrollSearchEnd.rawValue }?.facts ?? [:]
        XCTAssertEqual(driver.swipes, 1)
        XCTAssertGreaterThan(driver.drags, 0, "容器の外へ出た行で重なりを証明して逆走査を止めた \(end)")
        XCTAssertEqual(end["overlap"], "thin", "\(end)")
    }

    /// 最後の払いで中身は動いたが重なりを量れなかった組(縦の移動量が無く行が横にずれただけ)は「測れない」に積み、逆走査する。
    /// 積み漏らすと前の組の proven だけが残り、通り過ぎていない側へ黙って倒れる
    func testLastSwipeThatMovedWithoutMeasurableOverlapStillSweeps() async throws {
        let driver = SwipedPastTargetDriver(screen: FTRect(x: 0, y: 0, width: 400, height: 800), sideStepsOnSecondSwipe: true)
        let executor = StepExecutor(driver: driver, isAndroid: false, tunables: RunTunables())
        let step = FlowStep(action: "scrollTo", locator: FlowLocator(id: "row_target"), direction: "up", maxSwipes: 2)

        let outcome = await executor.execute(step)

        let end = outcome.trace.last { $0.stage == StepTraceStage.scrollSearchEnd.rawValue }?.facts ?? [:]
        XCTAssertEqual(driver.swipes, 2, "\(end)")
        XCTAssertGreaterThan(driver.drags, 0, "量れなかった組を積まずに逆走査を止めた \(end)")
        XCTAssertEqual(end["overlap"], "unmeasured", "\(end)")
    }

    /// 全幅の行を逆走査で拾ったときの空打ちは、逆走査の向き(back)で抜き先を決める
    /// (元の探索の向きで決めると「探索と逆の向きへ抜かない」に反して、探索の指の側=上へ抜く)
    func testEmptyDragAfterReverseSweepUsesTheBackDirection() async throws {
        let driver = FullWidthSwipedPastDriver(screen: FTRect(x: 0, y: 0, width: 402, height: 874))
        let executor = StepExecutor(driver: driver, releasesScrollTouch: true, isAndroid: false,
                                    tunables: RunTunables(), uiFramework: .compose)
        let step = FlowStep(action: "scrollTo", locator: FlowLocator(id: "row_target"),
                            direction: "up", maxSwipes: 1)
        var phase = StepExecutor.PhaseAccumulator()

        let result = try await executor.runScrollSearch(step: step, phase: &phase)

        XCTAssertTrue(result.found)
        let empty = driver.dragsLog.filter { $0.durationSeconds == StepExecutor.emptyDragSeconds }
        XCTAssertEqual(empty.count, 1, "空打ちが1回撃たれていない: \(driver.dragsLog)")
        if let d = empty.first {
            // 探索の指は up・逆走査は down。逆向き(上=y 減)へ抜かず、下(y 増)へ抜く
            XCTAssertGreaterThan(d.toY, d.fromY, "空打ちが探索の向き(上)へ抜いた: \(d)")
        }
    }

    /// 逆走査の最初の1本が撃てずに諦めた回は「逆走査した・画面は戻した位置のまま」と言わない(何も動かしていない)
    func testSweepThatCouldNotSendADragIsNotReported() async throws {
        let driver = DragRefusingDriver(screen: FTRect(x: 0, y: 0, width: 400, height: 800))
        let executor = StepExecutor(driver: driver, isAndroid: false, tunables: RunTunables())
        let step = FlowStep(action: "scrollTo", locator: FlowLocator(id: "row_target"),
                            direction: "up", maxSwipes: 6)
        var phase = StepExecutor.PhaseAccumulator()

        let result = try await executor.runScrollSearch(step: step, phase: &phase)

        XCTAssertFalse(result.found)
        XCTAssertTrue(result.contentEverMoved, "順方向は動いてから端に着く台本")
        XCTAssertGreaterThan(driver.dragAttempts, 0, "逆走査の経路に入っていない")
        XCTAssertFalse(result.reverseSweepRan, "1本も撃てなかったのに撃ったことにした")
        let message = StepExecutor.scrollNotFoundMessage(step, result, defaultMaxSwipes: 8)
        XCTAssertFalse(message.contains("reverse sweep"), message)
    }
}

/// 送り(swipe)は1回だけ行を丸ごと入れ替えて(飛び越した根拠)端に着き、ドラッグ(逆走査)は必ず投げる偽ドライバ。row_ghost は容器の外に常駐させる
/// (ContainerGeometry.overflowingContainer が逆走査の容器を推測する材料)
private final class DragRefusingDriver: AppDriver {
    private let screen: FTRect
    private(set) var dragAttempts = 0
    struct Refused: Error {}

    init(screen: FTRect) { self.screen = screen }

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
    func swipe(_ direction: FTSwipeDirection) async throws { passed = true }
    private var passed = false
    func drag(fromX: Double, fromY: Double, toX: Double, toY: Double,
              pressSeconds: Double, durationSeconds: Double) async throws {
        dragAttempts += 1
        throw Refused()
    }

    func snapshot() async throws -> SnapshotResponse {
        func row(_ ref: Int, _ id: String, _ y: Double) -> ElementInfo {
            ElementInfo(ref: ref, type: "button", identifier: id, label: nil, value: nil, placeholder: nil,
                        enabled: true, frame: FTRect(x: 16, y: y, width: 368, height: 56), depth: 1)
        }
        let elements = [
            ElementInfo(ref: 1, type: "scrollView", identifier: "list", label: nil, value: nil, placeholder: nil,
                        enabled: true, frame: FTRect(x: 0, y: 0, width: 400, height: 800), depth: 0, scrollable: true),
            row(2, passed ? "row_11" : "row_01", 140), row(3, passed ? "row_12" : "row_02", 220),
            ElementInfo(ref: 4, type: "button", identifier: "row_ghost", label: nil, value: nil, placeholder: nil,
                        enabled: true, frame: FTRect(x: 16, y: -1000, width: 368, height: 56), depth: 1),
        ]
        return SnapshotResponse(sessionBundleID: nil, screen: screen, elements: elements, truncatedCount: 0)
    }
}

/// 順方向の1本で中身が動き、逆走査のドラッグを受けると対象が現れる。`skipsRows`: 1本が行を丸ごと入れ替える(飛び越した根拠 = 逆走査を撃つ)/
/// false = 120 だけ動いて行が丸ごと見え続ける(通り過ぎていない = 撃たない。戻したときだけ現れる対象の形。DR-337)。
/// `leavesContainer`: 容器(y 200〜600)の中の行が 1本で 400 動いて容器の外(画面の中)へ出るが木には残る(帯の外の行も出す UITableView・
/// iOS の Compose の ghost 行。共通の行は画面に残っても窓の中に残っていない = 薄い = 撃つ。画面の外へ出すと「共通の行が無い」の別経路で撃つので区別できない)
private final class SwipedPastTargetDriver: AppDriver {
/// `sideStepsOnSecondSwipe`: 1本目は縦に 120(重なりあり)、2本目は行が横に 50 ずれるだけ(縦の移動量も入れ替わりも無い = 重なりを量れない組)
    private let screen: FTRect
    private let skipsRows: Bool
    private let leavesContainer: Bool
    private let sideStepsOnSecondSwipe: Bool
    private(set) var swipes = 0
    private(set) var drags = 0

    init(screen: FTRect, skipsRows: Bool = true, leavesContainer: Bool = false, sideStepsOnSecondSwipe: Bool = false) {
        self.screen = screen; self.skipsRows = skipsRows && !leavesContainer && !sideStepsOnSecondSwipe
        self.leavesContainer = leavesContainer; self.sideStepsOnSecondSwipe = sideStepsOnSecondSwipe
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
    func swipe(_ direction: FTSwipeDirection) async throws { swipes += 1 }
    func drag(fromX: Double, fromY: Double, toX: Double, toY: Double,
              pressSeconds: Double, durationSeconds: Double) async throws { drags += 1 }

    func snapshot() async throws -> SnapshotResponse {
        let offset = skipsRows ? 0 : Double(sideStepsOnSecondSwipe ? min(swipes, 1) : swipes) * (leavesContainer ? 400 : 120)
        let side: Double = sideStepsOnSecondSwipe && swipes >= 2 ? 50 : 0
        let passed = skipsRows && swipes > 0
        let top: Double = leavesContainer ? 200 : 0
        var elements = [
            ElementInfo(ref: 1, type: "scrollView", identifier: "list", label: nil, value: nil,
                       placeholder: nil, enabled: true,
                       frame: FTRect(x: 0, y: top, width: 400, height: leavesContainer ? 400 : 800), depth: 0, scrollable: true),
            ElementInfo(ref: 2, type: "button", identifier: passed ? "row_11" : "row_01", label: nil, value: nil,
                       placeholder: nil, enabled: true,
                       frame: FTRect(x: 16 + side, y: top + 40 + offset, width: 368, height: 56), depth: 1),
            ElementInfo(ref: 3, type: "button", identifier: passed ? "row_12" : "row_02", label: nil, value: nil,
                       placeholder: nil, enabled: true,
                       frame: FTRect(x: 16 + side, y: top + 120 + offset, width: 368, height: 56), depth: 1),
            ElementInfo(ref: 4, type: "button", identifier: "row_ghost", label: nil, value: nil,
                       placeholder: nil, enabled: true,
                       frame: FTRect(x: 16, y: -1000, width: 368, height: 56), depth: 1)
        ]
        if drags > 0 {
            elements.append(ElementInfo(ref: 5, type: "button", identifier: "row_target", label: nil,
                                        value: nil, placeholder: nil, enabled: true,
                                        frame: FTRect(x: 16, y: 400, width: 368, height: 56), depth: 1))
        }
        return SnapshotResponse(sessionBundleID: nil, screen: screen, elements: elements, truncatedCount: 0)
    }
}

/// 全幅(横に抜けられない)の対象を、送り1本で行を丸ごと入れ替えて通り過ぎ、逆走査のドラッグで拾う偽ドライバ。ドラッグの引数を全部記録する
private final class FullWidthSwipedPastDriver: AppDriver {
    private let screen: FTRect
    private var swipes = 0
    private var drags = 0
    private(set) var dragsLog: [(fromY: Double, toY: Double, durationSeconds: Double)] = []

    init(screen: FTRect) { self.screen = screen }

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
    func swipe(_ direction: FTSwipeDirection) async throws { swipes += 1 }
    func drag(fromX: Double, fromY: Double, toX: Double, toY: Double,
              pressSeconds: Double, durationSeconds: Double) async throws {
        drags += 1
        dragsLog.append((fromY, toY, durationSeconds))
    }

    func snapshot() async throws -> SnapshotResponse {
        let passed = swipes > 0
        func row(_ ref: Int, _ id: String, _ y: Double) -> ElementInfo {
            ElementInfo(ref: ref, type: "button", identifier: id, label: nil, value: nil, placeholder: nil,
                        enabled: true, frame: FTRect(x: 0, y: y, width: 402, height: 56), depth: 1)
        }
        var elements = [
            ElementInfo(ref: 1, type: "scrollView", identifier: "list", label: nil, value: nil, placeholder: nil,
                        enabled: true, frame: FTRect(x: 0, y: 0, width: 402, height: 874), depth: 0, scrollable: true),
            row(2, passed ? "row_11" : "row_01", 40), row(3, passed ? "row_12" : "row_02", 120),
            ElementInfo(ref: 4, type: "button", identifier: "row_ghost", label: nil, value: nil, placeholder: nil,
                        enabled: true, frame: FTRect(x: 0, y: -1000, width: 402, height: 56), depth: 1),
        ]
        if drags > 0 { elements.append(row(5, "row_target", 400)) }
        return SnapshotResponse(sessionBundleID: nil, screen: screen, elements: elements, truncatedCount: 0)
    }
}
