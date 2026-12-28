// 探索が「見た・動いた・見つけた」と言えない形の判定:
// - 一覧の外から始めた払いで、送れると申告した一覧が一度も送られなかった(`SwipeSkippedLists`。破ると notExist が緑)
// - 動いた共通の要素が貼り付く見出しだけ(`ScrollTravel.withoutPinnedHeaders`。破ると飛び越しを数えず、ある行を赤)
// - 前の送りで上へ動いたままの一覧(`ScrolledContentMemory`。破るとバーの裏の欄を1本も送らず見つかったにする)
// - ナビゲーションバーに付いた固定の帯(`barAttachedBandBottom`。破ると帯を押して緑)
// - 始点の外のシートの暗幕が閉じた(`AndroidSearchCover.init(sheetScrimIn:)`。破ると裏を押して緑)
import XCTest
@testable import FTCore

final class ScrollSearchNotCoveredTests: XCTestCase {
    private func el(_ ref: Int, _ type: String = "view", id: String? = nil, label: String? = nil, _ x: Double, _ y: Double, _ w: Double, _ h: Double,
                    depth: Int, scrollable: Bool = false, actions: [String]? = nil, state: [String]? = nil, clickable: Bool = false) -> ElementInfo {
        var e = ElementInfo(ref: ref, type: type, identifier: id, label: label, value: nil, placeholder: nil, enabled: true,
                            frame: FTRect(x: x, y: y, width: w, height: h), depth: depth)
        if scrollable { e.scrollable = true }
        e.scrollActions = actions
        e.stateActions = state
        if clickable { e.clickable = true }
        return e
    }
    private func snap(_ elements: [ElementInfo], _ w: Double = 400, _ h: Double = 800) -> SnapshotResponse {
        SnapshotResponse(sessionBundleID: nil, screen: FTRect(x: 0, y: 0, width: w, height: h), elements: elements, truncatedCount: 0)
    }
    private func rows(_ prefix: String, _ numbers: Range<Int>, top: Double, ref: Int, depth: Int, height: Double = 50) -> [ElementInfo] {
        numbers.enumerated().map { i, n in
            el(ref + i, id: "\(prefix)_\(n)", 0, top + Double(i) * height, 400, height, depth: depth, clickable: true)
        }
    }

    // MARK: 一度も送られなかった一覧

    /// 全開の常駐シート(View の形): シートの面が collapse を申告し、始点(200,240)は見出しの上
    private func sheet(top: Double, queue: Range<Int>, queueActions: [String] = ["up", "down"]) -> [ElementInfo] {
        [el(50, id: "player_sheet", 0, top, 400, 800 - top, depth: 1, state: ["collapse"]),
         el(51, id: "mini_title", 0, top + 100, 400, 60, depth: 2),
         el(52, id: "list_queue", 0, top + 200, 400, 600 - top, depth: 2, scrollable: true, actions: queueActions)]
            + rows("q", queue, top: top + 200, ref: 60, depth: 3)
    }
    private func main(_ numbers: Range<Int>, actions: [String] = ["up", "down"]) -> [ElementInfo] {
        [el(1, id: "list_main", 0, 60, 400, 740, depth: 1, scrollable: true, actions: actions)] + rows("m", numbers, top: 60, ref: 2, depth: 2)
    }
    private let start = (x: 200.0, y: 240.0)

    func testAListThatOnlyMovedWithItsSheetWasNeverScrolled() throws {
        var lists = try XCTUnwrap(SwipeSkippedLists.atFirstSwipe(in: snap(main(5..<11) + sheet(top: 60, queue: 17..<21)), start: start, finger: .down))
        XCTAssertEqual(lists.neverScrolled, ["#list_queue"], "シートの中の一覧だけ(背面の一覧は控えない)")
        lists.read(snap(main(5..<11) + sheet(top: 400, queue: 17..<21)))
        XCTAssertEqual(lists.neverScrolled, ["#list_queue"], "シートごと動いた分は送られたと数えない")
        lists.read(snap(main(0..<6)))
        XCTAssertEqual(lists.neverScrolled, ["#list_queue"], "木から消えても送られたことにならない")
    }

