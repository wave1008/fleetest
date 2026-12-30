// 手前の別ウィンドウに覆われた要素を、XCUITest の木から見つけ直して押さない(XCUITest は覆われた要素も押せると答える)。
// 材料は in-app の申告(`FrontWindowCover.elements`)だけで、ウィンドウの枠だけでは断らない

import XCTest
@testable import FTCore

final class FrontWindowCoverMatchTests: XCTestCase {
    private static let banner = FTRect(x: 0, y: 0, width: 400, height: 350)

    private static func target(id: String? = "btn_back", label: String? = "戻る", type: String = "button", y: Double = 100) -> ElementInfo {
        ElementInfo(ref: 5, type: type, identifier: id, label: label, value: nil, placeholder: nil, enabled: true,
                    frame: FTRect(x: 20, y: y, width: 200, height: 40), depth: 1)
    }
    private static func dropped(id: String? = "btn_back", label: String? = "戻る", type: String = "button", y: Double = 100) -> FrontWindowCover {
        FrontWindowCover(droppedCount: 1, frames: [banner], elements: [
            .init(type: type, identifier: id, label: label, frame: FTRect(x: 20, y: y, width: 200, height: 40))])
    }
    private static func covered(_ target: ElementInfo, by cover: FrontWindowCover?, at point: (x: Double, y: Double)? = nil) -> Bool {
        var page = SnapshotResponse(sessionBundleID: nil, screen: FTRect(x: 0, y: 0, width: 400, height: 800), elements: [], truncatedCount: 0)
        page.coveredByFrontWindow = cover
        return FrontWindowCoverMatch.isCovered(target, page: page, pressPoint: point)
    }

    func testTheSameElementIsMatchedByNameOrByShapeWhenUnnamed() {
        XCTAssertTrue(Self.covered(Self.target(), by: Self.dropped()))
        XCTAssertTrue(Self.covered(Self.target(id: nil), by: Self.dropped(type: "other")), "名前が合えば型は問わない")
        XCTAssertTrue(Self.covered(Self.target(id: nil, label: nil), by: Self.dropped(id: nil, label: nil)))
        XCTAssertFalse(Self.covered(Self.target(id: nil, label: nil), by: Self.dropped(id: nil, label: nil, type: "image")))
        XCTAssertFalse(Self.covered(Self.target(id: "a", label: "a"), by: Self.dropped(id: "b", label: "b")), "別の名前")
        XCTAssertFalse(Self.covered(Self.target(y: 200), by: Self.dropped()), "同じ名前の別の行")
    }

    /// 枠だけでは断らない(素通しの全画面のウィンドウ)・手前のウィンドウの中の要素は対象外
    func testTheWindowFrameAloneIsNotACover() {
        XCTAssertFalse(Self.covered(Self.target(), by: FrontWindowCover(droppedCount: 3, frames: [Self.banner])))
        XCTAssertFalse(Self.covered(Self.target(), by: nil))
        var inFront = Self.target()
        inFront.inOverlayWindow = true
        XCTAssertFalse(Self.covered(inFront, by: Self.dropped()))
    }

    func testAPointOutsideTheWindowMayBePressed() {
        XCTAssertTrue(Self.covered(Self.target(), by: Self.dropped(), at: (30, 110)))
        XCTAssertFalse(Self.covered(Self.target(), by: Self.dropped(), at: (30, 360)))
    }

