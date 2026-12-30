// ブラウザのページの中の一覧を `scrollFrame:` で指した端送りも、端の申告を信じる前にページへ聞く。
// 破ると: Chrome の「上へは送れない」という古い申告(逆向きに積む一覧では途中でも出る)だけで、末尾のまま scrollToTop が ✅ になる

import XCTest
@testable import FTCore

/// 申告は常に「上へは動かせない」。中の一覧の本当の位置は `offset`(0 が先頭)。a11y で送る `swipe` は申告と同じ理由で動かない
private final class NamedAreaDriver: AppDriver {
    private(set) var offset: Int
    private(set) var asked = 0, swipes = 0, drags = 0, draggedAtTop = 0
    /// 一覧が先頭に居るときのページの答え
    let atTopReply: WebPageEdgeAnswer?
    /// ページの言う枠(px。原点はページの左上)。既定は木の `#list` と同じ
    var area: FTRect? = FTRect(x: 0, y: 400, width: 1280, height: 1500)
    /// false = 先頭に着いても「上へ送れる」と申告し続ける(逆向きに積む一覧)
    let declaresTop: Bool
    init(offset: Int, atTopReply: WebPageEdgeAnswer? = .atEdge, declaresTop: Bool = true) {
        self.offset = offset; self.atTopReply = atTopReply; self.declaresTop = declaresTop
    }

    func webPageEdge(toward finger: FTSwipeDirection, motionSeconds: Double) async -> WebPageEdgeReply? {
        asked += 1
        return WebPageEdgeReply(answer: offset > 0 ? .canMoveInside : atTopReply, areas: [area].compactMap { $0 })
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
    func swipe(_ direction: FTSwipeDirection, intent: FTSwipeIntent, path: FTSwipePath?) async throws { swipes += 1 }
    func drag(fromX: Double, fromY: Double, toX: Double, toY: Double,
              pressSeconds: Double, durationSeconds: Double) async throws {
        drags += 1
        if offset == 0 { draggedAtTop += 1 } else if toY > fromY { offset -= 1 }
    }
    func snapshot() async throws -> SnapshotResponse {
        var elements = WebPageNamedAreaEdgeTests.page(listActions: declaresTop ? ["forward", "down"] : ["forward", "down", "backward", "up"])
        for row in 0..<3 {
            elements.append(ElementInfo(ref: 10 + row, type: "staticText", identifier: nil, label: "行\(offset + row)", value: nil,
                                        placeholder: nil, enabled: true,
                                        frame: FTRect(x: 20, y: 900 + Double(row) * 300, width: 300, height: 56), depth: 3))
        }
        return SnapshotResponse(sessionBundleID: nil, screen: WebPageNamedAreaEdgeTests.screen, elements: elements, truncatedCount: 0)
    }
}

final class WebPageNamedAreaEdgeTests: XCTestCase {
    fileprivate static let screen = FTRect(x: 0, y: 0, width: 1280, height: 2800)

    fileprivate static func area(_ ref: Int, _ id: String, _ frame: FTRect, depth: Int, type: String = "other",
                                 actions: [String] = ["forward", "down"]) -> ElementInfo {
        ElementInfo(ref: ref, type: type, identifier: id, label: nil, value: nil, placeholder: nil, enabled: true,
                    frame: frame, depth: depth, scrollable: true, scrollActions: actions)
    }
    fileprivate static func page(listActions: [String] = ["forward", "down"]) -> [ElementInfo] {
        [area(1, "page", FTRect(x: 0, y: 300, width: 1280, height: 2400), depth: 1, type: "webView"),
         area(2, "list", FTRect(x: 0, y: 700, width: 1280, height: 1500), depth: 2, actions: listActions)]
    }

    private func toTop(_ driver: NamedAreaDriver, frame: String = "list") async -> StepOutcome {
        var step = FlowStep(action: "scrollToEdge", direction: "down", maxSwipes: 8)
        step.scrollFrame = FlowLocator(id: frame)
        return await StepExecutor(driver: driver, isAndroid: true, tunables: RunTunables()).execute(step)
    }

