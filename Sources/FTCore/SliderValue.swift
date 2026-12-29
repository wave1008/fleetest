// スライダーを値で合わせる(DSL setSliderValue / MCP ft_set_slider_value)。照合と止め方の判定はここ1か所。
// 値は「木の value に出る数」(valueIs が読むもの)で比べる: "75%"(UIKit / SwiftUI / RN の iOS)・"75.0"(Compose の iOS)・
// "75"(Android の RangeInfo)・Flutter の Android はラベルの "75%"。単位(%)は落として数で比べる。
// 止める条件は観測できる事象だけ(回数の定数を置かない): 一致した / 送れなかった・値が読めなかった / 動かなかった(端) /
// 目当てをまたいだ(刻みが合わない)/ 位置の探索で新しい値が出なくなった。1回撃つごとに読む(届いたか分からない送りを重ねない)。

import Foundation

public enum SliderValueMatch {

    /// 値の文字の中の最初の数(`"75%"` → 75・`"50.0"` → 50・`"-3.5 dB"` → -3.5)。数が無ければ nil
    public static func number(_ text: String) -> Double? {
        let scalars = Array(text.unicodeScalars)
        var i = 0
        while i < scalars.count {
            let c = scalars[i]
            let startsNumber = c.properties.numericType != nil && c.isASCII
                || (c == "-" && i + 1 < scalars.count && scalars[i + 1].isASCII
                    && scalars[i + 1].properties.numericType != nil)
            guard startsNumber else { i += 1; continue }
            var token = String(c)
            var j = i + 1
            var seenDot = false
            while j < scalars.count {
                let d = scalars[j]
                if d.isASCII, d.properties.numericType != nil { token.unicodeScalars.append(d) }
                else if d == ".", !seenDot, j + 1 < scalars.count, scalars[j + 1].isASCII,
                        scalars[j + 1].properties.numericType != nil {
                    seenDot = true
                    token.unicodeScalars.append(d)
                } else { break }
                j += 1
            }
            return Double(token)
        }
        return nil
    }

    /// 値の数が `wanted` と等しいか。**丸めない**(表示の桁で一致を作ると、刻みの無いスライダーで別の値に止まって緑になる)。
    /// 比べるのは表示の文字を数にしたもの同士なので、浮動小数の誤差だけ吸う(`1e-9` × 大きさ = 文字にした値の往復の誤差)
    public static func matches(current: String, wanted: Double) -> Bool {
        guard let value = number(current) else { return false }
        return abs(value - wanted) <= 1e-9 * max(1, abs(wanted))
    }
}

/// 合わせた後に読めた値と、撃った回数
public struct SliderValueOutcome: Sendable, Equatable {
    public var value: String
    public var steps: Int
    public init(value: String, steps: Int) {
        self.value = value
        self.steps = steps
    }
}

/// 1回撃った結果。`performed` = 撃つ操作が受理された・`value` = 撃った後に読み直した値(nil = 読めなかった)・
/// `actions` = 撃てなかったときにブリッジが言った、そのノードの持つ操作(Android。失敗文に事実として出す)
public struct SliderStepResult: Sendable, Equatable {
    public var performed: Bool
    public var value: String?
    public var actions: [String]?
    public init(performed: Bool, value: String?, actions: [String]? = nil) {
        self.performed = performed
        self.value = value
        self.actions = actions
    }
}

public enum SliderValueLoop {

    public enum Step: String, Sendable, Equatable {
        /// 値を増やす向き(iOS の accessibilityIncrement・Android の ACTION_SCROLL_FORWARD)
        case increment, decrement
    }

    public enum Failure: Error, Sendable, Equatable, CustomStringConvertible {
        case stopped(lastValue: String?, wanted: Double, reason: String)
        /// **今の値が読めていて、目当ての向きへの1段目で値が動かなかった**。この送り方では動かせない(iOS の in-app で SwiftUI の
        /// 刻み付きスライダーが accessibilityIncrement で動かなかった = 実測)か、その向きの端。呼び手は別の経路へ回してよい
        /// (iOS は XCUITest ブリッジの位置で合わせる経路。端なら向こうが範囲の外と言う)
        case firstStepDidNotMove(lastValue: String, wanted: Double, direction: Step)
        /// ブリッジが1段目を撃てなかった(そのノードが送る操作を持たない)。`actions` = ブリッジが言ったノードの持つ操作
        case notPerformed(lastValue: String?, wanted: Double, direction: Step, actions: [String]?)

