// 相対セレクタの候補を画面に見える単位で並べる(RelativeUnits)

import XCTest
@testable import FTCore

final class RelativeUnitTests: XCTestCase {

    private func element(_ ref: Int, _ type: String, _ label: String?, id: String? = nil, depth: Int, scroll: Bool? = nil,
                         _ x: Double, _ y: Double, _ width: Double, _ height: Double) -> ElementInfo {
        var made = ElementInfo(ref: ref, type: type, identifier: id, label: label, value: nil, placeholder: nil, enabled: true,
                               frame: FTRect(x: x, y: y, width: width, height: height), depth: depth, scrollable: scroll)
        made.keptDepth = depth
        return made
    }
    private func match(_ selector: String, _ elements: [ElementInfo]) -> Int? {
        LocatorResolver.matchDetailed(FTSelector.parse(selector).primary, elements: elements)?.0.ref
    }

    /// 画面の下端で切れた行は枠の中心が上へずれ、中の文字のほうが「下」に見える(E2EY-CMP「選択モード」の形)
    func testTheTextInsideTheAnchorIsNotItsNeighbour() {
        let rows = [element(1, "button", "項目 11", depth: 1, 0, 100, 1280, 60), element(2, "staticText", "項目 11", depth: 2, 48, 120, 169, 72),
                    element(3, "button", "項目 12", depth: 1, 0, 268, 1280, 168), element(4, "staticText", "項目 12", depth: 2, 48, 316, 169, 72)]
        XCTAssertEqual(match("項目 11:below", rows), 3)
        XCTAssertNil(match("項目 11:left", rows), "左には何も無い")
    }

    /// 基準がスイッチごと包む行なら、中のスイッチは今までどおり選べる
    func testAnUnlabelledControlInsideTheAnchorRowIsStillReached() {
        let row = [element(1, "button", "通知", depth: 1, 0, 100, 400, 60), element(2, "staticText", "通知", depth: 2, 16, 120, 80, 20),
                   element(3, "switch", nil, depth: 2, 330, 115, 50, 30)]
        XCTAssertEqual(match("通知:rightSwitch", row), 3)
        XCTAssertEqual(match("通知:right", row), 3)
    }

    /// ラベルを持たない部品を id で指したときも、中の唯一の文字はその部品の文字。文字が2つ以上あれば行の中を読む書き方なので残す
    func testTheOnlyTextInsideAnUnlabelledAnchorIsItsOwn() {
        let tabs = [element(1, "other", nil, id: "tab_media", depth: 1, 426, 1224, 426, 144), element(2, "staticText", "メディア", depth: 2, 556, 1265, 167, 61),
                    element(3, "other", nil, id: "tab_likes", depth: 1, 852, 1224, 426, 144), element(4, "staticText", "いいね", depth: 2, 990, 1265, 150, 61)]
        XCTAssertEqual(match("#tab_media:right", tabs), 4)
        let row = [element(1, "other", nil, id: "row", depth: 1, 0, 100, 400, 80), element(2, "staticText", "題名", depth: 2, 16, 105, 80, 20),
                   element(3, "staticText", "説明", depth: 2, 160, 150, 80, 20)]
        XCTAssertEqual(match("#row:below", row), 3)
    }

    /// 番号はボタンと中の文字を1つと数える。1番目に選ぶ要素は変えない
    func testAnOrdinalCountsAButtonAndItsTextOnce() {
        let list = (0..<4).flatMap { [element($0 * 2 + 1, "button", "行 \($0)", depth: 1, 0, Double($0) * 50, 400, 50),
                                      element($0 * 2 + 2, "staticText", "行 \($0)", depth: 2, 16, Double($0) * 50 + 15, 60, 20)] }
        XCTAssertEqual(match("行 0:below", list), 3)
        XCTAssertEqual(match("行 0:below(2)", list), 5)
        XCTAssertEqual(match("行 0:below(3)", list), 7)
        XCTAssertNil(match("行 0:below(4)", list))
    }

    /// 同じラベルの別々のボタンは別々に数える
    func testSiblingsWithTheSameLabelAreCountedSeparately() {
        let row = [element(1, "staticText", "数量", depth: 1, 0, 0, 50, 40), element(2, "button", "予約", depth: 1, 100, 0, 50, 40),
                   element(3, "button", "予約", depth: 1, 200, 0, 50, 40)]
        XCTAssertEqual(match("数量:right(2)", row), 3)
    }

