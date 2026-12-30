// SearchContentRegion.swift
// スクロール探索が「動いたか」を比べる領域と、その領域の中の内容比較(純粋関数)。DSL の探索と MCP の ft_swipe が共有する

import Foundation

public enum SearchContentRegion {

    /// 明示した scrollFrame(rect か解決できる locator)の枠。名指しが無い・解決できないは nil(= 木全体を比べる)。
    /// `scrollContainer` と違い注記(`pendingScrollFrameNote`)を積まない
    static func explicitScrollFrameRegion(_ step: FlowStep, in snapshot: SnapshotResponse, vertical: Bool? = nil) -> FTRect? {
        if let rect = step.scrollFrameRect { return rect }
        guard let locator = step.scrollFrame else { return nil }
        return (vertical.map { ScrollFrameResolution.resolve(locator, in: snapshot, vertical: $0) }
            ?? ScrollFrameResolution.resolve(locator, in: snapshot))?.frame
    }

    /// 探索が「動いたか」を比べる領域。名指しの scrollFrame → 無ければブリッジが払う画面中央の下にある申告済みのスクロール容器
    /// (軸に合う最小のもの = `scrollContainerElement`) → 無ければ形から採った容器(`ContainerGeometry.overflowingContainer`)のうち画面中央を含むもの
    /// (中央を含まない容器は入れ子の横カルーセルなどで、払いの当たらない所の動きだけを見てしまう)。
    /// どれも無ければ nil = 木全体。容器の外の動き続ける表示(時計・ティッカー)を「動いた」と数えないための領域
    static func region(_ step: FlowStep, in snapshot: SnapshotResponse) -> FTRect? {
        let finger = FTSwipeDirection(rawValue: step.direction ?? "") ?? .up
        let vertical = finger == .up || finger == .down
        if let explicit = explicitScrollFrameRegion(step, in: snapshot, vertical: vertical) { return explicit }
        if step.scrollFrame != nil { return nil }
        if let declared = DeclaredScrollEdge.scrollContainerElement(step: step, in: snapshot, vertical: vertical) { return declared.frame }
        guard let shaped = ContainerGeometry.overflowingContainer(in: snapshot),
              shaped.containsClosed(x: snapshot.screen.centerX, y: snapshot.screen.centerY) else { return nil }
        return shaped
    }

    /// 2つの木(`a` が先に読んだ方)が探索の比べる領域(`region`)の中で同じ内容か。ft_swipe の「慣性が収まったか」と探索の「動いたか」が共有する。
    /// **領域は先の木で1回だけ採る** —— 木ごとに採ると、領域の外の表示が出入りして片方だけ別の容器(か木全体)に決まった回に、止まっている一覧を「動いた」と読む
    public static func sameContent(_ step: FlowStep, _ a: SnapshotResponse, _ b: SnapshotResponse,
                                   comparable: (SnapshotResponse) -> [ElementInfo] = { $0.elements }) -> Bool {
        let area = region(step, in: a)
        return ContentSignature.same(contentElements(area, comparable(a)), contentElements(area, comparable(b)))
    }

    /// 「動いたか」を比べる要素。中心が `region` の中の要素。**中身(枠を丸ごと含む容器以外)が1つも無ければ、枠と重なる要素**。
    /// 画面の縁に細くかかっただけの棚はカードの中心が枠の外になり、枠だけの比較では中身が動いても「動かなかった」になる。
    /// 中身があっても薄い枠では、はみ出した行も足す(`rowsPokingOutOfAThinFrame`)
    static func contentElements(_ region: FTRect?, _ elements: [ElementInfo]) -> [ElementInfo] {
        let inside = elementsInside(region, elements)
        guard let region else { return inside }
        if inside.allSatisfy({ TapTargetGeometry.frameContains($0.frame, region) }) { return elementsOverlapping(region, elements) }
        let poking = rowsPokingOutOfAThinFrame(region, elements)
        guard !poking.isEmpty else { return inside }
        let refs = Set(inside.map(\.ref)).union(poking)
        return elements.filter { refs.contains($0.ref) }
    }

    /// 薄く見えている枠(要素の高さ2つ分に満たない)で、上下にはみ出して中心が枠の外にある、**その枠の容器の子孫**の ref。
    /// 貼り付いて動かない見出しが枠に収まっていると中心が中の要素はそれだけになり、下で行が動いても「動かなかった」になる
    /// (E2EZ の五十音の一覧: 枠 32,793 288x47・見出しの中心 809・動いた行の中心 845)。容器の外の表示(ティッカー)は枠に掛かっていても
    /// 数えない。枠と同じ矩形の要素が木に無ければ、どれが中身か言えないので空
    private static func rowsPokingOutOfAThinFrame(_ region: FTRect, _ elements: [ElementInfo]) -> Set<Int> {
        guard let container = elements.first(where: {
            TapTargetGeometry.contains($0.frame, region) && TapTargetGeometry.contains(region, $0.frame)
        }) else { return [] }
        return Set(LocatorResolver.scopeDescendants(of: container, in: elements).filter { element in
            let f = element.frame
            return region.height < 2 * f.height && (f.centerY < region.y || f.centerY > region.y + region.height)
                && ScrollGeometry.intersection(f, region) != nil
        }.map(\.ref))
    }

    /// 枠と重なる(面積のある交わりを持つ)要素
    static func elementsOverlapping(_ region: FTRect, _ elements: [ElementInfo]) -> [ElementInfo] {
        elements.filter { ScrollGeometry.intersection($0.frame, region) != nil }
    }

    /// 中心が `region` の中にある要素だけ(nil = 全部)
    static func elementsInside(_ region: FTRect?, _ elements: [ElementInfo]) -> [ElementInfo] {
        guard let region else { return elements }
        return elements.filter { region.containsClosed(x: $0.frame.centerX, y: $0.frame.centerY) }
    }
}
