// BackEffect の純ロジック(back の前後で木が同一かの判定)を検証する。デバイスに触れない。

import XCTest
@testable import FTCore

final class BackEffectTests: XCTestCase {
    private func element(label: String) -> ElementInfo {
        ElementInfo(ref: 1, type: "staticText", identifier: nil, label: label, value: nil,
                   placeholder: nil, enabled: true,
                   frame: FTRect(x: 0, y: 0, width: 100, height: 20), depth: 0)
    }

    private let screenA = [ElementInfo]()  // 空の木でも指紋は取れる(要素数0も1つの指紋)
    private var treeA: [ElementInfo] { [element(label: "A")] }
    private var treeB: [ElementInfo] { [element(label: "B")] }

    private func snap(_ elements: [ElementInfo], keyboard: FTRect? = nil) -> SnapshotResponse {
        SnapshotResponse(sessionBundleID: nil, screen: FTRect(x: 0, y: 0, width: 1080, height: 2340),
                         elements: elements, truncatedCount: 0, keyboardFrame: keyboard)
    }

    // MARK: - shouldWarn: 同一 → 注記あり

    func testShouldWarnWhenAllObservationsAreIdenticalToBefore() {
        XCTAssertTrue(BackEffect.shouldWarn(before: snap(treeA), afterObservations: [snap(treeA)]))
        // ポーリングで複数回撮っても、全部同一なら警告(MCP のポーリング経路を模した形)
        XCTAssertTrue(BackEffect.shouldWarn(before: snap(treeA), afterObservations: [snap(treeA), snap(treeA), snap(treeA)]))
    }

    // MARK: - shouldWarn: 相違 → 注記なし

    func testShouldWarnIsFalseWhenAnyObservationDiffersFromBefore() {
        XCTAssertFalse(BackEffect.shouldWarn(before: snap(treeA), afterObservations: [snap(treeB)]))
        // 最初は同一でも、途中で変わっていれば back は効いたので警告しない
        XCTAssertFalse(BackEffect.shouldWarn(before: snap(treeA), afterObservations: [snap(treeA), snap(treeB)]))
    }

    // MARK: - shouldWarn: 観測が0件 → 黙る

    func testShouldWarnIsFalseWhenThereAreNoObservations() {
        XCTAssertFalse(BackEffect.shouldWarn(before: snap(treeA), afterObservations: []))
    }

    // MARK: - treesAreIdentical(shouldWarn の下敷き)

    func testTreesAreIdenticalMatchesOnFingerprintNotIdentity() {
        // 同じ内容から作った別々の配列でも、指紋が同じなら同一と判定する
        XCTAssertTrue(BackEffect.treesAreIdentical(before: [element(label: "A")],
                                                    after: [element(label: "A")]))
        XCTAssertFalse(BackEffect.treesAreIdentical(before: treeA, after: treeB))
    }

    /// 本文を木に出さないブラウザ(実機の Chrome)は、戻っても URL 欄の値だけが変わる = 効いた。値を比べるのは入力欄だけ
    /// (時計・進み具合の値が動くだけの画面では、効かなかった back を「効いた」と言わない)
    func testOnlyAnInputFieldsValueChangingCountsAsAnEffect() {
        func field(_ value: String) -> ElementInfo {
            ElementInfo(ref: 1, type: "textField", identifier: "url_bar", label: nil, value: value, placeholder: nil,
                        enabled: true, frame: FTRect(x: 0, y: 100, width: 400, height: 40), depth: 1)
        }
        func clock(_ value: String) -> ElementInfo {
            ElementInfo(ref: 2, type: "staticText", identifier: "clock", label: nil, value: value, placeholder: nil,
                        enabled: true, frame: FTRect(x: 0, y: 0, width: 100, height: 20), depth: 1)
        }
        XCTAssertFalse(BackEffect.treesAreIdentical(before: [field("m.yahoo.co.jp")], after: [field("weathernews.jp")]))
        XCTAssertTrue(BackEffect.treesAreIdentical(before: [clock("10:00:01")], after: [clock("10:00:02")]))
    }

    func testEmptyTreesAreIdenticalToEachOther() {
        XCTAssertTrue(BackEffect.treesAreIdentical(before: screenA, after: screenA))
    }

    // MARK: - 文言: MCP/DSL で末尾だけ違う中核文を共有する