    /// 素通しの全画面のウィンドウにカードだけが載る形: ウィンドウの枠では決めず、アプリの当たり判定に聞く
    func testThePressPointIsAskedWhenTheWindowFrameSaysNothing() async {
        var page = SnapshotResponse(sessionBundleID: nil, screen: FTRect(x: 0, y: 0, width: 400, height: 800),
                                    elements: [Self.target(id: "row", label: "行", y: 500)], truncatedCount: 0)
        page.coveredByFrontWindow = FrontWindowCover(droppedCount: 1, frames: [page.screen], elements: Self.dropped().elements)
        // 答え: 中心(x=120)は手前が受ける・点(x=30)は `atPoint`
        func covered(centre: [Int]?, atPoint: [Int]?) async -> Bool {
            await FrontWindowCoverMatch.pointIsCovered(Self.target(), point: (30, 110), page: page) { x, _, _ in
                TouchLandsResponse(receiver: "UIView", lands: [], unresolved: [], behindWindow: x == 30 ? atPoint : centre)
            }
        }
        let open = await covered(centre: [5], atPoint: nil), under = await covered(centre: [5], atPoint: [5])
        let unknown = await covered(centre: nil, atPoint: nil)
        XCTAssertFalse(open, "カードの脇の点は裏へ届く")
        XCTAssertTrue(under)
        XCTAssertTrue(unknown, "中心でも裏と言えない ref では、点の答えから言えない")
        let silent = await FrontWindowCoverMatch.pointIsCovered(Self.target(), point: (30, 110), page: page) { _, _, _ in nil }
        XCTAssertTrue(silent)
    }

    /// 触る操作はどれも、覆われた要素を XCUITest の木から採らない。覆われていなければ従来どおり採る
    func testNoTouchActsOnACoveredElement() async {
        func run(_ step: FlowStep, cover: FrontWindowCover?) async -> (StepOutcome, [String]) {
            let log = CallLog()
            // 要素0個の木は読み直しの経路に入るので、関係の無い行を1つ置く
            let inApp = FakeAppDriver(name: "primary", log: log, snapshotElements: [[Self.target(id: "row", label: "行", y: 500)]])
            inApp.coveredByFrontWindow = cover
            let xcuitest = FakeAppDriver(name: "xcuitest", log: log, snapshotElements: [[Self.target(type: "textField")]])
            xcuitest.appForeground = true
            xcuitest.hitTestAnswer = .hittable(true)
            let executor = StepExecutor(driver: inApp, typeDriver: xcuitest, occlusionOCRMode: .off, isAndroid: false,
                                        tunables: RunTunables(), uiFramework: .uikit)
            executor.launchedBundleID = "com.example.windows"
            return (await executor.execute(step), log.entries)
        }
        let locator = FlowLocator(id: "btn_back")
        let steps = [FlowStep(action: "tap", locator: locator, timeout: 0.2), FlowStep(action: "tap", locator: locator, timeout: 0.2, duration: 1),
                     FlowStep(action: "doubleTap", locator: locator, timeout: 0.2),
                     FlowStep(action: "swipeBy", locator: locator, timeout: 0.2, dxRatio: 0, dyRatio: -0.2),
                     FlowStep(action: "type", locator: locator, text: "a", timeout: 0.2), FlowStep(action: "clearInput", locator: locator, timeout: 0.2)]
        for step in steps {
            let (outcome, log) = await run(step, cover: Self.dropped())
            let name = step.action ?? "?"
            guard case .failed(let message) = outcome.status else { XCTFail("\(name): \(outcome.status)"); continue }
            XCTAssertTrue(message.contains("in front of the app"), "\(name): \(message)")
            XCTAssertTrue(outcome.notes.contains(.xcuitestTreeUnverified), "\(name): \(outcome.notes)")
            XCTAssertFalse(outcome.notes.contains(.actedViaXCUITestTree), "\(name): \(log)")
        }
        let (taken, log) = await run(steps[0], cover: FrontWindowCover(droppedCount: 3, frames: [Self.banner]))
        XCTAssertTrue(taken.notes.contains(.actedViaXCUITestTree), "\(taken.status) \(log)")
    }

    // MARK: 送りの探索の後の照会(`tapViaXCUITestTreeAfterSearchMiss`)

