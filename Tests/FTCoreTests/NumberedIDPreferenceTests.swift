// 番号入りの id(DR-271)は画面の文字を先に勧める。破ると: `#product_card_fashion_5` のようなデータで変わる番号の id が
// 下書き・推奨の先頭に出続ける / 文字の無い要素から id が消える / 自己修復の書き戻しが別の要素を指す
import XCTest
@testable import FTCore

final class NumberedIDPreferenceTests: XCTestCase {
    private func el(_ ref: Int, _ type: String, id: String? = nil, label: String? = nil,
                    _ f: FTRect, depth: Int) -> ElementInfo {
        ElementInfo(ref: ref, type: type, identifier: id, label: label, value: nil, placeholder: nil,
                    enabled: true, frame: f, depth: depth)
    }

    private func snap(_ elements: [ElementInfo]) -> SnapshotResponse {
        SnapshotResponse(sessionBundleID: "com.example.app", screen: FTRect(x: 0, y: 0, width: 400, height: 800),
                         elements: elements, truncatedCount: 0)
    }

    private func fixture(_ name: String) throws -> SnapshotResponse {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Fixtures/RealAppSnapshots/\(name).json")
        return try JSONDecoder().decode(SnapshotResponse.self, from: Data(contentsOf: url))
    }

    func testLooksNumberedTable() {
        for id in ["product_card_fashion_5", "row_25", "slot_07", "item-3", "7", "3_cell", "cell.12.title"] {
            XCTAssertTrue(SelectorNaming.looksNumbered(id), id)
        }
        for id in ["btn_2fa", "h1title", "nav_scroll", "v2", "login_btn", "a1_b2", ""] {
            XCTAssertFalse(SelectorNaming.looksNumbered(id), id)
        }
    }

    func testNumberedIDWithUniqueLabelPrefersTheLabel() {
        let s = snap([el(1, "button", id: "row_25", label: "購入する", FTRect(x: 0, y: 0, width: 100, height: 40), depth: 1)])
        let graded = SelectorNaming(s).graded(for: s.elements[0], in: s)
        XCTAssertEqual(graded?.selector, "購入する")
        XCTAssertEqual(graded?.durability, .stable)
    }

    func testNumberedIDWithoutUsableLabelKeepsTheID() {
        let s = snap([el(1, "button", id: "row_25", label: nil, FTRect(x: 0, y: 0, width: 100, height: 40), depth: 1)])
        XCTAssertEqual(SelectorNaming(s).graded(for: s.elements[0], in: s)?.selector, "#row_25")
        XCTAssertNil(SelectorNaming(s).innerTextAlternative(for: s.elements[0], in: s))
    }

    func testNonNumberedIDStaysFirst() {
        let s = snap([el(1, "button", id: "buy_btn", label: "購入する", FTRect(x: 0, y: 0, width: 100, height: 40), depth: 1)])
        XCTAssertEqual(SelectorNaming(s).graded(for: s.elements[0], in: s)?.selector, "#buy_btn")
    }

    func testRealCardUsesTheTextInsideForTapButHealWriteBackKeepsTheID() throws {
        let s = try fixture("sutec-home")
        let card = try XCTUnwrap(s.elements.first { $0.identifier == "product_card_electronics_3" })
        let naming = SelectorNaming(s)
        XCTAssertEqual(naming.innerTextAlternative(for: card, in: s), "メカニカルキーボード 日本語配列")
        XCTAssertEqual(naming.gradedPreferringInnerText(for: card, in: s)?.selector, "メカニカルキーボード 日本語配列")
        // 自己修復の書き戻し(graded)は同じ要素を指す形のまま
        XCTAssertEqual(naming.graded(for: card, in: s)?.selector, "#product_card_electronics_3")
    }

    func testInnerTextIsNilForTextItselfAndAbsentInsideLeaves() throws {
        let s = try fixture("sutec-home")
        let text = try XCTUnwrap(s.elements.first { $0.type == "staticText" && $0.label == "セール" })
        XCTAssertNil(SelectorNaming(s).innerTextAlternative(for: text, in: s))
        let wish = try XCTUnwrap(s.elements.first { $0.identifier == "btn_wishlist_electronics_3" })
        // 中に文字が無い要素は graded のまま
        XCTAssertNil(SelectorNaming(s).innerTextAlternative(for: wish, in: s))
        XCTAssertEqual(SelectorNaming(s).gradedPreferringInnerText(for: wish, in: s)?.selector,
                       SelectorNaming(s).graded(for: wish, in: s)?.selector)
    }

