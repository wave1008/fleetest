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

    /// 2つの木が探索の比べる領域(`region`)の中で同じ内容か。ft_swipe の「慣性が収まったか」の判定が共有する
    public static func sameContent(_ step: FlowStep, _ a: SnapshotResponse, _ b: SnapshotResponse) -> Bool {
        let regionA = region(step, in: a), regionB = region(step, in: b)
        let insideA = elementsInside(regionA, a.elements), insideB = elementsInside(regionB, b.elements)
        // **中心が枠に入る中身(枠そのもの以外)が前後とも無いなら、枠と重なる要素で比べる**: 枠だけの一致は「動かなかった」の材料にならない。
        // 実測(Pixel 3a・E2EY-CMP): 画面の下端に 5px だけかかった `#shelf_6` を払い、カードは x=44 → 0 へ動いたのに
        // カードの中心(y 約 2195)が枠 2171..2176 の外で、空どうしを「同じ」と読み「nothing on the screen moved」と言った
        // 枠そのもの(枠を丸ごと含む容器)は中身ではない = 数えない
        func onlyContainers(_ inside: [ElementInfo], _ region: FTRect?) -> Bool {
            guard let region else { return false }
            return inside.allSatisfy { TapTargetGeometry.frameContains($0.frame, region) }
        }
        guard onlyContainers(insideA, regionA), onlyContainers(insideB, regionB), let regionA, let regionB else {
            return ContentSignature.same(insideA, insideB)
        }
        return ContentSignature.same(elementsOverlapping(regionA, a.elements), elementsOverlapping(regionB, b.elements))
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