    /// 半分のシート(E2EY-iOS「引き伸ばせるシート」の枠)。裏の行のほうが 1.5pt 近くても、シートの中の行を選ぶ
    private var halfSheet: [ElementInfo] {
        [element(1, "other", nil, depth: 1, scroll: true, 0, 163, 402, 710),
         element(2, "button", "本文 04", id: "row_main_04", depth: 2, 0, 459, 402, 73),
         element(3, "button", "本文 05", id: "row_main_05", depth: 2, 0, 533, 402, 74),
         element(4, "button", "本文 06", id: "row_main_06", depth: 2, 0, 607, 402, 74),
         element(5, "staticText", "トラック 1", id: "txt_player_title", depth: 1, 23, 430, 72, 19),
         element(6, "other", nil, id: "list_queue", depth: 1, scroll: true, 8, 465, 386, 400),
         element(7, "button", "キュー 00", id: "queue_row_00", depth: 2, 8, 465, 386, 71),
         element(8, "button", "キュー 01", id: "queue_row_01", depth: 2, 8, 536, 386, 71),
         element(9, "button", "キュー 02", id: "queue_row_02", depth: 2, 8, 607, 386, 71)]
    }

    func testRowsBehindTheSheetComeAfterTheRowsOfTheSheet() {
        XCTAssertEqual(match("キュー 00:below", halfSheet), 8)
        XCTAssertEqual(match("#queue_row_00:below(2)", halfSheet), 9)
        XCTAssertEqual(match("トラック 1:below", halfSheet), 7)
    }

    /// 同じ一覧の行がタブに隠れているときは、覆っているタブへ替えない
    func testARowUnderATabBarIsNotReplacedByTheTab() {
        let list = [element(1, "other", nil, depth: 1, scroll: true, 0, 0, 400, 800),
                    element(2, "button", "項目 10", depth: 2, 0, 690, 400, 60), element(3, "button", "項目 11", depth: 2, 0, 750, 400, 60),
                    element(4, "button", "ホーム", depth: 1, 100, 760, 200, 60)]
        XCTAssertEqual(match("項目 10:below", list), 3)
    }

    /// 払うと出るボタンは、払う前は行の下に敷かれている(E2EY-RN「スワイプの操作」の枠)
    func testTheButtonUnderASwipeRowComesAfterTheRow() {
        let list = [element(1, "other", nil, depth: 1, scroll: true, 0, 187, 402, 600),
                    element(2, "button", "ピン留め", depth: 2, 0, 187, 80, 56), element(3, "button", "行 1", depth: 2, 0, 187, 402, 56),
                    element(4, "button", "ピン留め", depth: 2, 0, 243, 80, 56), element(5, "button", "アーカイブ", depth: 2, 242, 243, 80, 56),
                    element(6, "button", "行 2", depth: 2, 0, 243, 402, 56)]
        XCTAssertEqual(match("行 1:below", list), 6)
    }

    /// 行の中のボタンは、行の枠に収まっていても行に覆われていない
    func testAButtonInsideTheRowIsNotHiddenByTheRow() {
        let list = [element(1, "other", nil, depth: 1, scroll: true, 0, 0, 400, 600), element(2, "staticText", "見出し", depth: 2, 0, 0, 400, 40),
                    element(3, "button", "行", depth: 2, 0, 40, 400, 60), element(4, "button", "削除", depth: 3, 160, 45, 80, 40)]
        XCTAssertEqual(match("見出し:below(.button&&削除)", list), 4)
        XCTAssertEqual(match("見出し:below", list), 4)
    }

    func testAnOrdinalLargerThanTheMatchesInTheScopeIsSaidAsSuch() {
        let list = [element(1, "button", "戻る", depth: 1, 0, 0, 50, 40), element(2, "other", nil, id: "list", depth: 1, scroll: true, 0, 50, 400, 200),
                    element(3, "button", "行 1", depth: 2, 0, 50, 400, 50), element(4, "button", "行 2", depth: 2, 0, 100, 400, 50)]
        let locator = FTSelector.parse("#list >> .button[3]").primary
        XCTAssertEqual(LocatorResolver.ordinalBeyondScope(locator, in: list), 2)
        XCTAssertNil(LocatorResolver.targetOutsideScope(locator, in: list), "戻る は対象そのものではない")
        let hint = StepExecutor.scopeReasonHint(FlowStep(action: "tap", locator: locator), list, isAndroid: true)
        XCTAssertTrue(hint.contains("2 elements match") && hint.contains("no [3]"), hint)
        XCTAssertNil(LocatorResolver.ordinalBeyondScope(FTSelector.parse("#list >> .button[2]").primary, in: list))
    }

