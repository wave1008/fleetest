// Web ページの画面外の対象への跳躍(`StepExecutor.hintDrag`)が iOS で対象を通り過ぎないこと・通り過ぎた回を逆走査が拾うこと。
// 破ると: 慣性で画面1枚ぶん以上流れ、間の行を1度も読まずに「element not found」になる(xcuitest モードの Web・実測 502pt の払いで 1178pt)

import XCTest
@testable import FTCore

/// 画面の外の行の実座標を添える Web ページ(iOS)。慣性の残るドラッグは指の `coast` 倍、止めて離すドラッグは `rest` 倍動く(指を下へ戻す側は常に 1 倍)
private final class CoastingPageDriver: AppDriver {
    static let fullPage = FTRect(x: 0, y: 110, width: 402, height: 730), screen = FTRect(x: 0, y: 0, width: 402, height: 874)
    static let rowHeight = 330.0
    let rows: Int
    let coast: Double, rest: Double
    private(set) var offset = 0.0
    private(set) var requested: [Bool] = []
    /// 先頭を越えて引いた量の最大(実物のページは再読み込みになる)
    private(set) var pulled = 0.0
    /// 横の棚の中に隠れた行(縦に送っても画面に入らない)
    var hiddenAside: Int?
    /// 画面からこの距離より離れた行を木から外す(仮想化した一覧)
    var dropsRowsBeyond = Double.infinity
    let page: FTRect
    /// この本数を送った後のドラッグは失敗する
    let failsAfter: Int
    /// ページに重なる固定の横の棚(子が枠の外へはみ出す = 木の形からはスクロール容器に見える)。ここから始めたドラッグはページを動かさない
    let shelf: FTRect?
    init(rows: Int, coast: Double = 2.35, rest: Double = 1, page: FTRect = CoastingPageDriver.fullPage, startOffset: Double = 0, failsAfter: Int = .max, shelf: FTRect? = nil) {
        self.shelf = shelf
        self.rows = rows; self.coast = coast; self.rest = rest; self.page = page; self.failsAfter = failsAfter; offset = startOffset
    }

    private var end: Double { max(Double(rows) * Self.rowHeight - page.height, 0) }
    private func move(_ distance: Double) { pulled = max(pulled, -(offset + distance)); offset = min(max(offset + distance, 0), end) }
    func drag(fromX: Double, fromY: Double, toX: Double, toY: Double, pressSeconds: Double, durationSeconds: Double) async throws {
        if requested.count >= failsAfter { throw DriverError.badResponse(status: 501, body: "drag refused") }
        requested.append(RestingDrag.requested)
        if let shelf, shelf.containsClosed(x: fromX, y: fromY) { return }
        move((fromY - toY) * (!RestingDrag.requested ? coast : fromY > toY ? rest : 1))
    }
    func swipe(_ direction: FTSwipeDirection) async throws { move(direction == .up ? 1000 : -1000) }
    func swipe(_ direction: FTSwipeDirection, intent: FTSwipeIntent, path: FTSwipePath?) async throws { try await swipe(direction) }
    func snapshot() async throws -> SnapshotResponse {
        var shown = [ElementInfo(ref: 1, type: "webView", identifier: nil, label: nil, value: nil, placeholder: nil, enabled: true,
                                 frame: page, depth: 1)]
        var outside: [ElementInfo] = []
        if let shelf {
            shown.append(ElementInfo(ref: 900, type: "scrollView", identifier: "shelf", label: nil, value: nil, placeholder: nil, enabled: true,
                                     frame: shelf, depth: 1))
            for card in 0..<5 {
                shown.append(ElementInfo(ref: 901 + card, type: "button", identifier: nil, label: "札\(card)", value: nil, placeholder: nil, enabled: true,
                                         frame: FTRect(x: shelf.x + Double(card) * 150, y: shelf.y + 4, width: 140, height: shelf.height - 8), depth: 2))
            }
        }
        for row in 0..<rows {
            let y = page.y + Double(row) * Self.rowHeight - offset
            let text = ElementInfo(ref: 10 + row, type: "staticText", identifier: nil, label: "宿\(row)", value: nil, placeholder: nil,
                                   enabled: true, frame: FTRect(x: row == hiddenAside ? 1800 : 32, y: y, width: 114, height: 22), depth: 2)
            if y < page.y - dropsRowsBeyond || y > page.y + page.height + dropsRowsBeyond { continue }
            if row != hiddenAside, y >= page.y, y + 22 <= page.y + page.height { shown.append(text) } else { outside.append(text) }
        }
        return SnapshotResponse(sessionBundleID: nil, screen: Self.screen, elements: shown, truncatedCount: 0, offscreen: outside)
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
}

final class HintJumpOvershootTests: XCTestCase {
    private func search(_ driver: CoastingPageDriver, _ label: String, maxSwipes: Int = 8) async -> String {
        let step = FlowStep(action: "scrollTo", locator: FlowLocator(label: label), direction: "up", maxSwipes: maxSwipes)
        let outcome = await StepExecutor(driver: driver, isAndroid: false, tunables: RunTunables()).execute(step)
        if case .failed(let text) = outcome.status { return text }
        return ""
    }

