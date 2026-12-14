import XCTest
@testable import FTCore

/// 素のラベルが2つ以上に一致したときの注記と、掴めなかった select の判定
final class AmbiguousMatchTests: XCTestCase {
    private func el(_ ref: Int, _ type: String, y: Double) -> ElementInfo {
        ElementInfo(ref: ref, type: type, identifier: nil, label: "共通ラベル", value: nil, placeholder: nil, enabled: true,
                    frame: FTRect(x: 0, y: y, width: 100, height: 40), depth: 1)
    }

    func testNoteSaysCountAndThePressedType() {
        let note = AmbiguousMatch.shownNote(count: 2, pressed: el(1, "button", y: 0), replaced: false)
        XCTAssertTrue(note.contains("matched 2 separate elements") && note.contains("a button"), note)
        XCTAssertFalse(note.contains("not pressable"), "押せる型には言わない: \(note)")
    }

    /// Android の clickable 申告つきの staticText(Compose の押せるカード)は押せる。iOS は clickable を送らない(nil)ので型で決める
    func testClickableStaticTextIsPressable() {
        var card = el(1, "staticText", y: 0)
        card.clickable = true
        let note = AmbiguousMatch.shownNote(count: 3, pressed: card, replaced: false)
        XCTAssertFalse(note.contains("not pressable"), note)
        XCTAssertNil(AmbiguousMatch.unpressableFact(count: 3, pressed: card, replaced: false))
        card.clickable = false
        XCTAssertNotNil(AmbiguousMatch.unpressableFact(count: 3, pressed: card, replaced: false))
        card.clickable = nil
        XCTAssertNotNil(AmbiguousMatch.unpressableFact(count: 3, pressed: card, replaced: false))
    }

    func testNoteWarnsWhenThePressedOneIsNotPressable() {
        let note = AmbiguousMatch.shownNote(count: 2, pressed: el(1, "staticText", y: 0), replaced: false)
        XCTAssertTrue(note.contains("a staticText is not pressable") && note.contains(".button&&<label>"), note)
    }

    /// 先頭を覆われていない別の候補へ替えて撃った回は、「先頭」と言わず撃った要素として言い、押せない型の注意も付けない
    func testReplacedMatchIsNotCalledTheFirstAndIsNeverUnpressable() {
        let note = AmbiguousMatch.shownNote(count: 2, pressed: el(2, "staticText", y: 200), replaced: true)
        XCTAssertTrue(note.contains("matched 2 separate elements") && note.contains(".button&&<label>"), note)
        XCTAssertFalse(note.contains("the first") || note.contains("not pressable") || note.contains("pressed a"),
                       "撃った要素は driverFallback の文が言う(同じ事実を2回言わない): \(note)")
        XCTAssertNil(AmbiguousMatch.unpressableFact(count: 2, pressed: el(2, "staticText", y: 200), replaced: true))
        XCTAssertNotNil(AmbiguousMatch.unpressableFact(count: 2, pressed: el(2, "staticText", y: 200), replaced: false))
    }

    /// 複数一致の注記は撃った回(成功)だけ。どの一致も覆われて撃たずに断った tap に「先頭を使った」と言わない
    func testTheNoteAppliesOnlyToStepsThatPressed() {
        XCTAssertTrue(AmbiguousMatch.notesApply(to: .passed))
        XCTAssertTrue(AmbiguousMatch.notesApply(to: .passedViaFallback(FlowLocator(label: "x"))))
        XCTAssertFalse(AmbiguousMatch.notesApply(to: .failed("every match is covered")))
        XCTAssertFalse(AmbiguousMatch.notesApply(to: .skipped("x")))
    }

    /// 撃った要素が木の順の先頭と違えば替えた回(先頭と同じ鎖の祖先・子孫は同じ部品 = 替えていない)
    func testPressedIsFirstMatchComparesWithTheTreeOrderFirst() {
        let first = el(1, "button", y: 0)
        let second = el(2, "button", y: 200)
        let locator = FlowLocator(label: "共通ラベル")
        XCTAssertTrue(AmbiguousMatch.pressedIsFirstMatch(locator, pressed: first, in: [first, second]))
        XCTAssertFalse(AmbiguousMatch.pressedIsFirstMatch(locator, pressed: second, in: [first, second]))
    }

    /// 入れ子(包む・包まれる)の一致は同じ部品として数えない・別々の行は数える
    func testSeparateCountIgnoresNestedMatches() {
        let outer = el(1, "button", y: 0)
        var inner = el(2, "staticText", y: 5)
        inner.frame = FTRect(x: 10, y: 5, width: 50, height: 20)
        let other = el(3, "button", y: 200)
        let locator = FlowLocator(label: "共通ラベル")
        XCTAssertEqual(AmbiguousMatch.separateCount(locator, acted: outer, in: [outer, inner]), 1)
        XCTAssertEqual(AmbiguousMatch.separateCount(locator, acted: outer, in: [outer, inner, other]), 2)
    }

    /// clearAppData は terminateApp と同じく `launchedBundleID` を nil に戻す組(ソース走査。残すと止めたアプリへの
    /// notExist が「動いていない」の門で赤になり、terminateApp の後だけ注記つきの緑になって合否が割れた)
    func testClearAppDataResetsTheLaunchedBundleLikeTerminateApp() throws {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Sources/FTDSL/FTRuntime+PerformCustom.swift")
        let source = try String(contentsOf: url, encoding: .utf8)
        XCTAssertTrue(source.contains(#"["home", "appSwitcher", "tapAppIcon", "terminateApp", "removeApp", "clearAppData"].contains(command)"#))
    }
}