    func testAListWhoseRowsMovedInsideItIsNotCounted() throws {
        let first = snap(main(5..<11) + sheet(top: 400, queue: 0..<3))
        // 半分のシートを広げてから中の一覧を送った回(指は上・始点 560 は見出しの上)
        var lists = try XCTUnwrap(SwipeSkippedLists.atFirstSwipe(in: first, start: (200, 520), finger: .up))
        lists.read(snap(main(5..<11) + sheet(top: 60, queue: 0..<8)))
        XCTAssertEqual(lists.neverScrolled, ["#list_queue"])
        lists.read(snap(main(5..<11) + sheet(top: 60, queue: 4..<12)))
        XCTAssertEqual(lists.neverScrolled, [])
    }

    /// 広がって全部の行が収まった一覧は、送れる申告が消える
    func testAListThatNowShowsAllItsRowsIsNotCounted() throws {
        var lists = try XCTUnwrap(SwipeSkippedLists.atFirstSwipe(in: snap(main(5..<11) + sheet(top: 400, queue: 0..<3)), start: (200, 520), finger: .up))
        var fits = sheet(top: 60, queue: 0..<6)
        fits[2].scrollable = nil; fits[2].scrollActions = nil
        lists.read(snap(main(5..<11) + fits))
        XCTAssertEqual(lists.neverScrolled, [])
    }

    /// id が無い(または画面に2つある)一覧は、見えた行の合計で引き当てる
    func testAListWithoutAUniqueIdIsFoundByItsRows() throws {
        func renamed(_ elements: [ElementInfo], _ id: String?) -> [ElementInfo] {
            elements.map { var e = $0; if e.identifier == "list_queue" || e.identifier == "list_main" { e.identifier = id }; return e }
        }
        for id in [nil, "list"] {
            func at(_ top: Double, _ queue: Range<Int>) -> SnapshotResponse { snap(renamed(main(5..<11) + sheet(top: top, queue: queue), id)) }
            func began() throws -> SwipeSkippedLists {
                try XCTUnwrap(SwipeSkippedLists.atFirstSwipe(in: at(400, 0..<3), start: (200, 520), finger: .up))
            }
            var lists = try began()
            lists.read(at(60, 0..<8))
            XCTAssertEqual(lists.neverScrolled.count, 1, "シートごと動いた分")
            lists.read(at(60, 4..<12))
            XCTAssertEqual(lists.neverScrolled, [], "広げた後の行で引き当てて、送られたと読む")

            lists = try began()
            lists.read(at(60, 30..<38))
            XCTAssertEqual(lists.neverScrolled, [], "1本で総入れ替えかもしれない = 言わない")

            lists = try began()
            var fits = sheet(top: 60, queue: 0..<6)
            fits[2].scrollable = nil; fits[2].scrollActions = nil
            lists.read(snap(renamed(main(5..<11) + fits, id)))
            XCTAssertEqual(lists.neverScrolled, [], "中身が収まって送れなくなった")

            lists = try began()
            lists.read(snap(renamed(main(8..<14), id)))
            XCTAssertEqual(lists.neverScrolled.count, 1, "シートが木から消え、背面の一覧だけが送られた")

            lists = try began()
            let shrunk = main(5..<11).map { var e = $0; if e.identifier == "list_main" { e.frame = FTRect(x: 0, y: 40, width: 400, height: 760) }; return e }
            lists.read(snap(renamed(shrunk, id)))
            lists.read(snap(renamed(main(20..<26).map { var e = $0; if e.identifier == "list_main" { e.frame = shrunk[0].frame }; return e }, id)))
            XCTAssertEqual(lists.neverScrolled.count, 1, "背面の一覧が枠を変えた後に1画面以上進んでも、変えた後の枠で背面と分かる")

            lists = try began()
            lists.read(snap(renamed(main(5..<11) + sheet(top: -140, queue: 30..<38), id)))
            XCTAssertEqual(lists.neverScrolled, [], "広がった一覧の枠が背面の一覧と同じになっても、背面は行で見つかっている = 別の一覧")

            lists = try began()
            lists.read(snap(renamed(main(20..<26), id)))
            XCTAssertEqual(lists.neverScrolled.count, 1, "背面の一覧が1画面以上進んでも、払う前からあった枠なので背面と分かる")
        }
    }

