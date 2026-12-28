// スクロール探索の到達の判定(描かれていない対象・推定した Web の枠の端)と、払い・空打ちの形(低い枠・値の部品・縮んだ枠)

import XCTest
@testable import FTCore

final class ScrollArrivalAndStrokeTests: XCTestCase {
    private let screen = FTRect(x: 0, y: 0, width: 400, height: 800)

    private func el(_ ref: Int, _ type: String, _ id: String?, _ frame: FTRect, depth: Int = 1, scrollable: Bool? = nil,
                    web: Bool? = nil, scrollActions: [String]? = nil, visible: FTRect? = nil) -> ElementInfo {
        ElementInfo(ref: ref, type: type, identifier: id, label: nil, value: nil, placeholder: nil, enabled: true,
                    frame: frame, depth: depth, web: web, scrollable: scrollable, scrollActions: scrollActions,
                    visibleFrame: visible)
    }

    private func make(_ trees: [[ElementInfo]], framework: AppUIFramework = .uikit, android: Bool = false,
                      releasesScrollTouch: Bool = false) -> (StepExecutor, FakeAppDriver) {
        let driver = FakeAppDriver(name: "p", log: CallLog(), snapshotElements: trees)
        return (StepExecutor(driver: driver, releasesScrollTouch: releasesScrollTouch, isAndroid: android,
                             tunables: RunTunables(), uiFramework: framework), driver)
    }

    // MARK: - 描かれていない対象

    private var clippedAway: [ElementInfo] {
        [el(1, "button", "target", FTRect(x: 16, y: 612, width: 100, height: 48), visible: FTRect(x: 16, y: 612, width: 0, height: 0))]
    }

    private let searchStep = FlowStep(action: "scrollTo", locator: FlowLocator(id: "target"), direction: "up", timeout: 0, maxSwipes: 1)

    func testElementReportedAsNotDrawnIsNotFound() async {
        let (executor, driver) = make([clippedAway])
        driver.hitTestQueryByID = ["target": .hittable(false)]
        var tap = searchStep
        tap.action = "tap"
        let outcome = await executor.execute(tap)
        XCTAssertFalse(outcome.status.isSuccess, "\(outcome.status)")
        XCTAssertFalse(driver.swipeDirections.isEmpty, "送らずに終わった")
    }

    func testHittableOrUndeclaredElementIsFoundWithoutSwiping() async {
        for (answer, tree) in [(HitTestAnswer.hittable(true), clippedAway), (.unavailable, clippedAway),
                               (.hittable(false), [el(1, "button", "target", FTRect(x: 16, y: 400, width: 100, height: 48))])] {
            let (executor, driver) = make([tree])
            driver.hitTestQueryByID = ["target": answer]
            let outcome = await executor.execute(searchStep)
            XCTAssertTrue(outcome.status.isSuccess, "\(outcome.status)")
            XCTAssertTrue(driver.swipeDirections.isEmpty)
        }
    }

    /// 触らない手(`scrollTo`)は、切り取らない親の外に描かれた対象も同じ申告になるので退けない
    func testScrollToAcceptsAnElementReportedAsNotDrawn() async {
        let (executor, driver) = make([clippedAway])
        driver.hitTestQueryByID = ["target": .hittable(false)]
        let outcome = await executor.execute(searchStep)
        XCTAssertTrue(outcome.status.isSuccess, "\(outcome.status)")
    }

    /// 触らない検証(`exist`)も退けない
    func testExistAcceptsAnElementReportedAsNotDrawn() async {
        let (executor, driver) = make([clippedAway])
        driver.hitTestQueryByID = ["target": .hittable(false)]
        let outcome = await executor.execute(FlowStep(assert: "exists", locator: FlowLocator(id: "target"), direction: "up",
                                                      timeout: 0, maxSwipes: 1, occlusionGuard: false))
        XCTAssertTrue(outcome.status.isSuccess, "\(outcome.status)")
        XCTAssertTrue(driver.swipeDirections.isEmpty, "見えている対象を通り過ぎて送った")
    }

    /// `notExist` は木に居る対象を外さない(外すと、送った先に居ないことで「無い」の緑になる)
    func testNotExistStillSeesTheElement() async {
        let (executor, driver) = make([clippedAway, [el(2, "button", "other", FTRect(x: 16, y: 400, width: 100, height: 48))]])
        driver.advancesOnSends = true
        driver.hitTestQueryByID = ["target": .hittable(false)]
        let outcome = await executor.execute(FlowStep(assert: "notExists", locator: FlowLocator(id: "target"),
                                                      direction: "up", timeout: 0, maxSwipes: 1))
        XCTAssertFalse(outcome.status.isSuccess, "\(outcome.status)")
    }