        public var description: String {
            switch self {
            case let .stopped(last, wanted, reason):
                return "the slider stopped at \(last.map { "'\($0)'" } ?? "an unreadable value"),"
                    + " not \(SliderValueLoop.format(wanted)): \(reason)"
            case let .notPerformed(last, wanted, direction, actions):
                let taken = actions.map { " (the slider takes only: \($0.isEmpty ? "no actions" : $0.joined(separator: ", ")))" } ?? ""
                return "the slider stopped at \(last.map { "'\($0)'" } ?? "an unreadable value"),"
                    + " not \(SliderValueLoop.format(wanted)): the bridge could not \(direction.rawValue) the slider" + taken
            case let .firstStepDidNotMove(last, wanted, direction):
                return "the slider stopped at '\(last)', not \(SliderValueLoop.format(wanted)): one \(direction.rawValue)"
                    + " did not change the value (the end of the slider, or it does not take that action)"
            }
        }
    }

    /// 直接置く操作(ACTION_SET_PROGRESS)が値を動かしたのに、続く送りが断られて失敗するとき、失敗文へ足す事実。
    /// 動かした事実だけを言う(止めたのがアプリか何かは測っていない = 言わない)。動いていなければ nil。
    /// 失敗の経路は元の値へ戻さない(届いたか分からない操作を撃ち直さない = DR-136)ので、戻していないことも言う
    /// (言わないと「止まった値」と括弧の値が食い違って読めた)
    public static func movedBySetNote(before: String?, after: String?) -> String? {
        // 数で比べる("50" と "50.0" は同じ値 = 動いていない)。数の読めない値は動いたと言わない
        guard let before, let after, let b = SliderValueMatch.number(before), let a = SliderValueMatch.number(after), a != b
        else { return nil }
        return " (the direct set had already moved it from '\(before)' to '\(after)' before the steps; it was not moved back to '\(before)')"
    }

    /// 動かした後の段をブリッジが断った回の失敗文。断りの「nothing was sent」はその段だけの事実なので、そのまま出すと
    /// 値を動かした後に「何も送っていない」と読める
    public static func refusedAfterMoving(before: String?, now: String?, refusal: String) -> String {
        "the slider was already moved" + (before.map { " from '\($0)'" } ?? "") + (now.map { " to '\($0)'" } ?? "")
            + " when the bridge refused the next step (it was not moved back): "
            + refusal.replacingOccurrences(of: "nothing was sent", with: "that step was not sent")
    }

    public static func format(_ value: Double) -> String {
        value == value.rounded() && abs(value) < 1e15 ? String(Int(value)) : String(value)
    }

    /// **1段ずつ送って合わせる**(in-app の accessibilityIncrement/Decrement・Android の送り)。向きは今の値と目当ての大小で決める。
    /// 今の値が読めないときは増やす向きを試し、端で止まったら一度だけ反対へ振る
    public static func byStepping(start: String?, wanted: Double,
                                  step: (Step) async throws -> SliderStepResult) async throws -> SliderValueOutcome {
        var current = start
        if let now = current, SliderValueMatch.matches(current: now, wanted: wanted) {
            return SliderValueOutcome(value: now, steps: 0)
        }
        func direction(of text: String?) -> Step? {
            guard let text, let n = SliderValueMatch.number(text) else { return nil }
            return n < wanted ? .increment : .decrement
        }
        var guessed = direction(of: current) == nil
        var stepDirection = direction(of: current) ?? .increment
        var steps = 0
        while true {
            let result = try await step(stepDirection)
            steps += 1
            guard result.performed else {
                throw Failure.notPerformed(lastValue: result.value ?? current, wanted: wanted, direction: stepDirection,
                                           actions: result.actions)
            }
            guard let value = result.value else {
                throw Failure.stopped(lastValue: nil, wanted: wanted,
                                      reason: "the value could not be read after one \(stepDirection.rawValue)")
            }
            if SliderValueMatch.matches(current: value, wanted: wanted) {
                return SliderValueOutcome(value: value, steps: steps)
            }
            if value == current {
                if steps == 1, !guessed {
                    throw Failure.firstStepDidNotMove(lastValue: value, wanted: wanted, direction: stepDirection)
                }
                if guessed {
                    guessed = false
                    stepDirection = stepDirection == .increment ? .decrement : .increment
                    continue
                }
                throw Failure.stopped(lastValue: value, wanted: wanted,
                                      reason: "the value did not change (the end of the slider?)")
            }
            // 目当てをまたいだ = この送りの刻みでは止まれない(数が読めて向きが決まっている回だけ言える)
            if let before = current.flatMap(SliderValueMatch.number), let after = SliderValueMatch.number(value),
               (before - wanted) * (after - wanted) < 0 {
                throw Failure.stopped(lastValue: value, wanted: wanted,
                                      reason: "one step moves it from '\(current ?? "")' to '\(value)', past the value"
                                        + " (the slider moves in steps that skip it)")
            }
            guessed = false
            current = value
            if let next = direction(of: value) { stepDirection = next }
        }
    }

