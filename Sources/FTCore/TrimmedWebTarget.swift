// 枠の縁で見えている部分へ詰めた Web の要素(`ElementInfo.untrimmedFrame`)を、探索の見切れの判定だけが元の枠で見るための純粋判定。
// 詰めた枠は送れる枠の縁に接するだけなので、`isClippedByViewport` はそのままでは見切れと読まない

import Foundation

enum TrimmedWebTarget {

    /// 見切れの判定に使う要素(探索の軸だけ元の枠へ戻した写し)。nil = 今の枠のまま扱う(見つかったにする)。
    /// - 直交する軸は詰めた枠のまま: 縦の探索の送りでは横の棚のカードを出せない
    /// - **対象を包む、その軸へ送れる枠が、必要な向きへまだ送れると申告しているときだけ**返す。端に着いた棚・指で送れない枠
    ///   (`overflow: hidden`)の中は、送っても全体は出ない
    static func searchSubject(_ element: ElementInfo, searching finger: FTSwipeDirection,
                              viewport: FTRect, in elements: [ElementInfo]) -> ElementInfo? {
        guard let whole = element.untrimmedFrame, !TapTargetGeometry.isClippedByViewport(element, screen: viewport) else { return nil }
        let vertical = finger == .up || finger == .down
        var subject = element
        if vertical {
            subject.frame.y = whole.y; subject.frame.height = whole.height
        } else {
            subject.frame.x = whole.x; subject.frame.width = whole.width
        }
        guard TapTargetGeometry.isClippedByViewport(subject, screen: viewport),
              let actions = holderActions(of: element, vertical: vertical, in: elements) else { return nil }
        let back = ScrollRecoveryGeometry.recoveryDirection(for: subject, container: viewport, searching: finger)
        return ScrollActionAvailability.atEdge(scrollActions: actions, forSwipe: back) ? nil : subject
    }

    /// 対象を包む枠のうち、その軸へ送れると申告した最も内側の枠の、その軸の向きだけの申告。
    /// 汎用の forward / backward は除く(縦だけに送れる枠も持つので、横へ送れると読んでしまう)
    private static func holderActions(of element: ElementInfo, vertical: Bool, in elements: [ElementInfo]) -> [String]? {
        guard var index = elements.firstIndex(where: { $0.ref == element.ref }) else { return nil }
        var inner = element
        while let holder = ContainerGeometry.nearestScrollableAncestor(of: inner, at: index, in: elements),
              let at = elements.firstIndex(where: { $0.ref == holder.ref }) {
            if ScrollActionsAxis.declares(holder.scrollActions, vertical: vertical) {
                let onAxis: Set<String> = vertical ? ["up", "down"] : ["left", "right"]
                return holder.scrollActions?.filter(onAxis.contains)
            }
            (inner, index) = (holder, at)
        }
        return nil
    }
}
