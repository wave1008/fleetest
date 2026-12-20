// ScrollMotionEvidence.swift
// 探索の失敗文の「まだ動いていた(maxSwipes を上げよ)」「逆走査で戻した」の材料になる「払いで中身が動いたか」の判定(文言の側だけが使う。
// 逆走査を撃つかの門 contentEverMoved は木の署名の差のまま)。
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
}