    /// **位置(0〜1)で合わせる**(XCUITest の adjust(toNormalizedSliderPosition:))。値は位置について単調と仮定し、
    /// 目当ての側の端を1回読んでから、両端の間を値で比例配分した位置を撃って狭めていく(刻みのあるスライダーは数回で当たる)。
    /// 新しい値が出なくなった(撃った位置の値が両端のどちらかと同じまま区間が変わらない)ら止める。
    /// `start` = 今の位置と値(位置は XCUITest の normalizedSliderPosition)。`resolution` = スライダーの幅の 1pt を位置にしたもの
    /// (1 / 幅 pt。これより近い2つの位置は同じタッチになるので、区間がこれより狭くなったら止める)
    public static func byPosition(start: (position: Double, value: String)?, wanted: Double, resolution: Double,
                                  probe: (Double) async throws -> String?) async throws -> SliderValueOutcome {
        var steps = 0
        // 最後に撃った位置と読んだ値(つまみが今いる所)。成功・失敗とも、ここにある値を言う
        var last: (Double, String, Double)?
        func read(_ position: Double) async throws -> (Double, String, Double) {
            steps += 1
            guard let text = try await probe(position) else {
                throw Failure.stopped(lastValue: nil, wanted: wanted,
                                      reason: "the value could not be read after moving the slider to"
                                        + " \(format(position * 100))% of its length")
            }
            guard let number = SliderValueMatch.number(text) else {
                throw Failure.stopped(lastValue: text, wanted: wanted, reason: "the value has no number to compare")
            }
            last = (position, text, number)
            return (position, text, number)
        }
        var lo: (Double, String, Double)
        var hi: (Double, String, Double)
        /// 両端を読んだか(片側だけなら、もう一方は撃つ前の値で端ではない = 範囲として言えない)
        let readBothEnds: Bool
        var endPosition = 0.0
        var readOppositeEnd = false
        if let start, let n = SliderValueMatch.number(start.value) {
            if SliderValueMatch.matches(current: start.value, wanted: wanted) {
                return SliderValueOutcome(value: start.value, steps: 0)
            }
            let here = (start.position, start.value, n)
            let end = try await read(n < wanted ? 1 : 0)
            endPosition = n < wanted ? 1 : 0
            // 端へ動かして値が変わったのに、動かす前も同じ端に居たことになっている = 位置を答えない部品(Web の range は常に 0)。
            // 動かす前の位置は使わず、反対の端を読む(着いた端が目当てなら読まない = つまみをそこに置いたまま返す)
            readBothEnds = here.0 == end.0 && here.2 != end.2
            let near = readBothEnds && !SliderValueMatch.matches(current: end.1, wanted: wanted) ? try await read(1 - endPosition) : here
            (lo, hi) = n < wanted ? (near, end) : (end, near)
        } else {
            lo = try await read(0)
            hi = try await read(1)
            readBothEnds = true
        }
        // 開始の値が既に目当ての側の端 = 片側の読みだけでは「動かない」と言い切れない。反対の端も読む(失敗の経路だけ。
        // 成功は下の端の照合で返るが、両端が同じ値ならどちらも目当てでない)。値が変われば範囲の外の分岐へ進む
        if !readBothEnds, lo.2 == hi.2 {
            let other = try await read(1 - endPosition)
            readOppositeEnd = true
            if endPosition == 1 { (lo, hi) = (other, hi) } else { (lo, hi) = (lo, other) }
        }
        // **端が当たったら、つまみをその端に置いてから成功を言う**。両端を順に撃つ形は最後に右端を撃つので、左端の値で成功を
        // 返すとつまみは右端に残っていた(RN の Android で 0 を狙って 100 のまま ✅ = 8/8)
        for edge in [lo, hi] where SliderValueMatch.matches(current: edge.1, wanted: wanted) {
            // 最後に撃った所の値が当たっていなければ、つまみは当たりの端に居ない = その端を撃ち直して確かめる
            if let at = last, !SliderValueMatch.matches(current: at.1, wanted: wanted) {
                let again = try await read(edge.0)
                guard SliderValueMatch.matches(current: again.1, wanted: wanted) else {
                    throw Failure.stopped(lastValue: again.1, wanted: wanted,
                                          reason: "the end of the slider read '\(edge.1)' once but '\(again.1)' when moved back to it")
                }
                return SliderValueOutcome(value: again.1, steps: steps)
            }
            return SliderValueOutcome(value: edge.1, steps: steps)
        }
        // 端を撃っても値が変わらない = 撃って動く部品ではない(読み取り専用の進捗バー等)。範囲の外と言わない
        // (両端の同じ値を「届く範囲」と書くと、木の range の中の値に「'0' to '0' の外」と言っていた)
        if lo.2 == hi.2 {
            throw Failure.stopped(lastValue: (last ?? lo).1, wanted: wanted,
                                  reason: readBothEnds || readOppositeEnd
                                    ? "moving to either end of it left the value at '\(lo.1)', so it does not move this way"
                                    : "moving to its end left the value at '\(lo.1)', so it does not move this way")
        }
        guard min(lo.2, hi.2) < wanted, wanted < max(lo.2, hi.2) else {
            // 範囲の外: 目当てに近い端につまみを置いて(最後に撃ったのが反対の端なら撃ち直す)、そこで止まったと言う
            let near = abs(lo.2 - wanted) <= abs(hi.2 - wanted) ? lo : hi
            // 最後に撃った所の値が近い端と同じなら撃ち直さない(タップで値が動かない部品は両端とも同じ値を読む)
            let resting = (last.map { $0.2 == near.2 } ?? true) ? (last ?? near) : try await read(near.0)
            let reach = readBothEnds || readOppositeEnd
                ? "it is outside what the slider reaches ('\(lo.1)' to '\(hi.1)')"
                : "it is beyond the slider's end on that side, which reads '\(near.1)'"
            throw Failure.stopped(lastValue: resting.1, wanted: wanted, reason: reach)
        }
        while true {
            let span = hi.2 - lo.2
            var p = lo.0 + (wanted - lo.2) / span * (hi.0 - lo.0)
            // 比例配分が端と同じ位置になったら真ん中を撃つ(浮動小数で区間が縮まなくなるのを避ける)
            if p <= min(lo.0, hi.0) || p >= max(lo.0, hi.0) { p = (lo.0 + hi.0) / 2 }
            guard p != lo.0, p != hi.0 else {
                throw Failure.stopped(lastValue: lo.1, wanted: wanted,
                                      reason: "no position between '\(lo.1)' and '\(hi.1)' gives it")
            }
            let got = try await read(p)
            if SliderValueMatch.matches(current: got.1, wanted: wanted) {
                return SliderValueOutcome(value: got.1, steps: steps)
            }
            // 端と同じ値なら、その端を寄せる(目当ては残りの区間にある)。違う値なら目当てのどちら側かで寄せる
            if got.2 == lo.2 { lo = got }
            else if got.2 == hi.2 { hi = got }
            else if (got.2 < wanted) == (lo.2 < wanted) { lo = got } else { hi = got }
            // 区間が1pt より狭い = これ以上は別のタッチにならない。間の値は無い(刻みが目当てを飛ばす)
            if abs(hi.0 - lo.0) < resolution {
                // 0〜1 の小数を渡したが、値は表示の数(百分率なら 0〜100)で比べている形(作成者が 0.75 と書いた = シナリオ作成の評価)
                let unit = wanted > 0 && wanted < 1 && max(lo.2, hi.2) > 1
                    ? " — the value is compared as the number the slider shows (for example '50%' is 50), so pass that number, not a fraction"
                    : ""
                throw Failure.stopped(lastValue: got.1, wanted: wanted,
                                      reason: "the slider goes from '\(lo.1)' to '\(hi.1)' with nothing in between" + unit)
            }
        }
    }
}