    /// スコープの中に型の合う物が1つも無い(Android の行は clickable)とき、画面全体で数えた別の部品を「対象そのもの」と言わない
    func testAnOrdinalWithNoMatchInTheScopeDoesNotNameAnotherElement() {
        let list = [element(1, "button", "戻る", depth: 1, 0, 0, 50, 40), element(2, "other", nil, id: "list", depth: 1, scroll: true, 0, 50, 400, 200),
                    element(3, "clickable", "行 1", depth: 2, 0, 50, 400, 50)]
        let locator = FTSelector.parse("#list >> .button[1]").primary
        XCTAssertNil(LocatorResolver.targetOutsideScope(locator, in: list))
        let hint = StepExecutor.scopeReasonHint(FlowStep(action: "tap", locator: locator), list, isAndroid: true)
        XCTAssertTrue(hint.contains("nothing in the tree now matches the part before [1]"), hint)
        XCTAssertEqual(LocatorResolver.targetOutsideScope(FTSelector.parse("#list >> 戻る").primary, in: list)?.ref, 1, "番号の無い指定は従来どおり")
    }

    /// 番号の1番目が送りで替わった・一覧の外の隣で見つかった
    func testSearchCaveats() {
        func snap(_ rows: [Int], actions: [String]) -> SnapshotResponse {
            var list = element(1, "other", nil, id: "list", depth: 1, scroll: true, 0, 0, 400, 200)
            list.scrollActions = actions
            let inside = rows.enumerated().map { element($0.offset + 2, "button", "行 \($0.element)", depth: 2, 0, Double($0.offset) * 50, 400, 50) }
            return SnapshotResponse(sessionBundleID: nil, screen: FTRect(x: 0, y: 0, width: 400, height: 800),
                                    elements: [list] + inside + [element(99, "button", "タグ", depth: 1, 0, 300, 400, 50)], truncatedCount: 0)
        }
        let start = snap([1, 2, 3, 4], actions: ["forward"]), moved = snap([5, 6, 7, 8], actions: ["forward", "backward"])
        let second = FTSelector.parse("#list >> .button[2]").primary
        XCTAssertTrue(SearchMatchCaveat.ordinalShifted(second, from: start, to: moved))
        XCTAssertFalse(SearchMatchCaveat.ordinalShifted(second, from: start, to: start))
        XCTAssertFalse(SearchMatchCaveat.ordinalShifted(FTSelector.parse("行 2").primary, from: start, to: moved))

        func left(_ selector: String, _ snapshot: SnapshotResponse, _ finger: FTSwipeDirection) -> Bool {
            let locator = FTSelector.parse(selector).primary
            guard let target = LocatorResolver.match(locator, in: snapshot) else { XCTFail(selector); return false }
            return SearchMatchCaveat.leftTheList(locator, target: target, in: snapshot, finger: finger)
        }
        XCTAssertTrue(left("行 4:below", start, .up))
        XCTAssertFalse(left("行 3:below", start, .up), "同じ一覧の中")
        XCTAssertFalse(left("行 4:below", snap([1, 2, 3, 4], actions: ["backward"]), .up), "一覧は端に着いている")
        XCTAssertFalse(left("行 4:below", start, .down), "送る向きと逆")
    }

    /// Flutter のミニプレーヤー: 面(#mini_player)は候補に並ばず、裏の一覧の行のほうが再生ボタンより近い
    func testARowBehindThePanelHoldingTheAnchorComesLast() {
        let tree = [element(1, "scrollView", nil, depth: 1, scroll: true, 0, 492, 1280, 2364), element(2, "button", "本文 14", depth: 2, 0, 2692, 1280, 164),
                    element(3, "other", nil, id: "mini_player", depth: 1, 0, 2664, 1280, 192),
                    element(4, "staticText", "再生中: トラック 1", id: "txt_mini_title", depth: 2, 48, 2729, 1016, 63),
                    element(5, "button", "再生", id: "btn_mini_play", depth: 2, 1118, 2730, 84, 60)]
        XCTAssertEqual(match("#txt_mini_title:right", tree), 5)
    }

