// ブラウザのページの中の一覧を探す払いの置き場(`StepExecutor.searchPageCheck`・`WebPageLane.innerAreaCarryingTarget`・`reverseDragPullsPage`)。
// 破ると: 先頭のページの上を払って再読み込みさせ、押した結果が消えたまま ✅ になる / 途中の一覧を「先頭」と断って在る行が赤になる

import XCTest
@testable import FTCore

/// 一覧 `#list`(と `other` があれば `#other` = 行の名前は「別行N」)を持つページ。申告はページも一覧も常に「上へは動かせない」(`declares` の id だけ「動かせる」)。指を下へ払ってページも一覧も動かなければ `pulled`(再読み込み)
private final class PageWithListDriver: AppDriver {
    static let page = FTRect(x: 0, y: 300, width: 1280, height: 2500), screen = FTRect(x: 0, y: 0, width: 1280, height: 2800)
    let listFrame: FTRect
    let pageMax: Int, listMax = 40
    var listAt: Int, pageAt = 0
    var reply: (PageWithListDriver, FTSwipeDirection) -> WebPageEdgeReply? = { _, _ in nil }
    /// 画面の外の行の実座標を木に添える(Chrome と同じ)
    var hints = false
    var other: (frame: FTRect, at: Int)?
    var declares: Set<String> = []
    /// `#other` の中で、読むたびに変わる時計
    var ticks = false
    private var reads = 0
    private(set) var starts: [Double] = [], pulled = 0
    init(list: FTRect, listAt: Int, pageMax: Int = 0) { listFrame = list; self.listAt = listAt; self.pageMax = pageMax }

    /// 一覧の位置(px。原点はページの左上)
    var area: FTRect { FTRect(x: 0, y: listFrame.y - Self.page.y, width: listFrame.width, height: listFrame.height) }
    /// まだ上へ動く一覧の位置(px。原点はページの左上)
    var movingUp: [FTRect] {
        (listAt > 0 ? [area] : []) + (other.map { $0.at > 0 ? [FTRect(x: 0, y: $0.frame.y - Self.page.y, width: $0.frame.width, height: $0.frame.height)] : [] } ?? [])
    }
    private var listNow: FTRect { FTRect(x: 0, y: listFrame.y - Double(pageAt) * 400, width: listFrame.width, height: listFrame.height) }

