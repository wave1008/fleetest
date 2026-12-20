// 送り・scrollFrame の経路の小さな直し(暗幕の上の始点・OI-411 / 412 と、横の容器の軸・端の申告・型の呼び名)の判定を固定する

import XCTest
@testable import FTCore

final class ScrollRoutePolishTests: XCTestCase {

    private let screen = FTRect(x: 0, y: 0, width: 400, height: 800)

    private func el(_ ref: Int, _ type: String = "other", id: String? = nil, frame: FTRect, depth: Int = 1,
                    scrollable: Bool? = nil, actions: [String]? = nil, clickable: Bool? = nil) -> ElementInfo {
        ElementInfo(ref: ref, type: type, identifier: id, label: nil, value: nil, placeholder: nil, enabled: true,
                    frame: frame, depth: depth, scrollable: scrollable, scrollActions: actions, clickable: clickable)
    }

    private func snap(_ elements: [ElementInfo]) -> SnapshotResponse {
        SnapshotResponse(sessionBundleID: nil, screen: screen, elements: elements, truncatedCount: 0)
    }

    private func locator(id: String? = nil, type: String? = nil) -> FlowLocator {
        var l = FlowLocator(); l.id = id; l.type = type; return l
    }

    // MARK: 横のカルーセルを縦の唯一の容器と読まない

    /// カルーセル(横に並ぶタグ + 中の文字が別の段にずれる)。木全体で並びを見ると決まらず「縦の唯一の容器」に数えられた
    private var carouselTree: [ElementInfo] {
        [el(1, id: "carousel", frame: FTRect(x: 0, y: 700, width: 400, height: 60), depth: 1, scrollable: true),
         el(2, "button", id: "tag_1", frame: FTRect(x: 0, y: 700, width: 100, height: 60), depth: 2),
         el(3, "staticText", frame: FTRect(x: 10, y: 730, width: 40, height: 20), depth: 3),
         el(4, "button", id: "tag_2", frame: FTRect(x: 110, y: 700, width: 100, height: 60), depth: 2),
         el(5, "staticText", frame: FTRect(x: 120, y: 730, width: 40, height: 20), depth: 3),
         el(6, "button", id: "tag_3", frame: FTRect(x: 220, y: 700, width: 100, height: 60), depth: 2),
         el(7, "staticText", frame: FTRect(x: 230, y: 730, width: 40, height: 20), depth: 3)]
    }

    func testHorizontalCarouselIsNotTheOnlyVerticalContainer() {
        XCTAssertNil(ContainerGeometry.uniqueScrollContainer(in: snap(carouselTree), vertical: true))
        XCTAssertNil(StepExecutor.directionMatchedScrollFrameCandidate(in: snap(carouselTree), vertical: true))
    }

    func testVerticalListStillCountsAsTheOnlyVerticalContainer() {
        let list = [el(1, id: "list", frame: FTRect(x: 0, y: 0, width: 400, height: 600), depth: 1, scrollable: true),
                    el(2, "button", frame: FTRect(x: 0, y: 0, width: 400, height: 50), depth: 2),
                    el(3, "button", frame: FTRect(x: 0, y: 60, width: 400, height: 50), depth: 2),
                    el(4, "button", frame: FTRect(x: 0, y: 120, width: 400, height: 50), depth: 2)]
        XCTAssertEqual(ContainerGeometry.uniqueScrollContainer(in: snap(list), vertical: true)?.ref, 1)
    }

    // MARK: OI-411 flick の枠取り

    private var columnAndPager: [ElementInfo] {
        [el(3, frame: FTRect(x: 16, y: 142, width: 370, height: 682), scrollable: true, actions: ["up", "down"]),
         el(4, id: "pager_main", frame: FTRect(x: 16, y: 142, width: 370, height: 240), scrollable: true,
            actions: ["left", "right"])]
    }

    func testFlickResolutionMovesPastAFirstMatchThatCannotMoveOnTheAxis() {
        let tree = snap(columnAndPager)
        let l = locator(type: "other")
        XCTAssertEqual(ScrollFrameResolution.resolve(l, in: tree)?.ref, 3)
        XCTAssertEqual(ScrollFrameResolution.resolve(l, in: tree, vertical: false)?.ref, 4)
        XCTAssertEqual(ScrollFrameResolution.resolve(l, in: tree, vertical: true)?.ref, 3)
    }

