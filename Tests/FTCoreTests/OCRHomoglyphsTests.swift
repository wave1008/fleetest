import XCTest
@testable import FTCore

final class OCRHomoglyphsTests: XCTestCase {

    /// **witness**: Vision の英語モデルが入力欄の `ap` を `аpар`(U+0430・U+0440)と読んだ
    func testFoldsTheMeasuredCyrillicReading() {
        let measured = "\u{0430}p\u{0430}\u{0440}"
        XCTAssertFalse(RegionText.readable(expected: "apap", lines: [measured]), "前提: 畳まないと一致しない")
        XCTAssertEqual(OCRHomoglyphs.foldToLatin(measured), "apap")
        XCTAssertTrue(RegionText.readable(expected: "apap", lines: [OCRHomoglyphs.foldToLatin(measured)]))
    }

    /// 字形の違う文字は畳まない(別の文字を一致にしない)
    func testLeavesDistinctLettersAlone() {
        XCTAssertEqual(OCRHomoglyphs.foldToLatin("日本語 Жб"), "日本語 Жб")
        XCTAssertEqual(OCRHomoglyphs.foldToLatin("banana"), "banana")
    }

    /// 期待に畳む対象の文字が無ければ行を畳み、あれば(ロシア語などの期待)畳まない
    func testLinesForMatchingFoldsOnlyWhenTheExpectedHasNoLookalike() {
        let read = ["\u{0430}\u{0440}"]
        XCTAssertEqual(OCRHomoglyphs.linesForMatching(read, expected: "ap"), ["ap"])
        XCTAssertEqual(OCRHomoglyphs.linesForMatching(read, expected: "東京"), ["ap"])
        XCTAssertEqual(OCRHomoglyphs.linesForMatching(read, expected: "\u{0430}\u{0440}"), read)
    }

    /// 同形でない字が混じる語(ロシア語の「БЛОК」)は畳まない = 残った Б・Л が語境界になって `OK` に当たらない
    func testWordsWithNonLookalikeLettersAreNotFolded() {
        let block = "\u{0411}\u{041B}\u{041E}\u{041A}"
        XCTAssertEqual(OCRHomoglyphs.linesForMatching(["\u{0430}\u{0440} \(block)"], expected: "OK"), ["ap \(block)"])
        XCTAssertFalse(RegionText.readable(expected: "OK", lines: OCRHomoglyphs.linesForMatching([block], expected: "OK")))
    }

    /// 句読点・記号・漢字は語の畳みを止めない・全角空白も語の区切り(`“ар…”` や `ар　東京` も読める)
    func testPunctuationAndNonASCIISpacesDoNotStopFolding() {
        XCTAssertEqual(OCRHomoglyphs.linesForMatching(["\u{201C}\u{0430}\u{0440}\u{2026}\u{201D}"], expected: "ap"),
                       ["\u{201C}ap\u{2026}\u{201D}"])
        XCTAssertEqual(OCRHomoglyphs.linesForMatching(["\u{0430}\u{0440}\u{3000}東京"], expected: "ap"), ["ap\u{3000}東京"])
        XCTAssertEqual(OCRHomoglyphs.linesForMatching(["東京\u{0430}\u{0440}"], expected: "東京ap"), ["東京ap"],
                       "和文は語を空白で区切らない = 漢字と続いた読み違いも畳む")
        XCTAssertEqual(OCRHomoglyphs.linesForMatching(["\u{0416}\u{0430}\u{0440}"], expected: "ap"), ["\u{0416}\u{0430}\u{0440}"],
                       "同形でないキリル文字(Ж)を含む語は畳まない")
        XCTAssertEqual(OCRHomoglyphs.linesForMatching(["\u{03BB}\u{03BF}"], expected: "o"), ["\u{03BB}\u{03BF}"],
                       "同形でないギリシャ文字(λ)を含む語も畳まない")
    }

    /// witness: Android の OCR が `行 C00` を `行 COO` と読んだ。期待が数字の形で持つ連なりだけ畳む
    func testFoldsLettersReadForDigitsOnlyWhenTheExpectedHasTheDigitForm() {
        XCTAssertEqual(OCRHomoglyphs.linesForMatching(["行 COO"], expected: "行 C00"), ["行 C00"])
        XCTAssertEqual(OCRHomoglyphs.linesForMatching(["行 Fl0"], expected: "行 F10"), ["行 F10"])
        XCTAssertTrue(RegionText.readable(expected: "行 C00", lines: OCRHomoglyphs.linesForMatching(["行 COO"], expected: "行 C00")))
    }

    /// 反例: 期待に数字が無い・期待が英字の形を持つ連なりは畳まない(別の文字列を一致にしない・正しい読みを壊さない)
    func testDoesNotFoldWhenTheExpectedHasNoDigitOrKeepsTheLetterForm() {
        XCTAssertEqual(OCRHomoglyphs.linesForMatching(["行 COO"], expected: "行 COO"), ["行 COO"])
        XCTAssertEqual(OCRHomoglyphs.linesForMatching(["Olive Oil"], expected: "Olive"), ["Olive Oil"])
        XCTAssertEqual(OCRHomoglyphs.linesForMatching(["O2 store"], expected: "O2 store"), ["O2 store"])
        XCTAssertEqual(OCRHomoglyphs.linesForMatching(["Room 101 Olive"], expected: "Room 101 Olive"), ["Room 101 Olive"])
        XCTAssertEqual(OCRHomoglyphs.linesForMatching(["行 CAT"], expected: "行 C00"), ["行 CAT"])
        XCTAssertFalse(RegionText.readable(expected: "行 C00", lines: OCRHomoglyphs.linesForMatching(["行 CAT"], expected: "行 C00")))
    }
}