    /// 払う前から一覧の外にもあった名前(ミニプレーヤーの曲名)が残っても、中身が収まったとは読まない
    func testANameAlreadyOutsideTheListDoesNotCountAsRemaining() throws {
        for id in [nil, "list"] {
            let mini = el(90, id: "q_1", 0, 740, 400, 60, depth: 1)
            func renamed(_ elements: [ElementInfo]) -> [ElementInfo] {
                elements.map { var e = $0; if e.identifier == "list_queue" || e.identifier == "list_main" { e.identifier = id }; return e }
            }
            var lists = try XCTUnwrap(SwipeSkippedLists.atFirstSwipe(in: snap(renamed(main(5..<11) + sheet(top: 400, queue: 0..<3)) + [mini]),
                                                                     start: (200, 520), finger: .up))
            lists.read(snap(renamed(main(5..<11)) + [mini]))
            XCTAssertEqual(lists.neverScrolled.count, 1)
        }
    }

    func testListsThatCannotBeSaidToBeSkippedAreNotRecorded() {
        let atTop = snap(main(5..<11) + sheet(top: 60, queue: 0..<8, queueActions: ["down"]))
        XCTAssertNil(SwipeSkippedLists.atFirstSwipe(in: atTop, start: start, finger: .down), "その向きの端に居ると申告した一覧")
        let open = snap(main(5..<11) + sheet(top: 60, queue: 17..<21))
        XCTAssertNil(SwipeSkippedLists.atFirstSwipe(in: open, start: (200, 500), finger: .down), "始点が一覧の中")
        XCTAssertNil(SwipeSkippedLists.atFirstSwipe(in: snap(main(5..<11)), start: start, finger: .down), "ふつうの一覧の画面")
        var silent = main(5..<11) + sheet(top: 60, queue: 17..<21)
        for i in silent.indices { silent[i].scrollActions = nil }
        XCTAssertNil(SwipeSkippedLists.atFirstSwipe(in: snap(silent), start: start, finger: .down), "送れる向きの申告が無い木")
    }

    /// CMP の形: 状態を変える申告の要素は始点に無く、始点はどの一覧にも入らない。畳むと中の一覧は木から消える
    private func composeOpen(_ queueActions: [String] = ["up", "down"]) -> [ElementInfo] {
        [el(1, id: "list_main", 0, 150, 400, 12, depth: 1, scrollable: true, actions: ["down"]), el(2, id: "m_0", 0, 150, 400, 12, depth: 2),
         el(3, id: "mini_player", 0, 205, 400, 54, depth: 1),
         el(4, id: "list_queue", 0, 312, 400, 468, depth: 1, scrollable: true, actions: queueActions)] + rows("q", 17..<25, top: 312, ref: 10, depth: 2)
    }

    func testAListThatLeftTheTreeUnscrolledStaysNamed() throws {
        var lists = try XCTUnwrap(SwipeSkippedLists.atFirstSwipe(in: snap(composeOpen()), start: start, finger: .down))
        lists.read(snap(main(0..<14)))
        XCTAssertEqual(lists.neverScrolled, ["#list_queue"])
        XCTAssertNil(SwipeSkippedLists.atFirstSwipe(in: snap(composeOpen(["down"])), start: start, finger: .down))
    }

    /// 出さなかった入れ物の分だけシートの一覧の素の depth が深く、直前に並ぶ裏の一覧の入れ子に見える木(E2EY-CMP の全開のシート)
    func testTheSheetListIsNotReadAsNestedInTheListBehind() throws {
        var tree = composeOpen()
        for i in tree.indices {
            tree[i].keptDepth = tree[i].depth - 1
            if ["list_queue", "mini_player"].contains(tree[i].identifier) || tree[i].identifier?.hasPrefix("q_") == true { tree[i].depth += 2 }
        }
        var lists = try XCTUnwrap(SwipeSkippedLists.atFirstSwipe(in: snap(tree), start: start, finger: .down))
        lists.read(snap(main(0..<14)))
        XCTAssertEqual(lists.neverScrolled, ["#list_queue"])
    }