    func webPageEdge(toward finger: FTSwipeDirection, motionSeconds: Double) async -> WebPageEdgeReply? { reply(self, finger) }
    func status() async throws -> StatusResponse { StatusResponse(ready: true, device: "fake", osVersion: "-", sessionBundleID: nil) }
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
    func swipe(_ direction: FTSwipeDirection) async throws { try await swipe(direction, intent: .search, path: nil) }
    func swipe(_ direction: FTSwipeDirection, intent: FTSwipeIntent, path: FTSwipePath?) async throws {
        send(direction, from: path?.fromY ?? ScrollStartCover.androidDefaultSwipeStart(finger: direction, intent: intent, screen: Self.screen).y)
    }
    func drag(fromX: Double, fromY: Double, toX: Double, toY: Double, pressSeconds: Double, durationSeconds: Double) async throws {
        send(toY < fromY ? .up : .down, from: fromY)
    }
    private func send(_ direction: FTSwipeDirection, from y: Double) {
        starts.append(y)
        let step = direction == .up ? 1 : -1
        if y >= listNow.y, y <= listNow.y + listNow.height, (0...listMax).contains(listAt + step) { listAt += step
        } else if let other, y >= other.frame.y, y <= other.frame.y + other.frame.height, (0...listMax).contains(other.at + step) { self.other?.at += step
        } else if (0...pageMax).contains(pageAt + step) { pageAt += step
        } else if direction == .down { pulled += 1 }
    }
    func snapshot() async throws -> SnapshotResponse {
        func area(_ ref: Int, _ id: String, _ type: String, _ frame: FTRect, depth: Int) -> ElementInfo {
            ElementInfo(ref: ref, type: type, identifier: id, label: nil, value: nil, placeholder: nil, enabled: true, frame: frame, depth: depth,
                        scrollable: true, scrollActions: ["forward", "down"] + (declares.contains(id) ? ["backward", "up"] : []))
        }
        func text(_ ref: Int, _ label: String, y: Double, depth: Int) -> ElementInfo {
            ElementInfo(ref: ref, type: "staticText", identifier: nil, label: label, value: nil, placeholder: nil, enabled: true,
                        frame: FTRect(x: 20, y: y, width: 300, height: 56), depth: depth)
        }
        func visible(_ y: Double) -> Bool { y >= Self.page.y && y + 56 <= Self.page.y + Self.page.height }
        var elements = [area(1, "page", "webView", Self.page, depth: 1)]
        for paragraph in 0..<12 {
            let y = 320 + Double(paragraph - pageAt) * 400
            let covered = [listNow, other?.frame].contains { $0.map { y + 56 > $0.y && y < $0.y + $0.height } ?? false }
            if visible(y), !covered { elements.append(text(100 + paragraph, "段落\(paragraph)", y: y, depth: 2)) }
        }
        var outside: [ElementInfo] = []
        if let shown = ScrollGeometry.intersection(listNow, Self.page) { elements.append(area(2, "list", "other", shown, depth: 2)) }
        for row in 0...(listMax + 4) {
            let y = listNow.y + 60 + Double(row - listAt) * 200
            if y >= listNow.y, y + 56 <= listNow.y + listNow.height, visible(y) {
                elements.append(text(200 + row, "行\(row)", y: y, depth: 3))
            } else { outside.append(text(400 + row, "行\(row)", y: y, depth: 3)) }
        }
        if let other {
            elements.append(area(3, "other", "other", other.frame, depth: 2))
            reads += 1
            if ticks { elements.append(text(700, "時計\(reads)", y: other.frame.y + 380, depth: 3)) }
            for row in 0...(listMax + 4) {
                let y = other.frame.y + 60 + Double(row - other.at) * 200
                if y >= other.frame.y, y + 56 <= other.frame.y + other.frame.height { elements.append(text(600 + row, "別行\(row)", y: y, depth: 3)) }
            }
        }
        return SnapshotResponse(sessionBundleID: nil, screen: Self.screen, elements: elements, truncatedCount: 0, offscreen: hints ? outside : nil)
    }
}

final class WebPageAreaSearchTests: XCTestCase {
    /// 画面ちょうどのページの下側(中央に掛からない)・中央を覆う一覧
    private static let below = FTRect(x: 0, y: 1700, width: 1280, height: 1000), middle = FTRect(x: 0, y: 700, width: 1280, height: 1600)

    private func run(_ driver: PageWithListDriver, _ label: String, _ finger: String, frame: String? = nil, maxSwipes: Int = 12) async -> StepOutcome {
        var step = FlowStep(action: "scrollTo", locator: FlowLocator(label: label), direction: finger, maxSwipes: maxSwipes)
        step.scrollFrame = frame.map { FlowLocator(id: $0) }
        return await StepExecutor(driver: driver, isAndroid: true, tunables: RunTunables()).execute(step)
    }
    private func failure(_ outcome: StepOutcome) -> String {
        guard case .failed(let text) = outcome.status else { return "" }
        return text
    }
    private func asideReply(_ driver: PageWithListDriver, _ finger: FTSwipeDirection) -> WebPageEdgeReply? {
        finger == .up ? nil : driver.listAt > 0 ? WebPageEdgeReply(answer: .canMoveAside, areas: [driver.area]) : WebPageEdgeReply(answer: .atEdge)
    }

    /// 動くのが中央の外の一覧だけなら、その中を払って探す。ページは引っ張らない
    func testAnUpwardSearchSwipesInsideTheOnlyAreaThatMoves() async {
        for (label, found) in [("行2", true), ("無い", false)] {
            let driver = PageWithListDriver(list: Self.below, listAt: 6)
            driver.reply = asideReply
            let text = failure(await run(driver, label, "down"))
            XCTAssertEqual(text.isEmpty, found, text)
            XCTAssertEqual(driver.pulled, 0, "\(label): ページを引っ張った")
            XCTAssertGreaterThan(driver.starts.count, 0)
            XCTAssertTrue(driver.starts.allSatisfy { $0 >= 1700 }, "\(driver.starts)")
        }
    }