    func testNoteSharesTheCoreSummaryAcrossCallers() {
        let mcpText = BackEffect.note(advice: BackEffect.mcpAdvice)
        let dslText = BackEffect.note(advice: BackEffect.dslAdvice)
        XCTAssertTrue(mcpText.hasPrefix(BackEffect.summary))
        XCTAssertTrue(dslText.hasPrefix(BackEffect.summary))
        XCTAssertNotEqual(mcpText, dslText)
        XCTAssertTrue(mcpText.contains("tap it instead"))
        XCTAssertTrue(dslText.contains("tap() it instead of back()"))
        // 従えない案内(繰り返し)を言わない(39周目 im4 F3)
        XCTAssertFalse(mcpText.contains("again") || dslText.contains("again"), mcpText + dslText)
    }

    /// **キーボードを閉じただけの back は「効いた」**(キーボードはアプリの木の外。Android の back は最初にキーボードだけを閉じる)。
    /// 数えないと「効かなかった・もう一度 back を」と言い、従うと2回目で画面まで戻る
    func testClosingTheKeyboardCountsAsAnEffect() {
        let keyboard = FTRect(x: 0, y: 1541, width: 1080, height: 799)
        XCTAssertFalse(BackEffect.shouldWarn(before: snap(treeA, keyboard: keyboard), afterObservations: [snap(treeA)]))
        XCTAssertTrue(BackEffect.shouldWarn(before: snap(treeA, keyboard: keyboard),
                                            afterObservations: [snap(treeA, keyboard: keyboard)]))
        // 画面の外の矩形(隠れたキーボード)は「出ていない」と同じ
        XCTAssertTrue(BackEffect.shouldWarn(before: snap(treeA),
                                            afterObservations: [snap(treeA, keyboard: FTRect(x: 0, y: 2400, width: 1080, height: 799))]))
    }

    // MARK: - stayedOnSameScreen: 左端のスワイプが中身に届いて同じ画面に留まった(28周目 iultra F1)

    private func idEl(_ id: String, _ label: String, type: String = "staticText") -> ElementInfo {
        ElementInfo(ref: 1, type: type, identifier: id, label: label, value: nil, placeholder: nil, enabled: true,
                    frame: FTRect(x: 0, y: 0, width: 100, height: 20), depth: 0)
    }

    func testSwipeThatReachedTheContentIsTheSameScreen() {
        let before = snap([idEl("txt_title", "ジェスチャ"), idEl("pad_swipe", ""), idEl("txt_swipe", "swipe=none")])
        let after = snap([idEl("txt_title", "ジェスチャ"), idEl("pad_swipe", ""), idEl("txt_swipe", "swipe=right")])
        XCTAssertFalse(BackEffect.shouldWarn(before: before, afterObservations: [after]), "木は変わっている")
        XCTAssertTrue(BackEffect.stayedOnSameScreen(before: before, after: after))
    }

    func testGoingBackIsNotTheSameScreen() {
        let before = snap([idEl("txt_title", "ジェスチャ"), idEl("pad_swipe", ""), idEl("txt_swipe", "swipe=none")])
        let home = snap([idEl("txt_home_marker", "ホーム"), idEl("nav_gesture", "ジェスチャ"), idEl("nav_input", "入力")])
        XCTAssertFalse(BackEffect.stayedOnSameScreen(before: before, after: home))
    }

    func testANavigationBackButtonOrTooFewIdentifiersStaySilent() {
        let withButton = snap([idEl("BackButton", "戻る", type: "button"), idEl("a", "a"), idEl("b", "b")])
        XCTAssertFalse(BackEffect.stayedOnSameScreen(before: withButton, after: withButton), "戻るボタンは押すので対象外")
        let sparse = snap([idEl("a", "a"), idEl("b", "b")])
        XCTAssertFalse(BackEffect.stayedOnSameScreen(before: sparse, after: sparse), "識別子が少ない画面では言えない")
    }

