// 入力欄のプレースホルダーの文字をラベルとして書いて外れたときの案内(DR-378)。
// 代わりにその欄を押すことはしない(値の入った欄のプレースホルダーは画面に出ていない = 遅れて出る同名のボタンの代わりに欄を押す)

import XCTest
@testable import FTCore

final class PlaceholderHintTests: XCTestCase {
    private func element(_ ref: Int, type: String = "textField", id: String? = nil, label: String? = nil,
                         value: String? = nil, placeholder: String? = nil) -> ElementInfo {
        ElementInfo(ref: ref, type: type, identifier: id, label: label, value: value, placeholder: placeholder, enabled: true,
                    frame: FTRect(x: 0, y: Double(ref) * 40, width: 200, height: 30), depth: 1)
    }

    private func hint(_ selector: String, _ elements: [ElementInfo]) -> String? {
        LocatorResolver.placeholderHint(for: FTSelector.parse(selector).primary, in: elements)
    }

    /// 値が入った欄: 画面に出ていないことと、値の有無によらず当たる書き方を言う
    func testNamesTheFieldThatHoldsAValue() throws {
        let field = element(1, id: "query", value: "東京駅", placeholder: "出発地を選択")
        let text = try XCTUnwrap(hint("出発地を選択", [field]))
        XCTAssertTrue(text.contains("\"placeholder=出発地を選択\""), text)
        XCTAssertTrue(text.contains("holds a value now"), text)
        let written = FTSelector.parse("placeholder=出発地を選択").primary
        XCTAssertNotNil(LocatorResolver.candidates(written, elements: [field])?.first)
    }

    /// 空の欄(Android はラベルが無い)でも言う。値の話はしない。部分一致の形は保つ
    func testEmptyFieldAndPartialMatch() throws {
        let field = element(1, placeholder: "出発地を選択")
        XCTAssertFalse(try XCTUnwrap(hint("出発地を選択", [field])).contains("holds a value"))
        XCTAssertTrue(try XCTUnwrap(hint("*出発地*", [field])).contains("\"placeholder=*出発地*\"")
                      || hint("*出発地*", [field])!.contains("placeholderContains=出発地"))
    }

    /// 言わない形: ラベルで当たる・プレースホルダーも違う・2つの欄に当たる・id の指定・型が違う
    func testSilentWhenItWouldNotHelp() {
        let field = element(1, value: "東京駅", placeholder: "検索")
        XCTAssertNil(hint("検索", [field, element(2, type: "button", label: "検索")]))
        XCTAssertNil(hint("別", [field]))
        XCTAssertNil(hint("検索", [field, element(2, placeholder: "検索")]))
        XCTAssertNil(hint("#検索", [field]))
        XCTAssertNil(hint(".button&&検索", [field]))
    }

    /// **ラベルの指定はプレースホルダーに当てない**(案内だけ)。失敗文の候補に載る
    func testTheLabelStillDoesNotResolveAndTheFailureTextCarriesTheHint() {
        let elements = [element(1, value: "東京駅", placeholder: "検索")]
        XCTAssertEqual(LocatorResolver.candidates(FTSelector.parse("検索").primary, elements: elements)?.count, 0)
        let tree = SnapshotResponse(sessionBundleID: nil, screen: FTRect(x: 0, y: 0, width: 200, height: 600),
                                    elements: elements, truncatedCount: 0)
        let step = FlowStep(action: "tap", locator: FTSelector.parse("検索").primary)
        XCTAssertTrue(LocatorResolver.candidateHint(for: step, in: tree)?.contains("placeholder=検索") == true)
    }

    /// 失敗文の候補は `||` の代替の側のプレースホルダーも案内する
    func testFailureHintLooksAtAlternativesToo() throws {
        let parsed = FTSelector.parse("許可しない||*出発地を選択*")
        var step = FlowStep(action: "tap", locator: parsed.primary)
        step.fallbacks = parsed.fallbacks
        let tree = SnapshotResponse(sessionBundleID: "a", screen: FTRect(x: 0, y: 0, width: 390, height: 844),
                                    elements: [element(1, placeholder: "出発地を選択")], truncatedCount: 0)
        let text = try XCTUnwrap(LocatorResolver.candidateHint(for: step, in: tree))
        XCTAssertTrue(text.contains("placeholder"), text)
    }
}
