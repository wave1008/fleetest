// ScrollTravel.swift
// 払いの前後の木から、中身が動いたか・どれだけ動いたか・入れ替わったかを測る(突き合わせの鍵は uniquelyIdentified)

import Foundation

enum ScrollTravel {
    /// 直前のスワイプで**実際に動いた量**。前後のスナップショットに共通する要素の frame 差の
    /// 中央値で測る(1要素だと再利用セルのラベル振れに引きずられる)。
    ///
    /// **共通要素が無いときは nil(不明)を返す**。「1画面ぶん動いた」とは限らず、画面遷移や
    /// id を持たない画面でも同じ状態になるため、行き過ぎと読むと**刻みを縮め続けて到達できなくなる**
    /// (実際に踏んだ: #txt_offscreen への scrollTo が maxSwipes を使い切って失敗)
    /// **スワイプで中身が入れ替わった領域**の推測 = スクロールした容器。
    /// 2枚の木を比べ、**後の木にだけ現れた要素**の clip 元を数えて最頻のものを採る。
    ///
    /// **スワイプ点から推測してはいけない**: 既定スワイプの始点はブリッジ側の比率
    /// (Android は画面 70%)で、ホストは知らない。中央と決め打つと、下寄せの容器で nil になる
    /// (実測)。**動いた要素から採るのも駄目** —— 飛び越したときは
    /// 2枚の木に共通の要素が1つも無い(だから「消えた/現れた」で見る)
    static func changedContentContainer(before: SnapshotResponse, after: SnapshotResponse)
        -> FTRect? {
        let known = Set(before.elements.compactMap(\.identifier).filter { !$0.isEmpty })
        var tally: [String: (rect: FTRect, count: Int)] = [:]
        for element in after.elements {
            guard let id = element.identifier, !id.isEmpty, !known.contains(id),
                  let container = ContainerGeometry.clippingContainer(of: element, in: after.elements,
                                                    inferring: true)
            else { continue }
            let key = "\(container.x),\(container.y),\(container.width),\(container.height)"
            tally[key] = (container, (tally[key]?.count ?? 0) + 1)
        }
        return mostCounted(tally, before: before, after: after)
    }

    /// 数の最も多い容器。**それが横の棚か、払う前の木に無かったときだけ、払う前の木に同じ要素・同じ枠で居た容器を先に採る** ——
    /// 縦の払いで現れた・一緒に動いた内側の棚は自分の中身が全部「新しい・動いた」になり、送られた外側の一覧より多く数えられる。
    /// それ以外は件数のまま(畳まれるヘッダの下の一覧は枠が変わる)。同じ枠で居た容器が無ければ全部から選ぶ
    private static func mostCounted(_ tally: [String: (rect: FTRect, count: Int)],
                                    before: SnapshotResponse, after: SnapshotResponse) -> FTRect? {
        guard let most = tally.values.max(by: { $0.count < $1.count }) else { return nil }
        let suspect = after.elements.filter { ContainerGeometry.sameFrame($0.frame, most.rect) }.contains { now in
            let existed = before.elements.contains { old in
                old.type == now.type && old.identifier == now.identifier
                    && abs(old.frame.x - now.frame.x) <= 0.5 && abs(old.frame.width - now.frame.width) <= 0.5
            }
            return !existed || (now.scrollable == true
                && (now.scrollAxis == "horizontal" || ContainerGeometry.runsOtherAxis(now, in: after.elements, vertical: true)
                    || ContainerGeometry.isSidewaysShelf(now, in: after.elements)))
        }
        guard suspect else { return most.rect }
        let stayed = tally.values.filter { entry in
            after.elements.contains { now in
                ContainerGeometry.sameFrame(now.frame, entry.rect) && before.elements.contains { old in
                    old.type == now.type && old.identifier == now.identifier
                        && ContainerGeometry.sameFrame(old.frame, now.frame)
                }
            }
        }
        return (stayed.isEmpty ? Array(tally.values) : stayed).max { $0.count < $1.count }?.rect
    }

