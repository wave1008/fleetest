// OS のメニュー(UIKit の UIMenu = 長押しメニュー・Menu・Picker(.menu))を開いたままの枠なしの払い。XCUITest の木だけ(in-app は `modalScope` で見る)。
// 実測(iPhone 18 Pro・E2EX-iOS): 項目の上で指を離すとその項目が選ばれ、メニューの外から払い始めるとメニューが閉じる。
// 項目の上から始めて外で離すと、短いメニューは何も起きずに残り、画面より長いメニューは送れる = 始点と離す点だけを移し、断らない

import Foundation

enum PopupMenuSwipe {
    /// 開いたメニューの項目が占める範囲(画面で切る)と、項目1つの高さ。メニューの形でなければ nil。
    /// 形 = 申告が無い・木の先頭が画面より幅の狭い送れる `collectionView` で、キーボードの部品を除く全要素がその左右の幅に収まり、
    /// 容器と同じ幅の押せる項目がある(裏の要素は木から外れる)。**容器の高さは使わない** = 項目が3つでも画面の高さで申告される
    static func rows(in snapshot: SnapshotResponse) -> (area: FTRect, rowHeight: Double)? {
        let screen = snapshot.screen, tol = SheetScrim.edgeTolerance
        guard snapshot.modalScope == nil else { return nil }
        let keyboardTop = snapshot.keyboardFrame?.y ?? .infinity
        let elements = snapshot.elements.filter { $0.frame.width > 0 && $0.frame.height > 0 }
        guard let menu = elements.first, ElementInfo.normalizedType(menu.type) == ElementInfo.normalizedType("collectionView"),
              menu.scrollable == true, menu.frame.width < screen.width - 2 * tol else { return nil }
        let f = menu.frame
        var area: FTRect?, rowHeight = 0.0
        for e in elements.dropFirst() {
            let g = e.frame
            guard g.x >= f.x - tol, g.x + g.width <= f.x + f.width + tol else {
                if g.y >= keyboardTop - tol { continue }
                return nil
            }
            guard SheetScrim.isPressable(e), abs(g.width - f.width) <= tol, g.y < keyboardTop else { continue }
            rowHeight = max(rowHeight, g.height)
            if let a = area {
                let top = min(a.y, g.y)
                area = FTRect(x: f.x, y: top, width: f.width, height: max(a.y + a.height, g.y + g.height) - top)
            } else {
                area = g
            }
        }
        guard let area, let shown = ScrollGeometry.intersection(area, screen) else { return nil }
        return (shown, rowHeight)
    }

    /// 画面全体の払い `full` を、項目の上から始めてメニューの外で離す軌跡へ移す。まっすぐ払うと項目の上で離すことになる回は、離す点を
    /// メニューの脇(左右の広い方の真ん中)へ寄せる。脇も無ければ nil
    static func path(_ full: FTSwipePath, area: FTRect, rowHeight: Double, screen: FTRect, finger: FTSwipeDirection) -> FTSwipePath? {
        let half = min(rowHeight, area.height) / 2
        let x = area.x + area.width / 2
        var y = area.y + area.height / 2
        var to = (x: x, y: full.toY)
        switch finger {
        case .up:
            y = max(area.y + half, min(full.fromY, area.y + area.height - half))
            to.y = min(to.y, y)
        case .down:
            y = min(area.y + area.height - half, max(full.fromY, area.y + half))
            to.y = max(to.y, y)
        case .left, .right:
            to = (full.toX, y)
        }
        if area.containsClosed(x: to.x, y: to.y) {
            let left = area.x - screen.x, right = screen.x + screen.width - area.x - area.width
            guard max(left, right) > SheetScrim.edgeTolerance else { return nil }
            to.x = left > right ? screen.x + left / 2 : area.x + area.width + right / 2
        }
        return FTSwipePath(fromX: x, fromY: y, toX: to.x, toY: to.y)
    }
}