    /// 近い対象(画面1枚ほど下)は止めて離す形で寄せる = 通り過ぎずに見つかる
    func testANearTargetIsReachedWithoutCoasting() async {
        let driver = CoastingPageDriver(rows: 20)
        let text = await search(driver, "宿3")
        XCTAssertEqual(text, "")
        XCTAssertEqual(driver.requested.first, true)
        XCTAssertLessThan(driver.offset, 3 * CoastingPageDriver.rowHeight, "対象を通り過ぎた")
    }

    /// 1本で届かない対象は、画面の下端に掛かった所で止めず着地目標(画面の 40%)の近くまで運ぶ(下端はネイティブのタブバーに隠れうる)
    func testATargetBeyondOneDragLandsNearTheAimedHeight() async {
        for row in 3...5 {
            let driver = CoastingPageDriver(rows: 20)
            let text = await search(driver, "宿\(row)")
            XCTAssertEqual(text, "")
            let y = driver.page.y + Double(row) * CoastingPageDriver.rowHeight - driver.offset
            XCTAssertEqual(y, CoastingPageDriver.screen.height * 0.4, accuracy: CoastingPageDriver.screen.height * 0.1 + 1, "宿\(row)")
        }
    }

    /// 遠い対象は慣性ごと使い、近づいたら止める形へ替える(全部を止めると送りの上限に届かない)
    func testAFarTargetIsApproachedCoastingFirst() async {
        let driver = CoastingPageDriver(rows: 60)
        let text = await search(driver, "宿20")
        XCTAssertEqual(text, "")
        XCTAssertEqual(driver.requested.first, false)
        XCTAssertTrue(driver.requested.contains(true))
    }

    /// 止める形でも通り過ぎた回: 前後に共通の行が無くても、跳躍で掴んだ枠を戻して拾う
    func testAnOvershotTargetIsSweptBackInsideTheDraggedArea() async {
        let driver = CoastingPageDriver(rows: 8, rest: 2.6)
        let text = await search(driver, "宿3")
        XCTAssertEqual(text, "")
        XCTAssertGreaterThan(driver.requested.count, 1)
    }

    /// 送りの本数を使い切って終わる回も、跳躍で掴んだ枠を戻して拾う
    func testASearchThatRunsOutOfSwipesIsSweptBackToo() async {
        let driver = CoastingPageDriver(rows: 40, rest: 2.6)
        let text = await search(driver, "宿3", maxSwipes: 2)
        XCTAssertEqual(text, "")
    }

    /// 見つからない対象の逆走査は、先頭に着いたページを引っ張らない(実物は再読み込みになり、入力が消える)。先頭までは戻る
    func testTheSweepDoesNotPullThePageAtItsTop() async {
        let driver = CoastingPageDriver(rows: 8)
        driver.hiddenAside = 4
        let text = await search(driver, "宿4")
        XCTAssertTrue(text.contains("not found"), text)
        XCTAssertLessThan(driver.offset, 60, "先頭まで戻っていない")
        XCTAssertLessThanOrEqual(driver.pulled, 0)
        XCTAssertTrue(text.contains("back to where the search started"), text)
    }

    /// 離れた行を木から外す一覧: 先読みの行をページの先頭と読んで、途中で戻るのをやめない
    func testTheSweepKeepsGoingWhereThePageDropsDistantRows() async {
        let driver = CoastingPageDriver(rows: 12, rest: 2.6)
        driver.dropsRowsBeyond = 300
        let text = await search(driver, "宿3")
        XCTAssertEqual(text, "")
    }

