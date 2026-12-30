import Foundation

/// 枠なしの探索が、既定の始点に重なる手前の一覧(半分のシートの中)を避けて、後ろの一覧だけを払って本数を使い切った回の、手前の一覧
/// (`unframedVisibleBandAboveOtherScrollable`。後ろの一覧が端に着くまで手前の一覧は送られない)。失敗文が名指す
struct UnsentFrontList: Equatable {
    /// そのまま `scrollFrame:` に書ける形(無ければ nil)
    let selector: String?
    let frame: FTRect

    init(_ list: ElementInfo, in snapshot: SnapshotResponse) {
        frame = list.frame
        let candidates = ScrollFrameCandidates.candidates(in: snapshot)
        let found = candidates.first { $0.ref == list.ref }
        // 同じ名前の領域が並ぶ画面では、名前だけでは別の領域を指しうる = 書き方を勧めない
        selector = found.flatMap { ScrollFrameCandidates.isAmbiguous($0, among: candidates) ? nil : $0.selector }
    }

    /// 本数を使い切った失敗文へ事実と対処を足す。後ろの一覧に居る場合もあるので、元の対処(本数を上げる)は2つ目に残す
    static func add(_ result: ScrollSearchResult?, step: FlowStep, finger: FTSwipeDirection, stopped: inout String, remedy: inout String) {
        guard let result, result.exhaustedWhileMoving, result.swipes > 0, result.keyboardHeldAreaNotClosed == nil,
              let front = result.unsentFrontList else { return }
        let name = front.selector ?? "the scroll area"
        stopped += " (the swipes scrolled only the list behind \(name) at \(StepTraceFormat.rect(front.frame)); \(name) itself was not scrolled)"
        guard let selector = front.selector else { return }
        let to = ScrollFrameRemedy(action: step.action, finger: finger)
        let literal = ScenarioCodeGen.literal(selector)
        let how = to.takesArgument ? "pass scrollFrame: \(literal)" : "wrap the step in \(to.block)(scrollFrame: \(literal)) { }"
        remedy = "If the element is inside \(selector), \(how)." + (remedy.isEmpty ? "" : "\n" + remedy)
    }
}

extension StepExecutor {
    /// 探索の最後の木で、払いがまだ手前の一覧を避けているときだけ
    func unsentFrontList(step: FlowStep, in snapshot: SnapshotResponse) -> UnsentFrontList? {
        guard let other = unframedVisibleBandAboveOtherScrollable(step: step, intent: .search, in: snapshot)?.other,
              unframedSwipeAvoidingOtherScrollable(step: step, intent: .search, in: snapshot) != nil else { return nil }
        return UnsentFrontList(other, in: snapshot)
    }
}