    /// 中身の**入れ替わり**では採れないときの対**: 位置が動いた要素の clip 元。
    /// iOS(Compose)は可視域の外の行も木に残す(ghost)ので id 集合が変わらず、
    /// `changedContentContainer` が nil になる —— そのぶんフレームは動くのでこちらで拾える
    static func movedContentContainer(before: SnapshotResponse, after: SnapshotResponse,
                                      vertical: Bool) -> FTRect? {
        // 同じ id の先頭同士を組まない(動いていない一覧も「動いた」と数える。鍵は `uniquelyIdentified`)
        let index = uniquelyIdentified(before.elements)
        var tally: [String: (rect: FTRect, count: Int)] = [:]
        for (id, element) in uniquelyIdentified(after.elements) {
            guard let old = index[id] else { continue }
            let delta = vertical ? element.frame.y - old.frame.y : element.frame.x - old.frame.x
            guard abs(delta) > 1,
                  let container = ContainerGeometry.clippingContainer(of: element, in: after.elements,
                                                    inferring: true)
            else { continue }
            let key = "\(container.x),\(container.y),\(container.width),\(container.height)"
            tally[key] = (container, (tally[key]?.count ?? 0) + 1)
        }
        return mostCounted(tally, before: before, after: after)
    }

    /// `region` の中のラベルの集合が前の木と違うか(id の無い行・id を共有する行の一覧が動いた印)。突き合わせで動いた要素が無い読みを
    /// 「moved 0」と書かず「moved ?」と書く境界にだけ使う(記録の文だけ・判定と払いの重みには使わない)。中が空の読みは言わない
    static func labelsChanged(before: SnapshotResponse, after: SnapshotResponse, region: FTRect) -> Bool {
        let a = regionLabels(before, region), b = regionLabels(after, region)
        return !a.isEmpty && !b.isEmpty && a != b
    }

    /// `region` の中のラベルが前の木と1つも共通しない(どちらも空でない)= 突き合わせの鍵が無い行(id を共有する・id の無い行)の一覧を
    /// 1本で窓ごと送り越した印。id を共有する行の一覧(RN の年の一覧 = `text1`)で飛び越しを数えないと容器の大きさへの切り替え(DR-263)が
    /// 撃たれず、一覧にある行を「無い」と赤にした(r4 alocal F1 = 1本 13〜14 行・窓 8 行)
    /// **比べるのは id を木で共有する要素だけ・その中で動かなかった物(ラベルも枠も同じ = id を共有するタブの項目等)は外す** —— 枠の無い探索の
    /// 比べる範囲は画面全体で、動かない物を残すと共通に数えられて飛び越しを1度も数えなかった(デバイスで 6/6 赤のまま)。共有する id に絞るのは、退行の元(同じ id の行を
    /// 組まなくした = 04c0446ef)の範囲だけを戻すため: id の無い一覧・その場で書き換わる表示(時計・%)を飛び越しに数えると、DR-263 の切り替え・
    /// 逆走査の予算・「行き過ぎた」の注記が id の無い一覧にまで新しく掛かる
    static func labelsShareNone(before: SnapshotResponse, after: SnapshotResponse, region: FTRect) -> Bool {
        let a = labelledPairs(before, region, sharedIDsOnly: true), b = labelledPairs(after, region, sharedIDsOnly: true)
        let still = a.intersection(b)
        let moved = { (pairs: Set<String>) in Set(pairs.subtracting(still).map { String($0.prefix { $0 != "\u{1}" }) }) }
        let left = moved(a), arrived = moved(b)
        return !left.isEmpty && !arrived.isEmpty && left.isDisjoint(with: arrived)
    }

