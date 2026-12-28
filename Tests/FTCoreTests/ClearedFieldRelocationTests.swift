// replace の消去の後の引き直しは DSL と MCP で同じ判定(ClearedFieldRelocation.relocate)。同じ画面で片方だけ引けると、
// MCP で通った手順が DSL(ft_batch・シナリオ)では「消した・打っていない」で落ちる

import XCTest
@testable import FTCore

final class ClearedFieldRelocationTests: XCTestCase {
    private func field(_ ref: Int, y: Double, placeholder: String?) -> ElementInfo {
        ElementInfo(ref: ref, type: "textField", identifier: nil, label: nil, value: nil, placeholder: placeholder,
                    enabled: true, frame: FTRect(x: 20, y: y, width: 300, height: 40), depth: 3)
    }

    /// id の無いアラートの欄がキーボードで持ち上がった: DSL の経路も placeholder で引き直す
    func testTheDSLPathFindsAMovedFieldWithoutIdByPlaceholder() {
        let before = field(3, y: 400, placeholder: "入力")
        let snapshot = SnapshotResponse(sessionBundleID: "a", screen: FTRect(x: 0, y: 0, width: 402, height: 874),
                                        elements: [field(11, y: 250, placeholder: "入力"), field(12, y: 600, placeholder: "別")],
                                        truncatedCount: 0)
        var step = FlowStep(action: "type")
        var locator = FlowLocator()
        locator.placeholder = "存在しない"
        step.locator = locator
        XCTAssertEqual(ClearedFieldRelocation.relocateAfterClear(before, step: step, in: snapshot, before: [before])?.ref, 11)
        XCTAssertEqual(ClearedFieldRelocation.relocate(before, in: snapshot.elements, before: [before])?.ref, 11)
    }

    /// Flutter のパスワード欄は焦点が付くと型が textField → secureTextField に変わる(id は外側の部品に付く)
    func testAFieldWhoseTypeChangesWithFocusIsTheSameField() {
        func password(_ type: String, label: String = "パスワード") -> ElementInfo {
            ElementInfo(ref: 1, type: type, identifier: nil, label: label, value: nil, placeholder: nil, enabled: true,
                        frame: FTRect(x: 16, y: 355, width: 370, height: 56), depth: 3)
        }
        let before = password("textField")
        XCTAssertNotNil(ClearedFieldRelocation.relocate(before, in: [password("secureTextField")], before: [before]))
        XCTAssertNil(ClearedFieldRelocation.relocate(before, in: [password("secureTextField", label: "確認")], before: [before]))
        XCTAssertNil(ClearedFieldRelocation.relocate(before, in: [password("staticText")], before: [before]))
    }

    /// RN(Paper)の見出しの文字は焦点が付くと木から消える。その場所を囲む焦点のある欄が、消した欄
    func testALabelInsideTheFieldLeadsToTheFocusedFieldAroundIt() {
        var label = field(1, y: 418, placeholder: nil)
        label.type = "staticText"; label.identifier = "field_number-label-inactive"; label.frame = FTRect(x: 30, y: 418, width: 40, height: 20)
        var around = field(2, y: 408, placeholder: nil)
        XCTAssertNil(ClearedFieldRelocation.relocate(label, in: [around], before: [label]), "焦点の無い欄は、消した欄とは言えない")
        around.focused = true
        XCTAssertEqual(ClearedFieldRelocation.relocate(label, in: [around, field(3, y: 500, placeholder: nil)], before: [label])?.ref, 2)
        around.frame.y = 600
        XCTAssertNil(ClearedFieldRelocation.relocate(label, in: [around], before: [label]), "別の場所の焦点の欄")
    }

    /// 推測の段(④ placeholder)は、横の位置・幅が違う欄を同じ欄とは読まない。焦点のある同じ型の欄では引かない(縦に並んだフォームは
    /// 列がそろうので区別にならず、焦点が次の欄へ移った画面で別の欄に打つ)
    func testGuessingStepsOnlyAcceptAMoveAlongTheKeyboardsAxis() {
        let before = field(3, y: 400, placeholder: "入力")
        var sideways = field(11, y: 250, placeholder: "入力")
        sideways.frame = FTRect(x: 40, y: 250, width: 300, height: 40)
        XCTAssertNil(ClearedFieldRelocation.relocate(before, in: [sideways], before: [before]), "横にずれた同じ placeholder の欄")
        var focusedElsewhere = field(12, y: 250, placeholder: nil)
        focusedElsewhere.frame = FTRect(x: 20, y: 250, width: 200, height: 40)
        focusedElsewhere.focused = true
        XCTAssertNil(ClearedFieldRelocation.relocate(before, in: [focusedElsewhere], before: [before]), "幅の違う焦点の欄")
        var focusedAbove = field(13, y: 250, placeholder: nil)
        focusedAbove.focused = true
        let other = field(14, y: 330, placeholder: nil)
        XCTAssertNil(ClearedFieldRelocation.relocate(before, in: [focusedAbove, other], before: [before]), "焦点のある同じ列の欄でも引かない")
        var only = field(15, y: 250, placeholder: nil)
        only.placeholder = nil
        let noHint = field(16, y: 400, placeholder: nil)
        XCTAssertEqual(ClearedFieldRelocation.relocate(noHint, in: [only], before: [noHint])?.ref, 15,
                       "id も placeholder も無い欄は、その型の欄が木に1つだけで同じ列なら引く(アラートの入力欄)")
    }

