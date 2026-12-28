// SwipeSkippedLists.swift
// 枠なしの探索の最初の払いが、送れる一覧の外から始まったとき、中の一覧が一度も送られないまま終わったか(Android)。
// シートの見出しから始めた払いは、一覧を送らずシートを広げる・畳むことがある。畳むと背面の一覧だけが動いて端に着き、
// 「端まで見た」と読める(notExist が緑になる)

import Foundation

/// 払う前に「その向きへまだ送れる」と申告していた一覧の控えと、以後の読みでそれが送られたか。
/// 言うのは**申告と行の位置だけ**(型・名前・シートかどうかは見ない)。始点が一覧の中・申告の無い木(iOS)・申告の端は控えない
struct SwipeSkippedLists: Equatable {
    private struct List: Equatable {
        /// 木に1つだけの id(引き当てに使う)。無い・重複している id は行で引き当てる
        let identifier: String?
        let rawIdentifier: String?
        let name: String
        /// 行の鍵 → 一覧の上端(左端)からの距離。シートごと動いた一覧を「送られた」と数えない
        let rows: [String: Double]
        /// 行で引き当てるための、これまでの読みで見えた行の鍵(送りながら行が入れ替わっても同じ一覧と分かる)
        var known: Set<String>
        /// 払う前から一覧の外にも同じ名前の要素があった行(ミニプレーヤーの曲名など)。外に残っていても「中身が収まった」とは言わない
        let alsoOutside: Set<String>
        var scrolled = false
    }

    private let vertical: Bool
    private let finger: FTSwipeDirection
    private var lists: [List]
    /// 控えた一覧ではない一覧(シートの裏の一覧など)の行の鍵。これまでの読みの合計
    private var elsewhere: Set<String>
    /// 控えた一覧ではない一覧の枠(払う前と、行でそれと分かった読みのたびの枠)。行が全部入れ替わってもこれと分かる
    private var elsewhereFrames: [FTRect]

    /// 一度も送られていない一覧の名指し(木の順)
    var neverScrolled: [String] { lists.filter { !$0.scrolled }.map(\.name) }

    /// 最初の払いの直前に控える。`start` = 払いの始点。控える一覧が無ければ nil
    static func atFirstSwipe(in snapshot: SnapshotResponse, start: (x: Double, y: Double), finger: FTSwipeDirection) -> SwipeSkippedLists? {
        guard !KeyboardWait.isShown(snapshot) else { return nil }
        let vertical = finger == .up || finger == .down
        let areas = ContainerGeometry.scrollContainers(in: snapshot, vertical: vertical)
            .filter { !ContainerGeometry.runsOtherAxis($0, in: snapshot.elements, vertical: vertical) }
        // 状態を変えると申告する要素(シートの面・取っ手)の上なら、その中の一覧。無ければ、始点がどの一覧にも入らないときだけ画面の一覧
        let changing = ScrollStartCover.stateChangingElement(in: snapshot, at: start)
        let candidates: [ElementInfo]
        if let changing {
            let inside = Set(LocatorResolver.descendants(of: changing, in: snapshot.elements).map(\.ref))
            candidates = areas.filter { inside.contains($0.ref) }
        } else {
            guard !areas.contains(where: { $0.frame.containsClosed(x: start.x, y: start.y) }) else { return nil }
            candidates = areas
        }
        let lists = candidates.compactMap { area -> List? in
            guard let actions = area.scrollActions, !ScrollActionAvailability.atEdge(scrollActions: actions, forSwipe: finger),
                  area.type != "webView", area.web != true, !SnapshotRenderer.textInputTypes.contains(area.type),
                  ScrollGeometry.intersection(area.frame, snapshot.screen) != nil,
                  let index = snapshot.elements.firstIndex(where: { $0.ref == area.ref }) else { return nil }
            // 入れ子の内側は外側の一覧と一緒に送られる = 外側だけを見る。祖先は木に出した祖先の数で引く: 素の depth では、
            // シートの中の一覧が直前に並ぶ裏の一覧の入れ子に見える(E2EY-CMP の全開のシート: 裏 d10・シートの一覧 d12・どちらも最上位)
            let outer: ElementInfo?
            if let ancestors = LocatorResolver.keptAncestors(of: area, in: snapshot.elements) {
                outer = ancestors.first { $0.scrollable == true && $0.frame.width > 0 && $0.frame.height > 0 }
            } else {
                outer = ContainerGeometry.nearestScrollableAncestor(of: area, at: index, in: snapshot.elements)
            }
            guard outer == nil || outer?.ref == changing?.ref else { return nil }
            let rows = Self.rows(of: area, in: snapshot, vertical: vertical)
            guard !rows.isEmpty else { return nil }
            let raw = area.identifier.flatMap { $0.isEmpty ? nil : $0 }
            let isUnique = snapshot.elements.filter { $0.identifier == raw }.count == 1
            return List(identifier: isUnique ? raw : nil, rawIdentifier: raw,
                        name: TapTargetGeometry.describe(area), rows: rows, known: Set(rows.keys),
                        alsoOutside: Self.namesOutside(area, in: snapshot))
        }
        guard !lists.isEmpty else { return nil }
        let own = lists.reduce(into: Set<String>()) { $0.formUnion($1.known) }
        let elsewhere = areas.reduce(into: Set<String>()) { $0.formUnion(Self.rows(of: $1, in: snapshot, vertical: vertical).keys) }
        return SwipeSkippedLists(vertical: vertical, finger: finger, lists: lists, elsewhere: elsewhere.subtracting(own),
                                 elsewhereFrames: areas.filter { area in !candidates.contains { $0.ref == area.ref } }.map(\.frame))
    }

