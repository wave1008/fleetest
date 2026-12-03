import Foundation

/// 空打ち(スクロール探索終端の極小ドラッグ)の始点・終点の幾何判定。
public enum EmptyDragGeometry {
    /// 始点と終点が**同じ押せる要素(操作可能型)の中**に収まるか。Compose はそれをクリックとして受け、
    /// 全幅の行の中で始まって終わる空打ちが行を押す(隠れるバーの画面で、失敗文が「何も押していない」と言う裏で行が押された)。
    /// 押せるかは木の型(`BridgeSnapshotThinning.operableTypes`)だけで言う = 木に現れない押せる要素は見分けられない
    /// (その場合は false = 従来どおり撃つ)。スクロール容器(`scrollable == true`)はスクロールとして受けるので数えない。
    /// **探索の軸に沿ってタッチの遊び以上(`alongAxisMinTravel`)動く空打ちは数えない** —— 容器がスクロールとして取りクリックにならない
    /// (E2EX-CMP のホームで実測: 10〜60pt は行の中で離してもスクロール)。撃たないと容器が次の1タッチを吸い、直後のタップが黙って空振りした
    /// (E2EX-CMP の xcuitest: `tap("#nav_dialogs", scroll: .down)` の縦 22pt の空打ちを止めて遷移しなかった)
    public static func endsInSamePressable(from: (x: Double, y: Double), to: (x: Double, y: Double), vertical: Bool,
                                           alongAxisMinTravel: Double, in elements: [ElementInfo]) -> Bool {
        guard abs(vertical ? to.y - from.y : to.x - from.x) < alongAxisMinTravel else { return false }
        return elements.contains { element in
            BridgeSnapshotThinning.operableTypes.contains(element.type)
                && element.scrollable != true
                && element.frame.containsClosed(x: from.x, y: from.y)
                && element.frame.containsClosed(x: to.x, y: to.y)
        }
    }
}