    /// 開いたメニュー(RN): 裏の欄の文字は一覧の中に無く、メニューの台が覆っている。台の外の文字は今までどおり選べる
    func testTextUnderAnOpenMenuComesLast() {
        let tree = [element(1, "staticText", "果物", depth: 1, 48, 663, 193, 70), element(9, "staticText", "合計", depth: 1, 48, 1100, 300, 57),
                    element(2, "button", "Close menu", depth: 1, 0, 0, 1280, 2856), element(3, "other", nil, id: "menu-view", depth: 1, 48, 528, 384, 480),
                    element(4, "clickable", "コピー", depth: 2, 48, 552, 384, 144), element(5, "staticText", "コピー", depth: 3, 96, 588, 300, 72),
                    element(6, "clickable", "共有", depth: 2, 48, 696, 384, 144), element(7, "staticText", "共有", depth: 3, 96, 732, 300, 72)]
        XCTAssertEqual(match("コピー:below", tree), 7)
        XCTAssertEqual(match("コピー:below(合計)", tree), 9)
    }

    /// シートの暗幕は基準を囲むが木では親でない。基準の載った行(木の親)は `:above(.clickable)` で今までどおり選べる
    func testTheBackdropOfASheetComesLastButTheAnchorsOwnRowDoesNot() {
        let sheet = [element(1, "button", "Bottom sheet backdrop", depth: 1, 0, 0, 1280, 2856),
                     element(4, "scrollView", nil, id: "list_sheet", depth: 1, scroll: true, 0, 1214, 1280, 1642),
                     element(2, "button", "選択肢 1", depth: 2, 48, 1300, 1184, 100), element(3, "button", "選択肢 2", depth: 2, 48, 1450, 1184, 100)]
        XCTAssertEqual(match("選択肢 1:below", sheet), 3)
        XCTAssertEqual(match("選択肢 2:above", sheet), 2)
        let row = [element(1, "clickable", nil, depth: 1, 0, 100, 400, 100), element(2, "button", "詳細", depth: 2, 0, 110, 100, 20),
                   element(3, "staticText", "住所", depth: 2, 0, 160, 400, 20)]
        XCTAssertEqual(match("住所:above(.clickable)", row), 1)
    }

    /// CMP は選択中のボタンの中に状態の無い同じ文字を出す。`checked=false` はその文字に一致しない(選ばれていない側・状態の無い普通の文字は一致する)
    func testUncheckedDoesNotMatchTheTextOfACheckedButton() {
        var on = element(1, "button", "日", depth: 1, 0, 0, 100, 40)
        on.checked = true
        let tree = [on, element(2, "staticText", "日", depth: 2, 40, 10, 20, 20),
                    element(3, "button", "週", depth: 1, 100, 0, 100, 40), element(4, "staticText", "週", depth: 2, 140, 10, 20, 20),
                    element(5, "staticText", "説明", depth: 1, 0, 60, 100, 20)]
        XCTAssertNil(match("日&&checked=false", tree))
        XCTAssertEqual(match("日&&checked=true", tree), 1)
        XCTAssertNotNil(match("週&&checked=false", tree))
        XCTAssertEqual(match("説明&&checked=false", tree), 5)
    }

    /// 行と行の中のスイッチが同じラベルを持つ形。スイッチは行の文字ではない
    func testASwitchNamedLikeItsRowIsStillReached() {
        let row = [element(1, "button", "ダークモード", depth: 1, 0, 100, 400, 60), element(2, "staticText", "ダークモード", depth: 2, 16, 120, 120, 20),
                   element(3, "switch", "ダークモード", depth: 2, 330, 115, 50, 30)]
        XCTAssertEqual(match("ダークモード:rightSwitch", row), 3)
        XCTAssertEqual(match("ダークモード:right", row), 3)
        // Android のチップ(下端で切れて中心がずれた形)の中の button はチップそのもの
        let chip = [element(1, "switch", "犬", depth: 1, 0, 100, 100, 40), element(2, "button", "犬", depth: 2, 0, 104, 100, 40),
                    element(3, "switch", "猫", depth: 1, 0, 160, 100, 40)]
        XCTAssertEqual(match("犬:below", chip), 3)
    }

