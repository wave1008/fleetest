// 払う枠の中に要素が1つも見えない(長い余白)間は、払っても木が変わらない = 「動かなかった」と言えない。
// 端末がその向きへまだ送れると申告している間だけ、探索は端と確定せずに払い続ける(本数は maxSwipes で止まる)。
// 申告だけでは決めない: 中身が見えていて動かない回は、申告が残っていても従来どおり動かなかったと数える

import Foundation

enum BlankAreaTravel {
    /// 2つの読みが同じでも、間の払いが動かなかったとは言えないか。`step` = 枠(scrollFrame / scrollFrameRect)つきの探索。
    /// 枠の無い払いは始点が枠の外に落ちて本当に動かないことがあるので false(唯一の容器の中での払い直しが先)
    static func cannotTellMovement(from before: SnapshotResponse, to after: SnapshotResponse, step: FlowStep,
                                   finger: FTSwipeDirection) -> Bool {
        guard step.scrollFrame != nil || step.scrollFrameRect != nil else { return false }
        let vertical = finger == .up || finger == .down
        guard let area = DeclaredScrollEdge.scrollContainerElement(step: step, in: after, vertical: vertical),
              let earlier = DeclaredScrollEdge.scrollContainerElement(step: step, in: before, vertical: vertical),
              ContainerGeometry.sameFrame(area.frame, earlier.frame),
              ContainerRedirect.declaresItCanMove(area, finger: finger) else { return false }
        return showsNothing(inside: earlier, of: before) && showsNothing(inside: area, of: after)
    }

    /// 余白を払い続ける前に、探索の待ちの予算(`ScrollSearchVerdict.endWaitBudget`)を払わずに読み直して使うか(読み込み中の骨組みも余白に見える)。
    /// 一度でも中身を見た枠は待たない(余白へ送り込んだ)。書かれた待ちは枠を問わず使い、書かれていない既定の待ちは Web を含む枠だけで使う:
    /// ネイティブの一覧は送れると申告した時点で中身が並んでいて、下端の余白から始める探索を毎回遅くするだけ。Web は木が中身に遅れる
    static func waitsBeforeTravelling(contentSeen: Bool, waitWritten: Bool, step: FlowStep, in snapshot: SnapshotResponse,
                                      finger: FTSwipeDirection) -> Bool {
        guard !contentSeen else { return false }
        return waitWritten || holdsWeb(step: step, in: snapshot, finger: finger)
    }

    /// 枠の中に中身が見えているか(枠の無い探索・間引かれた木は false)
    static func showsContent(step: FlowStep, in snapshot: SnapshotResponse, finger: FTSwipeDirection) -> Bool {
        guard step.scrollFrame != nil || step.scrollFrameRect != nil, snapshot.truncatedCount == 0,
              let area = DeclaredScrollEdge.scrollContainerElement(step: step, in: snapshot, vertical: finger == .up || finger == .down),
              ScrollGeometry.intersection(area.frame, snapshot.screen) != nil else { return false }
        return !showsNothing(inside: area, of: snapshot)
    }

    /// 枠が Web のページそのもの・ページの中・ページを包むもののどれかか
    static func holdsWeb(step: FlowStep, in snapshot: SnapshotResponse, finger: FTSwipeDirection) -> Bool {
        guard let area = DeclaredScrollEdge.scrollContainerElement(step: step, in: snapshot, vertical: finger == .up || finger == .down)
        else { return false }
        if area.web == true || area.type == "webView" { return true }
        if LocatorResolver.scopeDescendants(of: area, in: snapshot.elements).contains(where: { $0.type == "webView" || $0.web == true }) { return true }
        return snapshot.elements.contains { page in
            page.type == "webView" && LocatorResolver.scopeDescendants(of: page, in: snapshot.elements).contains { $0.ref == area.ref }
        }
    }

    /// 容器の見えている部分に中身が1つも掛かっていないか。間引かれた木は言えない(false)。
    /// 見えている部分を丸ごと含む名前の無い入れ物(中身を並べる箱)は、動いても見えている形が変わらないので中身に数えない
    static func showsNothing(inside container: ElementInfo, of snapshot: SnapshotResponse) -> Bool {
        guard snapshot.truncatedCount == 0,
              let window = ScrollGeometry.intersection(container.frame, snapshot.screen) else { return false }
        return LocatorResolver.scopeDescendants(of: container, in: snapshot.elements).allSatisfy { element in
            guard ScrollGeometry.intersection(element.frame, window) != nil else { return true }
            return TapTargetGeometry.contains(element.frame, window) && !AmbiguousMatch.isPressable(element)
                && (element.label ?? "").isEmpty && (element.value ?? "").isEmpty
        }
    }
}
