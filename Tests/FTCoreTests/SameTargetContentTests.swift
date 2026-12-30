// 行が全部同じ id の一覧(入れ子の無い木)と、名前に残り時間が入る要素の引き直しの固定。
// 見分けられないときは引かない(隣の行を押すより、押さずに失敗する方が安全)
import XCTest
@testable import FTCore

final class SameTargetContentTests: XCTestCase {

    private let screen = FTRect(x: 0, y: 0, width: 1000, height: 2000)

    private func element(_ ref: Int, _ type: String, id: String? = nil, _ label: String?, y: Double, depth: Int = 1) -> ElementInfo {
        ElementInfo(ref: ref, type: type, identifier: id, label: label, value: nil, placeholder: nil,
                    enabled: true, frame: FTRect(x: 0, y: y, width: 1000, height: 100), depth: depth)
    }

    private func list(_ names: [String], top: Double = 0, type: String = "clickable") -> [ElementInfo] {
        [element(1, "collectionView", id: "list", nil, y: 0, depth: 0)]
            + names.enumerated().map { element($0.offset + 2, type, id: "text1", $0.element, y: top + Double($0.offset) * 100) }
    }

    private func resolve(_ locator: FlowLocator?, _ original: ElementInfo, _ before: [ElementInfo], _ after: [ElementInfo],
                         strictForAssert: Bool = false) -> ElementInfo? {
        SameTargetResolution.resolve(step: FlowStep(action: "tap", locator: locator), original: original, originalElements: before,
                                     in: SnapshotResponse(sessionBundleID: nil, screen: screen, elements: after, truncatedCount: 0),
                                     strictForAssert: strictForAssert)?.0
    }

    // MARK: 行が全部同じ id

    func testGoneRowIsNotReplacedByTheNeighbourThatClosedUp() {
        let before = list(["東京", "大阪", "名古屋", "福岡"])
        XCTAssertNil(resolve(FlowLocator(label: "名古屋"), before[3], before, list(["東京", "大阪", "福岡"])))
        XCTAssertNil(resolve(FlowLocator(id: "text1", index: 2), before[3], before, list(["東京", "大阪", "福岡"])))
        XCTAssertNil(resolve(FlowLocator(label: "名古屋"), before[3], before, list(["福岡"])), "残りが1行でも隣の行")
    }

    func testMovedRowIsFoundByItsTextNotByItsPosition() {
        let before = list(["東京", "大阪", "名古屋"])
        XCTAssertEqual(resolve(FlowLocator(id: "text1", index: 1), before[2], before, list(["札幌", "東京", "大阪", "名古屋"]))?.label, "大阪")
    }

    /// 仲間が動いていない一覧で、決めた行の文字だけがその場で変わった
    func testRowRelabeledInPlaceIsKeptOnlyWhileTheListStays() {
        let before = list(["東京", "数量 1", "名古屋"])
        let ordinal = FlowLocator(id: "text1", index: 1)
        XCTAssertEqual(resolve(ordinal, before[2], before, list(["東京", "数量 2", "名古屋"]))?.label, "数量 2")
        // 1行ぶん動いて初めて見る行が同じ場所に来た
        XCTAssertNil(resolve(ordinal, before[2], before, list(["札幌", "仙台", "東京"])))
    }

    func testRowsWithTheSameTextKeepTheNearestOne() {
        let before = list(["削除", "削除", "削除"])
        XCTAssertEqual(resolve(FlowLocator(id: "text1", index: 1), before[2], before, list(["削除", "削除"], top: 20))?.ref, 3)
    }

    func testSingleElementWithAnIdMayChangeItsLabelAndMove() {
        let before = list(["再送 (29秒)"])
        XCTAssertEqual(resolve(FlowLocator(id: "text1"), before[1], before, list(["再送 (28秒)"], top: 200))?.ref, 2)
    }

    func testTextInputsAreNotToldApartByTheirContent() {
        let before = list(["", "a"], type: "textField")
        XCTAssertEqual(resolve(FlowLocator(id: "text1", index: 1), before[2], before, list(["", "ab"], top: 20, type: "textField"))?.ref, 3)
    }