    func testTheRoomAboveIsReadOnlyWhereTheTreeTellsIt() {
        let page = FTRect(x: 0, y: 100, width: 400, height: 700), screen = FTRect(x: 0, y: 0, width: 400, height: 874)
        func item(_ x: Double, _ y: Double, type: String = "staticText", depth: Int = 2) -> ElementInfo {
            ElementInfo(ref: 1, type: type, identifier: nil, label: "a", value: nil, placeholder: nil, enabled: true,
                        frame: FTRect(x: x, y: y, width: 50, height: 20), depth: depth)
        }
        func room(_ shown: [ElementInfo], _ hints: [ElementInfo]?, container: FTRect? = nil, page: FTRect = page) -> Double? {
            let web = ElementInfo(ref: 1, type: "webView", identifier: nil, label: nil, value: nil, placeholder: nil, enabled: true, frame: page, depth: 1)
            return ScrollHintJump.roomAbove(container: container ?? page, in: SnapshotResponse(
                sessionBundleID: nil, screen: screen, elements: [item(0, 20, depth: 1), web] + shown, truncatedCount: 0, offscreen: hints))
        }
        XCTAssertEqual(room([item(0, 120)], [item(0, 900)]), 0, "ページの外のツールバーは数えない")
        XCTAssertEqual(room([item(0, 120)], [item(0, -300)]), 400)
        XCTAssertEqual(room([item(0, 40)], [item(0, 900)]), 60, "ツールバーの裏の行")
        XCTAssertEqual(room([item(0, 120)], [item(-9999, -9999), item(0, 900)]), 0, "画面の左の遠くに置いた文字")
        XCTAssertNil(room([item(0, 120)], nil))
        let scrolledOut = FTRect(x: 0, y: -200, width: 400, height: 1200)
        XCTAssertNil(room([item(0, 120)], [item(0, 900)], container: screen, page: scrolledOut), "ネイティブの一覧に埋めた webView")
        XCTAssertNil(room([item(0, 120)], [item(0, 900)], container: FTRect(x: 0, y: 300, width: 400, height: 300)))
    }

    /// 固定の見出し・行ごとに繰り返す文字は、行が木から外れても残る = 数えない
    func testOnlyRowsThatMovedTellWhetherThePageKeepsDistantRows() {
        func tree(_ shown: [(String, Double)], hints: [(String, Double)] = []) -> SnapshotResponse {
            func item(_ label: String, _ y: Double) -> ElementInfo {
                ElementInfo(ref: 1, type: "staticText", identifier: nil, label: label, value: nil, placeholder: nil, enabled: true,
                            frame: FTRect(x: 0, y: y, width: 50, height: 20), depth: 2)
            }
            let web = ElementInfo(ref: 1, type: "webView", identifier: nil, label: nil, value: nil, placeholder: nil, enabled: true,
                                  frame: CoastingPageDriver.fullPage, depth: 1)
            return SnapshotResponse(sessionBundleID: nil, screen: CoastingPageDriver.screen, elements: [web] + shown.map { item($0.0, $0.1) },
                                    truncatedCount: 0, offscreen: hints.map { item($0.0, $0.1) })
        }
        let start = tree([("検索", 120), ("予約", 800), ("宿0", 200), ("詳細", 230), ("宿1", 300), ("詳細", 330)])
        func keeps(_ moved: SnapshotResponse) -> Bool { ScrollHintJump.keepsDistantContent(start: start, moved: moved) }
        XCTAssertTrue(keeps(tree([("検索", 120), ("予約", 800), ("宿8", 200)], hints: [("宿0", -600), ("宿1", -500)])))
        XCTAssertTrue(keeps(tree([("検索", 120), ("予約", 800), ("宿8", 200)], hints: [("宿1", -500)])), "半分残っている")
        XCTAssertFalse(keeps(tree([("検索", 120), ("予約", 800), ("宿8", 200), ("詳細", 230)], hints: [("宿7", 60)])), "固定と繰り返しだけが残る")
        XCTAssertFalse(keeps(start), "動いた物が無い")
        XCTAssertFalse(ScrollHintJump.keepsDistantContent(start: tree([("検索", 120), ("詳細", 230), ("詳細", 330)]), moved: tree([("検索", 120), ("宿8", 200)])),
                       "始めの画面が固定と繰り返しだけ")
        XCTAssertFalse(ScrollHintJump.keepsDistantContent(start: nil, moved: start))
        XCTAssertFalse(ScrollHintJump.keepsDistantContent(start: tree([]), moved: start))
    }