    /// `region` の中のラベルと枠の組が前の木と同じ(空でない)= 突き合わせの鍵が無い木で「何も動いていない」と言える事実(記録の文だけ)
    static func labelledFramesUnchanged(before: SnapshotResponse, after: SnapshotResponse, region: FTRect) -> Bool {
        let a = labelledPairs(before, region, sharedIDsOnly: false)
        return !a.isEmpty && a == labelledPairs(after, region, sharedIDsOnly: false)
    }

    private static func labelledPairs(_ s: SnapshotResponse, _ region: FTRect, sharedIDsOnly: Bool) -> Set<String> {
        var idCount: [String: Int] = [:]
        if sharedIDsOnly { for e in s.elements { if let id = e.identifier, !id.isEmpty { idCount[id, default: 0] += 1 } } }
        return Set(s.elements.compactMap { e -> String? in
            guard let label = e.label, !label.isEmpty, ScrollGeometry.intersection(e.frame, region) != nil else { return nil }
            if sharedIDsOnly, (e.identifier.flatMap { idCount[$0] } ?? 0) < 2 { return nil }
            return "\(label)\u{1}\(e.frame.x),\(e.frame.y),\(e.frame.width),\(e.frame.height)"
        })
    }

    private static func regionLabels(_ s: SnapshotResponse, _ region: FTRect) -> Set<String> {
        Set(s.elements.compactMap { e -> String? in
            guard let label = e.label, !label.isEmpty, ScrollGeometry.intersection(e.frame, region) != nil else { return nil }
            return label
        })
    }

    /// 払った後の木の `region` に前の木に無かった `#id` の要素が出て、**かつ前に `region` に居た `#id` が消えた**か
    /// (中身が入れ替わった印。探索は飛び越しと数える = DR-263)。前の行が全部残り1つ増えただけの読みは入れ替わりではない
    static func contentReplaced(before: SnapshotResponse, after: SnapshotResponse, region: FTRect) -> Bool {
        func ids(_ elements: [ElementInfo]) -> Set<String> {
            Set(elements.compactMap { element -> String? in
                guard let id = element.identifier, !id.isEmpty,
                      ScrollGeometry.intersection(element.frame, region) != nil else { return nil }
                return id
            })
        }
        let previous = Set(before.elements.compactMap { $0.identifier }.filter { !$0.isEmpty })
        let now = ids(after.elements)
        return !now.subtracting(previous).isEmpty && !ids(before.elements).subtracting(now).isEmpty
    }

    /// 木に突き合わせの鍵(`uniquelyIdentified`)を持つ要素が1つでもあるか。`measuredTravel` / `measuredContentDirection` は
    /// 鍵のある要素しか突き合わせないので、無い木では「量れない」(入れ替わった・飛び越したとは言えない)
    static func hasIdentifiedElement(_ snapshot: SnapshotResponse) -> Bool {
        !uniquelyIdentified(snapshot.elements).isEmpty
    }

    /// 払いの前後で、窓(`window`)の中に**両方の読みで丸ごと居て、同じだけ動いた**要素が2つ以上あるか
    /// (= 前の読みの行が窓の中に残っていた = 間を通り過ぎていない)。動いた共通の要素が1つも無ければ nil(測れない)、
    /// あっても条件に満たなければ false(薄い)。逆走査を撃つかの材料(`ScrollRecoveryGeometry.reverseSweepWarranted`。DR-337)。
    /// - 窓で絞るのは、窓の外に出ても木に残って一緒に動く行(Compose の iOS の ghost 行・帯の外を先に用意する UITableView)を数えないため。
    ///   画面の長さで量ると、行を飛ばした払いでも共通の行が残って「通り過ぎていない」と読む(xcuitest で窓 395 に 692 動いて proven)
    /// - 2つ以上・移動量が揃うことを求めるのは、押されて少しだけ動く要素(貼り付く見出し・伸び縮みするバー)1つで重なりを証明しないため
    ///   (行は一覧と一体で動くので移動量は揃う)
    static func overlapCoversRows(before: SnapshotResponse, after: SnapshotResponse, window: FTRect, vertical: Bool) -> Bool? {
        let index = uniquelyIdentified(before.elements)
        var anyMoved = false
        var kept: [Double] = []
        for (key, element) in uniquelyIdentified(after.elements) {
            guard let old = index[key] else { continue }
            let delta = vertical ? element.frame.y - old.frame.y : element.frame.x - old.frame.x
            guard abs(delta) > 1 else { continue }
            anyMoved = true
            if TapTargetGeometry.contains(window, element.frame), TapTargetGeometry.contains(window, old.frame) { kept.append(delta) }
        }
        guard anyMoved else { return nil }
        guard kept.count >= 2 else { return false }
        let median = kept.sorted()[kept.count / 2]
        return kept.filter { abs($0 - median) <= rowDeltaTolerance }.count >= 2
    }