    private func notExist(_ trees: [[ElementInfo]]) async -> StepOutcome {
        let driver = FakeAppDriver(name: "primary", log: CallLog(), snapshotElements: trees)
        driver.advancesOnSends = true
        let executor = StepExecutor(driver: driver, releasesScrollTouch: true, isAndroid: true, tunables: RunTunables(), uiFramework: .androidView)
        return await executor.execute(FlowStep(assert: "notExists", locator: FlowLocator(id: "q_3"), direction: "down", timeout: 0, maxSwipes: 6,
                                               occlusionGuard: false))
    }

    func testNotExistIsRedWhenTheSheetCollapsedInsteadOfItsListScrolling() async {
        let outcome = await notExist([main(5..<11) + sheet(top: 60, queue: 17..<21), main(5..<11) + sheet(top: 400, queue: 17..<21),
                                      main(0..<6, actions: ["down"]) + sheet(top: 400, queue: 17..<21)])
        guard case .failed(let message) = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertTrue(message.description.hasPrefix("absence not verified"), message.description)
        XCTAssertTrue(message.description.contains("#list_queue"), message.description)
        XCTAssertFalse(message.description.contains("reached its end"), message.description)
    }

    func testVerdictAndMessageForANeverScrolledList() {
        var result = ScrollSearchResult(found: false, fallback: nil, viaXCUITest: false, hintJumps: 0, swipes: 3,
                                        stoppedUnmoving: true, contentEverMoved: true)
        let step = FlowStep(action: "tap", locator: FlowLocator(id: "q_3"), direction: "down")
        XCTAssertNil(ScrollSearchVerdict.absenceUnverified(result, hasScrollFrame: false))
        XCTAssertTrue(StepExecutor.scrollNotFoundMessage(step, result, defaultMaxSwipes: 8).contains("reached its end"))
        result.reverseSweepWithheldNoOvershoot = true
        XCTAssertTrue(StepExecutor.scrollNotFoundMessage(step, result, defaultMaxSwipes: 8).contains("scroll: .down"))
        result.listsNeverScrolled = ["#list_queue"]
        XCTAssertEqual(ScrollSearchVerdict.absenceUnverified(result, hasScrollFrame: false), .listNeverScrolled)
        XCTAssertNil(ScrollSearchVerdict.absenceUnverified(result, hasScrollFrame: true), "名指しの探索はその一覧を送っている")
        let message = StepExecutor.scrollNotFoundMessage(step, result, defaultMaxSwipes: 8)
        XCTAssertFalse(message.contains("the scroll area reached its end"), message)
        XCTAssertFalse(message.contains("scroll: .down"), "逆向きを勧めた: \(message)")
        XCTAssertTrue(message.contains("name #list_queue by wrapping the step in withScrollUp(scrollFrame: …) { }"), message)
        result.stoppedUnmoving = false
        XCTAssertEqual(ScrollSearchVerdict.absenceUnverified(result, hasScrollFrame: false), .listNeverScrolled, "本数を使い切った回も同じ")
        XCTAssertTrue(StepExecutor.scrollNotFoundMessage(step, result, defaultMaxSwipes: 8).contains("never scrolled"))
        result.contentEverMoved = false
        XCTAssertNil(ScrollSearchVerdict.absenceUnverified(result, hasScrollFrame: false), "何も動かなかった回は注記のまま")
    }

    // MARK: 貼り付く見出し

    private func sticky(_ headers: [(String, Double)], _ numbers: [(String, Double)], headerType: String = "staticText") -> SnapshotResponse {
        var tree = [el(1, "staticText", id: "txt_result", label: "none", 16, 90, 92, 20, depth: 1),
                    el(2, "collectionView", 0, 118, 375, 549, depth: 1, scrollable: true)]
        for (i, h) in headers.enumerated() { tree.append(el(10 + i, headerType, id: h.0, label: h.0, 0, h.1, 375, 40, depth: 2)) }
        for (i, r) in numbers.enumerated() { tree.append(el(20 + i, "button", id: r.0, label: r.0, 0, r.1, 375, 52, depth: 2)) }
        return snap(tree, 375, 667)
    }