    // MARK: - 推定した Web の枠の端

    private let box = FTRect(x: 50, y: 300, width: 300, height: 200)

    private func webTree(_ prefix: String) -> [ElementInfo] {
        [el(1, "webView", nil, screen, depth: 0, scrollable: true, web: true),
         el(2, "other", nil, box, depth: 1, scrollable: true, web: true, scrollActions: ["backward"])]
            + (0..<3).map { el(3 + $0, "staticText", "\(prefix)\($0)", FTRect(x: 60, y: 320 + Double($0) * 50, width: 200, height: 40),
                              depth: 2, web: true) }
    }

    func testInferredFrameAtItsEndStillSwipes() async {
        let (executor, driver) = make([webTree("a"), webTree("b")])
        driver.advancesOnSends = true
        _ = await executor.execute(FlowStep(action: "scrollTo", locator: FlowLocator(id: "missing"), direction: "up",
                                            timeout: 0, maxSwipes: 3))
        XCTAssertGreaterThanOrEqual(driver.swipeDirections.count, 2)
    }

    func testNamedFrameAtItsEndSendsNothing() async {
        let (executor, driver) = make([webTree("a")])
        var step = FlowStep(action: "scrollTo", locator: FlowLocator(id: "missing"), direction: "up", timeout: 0, maxSwipes: 3)
        step.scrollFrameRect = box
        _ = await executor.execute(step)
        XCTAssertTrue(driver.swipeDirections.isEmpty)
    }

    // MARK: - Flutter の低い名指しの枠

    private func path(height: Double, framework: AppUIFramework) -> (FTSwipePath?, ScrollFrameNoRoom?) {
        let tree = [el(1, "scrollView", "rows", FTRect(x: 0, y: 200, width: 400, height: height), scrollable: true)]
        let (executor, _) = make([tree], framework: framework)
        let step = FlowStep(action: "scroll", direction: "up", scrollFrame: FlowLocator(id: "rows"))
        executor.namedScrollFrameThisStep = NamedScrollFrame(step)
        let made = executor.scrollPath(step: step, intent: .search,
                                       in: SnapshotResponse(sessionBundleID: nil, screen: screen, elements: tree, truncatedCount: 0))
        return (made, executor.scrollFrameNoRoomThisStep)
    }

    func testFlutterFrameShorterThanTheTouchSlopHasNoRoom() {
        let low = path(height: 22, framework: .flutter)
        XCTAssertNil(low.0)
        XCTAssertNotNil(low.1)
        XCTAssertNotNil(path(height: 22, framework: .uikit).0)
        XCTAssertNotNil(path(height: 100, framework: .flutter).0)
        XCTAssertEqual(ScrollGeometry.flutterTouchSlopPt, 18)
    }

    // MARK: - 値の部品の上から横に引かない

    private let toggle = FTRect(x: 44, y: 92, width: 60, height: 48)

    func testEmptyDragStartsOutsideTheSwitch() throws {
        let tree = [el(1, "switch", "sw", toggle)]
        let stroke = try XCTUnwrap(EmptyDragGeometry.emptyDragStroke(of: tree[0], x: toggle.centerX, y: toggle.centerY,
                                                                     searching: "down", in: tree, screen: screen))
        XCTAssertFalse(toggle.containsClosed(x: stroke.from.x, y: stroke.from.y), "\(stroke)")
        XCTAssertEqual(stroke.from.y, stroke.to.y)
    }

    /// ボタンの中の文字を対象にした空打ちは、文字ではなくボタンの外で離す(中で離すとボタンのクリックが成立する)
    func testEmptyDragOnATextLeavesTheButtonHoldingIt() throws {
        let button = FTRect(x: 322, y: 346, width: 80, height: 48)
        var text = el(2, "staticText", "削除", FTRect(x: 348, y: 360, width: 26, height: 20))
        text.depth = 1
        var holder = el(1, "button", "削除", button)
        holder.depth = 0
        let tree = [holder, text]
        let subject = EmptyDragGeometry.pressableToLeave(text, in: tree)
        XCTAssertEqual(subject.ref, 1)
        let wide = FTRect(x: 0, y: 0, width: 402, height: 874)
        let stroke = try XCTUnwrap(EmptyDragGeometry.emptyDragStroke(of: subject, x: 361, y: 370, searching: nil, in: tree, screen: wide))
        XCTAssertFalse(button.containsClosed(x: stroke.to.x, y: stroke.to.y), "\(stroke)")
        XCTAssertEqual(EmptyDragGeometry.pressableToLeave(text, in: [text]).ref, 2)
        let source = try? String(contentsOfFile: URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("Sources/FTCore/StepExecutor+Actions.swift").path, encoding: .utf8)
        XCTAssertEqual(source?.components(separatedBy: "emptyDragStroke(of: EmptyDragGeometry.pressableToLeave(target").count, 3)
    }

