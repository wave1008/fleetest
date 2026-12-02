// ピッカーのホイール(iOS の pickerWheel・Android の NumberPicker)の値の照合と送り方の判定。
// 判定はここ1か所(DSL setPickerValue と MCP ft_set_picker_value が同じドライバ経路を通る)。
// 行の文字と value の文字が違うことがある(日本語の Simulator: value "14時" に adjust が受けるのは "14")ので、
// 数字だけの指定は current の先頭の整数と数値で比べる。部分一致・丸めはしない。

import Foundation

public enum PickerValueMatch {

    public enum Step: String, Sendable, Equatable {
        case forward, backward
    }

    /// 完全一致(見えない文字・空白の揺れを除いて)か、`wanted` が数字だけで `current` と同じ行(`sameRow` = 先頭の数が等しく
    /// 残りが単位・接尾だけ)か。**先頭の整数だけでは比べない**("1.5"・"10:30" を "1"・"10" と読むと止まった別の行で成功になる)
    public static func matches(current: String, wanted: String) -> Bool {
        let c = canonical(current), w = canonical(wanted)
        if !w.isEmpty, c == w { return true }
        guard digitsOnly(w) != nil else { return false }
        return sameRow(c, w)
    }

    /// 2つの読みが同じ行か(合わせ直しの巡で「動いたか」を決める)。正規化して一致するか、先頭の数(小数も含む)が等しく、
    /// 残りが数字を含まない(単位・接尾だけ = "13" と "13 o’clock"・"14時")とき。**先頭の整数だけでは比べない**
    /// ("1" と "1.5"・"10" と "10:30" は別の行)
    public static func sameRow(_ a: String, _ b: String) -> Bool {
        let x = canonical(a), y = canonical(b)
        if x == y { return true }
        func split(_ s: String) -> (number: Double, rest: Substring)? {
            let head = s.prefix(while: { ($0.isASCII && $0.isNumber) || $0 == "." })
            guard !head.isEmpty, let value = Double(head) else { return nil }
            return (value, s.dropFirst(head.count))
        }
        guard let p = split(x), let q = split(y), p.number == q.number else { return false }
        return !p.rest.contains(where: { $0.isNumber }) && !q.rest.contains(where: { $0.isNumber })
    }

    /// 先頭の整数(`"14時"` → 14・`"09"` → 9・`"30 minutes"` → 30)。数字で始まらない・桁あふれは nil
    public static func leadingInteger(_ text: String) -> Int? {
        let digits = canonical(text).prefix(while: { $0.isASCII && $0.isNumber })
        return digits.isEmpty ? nil : Int(digits)
    }

    /// adjust(toPickerWheelValue:) に順に渡す候補。`[wanted]` に加え、`wanted` が数字だけで `current` が数字で始まるなら
    /// ①`current` の先頭の数字の桁数までゼロ埋めした数字(分の行は "00"〜"59" の2桁で、"5" では行が見つからない = 実測)
    /// ②`current` の先頭の数字列をその数字に置き換えた形("14時" → "19時")。ゼロ埋めした形の後に、埋めない形も置く
    /// (時計のタイマーの分の行は "5 分" で、"05" / "5" / "05 分" ではホイールが動かなかった = 実測)
    /// **桁をそろえた数字を先に置く**(1候補ごとに XCTest の待ちを払う = 外れの候補を先に試すと時間を使い切る。
    /// 実測で行の文字は "19" / "00" の形で通り、"19時" の形は断られた = 置き換えた形は最後)
    public static func iosCandidates(current: String, wanted: String) -> [String] {
        let c = canonical(current)
        guard let number = digitsOnly(canonical(wanted)) else { return [wanted] }
        let lead = c.prefix(while: { $0.isASCII && $0.isNumber })
        guard !lead.isEmpty else { return [wanted] }
        let digits = String(number)
        let body = String(repeating: "0", count: max(0, lead.count - digits.count)) + digits
        var result: [String] = []
        let suffix = String(c.dropFirst(lead.count))
        let unpadded = suffix.isEmpty ? [] : [digits + suffix]
        for candidate in [body, wanted, body + suffix] + unpadded where !result.contains(candidate) {
            result.append(candidate)
        }
        return result
    }

    /// `wanted` が数字だけならその数(Android のループが一周の向きを試す段数を決めるのに使う)
    public static func numericTarget(_ wanted: String) -> Int? {
        digitsOnly(canonical(wanted))
    }

    /// 数値で決まるときだけ。小さい→ forward。数値でない・等しい(照合済み)は nil
    public static func androidDirection(current: String, wanted: String) -> Step? {
        guard let target = digitsOnly(canonical(wanted)), let now = leadingInteger(current), now != target else { return nil }
        return now < target ? .forward : .backward
    }

    private static func canonical(_ s: String) -> String {
        TextNormalization.selector.apply(TextNormalization.text.apply(s))
    }

    /// 数字(ASCII)だけの文字列の数値。桁あふれ・空は nil
    private static func digitsOnly(_ s: String) -> Int? {
        guard !s.isEmpty, s.allSatisfy({ $0.isASCII && $0.isNumber }) else { return nil }
        return Int(s)
    }
}