    /// in-app の木(向きの申告なし)は内容の広さで決める。値は E2EX-CMP の iOS・inapp-boost の実測(縦の列は中身 = 見えている広さ)
    func testFlickResolutionUsesTheScrollExtentWhenNothingDeclaresTheAxis() {
        var column = el(3, frame: FTRect(x: 16, y: 142, width: 370, height: 682), scrollable: true)
        column.scrollExtent = ScrollExtent(offsetX: 0, offsetY: 0, contentWidth: 370, contentHeight: 682, visibleWidth: 370, visibleHeight: 682)
        var pager = el(4, id: "pager_main", frame: FTRect(x: 16, y: 142, width: 370, height: 240), scrollable: true)
        pager.scrollExtent = ScrollExtent(offsetX: 0, offsetY: 0, contentWidth: 1850, contentHeight: 240, visibleWidth: 370, visibleHeight: 240)
        let l = locator(type: "other")
        XCTAssertEqual(ScrollFrameResolution.resolve(l, in: snap([column, pager]), vertical: false)?.ref, 4, "横に払う = 横に送れるページャへ移す")
        XCTAssertEqual(ScrollFrameResolution.resolve(l, in: snap([column, pager]), vertical: true)?.ref, 3, "縦に送れる一致が無ければ先頭のまま")
        var tallColumn = column
        tallColumn.scrollExtent?.contentWidth = 900
        XCTAssertEqual(ScrollFrameResolution.resolve(l, in: snap([tallColumn, pager]), vertical: false)?.ref, 3, "先頭も横に送れるなら先頭のまま")
        var unknown = column
        unknown.scrollExtent = nil
        XCTAssertEqual(ScrollFrameResolution.resolve(l, in: snap([unknown, pager]), vertical: false)?.ref, 3, "先頭の広さが無ければ言わない")
    }

    func testFlickResolutionKeepsTheFirstWhenNothingDeclaresTheAxis() {
        let tree = snap([el(3, frame: FTRect(x: 0, y: 0, width: 300, height: 600), scrollable: true, actions: ["up", "down"]),
                         el(4, frame: FTRect(x: 0, y: 0, width: 300, height: 200), scrollable: true)])
        XCTAssertEqual(ScrollFrameResolution.resolve(locator(type: "other"), in: tree, vertical: false)?.ref, 3)
    }

    func testOtherAxisNoteNamesTheAxisOnlyWhenDeclared() {
        let tree = snap(columnAndPager)
        XCTAssertNotNil(StepExecutor.scrollFrameOtherAxisNote(tree.elements[0], in: tree, vertical: false))
        XCTAssertNil(StepExecutor.scrollFrameOtherAxisNote(tree.elements[1], in: tree, vertical: false))
    }

    // MARK: 暗幕の上に始点が落ちる払い

    func testFullScreenClickableAtTheCentreIsAScrim() {
        let tree = snap([el(1, id: "touch_outside", frame: screen, clickable: true),
                         el(2, id: "sheet_list", frame: FTRect(x: 0, y: 500, width: 400, height: 300), scrollable: true)])
        XCTAssertEqual(ScrollStartCover.coveringScrim(in: tree)?.ref, 1)
    }

    /// E2EX-Android のボトムシート(回帰の退行): 一覧はシートの中で画面の中心より下。探索の払い(指が上)はブリッジ既定の
    /// 始点 0.7 = 一覧の上なので注記しない。端送り(画面中央から撃つ)と指が下の払い(始点 0.3 = 暗幕の上)は注記する
    func testScrimIsJudgedAtTheBridgeDefaultStartPoint() {
        let tree = snap([el(1, id: "touch_outside", frame: screen, clickable: true),
                         el(2, id: "recycler_sheet_rows", frame: FTRect(x: 0, y: 500, width: 400, height: 300), scrollable: true)])
        func at(_ finger: FTSwipeDirection, _ intent: FTSwipeIntent) -> Int? {
            ScrollStartCover.coveringScrim(
                in: tree, at: ScrollStartCover.androidDefaultSwipeStart(finger: finger, intent: intent, screen: screen))?.ref
        }
        XCTAssertNil(at(.up, .search), "始点 y=560 は一覧の上")
        XCTAssertEqual(at(.down, .search), 1, "始点 y=240 は暗幕の上")
        XCTAssertEqual(at(.up, .edge), 1, "端送りは画面中央 y=400 から撃つ")
    }