    /// 同じ id の欄が2つ(Android の時刻ピッカーの時と分 = どちらも `numberpicker_input`): 消した欄と同じ枠の方を採る。
    /// 枠も重なるなら決めない(別の欄に打たない)
    func testDuplicateIdentifiersAreTiedBrokenByTheSameFrame() {
        func picker(_ ref: Int, x: Double, value: String?) -> ElementInfo {
            ElementInfo(ref: ref, type: "textField", identifier: "numberpicker_input", label: nil, value: value, placeholder: nil,
                        enabled: true, frame: FTRect(x: x, y: 1169, width: 192, height: 144), depth: 15)
        }
        let before = picker(454, x: 425, value: "14")
        let after = [picker(11, x: 425, value: nil), picker(16, x: 663, value: "14")]
        XCTAssertEqual(ClearedFieldRelocation.relocate(before, in: after, before: [before])?.ref, 11)
        XCTAssertNil(ClearedFieldRelocation.relocate(before, in: [picker(11, x: 425, value: nil), picker(12, x: 425, value: nil)], before: [before]))
    }

    /// 編集を始めると欄の右に付属のボタンが出て幅だけ縮んだ(標準アプリのリマインダーの題名の欄 332 → 298pt。同じ型・同じラベルの欄が並ぶ)。
    /// 左上と高さが同じ1つは同じ欄として引く。位置の違う同じラベルの欄は引かない
    func testAFieldThatOnlyNarrowedIsFoundAgain() {
        func title(_ ref: Int, y: Double, width: Double) -> ElementInfo {
            ElementInfo(ref: ref, type: "textField", identifier: nil, label: "タイトル", value: nil, placeholder: nil,
                        enabled: true, frame: FTRect(x: 54, y: y, width: width, height: 23), depth: 3)
        }
        let before = title(13, y: 228, width: 332)
        let after = [title(49, y: 228, width: 298), title(58, y: 338, width: 332), title(61, y: 382, width: 332)]
        XCTAssertEqual(ClearedFieldRelocation.relocate(before, in: after, before: [before])?.ref, 49)
        // 実画面の形(同じ列に同じラベルの欄が並ぶ)で、縮んだ欄の位置まで変わったら引かない
        let moved = [title(49, y: 240, width: 298), title(58, y: 338, width: 332), title(61, y: 382, width: 332)]
        XCTAssertNil(ClearedFieldRelocation.relocate(before, in: moved, before: [before]), "位置が変わった同じラベルの欄は推測で採らない")
    }

    /// 同じ名前の欄が並ぶ Web のフォーム: ページのずれを足した位置の欄だけを採る(名前で引くと先頭の別の欄に打つ)
    func testPicksTheTwinThatMovedWithThePage() {
        func web(_ ref: Int, _ type: String, _ label: String, y: Double) -> ElementInfo {
            var e = ElementInfo(ref: ref, type: type, identifier: nil, label: label, value: nil, placeholder: nil,
                                enabled: true, frame: FTRect(x: 32, y: y, width: 300, height: 40), depth: 3)
            e.web = true
            return e
        }
        let before = [web(1, "staticText", "代表者", y: 100), web(2, "textField", "氏名", y: 150),
                      web(3, "staticText", "同行者", y: 400), web(4, "textField", "氏名", y: 450)]
        let step = FlowStep(action: "type", locator: FlowLocator(label: "氏名", index: 2))
        func picked(_ after: [ElementInfo]) -> Int? {
            let tree = SnapshotResponse(sessionBundleID: nil, screen: FTRect(x: 0, y: 0, width: 400, height: 800), elements: after, truncatedCount: 0)
            return ClearedFieldRelocation.relocateAfterClear(before[3], step: step, in: tree, before: before)?.ref
        }
        // 200 送られて、代表者の欄は画面の外。新しく下の欄が見えた(番号 2 番目は別の欄を指す)
        XCTAssertEqual(picked([web(13, "staticText", "同行者", y: 200), web(14, "textField", "氏名", y: 250), web(16, "textField", "氏名", y: 550)]), 14)
        XCTAssertEqual(picked([web(12, "textField", "氏名", y: 150), web(14, "textField", "氏名", y: 450)]), 14, "動いていない")
        XCTAssertNil(picked([web(13, "staticText", "同行者", y: -100), web(16, "textField", "氏名", y: 300)]), "欄は画面の外 = 残った別の欄を採らない")
    }