    /// Android の最初の画面での back: 木の持ち主が対象アプリからランチャーへ替わった
    func testLeftTheAppWhenTheTreeOwnerIsNoLongerTheApp() {
        let app = "com.ftester.e2e.android"
        XCTAssertTrue(BackEffect.leftTheApp(afterOwner: "com.google.android.apps.nexuslauncher", expected: [app]))
        XCTAssertFalse(BackEffect.leftTheApp(afterOwner: app, expected: [app]))
        // 最後に起こしたアプリも期待に入る(launchApp("別アプリ") の後の back)
        XCTAssertFalse(BackEffect.leftTheApp(afterOwner: "com.android.settings", expected: [app, "com.android.settings"]))
        // 読めない・システムのダイアログは言わない
        XCTAssertFalse(BackEffect.leftTheApp(afterOwner: nil, expected: [app]))
        XCTAssertFalse(BackEffect.leftTheApp(afterOwner: "", expected: [app]))
        XCTAssertFalse(BackEffect.leftTheApp(afterOwner: "com.google.android.permissioncontroller", expected: [app]))
    }

    // MARK: - closedKeyboardOnly

    private func snapKeyboard(_ elements: [ElementInfo], shown: Bool?, frame: FTRect? = nil) -> SnapshotResponse {
        SnapshotResponse(sessionBundleID: nil, screen: FTRect(x: 0, y: 0, width: 1080, height: 2340),
                         elements: elements, truncatedCount: 0, keyboardShown: shown, keyboardFrame: frame)
    }

    func testClosedKeyboardOnlyWhenKeyboardWentAwayAndTreeIsSame() {
        let open = snapKeyboard(treeA, shown: true, frame: FTRect(x: 0, y: 1500, width: 1080, height: 840))
        let closed = snapKeyboard(treeA, shown: false)
        XCTAssertTrue(BackEffect.closedKeyboardOnly(before: open, after: closed))
        // back の効き判定はキーボードの出入りを「効いた」と数える = 既存の ineffective 注記は黙ったまま
        XCTAssertFalse(BackEffect.shouldWarn(before: open, afterObservations: [closed]))
        XCTAssertTrue(BackEffect.keyboardClosedNote.contains("closed the soft keyboard"))
        XCTAssertTrue(BackEffect.keyboardClosedNote.contains("did not go back"))
    }

    /// View の画面: キーボードが閉じると窓が広がって枠が変わり、隠れていた行も現れる = それでも同じ画面(43周目 amax が木で観測)
    func testClosedKeyboardOnlyIgnoresTheLayoutChangeOfAResizedWindow() {
        let field = ElementInfo(ref: 1, type: "textField", identifier: "field_title", label: "タイトル", value: "abc", placeholder: nil,
                                enabled: true, frame: FTRect(x: 0, y: 200, width: 1080, height: 120), depth: 1)
        let container = ElementInfo(ref: 2, type: "other", identifier: "content", label: nil, value: nil, placeholder: nil,
                                    enabled: true, frame: FTRect(x: 0, y: 0, width: 1280, height: 1332), depth: 0)
        var grown = container
        grown.frame = FTRect(x: 0, y: 0, width: 1280, height: 2268)
        let revealed = ElementInfo(ref: 3, type: "button", identifier: "btn_open_panel", label: "パネル", value: nil, placeholder: nil,
                                   enabled: true, frame: FTRect(x: 0, y: 1800, width: 400, height: 120), depth: 1)
        let open = snapKeyboard([container, field], shown: true, frame: FTRect(x: 0, y: 1500, width: 1080, height: 840))
        XCTAssertTrue(BackEffect.closedKeyboardOnly(before: open, after: snapKeyboard([grown, field, revealed], shown: false)),
                      "窓が広がった同じ画面を別の画面と読んだ")
        // 名乗る物の無いスクロール容器は、窓が広がって中身が収まると落ちる(E2EX-Android の入力の種類)
        var scroller = ElementInfo(ref: 4, type: "scrollView", identifier: nil, label: nil, value: nil, placeholder: nil,
                                   enabled: true, frame: FTRect(x: 0, y: 786, width: 1280, height: 1062), depth: 1)
        scroller.scrollable = true
        let openWithScroller = snapKeyboard([container, scroller, field], shown: true, frame: FTRect(x: 0, y: 1848, width: 1280, height: 1008))
        XCTAssertTrue(BackEffect.closedKeyboardOnly(before: openWithScroller, after: snapKeyboard([grown, field, revealed], shown: false)),
                      "スクロール容器が落ちた同じ画面を別の画面と読んだ")
        // id だけのレイアウト容器は閉じた後の木から落ちる(E2EY-Android の #nav_host_fragment)
        XCTAssertTrue(BackEffect.closedKeyboardOnly(before: open, after: snapKeyboard([field, revealed], shown: false)),
                      "id だけの容器が落ちた同じ画面を別の画面と読んだ")
        let previous = ElementInfo(ref: 1, type: "button", identifier: "btn_open_editor", label: "編集画面を開く", value: nil,
                                   placeholder: nil, enabled: true, frame: FTRect(x: 0, y: 200, width: 600, height: 120), depth: 1)
        XCTAssertFalse(BackEffect.closedKeyboardOnly(before: open, after: snapKeyboard([previous], shown: false)), "前の画面へ戻った")
    }