    /// 暗幕の上から始まる払いは撃ったうえで注記に残す(断らない = DR-249 の見直し)。ノートの文は断りの語を含まず、名指しと scrollFrame の案内を持つ
    func testScrimStartIsANoteNotARefusal() {
        let tree = snap([el(1, id: "touch_outside", frame: screen, clickable: true),
                         el(2, id: "recycler_sheet_rows", frame: FTRect(x: 0, y: 500, width: 400, height: 300), scrollable: true)])
        let executor = StepExecutor(driver: FakeAppDriver(name: "p", log: CallLog()),
                                    releasesScrollTouch: true, isAndroid: true, tunables: RunTunables(), uiFramework: .compose)
        executor.noteScrimStart(path: nil, step: FlowStep(), in: tree, finger: .down, intent: .search)
        let note = executor.pendingScrollFrameNote ?? ""
        XCTAssertTrue(note.hasPrefix("the swipe started on "), note)
        XCTAssertTrue(note.contains("scrollFrame:"), note)
        XCTAssertFalse(note.contains("nothing was sent"), note)
        // 一覧の無いシート(アクションシート)は名指す相手が無い = scrollFrame: を勧めない
        let bare = StepExecutor(driver: FakeAppDriver(name: "p", log: CallLog()),
                                releasesScrollTouch: true, isAndroid: true, tunables: RunTunables(), uiFramework: .compose)
        bare.noteScrimStart(path: nil, step: FlowStep(), in: snap([el(1, id: "touch_outside", frame: screen, clickable: true)]),
                            finger: .down, intent: .search)
        XCTAssertTrue((bare.pendingScrollFrameNote ?? "").hasPrefix("the swipe started on "), bare.pendingScrollFrameNote ?? "nil")
        XCTAssertFalse((bare.pendingScrollFrameNote ?? "").contains("scrollFrame:"), bare.pendingScrollFrameNote ?? "nil")
        // 枠を名指したとき・path があるとき・iOS では何も積まない
        let named = StepExecutor(driver: FakeAppDriver(name: "p", log: CallLog()),
                                 releasesScrollTouch: true, isAndroid: true, tunables: RunTunables(), uiFramework: .compose)
        var framed = FlowStep(); framed.scrollFrame = locator(id: "x")
        named.noteScrimStart(path: nil, step: framed, in: tree, finger: .down, intent: .search)
        XCTAssertNil(named.pendingScrollFrameNote)
        named.noteScrimStart(path: FTSwipePath(fromX: 1, fromY: 1, toX: 1, toY: 2), step: FlowStep(), in: tree, finger: .down, intent: .search)
        XCTAssertNil(named.pendingScrollFrameNote)
    }

    func testAnythingSmallerAtTheCentreMeansNoScrim() {
        let tree = snap([el(1, id: "touch_outside", frame: screen, clickable: true),
                         el(2, id: "list", frame: FTRect(x: 0, y: 300, width: 400, height: 300), scrollable: true)])
        XCTAssertNil(ScrollStartCover.coveringScrim(in: tree))
    }

    func testFullScreenThatIsNotClickableIsNotAScrim() {
        XCTAssertNil(ScrollStartCover.coveringScrim(in: snap([el(1, frame: screen)])))
        XCTAssertNil(ScrollStartCover.coveringScrim(in: snap([el(1, frame: screen, clickable: false)])))
    }

    /// 中央を含む要素のどれかが scrollable なら暗幕ではない(全画面の ViewPager の中の押せる全画面の画像)
    func testScrollableAtTheCentreMeansNoScrim() {
        let tree = snap([el(1, id: "pager", frame: screen, scrollable: true),
                         el(2, id: "page_image", frame: screen, depth: 2, clickable: true)])
        XCTAssertNil(ScrollStartCover.coveringScrim(in: tree))
        XCTAssertEqual(ScrollStartCover.coveringScrim(in: snap([el(2, id: "page_image", frame: screen, depth: 2, clickable: true)]))?.ref, 2,
                       "陽性対照: scrollable が無ければ暗幕")
        XCTAssertFalse(ScrollStartCover.startNote(name: "x", hasList: true, remedy: ScrollFrameRemedy(action: "scrollTo", finger: .up)).contains("nothing scrollable is under"))
    }

