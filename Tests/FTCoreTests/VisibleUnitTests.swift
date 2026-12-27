// 画面に見えている1つを1つと数える(LocatorResolver.visibleUnits)・文の中の部品を選ぶ・上下左右の帯。

import XCTest
@testable import FTCore

final class VisibleUnitTests: XCTestCase {

    private func element(_ ref: Int, _ type: String, _ label: String?, depth: Int, web: Bool? = nil,
                         x: Double = 0, y: Double = 0, width: Double = 100, height: Double = 20) -> ElementInfo {
        ElementInfo(ref: ref, type: type, identifier: nil, label: label, value: nil, placeholder: nil, enabled: true,
                    frame: FTRect(x: x, y: y, width: width, height: height), depth: depth, web: web)
    }
    private func snapshot(_ elements: [ElementInfo]) -> SnapshotResponse {
        SnapshotResponse(sessionBundleID: nil, screen: FTRect(x: 0, y: 0, width: 400, height: 800), elements: elements, truncatedCount: 0)
    }
    private func refs(_ selector: String, _ elements: [ElementInfo]) -> [Int] {
        LocatorResolver.unionCandidates([FTSelector.parse(selector).primary], elements: elements).map(\.ref)
    }
    private func match(_ selector: String, _ elements: [ElementInfo]) -> Int? {
        LocatorResolver.matchDetailed(FTSelector.parse(selector).primary, elements: elements)?.0.ref
    }

    /// ボタンと中の文字は1つ。返すのは押せる外側・`[n]` も同じ数え方
    func testAButtonAndItsTextAreOne() {
        let rows = (0..<3).flatMap { [element($0 * 2 + 1, "button", "項目", depth: 1, y: Double($0) * 40),
                                      element($0 * 2 + 2, "staticText", "項目", depth: 2, y: Double($0) * 40)] }
        XCTAssertEqual(refs("項目", rows), [1, 3, 5])
        XCTAssertEqual(match("項目&&[2]", rows), 3)
        XCTAssertEqual(match("項目&&[4]", rows), nil)
        XCTAssertEqual(refs(".staticText&&項目", rows), [2, 4, 6])
        XCTAssertEqual(refs(".button", rows), [1, 3, 5])
    }

    /// 同じ文字でも親子でなければ別々
    func testSiblingsWithTheSameTextAreCountedSeparately() {
        XCTAssertEqual(refs("項目", [element(1, "button", "項目", depth: 1), element(2, "staticText", "項目", depth: 1)]), [1, 2])
    }

    /// 一致を2つ以上含む入れ物は数えず、1つだけ含む行は行で返す
    func testAContainerHoldingSeveralMatchesIsNotCounted() {
        let list = [element(1, "other", "項目 A, 項目 B", depth: 1), element(2, "cell", "項目 A, 残り", depth: 2),
                    element(3, "staticText", "項目 A", depth: 3), element(4, "staticText", "項目 B", depth: 2)]
        XCTAssertEqual(refs("*項目*", list), [2, 4])
        XCTAssertEqual(match("*項目*", list), 1, "[n] を書かない選び方はアプリでは木の先頭のまま")
    }

    /// 欄の名前と、その元になった隣の文字は、画面に見えているのは1つ。数える・確かめる・基準にするのは文字、操作と値は欄
    func testAFieldNamedByTheTextBesideItIsOne() {
        let form = [element(1, "staticText", "人数", depth: 1, web: true), element(2, "textField", "人数", depth: 1, web: true, y: 30),
                    element(3, "checkBox", "朝食", depth: 1, web: true, y: 60, width: 20),
                    element(4, "staticText", "朝食", depth: 1, web: true, x: 30, y: 60)]
        XCTAssertEqual(refs("人数", form), [1])
        XCTAssertEqual(refs("朝食", form), [4])
        XCTAssertEqual(match("朝食", form), 4)
        XCTAssertEqual(refs(".textField&&人数", form), [2], "型で指せば欄")
        func chosen(_ label: String, action: String? = nil, assert: String? = nil) -> Int? {
            var step = FlowStep(action: action, locator: FlowLocator(label: label))
            step.assert = assert
            return LocatorResolver.resolveDetailed(step: step, in: snapshot(form))?.element.ref
        }
        for action in ["type", "clearInput", "tap", "setPickerValue", "setSliderValue"] { XCTAssertEqual(chosen("人数", action: action), 2, action) }
        XCTAssertEqual(chosen("朝食", action: "tap"), 3)
        XCTAssertEqual(chosen("人数", assert: "valueEquals"), 2)
        XCTAssertEqual(chosen("人数", assert: "textEquals"), 1)
        XCTAssertEqual(chosen("人数", assert: "exists"), 1)
    }

