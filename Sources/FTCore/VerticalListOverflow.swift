// VerticalListOverflow.swift
// 中身が縁をはみ出す縦の一覧(scroll 系の案内の前提)。容器の選び方と「はみ出しているか」

import Foundation

enum VerticalListOverflow {
    /// 案内の前提の縦の容器: 主たる容器、無ければ縦の向きを申告した(Android の `scrollActions`)大きな容器。横向きの低い一覧
    /// (E2E-CMP の非同期表示 2604x572・画面 2856x1280)は高さの比で主たる容器から外れるが、申告で縦と分かる
    static func hintScrollContainer(in snapshot: SnapshotResponse) -> ElementInfo? {
        if let primary = TapTargetGeometry.primaryScrollContainer(in: snapshot.elements, screen: snapshot.screen) { return primary }
        let screenArea = snapshot.screen.width * snapshot.screen.height
        return snapshot.elements.filter {
            $0.scrollable == true && ScrollActionsAxis.declares($0.scrollActions, vertical: true)
                && $0.frame.width * $0.frame.height >= screenArea * TapTargetGeometry.primaryContainerMinimumAreaRatio
        }.max { $0.frame.width * $0.frame.height < $1.frame.width * $1.frame.height }
    }

    /// 中身が縁をはみ出す縦の一覧(`hintScrollContainer` + `contentOverflows` = 既存の判定)と、書けるセレクタ(無ければ nil)
    static func overflowingVerticalList(in snapshot: SnapshotResponse) -> (selector: String?, ref: Int)? {
        // 左右だけを申告する容器(横のページャ)は縦の一覧と呼ばない(向きを見ずに選ぶ `hintScrollContainer` の補い)
        guard let container = hintScrollContainer(in: snapshot),
              !ScrollActionsAxis.declaresOnlyOtherAxis(container.scrollActions, vertical: true),
              contentOverflows(container, in: snapshot.elements) else { return nil }
        let selector = ScrollFrameCandidates.candidates(in: snapshot).first { $0.ref == container.ref }?.selector
        return (selector, container.ref)
    }

    /// 容器(`container`)の上下どちらかの縁を 1pt 越えてまたぐ要素があるか(縦の一覧の送れる中身の印。容器の外に並ぶ見出しのバー等は
    /// またがないので数えない)。**縁までで切られた行も印**: Android は容器の外へはみ出す行の frame を可視の範囲へ切って返すので
    /// またぐ要素が木に出ない(実測 E2EX-Flutter Android: 容器 324..2856 の最後の行が 2844..2856 の高さ 12・他の行は 168)。
    /// 縁に接し、同じ幅の兄弟の高さの中央値の半分に満たない行を、切られた行とみなす(収まった一覧の端の行は全高なので当たらない)
    /// **容器が今動かせる向きを申告していればそれも印**(Android だけ。`scrollActions`): RN の端の行は切られても兄弟の半分以上残り、
    /// 上の形では当たらなかった(E2EY-RN の隠れるバーで実測: 送れる一覧は `[backward, forward, up, down]`・収まったホームは `[]`)。
    /// 縦の軸名(up / down)を申告したときだけ(軸の無い forward / backward だけの申告は横のページャでもありうる)。空配列・nil(iOS は送らない)は従来の枠の判定だけ
    static func contentOverflows(_ container: ElementInfo, in elements: [ElementInfo]) -> Bool {
        if ScrollActionsAxis.declares(container.scrollActions, vertical: true) { return true }
        let top = container.frame.y, bottom = container.frame.y + container.frame.height
        let overlapping = elements.filter { e in
            e.ref != container.ref && e.frame.width > 0 && e.frame.height > 0
                && e.frame.x < container.frame.x + container.frame.width && e.frame.x + e.frame.width > container.frame.x
        }
        if overlapping.contains(where: { e in
            let eTop = e.frame.y, eBottom = e.frame.y + e.frame.height
            return (eTop < top - 1 && eBottom > top + 1) || (eTop < bottom - 1 && eBottom > bottom + 1)
        }) { return true }
        // **容器の子孫なのに縁より丸ごと外に並ぶ行**(iOS の SE3 縦のホーム: 行が下端より下に置かれて木に残る。またがない・切られていない
        // ので上の形では「収まっている」と読まれ、scroll: の案内が落ちた)。子孫に限る = 容器の外に並ぶバー・フッタは数えない。
        // 収まっている容器の子孫は全部縁の内側なので当たらない(反例は ScrollOffHintOverflowTests)
        if LocatorResolver.descendants(of: container, in: elements).contains(where: { e in
            guard e.frame.width > 0, e.frame.height > 0,
                  e.frame.x < container.frame.x + container.frame.width, e.frame.x + e.frame.width > container.frame.x
            else { return false }
            return e.frame.y >= bottom - 1 || e.frame.y + e.frame.height <= top + 1
        }) { return true }
        return overlapping.contains { e in
            let eTop = e.frame.y, eBottom = e.frame.y + e.frame.height
            guard abs(eBottom - bottom) <= 1 || abs(eTop - top) <= 1,
                  eTop >= top - 1, eBottom <= bottom + 1 else { return false }
            let siblings = overlapping.filter { $0.ref != e.ref && abs($0.frame.width - e.frame.width) <= 1 && $0.frame.y >= top - 1
                && $0.frame.y + $0.frame.height <= bottom + 1 }.map { $0.frame.height }.sorted()
            guard siblings.count >= 2 else { return false }
            return e.frame.height < siblings[siblings.count / 2] * 0.5
        }
    }
}