    func testAPinnedHeaderAloneIsNotARowInCommon() throws {
        let before = sticky([("hdr_C", 247)], [("B7", 140), ("C0", 288)]), after = sticky([("hdr_C", 118)], [("C9", 300), ("C10", 352)])
        let kept = try XCTUnwrap(ScrollTravel.withoutPinnedHeaders(before: before, after: after))
        XCTAssertEqual(ScrollTravel.measuredTravel(before: kept.before, after: kept.after, vertical: true, ignoringUnmoved: true), 0)
        XCTAssertNil(StepExecutor.measuredContentDirection(before: kept.before, after: kept.after, vertical: true))
        XCTAssertTrue(ScrollTravel.contentReplaced(before: kept.before, after: kept.after, region: FTRect(x: 0, y: 118, width: 375, height: 549)))
        // 逆向き(貼り付いていた見出しが外れて下がる)
        XCTAssertNotNil(ScrollTravel.withoutPinnedHeaders(before: after, after: before))
    }

    func testHeadersThatTravelWithRowsAreStillCounted() {
        let before = sticky([("hdr_C", 447)], [("C0", 488)])
        XCTAssertNil(ScrollTravel.withoutPinnedHeaders(before: before, after: sticky([("hdr_C", 247)], [("C5", 400)])), "縁に居ない見出し")
        XCTAssertNil(ScrollTravel.withoutPinnedHeaders(before: before, after: sticky([("hdr_C", 118)], [("C0", 159)])), "行も共通に残った")
        XCTAssertNil(ScrollTravel.withoutPinnedHeaders(before: sticky([("hdr_C", 447)], [("C0", 488)], headerType: "button"),
                                                       after: sticky([("hdr_C", 118)], [("C5", 400)], headerType: "button")), "縁に揃った押せる行")
        XCTAssertNil(ScrollTravel.withoutPinnedHeaders(before: before, after: before), "動いていない")
    }

    /// 探索の本編がこの判定を通っていること
    func testSearchReadsTheTravelWithoutPinnedHeaders() async {
        let driver = FakeAppDriver(name: "primary", log: CallLog(), snapshotElements: [
            sticky([("hdr_C", 247)], [("B7", 140), ("C0", 288)]).elements, sticky([("hdr_C", 118)], [("C9", 300), ("C10", 352)]).elements])
        driver.screenOverride = FTRect(x: 0, y: 0, width: 375, height: 667)
        driver.advancesOnSends = true
        let executor = StepExecutor(driver: driver, releasesScrollTouch: true, isAndroid: false, tunables: RunTunables())
        let outcome = await executor.execute(FlowStep(action: "scrollTo", locator: FlowLocator(id: "absent"), direction: "up", maxSwipes: 3,
                                                      occlusionGuard: false))
        guard case .failed(let message) = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertTrue(message.description.contains("the content was replaced"), message.description)
        XCTAssertFalse(message.description.contains("moved 129"), message.description)
    }

    // MARK: 前の送りで動いたままの一覧

    /// ナビゲーションバー 20..74 の裏まで続く一覧。`offset` だけ上へ送った入力画面
    private func form(offset: Double, only: Set<String>? = nil) -> SnapshotResponse {
        // 欄の間を空ける: 寄せのドラッグは押せる要素のすぐ脇からは撃たない
        let fields: [(String, Double)] = [("field_first", 200), ("field_second", 460), ("field_auto", 520), ("field_bottom", 580)]
        var tree = [el(1, "navigationBar", id: "bar", 0, 20, 375, 54, depth: 1),
                    el(2, "collectionView", 0, 0, 375, 667, depth: 1, scrollable: true)]
        for (i, f) in fields.enumerated() where only?.contains(f.0) ?? true {
            tree.append(el(10 + i, "textField", id: f.0, 16, f.1 - offset, 343, 34, depth: 2))
        }
        return snap(tree, 375, 667)
    }
    private func field(_ s: SnapshotResponse) -> ElementInfo { s.elements.first { $0.identifier == "field_first" }! }

    func testRowsLeftAboveWhereASwipeFoundThemShowTheListIsScrolledAway() {
        var memory = ScrolledContentMemory()
        let away = form(offset: 163)
        XCTAssertFalse(memory.showsScrolledAway(field(away), in: away), "控えが無い")
        memory.record(before: form(offset: 100), after: away)
        XCTAssertTrue(memory.showsScrolledAway(field(away), in: away))
        XCTAssertFalse(memory.showsScrolledAway(field(form(offset: 0)), in: form(offset: 0)), "上端へ戻った")
        XCTAssertFalse(memory.showsScrolledAway(field(form(offset: 100)), in: form(offset: 100)), "控えた高さまで戻った")
        let lone = form(offset: 163, only: ["field_first"])
        XCTAssertFalse(memory.showsScrolledAway(field(lone), in: lone), "1行だけでは言わない")
    }