    /// ラベルの無い行は中の文字で見分ける。状態の文字だけが同じ隣の行は別の行・子が木から落ちた行は同じ行
    func testRowsWithoutALabelAreToldApartByTheirChildren() {
        func rows(_ rows: [[String]]) -> [ElementInfo] {
            var out: [ElementInfo] = [], ref = 1
            for (i, texts) in rows.enumerated() {
                out.append(element(ref, "cell", id: "row", nil, y: Double(i) * 100)); ref += 1
                for text in texts { out.append(element(ref, "staticText", text, y: Double(i) * 100, depth: 2)); ref += 1 }
            }
            return out
        }
        let locator = FlowLocator(id: "row", index: 1)
        let before = rows([["東京", "完了"], ["名古屋", "配送中"]])
        XCTAssertNil(resolve(locator, before[3], before, rows([["東京", "完了"], ["福岡", "配送中"], ["福岡", "配送中"]]).map {
            var e = $0; e.frame.y += 30; return e
        }))
        XCTAssertEqual(resolve(locator, before[3], before, rows([["札幌", "完了"], ["東京", "完了"], ["名古屋"]]))?.ref, 7)
    }

    // MARK: 行の一部の文字だけが変わる

    /// 行(ref は 1 から、1行 = cell + 文字の数)。`merged` は子の文字を1つのラベルにまとめた行
    private func rows(_ rows: [[String]], top: Double = 0, merged: String? = nil) -> [ElementInfo] {
        var out: [ElementInfo] = []
        for (i, texts) in rows.enumerated() {
            let y = top + Double(i) * 100
            out.append(element(out.count + 1, "cell", id: "row", merged.map { texts.joined(separator: $0) }, y: y))
            if merged == nil { for text in texts { out.append(element(out.count + 1, "staticText", text, y: y, depth: 2)) } }
        }
        return out
    }

    /// 2行目(名古屋)を決めた後、一覧が 30 動いた木で引いた行の先頭の文字
    private func second(_ before: [[String]], _ after: [[String]], merged: String? = nil) -> String? {
        let old = rows(before, merged: merged), new = rows(after, top: 30, merged: merged)
        let cells = old.filter { $0.type == "cell" }
        guard let found = resolve(FlowLocator(id: "row", index: 1), cells[1], old, new) else { return nil }
        return found.label ?? LocatorResolver.descendants(of: found, in: new).compactMap(\.label).joined(separator: "/")
    }

    func testMovedRowWhoseTimeChangedIsTheSameRow() {
        let before = [["東京", "3秒前"], ["名古屋", "5秒前"], ["福岡", "9秒前"]]
        XCTAssertEqual(second(before, [["札幌", "1秒前"], ["東京", "4秒前"], ["名古屋", "6秒前"], ["福岡", "10秒前"]]), "名古屋/6秒前")
        // 変わったのがその行だけ(未読の数)
        XCTAssertEqual(second([["東京", "未読 1"], ["名古屋", "未読 3"]], [["札幌", "未読 9"], ["東京", "未読 1"], ["名古屋", "未読 4"]]),
                       "名古屋/未読 4")
        // 隣の行の新しい時刻が、決めた行の元の時刻と同じになった
        XCTAssertEqual(second(before, [["東京", "5秒前"], ["名古屋", "7秒前"], ["福岡", "11秒前"]]), "名古屋/7秒前")
    }

    func testMovedRowWhoseTimeComesFirstIsToldByWhatStaysInTheOtherRows() {
        let before = [["3秒前", "東京"], ["5秒前", "名古屋"], ["9秒前", "福岡"]]
        XCTAssertEqual(second(before, [["4秒前", "東京"], ["6秒前", "名古屋"], ["10秒前", "福岡"]]), "6秒前/名古屋")
        XCTAssertNil(second(before, [["4秒前", "東京"], ["5秒前", "仙台"], ["10秒前", "福岡"]]))
    }

    func testRowWithAnotherTitleIsNotTheSameRow() {
        let before = [["東京", "3秒前"], ["名古屋", "5秒前"], ["福岡", "9秒前"]]
        XCTAssertNil(second(before, [["東京", "4秒前"], ["仙台", "6秒前"], ["福岡", "10秒前"]]), "題ごと替わった")
        XCTAssertNil(second(before, [["東京", "4秒前"], ["福岡", "5秒前"]]), "時刻だけ同じ隣の行")
        XCTAssertNil(second(before, [["東京", "3秒前"], ["仙台", "5秒前"], ["福岡", "9秒前"]]), "時刻だけ同じ初めて見る行")
        XCTAssertNil(second(before, [["名古屋", "6秒前"], ["名古屋", "8秒前"], ["福岡", "10秒前"]]), "同じ題が2行")
    }