    /// 動く枠が2つ以上でも、既定の始点が乗る枠・無ければ「まだ送れる」と申告するただ1つの枠なら払う。片方が先頭に着いたら残りへ移る
    func testAmongSeveralMovingAreasTheOneThatCanBeChosenIsSearched() async {
        let atStart = FTRect(x: 0, y: 400, width: 1280, height: 900), offStart = FTRect(x: 0, y: 950, width: 1280, height: 500)
        for (list, declares, label) in [(atStart, Set<String>(), "行2"), (offStart, ["other"], "別行2"), (atStart, [], "別行2")] {
            let driver = PageWithListDriver(list: list, listAt: 6)
            driver.other = (Self.below, 6)
            driver.declares = declares
            driver.reply = asideOfMoving
            let text = failure(await run(driver, label, "down", maxSwipes: 20))
            XCTAssertEqual(text, "", "\(label) \(declares)")
            XCTAssertEqual(driver.pulled, 0)
        }
    }

    /// 画面の中央に別の一覧があっても、動いたかは払った一覧で比べる。その別の一覧の中の時計は動いたと数えない(先頭に着いたら止まる)
    func testMotionIsReadInTheAreaThatWasSwiped() async {
        for hints in [false, true] {
            for (label, found) in [("行2", true), ("無い", false)] {
                let driver = PageWithListDriver(list: Self.below, listAt: 6)
                driver.other = (FTRect(x: 0, y: 950, width: 1280, height: 500), 0)
                driver.ticks = !found
                driver.hints = hints
                driver.reply = asideOfMoving
                let text = failure(await run(driver, label, "down", maxSwipes: 20))
                XCTAssertEqual(text.isEmpty, found, "hints=\(hints) \(text)")
                XCTAssertEqual(driver.pulled, 0)
                XCTAssertFalse(text.contains("nothing moved") || text.contains("Raise maxSwipes"), text)
                if !found { XCTAssertEqual(driver.starts.prefix { $0 >= 1700 }.count >= 6, true, "\(driver.starts)") }
            }
        }
    }

    /// 反例: 動く枠が2つで決め手が無ければ払わない。「先頭に居る」と言わず、不在の検証も緑にせず、枠を名指しする
    func testUndecidedAreasAreNamedAndAbsenceIsNotVerified() async {
        var absent = FlowStep(assert: "notExists", locator: FlowLocator(label: "行2"), direction: "down", maxSwipes: 8)
        absent.timeout = 0.1
        for (step, headline) in [(FlowStep(action: "scrollTo", locator: FlowLocator(label: "行2"), direction: "down", maxSwipes: 8), "element not found"),
                                 (absent, "absence not verified")] {
            let driver = PageWithListDriver(list: FTRect(x: 0, y: 950, width: 1280, height: 500), listAt: 6)
            driver.other = (Self.below, 6)
            driver.reply = asideOfMoving
            let text = failure(await StepExecutor(driver: driver, isAndroid: true, tunables: RunTunables()).execute(step))
            XCTAssertEqual(driver.starts, [])
            XCTAssertTrue(text.hasPrefix(headline), text)
            XCTAssertTrue(text.contains("no swipe was sent") && text.contains("(#list, #other)") && text.contains("scrollFrame:"), text)
            XCTAssertFalse(text.contains("reports it is at its top") || text.contains("scrollUp()"), text)
        }
    }

    /// 払える余地の無い枠も「先頭」ではない。先に決まった理由(前面のアプリの交代・断り)は上書きしない
    func testAnAreaWithoutRoomIsNotTheTop() {
        let step = FlowStep(action: "select", locator: FlowLocator(label: "行2"), direction: "down")
        var result = ScrollSearchResult(found: false, fallback: nil, viaXCUITest: false, hintJumps: 0, swipes: 3, stoppedUnmoving: true)
        let held = WebPageLane.HeldAreas(names: ["#list"], noRoom: true)
        let stopped = WebPageLane.heldByAreas(result, held: held, step: step)
        XCTAssertTrue(ScrollSearchVerdict.searchStoppedWithoutLooking(stopped))
        XCTAssertTrue(stopped.immediateRefusal?.contains("after scroll 3") == true && stopped.immediateRefusal?.contains("(#list) leaves no room") == true)
        result.appLeftForeground = "com.example.other"
        XCTAssertNil(WebPageLane.heldByAreas(result, held: held, step: step).immediateRefusal)
    }

