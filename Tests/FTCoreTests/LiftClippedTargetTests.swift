// 「容器の縁に切られた対象は、送っても y が変わらず height だけ伸びる」形の固定
// (liftCoveredTarget が y だけを見て 1 回で諦めていたバグ)。貼り付く見出しの下に潜った行を
// 1 回送ると、まず高さだけが伸びて(まだ見出しの下)、もう 1 回送って初めて見出しの外へ出る
// 実測(RN Android)を再現する。
import XCTest
@testable import FTCore

/// ドラッグの**実行回数**でスナップショットを進める最小 AppDriver スタブ。snapshot() の呼び出し
/// 回数では駄目 —— liftCoveredTarget は解決・診断のために何度も撮り直すので、実際に送った回数
/// (drag call count)だけを進行の目印にしないと「1 回送った後の絵」を狙って返せない
final class DragCountedDriver: AppDriver {
    private let statesByDragCount: [[ElementInfo]]
    private let screen: FTRect
    private(set) var dragCallCount = 0
    private(set) var tapRefs: [Int] = []
    /// tap(ref:) が撃った時点の対象の中心(ブリッジが ref を frame の中心へ解決する挙動の模写)
    private(set) var lastTapCentre: (x: Double, y: Double)?

    init(screen: FTRect, statesByDragCount: [[ElementInfo]]) {
        self.screen = screen
        self.statesByDragCount = statesByDragCount
    }

    private var currentElements: [ElementInfo] {
        statesByDragCount[min(dragCallCount, statesByDragCount.count - 1)]
    }

    func status() async throws -> StatusResponse {
        StatusResponse(ready: true, device: "stub", osVersion: "-", sessionBundleID: nil)
    }
    func install(packagePath: String) async throws -> String? { nil }
    func uninstall(bundleID: String) async throws {}
    func isAppForeground(bundleID: String) async throws -> Bool { true }
    func launch(bundleID: String) async throws {}

    func snapshot() async throws -> SnapshotResponse {
        SnapshotResponse(sessionBundleID: nil, screen: screen, elements: currentElements,
                         truncatedCount: 0, keyboardShown: nil, keyboardFrame: nil,
                         overlayWindowFrames: nil)
    }

    func tap(ref: Int) async throws {
        tapRefs.append(ref)
        if let element = currentElements.first(where: { $0.ref == ref }) {
            lastTapCentre = (element.frame.centerX, element.frame.centerY)
        }
    }

    func tap(x: Double, y: Double) async throws { lastTapCentre = (x, y) }
    func type(ref: Int?, text: String) async throws {}
    func swipe(_ direction: FTSwipeDirection) async throws {}
    func press(ref: Int, duration: Double) async throws {}
    func screenshot() async throws -> Data { Data() }
    func terminate() async throws {}

    func drag(fromX: Double, fromY: Double, toX: Double, toY: Double,
              pressSeconds: Double, durationSeconds: Double) async throws {
        dragCallCount += 1
    }
}

/// 塗り順のある木(`PaintOrder.isReal`)として Android のフレームワークを `.androidView` で渡す。
final class LiftClippedTargetTests: XCTestCase {

    private let screen = FTRect(x: 0, y: 0, width: 1080, height: 2424)
    private let container = FTRect(x: 42, y: 403, width: 996, height: 1979)

    private let clippedByTop = FTRect(x: 84, y: 403, width: 912, height: 40)
    /// 1 回送った直後: y は容器の縁(見出しの下端)に張り付いたまま、高さだけ伸びる。
    /// 中心 (457) はまだ見出し (403..499) の下
    private let heightGrownStillCovered = FTRect(x: 84, y: 403, width: 912, height: 109)
    /// 2 回送って初めて見出しの外(下端 499)へ出る
    private let liftedClear = FTRect(x: 84, y: 520, width: 912, height: 116)