    func testTheNamedListIsSentByFingerWhileThePageSaysItMoves() async {
        let driver = NamedAreaDriver(offset: 3)
        guard case .passed = await toTop(driver).status else { return XCTFail("端まで送れるはず") }
        XCTAssertEqual(driver.offset, 0, "先頭に着かないまま端とした")
        XCTAssertEqual(driver.draggedAtTop, 0, "先頭で払うとページを引っ張る")
        XCTAssertEqual(driver.swipes, 0, "古い申告で断る a11y の送りを使った")
    }

    /// 反例: 一覧は先頭で、動くのは外側のページだけ(canMove)・言い切れない(nil)なら払わない
    func testAListAtItsTopIsNotSentEvenIfThePageCanMove() async {
        for reply in [WebPageEdgeAnswer.canMove, .canMoveAside, .canMoveOutside, .atEdge, nil] {
            let driver = NamedAreaDriver(offset: 0, atTopReply: reply)
            guard case .passed = await toTop(driver).status else { return XCTFail("申告どおり端のはず") }
            XCTAssertGreaterThan(driver.asked, 0)
            XCTAssertEqual(driver.drags + driver.swipes, 0, "\(String(describing: reply)) で払った")
        }
    }

    /// 先頭でも「上へ送れる」と申告し続ける一覧: ページが「もう動かない」と答えたら1本も払わない(払うとページが再読み込みされる)
    func testAListThatNeverDeclaresItsTopStopsWhenThePageSaysSo() async {
        for reply in [WebPageEdgeAnswer.atEdge, .canMoveOutside] {
            let resting = NamedAreaDriver(offset: 0, atTopReply: reply, declaresTop: false)
            guard case .passed = await toTop(resting).status else { return XCTFail("端のはず") }
            XCTAssertEqual(resting.drags + resting.swipes, 0, "\(reply): 先頭で払った")
            let away = NamedAreaDriver(offset: 3, atTopReply: reply, declaresTop: false)
            guard case .passed = await toTop(away).status else { return XCTFail("端まで送れるはず") }
            XCTAssertEqual(away.offset, 0, "\(reply): 途中で端とした")
            XCTAssertEqual(away.draggedAtTop, 0, "\(reply)")
        }
    }

    /// ページの言う枠が名指しと違う・言えない回は「外側だけ動く」を端と読まない(別の枠の答えで、途中のまま ✅ にしない)
    func testAnAnswerAboutAnotherAreaIsNotTheEdgeOfTheNamedOne() async {
        for area in [FTRect(x: 0, y: 1900, width: 1280, height: 1500), FTRect(x: 0, y: 400, width: 1280, height: 700), nil] {
            let driver = NamedAreaDriver(offset: 0, atTopReply: .canMoveOutside, declaresTop: false)
            driver.area = area
            _ = await toTop(driver)
            XCTAssertGreaterThan(driver.drags + driver.swipes, 0, "\(String(describing: area)): 1本も確かめずに端とした")
        }
    }

    /// ツールバーの分だけずれた同じ枠は合う・同じ大きさで下に並ぶ枠は合わない
    func testTheSameAreaIsRecognisedUnderAShiftedOrigin() {
        let elements = Self.page()
        let snapshot = SnapshotResponse(sessionBundleID: nil, screen: Self.screen, elements: elements, truncatedCount: 0)
        func same(y: Double, height: Double = 1500) -> Bool {
            WebPageLane.isSameArea(FTRect(x: 0, y: y, width: 1280, height: height), as: elements[1], in: snapshot)
        }
        XCTAssertTrue(same(y: 400))
        XCTAssertTrue(same(y: 240))
        XCTAssertFalse(same(y: 1900))
        XCTAssertFalse(same(y: 400, height: 1200))
        XCTAssertFalse(WebPageLane.isSameArea(FTRect(x: 0, y: 400, width: 1280, height: 1500), as: nil, in: snapshot))
    }

