extension TapTargetGeometry {
    /// **容器の縁のすぐ外(隙間が対象自身の高さ未満)で容器に収まる対象を、縁の内側へ入れる最小の送り**(`straddleJump` と同じ量)。
    /// 該当しなければ nil(呼び手 `ScrollRecoveryGeometry.recoveryJump` は容器の 40% 位置への寄せへ進む)。
    /// 40% 位置への寄せは遠い残像のためで、縁の外へ 2pt 出ただけの対象にも掛けると、はみ出し 40 に 157 を送り
    /// (容器 94..320・対象 322..360・実測)、直前まで容器に居た要素が上へ外れた。
    /// 隙間 < 自身の高さ = 縁をまたぐ形と同じ幾何(またぎ補正は同じ量を使う)。縁をまたぐ対象(隙間 < 0)は対象外
    public static func nearEdgeJump(for element: ElementInfo, container: FTRect) -> Double? {
        guard element.frame.height <= container.height else { return nil }
        let gapBelow = element.frame.y - (container.y + container.height)
        let gapAbove = container.y - (element.frame.y + element.frame.height)
        let near = 0..<element.frame.height
        guard near.contains(gapBelow) || near.contains(gapAbove) else { return nil }
        return straddleJump(for: element, container: container)
    }
}