    /// 払った後の読み。行が一覧の中で動いた・入れ替わった・端の申告に変わった・中身が収まって送れなくなった一覧は「送られた」。木に居ない一覧は何も言わない(控えを残す)
    mutating func read(_ snapshot: SnapshotResponse) {
        guard lists.contains(where: { !$0.scrolled }) else { return }
        let areas = ContainerGeometry.scrollContainers(in: snapshot, vertical: vertical, mergesSameFrame: false)
        let areaRows = areas.map { Set(Self.rows(of: $0, in: snapshot, vertical: vertical).keys) }
        let own = lists.reduce(into: Set<String>()) { $0.formUnion($1.known) }
        let behind = areas.indices.filter { !areaRows[$0].isDisjoint(with: elsewhere) && areaRows[$0].isDisjoint(with: own) }
        for i in behind {
            elsewhere.formUnion(areaRows[i])
            if !elsewhereFrames.contains(areas[i].frame) { elsewhereFrames.append(areas[i].frame) }
        }
        // 裏の一覧が行で見つかっている枠は、別の一覧(広がったシートの中の一覧)が同じ枠に来ても裏とは読まない
        let taken = behind.map { areas[$0].frame }
        let behindFrames = elsewhereFrames.filter { !taken.contains($0) }
        for i in lists.indices where !lists[i].scrolled {
            let list = lists[i]
            // 同じ id のまま送れない一覧になった = 中身が収まった(Android の `isScrollable` は動かせる向きが無くなると偽)
            if let id = list.identifier {
                let same = snapshot.elements.filter { $0.identifier == id }
                if same.count == 1, same[0].scrollable != true, !Self.rows(of: same[0], in: snapshot, vertical: vertical).isEmpty {
                    lists[i].scrolled = true; continue
                }
            }
            let now: ElementInfo?
            if let id = list.identifier {
                let same = areas.filter { $0.identifier == id }
                now = same.count == 1 ? same[0] : nil
            } else {
                let found = areas.indices.first {
                    areas[$0].identifier.flatMap { $0.isEmpty ? nil : $0 } == list.rawIdentifier && !areaRows[$0].isDisjoint(with: list.known)
                }
                now = found.map { areas[$0] }
                if let found {
                    lists[i].known.formUnion(areaRows[found])
                } else if Self.rowsRemainOutsideAreas(list.known.subtracting(list.alsoOutside), areaRows: areaRows, in: snapshot)
                            || areas.indices.contains(where: {
                                areas[$0].identifier.flatMap { $0.isEmpty ? nil : $0 } == list.rawIdentifier && !behindFrames.contains(areas[$0].frame)
                                    && !areaRows[$0].isEmpty && areaRows[$0].isDisjoint(with: elsewhere) && areaRows[$0].isDisjoint(with: own)
                            }) {
                    // 行だけが送れる一覧の外に残った = 中身が収まった / どこにも居なかった行の一覧が居る = 1本で全部入れ替わったのかもしれず、
                    // 「送られていない」とは言えない。シートが畳まれて木から消えた形(裏の一覧だけが残る)は名指しを残す
                    lists[i].scrolled = true
                }
            }
            guard let now else { continue }
            let rows = Self.rows(of: now, in: snapshot, vertical: vertical)
            guard !rows.isEmpty else { continue }
            let shared = list.rows.keys.filter { rows[$0] != nil }
            let moved = shared.isEmpty || shared.contains { abs((rows[$0] ?? 0) - (list.rows[$0] ?? 0)) > ScrollTravel.rowDeltaTolerance }
            if moved || ScrollActionAvailability.atEdge(scrollActions: now.scrollActions, forSwipe: finger) { lists[i].scrolled = true }
        }
    }

    private static func key(_ e: ElementInfo) -> String { e.type + "\u{1}" + (e.identifier ?? "") + "\u{1}" + (e.label ?? "") }

    private static func namesOutside(_ area: ElementInfo, in snapshot: SnapshotResponse) -> Set<String> {
        let inside = Set(LocatorResolver.descendants(of: area, in: snapshot.elements).map(\.ref))
        return Set(snapshot.elements.filter { !inside.contains($0.ref) }.map(key))
    }

    private static func rowsRemainOutsideAreas(_ known: Set<String>, areaRows: [Set<String>], in snapshot: SnapshotResponse) -> Bool {
        areaRows.allSatisfy { $0.isDisjoint(with: known) }
            && snapshot.elements.contains { $0.frame.width > 0 && $0.frame.height > 0 && known.contains(key($0)) }
    }

    /// 一覧の中の、名前(型・id・ラベル)がその一覧で1つの要素
    private static func rows(of area: ElementInfo, in snapshot: SnapshotResponse, vertical: Bool) -> [String: Double] {
        var found: [String: Double] = [:], repeated: Set<String> = []
        for e in LocatorResolver.descendants(of: area, in: snapshot.elements) where e.ref != area.ref && e.frame.width > 0 && e.frame.height > 0 {
            let id = e.identifier ?? "", label = e.label ?? ""
            guard !id.isEmpty || !label.isEmpty else { continue }
            let key = Self.key(e)
            if found[key] != nil { repeated.insert(key) }
            found[key] = vertical ? e.frame.y - area.frame.y : e.frame.x - area.frame.x
        }
        return found.filter { !repeated.contains($0.key) }
    }
}