    func testInnerTextPicksTheLongestUniqueLabelAndSkipsDuplicatesAndOutsiders() {
        let card = el(1, "button", id: "card_9", label: String(repeating: "あ", count: 60),
                      FTRect(x: 0, y: 0, width: 200, height: 200), depth: 1)
        let s = snap([card,
                      el(2, "staticText", label: "短い", FTRect(x: 0, y: 0, width: 50, height: 20), depth: 2),
                      el(3, "staticText", label: "いちばん長い題名", FTRect(x: 0, y: 30, width: 150, height: 20), depth: 2),
                      el(4, "staticText", label: "重複する文字列です長い長い", FTRect(x: 0, y: 60, width: 150, height: 20), depth: 2),
                      el(5, "staticText", label: "重複する文字列です長い長い", FTRect(x: 0, y: 90, width: 150, height: 20), depth: 2),
                      el(6, "staticText", label: "枠の外の長い長い長い長い長い文字", FTRect(x: 0, y: 500, width: 150, height: 20), depth: 2)])
        XCTAssertEqual(SelectorNaming(s).innerTextAlternative(for: card, in: s), "いちばん長い題名")
    }

    /// 数字を含む文字(価格・件数)は、短くても数字の無い文字の後ろ。破ると商品名の短いカードで `tap("¥12,500")` を勧める
    func testInnerTextPrefersTextWithoutDigits() {
        let card = el(1, "button", id: "card_9", label: nil, FTRect(x: 0, y: 0, width: 200, height: 200), depth: 1)
        let s = snap([card,
                      el(2, "staticText", label: "Tシャツ", FTRect(x: 0, y: 0, width: 50, height: 20), depth: 2),
                      el(3, "staticText", label: "¥12,500 (税込)", FTRect(x: 0, y: 30, width: 150, height: 20), depth: 2)])
        XCTAssertEqual(SelectorNaming(s).innerTextAlternative(for: card, in: s), "Tシャツ")
        // 漢数字は数字に数えない(「万年筆」は短い「ペン」より長い文字として先に来る)
        let kanji = snap([card,
                          el(2, "staticText", label: "ペン", FTRect(x: 0, y: 0, width: 50, height: 20), depth: 2),
                          el(3, "staticText", label: "万年筆セット", FTRect(x: 0, y: 30, width: 150, height: 20), depth: 2)])
        XCTAssertEqual(SelectorNaming(kanji).innerTextAlternative(for: card, in: kanji), "万年筆セット")
        // 数字の無い文字が無ければ数字入りでも使う
        let onlyPrice = snap([card, el(3, "staticText", label: "¥12,500", FTRect(x: 0, y: 30, width: 150, height: 20), depth: 2)])
        XCTAssertEqual(SelectorNaming(onlyPrice).innerTextAlternative(for: card, in: onlyPrice), "¥12,500")
    }

    /// 中の別の押せる要素(ボタン)の文字と、入力欄の文字は使わない(指すとカードではなくその部品を押す)
    func testInnerTextSkipsTextInsideNestedOperablesAndInputs() {
        let card = el(1, "cell", id: "row_3", label: nil, FTRect(x: 0, y: 0, width: 300, height: 200), depth: 1)
        let s = snap([card,
                      el(2, "button", label: nil, FTRect(x: 200, y: 0, width: 100, height: 40), depth: 2),
                      el(3, "staticText", label: "カートに入れて購入する", FTRect(x: 200, y: 0, width: 100, height: 40), depth: 3),
                      el(4, "textField", label: "数量を入力してください", FTRect(x: 0, y: 100, width: 150, height: 40), depth: 2),
                      el(5, "staticText", label: "腕時計", FTRect(x: 0, y: 0, width: 100, height: 20), depth: 2)])
        XCTAssertEqual(SelectorNaming(s).innerTextAlternative(for: card, in: s), "腕時計")
    }

    /// 索引形(`#list >> .cell[n]`)でしか書けない行も、押す手は中の一意な文字で書く(DR-271)。
    /// 自己修復の書き戻し(graded)は索引形のまま
    func testIndexedRowIsWrittenWithTheTextInside() {
        var elements = [el(1, "other", id: "list", FTRect(x: 0, y: 0, width: 400, height: 300), depth: 1)]
        for (i, name) in ["りんご", "みかん", "ぶどう"].enumerated() {
            let y = Double(i) * 100
            elements.append(el(2 + i * 2, "cell", FTRect(x: 0, y: y, width: 400, height: 100), depth: 2))
            elements.append(el(3 + i * 2, "staticText", label: name, FTRect(x: 10, y: y + 10, width: 100, height: 20), depth: 3))
        }
        let s = snap(elements)
        let row = s.elements[3]
        let naming = SelectorNaming(s)
        let graded = naming.graded(for: row, in: s)
        XCTAssertEqual(graded?.durability, .indexed, "前提: この行は索引形でしか書けない \(String(describing: graded))")
        XCTAssertEqual(naming.gradedPreferringInnerText(for: row, in: s)?.selector, "みかん")
        XCTAssertEqual(naming.gradedPreferringInnerText(for: row, in: s)?.durability, .stable)
    }
}
