// 探索の終端の空打ちの後に、見つけた行が探索の向きへ流れて容器の縁で切られたまま止まった形の戻し量(リプレイ: Scripts/replay-cases/settle-drift-under-band.json)。
// 判定は純粋関数(呼び手は `StepExecutor.settleAfterFind`)。

public enum SettleDriftClip {
    /// 木の枠の小数の丸め(pt/px)。これ以下の高さの差・縁の差は切られたと数えない
    static let roundingTolerance = 1.0

    /// 戻す送りの量(符号は `dragGesture` の規約: + = 指を上)。nil = この形ではない。
    /// 条件(縦の探索だけ): 見つけた枠(`found`)より止まった枠(`settled`)の高さが縮み、見えている縁も探索の向きへ動き、縮んだのが
    /// 流れた側の縁(指が上 = 中身が上へ流れた = 上端)。その場で縮んだ行(伸縮する一覧)は見えている縁が動かないので外れる。
    /// 量は流れた分 = 見つけた位置へ戻す(見つけた時点では丸ごと見えていた位置)。
    /// 実測(SE3 実機・xcuitest・E2EX-CMP のホーム): 見つけた `0,144 375x56` → 空打ちの後の1周で流れて `0,60 375x39`
    /// (上の見出しの帯の下に潜り、押しても何も起きない)= 10 回中 6 回
    /// `ownTravel` = 空打ち自身の探索軸上の移動量。流れた量がこれ以下なら戻さない(空打ちの送りだけで縁に掛かった行。
    /// 指を逆へ動かすと隠れるバーを戻す = keptFlowingAfterEmptyDrag の doc)。実測の流れ 84〜138 に対し縦に抜く空打ちは 32(横へ抜く空打ちは 0)。
    /// `found` は丸ごと見えていた枠の前提(見つけた時点で切れていた行は戻しが足りず、2回目は戻さないのでそのまま押す)
    /// `textLost`(`textLost(found:in:settled:in:)`)= 行の枠は縮まずに申告されたまま、中の文字だけが潰れた・消えた。
    /// その場合は枠が縮まなくても切られたと数える(剛体に流れたので量は枠の差そのもの)。実測(SE3 実機・xcuitest・E2EX-CMP のホーム):
    /// `0,158.5` → `0,-5 375x56`(文字の子もラベルも消えた。20 回中 2 回 → 直した後 10/10 緑・MCP 0/30)。帯は木に載らない。
    /// 戻しても届かない形: 伸縮するヘッダ(Material3 の LargeTopAppBar)は戻しのドラッグでヘッダが広がり、戻した行が再び帯の裏に入る(OI-558)
    public static func backJump(found: FTRect, settled: FTRect, finger: FTSwipeDirection, ownTravel: Double,
                                textLost: Bool) -> Double? {
        let shrank = found.height - settled.height > roundingTolerance
        guard shrank || (textLost && settled.height <= found.height + roundingTolerance) else { return nil }
        switch finger {
        case .up:
            // 中身は上へ流れた: 下端は剛体として動き、上端が切られた。見えている上端そのものも上へ動いた
            // (その場で下から縮んだ行 = 伸縮する一覧を流れたと読まない)
            let unclippedTop = settled.y + settled.height - found.height
            guard settled.y < found.y - roundingTolerance, found.y - unclippedTop > ownTravel else { return nil }
            return -(found.y - unclippedTop)
        case .down:
            let unclippedBottom = settled.y + found.height
            guard settled.y + settled.height > found.y + found.height + roundingTolerance,
                  unclippedBottom - (found.y + found.height) > ownTravel else { return nil }
            return unclippedBottom - (found.y + found.height)
        case .left, .right:
            return nil
        }
    }

    /// 見つけた時点の行は文字の子が床(`TapTargetGeometry.minimumVisibleTapExtent`)以上の高さで見えていて、止まった後の行には
    /// 床以上の文字の子が1つも無い(潰れた・木から消えた)。見つけた時点で文字の子が無い行は材料が無いので false(言えない側)。
    /// `scale` = 木の単位への換算(`AppDriver.pointScale`。床は pt なので Android の px の木では掛ける)
    public static func textLost(found: ElementInfo, in foundElements: [ElementInfo],
                                settled: ElementInfo, in settledElements: [ElementInfo], scale: Double) -> Bool {
        let floor = TapTargetGeometry.minimumVisibleTapExtent * scale
        return tallestText(in: found, of: foundElements) >= floor && tallestText(in: settled, of: settledElements) < floor
    }

    private static func tallestText(in row: ElementInfo, of elements: [ElementInfo]) -> Double {
        LocatorResolver.descendants(of: row, in: elements)
            .filter { !FlowMatchMode.normalizeInvisibleCharacters($0.label ?? "").isEmpty }
            .map(\.frame.height).max() ?? 0
    }
}