    /// 貼り付いた帯・下のタブのほうが数が多くても、中身のずれで引く。どちらとも読めるときは撃たない
    func testStickyBarsDoNotDecideWhichTwinItWas() {
        func web(_ ref: Int, _ type: String, _ label: String?, y: Double, placeholder: String? = nil) -> ElementInfo {
            var e = ElementInfo(ref: ref, type: type, identifier: nil, label: label, value: nil, placeholder: placeholder,
                                enabled: true, frame: FTRect(x: 32, y: y, width: 300, height: 40), depth: 3)
            e.web = true
            return e
        }
        let bars = ["戻る", "題名", "地図", "予約"].enumerated().map { web(100 + $0.offset, "button", $0.element, y: Double($0.offset) * 5) }
        let before = bars + [web(1, "staticText", "同行者", y: 100), web(2, "textField", "氏名", y: 200), web(3, "textField", "氏名", y: 260)]
        func picked(_ after: [ElementInfo]) -> Int? { ClearedFieldRelocation.relocate(before[5], in: bars + after, before: before)?.ref }
        XCTAssertEqual(picked([web(1, "staticText", "同行者", y: 50), web(12, "textField", "氏名", y: 150), web(13, "textField", "氏名", y: 210)]), 12)
        XCTAssertNil(picked([web(1, "staticText", "同行者", y: 40), web(12, "textField", "氏名", y: 140), web(13, "textField", "氏名", y: 200)]))
        // 消した欄は画面の外へ出て、ずれがちょうど欄の間隔ぶん = 隣の欄が消した欄の居た所に来た
        let wide = [web(1, "staticText", "同行者", y: 400), web(2, "textField", "氏名", y: 150), web(3, "textField", "氏名", y: 450)]
        XCTAssertNil(ClearedFieldRelocation.relocate(wide[1], in: [web(1, "staticText", "同行者", y: 100), web(13, "textField", "氏名", y: 150)], before: wide))
        // ヒントの違う欄は同じ名前の欄ではない
        let named = [web(1, "textField", nil, y: 100, placeholder: "姓"), web(2, "textField", nil, y: 160, placeholder: "名")]
        let after = [web(11, "textField", nil, y: 37, placeholder: "姓"), web(12, "textField", nil, y: 97, placeholder: "名")]
        XCTAssertEqual(ClearedFieldRelocation.relocate(named[1], in: after, before: named)?.ref, 12)
    }

    /// Web のページが自分で送られて欄が外れた: 両方の木にある部品のずれの向きから、戻す指の向きを決める
    func testScrollsBackOnlyWhenThePageItselfMoved() {
        func web(_ id: String, y: Double, web: Bool? = true) -> ElementInfo {
            var e = ElementInfo(ref: Int(y), type: "textField", identifier: id, label: nil, value: nil, placeholder: nil,
                                enabled: true, frame: FTRect(x: 32, y: y, width: 300, height: 40), depth: 3)
            e.web = web
            return e
        }
        let before = [web("bar", y: 110), web("memo", y: 400), web("company", y: 560)]
        XCTAssertEqual(ClearedFieldRelocation.fingerBack(to: before[1], before: before, after: [web("bar", y: 110), web("company", y: 260)]), .down)
        XCTAssertEqual(ClearedFieldRelocation.fingerBack(to: before[1], before: before, after: [web("bar", y: 110), web("company", y: 760)]), .up)
        XCTAssertNil(ClearedFieldRelocation.fingerBack(to: before[1], before: before, after: [web("bar", y: 110), web("other", y: 260)]),
                     "貼り付いた帯だけが同じ = 送られたと言えない")
        let split = before + [web("total", y: 700)]
        XCTAssertNil(ClearedFieldRelocation.fingerBack(to: split[1], before: split, after: [web("company", y: 260), web("total", y: 800)]),
                     "向きがそろわない = 並べ替え")
        XCTAssertNil(ClearedFieldRelocation.fingerBack(to: web("memo", y: 400, web: nil), before: before, after: [web("company", y: 260)]))
    }
}
