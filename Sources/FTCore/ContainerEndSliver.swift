// 縦の探索が、容器の進む先の縁で見えている部分に切り詰められた枠を「見つかった」として止めるのを避ける純粋判定。
// Android の木は見切れた要素の枠を見えている部分へ詰めて出すので、枠は容器の縁をはみ出さず、見切れの判定(`isClippedByViewport`)に掛からない。
// 条件は幾何と申告だけ: 枠の進む先の端が容器の端に接している・その容器が進む向きへまだ送れると申告している。兄弟の高さとの比較は使わない。

import Foundation

public enum ContainerEndSliver {
    /// 見つけた `element` を「見つかった」にせず、もう1本送るべきか。
    /// - 縦の探索で、枠の進む先の端が `viewport` の端に接し(`ScrollGeometry.touchesLeadingEdge`)、
    /// - その端を同じ位置で持ち、枠を包む縦に動く容器が、`finger` へまだ送れると申告している(`scrollActions` があり、必要な向きを持つ)。
    /// 申告の無い木(iOS)・容器が特定できない・端と申告した容器は false(従来どおり見つかったにする)。
    /// 容器の端に最後の行が正当に接している形は、容器が端と申告するので発火しない
    public static func shouldKeepSending(element: ElementInfo, viewport: FTRect, in elements: [ElementInfo],
                                         finger: FTSwipeDirection) -> Bool {
        guard finger == .up || finger == .down else { return false }
        guard ScrollGeometry.touchesLeadingEdge(element.frame, viewport: viewport, finger: finger) else { return false }
        let tolerance = 1.0
        func sharesEnd(_ container: FTRect) -> Bool {
            let own = finger == .up ? element.frame.y + element.frame.height : element.frame.y
            let theirs = finger == .up ? container.y + container.height : container.y
            return abs(own - theirs) < tolerance
        }
        let holders = elements.filter { candidate in
            candidate.scrollable == true && candidate.scrollActions != nil
                && candidate.frame != element.frame
                && candidate.frame.contains(element.frame) && sharesEnd(candidate.frame)
                && !ContainerGeometry.runsOtherAxis(candidate, in: elements, vertical: true)
        }
        guard let container = holders.min(by: { $0.frame.width * $0.frame.height < $1.frame.width * $1.frame.height }) else { return false }
        return !ScrollActionAvailability.atEdge(scrollActions: container.scrollActions, forSwipe: finger)
    }

    /// 頼んだ距離のうち対象がこの割合も動かなければ、残りは一覧でなく伸びる見出しに使われたと読む(撃つ距離は頼みの 0.9 倍 =
    /// 端数・遊びの不足では下回らない。実測: 伸びる見出しで 0.24)
    static let shortDragShare = 0.5

    /// 寄せのドラッグの残り(`slowDrag` の符号)。対象が頼んだ距離の `shortDragShare` も動かず、対象を包む容器がまだ送れると申告しているときだけ。
    /// 伸びる見出しは木に面が無いことがあり、対象は木では容器の中に見えても見出しの裏に居る
    static func remainingJump(element: ElementInfo, before: FTRect, jump: Double, viewport: FTRect, in elements: [ElementInfo],
                              finger: FTSwipeDirection, ratio: Double) -> Double? {
        guard finger == .up || finger == .down else { return nil }
        // 縁で詰められた側でない方の端で測る
        let moved = finger == .up ? before.y - element.frame.y
            : (element.frame.y + element.frame.height) - (before.y + before.height)
        guard moved >= 0, moved < abs(jump) * shortDragShare else { return nil }
        let holder = elements.filter {
            $0.scrollable == true && $0.scrollActions != nil && $0.frame != element.frame && $0.frame.contains(element.frame)
                && !ContainerGeometry.runsOtherAxis($0, in: elements, vertical: true)
        }.min { $0.frame.width * $0.frame.height < $1.frame.width * $1.frame.height }
        guard let holder, !ScrollActionAvailability.atEdge(scrollActions: holder.scrollActions, forSwipe: finger) else { return nil }
        let bounded = boundedJump(element: element, viewport: viewport, finger: finger, ratio: ratio)
        let left = min(abs(jump) - moved, abs(bounded))
        return left > 0 ? (jump < 0 ? -left : left) : nil
    }

    /// もう1本を**払いでなく遅いドラッグで送る距離**(`slowDrag` の符号)。領域の `ratio` 倍までで、対象の反対側の縁が `viewport` の外へ出ない分だけ。
    /// 払いは慣性込みで低い領域の1枚分より長く動きうる(横向きの Android: 高さ 442px の領域で 212px 見えていた欄が1本で木から消え、
    /// 「見つからない」になった)。余地の大小で払いと分けない: 余地 230px でも通り越した
    static func boundedJump(element: ElementInfo, viewport: FTRect, finger: FTSwipeDirection, ratio: Double) -> Double {
        let room = finger == .up
            ? element.frame.y - viewport.y
            : (viewport.y + viewport.height) - (element.frame.y + element.frame.height)
        return (finger == .up ? 1.0 : -1.0) * min(max(0, room), viewport.height * ratio)
    }
}
