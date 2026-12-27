// ページの縁からの払い直し(`WebPageLane`)を撃つ段。探索が使う

import Foundation

extension StepExecutor {
    /// ページの左の縁 → 右の縁の順に1本ずつ払い、動いた時点の木を返す(どれも動かない・払い直す場面でなければ nil)
    /// `step` は枠を立てる前の探索の段(関所が立てた枠があれば払い直さない = `webPagePaths`)
    func swipeFromPageEdge(step: FlowStep, finger: FTSwipeDirection, in before: SnapshotResponse, sent: inout Int, viaXCUITest: inout Bool,
                           leftInertia: inout Bool, phase: inout PhaseAccumulator,
                           same: (SnapshotResponse, SnapshotResponse) -> Bool) async throws -> SnapshotResponse? {
        for path in webPagePaths(step: step, finger: finger, in: before) {
            let viaX = try await swipeWithFallback(finger, intent: .search, path: path, guardingKeyboardIn: before, phase: &phase)
            if viaX { viaXCUITest = true }
            if !searchSendLeavesNoInertia(swipedViaXCUITest: viaX) { leftInertia = true }
            sent += 1
            scrollTraceLastSend = "page-edge-swipe"
            let after = try await settledSignature(phase: &phase).snapshot
            guard same(before, after) else {
                if pendingScrollFrameNote == nil { pendingScrollFrameNote = WebPageLane.note }
                return after
            }
            scrollSearchTrace.append("swipe from the page edge at x=\(Int(path.fromX)): nothing moved")
        }
        return nil
    }

    func webPagePaths(step: FlowStep, finger: FTSwipeDirection, in snapshot: SnapshotResponse, needsAnswer: Bool = true) -> [FTSwipePath] {
        WebPageLane.paths(in: snapshot, step: step, finger: finger, pointScale: driver.pointScale, isAndroid: isAndroid,
                          liftedModal: liftedModalFramesThisStep != nil, needsAnswer: needsAnswer)
    }
}
