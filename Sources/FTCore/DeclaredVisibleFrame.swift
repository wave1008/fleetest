// DeclaredVisibleFrame.swift
// XCUITest ランナーが申告する「祖先に切られた後の見えている部分」(`ElementInfo.visibleFrame`)の読み方。DSL と MCP が共有する。

import Foundation

/// 申告は祖先の枠で切った可視域(XCTest のスナップショットの `visibleFrame` と同じ値。ランナーが木を歩きながら自分で計算する)。画面の縁だけで切られた分は申告しない(ランナーが比べて省く)。
/// 実測(iOS 27.2 Simulator・xcuitest モード): CMP は木に容器が無く全画面の `scrollView` だけになるが、一覧の下端で切られた行は
/// `#nav_chips (0,798 402x48)` → 可視 `0,798 402x42`、横向きのメニューの最下項目 `#opt_fruit_cherry (78,346 280x48)` → `78,346 280x26`。
/// RN・SwiftUI も同じ(容器が木にある形でも一致する)。**塗り順ではない** —— 兄弟の手前の帯(CMP の LargeTopAppBar)の裏の行は全部見えると申告される
public enum DeclaredVisibleFrame {

    /// 申告が要素の枠より小さいと言う一部の可視域(幅・高さとも 0 より大)。申告なし・丸ごと切られた(大きさ 0)は nil
    public static func partial(_ element: ElementInfo) -> FTRect? {
        guard let v = element.visibleFrame, v.width > 0, v.height > 0 else { return nil }
        return v
    }

    /// 申告があり、幅か高さが 0(丸ごと切られた = 描かれていない可能性)。撃つ前に当たり判定を聞くきっかけで、これだけでは断らない
    /// (DSL の `coveredTouchPlan` と MCP の `otherLayerRefTouchRefusal` が共有)
    public static func isEmptyDeclared(_ element: ElementInfo) -> Bool {
        guard let v = element.visibleFrame else { return false }
        return v.width <= 0 || v.height <= 0
    }

    /// **中心を押すしかなくなったときの代わりの矩形**: 中心が申告の可視域の外で、可視域が床(`TapTargetGeometry.minimumVisibleTapExtent` × scale)以上なら可視域。
    /// 呼び手は容器の推測(`visibleTapRect`)・覆いと当たり点の確かめ(DSL の `coveredTouchPlan` / MCP の `coveredRefTouch`)・薄い帯の断りを
    /// **全部通した後、ref で中心を押す直前にだけ**使う。推測や確かめより先に置かない: 申告は兄弟の覆いを数えず、祖先の「枠」で切った形
    /// (切り取らない親からはみ出したバッジも切れて見える)なので、確かめを飛ばす・断る根拠にすると誤る。
    /// 薄い帯・丸ごと切られた(大きさ 0)は nil = 中心を押す(従来どおり)
    public static func lastResortTapRect(for element: ElementInfo, scale: Double) -> FTRect? {
        let floor = TapTargetGeometry.minimumVisibleTapExtent * scale
        guard let v = partial(element), v.width >= floor, v.height >= floor,
              !v.containsClosed(x: element.frame.centerX, y: element.frame.centerY) else { return nil }
        return v
    }
}