/// どの要素を動かすか(DSL の実行器と MCP の ft_set_slider_value が共有する)
public enum SliderTarget {
    /// XCUITest がこのスライダーを値の無い要素としか見ていないか(自前描画のスライダーの形 = axClass が
    /// `UIAccessibilityElement` で値が読めない。Flutter も Compose Multiplatform もこの形)。XCUITest の経路では合わせられないが、in-app ブリッジは合わせられる(Flutter の2画面で観測)。
    /// RN の community slider は値の無い `UIView` で、in-app でも合わせられない = 当たらない。文言は呼び手ごと
    public static func isValueLessSemanticsNode(_ element: ElementInfo) -> Bool {
        element.axClass == "UIAccessibilityElement" && currentValue(element) == nil
    }


    public enum Resolution {
        case target(ElementInfo)
        /// 入れ物の中にスライダーが複数(範囲スライダーのつまみ等)= どれを動かすか決まらない。
        /// `sliders` = 候補(木の順)・`areDescendants` = 木の子孫か(真なら `#id >> .slider[n]` で名指せる。
        /// 偽 = 枠の中にあるだけの兄弟で、ラベルで名指す。Flutter は前者・Compose Multiplatform は後者を実測)
        case ambiguous(count: Int, sliders: [ElementInfo], areDescendants: Bool)
    }