    func testMovesThatDoNotShowTheListIsScrolledAwayAreNotRecorded() {
        var down = ScrolledContentMemory()
        down.record(before: form(offset: 163), after: form(offset: 100))
        XCTAssertFalse(down.showsScrolledAway(field(form(offset: 163)), in: form(offset: 100)), "下へ戻した送り")
        var declared = ScrolledContentMemory()
        var a = form(offset: 0), b = form(offset: 163)
        a.elements[1].scrollActions = ["down"]; b.elements[1].scrollActions = ["up", "down"]
        declared.record(before: a, after: b)
        XCTAssertFalse(declared.showsScrolledAway(field(b), in: b), "端を申告する一覧は申告に従う")
    }

    /// 前のステップで上へ送った後の `scroll: .up` は、バーの裏の欄を1本引き出してから見つかったにする。控えの無い回は撃たない
    func testTheNextSearchBringsAFieldOutFromUnderTheBar() async {
        func drags(afterScrolling: Bool) async -> Int {
            let driver = FakeAppDriver(name: "primary", log: CallLog(), snapshotElements: [form(offset: 163).elements, form(offset: 20).elements])
            driver.screenOverride = FTRect(x: 0, y: 0, width: 375, height: 667)
            driver.advancesOnSends = true
            let executor = StepExecutor(driver: driver, releasesScrollTouch: true, isAndroid: false, tunables: RunTunables())
            if afterScrolling { executor.declaredEdgeDeparture.scrolledContent.record(before: form(offset: 0), after: form(offset: 163)) }
            let outcome = await executor.execute(FlowStep(action: "scrollTo", locator: FlowLocator(id: "field_first"), direction: "down", maxSwipes: 4,
                                                          occlusionGuard: false))
            guard case .passed = outcome.status else { XCTFail("\(outcome.status)"); return -1 }
            return driver.dragCalls.count
        }
        let after = await drags(afterScrolling: true), fresh = await drags(afterScrolling: false)
        XCTAssertGreaterThanOrEqual(after, 1)
        XCTAssertEqual(fresh, 0)
    }

    // MARK: バーに付いた帯

    /// 実測の形: 帯は木では文字の枠 (8,82 147x20) だけ。大きい題のバーは 20..126 → 払うと 20..74
    private func collapsing(bar: Double, band: Double? = 8, rowY: Double, bandInList: Bool = false, listY: Double = 0) -> SnapshotResponse {
        var tree = [el(1, "navigationBar", id: "bar", 0, 20, 375, bar - 20, depth: 1),
                    el(2, "collectionView", 0, listY, 375, 667 - listY, depth: 1, scrollable: true)]
        if let band, bandInList { tree.append(el(3, "staticText", id: "txt_band", label: "band", 8, bar + band, 147, 20, depth: 2)) }
        tree.append(el(4, "button", id: "row", label: "row", 16, rowY, 343, 52, depth: 2))
        if let band, !bandInList { tree.append(el(5, "staticText", id: "txt_band", label: "band", 8, bar + band, 147, 20, depth: 1)) }
        return snap(tree, 375, 667)
    }
    private func hold(_ now: SnapshotResponse, _ before: SnapshotResponse?) -> Double? {
        TapTargetGeometry.topEdgeHoldBottom(now.elements.first { $0.identifier == "row" }!, in: now, previous: before)
    }

    func testARowUnderTheBandAttachedToTheBarIsHeld() {
        let before = collapsing(bar: 126, rowY: 400)
        XCTAssertEqual(hold(collapsing(bar: 74, rowY: 56), before), 102, "中心 82 はバーの外・帯の中")
        XCTAssertEqual(hold(collapsing(bar: 74, rowY: 56), collapsing(bar: 74, rowY: 400)), 102, "バーの大きさが変わらない回")
        XCTAssertNil(hold(collapsing(bar: 74, rowY: 56), nil), "まだ払っていない = 動かない証拠が無い")
        XCTAssertNil(hold(collapsing(bar: 74, band: nil, rowY: 56), collapsing(bar: 126, band: nil, rowY: 400)), "帯の無い画面")
    }

