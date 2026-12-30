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
        var crossed: (frame: FTRect, count: Int)?  // 枠を丸ごと飛び越した行だけの容器(中心が入った容器が1つも無いときの補い)
        for container in ContainerGeometry.scrollContainers(in: after, vertical: vertical) {
            guard let frame = ScrollGeometry.intersection(container.frame, after.screen) else { continue }
            // 前か後のどちらかで中心が容器にあれば数える(払いで容器の外へ出た行 = 木に残る ghost 行も、出る前の容器を窓にして「薄い」と言える)
            let count = moved.filter {
                frame.containsClosed(x: $0.new.centerX, y: $0.new.centerY) || frame.containsClosed(x: $0.old.centerX, y: $0.old.centerY)
            }.count
            guard count > 0 else {
                let over = moved.filter { crossesWindow($0.old, $0.new, window: frame, vertical: vertical) }.count
                if over > 0, over > (crossed?.count ?? 0) { crossed = (frame, over) }
                continue
            }
            if best == nil || count > best!.count
                || (count == best!.count && frame.width * frame.height < best!.frame.width * best!.frame.height) {
                best = (frame, count)
            }
        }
        return (best ?? crossed)?.frame
    }

    /// 1本で窓を丸ごと飛び越した要素か = 中心が払う前は窓の一方の外、後は反対側の外(直交する向きは窓の内)。低い一覧を画面全体の払いで送ると、
    /// 前後に共通の行がこれだけになる(E2EY-CMP の横向き: 高さ 102 の一覧で中心 419 → 129)。同じ側の外から外へ動いた物は、窓の中身が
    /// 動いた証拠にならないので数えない
    static func crossesWindow(_ old: FTRect, _ new: FTRect, window: FTRect, vertical: Bool) -> Bool {
        func along(_ f: FTRect) -> Double { vertical ? f.centerY : f.centerX }
        func acrossInside(_ f: FTRect) -> Bool {
            vertical ? f.centerX >= window.x && f.centerX <= window.x + window.width
                : f.centerY >= window.y && f.centerY <= window.y + window.height
        }
        let low = vertical ? window.y : window.x, high = low + (vertical ? window.height : window.width)
        guard acrossInside(old), acrossInside(new) else { return false }
        return (along(old) < low && along(new) > high) || (along(old) > high && along(new) < low)
    }

    /// 1本で窓(`window`)の長さを超えて動き、通り過ぎた帯に、どちらの木にも居ない「見えた行が丸ごと入る」空きが残ったか(= 読んでいない行がありえる)。
    /// 窓を超えて動いただけでは飛び越しと言わない: 窓の外の行も木に出す一覧(UITableView の先読み・Compose の ghost 行)は間の行も読めている。
    /// 帯を埋める要素から動かなかった物(一覧の外の固定の帯)を外し、縁で切れて届いた行は見えた行の高さまで外へ延ばす。
    /// 空きの下限は行の長さと、同じ読みの隣り合う行の間隔の大きい方(文字だけが木に出る一覧は、行を飛ばさなくても文字の間が文字より広い)
    /// `needsText` = 対象を文字で探している(`needsText(_:)`)。Compose の iOS の木は、窓の外へ出た行を id と枠だけ残して文字を消す: `#id` なら
    /// 一致するが文字では一致しないので、読めた行に数えない(`emptied`)
    static func passedUnreadRows(before: SnapshotResponse, after: SnapshotResponse, window: FTRect, vertical: Bool,
                                 needsText: Bool = false) -> Bool {
        func start(_ f: FTRect) -> Double { vertical ? f.y : f.x }
        func length(_ f: FTRect) -> Double { vertical ? f.height : f.width }
        let low = start(window), high = low + length(window)
        let index = uniquelyIdentified(before.elements)
        let moved = uniquelyIdentified(after.elements).compactMap { key, now -> (delta: Double, length: Double)? in
            guard let old = index[key], now.scrollable != true,
                  window.containsClosed(x: old.frame.centerX, y: old.frame.centerY)
                    || window.containsClosed(x: now.frame.centerX, y: now.frame.centerY)
                    || crossesWindow(old.frame, now.frame, window: window, vertical: vertical) else { return nil }
            let delta = start(now.frame) - start(old.frame)
            return abs(delta) > 1 ? (delta, max(length(now.frame), length(old.frame))) : nil
        }
        guard !moved.isEmpty else { return false }
        let delta = moved.map(\.delta).sorted()[moved.count / 2]
        guard abs(delta) > length(window),
              let row = moved.filter({ abs($0.delta - delta) <= rowDeltaTolerance }).map(\.length).max(), row > 0 else { return false }
        let still = unmoved(before, after)
        // 間隔は最小の組で量る(飛び越した所をまたぐ組は広い)。行の長さに満たない差は行の中の部品
        func pitch(_ rows: [(from: Double, to: Double)]) -> Double {
            let starts = rows.map(\.from).sorted()
            return zip(starts, starts.dropFirst()).map { $1 - $0 }.filter { $0 >= row }.min() ?? 0
        }
        func inColumn(_ e: ElementInfo) -> Bool {
            let across = vertical ? e.frame.centerX - window.x : e.frame.centerY - window.y
            return across >= 0 && across <= (vertical ? window.width : window.height)
        }
        let textless = needsText ? emptiedRefs(before, after, vertical: vertical, fixed: still) { inColumn($0) && !still.contains(placeKey($0)) } : ([], [])
        // 前の木の座標で並べる(後の木の要素は動いた分だけ戻す)。横に並ぶ別の区画は数えない
        func spans(_ s: SnapshotResponse, shift: Double, unread: Set<Int>) -> [(from: Double, to: Double)] {
            s.elements.compactMap { e -> (from: Double, to: Double)? in
                guard e.scrollable != true, length(e.frame) > 0, !still.contains(placeKey(e)), inColumn(e), !unread.contains(e.ref) else { return nil }
                var from = start(e.frame), to = from + length(e.frame)
                if to - from < row {
                    if abs(from - low) <= 1 { from = to - row } else if abs(to - high) <= 1 { to = from + row }
                }
                return (from - shift, to - shift)
            }
        }
        let earlier = spans(before, shift: 0, unread: textless.0), later = spans(after, shift: delta, unread: textless.1)
        let least = max(row, pitch(earlier), pitch(later)) - rowDeltaTolerance  // 枠の丸めの分
        var cursor = delta < 0 ? high : high - delta
        let end = delta < 0 ? low - delta : low
        for span in (earlier + later).sorted(by: { $0.from < $1.from }) {
            if min(span.from, end) - cursor >= least { return true }
            cursor = max(cursor, span.to)
        }
        return end - cursor >= least
    }

    /// 種類・id・ラベル・枠がまったく同じ要素の鍵。両方の木に居る = 動かなかった物(一覧の外の固定の帯)
    static func placeKey(_ e: ElementInfo) -> String {
        "\(e.type)\u{1}\(e.identifier ?? "")\u{1}\(e.label ?? "")\u{1}\(e.frame.x),\(e.frame.y),\(e.frame.width),\(e.frame.height)"
    }

    /// 前後の木で同じ物と言える要素のどれかが動いたか(枠の丸めの分は除く)
    static func anyRowMoved(_ a: SnapshotResponse, _ b: SnapshotResponse) -> Bool {
        let index = uniquelyIdentified(a.elements)
        return uniquelyIdentified(b.elements).contains { key, now in
            index[key].map { abs(now.frame.x - $0.frame.x) > rowDeltaTolerance || abs(now.frame.y - $0.frame.y) > rowDeltaTolerance } ?? false
        }
    }

    static func unmoved(_ a: SnapshotResponse, _ b: SnapshotResponse) -> Set<String> {
        Set(a.elements.map(placeKey)).intersection(b.elements.map(placeKey))
    }

    /// 文字を消された行と見る要素の ref(前の木・後の木)。`fixed` = 動かなかった物の鍵(その文字は、裏を通り過ぎた行の枠に入っても行の文字ではない)。自分にも枠の中にも文字が無く、**払う軸と交わる向きに重なる同じ型の要素には文字がある**もの。
    /// 同じ型のどれにも文字が無い列(アイコンだけのボタン・画像)は、元から無いのか消されたのかを言えるので読めた行のまま。文字のある行に混じる
    /// アイコンだけの要素は区別できない = 読めなかった側へ倒す(飛び越しの注記と、以後の払いが一覧の大きさになる分の時間が増えるだけ)
    static func emptiedRefs(_ before: SnapshotResponse, _ after: SnapshotResponse, vertical: Bool, fixed: Set<String> = [],
                            where counted: (ElementInfo) -> Bool) -> (Set<Int>, Set<Int>) {
        func ownText(_ e: ElementInfo) -> Bool { [e.label, e.value, e.placeholder].contains { !($0 ?? "").isEmpty } }
        func split(_ s: SnapshotResponse) -> (with: [ElementInfo], without: [ElementInfo]) {
            let texts = s.elements.filter { ownText($0) && !fixed.contains(placeKey($0)) }
            var with: [ElementInfo] = [], without: [ElementInfo] = []
            for e in s.elements where e.scrollable != true && counted(e) {
                let holds = ownText(e) || texts.contains { TapTargetGeometry.contains(e.frame, $0.frame) }
                if holds { with.append(e) } else { without.append(e) }
            }
            return (with, without)
        }
        let a = split(before), b = split(after)
        let peers = a.with + b.with
        func across(_ f: FTRect) -> (from: Double, to: Double) { vertical ? (f.x, f.x + f.width) : (f.y, f.y + f.height) }
        func emptied(_ e: ElementInfo) -> Bool {
            let own = across(e.frame)
            return peers.contains { peer in
                let other = across(peer.frame)
                return peer.type == e.type && own.from < other.to && other.from < own.to
            }
        }
        return (Set(a.without.filter(emptied).map(\.ref)), Set(b.without.filter(emptied).map(\.ref)))
    }

    /// 対象を見つけるのに文字(ラベル・値・プレースホルダ)が要る指定か。`||` は1つでも要れば true(その節だけが当たる行を読めない)・`#id&&文字` は true・
    /// 相対は基準か絞り込み、範囲(`>>`)は外側のどれかが文字なら true。id・型・序数・状態だけなら false(文字の消えた行にも一致する)。
    /// 構造の無い生の指定は分からないので true
    static func needsText(_ step: FlowStep) -> Bool {
        func reads(_ l: FlowLocator) -> Bool {
            l.raw != nil || l.label != nil || l.value != nil || l.placeholder != nil
                || (l.scope ?? []).contains(where: reads)
                || (l.relative ?? []).contains { ($0.filter ?? []).contains(where: reads) }
        }
        return ([step.locator].compactMap { $0 } + (step.fallbacks ?? [])).contains(where: reads)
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