    /// 曖昧なスライダー1つを名指すための事実(文言は呼び手ごと)。`ordinal` = 子孫のときの `.slider[n]` の n(1始まり)・
    /// `label` = 使えるラベル(空でない・今の値と同じでない・数字/百分率だけでない)・`value` = 今の値
    public struct Candidate: Sendable {
        public let element: ElementInfo
        public let ordinal: Int?
        public let label: String?
        public let value: String?
        /// 候補自身の id(RN の Android は範囲スライダーのつまみが兄弟で、それぞれに id がある)
        public var identifier: String? { element.identifier }
    }

    public static func candidates(of sliders: [ElementInfo], areDescendants: Bool) -> [Candidate] {
        sliders.enumerated().map { index, slider in
            let value = currentValue(slider).map(FlowMatchMode.normalizeInvisibleCharacters).flatMap { $0.isEmpty ? nil : $0 }
            return Candidate(element: slider, ordinal: areDescendants ? index + 1 : nil,
                             label: usableLabel(slider.label, value: value), value: value)
        }
    }

    private static func usableLabel(_ label: String?, value: String?) -> String? {
        guard let label = label.map(FlowMatchMode.normalizeInvisibleCharacters), !label.isEmpty, label != value,
              label.range(of: #"^[+-]?\d+([.,]\d+)?\s*%?$"#, options: .regularExpression) == nil else { return nil }
        return label
    }

    /// **id が外側の入れ物に付き、スライダーが子にある形**(Flutter の Android = `other #slider_volume` の中に `slider "50%"`)は
    /// 子へ寄せる。子に無ければそのまま(iOS の Compose・RN は XCUITest の木で other。調整できるかはブリッジが決めて断る)
    /// **木の親子に頼らず、中心が枠の中にあるスライダーも数える**(iOS の in-app の Flutter は入れ物と中のスライダーを親子で並べず、
    /// 親子だけで探すと入れ物のまま XCUITest へ回って断られた = 実測)
    public static func resolve(_ element: ElementInfo, in elements: [ElementInfo]) -> Resolution {
        // 外側が slider 型でも、値も範囲も無く(木から動かし先を決められない)中にスライダーが2つ以上あれば範囲スライダーの枠 =
        // 曖昧さの断りにする(Android の View の RangeSlider = `slider id=…`(値なし)の下につまみが2つ)。値か範囲を持つものはそのまま
        if element.type == "slider", element.value != nil || element.range != nil { return .target(element) }
        // スライダーの直下のラベルは、そのスライダーの名前(Android の Compose の範囲スライダーは、つまみの説明を子ノードに出す)。
        // 枠で探すと、近いつまみの中心も入って曖昧になる
        if element.type == "staticText", let owner = LocatorResolver.keptAncestors(of: element, in: elements)?.first,
           owner.type == "slider", owner.value != nil || owner.range != nil {
            return .target(owner)
        }
        // 子孫は `>>` の解決と同じ集合(`scopeDescendants`)で数える = 提案する `#id >> .slider[n]` の n が同じ並びを指す
        var inner = LocatorResolver.scopeDescendants(of: element, in: elements).filter { $0.type == "slider" }
        var descendants = true
        if inner.isEmpty { inner = sliders(inside: element.frame, in: elements).filter { $0.ref != element.ref }; descendants = false }
        if inner.count > 1 { return .ambiguous(count: inner.count, sliders: inner, areDescendants: descendants) }
        // slider 型の入れ物は、中の唯一のつまみが値か範囲を持つときだけつまみへ寄せる(Material 1.13 の Android = 本体の
        // ラベルは名前で値ではない。本体のラベルを値に読むと、置けた値が「保たれなかった」になる)。中が値を持たなければ本体
        if element.type == "slider" {
            if let thumb = inner.first, thumb.value != nil || thumb.range != nil { return .target(thumb) }
            return .target(element)
        }
        return .target(inner.first ?? element)
    }

    /// 中心が `area` の中にある slider 型の要素
    public static func sliders(inside area: FTRect, in elements: [ElementInfo]) -> [ElementInfo] {
        elements.filter {
            $0.type == "slider" && area.x <= $0.frame.centerX && $0.frame.centerX <= area.x + area.width
                && area.y <= $0.frame.centerY && $0.frame.centerY <= area.y + area.height
        }
    }

    /// **Android の木でスライダーと読める要素**: slider 型(SeekBar)か範囲(RangeInfo)を持つ。ブリッジの `isSliderLike` は
    /// SET_PROGRESS だけを持つノードも数えるが、木はその action を運ばない = それだけの形はここで見えない(5 SUT の Android では
    /// スライダーは全部 slider 型 = View・CMP・RN は range も付く・Flutter は入れ物の中の slider)
    public static func isAndroidSliderLike(_ element: ElementInfo) -> Bool {
        element.type == "slider" || element.range != nil
    }

    /// Android で、撃つ前に「スライダーが無い」と言えるか(純粋)。`element` = 指した要素・`target` = `resolve` の結果。
    /// 指した要素・その中心を含む要素・中心が指した枠の中にある要素のどれもスライダーと読めないとき true。
    /// ブリッジは同じ形を「古い参照」で断り、ホストは撮り直して waitSeconds の間撃ち直していた(従っても同じ)
    public static func androidHasNoSlider(element: ElementInfo, target: ElementInfo, in elements: [ElementInfo]) -> Bool {
        if isAndroidSliderLike(target) || isAndroidSliderLike(element) { return false }
        let area = element.frame
        return !elements.contains { candidate in
            guard isAndroidSliderLike(candidate) else { return false }
            let f = candidate.frame
            let centreInside = area.x <= f.centerX && f.centerX <= area.x + area.width
                && area.y <= f.centerY && f.centerY <= area.y + area.height
            let holdsCentre = f.x <= area.centerX && area.centerX <= f.x + f.width
                && f.y <= area.centerY && area.centerY <= f.y + f.height
            return centreInside || holdsCentre
        }
    }

    /// iOS で、撃つ前に「スライダーでない」と言えるか(純粋)。`target` = `resolve` の結果。**スライダーでないと肯定的に言える型だけ**
    /// (スイッチ・文字入力)で断る。型が slider でないことは根拠にしない —— CMP・RN の iOS のスライダーは `other` で出て
    /// 帯の上のタップで合わせる(E2E の5 SUT。docs/framework-differences.md)。書き損じたセレクタのスイッチへ帯のタップを撃つと、
    /// "0"/"1" が数として読めて成功に見える
    public static let iosNonSliderTypes: Set<String> = ["switch", "toggle", "textField", "secureTextField", "searchField", "textView"]

    public static func iosHasNoSlider(target: ElementInfo) -> Bool {
        iosNonSliderTypes.contains(target.type)
    }

    /// 木の範囲(`"0-100"`・負の端は `"-10-10"`)の両端。読めなければ nil
    public static func range(of target: ElementInfo) -> (lower: Double, upper: Double)? {
        guard let text = target.range,
              let match = text.wholeMatch(of: /(-?[0-9]+(?:\.[0-9]+)?)-(-?[0-9]+(?:\.[0-9]+)?)/),
              let lower = Double(match.1), let upper = Double(match.2) else { return nil }
        return (min(lower, upper), max(lower, upper))
    }

    /// 撃つ前に断る文(木の範囲の外)。範囲を読めない・中なら nil。Android は範囲の外を端へ丸めて動かしてから送りで止まっていた
    public static func outOfRangeRefusal(_ target: ElementInfo, wanted: Double) -> String? {
        guard let bounds = range(of: target), wanted < bounds.lower || wanted > bounds.upper else { return nil }
        return "\(SliderValueLoop.format(wanted)) is outside what the slider reaches (\(SliderValueLoop.format(bounds.lower))"
            + " to \(SliderValueLoop.format(bounds.upper)), from its range in the tree), so nothing was moved"
    }

    /// 木で読める今の値。Flutter の Android はスライダーの値をラベルに出す(value は空)
    public static func currentValue(_ target: ElementInfo) -> String? {
        target.value ?? (target.type == "slider" ? target.label : nil)
    }
}

/// **どのブリッジもアクセシビリティ・XCTest の操作で動かせなかったスライダーを、帯の上のタップで合わせる**(DSL の実行器と
/// MCP が共有)。タップした位置へ値が飛ぶ作り(Material の SeekBar・Compose・Flutter・タッチだけで値を決める自前の View)で効く。
/// つまみを引かないと動かない UISlider は値が変わらず、`SliderValueLoop.byPosition` が範囲の外か「間の値が無い」で止まる。
/// 値は撃つたびに木を撮り直して読む(同じ id の要素、id が無ければ `area` の中のスライダーちょうど1つ)
public enum SliderTapPosition {
    /// `current` = 撃つ前に木で読めた値。**読めなければ1回も撃たずに断る**(タップの結果を確かめられない。iOS の XCUITest の木の
    /// Flutter のスライダーは値を出さず、確かめる前に端を叩いて 0 へ動かした = 実測)
    /// `tap` = 座標のタップの送り方(既定値を置かない: DSL は in-app の断りを XCUITest へ回す = `StepExecutor.tapPoint`)
    public static func set(driver: AppDriver, frame: FTRect, area: FTRect, identifier: String?, current: String?,
                           wanted: Double, tap: (_ x: Double, _ y: Double) async throws -> Void) async throws -> SliderValueOutcome {
        guard let current, SliderValueMatch.number(current) != nil else {
            throw SliderValueLoop.Failure.stopped(lastValue: current, wanted: wanted,
                                                  reason: "the slider's value is not in the tree, so tapping along it could not be"
                                                    + " checked; nothing was tapped")
        }
        if SliderValueMatch.matches(current: current, wanted: wanted) { return SliderValueOutcome(value: current, steps: 0) }
        guard frame.width > 0 else {
            throw SliderValueLoop.Failure.stopped(lastValue: current, wanted: wanted, reason: "the slider has no width to tap along")
        }
        // 端のちょうどの点は要素の外と読まれうるので、幅の 1 単位(pt / px)だけ内側を撃つ
        let inset = min(1, frame.width / 2)
        let y = frame.y + frame.height / 2
        return try await SliderValueLoop.byPosition(start: nil, wanted: wanted, resolution: 1 / frame.width) { position in
            let x = min(max(frame.x + position * frame.width, frame.x + inset), frame.x + frame.width - inset)
            try await tap(x, y)
            let tree = driver.supportsCacheBypass ? try await driver.snapshot(bypassingCache: true) : try await driver.snapshot()
            return readValue(identifier: identifier, area: area, in: tree.elements)
        }
    }