    func testClosedKeyboardOnlyIsFalseWhenTheScreenChangedOrKeyboardStateIsUnknown() {
        let open = snapKeyboard(treeA, shown: true, frame: FTRect(x: 0, y: 1500, width: 1080, height: 840))
        XCTAssertFalse(BackEffect.closedKeyboardOnly(before: open, after: snapKeyboard(treeB, shown: false)), "画面が変わった")
        XCTAssertFalse(BackEffect.closedKeyboardOnly(before: open, after: snapKeyboard(treeA, shown: nil)), "後が分からない")
        XCTAssertFalse(BackEffect.closedKeyboardOnly(before: snapKeyboard(treeA, shown: false), after: snapKeyboard(treeA, shown: false)),
                       "前に出ていない")
        XCTAssertFalse(BackEffect.closedKeyboardOnly(before: open, after: open), "閉じていない")
        // 画面の外の矩形は隠れたキーボード(出ていない)
        let hidden = snapKeyboard(treeA, shown: true, frame: FTRect(x: 0, y: 2400, width: 1080, height: 840))
        XCTAssertFalse(BackEffect.closedKeyboardOnly(before: hidden, after: snapKeyboard(treeA, shown: false)))
    }

    /// 全画面の入力ビュー(横向き)は前の木が空 = 比べる要素が無くても、全画面キーボードが木を隠していて後に中身が戻れば言う
    func testClosedKeyboardOnlyWithFullScreenKeyboardHidingTheTree() {
        let big = FTRect(x: 0, y: 300, width: 2340, height: 780)
        let screen = FTRect(x: 0, y: 0, width: 2340, height: 1080)
        func snap(_ e: [ElementInfo], shown: Bool, frame: FTRect? = nil) -> SnapshotResponse {
            SnapshotResponse(sessionBundleID: nil, screen: screen, elements: e, truncatedCount: 0, keyboardShown: shown, keyboardFrame: frame)
        }
        let open = snap([], shown: true, frame: big)
        XCTAssertTrue(BackEffect.closedKeyboardOnly(before: open, after: snap(treeA, shown: false)))
        XCTAssertFalse(BackEffect.closedKeyboardOnly(before: open, after: snap([], shown: false)), "後も空")
        XCTAssertFalse(BackEffect.closedKeyboardOnly(before: open, after: snap(treeA, shown: true, frame: big)), "閉じていない")
        // 前が空でもキーボードが画面の過半でなければ(窓が縮んだだけ・木が読めなかった)言わない
        let small = snap([], shown: true, frame: FTRect(x: 0, y: 900, width: 2340, height: 180))
        XCTAssertFalse(BackEffect.closedKeyboardOnly(before: small, after: snap(treeA, shown: false)))
    }

    /// 失敗の前置きは本文と重ねない
    func testKeyboardClosedNoteIsComposedOfFactAndAdvice() {
        XCTAssertEqual(BackEffect.keyboardClosedNote, "back closed the soft keyboard; \(BackEffect.keyboardClosedFact) \(BackEffect.keyboardClosedAdvice)")
    }