    /// 押せる文字(button)や、文字と欄を包む押せる行に当たっても、チェック・値・入力は同じ名前の欄を見る。
    /// 押す・有効か・チェックを自分で申告する押せる物は、押せる物のまま
    func testStepsForAFieldLeaveThePressableTextWithTheSameName() {
        func chosen(_ page: [ElementInfo], action: String? = nil, assert: String? = nil) -> Int? {
            var step = FlowStep(action: action, locator: FlowLocator(label: "朝食つき"))
            step.assert = assert
            return LocatorResolver.resolveDetailed(step: step, in: snapshot(page))?.element.ref
        }
        let pressable = [element(1, "button", "朝食つき", depth: 1, web: true), element(2, "checkBox", "朝食つき", depth: 1, web: true, x: 120)]
        for assert in ["checked", "notChecked", "valueEquals"] { XCTAssertEqual(chosen(pressable, assert: assert), 2, assert) }
        for action in ["type", "clearInput", "setPickerValue", "setSliderValue"] { XCTAssertEqual(chosen(pressable, action: action), 2, action) }
        XCTAssertEqual(chosen(pressable, action: "tap"), 1)
        XCTAssertEqual(chosen(pressable, assert: "enabled"), 1)
        var toggle = pressable
        toggle[0].checked = false
        XCTAssertEqual(chosen(toggle, assert: "notChecked"), 1)
        for label in ["朝食つき", "プラン"] {
            let row = [element(1, "button", label, depth: 1, web: true, width: 300), element(2, "staticText", "朝食つき", depth: 2, web: true),
                       element(3, "switch", "朝食つき", depth: 2, web: true, x: 240)]
            XCTAssertEqual(chosen(row, assert: "notChecked"), 3, label)
        }
    }

    /// 同じ名前の欄が並ぶなら近いほう。アプリの木・名前を中に描く部品は変えない
    func testTheNearestNamedFieldIsChosenOnlyOnTheWeb() {
        let pair = [element(1, "staticText", "氏名", depth: 1, web: true), element(2, "textField", "氏名", depth: 1, web: true, y: 30),
                    element(3, "staticText", "氏名", depth: 1, web: true, y: 300), element(4, "textField", "氏名", depth: 1, web: true, y: 330)]
        XCTAssertEqual(refs("氏名", pair), [1, 3])
        XCTAssertEqual(LocatorResolver.controlNamed(by: pair[2], in: pair)?.ref, 4)
        let app = [element(1, "staticText", "氏名", depth: 1), element(2, "textField", "氏名", depth: 1, y: 30)]
        XCTAssertEqual(refs("氏名", app), [1, 2])
        XCTAssertNil(LocatorResolver.controlNamed(by: app[0], in: app))
        let card = [element(1, "checkBox", "朝食", depth: 1, web: true), element(2, "staticText", "朝食", depth: 2, web: true)]
        XCTAssertEqual(refs("朝食", card), [1])
    }