    /// 帯のタップの直後の値(`reported`)が、画面が落ち着いた後の木 `settled` でも保たれているか。保たれていれば nil・
    /// そうでなければ失敗の文。タップの間に中身がスクロールするとタップがスライダーの操作にならず、直後の読み返しだけが
    /// 一瞬 `wanted` を示して後で戻る(RN の ScrollView 内で実測)。`tappedFrame` = タップ前の枠(動いたかの比較元)
    /// `operation` = 値を置いた操作の呼び名(帯のタップは "tap"・`/sliderSet` の直接の置きは "set")
    public static func heldFailure(reported: SliderValueOutcome, tappedFrame: FTRect, area: FTRect, identifier: String?,
                                   wanted: Double, settled: [ElementInfo], operation: String = "tap") -> String? {
        heldFailure(reported: reported, tappedFrame: tappedFrame, slider: findSlider(identifier: identifier, area: area, in: settled),
                    wanted: wanted, operation: operation)
    }

    private static func heldFailure(reported: SliderValueOutcome, tappedFrame: FTRect, slider: ElementInfo?,
                                    wanted: Double, operation: String) -> String? {
        let now = slider.flatMap { SliderTarget.currentValue($0) }
        if let now, SliderValueMatch.matches(current: now, wanted: wanted) { return nil }
        var text = "the slider read \"\(reported.value)\" right after the \(operation), but "
            + (now.map { "reads \"\($0)\"" } ?? "its value can no longer be read") + " once the screen settled"
        if let slider {
            let f = slider.frame
            if abs(f.x - tappedFrame.x) > 1 || abs(f.y - tappedFrame.y) > 1 {
                text += "; its frame moved from (\(Int(saturating: tappedFrame.x)),\(Int(saturating: tappedFrame.y))) to (\(Int(saturating: f.x)),\(Int(saturating: f.y)))"
                // 横だけの動きは、値と一緒に動くつまみ(枠がつまみの大きさ)でも出る = スクロールとは言わない
                if abs(f.y - tappedFrame.y) > 1 {
                    text += ", so the content scrolled during the \(operation) and the \(operation) did not set the slider"
                }
            }
        } else {
            text += "; the slider is not in the tree"
        }
        return text
    }

