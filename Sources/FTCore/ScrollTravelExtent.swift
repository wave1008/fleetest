// 探索の記録(`moved N of M`)の M(払う軸の長さ)を何で量るか。表示専用 —— 端・飛び越し・払いの重みの判定は別に持つ基準で量る。

import Foundation

public enum ScrollTravelExtent {
    /// 払う軸の長さ。`container`(名指し・推定した容器)があればその画面との交わり。無くて、前面の窓(ダイアログ等)が出ていて
    /// 探索が比べる領域(`region`)がその窓の中の一覧なら、その一覧。どれも無ければ画面
    public static func shown(vertical: Bool, container: FTRect?, window: FTRect?, region: FTRect?, screen: FTRect) -> Double {
        func length(_ rect: FTRect) -> Double { vertical ? rect.height : rect.width }
        if let container, let clipped = ScrollGeometry.intersection(container, screen) { return length(clipped) }
        if let window, let region, window.contains(region), let clipped = ScrollGeometry.intersection(region, screen) { return length(clipped) }
        return length(screen)
    }
}
