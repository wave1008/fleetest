// TapTargetGeometry+BarAttachedBand.swift
// ナビゲーションバーのすぐ下に固定された帯(一覧の上に重なる結果表示・絞り込み等)の裏へ入った行の判定

import Foundation

extension TapTargetGeometry {

    /// `topEdgeHoldBottom` に、バーに付いた帯(`barAttachedBandBottom`)を足したもの。`previous` = 自分の払いの前の読み(払っていなければ nil)
    static func topEdgeHoldBottom(_ element: ElementInfo, in snapshot: SnapshotResponse, previous: SnapshotResponse?) -> Double? {
        let bar = topEdgeHoldBottom(element, in: snapshot.elements, screen: snapshot.screen, safeAreaTop: snapshot.safeAreaTop)
        let band = previous.flatMap { barAttachedBandBottom(element, in: snapshot, previous: $0) }
        return [bar, band].compactMap { $0 }.max()
    }

    /// 対象の中心より下まで続く、バーに付いた帯の下端。木には帯の面が出ず中の文字の枠だけが居る(実測 SwiftUI の safeAreaInset:
    /// 帯 74..110 に対し文字 (8,82 147x20))ので、面でなく次の事実で言う: 名前を持つ要素が、対象を持つ一覧の**外**に居て、一覧はその裏まで
    /// 続き、払いの前後で**バーの下端からの距離が同じ**(大きい題のバーは払いで縮み、帯も一緒に上がる)なのに対象は動いた。
    /// 一覧の中の貼り付く見出しは数えない。バーとの間に対象が丸ごと入る浮いた物は帯ではない。返すのは文字の下端
    /// (その下の余白の広さは木に無い)
    static func barAttachedBandBottom(_ element: ElementInfo, in snapshot: SnapshotResponse, previous: SnapshotResponse) -> Double? {
        let cx = element.frame.centerX, cy = element.frame.centerY, t = pinnedBandEdgeTolerance
        func barBottom(_ s: SnapshotResponse) -> Double? {
            s.elements.filter {
                $0.type == "navigationBar" && $0.frame.x <= cx && cx <= $0.frame.x + $0.frame.width
                    && $0.frame.y + $0.frame.height <= s.screen.y + s.screen.height * topBarMaximumBottomRatio
            }.map { $0.frame.y + $0.frame.height }.max()
        }
        guard let bottom = barBottom(snapshot), let oldBottom = barBottom(previous) else { return nil }
        func same(_ a: ElementInfo, _ b: ElementInfo) -> Bool {
            a.type == b.type && a.identifier == b.identifier && a.label == b.label
        }
        guard !previous.elements.contains(where: { same($0, element) && abs($0.frame.y - element.frame.y) <= t }) else { return nil }
        let areas = ContainerGeometry.scrollContainers(in: snapshot, vertical: true)
        var scrolled: Set<Int> = []
        var holdsElement = false
        for area in areas {
            let inside = LocatorResolver.scopeDescendants(of: area, in: snapshot.elements).map(\.ref)
            scrolled.formUnion(inside); scrolled.insert(area.ref)
            if inside.contains(element.ref), area.frame.y <= bottom + t { holdsElement = true }
        }
        guard holdsElement else { return nil }
        return snapshot.elements.compactMap { item -> Double? in
            let gap = item.frame.y - bottom, itemBottom = item.frame.y + item.frame.height
            guard !(item.label ?? "").isEmpty, item.frame.width > 0, item.frame.height > 0, !scrolled.contains(item.ref),
                  gap >= -t, gap < element.frame.height, cy < itemBottom,
                  itemBottom <= snapshot.screen.y + snapshot.screen.height * topBarMaximumBottomRatio,
                  item.frame.y < element.frame.y + element.frame.height,
                  item.frame.x < element.frame.x + element.frame.width, element.frame.x < item.frame.x + item.frame.width,
                  previous.elements.contains(where: {
                      same($0, item) && abs($0.frame.x - item.frame.x) <= t && abs($0.frame.height - item.frame.height) <= t
                          && abs(($0.frame.y - oldBottom) - gap) <= t
                  }) else { return nil }
            return itemBottom
        }.max()
    }
}
