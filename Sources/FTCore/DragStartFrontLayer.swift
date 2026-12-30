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
    /// `systemBottomBand` = viewport の下端に重なるシステムのバーの高さ(Android のナビゲーションバー・下端のジェスチャ帯。無い = 0。
    /// `bottomSystemBand(of:screen:gestureBand:)` で出す)。層の下端がバーの上端まで届いていれば「下端に届く」と数える
    /// (バーは木に出ず、アプリの窓は画面の下端でなくバーの上端で終わる)。既定 0 = 渡さない呼び手は従来どおり
    public static func visibleViewport(_ viewport: FTRect, target: ElementInfo, in elements: [ElementInfo],
                                       paintOrderIsReal: Bool, systemBottomBand: Double = 0) -> FTRect {
        guard paintOrderIsReal else { return viewport }
        let excluded = listContent(of: target, in: elements)
        var top = viewport.y, bottom = viewport.y + viewport.height
        let reachBottom = bottom - max(0, systemBottomBand)
        for e in elements where !excluded.contains(e.ref) && PaintOrder.drawnAbove(e, target)
            && e.frame.width >= viewport.width * bandMinimumWidthRatio
            && e.frame.x <= viewport.x + viewport.width * (1 - bandMinimumWidthRatio) {
            let eTop = e.frame.y, eBottom = e.frame.y + e.frame.height
            if eTop > top, eTop < bottom, eBottom >= reachBottom { bottom = eTop }        // 下端から覆う
            else if eBottom < bottom, eBottom > top, eTop <= top { top = eBottom }    // 上端から覆う
        }
        guard bottom > top else { return viewport }
        return FTRect(x: viewport.x, y: top, width: viewport.width, height: bottom - top)
    }

    /// 縦の払いの指を置く側(指が下 = 枠の上側・指が上 = 下側)で、枠の縁に接して覆う手前の層を `reach` から外した窓。
    /// 外す物が無い・横の払い・塗り順の無い木は nil。反対側は `reach` のまま(指は押した要素に届き続けるので終点は覆われてよい)
    static func startSideReach(_ reach: FTRect, container: FTRect, target: ElementInfo, in elements: [ElementInfo],
                               finger: FTSwipeDirection, paintOrderIsReal: Bool) -> FTRect? {
        guard paintOrderIsReal, finger == .up || finger == .down,
              let area = ScrollGeometry.intersection(container, reach) else { return nil }
        let clear = visibleViewport(area, target: target, in: elements, paintOrderIsReal: true)
        let reachBottom = reach.y + reach.height, clearBottom = clear.y + clear.height
        if finger == .down {
            guard clear.y > area.y else { return nil }
            return FTRect(x: reach.x, y: clear.y, width: reach.width, height: reachBottom - clear.y)
        }
        guard clearBottom < area.y + area.height else { return nil }
        return FTRect(x: reach.x, y: reach.y, width: reach.width, height: clearBottom - reach.y)
    }

    /// `viewport` の下端に重なる Android の下端のシステムバー(ナビゲーションバー・ジェスチャ帯)の高さの上限。iOS・viewport の下端が
    /// バーより上(容器で切られた窓・キーボードの上)は 0。実際の帯の高さは driver への問い合わせ(async)なので、同期の判定には
    /// 帯の高さの上限の見積り(`BottomGestureBandTap.maxBandHeightPx`。ジェスチャナビの帯も 3 ボタンのバーもこれ以下)を使う
    /// = 同じ判定を2つ持たない。層が窓の幅の大半を覆い、かつ画面の下端から見積り以内で終わる形だけが「届く」に変わる
    public static func bottomSystemBand(of viewport: FTRect, screen: FTRect, isAndroid: Bool, pointScale: Double) -> Double {
        guard isAndroid else { return 0 }
        let screenBottom = screen.y + screen.height
        let viewportBottom = viewport.y + viewport.height
        let barTop = screenBottom - BottomGestureBandTap.maxBandHeightPx(pointScale: pointScale)
        guard viewportBottom > barTop else { return 0 }
        return viewportBottom - barTop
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