    private func tapAfterSearch(cover: FrontWindowCover? = nil, frame: FTRect = FTRect(x: 20, y: 100, width: 200, height: 40),
                                point: (x: Double, y: Double)? = nil) async -> (StepOutcome, FakeAppDriver) {
        let row = ElementInfo(ref: 1, type: "clickable", identifier: "row", label: "行", value: nil, placeholder: nil, enabled: true,
                              frame: FTRect(x: 0, y: 500, width: 400, height: 60), depth: 1)
        var target = Self.target()
        target.frame = frame
        let inApp = FakeAppDriver(name: "primary", log: CallLog(), snapshotElements: [[row]])
        inApp.coveredByFrontWindow = cover
        let xcuitest = FakeAppDriver(name: "xcuitest", log: CallLog(), snapshotElements: [[row, target]])
        xcuitest.appForeground = true
        xcuitest.hitTestAnswer = .hittable(true)
        xcuitest.hitTestQueryAnswer = .hittable(true)
        xcuitest.hitTestPoint = point
        let executor = StepExecutor(driver: inApp, typeDriver: xcuitest, occlusionOCRMode: .off, isAndroid: false, tunables: RunTunables())
        executor.launchedBundleID = "com.example.windows"
        let outcome = await executor.execute(FlowStep(action: "tap", locator: FlowLocator(id: "btn_back"), direction: "down", maxSwipes: 1,
                                                      occlusionGuard: false))
        return (outcome, xcuitest)
    }

    func testTheTapAfterASearchDoesNotPressUnderAWindow() async {
        let (outcome, xcuitest) = await tapAfterSearch(cover: Self.dropped())
        guard case .failed(let message) = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertTrue(message.contains("a window in front of the app covers it, so it was not pressed"), message)
        XCTAssertTrue(xcuitest.coordinateTaps.isEmpty)
        let (free, pressed) = await tapAfterSearch()
        guard case .passed = free.status else { return XCTFail("\(free.status)") }
        XCTAssertEqual(pressed.coordinateTaps.count, 1)
    }

    /// 横向きの一覧の上の縁で切れた要素: 中心は画面の中でも、XCTest の押す点が y=-4 に出る(ステータスバーのタップになる)
    func testAPressPointOutsideTheScreenIsNotPressed() async {
        let cut = FTRect(x: 100, y: -20, width: 200, height: 44)
        let (outcome, xcuitest) = await tapAfterSearch(frame: cut, point: (154, -4))
        guard case .failed(let message) = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertTrue(message.contains("the point XCTest presses (154, -4) is outside the screen, so it was not pressed (scroll: .up searches toward it)"), message)
        XCTAssertTrue(xcuitest.coordinateTaps.isEmpty)
        let (inside, pressed) = await tapAfterSearch(frame: cut, point: (154, 18))
        guard case .passed = inside.status else { return XCTFail("\(inside.status)") }
        XCTAssertEqual(pressed.coordinateTaps.map { [$0.x, $0.y] }, [[154, 18]])
    }

    func testTheDirectionTowardAPointOutsideTheScreen() {
        let screen = FTRect(x: 0, y: 0, width: 400, height: 800)
        let points: [(Double, Double)] = [(5, -1), (5, 800), (-1, 5), (400, 5)]
        XCTAssertEqual(points.map { TapTargetGeometry.scrollTowardPoint(x: $0.0, y: $0.1, screen: screen) },
                       [".up", ".down", ".left", ".right"])
    }

    /// 木が切らない一覧の縁の項目(`clippedByUndrawnAreaPlan`)も、画面の外の点は押さずに断る
    func testAPointOutsideTheScreenIsNotTheVisiblePart() async {
        let list = ElementInfo(ref: 1, type: "collectionView", identifier: nil, label: nil, value: nil, placeholder: nil, enabled: true,
                               frame: FTRect(x: 0, y: -100, width: 400, height: 1000), depth: 0, scrollable: true)
        var item = Self.target()
        item.frame = FTRect(x: 20, y: -20, width: 200, height: 44)
        let driver = FakeAppDriver(name: "d", log: CallLog(), snapshotElements: [[list, item]])
        driver.hitTestQueryAnswer = .hittable(true)
        driver.hitTestPoint = (154, -4)
        let executor = StepExecutor(driver: driver, isAndroid: false, tunables: RunTunables())
        let tree = SnapshotResponse(sessionBundleID: nil, screen: FTRect(x: 0, y: 0, width: 400, height: 800), elements: [list, item], truncatedCount: 0)
        let step = FlowStep(action: "tap", locator: FlowLocator(id: "btn_back"))
        guard case .refuse(let message)? = await executor.clippedByUndrawnAreaPlan(item, in: tree, step: step) else { return XCTFail("断らなかった") }
        XCTAssertTrue(message.contains("(154, -4) is outside the screen"), message)
        driver.hitTestPoint = (154, 18)
        guard case .part? = await executor.clippedByUndrawnAreaPlan(item, in: tree, step: step) else { return XCTFail("画面の中の点を使わなかった") }
    }