    /// キーボード表示中の払いは keyboardSafePath が上の帯へ移すので画面中央を通らない = 暗幕の注記を見ない
    func testKeyboardShownMeansNoScrimNote() {
        let elements = [el(1, id: "touch_outside", frame: screen, clickable: true)]
        var tree = snap(elements)
        XCTAssertEqual(ScrollStartCover.coveringScrim(in: tree)?.ref, 1)
        tree.keyboardShown = true
        XCTAssertNil(ScrollStartCover.coveringScrim(in: tree))
    }

    // MARK: 直下の子は部分木の最も浅い深さ(間引かれた入れ物を挟んでも 0 件にならない)

    func testDirectChildrenSkipPrunedWrapperDepth() {
        let tree = [el(1, id: "list", frame: FTRect(x: 0, y: 0, width: 400, height: 600), depth: 1, scrollable: true),
                    el(2, frame: FTRect(x: 0, y: 0, width: 100, height: 50), depth: 3),
                    el(3, frame: FTRect(x: 100, y: 0, width: 100, height: 50), depth: 3),
                    el(4, frame: FTRect(x: 200, y: 0, width: 100, height: 50), depth: 3),
                    el(5, frame: FTRect(x: 200, y: 5, width: 20, height: 20), depth: 4),
                    el(6, frame: FTRect(x: 0, y: 900, width: 10, height: 10), depth: 1)]
        XCTAssertEqual(ContainerGeometry.directChildren(of: tree[0], in: tree).map(\.ref), [2, 3, 4])
        XCTAssertEqual(ContainerGeometry.directChildrenFlow(of: tree[0], in: tree), .alongX)
        XCTAssertNil(ContainerGeometry.uniqueScrollContainer(in: snap(tree), vertical: true),
                     "間引かれた入れ物を挟んでも横並びの容器は縦の唯一の容器に数えない")
    }

    // MARK: 型の呼び名が違う scrollFrame

    func testTypedScrollFrameAdvisesTheTypeTheTreeHasForTheSameId() {
        var step = FlowStep(); step.scrollFrame = locator(id: "pager_main", type: "other")
        let tree = snap([el(1, "scrollView", id: "pager_main", frame: screen, scrollable: true)])
        let advice = StepExecutor.scrollFrameTypeAdvice(step, in: tree)
        XCTAssertTrue(advice?.contains(".scrollView#pager_main") == true, advice ?? "")
        let message = StepExecutor.scrollFrameFailFastMessage(step, action: "swipe", swipes: 0, typeAdvice: advice)
        XCTAssertTrue(message.contains("#pager_main"), message)
    }

    /// 入れ子の withScroll* の内側の scrollFrame が画面に無いとき、外側の中で先に画面に出す書き方を案内する
    func testNestedWithScrollFailFastNamesTheOuterFrameInARemedyLine() {
        var step = FlowStep(); step.scrollFrame = locator(id: "shelf_9"); step.outerScrollFrame = "#list_nested"
        let message = StepExecutor.scrollFrameFailFastMessage(step, action: "search", swipes: 0)
        XCTAssertTrue(message.contains("scrollTo(\"#shelf_9\", scrollFrame: \"#list_nested\")"), message)
        XCTAssertTrue(message.contains("An outer withScroll… does not search for an inner scrollFrame"), message)
        XCTAssertTrue(message.contains("Fix the scrollFrame selector"), message)
        step.outerScrollFrame = nil
        XCTAssertFalse(StepExecutor.scrollFrameFailFastMessage(step, action: "search", swipes: 0).contains("An outer withScroll"))
    }

