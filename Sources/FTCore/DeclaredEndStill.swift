// 端に着いた一覧の中で文字だけが変わる(動いているタイマー等)読みを、「中身が動いた」と数えないための判定。探索の本線と逆走査が共有する。
// 文字が違えば動いたとする `SearchContentRegion.sameContent` / `ScrollMotionEvidence.heldStill` の例外で、単独では「動いていない」の根拠にしない

import Foundation

enum DeclaredEndStill {
    /// `before` → `after` の違いが、`finger` の側の端に居る容器の中の文字の書き換えだけか。次を全部求める(1つでも言えなければ false = 従来どおり動いた側):
    /// - **前後の読みの両方で**容器が端と申告している。行の高さの揃った再利用の一覧は、送っても位置と id が同じで文字だけ変わる。払う前の読みが
    ///   もう端なら、その払いは中身を送れない。後の読みだけでは、端に着いた最後の1本と区別できない
    /// - 容器の中の並び(型・id・状態・払う軸の位置と長さ)が同じで、名前が1つに決まる要素が少なくとも1つ同じ所に残り、別の所へ移った名前が無い
    ///   (払いの間に続きが読み込まれ、新しい末尾で同じ位置へ並ぶ形は、行の名前が入れ替わるか、ずれる)
    /// - 容器の外の要素(同じ枠に掛かる別の一覧・浮かぶ部品)は文字まで同じ
    /// Android だけ(iOS は端を申告しない)。Web は申告が送りに遅れる(`DeclaredEdgeDeparture`)ので外す。降順の容器(反転チャット)は `declaredAtEdge` が外す
    static func onlyTextChanged(_ before: SnapshotResponse, _ after: SnapshotResponse, step: FlowStep,
                                finger: FTSwipeDirection, isAndroid: Bool) -> Bool {
        guard isAndroid, before.screen == after.screen, before.truncatedCount == 0, after.truncatedCount == 0 else { return false }
        let vertical = finger == .up || finger == .down
        guard let was = atEnd(step, before, finger), let now = atEnd(step, after, finger),
              was.type == now.type, was.identifier == now.identifier, ContainerGeometry.sameFrame(was.frame, now.frame) else { return false }
        let a = SearchContentRegion.contentElements(was.frame, ScrollMotionEvidence.comparable(before))
        let b = SearchContentRegion.contentElements(was.frame, ScrollMotionEvidence.comparable(after))
        guard a.count == b.count else { return false }
        let insideA = Set(LocatorResolver.scopeDescendants(of: was, in: before.elements).map(\.ref))
        let insideB = Set(LocatorResolver.scopeDescendants(of: now, in: after.elements).map(\.ref))
        func span(_ e: ElementInfo) -> (at: Double, length: Double) {
            vertical ? (e.frame.y, e.frame.height) : (e.frame.x, e.frame.width)
        }
        for (x, y) in zip(a, b) {
            guard insideA.contains(x.ref) == insideB.contains(y.ref) else { return false }
            guard insideA.contains(x.ref) else {
                if x.ref == was.ref, y.ref == now.ref { continue }  // 容器自身の文字は中身のまとめ
                guard ContentSignature.same([x], [y]) else { return false }
                continue
            }
            guard x.type == y.type, x.identifier == y.identifier, x.enabled == y.enabled, x.checked == y.checked,
                  abs(span(x).at - span(y).at) < 1, abs(span(x).length - span(y).length) < 1 else { return false }
        }
        func places(_ elements: [ElementInfo], _ inside: Set<Int>) -> [String: Double] {
            let named = elements.filter { inside.contains($0.ref) && !($0.label ?? "").isEmpty && !TapTargetGeometry.frameContains($0.frame, was.frame) }
            return Dictionary(grouping: named) { $0.label ?? "" }
                .compactMapValues { $0.count == 1 ? span($0[0]).at : nil }
        }
        let from = places(a, insideA), to = places(b, insideB)
        let kept = from.filter { to[$0.key] != nil }
        return !kept.isEmpty && kept.allSatisfy { abs((to[$0.key] ?? .infinity) - $0.value) < 1 }
    }

    /// `finger` へもう送れないと申告している容器。中に同じ軸でまだ送れる(か、申告が無くて分からない)容器があれば nil
    private static func atEnd(_ step: FlowStep, _ snapshot: SnapshotResponse, _ finger: FTSwipeDirection) -> ElementInfo? {
        let vertical = finger == .up || finger == .down
        guard DeclaredScrollEdge.declaredAtEdge(step: step, in: snapshot, finger: finger),
              let area = DeclaredScrollEdge.scrollContainerElement(step: step, in: snapshot, vertical: vertical),
              !BlankAreaTravel.holdsWeb(step: step, in: snapshot, finger: finger),
              LocatorResolver.scopeDescendants(of: area, in: snapshot.elements).allSatisfy({ inner in
                  inner.scrollable != true || inner.ref == area.ref
                      || ContainerGeometry.declaresOnlyOtherAxis(inner, in: snapshot.elements, vertical: vertical)
                      || ScrollActionAvailability.atEdge(scrollActions: inner.scrollActions, forSwipe: finger)
              }) else { return nil }
        return area
    }
}