    private func asideOfMoving(_ driver: PageWithListDriver, _ finger: FTSwipeDirection) -> WebPageEdgeReply? {
        finger == .up ? nil : driver.movingUp.isEmpty ? WebPageEdgeReply(answer: .atEdge) : WebPageEdgeReply(answer: .canMoveAside, areas: driver.movingUp)
    }

    /// 反例: ページの言う枠が木のどれとも合わない答えでは1本も払わず、先頭とも言わない
    func testWithoutKnowingWhichAreaMovesNothingIsSwiped() async {
        for area in [nil, FTRect(x: 0, y: 0, width: 1280, height: 300)] {
            let driver = PageWithListDriver(list: Self.below, listAt: 6)
            driver.reply = { _, finger in finger == .down ? WebPageEdgeReply(answer: .canMoveAside, areas: [area].compactMap { $0 }) : nil }
            let text = failure(await run(driver, "行2", "down"))
            XCTAssertEqual(driver.starts, [])
            XCTAssertTrue(text.contains("nothing tells which scroll area"), text)
        }
    }

    /// 名指しの一覧が途中に居れば、「先頭に居る」という古い申告で断らない。中央に掛からない一覧も同じ
    func testANamedListThatCanMoveIsSearchedUpwards() async {
        for (frame, answer) in [(Self.middle, WebPageEdgeAnswer.canMoveInside), (Self.below, .canMoveAside)] {
            let driver = PageWithListDriver(list: frame, listAt: 6)
            driver.reply = { driver, _ in
                driver.listAt > 0 ? WebPageEdgeReply(answer: answer, areas: [driver.area]) : WebPageEdgeReply(answer: .atEdge)
            }
            let text = failure(await run(driver, "行2", "down", frame: "list"))
            XCTAssertEqual(text, "", "\(answer)")
            XCTAssertEqual(driver.pulled, 0)
        }
    }

    /// 反例: 一覧が本当に先頭・答えが無い・別の枠の答えなら、申告どおり払わない
    func testANamedListAtItsTopIsStillNotSwiped() async {
        let elsewhere = FTRect(x: 0, y: 2100, width: 1280, height: 300)
        for (at, reply) in [(0, WebPageEdgeReply(answer: .atEdge)), (6, nil), (6, WebPageEdgeReply(answer: .canMoveInside, areas: [elsewhere])),
                            (6, WebPageEdgeReply(answer: .canMoveAside, areas: [PageWithListDriver(list: Self.middle, listAt: 0).area]))] {
            let driver = PageWithListDriver(list: Self.middle, listAt: at)
            driver.reply = { _, _ in reply }
            let text = failure(await run(driver, "無い", "down", frame: "list"))
            XCTAssertFalse(text.isEmpty)
            XCTAssertEqual(driver.starts, [], "\(String(describing: reply))")
        }
    }

    /// 一覧ごと動いた対象は、続きも一覧の中から送る(一覧の下端の外から始めると一覧は動かない)。最初に動かしたのが縁からの払い直しでも同じ
    func testTheLongDragStartsInsideTheListThatCarriesTheTarget() async {
        let driver = PageWithListDriver(list: Self.middle, listAt: 0)
        driver.hints = true
        let text = failure(await run(driver, "行20", "up", maxSwipes: 30))
        XCTAssertEqual(text, "")
        let sinceTheListMoved = driver.starts.drop { $0 >= 2300 }
        XCTAssertGreaterThan(sinceTheListMoved.count, 3)
        XCTAssertTrue(sinceTheListMoved.allSatisfy { $0 < 2300 }, "\(driver.starts)")
    }

    private func tree(listAt: Int, pageAt: Int = 0) async throws -> SnapshotResponse {
        let driver = PageWithListDriver(list: Self.middle, listAt: listAt, pageMax: 5)
        driver.hints = true
        driver.pageAt = pageAt
        return try await driver.snapshot()
    }