    /// `/sliderSet`(ACTION_SET_PROGRESS)で置いた直後の読みが、落ち着いた後も保たれているか(帯のタップの `heldFailure` と同じ判定を共有)。
    /// アプリが丸めた値・交差を拒んだ値を書き戻すと直後の読みだけ一致して後で変わる(RN の Android の範囲スライダー)。
    /// 待ちは `settleGraceSeconds` だけ待って1回撮り直す(MCP の settle-lite と同じ長さ。アプリが書き戻すまでの時間は未計測 =
    /// それより遅い書き戻しは見逃す = 後続の valueIs が赤にする側)
    public static let settleGraceSeconds: Double = 0.4

    /// `before` = 置く前の木のスライダー。id の無いつまみの隣に別のつまみがあるとき、並びの順で同じつまみを引く
    /// (置いたつまみは元の枠から去り、その枠には隣のつまみだけが残る = 枠で探すと隣の値を読む)
    public static func rereadHeldFailure(driver: AppDriver, reported: SliderValueOutcome, frame: FTRect, area: FTRect,
                                         identifier: String?, wanted: Double,
                                         before: [ElementInfo] = []) async throws -> String? {
        let row = identifier == nil ? thumbRow(at: frame, in: before) : []
        func find(in elements: [ElementInfo]) -> ElementInfo? {
            guard row.count > 1 else {
                return findSlider(identifier: identifier, area: identifier == nil ? frame : area, in: elements)
            }
            // 同じ枠のつまみが2つあれば、どちらを置いたかを木から言えない
            let own = row.indices.filter { row[$0].frame == frame }
            let now = thumbRow(at: frame, in: elements)
            guard own.count == 1, now.count == row.count else { return nil }
            return now[own[0]]
        }
        try await Task.sleep(nanoseconds: UInt64(settleGraceSeconds * 1_000_000_000))
        let tree = driver.supportsCacheBypass ? try await driver.snapshot(bypassingCache: true) : try await driver.snapshot()
        // id が無いときは入れ物の枠(範囲スライダーでは複数のつまみを含む)でなく、置いたスライダー自身の枠で探す。
        // それでも1つに決まらなければ確かめられない = 断らない(「木に無い」と誤って赤にしない)
        // id がある側も同じ: 落ち着いた後の木でそのスライダーを1つに決められなければ確かめられない = 断らない
        guard let first = find(in: tree.elements) else { return nil }
        guard let failure = heldFailure(reported: reported, tappedFrame: frame, slider: first, wanted: wanted,
                                        operation: "set") else { return nil }
        // 置いた値から離れていても、もう1回の読みでさらに動いていれば(再生位置のように動き続けるスライダー)離れた理由が分からない = 断らない。
        // 2回目の読みは離れていた回だけ(保たれた大多数に往復を足さない)。同じ値に落ち着いていた回だけ「保たれなかった」と言う
        try await Task.sleep(nanoseconds: UInt64(settleGraceSeconds * 1_000_000_000))
        let again = driver.supportsCacheBypass ? try await driver.snapshot(bypassingCache: true) : try await driver.snapshot()
        guard let second = find(in: again.elements),
              SliderTarget.currentValue(second) == SliderTarget.currentValue(first) else { return nil }
        return failure
    }