    /// 画像の上に文字とアイコンを兄弟で重ねたカード。画像は暗幕ではない
    func testTheImageOrFaceOfACardIsNotABackdrop() {
        for type in ["image", "button"] {
            let card = [element(1, "staticText", "見出し", depth: 1, 0, 0, 400, 40), element(2, type, "写真", depth: 1, 0, 60, 400, 300),
                        element(3, "staticText", "宿の名前", depth: 1, 100, 300, 200, 30), element(4, "button", "保存", depth: 1, 150, 70, 60, 30),
                        element(5, "button", "予約", depth: 1, 0, 700, 400, 60)]
            XCTAssertEqual(match("宿の名前:above(.image||.button)", card), 2, type)
            var scoped = [element(9, "other", nil, id: "card", depth: 1, 0, 60, 400, 300)] + card.filter { (2...4).contains($0.ref) }
            for index in 1..<scoped.count { (scoped[index].depth, scoped[index].keptDepth) = (2, 2) }
            scoped = [card[0]] + scoped + [card[4]]
            XCTAssertEqual(match("#card >> 宿の名前:above(.image||.button)", scoped), 2, "スコープで狭めても画面の大きさは木の全体から見る (\(type))")
        }
    }

    /// 全画面の透明な層に載った基準。層の裏の要素は見えているので後回しにしない
    func testAFullScreenLayerIsNotAPanel() {
        let tree = [element(1, "staticText", "名前", depth: 1, 0, 100, 100, 40), element(2, "button", "近い", depth: 1, 120, 100, 100, 40),
                    element(3, "other", nil, id: "overlay", depth: 1, 0, 0, 400, 800), element(4, "staticText", "印", depth: 2, 0, 110, 40, 20),
                    element(5, "button", "遠い", depth: 2, 320, 100, 60, 40)]
        XCTAssertEqual(match("印:rightButton", tree), 2)
    }

    private func match(_ selector: String, _ elements: [ElementInfo], screen: FTRect) -> Int? {
        LocatorResolver.match(FTSelector.parse(selector).primary, in: SnapshotResponse(sessionBundleID: nil, screen: screen, elements: elements,
                                                                                      truncatedCount: 0))?.ref
    }

    /// 広げたシート(画面の9割ほど)は面のまま = 裏のボタンは後。画面の外のドロワーは画面の大きさに数えない
    func testTheScreenSizeDecidesWhatIsAPanelOrABackdrop() {
        let screen = FTRect(x: 0, y: 0, width: 402, height: 874)
        let sheet = [element(1, "button", "編集", depth: 1, 250, 70, 44, 44), element(2, "other", nil, depth: 1, 0, 62, 402, 812),
                     element(3, "staticText", "見出し", depth: 2, 160, 80, 80, 24), element(4, "button", "閉じる", depth: 2, 340, 70, 44, 44)]
        XCTAssertEqual(match("見出し:rightButton", sheet, screen: screen), 4)
        var nested = sheet
        nested.insert(element(6, "staticText", "裏の字", depth: 2, 255, 80, 30, 20), at: 1)
        nested.append(element(7, "staticText", "面の字", depth: 3, 345, 80, 30, 20))
        XCTAssertEqual(match("見出し:rightButton >> .staticText", nested, screen: screen), 7, "`>>` の左に置いても指す先は同じ")
        XCTAssertEqual(match("見出し:rightButton >> .staticText", nested), 7, "画面の大きさを渡さない呼び手も同じ")
        let dialog = [element(1, "other", nil, id: "drawer", depth: 1, -320, 0, 320, 874), element(2, "button", "幕", depth: 1, 0, 0, 402, 874),
                      element(3, "other", nil, depth: 1, 40, 300, 320, 400), element(4, "button", "変更", depth: 2, 60, 320, 280, 40),
                      element(5, "staticText", "住所", depth: 2, 60, 640, 280, 30)]
        XCTAssertEqual(match("住所:above(.button)", dialog, screen: screen), 4)
    }
}