    /// scrollView(容器)・貼り付く見出し・行3件。**見出しの ref は行より大きくする**
    /// (`PaintOrder.drawnAbove` は z が無ければ ref の大小で塗り順を決める。実測の RN Android の
    /// witness でも見出しは行より後に塗られる = ref が大きい)
    private func scene(rowFrame: FTRect, rowRef: Int = 10, declared: Bool = true, headerRef: Int = 99) -> [ElementInfo] {
        let scrollView = ElementInfo(ref: 1, type: declared ? "scrollView" : "other", identifier: nil, label: nil,
                                     value: nil, placeholder: nil, enabled: true,
                                     frame: container, depth: 1, scrollable: declared ? true : nil)
        let header = ElementInfo(ref: headerRef, type: "staticText", identifier: "hdr_B", label: "セクション B",
                                 value: nil, placeholder: nil, enabled: true,
                                 frame: FTRect(x: 42, y: 403, width: 996, height: 96), depth: 2)
        let row1 = ElementInfo(ref: rowRef, type: "button", identifier: "row_s_B1", label: "行 B1",
                               value: nil, placeholder: nil, enabled: true, frame: rowFrame, depth: 2)
        let row2 = ElementInfo(ref: 11, type: "button", identifier: "row_s_B2", label: "行 B2",
                               value: nil, placeholder: nil, enabled: true,
                               frame: FTRect(x: 84, y: 600, width: 912, height: 80), depth: 2)
        let row3 = ElementInfo(ref: 12, type: "button", identifier: "row_s_B3", label: "行 B3",
                               value: nil, placeholder: nil, enabled: true,
                               frame: FTRect(x: 84, y: 690, width: 912, height: 80), depth: 2)
        return [scrollView, header, row1, row2, row3]
    }

    /// 1 回目は高さだけが変わる → y だけの比較なら「動いていない」と誤って諦めていたはずの形。
    /// 2 回目で見出しの外に出て初めて撃つ
    func testSecondLiftRunsWhenOnlyTheHeightChanged() async throws {
        let driver = DragCountedDriver(screen: screen, statesByDragCount: [
            scene(rowFrame: clippedByTop),
            scene(rowFrame: heightGrownStillCovered),
            scene(rowFrame: liftedClear),
        ])
        let executor = StepExecutor(driver: driver, isAndroid: true, tunables: RunTunables(), uiFramework: .androidView)

        let outcome = await executor.execute(FlowStep(action: "tap", locator: FlowLocator(id: "row_s_B1")))

        guard case .passed = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertGreaterThanOrEqual(driver.dragCallCount, 2,
                                    "高さだけ変わった1回目で諦めてはいけない")
        XCTAssertTrue(outcome.driverFallback?.contains(
            "scrolled the container to bring the target out from under") == true,
            outcome.driverFallback ?? "(注記なし)")
        XCTAssertGreaterThan(driver.lastTapCentre?.y ?? 0, 499,
                             "見出しの下端(499)より下を撃つはず")
    }

    /// 覆いの下から持ち上げた寄せを、次のステップの失敗文の材料に残す(上の見出しの下から出す = 指は下へ。寄せの前の木は最初の1回のもの)
    func testLiftIsRecordedAsAContainerNudge() async throws {
        let driver = DragCountedDriver(screen: screen, statesByDragCount: [
            scene(rowFrame: clippedByTop),
            scene(rowFrame: heightGrownStillCovered),
            scene(rowFrame: liftedClear),
        ])
        let executor = StepExecutor(driver: driver, isAndroid: true, tunables: RunTunables(), uiFramework: .androidView)

        _ = await executor.execute(FlowStep(action: "tap", locator: FlowLocator(id: "row_s_B1")))

        let nudge = try XCTUnwrap(executor.nudgeThisStep, "持ち上げたのに記録していない")
        XCTAssertEqual(nudge.finger, .down)
        XCTAssertEqual(nudge.treeBefore.first { $0.identifier == "row_s_B1" }?.frame, clippedByTop, "寄せの前の木が最初の1回のものでない")
    }

