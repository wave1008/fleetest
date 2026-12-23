// OrientationCheck.swift
// 画面の縦横が、求めた向きと合っているか

import Foundation

enum OrientationCheck {
    static func screenMatches(_ orientation: FTOrientation, screen: FTRect) -> Bool {
        guard screen.width > 0, screen.height > 0, screen.width != screen.height else { return true }
        return (screen.width > screen.height) == (orientation == .landscape)
    }

    /// 画面の大きさは要求の向きになったのに、要素の枠が回す前の(逆向きの画面の)木と1つも変わっていない = 配置がまだ前の向き
    /// (Flutter の iOS)。新しい画面の外へ出る枠が1つも無ければ言わない(左上に固定の小さい要素だけの画面は回しても枠が変わらない)。
    /// 同じ署名が2回そろうだけの整定はこれを通す。回す前の木が無い・画面が同じ向きなら言えないので false
    static func layoutNotRedone(_ orientation: FTOrientation, before: SnapshotResponse?, after: SnapshotResponse) -> Bool {
        guard let before, !screenMatches(orientation, screen: before.screen),
              screenMatches(orientation, screen: after.screen), !after.elements.isEmpty else { return false }
        return before.elements.map(\.frame) == after.elements.map(\.frame)
            && after.elements.contains {
                $0.frame.x + $0.frame.width > after.screen.x + after.screen.width
                    || $0.frame.y + $0.frame.height > after.screen.y + after.screen.height
            }
    }
}