    /// 反例: 対象が一覧と一緒に動いていない(一覧の外に居る)・動いたのがページなら、ページ自身を送る
    func testATargetOutsideTheListIsNotSearchedInsideIt() async throws {
        let before = try await tree(listAt: 0), listMoved = try await tree(listAt: 1), pageMoved = try await tree(listAt: 0, pageAt: 1)
        func area(_ label: String, _ after: SnapshotResponse, extra: Bool = false) -> FTRect? {
            var trees = [before, after]
            if extra {
                let footer = ElementInfo(ref: 900, type: "staticText", identifier: nil, label: "末尾", value: nil, placeholder: nil, enabled: true,
                                         frame: FTRect(x: 20, y: 6000, width: 300, height: 56), depth: 2)
                trees = trees.map { var tree = $0; tree.offscreen = (tree.offscreen ?? []) + [footer]; return tree }
            }
            return WebPageLane.innerAreaCarryingTarget(step: FlowStep(action: "scrollTo", locator: FlowLocator(label: label), direction: "up"),
                                                       before: trees[0], after: trees[1])
        }
        XCTAssertEqual(area("行20", listMoved), Self.middle)
        XCTAssertNil(area("末尾", listMoved, extra: true))
        XCTAssertNil(area("行20", pageMoved))
        XCTAssertNil(area("行20", before))
        // 本文に合わせて自分で送られる目次: 対象は横に並んでいない
        func besideContents(_ tree: SnapshotResponse, targetX: Double) -> SnapshotResponse {
            var tree = tree
            tree.elements = tree.elements.map { var e = $0; if e.identifier == "list" { e.frame.width = 400 }; return e }
            tree.offscreen = tree.offscreen?.map { var e = $0; e.frame.x = targetX; return e }
            return tree
        }
        func contents(targetX: Double) -> FTRect? {
            WebPageLane.innerAreaCarryingTarget(step: FlowStep(action: "scrollTo", locator: FlowLocator(label: "行20"), direction: "up"),
                                                before: besideContents(before, targetX: targetX), after: besideContents(listMoved, targetX: targetX))
        }
        XCTAssertNotNil(contents(targetX: 20))
        XCTAssertNil(contents(targetX: 700))
    }

    /// 逆走査が一覧の先頭に着いたら、ページを引っ張る前に止まる
    func testTheReverseSweepStopsBeforePullingThePage() async throws {
        for at in [0, 2] {
            let driver = PageWithListDriver(list: Self.middle, listAt: at)
            driver.reply = { driver, _ in
                driver.listAt > 0 ? WebPageEdgeReply(answer: .canMoveInside, areas: [driver.area]) : WebPageEdgeReply(answer: .atEdge)
            }
            let executor = StepExecutor(driver: driver, isAndroid: true, tunables: RunTunables())
            var phase = StepExecutor.PhaseAccumulator()
            let found = try await executor.reverseSweep(step: FlowStep(action: "scrollTo", locator: FlowLocator(label: "無い"), direction: "up"),
                                                        container: Self.middle, searching: .up, start: nil, maxDrags: 6, phase: &phase)
            XCTAssertNil(found)
            XCTAssertEqual(driver.listAt, 0)
            XCTAssertEqual(driver.starts.count, at)
            XCTAssertEqual(driver.pulled, 0)
        }
    }

    /// 動かなくなって終わった探索でも、ページが末尾と答えたら中の一覧を名指しする。答えが無ければ従来の文
    func testASearchThatStoppedMovingNamesTheListInsideTheEndedPage() async {
        for answers in [true, false] {
            let driver = PageWithListDriver(list: FTRect(x: 0, y: 400, width: 1280, height: 900), listAt: 0, pageMax: 4)
            driver.reply = { driver, finger in
                guard answers else { return nil }
                return WebPageEdgeReply(answer: finger == .up && driver.pageAt == driver.pageMax ? .pageAtEnd : .canMove)
            }
            let text = failure(await run(driver, "無い", "up", maxSwipes: 20))
            XCTAssertEqual(text.contains("the web page reached its end"), answers, text)
            XCTAssertEqual(text.contains("name #list with scrollFrame:"), answers, text)
            XCTAssertEqual(text.contains("the scroll area reached its end"), !answers, text)
        }
    }
}