    /// 判定の足跡(StepTrace): 送るたびに「何を覆いと見たか・撮り直した木で再判定した結果」が残る
    func testLiftLeavesAKeyboardCoverLiftTraceForEachPass() async throws {
        let driver = DragCountedDriver(screen: screen, statesByDragCount: [
            scene(rowFrame: clippedByTop),
            scene(rowFrame: heightGrownStillCovered),
            scene(rowFrame: liftedClear),
        ])
        let executor = StepExecutor(driver: driver, isAndroid: true, tunables: RunTunables(), uiFramework: .androidView)

        let outcome = await executor.execute(FlowStep(action: "tap", locator: FlowLocator(id: "row_s_B1")))

        let lifts = outcome.trace.filter { $0.stage == StepTraceStage.keyboardCoverLift.rawValue }
        XCTAssertEqual(lifts.map { $0.facts["outcome"] }, ["retaken-still-covered", "retaken-clear"])
        XCTAssertEqual(lifts.map { $0.facts["pass"] }, ["0", "1"])
        XCTAssertTrue(["overlay", "pinned-band"].contains(lifts.first?.facts["coverKind"] ?? ""),
                      "覆いの経路が記録されていない: \(lifts.first?.facts ?? [:])")
        XCTAssertEqual(lifts.first?.facts["cover"], "#hdr_B")
        XCTAssertEqual(lifts.first?.facts["target"], "#row_s_B1")
        XCTAssertEqual(lifts.last?.facts["stillCovered"], "false")
        XCTAssertEqual(lifts.last?.facts["movedFrame"], "84,520 912x116")
    }

    /// **送って撮り直しても外れなければ、撃つ前の木の ref では撃たない**。ブリッジは撮り直しで ref を振り直す
    /// (in-app は最後の /snapshot の表しか持たない)ので、撃つ前の木の ref は表に無ければ 404、
    /// 有れば別の要素を指す(E2EY-iOS の OTP の箱で 404 が 3/3 再現)。外れなかった対象は覆われていない部分を押すか、
    /// 床に届かなければ撃たない
    func testShootsTheRefFromTheRetakenTreeWhenStillCovered() async throws {
        let driver = DragCountedDriver(screen: screen, statesByDragCount: [
            scene(rowFrame: clippedByTop, rowRef: 10),
            scene(rowFrame: clippedByTop, rowRef: 20),
        ])
        let executor = StepExecutor(driver: driver, isAndroid: true, tunables: RunTunables(), uiFramework: .androidView)

        let outcome = await executor.execute(FlowStep(action: "tap", locator: FlowLocator(id: "row_s_B1")))

        XCTAssertEqual(driver.dragCallCount, 1)
        XCTAssertFalse(driver.tapRefs.contains(10), "撃つ前の木の ref(10)で撃ってはいけない: \(driver.tapRefs)")
        if case .failed(let message) = outcome.status {
            XCTAssertTrue(message.contains("nothing was touched"), message)
            XCTAssertEqual(driver.tapRefs, [], "断ったのに撃った")
        }
    }

    /// 送った後の木で対象を引き当てられなければ、撃つ前の ref で撃たずに失敗する
    func testDoesNotShootWhenTheTargetIsGoneAfterTheLift() async throws {
        let gone = scene(rowFrame: clippedByTop).filter { $0.identifier != "row_s_B1" }
        let driver = DragCountedDriver(screen: screen, statesByDragCount: [
            scene(rowFrame: clippedByTop), gone,
        ])
        let executor = StepExecutor(driver: driver, isAndroid: true, tunables: RunTunables(), uiFramework: .androidView)

        let outcome = await executor.execute(FlowStep(action: "tap", locator: FlowLocator(id: "row_s_B1")))

        guard case .failed(let message) = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertTrue(message.contains("could not be found on the screen afterwards"), message)
        XCTAssertEqual(driver.tapRefs, [], "見失ったら撃たない")
    }