    func testEmptyDragOnAButtonKeepsItsStart() throws {
        let tree = [el(1, "button", "b", toggle)]
        let stroke = try XCTUnwrap(EmptyDragGeometry.emptyDragStroke(of: tree[0], x: toggle.centerX, y: toggle.centerY,
                                                                     searching: "down", in: tree, screen: screen))
        XCTAssertEqual(stroke.from.x, toggle.centerX)
    }

    /// 横に始点を置けない(全幅の値の部品)なら縦に抜く
    func testFullWidthSliderIsDraggedAlongTheOtherAxis() throws {
        // 左右に少し余白のある幅 = 横の抜き先はあるが、部品の外に始点を置けない
        let tree = [el(1, "slider", "s", FTRect(x: 16, y: 300, width: 368, height: 48))]
        for (finger, sign) in [("up", -1.0), ("down", 1.0)] {
            let stroke = try XCTUnwrap(EmptyDragGeometry.emptyDragStroke(of: tree[0], x: 200, y: 324,
                                                                         searching: finger, in: tree, screen: screen))
            XCTAssertEqual(stroke.from.x, stroke.to.x)
            XCTAssertGreaterThan((stroke.to.y - stroke.from.y) * sign, 0, "探索の指の向きへ抜く: \(finger) \(stroke)")
        }
    }

    /// 押せる行の右端のスイッチ: 部品の外でも両端が行の中なら行を押すので、縦に抜く
    func testSwitchInsideAPressableRowIsDraggedAlongTheOtherAxis() throws {
        let tree = [el(1, "button", "row", FTRect(x: 0, y: 290, width: 400, height: 68)),
                    el(2, "switch", "sw", FTRect(x: 330, y: 300, width: 60, height: 48))]
        let stroke = try XCTUnwrap(EmptyDragGeometry.emptyDragStroke(of: tree[1], x: 360, y: 324,
                                                                     searching: "up", in: tree, screen: screen))
        XCTAssertEqual(stroke.from.x, stroke.to.x, "\(stroke)")
        XCTAssertLessThan(stroke.to.y, stroke.from.y)
    }

    func testSettleAfterFindDoesNotDragFromTheSwitch() async throws {
        let tree = [el(1, "switch", "sw", toggle)]
        let (executor, driver) = make([tree], framework: .flutter, releasesScrollTouch: true)
        var phase = StepExecutor.PhaseAccumulator()
        _ = try await executor.settleAfterFind(
            step: FlowStep(action: "scrollTo", locator: FlowLocator(id: "sw"), direction: "down"), element: tree[0],
            snapshot: SnapshotResponse(sessionBundleID: nil, screen: screen, elements: tree, truncatedCount: 0),
            afterInertialMove: true, returnsDrift: false, phase: &phase)
        let drag = try XCTUnwrap(driver.dragCalls.first)
        XCTAssertFalse(toggle.containsClosed(x: drag.fromX, y: drag.fromY), "\(drag)")
    }

    // MARK: - 縮んだ枠の注記

    private func rows(_ height: Double) -> [ElementInfo] {
        [el(1, "scrollView", "rows", FTRect(x: 0, y: 800 - height, width: 400, height: height), scrollable: true)]
    }

    func testScrollThatCollapsesTheNamedFrameSaysSo() async {
        for action in ["scroll", "scrollToEdge"] {
            for (after, noted) in [(100.0, true), (500.0, false)] {
                let (executor, driver) = make([rows(600), rows(after)])
                driver.advancesOnSends = true
                let outcome = await executor.execute(FlowStep(action: action, direction: "down", maxSwipes: 3,
                                                              scrollFrame: FlowLocator(id: "rows")))
                XCTAssertTrue(outcome.status.isSuccess, "\(outcome.status)")
                XCTAssertEqual(outcome.driverFallback?.contains("long before the swipes") == true, noted,
                               "\(action) \(after): \(outcome.driverFallback ?? "")")
            }
        }
    }
}
