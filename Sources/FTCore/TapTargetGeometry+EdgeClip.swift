// 容器の縁での見切れの向き・形(探索の寄せと撃つ前の判定が共有する)

extension TapTargetGeometry {
    /// 探索軸の片方の縁だけで見切れているときの戻す向き(指の向き)。両縁・見切れなしは nil
    public static func clippedEdgeRecoveryDirection(for frame: FTRect, container: FTRect, vertical: Bool) -> FTSwipeDirection? {
        let t = clipTolerance
        let start = vertical ? frame.y < container.y - t : frame.x < container.x - t
        let end = vertical ? frame.y + frame.height > container.y + container.height + t
                           : frame.x + frame.width > container.x + container.width + t
        if start == end { return nil }
        if vertical { return start ? .down : .up }
        return start ? .right : .left
    }

    /// 探索軸では容器に収まり、**探索軸と直交する向きだけ**で見切れていて、その向きの中心は容器の中か(縦の一覧の中の横の棚の右端で
    /// はみ出したカード)。探索軸の送りではこの見切れは直らない(寄せの向きが決まらず探索の向きへ落ち、行き過ぎと戻りを往復した =
    /// E2EY-RN の入れ子スクロール `#card_4_02`)。中心が直交する向きの外なら false(撃つと容器の外 = 従来どおり見切れとして扱う)
    public static func isClippedOnlyAcrossSearchAxis(_ frame: FTRect, container: FTRect, vertical: Bool) -> Bool {
        let t = clipTolerance
        // 直交する向きで容器より大きい要素は見切れと数えない(`isClippedByViewport` と同じ)
        guard frame.width > 0, frame.height > 0,
              vertical ? frame.width <= container.width : frame.height <= container.height else { return false }
        let alongInside = vertical
            ? frame.y >= container.y - t && frame.y + frame.height <= container.y + container.height + t
            : frame.x >= container.x - t && frame.x + frame.width <= container.x + container.width + t
        guard alongInside else { return false }
        let centre = vertical ? frame.centerX : frame.centerY
        let lo = vertical ? container.x : container.y
        let hi = lo + (vertical ? container.width : container.height)
        guard centre >= lo, centre <= hi else { return false }
        return vertical
            ? frame.x < container.x - t || frame.x + frame.width > container.x + container.width + t
            : frame.y < container.y - t || frame.y + frame.height > container.y + container.height + t
    }

    /// 探索軸で中心が容器の中にあり、片方の縁だけで見切れているか(`clippedEdgeRecoveryDirection` が向きを返す形)
    public static func isClippedAtOneEdgeWithCentreInside(_ frame: FTRect, container: FTRect, vertical: Bool) -> Bool {
        let centre = vertical ? frame.centerY : frame.centerX
        let lo = vertical ? container.y : container.x
        let hi = lo + (vertical ? container.height : container.width)
        guard centre >= lo, centre <= hi else { return false }
        return clippedEdgeRecoveryDirection(for: frame, container: container, vertical: vertical) != nil
    }
}