    /// DSL の back() が Android でだけ closedKeyboardOnly を注記へつなぐ(ソース走査 = 配線の固定)
    func testDSLBackWiresClosedKeyboardNoteForAndroid() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let source = try String(contentsOf: root.appendingPathComponent("Sources/FTDSL/CommandsAppControl.swift"), encoding: .utf8)
        XCTAssertTrue(source.contains("core.platform == \"android\", BackEffect.closedKeyboardOnly(before: before, after: after)"))
        XCTAssertTrue(source.contains("observedNote = .backClosedKeyboard"))
        XCTAssertEqual(StepNote.backClosedKeyboard.rawValue, "back-closed-keyboard")
    }

    // MARK: closedLayerOnly

    private func layerTree(_ list: [(String, String)]) -> SnapshotResponse {
        SnapshotResponse(sessionBundleID: nil, screen: FTRect(x: 0, y: 0, width: 400, height: 800),
                         elements: list.map { type, id in
                             ElementInfo(ref: 1, type: type, identifier: id, label: id, value: nil, placeholder: nil,
                                         enabled: true, frame: FTRect(x: 0, y: 0, width: 50, height: 20), depth: 1)
                         }, truncatedCount: 0)
    }

    func testClosedLayerOnlyWhenOnlyTheMenuItemsVanished() {
        let screen: [(String, String)] = [("staticText", "txt_screen_title"), ("button", "btn_open_menu"),
                                          ("staticText", "txt_menu_result"), ("button", "BackButton")]
        let before = layerTree(screen + [("button", "menu_item_share"), ("button", "menu_item_copy")])
        XCTAssertTrue(BackEffect.closedLayerOnly(before: before, after: layerTree(screen)))
        // 反例: 木が同じ・新しい要素が出た(別の画面へ進んだ)・消えたのが押せない要素だけ・識別子が少ない画面
        XCTAssertFalse(BackEffect.closedLayerOnly(before: before, after: before))
        XCTAssertFalse(BackEffect.closedLayerOnly(before: before, after: layerTree(screen + [("staticText", "other_screen_title")])))
        XCTAssertFalse(BackEffect.closedLayerOnly(
            before: layerTree(screen + [("staticText", "hint")]), after: layerTree(screen)))
        XCTAssertFalse(BackEffect.closedLayerOnly(
            before: layerTree([("button", "a"), ("button", "b"), ("button", "layer_item")]),
            after: layerTree([("button", "a"), ("button", "b")])))
    }

    private func framedTree(_ list: [(String, String, FTRect)]) -> SnapshotResponse {
        SnapshotResponse(sessionBundleID: nil, screen: FTRect(x: 0, y: 0, width: 400, height: 800),
                         elements: list.map { type, id, frame in
                             ElementInfo(ref: 1, type: type, identifier: id, label: id, value: nil, placeholder: nil,
                                         enabled: true, frame: frame, depth: 1)
                         }, truncatedCount: 0)
    }

    /// 反例: タブバーのあるアプリで詳細 → 一覧へ本当に戻った(後の識別子が前の真部分集合)。消えた押せる要素は全幅の行・画面の大半に散らばる
    func testClosedLayerOnlyIsFalseForATabBarAppGoingBackFromDetailToList() {
        let tabs: [(String, String, FTRect)] = [
            ("button", "tab_home", FTRect(x: 0, y: 740, width: 130, height: 60)),
            ("button", "tab_search", FTRect(x: 135, y: 740, width: 130, height: 60)),
            ("button", "tab_more", FTRect(x: 270, y: 740, width: 130, height: 60)),
        ]
        let detail = framedTree(tabs + [("button", "btn_buy", FTRect(x: 0, y: 600, width: 400, height: 60)),
                                        ("button", "btn_fav", FTRect(x: 20, y: 100, width: 80, height: 40))])
        XCTAssertFalse(BackEffect.closedLayerOnly(before: detail, after: framedTree(tabs)), "全幅の行を含む消え方は層ではない")
        // 全幅でなくても、消えた塊が画面の半分を超えて散らばるなら画面ごとの入れ替え
        let scattered = framedTree(tabs + [("button", "d1", FTRect(x: 10, y: 50, width: 100, height: 40)),
                                           ("button", "d2", FTRect(x: 290, y: 650, width: 100, height: 40))])
        XCTAssertFalse(BackEffect.closedLayerOnly(before: scattered, after: framedTree(tabs)))
        // 陽性側: 画面の一部の塊(メニュー)は従来どおり
        let menu = framedTree(tabs + [("button", "menu_a", FTRect(x: 200, y: 300, width: 150, height: 40)),
                                      ("button", "menu_b", FTRect(x: 200, y: 340, width: 150, height: 40))])
        XCTAssertTrue(BackEffect.closedLayerOnly(before: menu, after: framedTree(tabs)))
    }

    /// 反例: 消えたのが全幅の行1つだけ(外接矩形は画面の半分未満)でも層ではない = 面積でなく全幅の検査で落とす
    func testClosedLayerOnlyIsFalseWhenOnlyOneSmallFullWidthRowVanished() {
        let tabs: [(String, String, FTRect)] = [
            ("button", "tab_home", FTRect(x: 0, y: 740, width: 130, height: 60)),
            ("button", "tab_search", FTRect(x: 135, y: 740, width: 130, height: 60)),
            ("button", "tab_more", FTRect(x: 270, y: 740, width: 130, height: 60)),
        ]
        let before = framedTree(tabs + [("button", "row_full", FTRect(x: 0, y: 300, width: 400, height: 40))])
        XCTAssertFalse(BackEffect.closedLayerOnly(before: before, after: framedTree(tabs)))
    }

    // MARK: - closedModalOnly(in-app のモーダルの申告 + ナビゲーションの積み)

    private func modalTree(_ ids: [String], modal: Bool) -> SnapshotResponse {
        SnapshotResponse(sessionBundleID: "com.example.app", screen: FTRect(x: 0, y: 0, width: 402, height: 874),
                         elements: ids.map { id in
                             ElementInfo(ref: 1, type: "button", identifier: id, label: id, value: nil, placeholder: nil,
                                         enabled: true, frame: FTRect(x: 0, y: 100, width: 100, height: 40), depth: 1)
                         }, truncatedCount: 0,
                         modalScope: modal ? ModalScopeCover(droppedCount: 3, frames: [FTRect(x: 0, y: 0, width: 402, height: 874)]) : nil)
    }

    private func stacks(_ depths: [Int], flutter: Bool = false) -> BackGestureFactsResponse {
        BackGestureFactsResponse(stacks: depths.map { .init(depth: $0, popEnabled: true) }, leftEdgeRecognizers: [], flutterSurface: flutter)
    }

    /// 実測の形(E2EX-iOS のメニュー): 開いている間の木はメニューの項目だけ + モーダルの申告、back の後は画面の要素。
    /// 後の識別子は前の部分集合にならない(`closedLayerOnly` は立たない)が、積みの段数が同じ = 層だけ閉じた
    func testClosedModalOnlyWhenTheModalVanishedAndTheStackDidNotPop() {
        let before = modalTree(["menu_item_copy", "menu_item_share", "menu_item_delete"], modal: true)
        let after = modalTree(["btn_open_menu", "txt_menu_result", "BackButton"], modal: false)
        XCTAssertFalse(BackEffect.closedLayerOnly(before: before, after: after))
        XCTAssertTrue(BackEffect.closedModalOnly(before: before, after: after, stacksBefore: stacks([2]), stacksAfter: stacks([2])))
    }

    /// 反例と黙る側: 段が減った(戻った)・積みが無い(CMP = 閉じて戻った反例の側)・段数 1 の積みだけ・答えが無い(xcuitest)・Flutter の面・
    /// モーダルが残った・前にモーダルが無い・積みの数が変わった(全画面の覆いで裏の積みが窓から外れていた)・後の木が空(閉じるアニメの途中)
    func testClosedModalOnlyStaysSilentOnEveryOtherShape() {
        let before = modalTree(["menu_item_copy", "menu_item_share"], modal: true)
        let after = modalTree(["btn_open_menu", "txt_menu_result", "BackButton"], modal: false)
        func judge(_ b: SnapshotResponse, _ a: SnapshotResponse,
                   _ sb: BackGestureFactsResponse?, _ sa: BackGestureFactsResponse?) -> Bool {
            BackEffect.closedModalOnly(before: b, after: a, stacksBefore: sb, stacksAfter: sa)
        }
        func judge(_ sb: BackGestureFactsResponse?, _ sa: BackGestureFactsResponse?) -> Bool { judge(before, after, sb, sa) }
        XCTAssertFalse(judge(stacks([2]), stacks([1])), "段が減った = 画面も戻った")
        XCTAssertFalse(judge(stacks([]), stacks([])), "積みが無い画面は言えない")
        XCTAssertFalse(judge(stacks([1]), stacks([1])), "段数 1 の積みだけ = 中の画面が戻っても段は動かない(CMP を包んだ形)")
        XCTAssertFalse(judge(nil, stacks([2])))
        XCTAssertFalse(judge(stacks([2]), nil))
        XCTAssertFalse(judge(stacks([2], flutter: true), stacks([2])))
        XCTAssertFalse(judge(stacks([2]), stacks([2], flutter: true)))
        XCTAssertFalse(judge(before, modalTree(["menu_item_copy"], modal: true), stacks([2]), stacks([2])), "モーダルが残った")
        XCTAssertFalse(judge(modalTree(["a", "b"], modal: false), after, stacks([2]), stacks([2])), "前にモーダルが無い")
        XCTAssertFalse(judge(stacks([2]), stacks([1, 1])), "積みの数が変わった(段数の合計は同じ)")
        XCTAssertFalse(judge(stacks([2]), stacks([3])), "段数が増えた")
        XCTAssertFalse(judge(before, modalTree([], modal: false), stacks([2]), stacks([2])), "後の木が空")
    }

    /// 配線: 照会は iOS でモーダルの申告がある前の木だけ(他の形では読みを足さない)・後の照会は注記の連鎖の最後の条件の中だけ
    func testDSLBackWiresTheModalStackCheck() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let raw = try String(contentsOf: root.appendingPathComponent("Sources/FTDSL/CommandsAppControl.swift"), encoding: .utf8)
        // コメントを落とし、空白を1つに畳んでから見る(書式の整え・コメントに残した文字列で通らない)
        let code = raw.split(separator: "\n").map { line -> String in
            guard let r = line.range(of: "//") else { return String(line) }
            return String(line[..<r.lowerBound])
        }.joined(separator: " ").split(whereSeparator: { $0 == " " || $0 == "\t" }).joined(separator: " ")
        XCTAssertTrue(code.contains("let watchesModal = core.platform != \"android\" && (before?.modalScope?.droppedCount ?? 0) > 0"))
        XCTAssertTrue(code.contains("let stacksBefore = watchesModal ? await observer.inAppBackGesture() : nil"))
        XCTAssertTrue(code.contains("} else if stacksBefore != nil, BackEffect.closedModalOnly(before: before, after: after, stacksBefore: stacksBefore, stacksAfter: await observer.inAppBackGesture()) { observedNote = .backClosedLayer }"))
        XCTAssertEqual(code.components(separatedBy: "observer.inAppBackGesture()").count - 1, 2, "照会は前と後の2箇所だけ")
        // 分岐は closedLayerOnly の直後(既存の注記を奪わない)・前の照会は back を撃つ前
        XCTAssertTrue(code.contains("BackEffect.closedLayerOnly(before: before, after: after) { observedNote = .backClosedLayer } else if stacksBefore != nil,"))
        let beforeQuery = try XCTUnwrap(code.range(of: "let stacksBefore = watchesModal"))
        let send = try XCTUnwrap(code.range(of: "try await driver.back()"))
        XCTAssertLessThan(beforeQuery.lowerBound, send.lowerBound)
    }

    /// 注記は言い切らない(「かもしれない」)・1行(実行ログの注記の行は2行目を字下げしない)
    func testLayerClosedNoteDoesNotAssertAndStaysOnOneLine() {
        XCTAssertFalse(BackEffect.layerClosedNote.contains("\n"))
        XCTAssertTrue(BackEffect.layerClosedNote.contains("may have closed"))
        XCTAssertFalse(BackEffect.layerClosedNote.contains("did not go back"))
        XCTAssertTrue(BackEffect.layerClosedNote.contains("before calling back() again"))
    }

    /// 配線: DSL の back() が iOS で closedLayerOnly と backCrossedTappables を注記へつなぐ
    func testDSLBackWiresLayerAndCrossedTappablesNotes() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let source = try String(contentsOf: root.appendingPathComponent("Sources/FTDSL/CommandsAppControl.swift"), encoding: .utf8)
        XCTAssertTrue(source.contains("BackEffect.closedLayerOnly(before: before, after: after)"))
        XCTAssertTrue(source.contains("observedNote = .backClosedLayer"))
        XCTAssertTrue(source.contains("observedNote = .backCrossedTappables"))
        XCTAssertTrue(source.contains("driver.lastBackCrossedTappables"))
        XCTAssertFalse(source.contains("hasPrefix(StepNote.back"), "back の注記を文字列の先頭一致で読まない")
        XCTAssertEqual(StepNote.backClosedLayer.rawValue, "back-closed-layer")
        XCTAssertEqual(StepNote.backCrossedTappables.rawValue, "back-crossed-tappables")
        XCTAssertFalse(StepNote.backCrossedTappables.text.contains("\n"), "注記は1行(実行ログの注記の行は2行目を字下げしない)")
        XCTAssertTrue(StepNote.backCrossedTappables.text.contains("may have pressed one"))
    }

    /// 配線: DSL の back() が in-app の身振りの申告を判定して門に載せ、撃たなかった回は back-no-gesture を付けて他の注記を見ない(DR-294)
    func testDSLBackWiresTheNoGestureGate() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let source = try String(contentsOf: root.appendingPathComponent("Sources/FTDSL/CommandsAppControl.swift"), encoding: .utf8)
        XCTAssertTrue(source.contains("UncheckedTransfer(observer)"), "in-app を映す driver に聞く(systemDriver は XCUITest)")
        XCTAssertTrue(source.contains("BackGestureVerdict.judge(await gestureSource.value.inAppBackGesture())"))
        XCTAssertTrue(source.contains("BackGestureGate.$current.withValue(gate) { try await driver.back() }"))
        XCTAssertTrue(source.contains("observedNote = .backNoGesture"))
        XCTAssertEqual(StepNote.backNoGesture.rawValue, "back-no-gesture")
        XCTAssertFalse(StepNote.backNoGesture.text.contains("\n"))
    }

    // MARK: - noteWhenCrossed

    private func idElements(_ ids: [String], extra: String? = nil) -> [ElementInfo] {
        (ids + (extra.map { [$0] } ?? [])).enumerated().map { i, id in
            ElementInfo(ref: i + 1, type: "button", identifier: id, label: id, value: nil, placeholder: nil, enabled: true,
                        frame: FTRect(x: 0, y: 40 * Double(i), width: 100, height: 30), depth: 0)
        }
    }

    /// 前後の木が同じなら、横切った回でも「戻らなかった」を言う(仮定形の crossed だけにしない)
    func testCrossedRunWithIdenticalTreesSaysIneffective() {
        let tree = snap(treeA)
        XCTAssertEqual(BackEffect.noteWhenCrossed(before: tree, after: tree, isAndroid: false, expectedOwners: []), .backIneffective)
        XCTAssertEqual(BackEffect.noteWhenCrossed(before: tree, after: tree, isAndroid: true, expectedOwners: []), .backIneffective)
    }

    /// iOS: 木は変わったが識別子の組が同じ(中身だけ動いた)なら back-stayed-on-screen
    func testCrossedRunOnSameScreenSaysStayedOnScreenOnIOS() {
        let ids = ["a", "b", "c"]
        var after = idElements(ids)
        after[0] = ElementInfo(ref: 1, type: "button", identifier: "a", label: "moved", value: nil, placeholder: nil, enabled: true,
                               frame: FTRect(x: 0, y: 0, width: 100, height: 30), depth: 0)
        XCTAssertEqual(BackEffect.noteWhenCrossed(before: snap(idElements(ids)), after: snap(after), isAndroid: false,
                                                  expectedOwners: []), .backStayedOnScreen)
    }

    /// 画面が替わった回は従来どおり crossed(押したかもしれない)
    func testCrossedRunWithChangedScreenKeepsCrossed() {
        XCTAssertEqual(BackEffect.noteWhenCrossed(before: snap(idElements(["a", "b", "c"])), after: snap(idElements(["x", "y", "z"])),
                                                  isAndroid: false, expectedOwners: []), .backCrossedTappables)
    }

    /// Android でアプリを抜けた回は、木が同じに見えても crossed のまま
    func testCrossedRunThatLeftTheAppKeepsCrossedOnAndroid() {
        let before = snap(treeA)
        let after = SnapshotResponse(sessionBundleID: "com.android.launcher", screen: before.screen, elements: treeA, truncatedCount: 0)
        XCTAssertEqual(BackEffect.noteWhenCrossed(before: before, after: after, isAndroid: true, expectedOwners: ["com.example.app"]),
                       .backCrossedTappables)
    }
}
