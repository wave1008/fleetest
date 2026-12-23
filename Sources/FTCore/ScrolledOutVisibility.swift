// ScrolledOutVisibility.swift
// 申告のあるスクロール容器の上下へ丸ごと送り出された行は描かれていない(`StepExecutor` の V2 が「画面の外」と同じに扱う)。
// 誤った赤を作らない側に絞る: 容器の枠の申告が当てにならない形では nil。外さない条件:
// - Android・Web は言わない(clip しない入れ物がある)
// - 上下だけ(横は clipsToBounds を切ったカルーセルの隣のページが枠の外に描かれる)
// - 申告のある祖先のどれとも交わらない(入れ子で外側に入るものは言わない)
// - 行らしい裏付け: 同じ型・深さ・x と幅の仲間が容器の中に `minimumRowPeers` 件以上(木の上で容器の子に見えるだけの
//   固定ヘッダ・下部の入力欄を外す)
// - 固定の帯・浮く物・間引かれた入れ物の扱いは `ContainerGeometry.isOutsideContainer`(タップの経路と同じ判定)

import Foundation

enum ScrolledOutVisibility {
    /// 単位は要素の数。1件では固定ヘッダと中身の1枚が偶然そろう形を行と読む。満たなければ何も言わない(今までどおり画素の段へ)
    static let minimumRowPeers = 2

    /// `element` を描かれなくしているスクロール容器。言えなければ nil
    static func scroller(hiding element: ElementInfo, in elements: [ElementInfo], screen: FTRect,
                         isAndroid: Bool) -> ElementInfo? {
        guard !isAndroid, element.web != true, element.frame.width >= 1, element.frame.height >= 1,
              let index = elements.firstIndex(where: { $0.ref == element.ref }),
              let scroller = ContainerGeometry.nearestScrollableAncestor(of: element, at: index, in: elements),
              !scroller.type.lowercased().contains("webview"), !TypeReadback.isTextInput(scroller),
              isAboveOrBelow(element.frame, scroller.frame) else { return nil }
        let ancestors = TapTargetGeometry.ancestors(of: element, in: elements)
        guard ancestors.allSatisfy({ $0.scrollable != true || $0.frame.width <= 0 || $0.frame.height <= 0
                || ScrollGeometry.intersection(element.frame, $0.frame) == nil }) else { return nil }
        // 行の中の部品(行の文字・ボタン)は、行ごと外に居ることで言う
        let members = [element] + ancestors.prefix { $0.ref != scroller.ref }
        let pushedOut = members.contains { member in
            isAboveOrBelow(member.frame, scroller.frame)
                && hasRowPeers(member, scroller: scroller, in: elements)
                && ContainerGeometry.isOutsideContainer(member, in: elements, screen: screen)
        }
        return pushedOut ? scroller : nil
    }

    /// 枠が容器の上か下に丸ごと在り、横の範囲は重なる
    private static func isAboveOrBelow(_ f: FTRect, _ s: FTRect) -> Bool {
        (f.y + f.height <= s.y || f.y >= s.y + s.height) && f.x < s.x + s.width && s.x < f.x + f.width
    }

    private static func hasRowPeers(_ member: ElementInfo, scroller: ElementInfo, in elements: [ElementInfo]) -> Bool {
        let tol = ContainerGeometry.floatingPeerTolerance
        let peers = LocatorResolver.descendants(of: scroller, in: elements).filter {
            $0.ref != member.ref && $0.type == member.type && $0.depth == member.depth
                && abs($0.frame.x - member.frame.x) <= tol && abs($0.frame.width - member.frame.width) <= tol
                && ScrollGeometry.intersection($0.frame, scroller.frame) != nil
        }
        return peers.count >= minimumRowPeers
    }
}
