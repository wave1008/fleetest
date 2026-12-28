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
    /// 数字に単位の付いた指定("5分")は、単位が `current` と同じときだけ数で比べる("05分" と同じ行。単位の違う "50秒" とは比べない)
    public static func matches(current: String, wanted: String) -> Bool {
        let c = canonical(current), w = canonical(wanted)
        if !w.isEmpty, c == w { return true }
        if digitsOnly(w) != nil { return sameRow(c, w) }
        guard let now = numberAndUnit(c), let want = numberAndUnit(w), now.unit == want.unit else { return false }
        return now.number == want.number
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
    /// 実測で行の文字は "19" / "00" の形で通り、"19時" の形は断られた = 置き換えた形は最後)。
    /// **`current` と同じ単位の付いた指定("34分" に "50分")も数字だけの指定と同じ候補にする**(日本語の Simulator の Apple マップで
    /// "50分" だけを送ると輪が動かず失敗し、"50" で通った = 実測)。単位の違う指定はそのまま1つ
    public static func iosCandidates(current: String, wanted: String) -> [String] {
        let c = canonical(current), w = canonical(wanted)
        let sameUnit = numberAndUnit(w).flatMap { want in numberAndUnit(c)?.unit == want.unit ? want.number : nil }
        guard let number = digitsOnly(w) ?? sameUnit else { return [wanted] }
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

    static func canonical(_ s: String) -> String {
        // 端末の言語の数字(アラビア語の ٧ 等)は ASCII の数字として比べる
        String(TextNormalization.selector.apply(TextNormalization.text.apply(s)).map { c in
            guard !c.isASCII, c.unicodeScalars.count == 1, c.unicodeScalars.first?.properties.generalCategory == .decimalNumber,
                  let digit = c.wholeNumberValue else { return c }
            return Character(String(digit))
        })
    }

    /// 合わせた輪の他で値が変わった輪(撮る前と後の pickerWheel を、輪がまとめて動いた分 = `wheelShift` を差し引いた枠で突き合わせる。
    /// 対応の付かない輪は比べない)。`frame` は撃つ前の木の枠(輪の名前 = 戻す回数の数え・合わせた輪の除外に使う)。
    /// 日付・時刻のピッカーは1本の輪を回すと隣の輪も動くことがある(分 59 ↔ 00 で時・12 時間制の時 11 ↔ 12 で午前午後)。
    /// 返すのは事実(枠・前と後の値)だけ —— なぜ動いたかの推定はしない
    public struct WheelChange: Sendable, Equatable {
        public var frame: FTRect
        public var before: String
        public var after: String
        public init(frame: FTRect, before: String, after: String) {
            self.frame = frame
            self.before = before
            self.after = after
        }
    }

    /// 2つの木の輪(`pickerWheel`)の枠の集まりが同じか(値は見ない)。輪の出し入れ・ページの移動で違う
    public static func sameWheelFrames(_ a: [ElementInfo], _ b: [ElementInfo]) -> Bool {
        func frames(_ e: [ElementInfo]) -> [FTRect] {
            e.filter { $0.type == "pickerWheel" }.map(\.frame).sorted { ($0.y, $0.x, $0.width, $0.height) < ($1.y, $1.x, $1.width, $1.height) }
        }
        return frames(a) == frames(b)
    }

    /// ft_batch で落ち着き確認を省いて続いたピッカーの手の間の変化(最後の手が言う)。`base` = 連続の最初の手の撃つ前の木、`final` = 最後の手の
    /// 整定した木。`set` = 途中の手が合わせた輪(`base` の座標)と頼んだ値(同じ輪を合わせ直したら後の値)。合わせた輪は頼んだ値から、合わせていない
    /// 輪は `base` の値から変わっていれば返す(合わせた後に別の手が動かした輪も言う)。`excluding` = 最後の手の輪(`base` の座標。自分の結果は別に言う)
    public static func runWheelChanges(base: [ElementInfo], final: [ElementInfo], set: [(frame: FTRect, value: String)],
                                       excluding: FTRect) -> [WheelChange] {
        let shift = wheelShift(before: base, after: final)
        return base.compactMap { old in
            guard old.type == "pickerWheel", old.frame != excluding,
                  let new = wheel(at: old.frame, shiftedBy: shift, in: final), let now = new.value else { return nil }
            if let requested = set.last(where: { $0.frame == old.frame })?.value {
                return matches(current: now, wanted: requested) ? nil : WheelChange(frame: old.frame, before: requested, after: now)
            }
            guard let was = old.value, canonical(was) != canonical(now) else { return nil }
            return WheelChange(frame: old.frame, before: was, after: now)
        }
    }

    /// `tree` の輪の枠を `base` の座標へ戻す(`wheelShift` の逆)
    public static func frameInBase(_ frame: FTRect, base: [ElementInfo], tree: [ElementInfo]) -> FTRect {
        let shift = wheelShift(before: base, after: tree)
        return FTRect(x: frame.x - shift.dx, y: frame.y - shift.dy, width: frame.width, height: frame.height)
    }

    public static func siblingWheelChanges(before: [ElementInfo], after: [ElementInfo], target: FTRect) -> [WheelChange] {
        let shift = wheelShift(before: before, after: after)
        return before.compactMap { old in
            guard old.type == "pickerWheel", old.frame != target,
                  let new = wheel(at: old.frame, shiftedBy: shift, in: after),
                  let was = old.value, let now = new.value,
                  canonical(was) != canonical(now) else { return nil }
            return WheelChange(frame: old.frame, before: was, after: now)
        }
    }

    /// 撃つ前の木の輪の枠を後の木へ写す平行移動。**輪を送るとページごと動くことがある**(実測・E2EX-Android: 12 時間制の TimePicker の
    /// 午前午後の輪を1段送ると、ピッカーを窓へ入れるためにページが 177px 送られた。同じ枠で突き合わせると時の輪の繰り上がりを見落とし、
    /// 合わせた輪も読み直せなかった)。候補は大きさの同じ輪の組ごとの移動量で、いちばん多くの輪が重なる量(同数なら動いていない (0, 0) を先に)。
    /// 輪が1本も対応しなければ (0, 0)
    public static func wheelShift(before: [ElementInfo], after: [ElementInfo]) -> (dx: Double, dy: Double) {
        let old = before.filter { $0.type == "pickerWheel" }.map(\.frame)
        let new = after.filter { $0.type == "pickerWheel" }.map(\.frame)
        func overlaps(_ dx: Double, _ dy: Double) -> Int {
            old.filter { o in new.contains { $0 == FTRect(x: o.x + dx, y: o.y + dy, width: o.width, height: o.height) } }.count
        }
        var best = (dx: 0.0, dy: 0.0), bestCount = overlaps(0, 0)
        for o in old {
            for n in new where n.width == o.width && n.height == o.height {
                let count = overlaps(n.x - o.x, n.y - o.y)
                if count > bestCount { best = (n.x - o.x, n.y - o.y); bestCount = count }
            }
        }
        return best
    }

    /// 撃つ前の木の枠 `frame` の輪を、`shift` だけ動いた後の木から引く
    public static func wheel(at frame: FTRect, shiftedBy shift: (dx: Double, dy: Double), in elements: [ElementInfo]) -> ElementInfo? {
        let moved = FTRect(x: frame.x + shift.dx, y: frame.y + shift.dy, width: frame.width, height: frame.height)
        return elements.first { $0.type == "pickerWheel" && $0.frame == moved }
    }

    /// 先頭の数字(ASCII)と、その後の数字を含まない単位("05分" → (5, "分"))。単位は空白を除いて比べる形("5 分" と "5分" は同じ単位)。
    /// 単位が空・数字で始まらない・単位に数字がある("10:30"・"1.5")は nil
    private static func numberAndUnit(_ s: String) -> (number: Int, unit: String)? {
        let lead = s.prefix(while: { $0.isASCII && $0.isNumber })
        let unit = String(s.dropFirst(lead.count).filter { !$0.isWhitespace })
        guard !lead.isEmpty, !unit.isEmpty, !unit.contains(where: { $0.isNumber }), let number = Int(lead) else { return nil }
        return (number, unit)
    }

    /// 数字(ASCII)だけの文字列の数値。桁あふれ・空は nil
    private static func digitsOnly(_ s: String) -> Int? {
        guard !s.isEmpty, s.allSatisfy({ $0.isASCII && $0.isNumber }) else { return nil }
        return Int(s)
    }

    /// setPickerValue の宛先のセレクタが当たる pickerWheel の本数(2本以上のときだけ。1本以下は nil)。序数 `[n]`・相対は
    /// 自分で1本を選んだ書き方なので数えない(数えると `.pickerWheel[1]` まで断った = 実測)。**DSL(StepExecutor)と
    /// MCP(ft_set_picker_value)が共有する** —— MCP だけ最初の1本を回していた版は、MCP で通った行がシナリオで断られた
    public static func ambiguousWheelCount(_ locator: FlowLocator, in elements: [ElementInfo]) -> Int? {
        guard locator.index == nil, locator.relative?.isEmpty ?? true,
              let matched = LocatorResolver.resolvedCandidates(locator, elements: elements) else { return nil }
        let count = matched.filter { $0.type == "pickerWheel" }.count
        return count > 1 ? count : nil
    }
}