    // MARK: 文中リンク

    /// 手前の別ウィンドウがタッチを受けるとアプリが答えた点は押さない。`lands` に無いだけなら押す(RN の文字は親が受ける)
    func testALinkUnderAnotherWindowIsNotPressed() async {
        let paragraph = ElementInfo(ref: 1, type: "staticText", identifier: "terms", label: "Read the policy", value: nil, placeholder: nil,
                                    enabled: true, frame: FTRect(x: 0, y: 160, width: 400, height: 30), depth: 1)
        let link = ElementInfo(ref: 2, type: "link", identifier: nil, label: "policy", value: nil, placeholder: nil, enabled: true,
                               frame: FTRect(x: 100, y: 165, width: 80, height: 20), depth: 2)
        func run(behind: [Int]?) async -> (StepOutcome, FakeAppDriver) {
            let inApp = FakeAppDriver(name: "inapp", log: CallLog(), snapshotElements: [[paragraph, link]])
            inApp.touchLandsAnswer = TouchLandsResponse(receiver: "Card", lands: [], unresolved: [], behindWindow: behind)
            let executor = StepExecutor(driver: inApp, primaryCaptureOmitsSystemUI: true, occlusionOCRMode: .off, isAndroid: false, tunables: RunTunables())
            var step = FlowStep(action: "tap", locator: FlowLocator(id: "terms"), timeout: 0.2)
            step.linkText = "policy"
            return (await executor.execute(step), inApp)
        }
        let (refused, untouched) = await run(behind: [1])
        guard case .failed(let message) = refused.status else { return XCTFail("\(refused.status)") }
        XCTAssertTrue(message.contains("under another window in front of the app"), message)
        XCTAssertTrue(untouched.coordinateTaps.isEmpty)
        let (passed, pressed) = await run(behind: nil)
        guard case .passed = passed.status else { return XCTFail("\(passed.status)") }
        XCTAssertEqual(pressed.coordinateTaps.count, 1)
    }

    func testALinkPointOutsideTheScreenIsRefused() {
        let tree = SnapshotResponse(sessionBundleID: nil, screen: FTRect(x: 0, y: 0, width: 400, height: 800), elements: [], truncatedCount: 0)
        XCTAssertTrue(StepExecutor.linkTextPointCoverRefusal(x: 50, y: -4, snapshot: tree)?.contains("(50, -4) is outside the screen") == true)
        XCTAssertNil(StepExecutor.linkTextPointCoverRefusal(x: 50, y: 4, snapshot: tree))
    }

    func testTheWindowAnswerSurvivesTheWire() throws {
        let answer = TouchLandsResponse(receiver: "Card", lands: [], unresolved: [], behindWindow: [3])
        XCTAssertEqual(try JSONDecoder().decode(TouchLandsResponse.self, from: JSONEncoder().encode(answer)).behindWindow, [3])
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let bridge = try String(contentsOf: root.appendingPathComponent("InAppBridge/Sources/InAppTouchLands.swift"), encoding: .utf8)
        XCTAssertTrue(bridge.contains("receivingRank > ownRank { behindWindow.append(ref) }"), "要素の窓より手前の窓だけを申告する")
    }
}
