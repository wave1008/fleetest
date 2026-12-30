// キーボードの上に押し上がったバー(タブ等)の上から払わないための帯の切り詰め。
// 掛けるのは XCUITest の指で送る払いだけ(`StepExecutor.clearingRestingBar`)。木は XCUITest とは限らない: SwiftUI の in-app の木も塗り順が無い。
// 塗り順のある木は `DragStartFrontLayer`

import Foundation

enum KeyboardRestingBar {
    /// バーを避けた払い。`path` = 帯の中の軌跡(nil = 短すぎて送れない)
    struct Cleared {
        let path: FTSwipePath?
        let barHeight: Double
        /// バーの上に残る長さがバー自身より短い。タブは枠の上端より上でも反応し(iPhone 18 Pro の横向き: 枠 93〜155 が y 74 でも替わる)、
        /// 軌跡を縮めても避けきれない = 払う前にキーボードを閉じる
        var leavesNoRoom: Bool { (path?.distance ?? 0) < barHeight }
    }

    /// 払いの始点 `(x, y)` が、送る容器の外の押せる部品の中なら、その部品の手前(上)で終わる帯とその部品の高さ。変えなくてよければ nil。
    /// 容器が分かれば「容器の子孫でも祖先でもない押せる要素」で決める。分からない木(XCUITest の Web のページは送れる要素が載らない)では、
    /// **キーボードのすぐ上に載った、隣と接して画面の幅いっぱいに並ぶ同じ高さの押せる列**だけを数える(本文のボタン・行は数えない)。
    /// 本文の格子の1段がたまたまその位置に来ても、その1本が短くなるだけで別の物は押さない。手前に何が居るかは言わない
    static func bandAbove(startX x: Double, startY y: Double, band: FTRect, container: ElementInfo?, keyboardTop: Double,
                          in snapshot: SnapshotResponse) -> (band: FTRect, barHeight: Double)? {
        let here = snapshot.elements.filter { AmbiguousMatch.isPressable($0) && $0.frame.containsClosed(x: x, y: y) }
        guard !here.isEmpty else { return nil }
        let covers: [ElementInfo]
        if let container {
            let related = TapTargetGeometry.lineage(of: container, in: snapshot.elements)
                .union(LocatorResolver.descendants(of: container, in: snapshot.elements).map(\.ref))
            covers = here.filter { !related.contains($0.ref) }
        } else {
            covers = here.filter { restsOnKeyboard($0, keyboardTop: keyboardTop, in: snapshot) }
        }
        guard let bar = covers.min(by: { $0.frame.y < $1.frame.y })?.frame, case let top = bar.y, top > band.y, top < band.y + band.height else { return nil }
        return (FTRect(x: band.x, y: band.y, width: band.width, height: top - band.y), bar.height)
    }

    private static func restsOnKeyboard(_ element: ElementInfo, keyboardTop: Double, in snapshot: SnapshotResponse) -> Bool {
        let f = element.frame, t = SnapshotDedupe.frameTolerance
        // キーボードとの間にもう1段入る隙間があれば載っていない
        guard f.y + f.height <= keyboardTop + t, keyboardTop - (f.y + f.height) < f.height else { return false }
        let row = snapshot.elements.filter {
            AmbiguousMatch.isPressable($0) && $0.frame.width > 0 && abs($0.frame.y - f.y) <= t && abs($0.frame.height - f.height) <= t
        }.map(\.frame).sorted { $0.x < $1.x }
        guard row.count >= 2, let first = row.first, let last = row.last,
              zip(row, row.dropFirst()).allSatisfy({ abs($0.x + $0.width - $1.x) <= t }) else { return false }
        return last.x + last.width - first.x >= snapshot.screen.width * TapTargetGeometry.pinnedBandMinimumWidthRatio
    }
}