    /// 相手は跳躍で掴んだ枠だけ。画面の中央に無い棚を木の形から容器と読んで、そこを払わない
    func testTheSweepAfterRunningOutUsesTheDraggedAreaNotAShelf() async throws {
        let shelf = FTRect(x: 0, y: 500, width: 402, height: 200)
        let driver = CoastingPageDriver(rows: 40, rest: 2.6, shelf: shelf)
        let before = try await driver.snapshot()
        XCTAssertEqual(ContainerGeometry.overflowingContainer(in: before), shelf, "前提: 棚が容器に見える")
        let text = await search(driver, "宿3", maxSwipes: 2)
        XCTAssertEqual(text, "")
    }

    /// 掴む枠が画面の下のほうにあるとき、対象を枠の上へ通り過ぎさせない
    func testATargetInsideALowPageStaysInsideThePage() async {
        let page = FTRect(x: 0, y: 440, width: 402, height: 400)
        for row in 2...4 {
            let driver = CoastingPageDriver(rows: 20, page: page)
            let text = await search(driver, "宿\(row)")
            XCTAssertEqual(text, "")
            let y = page.y + Double(row) * CoastingPageDriver.rowHeight - driver.offset
            XCTAssertGreaterThanOrEqual(y, page.y + page.height * 0.2 - 1, "宿\(row)")
            XCTAssertLessThan(y, page.y + page.height, "宿\(row)")
        }
    }

    private func jump(_ driver: CoastingPageDriver, _ distance: Double) async -> StepExecutor.HintDragSent? {
        var phase = StepExecutor.PhaseAccumulator()
        return await StepExecutor(driver: driver, isAndroid: false, tunables: RunTunables())
            .hintDrag(jump: distance, container: driver.page, viewport: CoastingPageDriver.screen, screen: CoastingPageDriver.screen,
                      stopsAtTarget: true, phase: &phase)
    }

    /// 指を下へ動かす跳躍は1本ごとに読む(読まずに撃つ2本目は、先頭に着いたページを引っ張りうる)。上へは続けて運ぶ
    func testOnlyAnUpwardFingerContinuesWithoutReading() async {
        let down = CoastingPageDriver(rows: 20, startOffset: 3000)
        let sentDown = await jump(down, -1200)
        XCTAssertEqual(sentDown, .init(coasts: false, drags: 1))
        XCTAssertLessThan(down.offset, 3000)
        let up = CoastingPageDriver(rows: 20)
        let sentUp = await jump(up, 1200)
        XCTAssertEqual(sentUp, .init(coasts: false, drags: 3))
        XCTAssertEqual(up.requested, [true, true, true])
    }

    /// 2本目以降の失敗は、送れた本数を返す(nil だと呼び手が動いた画面へ通常スワイプを重ねる)。1本も送れなければ nil
    func testAFailedContinuationReportsTheDragsThatWereSent() async {
        let second = await jump(CoastingPageDriver(rows: 20, failsAfter: 1), 1200)
        XCTAssertEqual(second, .init(coasts: false, drags: 1))
        let first = await jump(CoastingPageDriver(rows: 20, failsAfter: 0), 1200)
        XCTAssertNil(first)
    }

    /// 注記の本数は送ったドラッグの実数(跳躍1回で複数本続けて撃つ)
    func testTheNoteCountsEveryDragSent() async {
        let driver = CoastingPageDriver(rows: 20)
        let step = FlowStep(action: "scrollTo", locator: FlowLocator(label: "宿4"), direction: "up", maxSwipes: 8)
        let outcome = await StepExecutor(driver: driver, isAndroid: false, tunables: RunTunables()).execute(step)
        XCTAssertGreaterThan(driver.requested.count, 1)
        XCTAssertTrue("\(outcome)".contains("\(driver.requested.count) long drag(s) from scroll hints"), "\(outcome)")
    }

    func testTheBoundIsPinnedAndOnlyIOSStops() {
        XCTAssertEqual(ScrollHintJump.iosFlingTravelBound, 3.0)
        XCTAssertEqual(ScrollHintJump.maxRestingDrags, 3)
        XCTAssertEqual(ScrollHintJump.landingTolerance, 0.1)
        XCTAssertTrue(ScrollHintJump.mayOvershoot(jump: 1499, dragDistance: 500, isAndroid: false))
        XCTAssertTrue(ScrollHintJump.mayOvershoot(jump: -1499, dragDistance: 500, isAndroid: false))
        XCTAssertFalse(ScrollHintJump.mayOvershoot(jump: 1500, dragDistance: 500, isAndroid: false))
        XCTAssertFalse(ScrollHintJump.mayOvershoot(jump: 600, dragDistance: 500, isAndroid: true))
    }
}