    /// 同じ一覧の行の移動量の揺れの許容(木の単位 = iOS pt / Android px)。根拠: 枠は前後の読みでそれぞれ整数へ丸められて届くので、
    /// 一体で動いた行どうしでも差は最大 1 + 1。尽きたとき(揺れが 2 を超える一覧)は揃わない = 撃つ側(従来どおり)
    static let rowDeltaTolerance: Double = 2

    /// 枠なしの探索で重なりを量る窓: 払う軸に動く申告された容器(画面で切る)のうち、動いた共通の要素の中心(払う前か後)を最も多く含むもの。
    /// 申告された容器が無い・どれも含まなければ nil(量らない = 測れない側)。木の形から容器を推し量らない(MN-108)
    static func movedRowsWindow(before: SnapshotResponse, after: SnapshotResponse, vertical: Bool) -> FTRect? {
        let index = uniquelyIdentified(before.elements)
        let moved = uniquelyIdentified(after.elements).compactMap { key, element -> (old: FTRect, new: FTRect)? in
            guard let old = index[key] else { return nil }
            let delta = vertical ? element.frame.y - old.frame.y : element.frame.x - old.frame.x
            return abs(delta) > 1 ? (old.frame, element.frame) : nil
        }
        var best: (frame: FTRect, count: Int)?
        for container in ContainerGeometry.scrollContainers(in: after, vertical: vertical) {
            guard let frame = ScrollGeometry.intersection(container.frame, after.screen) else { continue }
            // 前か後のどちらかで中心が容器にあれば数える(払いで容器の外へ出た行 = 木に残る ghost 行も、出る前の容器を窓にして「薄い」と言える)
            let count = moved.filter {
                frame.containsClosed(x: $0.new.centerX, y: $0.new.centerY) || frame.containsClosed(x: $0.old.centerX, y: $0.old.centerY)
            }.count
            guard count > 0 else { continue }
            if best == nil || count > best!.count
                || (count == best!.count && frame.width * frame.height < best!.frame.width * best!.frame.height) {
                best = (frame, count)
            }
        }
        return best?.frame
    }

    /// 突き合わせの鍵 → 要素。鍵は**木の中で1つだけの id**、id を共有する要素は **id とラベルの組がその木で1つだけ**のとき
    /// その組(ラベルの無い・同じラベルの重複は鍵にしない)。**同じ id の先頭同士を組まない** —— 行を使い回す一覧
    /// (`android:id/text1` = RN の年の一覧)では先頭が別の行に替わり、向きも量も別物になった(実際は上へ動いたのに
    /// 「content went down」= r3 探索)。出現順で組むのも誤る(払いの端数ぶんずれた位置同士を組む)。画面外の行も残す木
    /// (iOS の Compose)は id とラベルの組で同じ行を組める
    static func uniquelyIdentified(_ elements: [ElementInfo]) -> [String: ElementInfo] {
        var idCount: [String: Int] = [:]
        for e in elements { if let id = e.identifier, !id.isEmpty { idCount[id, default: 0] += 1 } }
        var seen: [String: ElementInfo] = [:], dup: Set<String> = []
        for e in elements {
            guard let id = e.identifier, !id.isEmpty else { continue }
            let key: String
            if idCount[id] == 1 { key = id } else if let label = e.label, !label.isEmpty { key = id + "\u{1}" + label } else { continue }
            if seen[key] != nil { dup.insert(key) } else { seen[key] = e }
        }
        return seen.filter { !dup.contains($0.key) }
    }

