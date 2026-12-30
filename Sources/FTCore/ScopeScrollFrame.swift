// ScopeScrollFrame.swift
// セレクタのスコープ(`#shelf >> #item`)の最内の容器を、枠を書かない探索の暗黙の scrollFrame にする判定(DSL と MCP が同じ StepExecutor で共有する)

import Foundation

public enum ScopeScrollFrame {

    /// 払う軸(`vertical`)に動くと言える scrollable がスコープの最内の容器なら、その容器を指す scrollFrame のロケータ(外側のスコープ付き)。
    /// スコープは「対象はこの容器の子孫」という書き手の宣言なので、その中を払うのは `withScrollRight(scrollFrame:)` と同じ動き。
    /// **nil = 今の既定の払いのまま**: スコープが無い・容器が木に無い・容器も同じ枠の子孫も scrollable を申告しない(申告できない木を含む)・
    /// 容器が逆の軸にしか動かない(申告・`scrollAxis`・`runsOtherAxis`)・キーボード表示中(`scrollContainer` のキーボードの例外と競合させない)・
    /// `ScrollFrameResolution.resolve` が同じ容器を引かない(暗黙の枠が別の要素へ解けるのを防ぐ)。
    /// 軸の数え方は `ContainerGeometry.scrollContainersIncludingExtent`(申告 → 子の並び・内容の広さ)
    public static func implicitFrame(locator: FlowLocator?, in snapshot: SnapshotResponse, vertical: Bool) -> FlowLocator? {
        guard let scope = locator?.scope, let innermost = scope.last, !KeyboardWait.isShown(snapshot) else { return nil }
        var pool = snapshot.elements
        var container: ElementInfo?
        for scopeLocator in scope {
            guard let (found, _) = LocatorResolver.matchDetailed(scopeLocator, elements: pool, screen: snapshot.screen, tree: snapshot.elements) else { return nil }
            container = found
            pool = LocatorResolver.scopeDescendants(of: found, in: snapshot.elements)
        }
        guard let named = container else { return nil }
        // id が入れ物に付き、送れるのは中の id の無い子だけの木(Flutter): 枠が同じ子孫の scrollable がちょうど1つならそれで軸を言う
        if named.scrollable != true {
            let inner = LocatorResolver.descendants(of: named, in: snapshot.elements)
                .filter { $0.scrollable == true && ContainerGeometry.sameFrame($0.frame, named.frame) }
            guard inner.count == 1 else { return nil }
            container = inner[0]
        }
        // 逆の軸の申告(Android の `scrollAxis`・汎用の forward だけの横の RecyclerView)と、in-app の内容の広さが逆の軸だけを
        // 言う容器は採らない(`scrollContainers` は scrollAxis を見ず、子が1つの横の棚を縦の探索に数える = 0本で断られる)
        guard let container, container.scrollable == true,
              container.scrollAxis != (vertical ? "horizontal" : "vertical"),
              !ContainerGeometry.runsOtherAxis(container, in: snapshot.elements, vertical: vertical),
              // この軸の裏付け(Android の `scrollAxis`。子が1つで並びの言えない棚)か、容器の数え方(申告 → 子の並び・内容の広さ。
              // 縦は**並びの言えない容器も数える**、横は申告・横の並び・内容の広さのどれかが要る)。軸の分からない棚を
              // 別の軸の探索で採ると払いがその棚に閉じて赤になる(誤った緑にはならない)
              container.scrollAxis == (vertical ? "vertical" : "horizontal")
                || ContainerGeometry.scrollContainersIncludingExtent(in: snapshot, vertical: vertical).contains(where: {
                    $0.ref == container.ref || ($0.frame == container.frame)
                })
              else { return nil }
        var frame = innermost
        let outer = Array(scope.dropLast())
        frame.scope = outer.isEmpty ? nil : outer
        guard ScrollFrameResolution.resolve(frame, in: snapshot, vertical: vertical)?.ref == named.ref else { return nil }
        return frame
    }

    /// 暗黙の枠を採ったときの注記(事実だけ)
    public static func note(frame: FlowLocator) -> String {
        "the scope's container \(FTSelector.serialize(frame)) scrolls along this axis, so the search used it as the scroll area"
    }
}
