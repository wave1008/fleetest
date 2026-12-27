// 画面に見えている1つを1つと数える(LocatorResolver.visibleUnits)・文の中の部品を選ぶ・上下左右の帯。

import XCTest
@testable import FTCore

final class VisibleUnitTests: XCTestCase {

    private func element(_ ref: Int, _ type: String, _ label: String?, depth: Int, web: Bool? = nil,
                         x: Double = 0, y: Double = 0, width: Double = 100, height: Double = 20) -> ElementInfo {
        ElementInfo(ref: ref, type: type, identifier: nil, label: label, value: nil, placeholder: nil, enabled: true,
                    frame: FTRect(x: x, y: y, width: width, height: height), depth: depth, web: web)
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
}