    func testRowsThatAreVisibleOrNotUnderABandAreNotHeld() {
        let before = collapsing(bar: 126, rowY: 400)
        XCTAssertNil(hold(collapsing(bar: 74, rowY: 90), before), "中心 116 は帯の下に見えている")
        XCTAssertNil(hold(collapsing(bar: 74, rowY: 56, bandInList: true), collapsing(bar: 126, rowY: 400, bandInList: true)), "一覧の中の見出し")
        XCTAssertNil(hold(collapsing(bar: 74, band: 60, rowY: 116), collapsing(bar: 74, band: 60, rowY: 400)), "行が丸ごと入る隙間の下の浮いた文字")
        XCTAssertNil(hold(collapsing(bar: 74, rowY: 56), collapsing(bar: 74, band: 40, rowY: 400)), "バーからの距離が変わった = 固定でない")
        XCTAssertNil(hold(collapsing(bar: 74, rowY: 56), collapsing(bar: 74, rowY: 56)), "対象も動いていない")
        XCTAssertNil(hold(collapsing(bar: 74, rowY: 84, listY: 110), collapsing(bar: 74, rowY: 400, listY: 110)), "一覧が固定ヘッダの下から始まる")
    }

    // MARK: 始点の外のシートの暗幕(Flutter・Android)

    /// 実測 Pixel 3a: 暗幕 (0,0 1080x653)・画面 1080x2220・始点 (540,666) はシートの上端の余白
    private func flutterSheet(scrimHeight: Double = 653, dismiss: Bool = true, first: Int = 13) -> [ElementInfo] {
        var tree = [el(1, "other", label: "Scrim", 0, 0, 1080, scrimHeight, depth: 1, state: dismiss ? ["dismiss"] : nil, clickable: true),
                    el(2, "staticText", id: "txt_sheet_title", label: "シートの見出し", 400, 697, 280, 55, depth: 1),
                    el(3, "scrollView", 0, 930, 1080, 1290, depth: 1, scrollable: true, actions: ["up", "down"])]
        for i in 0..<6 {
            let y = 930 + Double(i) * 154
            tree.append(el(10 + i, "button", id: "row_sheet_\(first + i)", 0, y, 1080, 154, depth: 2, clickable: true))
        }
        return tree
    }
    private let behindSheet: [ElementInfo] = {
        var button = ElementInfo(ref: 1, type: "button", identifier: "btn_open_sheet", label: "シートを開く", value: nil, placeholder: nil, enabled: true,
                                 frame: FTRect(x: 40, y: 1200, width: 400, height: 130), depth: 1)
        button.clickable = true
        return [button]
    }()

    private func tapUpward(_ target: String, _ trees: [[ElementInfo]]) async -> (StepOutcome, FakeAppDriver) {
        let driver = FakeAppDriver(name: "primary", log: CallLog(), snapshotElements: trees)
        driver.screenOverride = FTRect(x: 0, y: 0, width: 1080, height: 2220)
        driver.advancesOnSends = true
        let executor = StepExecutor(driver: driver, releasesScrollTouch: true, isAndroid: true, tunables: RunTunables(), uiFramework: .flutter)
        let outcome = await executor.execute(FlowStep(action: "tap", locator: FlowLocator(id: target), direction: "down", maxSwipes: 4,
                                                      occlusionGuard: false))
        return (outcome, driver)
    }

    func testASheetClosedByASwipeThatStartedBelowItsScrimStopsTheSearch() async {
        let (outcome, driver) = await tapUpward("btn_open_sheet", [flutterSheet(), behindSheet])
        guard case .failed(let message) = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertTrue(message.description.contains("it was gone, so the search stopped"), message.description)
        XCTAssertFalse(driver.log.entries.contains { $0.hasPrefix("primary.tap") }, "裏を押した")
    }