    /// 動いた共通の要素が**一覧の縁に貼り付く見出しだけ**の読みから、その見出しを外した前後の木。それ以外は nil(元の木のまま量る)。
    /// 見出しは縁で止まるので、行が1つも共通に残らない払いでも共通に残り、見出しの移動量を行の移動量と読んで飛び越しを見落とす。
    /// 縁に居るのは、止まる側(後の読み)か、外れる前(前の読み)のどちらか。縁に居ない見出しは行と一緒に流れている = 外さない。
    /// 縁を見る容器は申告された一覧だけ・押せる要素は行なので見出しと読まない
    static func withoutPinnedHeaders(before: SnapshotResponse, after: SnapshotResponse) -> (before: SnapshotResponse, after: SnapshotResponse)? {
        let index = uniquelyIdentified(before.elements)
        var headers: [(old: Int, new: Int)] = []
        for (key, element) in uniquelyIdentified(after.elements) {
            guard let old = index[key] else { continue }
            let delta = element.frame.y - old.frame.y
            guard abs(delta) > 1 else { continue }
            guard pinnedHeader(element, in: after, atTop: delta < 0) || pinnedHeader(old, in: before, atTop: delta > 0) else { return nil }
            headers.append((old.ref, element.ref))
        }
        guard !headers.isEmpty else { return nil }
        var a = before, b = after
        let oldRefs = Set(headers.map(\.old)), newRefs = Set(headers.map(\.new))
        a.elements.removeAll { oldRefs.contains($0.ref) }
        b.elements.removeAll { newRefs.contains($0.ref) }
        return (a, b)
    }

    private static func pinnedHeader(_ element: ElementInfo, in snapshot: SnapshotResponse, atTop: Bool) -> Bool {
        guard !TapTargetGeometry.isOperableCover(element), element.scrollable != true else { return false }
        return ContainerGeometry.scrollContainers(in: snapshot, vertical: true).contains { area in
            let edge = atTop ? element.frame.y - area.frame.y
                : element.frame.y + element.frame.height - area.frame.y - area.frame.height
            return abs(edge) <= TapTargetGeometry.pinnedBandEdgeTolerance
                && TapTargetGeometry.isPinnedTextBand(element, in: area.frame)
                && LocatorResolver.scopeDescendants(of: area, in: snapshot.elements).contains { $0.ref == element.ref }
        }
    }

    /// `ignoringUnmoved`: 動かなかった要素を中央値から外す(探索の記録用)。固定の見出し・タブなど id 付きで動かない要素が
    /// 多い木では、中身が動いても中央値が 0 になる(Google マップの場所シートの口コミ一覧で実測)。刻みの自己補正は今の値のまま
    static func measuredTravel(before: SnapshotResponse, after: SnapshotResponse,
                               vertical: Bool, ignoringUnmoved: Bool = false) -> Double? {
        var deltas: [Double] = []
        let index = uniquelyIdentified(before.elements)
        for (id, element) in uniquelyIdentified(after.elements) {
            guard let previous = index[id] else { continue }
            deltas.append(vertical ? previous.frame.y - element.frame.y
                                   : previous.frame.x - element.frame.x)
        }
        guard !deltas.isEmpty else { return nil }
        let moved = deltas.map(abs).filter { $0 > 1 }
        let sorted = (ignoringUnmoved && !moved.isEmpty ? moved : deltas.map(abs)).sorted()
        return sorted[sorted.count / 2]
    }
}