    func testMergedLabelsAreComparedPartByPart() {
        let before = [["東京", "3秒前"], ["名古屋", "5秒前"], ["福岡", "9秒前"]]
        let moved = [["札幌", "1秒前"], ["東京", "4秒前"], ["名古屋", "6秒前"]]
        XCTAssertEqual(second(before, moved, merged: "\n"), "名古屋\n6秒前")
        XCTAssertEqual(second(before, moved, merged: ", "), "名古屋, 6秒前")
        XCTAssertNil(second(before, [["東京", "4秒前"], ["福岡", "5秒前"]], merged: ", "))
    }

    /// 文字が残り時間だけの行は、一覧が動いていなければ場所で同じ行。動けば言えない
    func testRowsWithOnlyACountdownAreToldByPlaceOnlyWhileNothingMoved() {
        let before = list(["残り 30秒", "残り 20秒", "残り 10秒"])
        let ordinal = FlowLocator(id: "text1", index: 1)
        XCTAssertEqual(resolve(ordinal, before[2], before, list(["残り 29秒", "残り 19秒", "残り 9秒"]))?.label, "残り 19秒")
        XCTAssertNil(resolve(ordinal, before[2], before, list(["残り 29秒", "残り 19秒", "残り 9秒"], top: 40)))
        var shifted = list(["残り 29秒", "残り 19秒", "残り 9秒"])
        shifted[3].frame = FTRect(x: 0, y: 240, width: 1000, height: 100)
        XCTAssertNil(resolve(ordinal, before[2], before, shifted), "指した場所に行が居ても、ほかの行が動いていれば決めない")
    }

    // MARK: 名前が変わる要素

    private func resend(_ label: String, ref: Int = 1, y: Double = 1500, type: String = "button") -> ElementInfo {
        element(ref, type, label, y: y)
    }

    /// 文字が1つの塊の行: 一覧が動いても、書いたラベルが前後とも1行だけに決まればその行。序数・2行に当たる条件では決めない
    func testARowNamedByTheSelectorIsKeptWhenItsOnlyTextChanged() {
        let before = list(["佐藤 3分前", "山田 5秒前", "鈴木 9分前"])
        let after = list(["佐藤 3分前", "山田 6秒前", "鈴木 9分前"], top: 150)
        XCTAssertEqual(resolve(FlowLocator(id: "text1", label: "山田", labelMatch: .startsWith), before[2], before, after)?.ref, 3)
        XCTAssertNil(resolve(FlowLocator(id: "text1", index: 1), before[2], before, after))
        XCTAssertNil(resolve(FlowLocator(id: "text1", label: "山田", labelMatch: .startsWith), before[2], before,
                             list(["山田 1秒前", "山田 6秒前", "鈴木 9分前"], top: 150)))
    }

    func testCountdownButtonIsTheSameElementInPlace() {
        let prefix = FlowLocator(label: "再送", labelMatch: .startsWith)
        let before = [resend("再送 (29秒)")]
        XCTAssertEqual(resolve(prefix, before[0], before, [resend("再送 (28秒)")])?.label, "再送 (28秒)")
        XCTAssertNil(resolve(prefix, before[0], before, [resend("再送 (28秒)", y: 1700)]), "動いた")
        XCTAssertNil(resolve(prefix, before[0], before, [resend("再送 (28秒)", type: "staticText")]), "型が違う")
        XCTAssertNil(resolve(prefix, before[0], before, [resend("再送 (28秒)"), resend("再送 (9秒)", ref: 2, y: 100)]), "一致が2つ")
        XCTAssertNil(resolve(prefix, before[0], before, [resend("再送 (28秒)")], strictForAssert: true), "検証は緩めない")
        let two = [resend("再送 (29秒)"), resend("再送 (9秒)", ref: 2, y: 100)]
        XCTAssertNil(resolve(prefix, two[0], two, [resend("再送 (28秒)")]), "元の一致が2つ")
    }

    /// 書いたラベルの条件が無い・序数つきのセレクタは、同じ場所に入れ替わった別のボタンと見分けられない
    func testReplacedButtonIsNotTheSameElement() {
        let before = [resend("続ける")]
        XCTAssertNil(resolve(FlowLocator(type: "button"), before[0], before, [resend("削除")]))
        let counted = [resend("再送 (29秒)")]
        XCTAssertNil(resolve(FlowLocator(label: "再送", labelMatch: .startsWith, index: 0), counted[0], counted, [resend("再送 (28秒)")]))
    }
}
