// ScrollMotionEvidence.swift
// 探索の失敗文の「まだ動いていた(maxSwipes を上げよ)」「逆走査で戻した」の材料になる「払いで中身が動いたか」の判定(文言の側だけが使う。
// 逆走査を撃つかの門 contentEverMoved は木の署名の差のまま。`heldStill` だけは逆走査を止める判定にも使う)。
// 呼び手: StepExecutor+ScrollSearch.swift(最後の払いの比較)・StepExecutor+Settle.swift(逆走査のドラッグごと)

import Foundation

enum ScrollMotionEvidence {
    /// 「動いた」と数える最小のずれ(dp。iOS は pt = 同じ物理量。木の単位へは `pointScale` を掛ける)。
    /// 根拠: Android(CMP)の横ページャが止まる間際の揺れは実測 1〜2px(Pixel 10 Pro・密度約 3 = 1dp 未満)で、1行・1ページの送りは
    /// 行の高さ(48dp 前後)以上。間を取った値で、測って詰めた値ではない。尽きたとき(4dp 未満しか送らない払い)は「動いていない」と
    /// 数えるので、失敗文が「端に着いた」側に倒れる(合否は変わらない)
    static let minimumShiftDp: Double = 4

    /// 動きの比較に使う要素。描かれていない残像を除く —— MCP の `⚠️scroll-leftover` と同じ集合(`SnapshotGhostFlags.flags` =
    /// 容器の外の残像 `ghostRefs` ∪ 同じ矩形への積み重なり `OcclusionGeometry.stackedRefs`)。
    /// XCUITest の木は画面の外の行の文字を枠の上端の同じ矩形へ寄せ、読むたびに顔ぶれと並びを変える(位置は動かない)ので、含めると動いていない一覧を
    /// 「動いた」と数え、端を確定できない(E2E-iOS のスクロール画面の上端で上向きの探索が maxSwipes まで払った。寄せられた文字は容器の内側なので
    /// `ghostRefs` だけでは除けない)。本当に送れた回は残像でない行の位置が変わるので「動いた」は残る
    static func comparable(_ snapshot: SnapshotResponse) -> [ElementInfo] {
        let ghosts = Set(SnapshotGhostFlags.ghostRefs(snapshot)).union(OcclusionGeometry.stackedRefs(snapshot.elements))
        return ghosts.isEmpty ? snapshot.elements : snapshot.elements.filter { !ghosts.contains($0.ref) }
    }

    static func moved(before: SnapshotResponse, after: SnapshotResponse, pointScale: Double) -> Bool {
        moved(before: comparable(before), after: comparable(after), pointScale: pointScale)
    }

    /// `before` → `after` で中身が動いたか。**木の署名の差だけでは決めない**: 要素の顔ぶれ(id の集合・id の無い要素の数と並び)と
    /// 文字(label/value)・型が同じで、どの要素のずれも `minimumShiftDp` 未満なら動いていない(止まる間際の揺れ)。
    /// id の無い要素は木の順で対にする(数が違えば動いた)
    static func moved(before: [ElementInfo], after: [ElementInfo], pointScale: Double) -> Bool {
        guard ContentSignature.of(before) != ContentSignature.of(after) else { return false }
        let floor = minimumShiftDp * max(pointScale, 1)
        func differs(_ a: ElementInfo, _ b: ElementInfo) -> Bool {
            if a.type != b.type || a.label != b.label || a.value != b.value { return true }
            return max(abs(a.frame.x - b.frame.x), abs(a.frame.y - b.frame.y),
                       abs(a.frame.width - b.frame.width), abs(a.frame.height - b.frame.height)) >= floor
        }
        func byID(_ elements: [ElementInfo]) -> [String: ElementInfo] {
            var out: [String: ElementInfo] = [:]
            for e in elements { if let id = e.identifier, !id.isEmpty, out[id] == nil { out[id] = e } }
            return out
        }
        let was = byID(before), now = byID(after)
        if Set(was.keys) != Set(now.keys) { return true }
        for (id, a) in was { if let b = now[id], differs(a, b) { return true } }
        let plainBefore = before.filter { ($0.identifier ?? "").isEmpty }, plainAfter = after.filter { ($0.identifier ?? "").isEmpty }
        guard plainBefore.count == plainAfter.count else { return true }
        return zip(plainBefore, plainAfter).contains { differs($0, $1) }
    }