    /// ボタン・リンクの中の文字は、同じ名前の欄の名前ではない(虫眼鏡の欄の隣の「検索」ボタン)
    func testAButtonsTextIsNotTheNameOfAField() {
        for role in ["button", "link"] {
            let page = [element(1, "textField", "検索", depth: 1, web: true), element(2, role, "検索", depth: 1, web: true, y: 50),
                        element(3, "staticText", "検索", depth: 2, web: true, y: 50)]
            XCTAssertEqual(match("検索", page), 1, role)
            XCTAssertNil(LocatorResolver.controlNamed(by: page[2], in: page), role)
        }
    }

    /// Web の文は、部分一致が中の部品にも当たれば部品を選ぶ。リンクは文字の外側
    func testAPartInsideAWebSentenceIsChosen() {
        let page = [element(1, "staticText", "続けると規約に同意します", depth: 1, web: true),
                    element(2, "link", "規約", depth: 2, web: true), element(3, "staticText", "規約", depth: 3, web: true)]
        XCTAssertEqual(match("*規約*", page), 2)
        XCTAssertEqual(refs("*規約*", page), [2])
        XCTAssertEqual(match("*同意*", page), 1)
        XCTAssertEqual(match("続けると規約に同意します", page), 1)
    }

    /// 文を押したら中のただ1つの押せる部品を押す。2つ以上・押さない操作は文のまま
    func testTappingASentencePressesTheOnlyLinkInside() {
        let one = [element(1, "staticText", "規約を見る", depth: 1, web: true), element(2, "link", "規約", depth: 2, web: true)]
        let two = one + [element(3, "link", "見る", depth: 2, web: true)]
        func pressed(_ action: String, _ elements: [ElementInfo], linkText: String? = nil) -> Int? {
            var step = FlowStep(action: action, locator: FlowLocator(label: "規約を見る"))
            step.linkText = linkText
            return LocatorResolver.resolveDetailed(step: step, in: SnapshotResponse(sessionBundleID: nil, screen: FTRect(x: 0, y: 0, width: 400, height: 800), elements: elements, truncatedCount: 0))?.element.ref
        }
        XCTAssertEqual(pressed("tap", one), 2)
        XCTAssertEqual(pressed("tap", two), 1)
        XCTAssertEqual(pressed("tap", one, linkText: "規約"), 1)
        XCTAssertEqual(pressed("exists", one), 1)
    }

    /// 短い見出しのすぐ下の広い欄は「下」。基準を中に含む行・見出しより上の物は入らない
    func testAWideFieldUnderAShortLabelIsBelow() {
        let label = element(1, "staticText", "電話", depth: 1, x: 16, y: 100, width: 32)
        let field = element(2, "textField", nil, depth: 1, x: 16, y: 120, width: 300, height: 40)
        let row = element(3, "cell", "行", depth: 1, x: 0, y: 90, width: 400, height: 200)
        let above = element(4, "textField", nil, depth: 1, x: 16, y: 40, width: 300, height: 40)
        let all = [label, field, row, above]
        XCTAssertEqual(LocatorResolver.directionalCandidates(all, anchor: label, direction: .below).map(\.ref), [2])
        XCTAssertEqual(LocatorResolver.directionalCandidates(all, anchor: label, direction: .above).map(\.ref), [4])
    }

    /// 横も同じ: 低い見出しの右の背の高い欄は「右」。離れた列(基準の高さに掛からない)は入らない
    func testATallAreaBesideAShortLabelIsRight() {
        let label = element(1, "staticText", "要望", depth: 1, x: 16, y: 100, width: 40)
        let area = element(2, "textView", nil, depth: 1, x: 80, y: 95, width: 200, height: 120)
        let lower = element(3, "textView", nil, depth: 1, x: 80, y: 115, width: 200, height: 120)
        XCTAssertEqual(LocatorResolver.directionalCandidates([label, area, lower], anchor: label, direction: .right).map(\.ref), [2])
        let leftArea = element(4, "textView", nil, depth: 1, x: 100, y: 95, width: 200, height: 120)
        let rightLabel = element(5, "staticText", "要望", depth: 1, x: 320, y: 100, width: 40)
        XCTAssertEqual(LocatorResolver.directionalCandidates([leftArea], anchor: rightLabel, direction: .left).map(\.ref), [4])
    }

