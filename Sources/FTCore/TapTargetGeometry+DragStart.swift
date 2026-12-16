import Foundation

// 寄せ・探索の遅いドラッグの始点を押せる要素から外す判定
extension TapTargetGeometry {
    /// 縦ドラッグの始点 y が**押せる要素(ボタン・行・入力欄)の上に乗るなら、要素と要素の隙間へずらす**(距離・向きは保つ)。
    /// 押せる要素の上から始めたドラッグは、スクロールが引き取らずにその要素の押下になることがある(RN の iOS の横向き:
    /// 寄せのドラッグが隣の行を押して遷移した)。ずらす先は `area` の中で終点も収まる範囲、元の始点に最も近い隙間。
    /// **隙間が無ければ元の y**(行が隙間なく並ぶ一覧では今までどおり撃つ。寄せを止めると Compose の bringIntoView で隣の行が反応する)。
    /// 容器ほどの大きさの押せる要素(一覧全体が1つの clickable)は避ける対象にしない(避けると置き場が無くなる)
    /// `reach` = 要素の左右にこの幅を足した範囲も「乗っている」とみなす(横に並んだボタンの隙間の始点は、どちらのボタンの押下にもなる。
    /// 再生ケース oi631)。0 = 枠の中だけ
    /// `slop` = 要素の枠の上下にこの幅を足した範囲(**枠の外だが押下を拾われる帯**)も避ける。枠から離れた先の候補を先に探し、
    /// 無ければ従来の枠だけの候補へ戻す(隙間の狭い並びでは今までどおり)。0 = 従来
    public static func dragStartOffPressables(fromY: Double, x: Double, distance: Double, fingerUp: Bool,
                                              area: FTRect, elements: [ElementInfo], reach: Double = 0,
                                              slop: Double = 0) -> Double {
        let pressables = pressableFrames(x: x, area: area, elements: elements, reach: reach)
        func onPressable(_ y: Double, pad: Double) -> Bool { pressables.contains { y >= $0.y - pad && y <= $0.y + $0.height + pad } }
        guard onPressable(fromY, pad: slop) else { return fromY }
        let low = fingerUp ? area.y + distance : area.y + dragStartEdgeClearance
        let high = fingerUp ? area.y + area.height - dragStartEdgeClearance : area.y + area.height - distance
        guard low <= high else { return fromY }
        func nearest(pad: Double) -> Double? {
            let gap: Double = dragStartEdgeClearance + pad
            var candidates: [Double] = []
            for frame in pressables {
                let above: Double = frame.y - gap
                let below: Double = frame.y + frame.height + gap
                candidates.append(above)
                candidates.append(below)
            }
            let usable: [Double] = candidates.filter { (y: Double) -> Bool in y >= low && y <= high && !onPressable(y, pad: pad) }
            return usable.min { (a: Double, b: Double) -> Bool in abs(a - fromY) < abs(b - fromY) }
        }
        if slop > 0, let wide = nearest(pad: slop) { return wide }
        // 枠の中(従来の判定)にいないなら帯の中だけ: 動かせる先が無いので元の y(呼び手は `dragStartIsBesidePressable` で断れる)
        guard onPressable(fromY, pad: 0) else { return fromY }
        return nearest(pad: 0) ?? fromY
    }
    /// 始点 (x, y) が押せる要素の**枠の外・左右 `reach` 以内**(ボタンどうしの隙間)に乗っているか。避けた後もそうなら、置き場が無いまま
    /// 隣のボタンの押下にしうる(呼び手は撃たずに別の経路へ回す)。**枠の中は含めない** —— 隙間なく並ぶ一覧の行の上は従来どおり撃つ
    /// (`dragStartOffPressables` の doc。寄せを止めると Compose の bringIntoView で隣の行が反応する)。
    /// **枠の上下の帯(`dragStartPressableSlopPt`)は含めない** —— 含めると、行が 12pt 未満の隙間で並ぶ一覧(E2E-iOS のホーム・
    /// RN の高さの揃わないグリッド)で隙間へ置いた始点まで「脇」になり、見切れた行の寄せを全部断った(回帰 4 件で観測)
    public static func dragStartIsBesidePressable(y: Double, x: Double, area: FTRect, elements: [ElementInfo], reach: Double) -> Bool {
        let frames = pressableFrames(x: x, area: area, elements: elements, reach: reach)
        let near = frames.filter { y >= $0.y && y <= $0.y + $0.height }
        guard !near.isEmpty else { return false }
        return !near.contains { x >= $0.x && x <= $0.x + $0.width }
    }

    /// 始点が押せる要素の上か左右 `reach` の脇(縦の帯の中)にあるか。避ける処理を通っていない始点(ずらし直した始点)を撃つ前の確かめ
    public static func dragStartTouchesPressable(y: Double, x: Double, area: FTRect, elements: [ElementInfo], reach: Double) -> Bool {
        pressableFrames(x: x, area: area, elements: elements, reach: reach).contains { y >= $0.y && y <= $0.y + $0.height }
    }

    private static func pressableFrames(x: Double, area: FTRect, elements: [ElementInfo], reach: Double) -> [FTRect] {
        elements.filter {
            (interactiveTypes.contains($0.type) || TypeReadback.isTextInput($0))
                && $0.frame.height < area.height * pressableAvoidanceMaxHeightRatio
                && x >= $0.frame.x - reach && x <= $0.frame.x + $0.frame.width + reach
        }.map(\.frame)
    }

    /// 始点の左右に足す幅(pt。Android は px に換算して渡す)。根拠: 観測した隙間 8pt(実機 SE3 横向きの送信と入力クリアの間)を
    /// 両側の押下の判定の遊びごと覆う値。尽きたとき(置き場が無い)は呼び手が撃たずに別の経路へ回す
    public static let dragStartPressableReachPt = 16.0

    /// 始点の上下に足す幅(pt。Android は px に換算して渡す)。根拠: 枠の外 6pt(左へ 4pt)の始点で押下がボタンに拾われた観測
    /// (横向きの E2E-iOS の「入力クリア」で 3/3)の2倍。尽きたとき(帯の外に置き場が無い)は従来の枠だけの避けへ戻り、そのまま撃つ
    /// (断る判定 `dragStartIsBesidePressable` には使わない = その doc)
    public static let dragStartPressableSlopPt = 12.0

    /// 避ける押せる要素の高さの上限(容器の高さに対する比)。これ以上は一覧そのもの(行ではない)とみなす
    static let pressableAvoidanceMaxHeightRatio = 0.5

    /// 始点を欄の縁・領域の縁から離す量(pt / Android は px)。縁ちょうどは丸めで欄に乗りうる
    static let dragStartEdgeClearance = 4.0
}