    /// 棚が木に居ないとき、画面の縦の一覧で先に出す書き方を remedy に足す
    func testMissingFrameAdvisesBringingItOnScreenInTheOuterList() {
        var step = FlowStep(); step.scrollFrame = locator(id: "shelf_0")
        let list = el(1, id: "list_nested", frame: FTRect(x: 0, y: 144, width: 400, height: 656), scrollable: true)
        let outer = ScrollGeometry.outerList(in: [list], screen: screen)
        XCTAssertEqual(outer?.selector, "#list_nested")
        let message = StepExecutor.scrollFrameFailFastMessage(step, action: "search", swipes: 0, outerList: outer)
        XCTAssertTrue(message.contains("scrollTo(\"#shelf_0\", scrollFrame: \"#list_nested\")"), message)
        let noId = ScrollGeometry.outerList(in: [el(1, frame: list.frame, scrollable: true)], screen: screen)
        XCTAssertEqual(noId, ScrollGeometry.OuterList(selector: nil))
        XCTAssertTrue(StepExecutor.scrollFrameFailFastMessage(step, action: "search", swipes: 0, outerList: noId)
            .contains("scrollTo(\"#shelf_0\")"))
        XCTAssertFalse(StepExecutor.scrollFrameFailFastMessage(step, action: "search", swipes: 0).contains("outer scrolling list"))
        XCTAssertNil(ScrollGeometry.outerList(in: [el(1, frame: list.frame)], screen: screen))
    }

    /// 棚が最も近い送れる祖先に切られて見えないとき、祖先を外の容器として動かす。切られていなければ従来どおり nil
    func testBringIntoViewMovesTheClippingAncestorOfAHiddenShelf() {
        let list = el(1, id: "list_nested", frame: FTRect(x: 0, y: 144, width: 400, height: 656), depth: 1, scrollable: true)
        let shelfFrame = FTRect(x: 16, y: 13, width: 370, height: 120)
        let shelf = el(2, id: "shelf_0", frame: shelfFrame, depth: 2, scrollable: true)
        let hidden = ScrollGeometry.bringIntoView(frame: shelfFrame, screen: screen, elements: [list, shelf])
        XCTAssertEqual(hidden?.outer, list.frame)
        XCTAssertLessThan(hidden?.jump ?? 0, 0)
        let visibleFrame = FTRect(x: 16, y: 300, width: 370, height: 120)
        let visibleShelf = el(2, id: "shelf_0", frame: visibleFrame, depth: 2, scrollable: true)
        XCTAssertNil(ScrollGeometry.bringIntoView(frame: visibleFrame, screen: screen, elements: [list, visibleShelf]))
        // 祖先でない(兄弟の)一覧は幾何が重なっても巻き込まない
        let sibling = el(3, id: "header", frame: FTRect(x: 0, y: 0, width: 400, height: 60), depth: 1, scrollable: true)
        let fixedShelf = el(4, id: "shelf_f", frame: FTRect(x: 16, y: 10, width: 370, height: 40), depth: 2, scrollable: true)
        XCTAssertNil(ScrollGeometry.bringIntoView(frame: fixedShelf.frame, screen: screen, elements: [list, sibling, fixedShelf]))
    }

    func testTypeAdviceIsSilentWithoutAnotherTypedElementOfThatId() {
        var step = FlowStep(); step.scrollFrame = locator(id: "pager_main", type: "other")
        XCTAssertNil(StepExecutor.scrollFrameTypeAdvice(step, in: snap([el(1, "scrollView", id: "other_id", frame: screen)])))
        step.scrollFrame = locator(type: "other")
        XCTAssertNil(StepExecutor.scrollFrameTypeAdvice(step, in: snap([el(1, "scrollView", id: "pager_main", frame: screen)])))
    }

    // MARK: OI-412 寄せの後もはみ出した事実

    func testClipRecoveryNoteSaysHowFarItSticksOut() {
        let element = el(1, id: "row_20", frame: FTRect(x: 16, y: 662, width: 370, height: 56))
        let note = StepExecutor.clipRecoveryUnresolvedNote(
            element: element, viewport: FTRect(x: 16, y: 270, width: 370, height: 396), sent: 2)
        XCTAssertTrue(note.contains("sticks out") && note.contains("52"), note)
        XCTAssertEqual(StepExecutor.clipFactKey(element), "#row_20")
    }

    func testRecordedNoteCarriesTheUnresolvedClipRecoveryOnlyWhenFound() {
        var found = ScrollSearchResult(found: true, fallback: nil, viaXCUITest: false, hintJumps: 0)
        found.clipRecoveryUnresolved = "FACT"
        XCTAssertTrue(StepExecutor.scrollSearchNote(found)?.contains("FACT") == true)
        found.found = false
        XCTAssertNil(StepExecutor.scrollSearchNote(found))
    }
}
