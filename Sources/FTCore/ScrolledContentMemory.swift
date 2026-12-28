// ScrolledContentMemory.swift
// 端を申告しない一覧(iOS)が上端に居ないと、前の送りで見た行の位置から言うための控え

import Foundation

/// 送りの前後の読みで一覧の行が揃って上へ動いたとき、動く前の高さを行ごとに控える(いちばん低かった位置)。
/// 今の読みで同じ行が2つ以上、揃って控えより上に居れば、中身はまだ下へ戻せる = 上端ではない。上端へ戻った・起動し直した画面では
/// 行が控えの高さに戻るので言わない(消す契機が要らない)
struct ScrolledContentMemory {
    private var container: FTRect?
    private var lowest: [String: Double] = [:]

    mutating func record(before: SnapshotResponse, after: SnapshotResponse) {
        for area in Self.areas(in: after) {
            guard let old = Self.areas(in: before).first(where: {
                $0.type == area.type && $0.identifier == area.identifier && ContainerGeometry.sameFrame($0.frame, area.frame)
            }) else { continue }
            let was = Self.rows(of: old, in: before)
            let moved = Self.alignedAbove(was, now: Self.rows(of: area, in: after))
            guard !moved.isEmpty else { continue }
            let sameContent = container.map { ContainerGeometry.sameFrame($0, area.frame) } == true
                && !Set(lowest.keys).isDisjoint(with: was.keys)
            if !sameContent { lowest = [:]; container = area.frame }
            for key in moved { if let y = was[key] { lowest[key] = max(lowest[key] ?? y, y) } }
            return
        }
    }

    /// `element` を持つ一覧が、控えた位置より上へ送られたままか
    func showsScrolledAway(_ element: ElementInfo, in snapshot: SnapshotResponse) -> Bool {
        guard let container, !lowest.isEmpty else { return false }
        return Self.areas(in: snapshot).contains { area in
            ContainerGeometry.sameFrame(area.frame, container)
                && LocatorResolver.scopeDescendants(of: area, in: snapshot.elements).contains { $0.ref == element.ref }
                && !Self.alignedAbove(lowest, now: Self.rows(of: area, in: snapshot)).isEmpty
        }
    }

    /// 上端の申告を持つ一覧(Android)は申告に従う・Web は `DeclaredEdgeDeparture` が見る = どちらも数えない
    private static func areas(in snapshot: SnapshotResponse) -> [ElementInfo] {
        ContainerGeometry.scrollContainers(in: snapshot, vertical: true)
            .filter { $0.scrollActions == nil && $0.type != "webView" && $0.web != true }
    }

    private static func rows(of area: ElementInfo, in snapshot: SnapshotResponse) -> [String: Double] {
        let inside = Set(LocatorResolver.scopeDescendants(of: area, in: snapshot.elements).map(\.ref))
        return ScrollTravel.uniquelyIdentified(snapshot.elements).filter { inside.contains($0.value.ref) }.mapValues(\.frame.y)
    }

    /// 同じだけ上へ動いた行(2つ以上。1つだけなら貼り付く見出し・書き換えと見分けられないので空)
    private static func alignedAbove(_ was: [String: Double], now: [String: Double]) -> [String] {
        let up = was.compactMap { key, y -> (key: String, delta: Double)? in
            guard let current = now[key], y - current > ScrollTravel.rowDeltaTolerance else { return nil }
            return (key, y - current)
        }.sorted { $0.delta < $1.delta }
        guard up.count >= 2 else { return [] }
        let median = up[up.count / 2].delta
        let aligned = up.filter { abs($0.delta - median) <= ScrollTravel.rowDeltaTolerance }
        return aligned.count >= 2 ? aligned.map(\.key) : []
    }
}