    /// 末尾の側では、申告が端でも不変でもない普通の回に聞かない(引っ張って更新にならない)。先頭の側は毎回聞く
    func testTowardTheEndItAsksOnlyWhenDeclaredOrStuck() async {
        var step = FlowStep(action: "scrollToEdge", direction: "up")
        step.scrollFrame = FlowLocator(id: "list")
        let snapshot = SnapshotResponse(sessionBundleID: nil, screen: Self.screen, elements: Self.page(), truncatedCount: 0)
        func asks(_ finger: FTSwipeDirection, declared: Bool, stuck: Bool) async -> Int {
            let driver = NamedAreaDriver(offset: 3)
            _ = await StepExecutor(driver: driver, isAndroid: true, tunables: RunTunables())
                .webPageEdgeBeforeClaim(step: step, finger: finger, in: snapshot, declared: declared, stuck: stuck)
            return driver.asked
        }
        let plain = await asks(.up, declared: false, stuck: false), declared = await asks(.up, declared: true, stuck: false)
        let stuck = await asks(.up, declared: false, stuck: true), top = await asks(.down, declared: false, stuck: false)
        XCTAssertEqual([plain, declared, stuck, top], [0, 1, 1, 1])
    }

    /// 「外側のページはまだ動く」では、ページが先頭から離れた控えを消さない。「何も動かない」なら消す
    func testTheRecordOfALeftPageSurvivesUntilNothingMoves() async {
        func tree(_ rows: [String]) -> SnapshotResponse {
            let texts = rows.enumerated().map { index, name in
                ElementInfo(ref: 10 + index, type: "staticText", identifier: nil, label: name, value: nil, placeholder: nil, enabled: true,
                            frame: FTRect(x: 20, y: 900 + Double(index) * 300, width: 300, height: 56), depth: 3)
            }
            return SnapshotResponse(sessionBundleID: nil, screen: Self.screen, elements: Self.page() + texts, truncatedCount: 0)
        }
        var step = FlowStep(action: "scrollToEdge", direction: "down")
        step.scrollFrame = FlowLocator(id: "list")
        var whole = step
        whole.scrollFrame = FlowLocator(id: "page")
        let now = tree(["b", "c", "d"])
        for (reply, stays) in [(WebPageEdgeAnswer.canMoveOutside, true), (.atEdge, false)] {
            let executor = StepExecutor(driver: NamedAreaDriver(offset: 0, atTopReply: reply), isAndroid: true, tunables: RunTunables())
            executor.declaredEdgeDeparture.record(step: whole, before: tree(["a", "b", "c"]), after: now, finger: .up)
            XCTAssertTrue(executor.declaredEdgeDeparture.contradicts(step: whole, in: now, finger: .down), "控えの前提")
            let answer = await executor.webPageEdgeBeforeClaim(step: step, finger: .down, in: now, declared: true, stuck: false)
            XCTAssertEqual(answer, .atEdge)
            XCTAssertEqual(executor.declaredEdgeDeparture.contradicts(step: whole, in: now, finger: .down), stays, "\(reply)")
        }
    }

    func testOnlyTheOnlyAreaAtThePageCentreIsAskedAbout() {
        func names(_ id: String, _ elements: [ElementInfo], finger: FTSwipeDirection = .down) -> Bool {
            var step = FlowStep(action: "scrollToEdge", direction: finger.rawValue)
            step.scrollFrame = FlowLocator(id: id)
            return WebPageLane.namesTheOnlyInnerArea(step: step, finger: finger, in: SnapshotResponse(
                sessionBundleID: nil, screen: Self.screen, elements: elements, truncatedCount: 0))
        }
        let page = Self.page()
        XCTAssertTrue(names("list", page))
        XCTAssertFalse(names("list", page, finger: .left))
        XCTAssertFalse(names("page", page), "ページ全体の名指し")
        let low = Self.area(3, "low", FTRect(x: 0, y: 2300, width: 1280, height: 300), depth: 2)
        XCTAssertFalse(names("low", page + [low]), "中心に無い枠")
        XCTAssertTrue(names("list", page + [low]))
        let inner = Self.area(4, "inner", FTRect(x: 0, y: 1200, width: 1280, height: 600), depth: 3)
        XCTAssertFalse(names("list", page + [inner]), "中心を含む枠が2つ")
        XCTAssertFalse(names("native", [page[0], Self.area(5, "native", FTRect(x: 0, y: 700, width: 1280, height: 1500), depth: 1)]), "ページの外の一覧")
    }
}