    /// Web のカードの名前の上のボタンは、カード自身ではなくカードの中のボタン。中に無ければカード。
    /// アプリは近い順のまま(行の中の住所から行を指す `住所:above.clickable` の指す先を変えない)
    func testAPartInsideTheCardComesBeforeTheCardAroundTheAnchor() {
        func picked(web: Bool, _ keep: Set<Int>) -> [Int] {
            let card = element(1, "button", "花霞の離れ", depth: 1, web: web, x: 0, y: 100, width: 300, height: 300)
            let heart = element(2, "button", nil, depth: 2, web: web, x: 120, y: 110, width: 44, height: 44)
            let name = element(3, "staticText", "花霞の離れ", depth: 2, web: web, x: 100, y: 330, width: 100)
            return LocatorResolver.directionalCandidates([card, heart].filter { keep.contains($0.ref) }, anchor: name, direction: .above).map(\.ref)
        }
        XCTAssertEqual(picked(web: true, [1, 2]), [2, 1])
        XCTAssertEqual(picked(web: true, [1]), [1])
        XCTAssertEqual(picked(web: false, [1, 2]), [1, 2])
    }

    /// アプリでは、見出しの帯に入る物が、見出しより幅の広い物より先(書いてあるシナリオの指す先を変えない)。Web は近い順
    func testAWideFieldNeverOvertakesAPartInTheBandOnAnApp() {
        func below(web: Bool) -> [Int] {
            let label = element(1, "staticText", "氏名", depth: 1, web: web, x: 16, y: 100, width: 40)
            let wide = element(2, "textField", nil, depth: 1, web: web, x: 16, y: 130, width: 300, height: 40)
            let narrow = element(3, "textField", nil, depth: 1, web: web, x: 16, y: 200, width: 40, height: 40)
            return LocatorResolver.directionalCandidates([wide, narrow], anchor: label, direction: .below).map(\.ref)
        }
        XCTAssertEqual(below(web: false), [3, 2])
        XCTAssertEqual(below(web: true), [2, 3])
    }

    /// 状態の検証は、同じ名前の文字ではなく部品を見る
    func testStateChecksReadTheControlNotItsText() {
        let box = element(1, "checkBox", "お知らせを受け取る", depth: 1, web: true, x: 0, y: 100, width: 24, height: 24)
        let text = element(2, "staticText", "お知らせを受け取る", depth: 1, web: true, x: 40, y: 100, width: 200)
        func seen(_ assert: String) -> Int? {
            LocatorResolver.resolveDetailed(step: FlowStep(assert: assert, locator: FlowLocator(label: "お知らせを受け取る")), in: SnapshotResponse(
                sessionBundleID: nil, screen: FTRect(x: 0, y: 0, width: 400, height: 800), elements: [box, text], truncatedCount: 0))?.element.ref
        }
        for assert in ["checked", "notChecked", "enabled", "disabled", "valueEquals"] { XCTAssertEqual(seen(assert), 1, assert) }
        XCTAssertEqual(seen("exists"), 2)
    }

    /// `exist("名前").enabledIsTrue()`: 掴んだのが Web の文字なら、状態は掴んだ値で決めず欄を見に行く
    func testAHeldWebTextDoesNotAnswerForItsField() {
        let text = element(1, "staticText", "人数", depth: 1, web: true), app = element(1, "staticText", "人数", depth: 1)
        for assert in ["enabled", "disabled"] { XCTAssertNil(HeldElementAssert.satisfied(assert: assert, expected: nil, element: text), assert) }
        XCTAssertEqual(HeldElementAssert.satisfied(assert: "enabled", expected: nil, element: app), true)
        XCTAssertEqual(HeldElementAssert.satisfied(assert: "disabled", expected: nil, element: app), false)
        XCTAssertEqual(HeldElementAssert.satisfied(assert: "enabled", expected: nil, element: element(2, "button", "送る", depth: 1, web: true)), true)
    }
}
