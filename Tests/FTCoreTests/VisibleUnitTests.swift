// 画面に見えている1つを1つと数える(LocatorResolver.visibleUnits)・文の中の部品を選ぶ・上下左右の帯。

import XCTest
@testable import FTCore

final class VisibleUnitTests: XCTestCase {

    private func element(_ ref: Int, _ type: String, _ label: String?, depth: Int, web: Bool? = nil, identifier: String? = nil,
                         x: Double = 0, y: Double = 0, width: Double = 100, height: Double = 20) -> ElementInfo {
        ElementInfo(ref: ref, type: type, identifier: identifier, label: label, value: nil, placeholder: nil, enabled: true,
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

    /// 提案するセレクタの数え方は解決側と同じ = 文の中の太字「全額」があっても、本物の「全額」は素のラベルで書ける
    func testSuggestedSelectorsDoNotCountSentenceParts() {
        var bold = element(2, "staticText", "全額", depth: 2, web: true)
        bold.sentencePart = true
        let page = [element(1, "staticText", "当日の取消は全額です", depth: 1, web: true, width: 300), bold, element(3, "staticText", "全額", depth: 1, web: true, y: 60)]
        func named(_ elements: [ElementInfo], _ ref: Int) -> String? {
            let snapshot = SnapshotResponse(sessionBundleID: nil, screen: FTRect(x: 0, y: 0, width: 400, height: 800), elements: elements, truncatedCount: 0)
            return SelectorNaming(snapshot).graded(for: elements.first { $0.ref == ref }!, in: snapshot)?.selector
        }
        XCTAssertEqual(named(page, 3), "全額")
        XCTAssertNotEqual(named(page, 2), "全額")
        XCTAssertEqual(named(Array(page[..<2]), 2), "全額")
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

    /// 文の一部だけを写した要素(太字・`<br>` の行)は、ほかに一致があれば選ばない・数えない。無ければ選ぶ
    func testAMarkedPartIsChosenOnlyWhenNothingElseMatches() {
        func part(_ ref: Int, _ label: String, depth: Int = 2, x: Double = 0, y: Double = 0, width: Double = 60) -> ElementInfo {
            var e = element(ref, "staticText", label, depth: depth, web: true, x: x, y: y, width: width)
            e.sentencePart = true
            return e
        }
        func chosen(_ locator: FlowLocator, _ page: [ElementInfo]) -> Int? { LocatorResolver.matchDetailed(locator, elements: page)?.0.ref }
        func count(_ locator: FlowLocator, _ page: [ElementInfo]) -> Int? { LocatorResolver.resolvedCandidates(locator, elements: page)?.count }

        // 説明文の中の太字は、後ろにある同じ名前のボタンの代わりにならない
        let sentence = [element(1, "staticText", "入力したら 保存 を押してください", depth: 1, web: true, width: 300), part(2, "保存", x: 80)]
        let form = sentence + [element(3, "button", "保存", depth: 1, web: true, y: 80), element(4, "staticText", "保存", depth: 2, web: true, y: 80)]
        XCTAssertEqual(chosen(FlowLocator(label: "保存"), form), 3)
        XCTAssertEqual(count(FlowLocator(label: "保存"), form), 1)
        XCTAssertEqual(chosen(FlowLocator(label: "保存"), sentence), 2, "ほかに無ければ部分を指せる")
        XCTAssertEqual(LocatorResolver.candidates(FlowLocator(label: "保存"), elements: form)?.map(\.ref), [3, 4])
        XCTAssertEqual(LocatorResolver.candidates(FlowLocator(label: "保存"), elements: form, includingSentenceParts: true)?.map(\.ref), [2, 3, 4], "在る・無いの判定は部分も見る")
        XCTAssertEqual(AmbiguousMatch.separateCount(FlowLocator(label: "保存"), acted: form[2], in: form), 1, "「複数に一致」と言わない")
        XCTAssertTrue(AmbiguousMatch.pressedIsFirstMatch(FlowLocator(label: "保存"), pressed: form[2], in: form))
        XCTAssertEqual(LocatorFingerprint(of: form[3]).resolve(in: form)?.ref, 4)

        // `||` の前の節が部分にしか当たらなければ、後ろの節の本物へ譲る。どの節にも無ければ部分
        let other = sentence + [element(3, "button", "登録", depth: 1, web: true, y: 80)]
        func tapped(_ page: [ElementInfo]) -> Int? {
            LocatorResolver.resolve(step: FlowStep(action: "tap", locator: FlowLocator(label: "保存"), fallbacks: [FlowLocator(label: "登録")]), in: snapshot(page))?.0.ref
        }
        XCTAssertEqual(tapped(other), 3)
        XCTAssertEqual(tapped(sentence), 2)
        // 番号の無い型だけの節には譲らない
        let weak = FlowStep(action: "tap", locator: FlowLocator(label: "保存"), fallbacks: [FlowLocator(type: "button")])
        XCTAssertEqual(LocatorResolver.resolve(step: weak, in: snapshot(other))?.0.ref, 2)
        // 番号付きなら書き手が相手を決めている
        let numbered = FlowStep(action: "tap", locator: FlowLocator(label: "保存"), fallbacks: [FlowLocator(type: "button", index: 0)])
        XCTAssertEqual(LocatorResolver.resolve(step: numbered, in: snapshot(other))?.0.ref, 3)
        XCTAssertEqual(LocatorResolver.matchFirst([FlowLocator(label: "保存"), FlowLocator(type: "button")], in: snapshot(other))?.ref, 2)
        XCTAssertEqual(LocatorResolver.unionCandidates([FlowLocator(label: "保存"), FlowLocator(label: "登録")], elements: other).map(\.ref), [3])

        // 同じ名前の欄を、文の中の太字がその名前だとして消さない
        let search = sentence + [element(3, "button", "保存", depth: 1, web: true, y: 80), element(4, "textField", "保存", depth: 1, web: true, y: 120)]
        XCTAssertEqual(count(FlowLocator(label: "保存"), search), 2)

        // 部分一致・型だけの指定は、これまでどおり文を指す
        let lines = [element(1, "staticText", "大人 1,000円 子供 500円", depth: 1, web: true, width: 300), part(2, "大人 1,000円"), part(3, "子供 500円", y: 20)]
        XCTAssertEqual(chosen(FlowLocator(label: "円", labelMatch: .contains), lines), 1)
        XCTAssertEqual(count(FlowLocator(label: "円", labelMatch: .contains), lines), 1)
        XCTAssertEqual(count(FlowLocator(type: "staticText"), lines), 1)
    }

    /// 相対セレクタは、セルの1行目でなくセルの文を指す
    func testRelativeSelectorsSkipMarkedParts() {
        var line = element(3, "staticText", "18:00 開始", depth: 2, web: true, x: 100, width: 60)
        line.sentencePart = true
        let row = [element(1, "staticText", "夕食", depth: 1, web: true, width: 80),
                   element(2, "staticText", "18:00 開始 お部屋にお持ちします", depth: 1, web: true, x: 100, width: 200), line,
                   element(4, "staticText", "4,400円", depth: 1, web: true, x: 320, width: 80)]
        func right(_ n: Int, _ filter: [FlowLocator]? = nil) -> Int? {
            LocatorResolver.resolveRelative(FlowRelativeStep(direction: .right, filter: filter, ordinal: n), from: row[0], pool: row, elements: row, screen: nil)?.element.ref
        }
        XCTAssertEqual([right(1), right(2)], [2, 4])
        XCTAssertEqual(right(1, [FlowLocator(label: "18:00 開始")]), 3, "文字で名指した部分は指せる")
        // 番号が尽きても部分で埋めない(型だけ・文字のどちらも)。型だけの指定は、その方向に部分しか無くても採らない
        func part(_ ref: Int, _ label: String, x: Double, width: Double = 60) -> ElementInfo {
            var e = element(ref, "staticText", label, depth: 2, web: true, x: x, width: width)
            e.sentencePart = true
            return e
        }
        let named = [row[0], element(2, "staticText", "18:00 開始", depth: 1, web: true, x: 100),
                     element(3, "staticText", "18:00 開始 広間", depth: 1, web: true, x: 220), part(4, "18:00 開始", x: 220),
                     element(5, "staticText", "18:00 開始 個室", depth: 1, web: true, x: 340), part(6, "18:00 開始", x: 340)]
        func from(_ page: [ElementInfo], _ n: Int, _ filter: [FlowLocator]?) -> Int? {
            LocatorResolver.resolveRelative(FlowRelativeStep(direction: .right, filter: filter, ordinal: n), from: page[0], pool: page, elements: page, screen: nil)?.element.ref
        }
        XCTAssertEqual(from(named, 1, [FlowLocator(label: "18:00 開始")]), 2)
        XCTAssertNil(from(named, 2, [FlowLocator(label: "18:00 開始")]))
        // 基準が文の1行目なら、隣は同じ文の次の行(包む文でも、次の文でもない)
        func rowPart(_ ref: Int, _ label: String, _ y: Double) -> ElementInfo {
            var e = element(ref, "staticText", label, depth: 2, web: true, y: y)
            e.sentencePart = true
            return e
        }
        let meals = [rowPart(2, "夕食", 0), element(1, "staticText", "夕食 4,400円", depth: 1, web: true, width: 300, height: 40), rowPart(3, "4,400円", 20),
                     element(4, "staticText", "朝食 2,200円", depth: 1, web: true, y: 60, width: 300, height: 40), rowPart(5, "朝食", 60), rowPart(6, "2,200円", 80)]
        let page = [meals[1], meals[0]] + meals[2...]
        for filter in [nil, [FlowLocator(label: "円", labelMatch: .contains)], [FlowLocator(label: "4,400円")]] as [[FlowLocator]?] {
            for elements in [Array(page), Array(page[..<3])] {
                let next = LocatorResolver.resolveRelative(FlowRelativeStep(direction: .below, filter: filter), from: elements[1], pool: elements, elements: elements, screen: nil)
                XCTAssertEqual(next?.element.ref, 3, "\(String(describing: filter)) \(elements.count)")
            }
        }
        // 行の中の小さい文字が基準なら、それを包む行も「隣」ではない
        var small = element(3, "staticText", "1,000円", depth: 3, web: true, x: 60, y: 6, width: 60, height: 12)
        small.sentencePart = true
        let fares = [element(1, "staticText", "大人 1,000円 子供 500円", depth: 1, web: true, width: 300, height: 40), rowPart(2, "大人 1,000円", 0), small, rowPart(4, "子供 500円", 20)]
        for direction in [FlowDirection.left, .above] {
            for filter in [FlowLocator(label: "大人", labelMatch: .startsWith), FlowLocator(label: "円", labelMatch: .contains)] {
                XCTAssertNil(LocatorResolver.resolveRelative(FlowRelativeStep(direction: direction, filter: [filter]), from: small, pool: fares, elements: fares, screen: nil), "\(direction)")
            }
        }
        // 範囲の指定が文そのものでも、次の行が隣
        var dinner = page[0]
        dinner.identifier = "dinner"
        let scoped = FlowLocator(label: "夕食", scope: [FlowLocator(id: "dinner")], relative: [FlowRelativeStep(direction: .below)])
        XCTAssertEqual(LocatorResolver.matchDetailed(scoped, elements: [dinner] + page[1...])?.0.ref, 3)
        // 囲みのある押せるカードの中が1つの文だけの形(カードが部分を直に持つ)。隣は同じカードの次の行で、次のカードではない
        func card(_ ref: Int, _ label: String, _ y: Double) -> ElementInfo {
            element(ref, "button", label, depth: 1, web: true, y: y, width: 300, height: 40)
        }
        let cards = [card(1, "夕食 4,400円", 0), rowPart(2, "夕食", 0), rowPart(3, "4,400円", 20),
                     card(4, "朝食 2,200円", 60), rowPart(5, "朝食", 60), rowPart(6, "2,200円", 80)]
        for filter in [nil, [FlowLocator(label: "円", labelMatch: .contains)], [FlowLocator(label: "4,400円")]] as [[FlowLocator]?] {
            let next = LocatorResolver.resolveRelative(FlowRelativeStep(direction: .below, filter: filter), from: cards[1], pool: cards, elements: cards, screen: nil)
            XCTAssertEqual(next?.element.ref, 3, "\(String(describing: filter))")
        }
        // 文が2つあるカードでは、別の文の行を隣の部分に数えない(文そのものが隣)
        func deep(_ ref: Int, _ label: String, _ y: Double) -> ElementInfo {
            var e = element(ref, "staticText", label, depth: 3, web: true, y: y)
            e.sentencePart = true
            return e
        }
        let pair = [element(1, "button", "夕食 4,400円 朝食 2,200円", depth: 1, web: true, width: 300, height: 100),
                    element(2, "staticText", "夕食 4,400円", depth: 2, web: true, width: 300, height: 40), deep(3, "夕食", 0), deep(4, "4,400円", 20),
                    element(5, "staticText", "朝食 2,200円", depth: 2, web: true, y: 60, width: 300, height: 40), deep(6, "朝食", 60), deep(7, "2,200円", 80)]
        XCTAssertEqual(LocatorResolver.resolveRelative(FlowRelativeStep(direction: .below, filter: [FlowLocator(type: "staticText")], ordinal: 2),
                                                       from: pair[2], pool: pair, elements: pair, screen: nil)?.element.ref, 5)
        // 押せる箱(button)の中の部分だけが右に在る
        let box = [element(2, "button", "18:00 開始 予約", depth: 1, web: true, x: 100, width: 200), part(3, "18:00 開始", x: 100)]
        XCTAssertNil(from([row[0]] + box, 1, [FlowLocator(type: "staticText")]))
        XCTAssertNil(from([element(1, "image", "地図", depth: 1, web: true, width: 80)] + box, 1, [FlowLocator(type: "staticText")]))
        XCTAssertEqual(from([row[0]] + box, 1, [FlowLocator(label: "18:00 開始")]), 3)
        // 基準の文そのものの太字は「隣」ではない
        let price = [element(1, "staticText", "大人 1,000円", depth: 1, web: true, width: 300), part(2, "1,000円", x: 200)]
        for filter in [FlowLocator(label: "円", labelMatch: .contains), FlowLocator(label: "1,000円")] { XCTAssertNil(from(price, 1, [filter])) }
        // 同じ文字の本物が離れた行に在っても、隣の部分を「無い」と読まない
        let table = row + [element(5, "staticText", "朝の体操", depth: 1, web: true, y: 60, width: 80),
                           element(6, "staticText", "18:00 開始", depth: 1, web: true, x: 100, y: 60)]
        let cell = FlowLocator(label: "夕食", relative: [FlowRelativeStep(direction: .right, filter: [FlowLocator(label: "18:00 開始")])])
        XCTAssertEqual(LocatorResolver.matchDetailed(cell, elements: table)?.0.ref, 3)
        XCTAssertEqual(LocatorResolver.resolvedCandidates(cell, elements: table)?.count, 1)
        // 別の節(入れ子の相対)が離れた行の本物を返しても、隣の部分は残る
        let nested = FlowLocator(label: "朝の体操", relative: [FlowRelativeStep(direction: .right)])
        XCTAssertEqual(from(table, 1, [FlowLocator(label: "18:00 開始"), nested]), 3)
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
        XCTAssertEqual(LocatorResolver.directionalCandidates(all, anchor: label, direction: .below, inWebPage: label.web == true).map(\.ref), [2])
        XCTAssertEqual(LocatorResolver.directionalCandidates(all, anchor: label, direction: .above, inWebPage: label.web == true).map(\.ref), [4])
    }

    /// 横も同じ: 低い見出しの右の背の高い欄は「右」。離れた列(基準の高さに掛からない)は入らない
    func testATallAreaBesideAShortLabelIsRight() {
        let label = element(1, "staticText", "要望", depth: 1, x: 16, y: 100, width: 40)
        let area = element(2, "textView", nil, depth: 1, x: 80, y: 95, width: 200, height: 120)
        let lower = element(3, "textView", nil, depth: 1, x: 80, y: 115, width: 200, height: 120)
        XCTAssertEqual(LocatorResolver.directionalCandidates([label, area, lower], anchor: label, direction: .right, inWebPage: label.web == true).map(\.ref), [2])
        let leftArea = element(4, "textView", nil, depth: 1, x: 100, y: 95, width: 200, height: 120)
        let rightLabel = element(5, "staticText", "要望", depth: 1, x: 320, y: 100, width: 40)
        XCTAssertEqual(LocatorResolver.directionalCandidates([leftArea], anchor: rightLabel, direction: .left, inWebPage: rightLabel.web == true).map(\.ref), [4])
    }

    /// Web のカードの名前の上のボタンは、カード自身ではなくカードの中のボタン。中に無ければカード。
    /// アプリは近い順のまま(行の中の住所から行を指す `住所:above.clickable` の指す先を変えない)
    func testAPartInsideTheCardComesBeforeTheCardAroundTheAnchor() {
        func picked(web: Bool, _ keep: Set<Int>) -> [Int] {
            let card = element(1, "button", "花霞の離れ", depth: 1, web: web, x: 0, y: 100, width: 300, height: 300)
            let heart = element(2, "button", nil, depth: 2, web: web, x: 120, y: 110, width: 44, height: 44)
            let name = element(3, "staticText", "花霞の離れ", depth: 2, web: web, x: 100, y: 330, width: 100)
            return LocatorResolver.directionalCandidates([card, heart].filter { keep.contains($0.ref) }, anchor: name, direction: .above, inWebPage: name.web == true).map(\.ref)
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
            return LocatorResolver.directionalCandidates([wide, narrow], anchor: label, direction: .below, inWebPage: label.web == true).map(\.ref)
        }
        XCTAssertEqual(below(web: false), [3, 2])
        XCTAssertEqual(below(web: true), [2, 3])
    }

    /// XCUITest の木の Web の部品には `web` の印が付かない。WebView の中に居ることで Web の並びにする
    /// (E2EZ の xcuitest: `招待コード:belowInput` が、真下の広い欄を飛ばして3つ下の1文字の欄へ打った)
    func testAFieldInsideAWebViewWithoutTheWebMarkIsPickedByDistance() {
        func picked(_ container: String) -> Int? {
            let page = [element(1, container, nil, depth: 1, y: 100, width: 402),
                        element(2, "staticText", "招待コード", depth: 2, x: 32, y: 493, width: 70),
                        element(3, "textField", "招待コード", depth: 2, x: 32, y: 518, width: 338, height: 47),
                        element(4, "textField", "受付番号", depth: 2, x: 32, y: 780, width: 52, height: 53)]
            return match("招待コード:belowInput", page)
        }
        XCTAssertEqual(picked("webView"), 3)
        XCTAssertEqual(picked("scrollView"), 4, "アプリの並びは変えない")
    }

    /// Web の中かは、スコープや scrollFrame で絞る前の木で見る(絞った一覧には WebView 自身が居ない)
    func testNarrowingToAScopeKeepsTheWebRules() {
        let outside = element(9, "staticText", "招待コード", depth: 1, x: 32, y: 40, width: 70)
        let page = [outside,
                    element(1, "webView", nil, depth: 1, y: 100, width: 402, height: 700),
                    element(2, "other", nil, depth: 2, identifier: "form", y: 140, width: 402, height: 600),
                    element(3, "staticText", "招待コード", depth: 3, x: 32, y: 193, width: 70),
                    element(4, "other", nil, depth: 3, x: 32, y: 218, width: 338, height: 47),
                    element(5, "textField", "広い欄", depth: 4, x: 32, y: 218, width: 338, height: 47),
                    element(6, "other", nil, depth: 3, x: 32, y: 480, width: 52, height: 53),
                    element(7, "textField", "狭い欄", depth: 4, x: 32, y: 480, width: 52, height: 53)]
        XCTAssertEqual(match("#form >> 招待コード:belowInput", page), 5)
        XCTAssertEqual(match("#form >> 招待コード:below(.other) >> .input", page), 5, "2段目のスコープ")
        func insideFrame(_ selector: String, _ page: [ElementInfo]) -> Int? {
            var step = FlowStep(action: "assert", assert: "exists", locator: FTSelector.parse(selector).primary)
            step.scrollFrame = FTSelector.parse(".webView").primary
            return ScrollFrameResolution.matchInsideScrollFrame(step, matched: outside, in: snapshot(page))?.match?.0.ref
        }
        XCTAssertEqual(insideFrame("招待コード:belowInput", page), 5, "scrollFrame の中")
        XCTAssertEqual(insideFrame("招待コード:below(.other) >> .input", page), 5, "scrollFrame の中のスコープ")
        let memo = [outside, element(1, "webView", nil, depth: 1, y: 100, width: 402, height: 700),
                    element(2, "textView", "要望", depth: 2, x: 32, y: 172, width: 338, height: 105)]
        XCTAssertEqual(insideFrame(".input", memo), 2, "型だけの指定")
    }

    /// WebView の中の複数行の欄は、`web` の印が無くても `.input`(E2EZ の xcuitest: `要望:belowInput` がカード番号の欄を選んだ)。
    /// ネイティブの `textView` は読むだけの文字のことがあるので入れない
    func testAMultilineFieldInsideAWebViewWithoutTheWebMarkIsAnInput() {
        func picked(_ container: String, _ selector: String) -> Int? {
            let page = [element(1, container, nil, depth: 1, y: 100, width: 402),
                        element(2, "other", nil, depth: 2, identifier: "form", y: 140, width: 402),
                        element(3, "staticText", "要望", depth: 3, x: 32, y: 149, width: 28),
                        element(4, "textView", "要望", depth: 3, x: 32, y: 172, width: 338, height: 105),
                        element(5, "textField", "カード番号", depth: 3, x: 33, y: 761, width: 303, height: 44)]
            return match(selector, page)
        }
        XCTAssertEqual(picked("webView", "要望:belowInput"), 4)
        XCTAssertEqual(picked("webView", "#form >> 要望:belowInput"), 4)
        XCTAssertEqual(picked("webView", "#form >> 要望:below(要望:belowInput)"), 4, "入れ子の相対指定")
        XCTAssertNil(picked("webView", "#form >> 要望&&!.staticText&&!.input"), "否定の型")
        XCTAssertEqual(picked("scrollView", "要望:belowInput"), 5)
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