    /// 送っても本当に何も動かない(y も height も不変)なら 1 回で諦める。中心は覆われたままなので覆いの名前を言う
    /// (覆われていない部分が床に届かなければ撃たずに失敗)
    func testGivesUpWhenNothingMoves() async throws {
        let driver = DragCountedDriver(screen: screen,
                                       statesByDragCount: [scene(rowFrame: clippedByTop)])
        let executor = StepExecutor(driver: driver, isAndroid: true, tunables: RunTunables(), uiFramework: .androidView)

        let outcome = await executor.execute(FlowStep(action: "tap", locator: FlowLocator(id: "row_s_B1")))

        XCTAssertEqual(driver.dragCallCount, 1, "動かないなら1回で諦めるはず(撃ち続けない)")
        let said: String
        switch outcome.status {
        case .failed(let message): said = message
        default: said = outcome.driverFallback ?? ""
        }
        XCTAssertTrue(said.contains("covered by") || said.contains("not covered by"), said)
    }

    /// 塗り順の無い木(フレームワーク不明の Android)では覆いを外す送りをしない: 同じ形でも一覧を送らず中心を撃つ
    func testDoesNotLiftWhenPaintOrderIsUnknown() async throws {
        let driver = DragCountedDriver(screen: screen, statesByDragCount: [scene(rowFrame: clippedByTop)])
        let executor = StepExecutor(driver: driver, isAndroid: true, tunables: RunTunables())

        _ = await executor.execute(FlowStep(action: "tap", locator: FlowLocator(id: "row_s_B1")))

        XCTAssertEqual(driver.dragCallCount, 0, "手前の推測で一覧を送った")
        XCTAssertEqual(driver.tapRefs, [10], "中心を撃つ")
    }

    /// 貼り付く見出しを外す送りは、送れると申告された容器の中だけ。見出しは木の並びで奥(ref が行より小さい = 覆いの判定は拾わない)。申告の無い推定の容器(ドロワーの DrawerLayout)では
    /// ドロワーの見出しを帯と読み、動かない容器の上でドラッグを撃った
    func testPinnedBandLiftNeedsADeclaredScroller() async throws {
        let declared = DragCountedDriver(screen: screen, statesByDragCount: [
            scene(rowFrame: clippedByTop, headerRef: 5), scene(rowFrame: liftedClear, headerRef: 5),
        ])
        let declaredRun = StepExecutor(driver: declared, isAndroid: true, tunables: RunTunables(), uiFramework: .androidView)
        let lifted = await declaredRun.execute(FlowStep(action: "tap", locator: FlowLocator(id: "row_s_B1")))
        XCTAssertEqual(lifted.trace.first { $0.stage == StepTraceStage.keyboardCoverLift.rawValue }?.facts["coverKind"], "pinned-band",
                       "申告のある一覧では見出しの帯として外す")

        let undeclared = DragCountedDriver(screen: screen, statesByDragCount: [
            scene(rowFrame: clippedByTop, declared: false, headerRef: 5), scene(rowFrame: liftedClear, declared: false, headerRef: 5),
        ])
        let undeclaredRun = StepExecutor(driver: undeclared, isAndroid: true, tunables: RunTunables(), uiFramework: .androidView)
        let outcome = await undeclaredRun.execute(FlowStep(action: "tap", locator: FlowLocator(id: "row_s_B1")))
        XCTAssertFalse(outcome.trace.contains { $0.stage == StepTraceStage.keyboardCoverLift.rawValue && $0.facts["coverKind"] == "pinned-band" },
                       "申告の無い容器で見出しの帯と読んで送った")
        XCTAssertEqual(undeclared.dragCallCount, 0, "申告の無い容器でドラッグを撃った")
    }
}
