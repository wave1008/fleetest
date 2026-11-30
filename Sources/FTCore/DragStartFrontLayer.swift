// 一覧の窓を覆う「一覧の外の手前の層」(シート・ミニプレーヤー等)。**塗り順が本物の木だけ**(PaintOrder.isReal。
// iOS の in-app の UIKit・RN)で言う —— 塗り順の無い木で手前を推測しない(fm-occlusion.md)。
// 実測: E2EY-RN の横向きで、窓 (0,141 874x241) の下側を畳んだシート `slider "Bottom Sheet"`(0,317 874x292)が覆うのに
// 窓から外しておらず、見切れの寄せの始点 (437,345) がシートの上でシートを half に引き、外さずに寄せると行は中心がシートの下のまま「収まった」になった

public enum DragStartFrontLayer {
    /// 窓の幅の大半(この比以上。単位 = 窓の幅に対する比)を覆う層だけを窓から外す(ボタン1つ・FAB のような小さな層で窓を削らない)。
    /// 根拠: 実測したシートは窓の幅の 0.96〜1.0(E2EY-iOS の半分のシート 386/402・E2EY-RN の横向きの畳んだシート 874/874)で、
    /// 小さな層はその半分にも届かない = 間に余裕を取った値で、測って詰めた値ではない。
    /// 尽きたとき(窓の 90% 未満の幅の層。iPad の formSheet 等)は窓から外さない = 直しの前と同じく始点がその層に乗りうる(注記は出ない)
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
