// OCRHomoglyphs.swift
// Vision の英語モデルは短いラテン文字列をキリル文字の同形異字で返すことがある(実測: 入力欄の `ap` を
// `аpар` = U+0430・U+0440 と読んだ。日本語モデルを載せると `ap`)。ラテン文字の期待値と突き合わせる前に
// 同形のキリル・ギリシャ文字をラテン文字へ畳む。**期待値に畳む対象の文字が無いときだけ使う**(ロシア語などの
// 期待値を壊さない)。

import Foundation

public enum OCRHomoglyphs {

    /// 見た目がラテン文字と区別できないものだけ(字形が違う文字は入れない = 別の文字を一致にしない)
    static let latinLookalikes: [Character: Character] = [
        "а": "a", "е": "e", "о": "o", "р": "p", "с": "c", "у": "y", "х": "x", "і": "i", "ј": "j",
        "ѕ": "s", "һ": "h", "ԁ": "d", "ԛ": "q", "ԝ": "w",
        "А": "A", "В": "B", "Е": "E", "К": "K", "М": "M", "Н": "H", "О": "O", "Р": "P", "С": "C",
        "Т": "T", "Х": "X", "І": "I", "Ј": "J", "Ѕ": "S",
        "ο": "o", "ν": "v", "Α": "A", "Β": "B", "Ε": "E", "Ζ": "Z", "Η": "H", "Ι": "I", "Κ": "K",
        "Μ": "M", "Ν": "N", "Ο": "O", "Ρ": "P", "Τ": "T", "Υ": "Y", "Χ": "X",
    ]

    /// 畳む対象の文字(同形のキリル・ギリシャ文字)を含むか。含む期待値(ロシア語など)は畳まない
    public static func containsLookalike(_ text: String) -> Bool {
        text.contains { latinLookalikes[$0] != nil }
    }

    public static func foldToLatin(_ text: String) -> String {
        String(text.map { latinLookalikes[$0] ?? $0 })
    }

    /// 期待と突き合わせる前の OCR の行。期待に畳む対象の文字が無いときだけ、**語(空白区切り)ごとに**畳む。
    /// **同形でないキリル・ギリシャ文字を含む語は畳まない** —— 行ごと畳むと「БЛОК」が `БЛOK` になり、ASCII でない Б・Л が
    /// 語境界に数えられて(`RegionText.contains`)`exist("OK")` が覆いのロシア語に当たる。漢字・かな・句読点は止めない
    /// (和文は語を空白で区切らない = `東京ар` の読み違いも畳む。漢字が語境界になるのは畳む前の英字と同じ)。
    /// 畳むと「期待が描かれている」側へだけ倒れる。読み(`Reading.lines`)と失敗文の observed は畳む前のまま
    public static func linesForMatching(_ lines: [String], expected: String) -> [String] {
        let folded = containsLookalike(expected) ? lines : lines.map(foldLookalikeWords)
        guard expected.contains(where: { $0.isASCII && $0.isNumber }) else { return folded }
        return folded.map { foldDigitLookalikeRuns($0, expected: expected) }
    }

    /// 数字と見分けにくい英字(O→0・l/I→1)。字形の細い OCR は `行 C00` を `行 COO` と読む(実測: OCR だけの判定の食い違いは O/0 の差)
    static let digitLookalikes: [Character: Character] = ["O": "0", "l": "1", "I": "1"]

    /// OCR の行の中の「数字か数字に似た字」の連なり(`0O1lI` だけの連続)を、**期待が数字の形で持っていて英字の形では持っていないときだけ**数字へ畳む。
    /// 期待に数字が無いときは呼ばない(`Olive` を壊さない)・期待が英字の形を持つ連なり(`O2 store` の `O`)は畳まない。
    /// 畳むと「期待が描かれている」側へだけ倒れる(英字と数字の取り違えは別の文字列を一致にしない範囲に限る)
    static func foldDigitLookalikeRuns(_ line: String, expected: String) -> String {
        var output = ""
        var run = ""
        func flush() {
            let digits = String(run.map { digitLookalikes[$0] ?? $0 })
            output += digits != run && expected.contains(digits) && !expected.contains(run) ? digits : run
            run = ""
        }
        for c in line {
            if c == "0" || c == "1" || digitLookalikes[c] != nil { run.append(c) } else { flush(); output.append(c) }
        }
        flush()
        return output
    }

    /// ギリシャ・コプト / ギリシャ拡張 / キリル(補助・拡張 A〜C を含む)
    static func isCyrillicOrGreek(_ c: Character) -> Bool {
        c.unicodeScalars.contains { s in
            switch s.value {
            case 0x0370...0x03FF, 0x1F00...0x1FFF, 0x0400...0x052F, 0x1C80...0x1C8F, 0x2DE0...0x2DFF, 0xA640...0xA69F: return true
            default: return false
            }
        }
    }

    static func foldLookalikeWords(_ line: String) -> String {
        var output = ""
        var word = ""
        func flush() {
            let foldable = !word.contains { latinLookalikes[$0] == nil && isCyrillicOrGreek($0) }
            output += foldable ? foldToLatin(word) : word
            word = ""
        }
        for c in line {
            if c.isWhitespace { flush(); output.append(c) } else { word.append(c) }
        }
        flush()
        return output
    }
}