    /// 払った領域(`area`)の中が2つの読みで動いていないか。逆走査の「もう動かない」・「戻した」の判定。**領域の外は見ない** ——
    /// 木全体で比べると、一覧の後ろの地図の要素や時計が変わるだけで「まだ動いている」と読み、1ページも戻せない横のページャ
    /// (半ページに届かないドラッグは離すと元へ戻る)で上限の本数まで引き続けた(Apple マップの経路一覧で 8 本)。
    /// 木の順に対にして、型・id・文字が同じで、どの要素のずれも `minimumShiftDp` 未満なら動いていない。並び・数が違えば動いた側に倒す
    /// (早く止めると飛び越した行を拾えない)。領域の中に要素が無い読みは木全体で比べる。
    /// **中心が枠の外の要素も、枠と重なれば位置と大きさだけ比べる**: 枠より大きいカードの途中では中心が枠の外にあり、固定のボタンだけが残って「動かない」と読む。
    /// 文字は比べない(枠を覆う背景・祖先の文字は、枠の外の変化でも変わる。枠を丸ごと含んで枠より大きい要素は、中心が枠の中でも同じ)。縁に付いただけの隣のページは揺れで重なりに出入りするので、重なりが下限に満たなければ除く。
    /// **見分けの付かない要素(型・id・文字が同じものが他にも在る)のずれは、見分けの付く要素も同じだけずれた回だけ揺れと認める**:
    /// 等間隔に並ぶ同じ見た目の行は、間隔の整数倍に近い送りで隣の行と重なって見える(そのとき見分けの付く行は大きく動く)
    static func heldStill(before: SnapshotResponse, after: SnapshotResponse, area: FTRect, pointScale: Double) -> Bool {
        let floor = minimumShiftDp * max(pointScale, 1)
        func inside(_ e: ElementInfo) -> Bool { area.containsClosed(x: e.frame.centerX, y: e.frame.centerY) }
        func collected(_ elements: [ElementInfo]) -> [ElementInfo] {
            elements.filter { e in
                if inside(e) { return true }
                guard let overlap = ScrollGeometry.intersection(e.frame, area) else { return false }
                return overlap.width >= floor && overlap.height >= floor
            }
        }
        let treeBefore = comparable(before), treeAfter = comparable(after)
        var a = collected(treeBefore), b = collected(treeAfter)
        let wholeTree = a.isEmpty || b.isEmpty
        if wholeTree { a = treeBefore; b = treeAfter }
        guard a.count == b.count else { return false }
        func identity(_ e: ElementInfo) -> [String?] { [e.type, e.identifier, e.label, e.value] }
        let copies = Dictionary(a.map { (identity($0), 1) }, uniquingKeysWith: +)
        func shift(_ x: ElementInfo, _ y: ElementInfo) -> [Double] {
            [y.frame.x - x.frame.x, y.frame.y - x.frame.y, y.frame.width - x.frame.width, y.frame.height - x.frame.height]
        }
        var told: [[Double]] = [], untold: [[Double]] = []
        for (x, y) in zip(a, b) {
            guard x.type == y.type, x.identifier == y.identifier else { return false }
            let backdrop = TapTargetGeometry.frameContains(x.frame, area) && x.frame.width * x.frame.height > area.width * area.height
            if wholeTree || (!backdrop && (inside(x) || inside(y))) { guard x.label == y.label, x.value == y.value else { return false } }
            let moved = shift(x, y)
            guard moved.allSatisfy({ abs($0) < floor }) else { return false }
            if copies[identity(x)] == 1 { told.append(moved) } else if moved.contains(where: { abs($0) >= 1 }) { untold.append(moved) }
        }
        return untold.allSatisfy { one in told.contains { zip($0, one).allSatisfy { abs($0 - $1) < 1 } } }
    }
}