    /// 3ボタンのナビゲーションの実機: システムバーの帯はどの画面の木にも居る = 残っていても「シートが開いたまま」の根拠にしない
    func testASystemBarThatStaysDoesNotHideTheClosedSheet() async {
        let bar = el(90, id: "navigationBarBackground", 0, 2176, 1080, 44, depth: 1)
        let (outcome, driver) = await tapUpward("btn_open_sheet", [flutterSheet() + [bar], behindSheet + [bar]])
        guard case .failed(let message) = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertTrue(message.description.contains("it was gone, so the search stopped"), message.description)
        XCTAssertFalse(driver.log.entries.contains { $0.hasPrefix("primary.tap") }, "裏を押した")
    }

    func testASheetThatStaysOpenKeepsTheSearchGoing() async {
        let (outcome, _) = await tapUpward("row_sheet_8", [flutterSheet(), flutterSheet(first: 8)])
        guard case .passed = outcome.status else { return XCTFail("\(outcome.status)") }
    }

    /// 1本目で画面いっぱいに広がり(暗幕が木から消える)、次の1本で見えている行が総入れ替えになっても、同じ枠の一覧が残る = 開いたまま
    func testAnExpandedSheetWhoseRowsAllChangedKeepsTheSearchGoing() async {
        func expanded(_ first: Int) -> [ElementInfo] {
            [el(3, "scrollView", 0, 100, 1080, 2120, depth: 1, scrollable: true, actions: ["up", "down"])] + (0..<6).map {
                el(10 + $0, "button", id: "row_sheet_\(first + $0)", 0, 100 + Double($0) * 154, 1080, 154, depth: 2, clickable: true)
            }
        }
        let (outcome, _) = await tapUpward("row_sheet_33", [flutterSheet(), expanded(17), expanded(30)])
        guard case .passed = outcome.status else { return XCTFail("\(outcome.status)") }
    }

    func testTheSheetScrimIsRecordedAndGoneOnlyWithEvidence() throws {
        let screen = (1080.0, 2220.0)
        let open = snap(flutterSheet(), screen.0, screen.1)
        let start = ScrollStartCover.androidDefaultSwipeStart(finger: .down, intent: .search, screen: open.screen)
        XCTAssertNil(ScrollStartCover.coverUnderSearchStart(in: open, at: start, vertical: true), "始点は暗幕の外 = 既存の控えは立たない")
        let cover = try XCTUnwrap(AndroidSearchCover(sheetScrimIn: open))
        XCTAssertNil(AndroidSearchCover(sheetScrimIn: snap(flutterSheet(dismiss: false), screen.0, screen.1)), "dismiss を申告しない上端の大きな押せる絵")
        XCTAssertFalse(ScrollSearchVerdict.androidCoverGone(cover, now: snap(flutterSheet(scrimHeight: 500), screen.0, screen.1)), "シートが広がった")
        XCTAssertFalse(ScrollSearchVerdict.androidCoverGone(cover, now: snap(Array(flutterSheet().dropFirst()), screen.0, screen.1)),
                       "暗幕だけ消えてシートの中身が残る(画面いっぱいへ広がった)")
        XCTAssertFalse(ScrollSearchVerdict.androidCoverGone(cover, now: snap([], screen.0, screen.1)))
        XCTAssertTrue(ScrollSearchVerdict.androidCoverGone(cover, now: snap(behindSheet, screen.0, screen.1)))
        // View(#touch_outside = 全面)は従来の控え・RN(全面の押せる面の後ろにシートの中身)は控えない
        let outside = el(1, id: "touch_outside", 0, 0, 1080, 2220, depth: 1, clickable: true)
        XCTAssertNil(AndroidSearchCover(sheetScrimIn: snap([outside] + flutterSheet().dropFirst(), screen.0, screen.1)))
    }

    /// 固定コーパスの実アプリの木では1件も控えない(控えた物が消えると探索を止める = 誤った赤の元)
    func testRealAppCorpusRecordsNoSheetScrim() throws {
        let dir = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Fixtures/RealAppSnapshots")
        let files = try FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil).filter { $0.pathExtension == "json" }
        XCTAssertGreaterThan(files.count, 40)
        for file in files {
            let snapshot = try JSONDecoder().decode(SnapshotResponse.self, from: Data(contentsOf: file))
            XCTAssertNil(AndroidSearchCover(sheetScrimIn: snapshot), file.lastPathComponent)
        }
    }
}
