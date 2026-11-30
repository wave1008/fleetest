// 一覧の窓を覆う「一覧の外の手前の層」(シート・ミニプレーヤー等)。**塗り順が本物の木だけ**(PaintOrder.isReal。
// iOS の in-app の UIKit・RN)で言う —— 塗り順の無い木で手前を推測しない(fm-occlusion.md)。
// 実測: E2EY-RN の横向きで、窓 (0,141 874x241) の下側を畳んだシート `slider "Bottom Sheet"`(0,317 874x292)が覆うのに
// 窓から外しておらず、見切れの寄せの始点 (437,345) がシートの上でシートを half に引き、外さずに寄せると行は中心がシートの下のまま「収まった」になった

public enum DragStartFrontLayer {
    /// 窓の幅の大半(この比以上)を覆う層だけを窓から外す(ボタン1つ・FAB のような小さな層で窓を削らない)
    static let bandMinimumWidthRatio = 0.9

    /// `viewport` から、上端か下端に接して幅の大半を覆う手前の層を外した残り(キーボードを外すのと同じ扱い)。
    /// 層が無い・塗り順の無い木は `viewport` のまま。外すと何も残らないときも `viewport` のまま(窓を消さない)
    public static func visibleViewport(_ viewport: FTRect, target: ElementInfo, in elements: [ElementInfo],
                                       paintOrderIsReal: Bool) -> FTRect {
        guard paintOrderIsReal else { return viewport }
        let excluded = listContent(of: target, in: elements)
        var top = viewport.y, bottom = viewport.y + viewport.height
        for e in elements where !excluded.contains(e.ref) && PaintOrder.drawnAbove(e, target)
            && e.frame.width >= viewport.width * bandMinimumWidthRatio
            && e.frame.x <= viewport.x + viewport.width * (1 - bandMinimumWidthRatio) {
            let eTop = e.frame.y, eBottom = e.frame.y + e.frame.height
            if eTop > top, eTop < bottom, eBottom >= bottom { bottom = eTop }        // 下端から覆う
            else if eBottom < bottom, eBottom > top, eTop <= top { top = eBottom }    // 上端から覆う
        }
        guard bottom > top else { return viewport }
        return FTRect(x: viewport.x, y: top, width: viewport.width, height: bottom - top)
    }

    /// 対象の祖先・子孫と、対象を含む一番近いスクロール容器の中身(同じ一覧の行は塗り順では後ろの行が手前に来る)
    static func listContent(of target: ElementInfo, in elements: [ElementInfo]) -> Set<Int> {
        var excluded = TapTargetGeometry.lineage(of: target, in: elements, paintOrderIsReal: true)
        if let scroller = TapTargetGeometry.ancestors(of: target, in: elements, paintOrderIsReal: true)
            .first(where: { $0.scrollable == true }) {
            excluded.insert(scroller.ref)
            excluded.formUnion(LocatorResolver.scopeDescendants(of: scroller, in: elements).map(\.ref))
        }
        return excluded
    }
}
