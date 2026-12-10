import Foundation

/// 撃った後の観測と前のステップの容器の寄せが、失敗文で前のステップを語るときの材料。
extension StepExecutor {
    /// 寄せの前後で枠の高さが縮んだと数えない差(pt / Android は px)。木の丸め。これを超えて縮めば「切られた」
    static let nudgeHeightShrinkTolerance = 2.0

    /// 容器を送って対象を窓へ入れた寄せ。`finger` = 指の向き = 送ったスクロールの向き(`FTScrollDirection.swipe` の逆写像と同じ綴り)
    struct ContainerNudge {
        let description: String
        let container: FTRect
        let finger: FTSwipeDirection
        /// 送った量(遅いドラッグの jump。向きの無い全画面スワイプの救済は nil)
        let jump: Double?
        /// **最初の寄せの前**の木。失敗した対象がそこに居たかを見る
        let treeBefore: [ElementInfo]
    }

    /// 撃った後の読みが、基準と署名の違う木を見たら記録する。**撃つ前(`fired` が立つ前)は何もしない**
    func observeTreeAfterLastInteraction(_ elements: [ElementInfo]) {
        guard let last = lastInteraction, last.fired, !last.treeChangedAfterFire else { return }
        if Self.contentSignature(elements) != Self.contentSignature(last.before) {
            lastInteraction?.treeChangedAfterFire = true
        }
    }

    func recordContainerNudge(step: FlowStep, container: FTRect, finger: FTSwipeDirection, jump: Double?, treeBefore: [ElementInfo]) {
        nudgeThisStep = ContainerNudge(description: "\(step.action ?? "step") \(step.locatorSummary)", container: container,
                                       finger: finger, jump: jump, treeBefore: nudgeThisStep?.treeBefore ?? treeBefore)
    }

    /// ステップの入口。前のステップの寄せを有効にし、**画面を動かす操作はその寄せを次へ持ち越さない**
    /// (検証・select・待ちは画面を動かさないので残す = 寄せの後の `select` → `textIs` の形)
    func rollContainerNudge(for step: FlowStep) {
        nudgeInForceThisStep = nudgeThisStep ?? nudgeFromPrecedingStep
        let movesScreen = step.action.map { $0 != "select" && $0 != "waitForSettle" } ?? false
        nudgeFromPrecedingStep = movesScreen ? nil : nudgeInForceThisStep
        nudgeThisStep = nil
    }

    /// 「見つからない」の失敗へ、前のステップが容器を送ったことを対処の行で添える。**対象が寄せの前の木に居たときだけ**
    /// (元から無い要素を寄せのせいにしない)。探索(`scroll:`)を付けた手は自分で送るので言わない。
    /// 勧める向きは送った向きそのまま(指を上へ送った = 内容は上へ動いた → 送り出された側へ戻すのは `.up`)
    func annotatedWithPrecedingNudge(_ status: StepResult.Status, step: FlowStep) -> StepResult.Status {
        guard case .failed(let message) = status, failureKindThisStep == .notFound, step.direction == nil,
              let locator = step.locator, let nudge = nudgeInForceThisStep,
              !(LocatorResolver.candidates(locator, elements: nudge.treeBefore) ?? []).isEmpty else { return status }
        func number(_ v: Double) -> String { v.isFinite ? String(Int(saturating: v.rounded())) : "?" }
        let c = nudge.container
        let box = "(\(number(c.x)),\(number(c.y)) \(number(c.width))x\(number(c.height)))"
        let by = nudge.jump.map { " by \(number(abs($0)))" } ?? ""
        return .failed(message + FailureTextLayout.remedyLine(
            "The preceding step \(nudge.description) scrolled \(box)\(by) to bring its target into view, so this element"
            + " (which was in the tree before that) may have moved out of it — search with scroll: .\(nudge.finger.rawValue)"))
    }
}