    /// `frame` と同じ高さに並ぶ、値の読めるスライダー(木の順)。値の読めない入れ物は数えない
    private static func thumbRow(at frame: FTRect, in elements: [ElementInfo]) -> [ElementInfo] {
        elements.filter {
            $0.type == "slider" && abs($0.frame.centerY - frame.centerY) <= 1
                && SliderTarget.currentValue($0).flatMap(SliderValueMatch.number) != nil
        }
    }

    static func findSlider(identifier: String?, area: FTRect, in elements: [ElementInfo]) -> ElementInfo? {
        if let identifier, let same = elements.first(where: { $0.identifier == identifier }) {
            if case .target(let target) = SliderTarget.resolve(same, in: elements) { return target }
        }
        let inside = SliderTarget.sliders(inside: area, in: elements)
        // 枠の中に残ったのが値も範囲も無い入れ物だけなら、その中のつまみへ寄せる(つまみが元の枠から去ると入れ物だけが残り、
        // 入れ物の名前を値と読んで「保たれなかった」と赤にした)。つまみが複数なら決められない
        guard inside.count == 1, case .target(let target) = SliderTarget.resolve(inside[0], in: elements) else { return nil }
        return target
    }

    static func readValue(identifier: String?, area: FTRect, in elements: [ElementInfo]) -> String? {
        findSlider(identifier: identifier, area: area, in: elements).flatMap { SliderTarget.currentValue($0) }
    }
}
