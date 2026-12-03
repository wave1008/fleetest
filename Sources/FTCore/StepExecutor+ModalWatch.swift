import Foundation

extension StepExecutor {
    /// 探索の始めにモーダルが開いていた回(`modalAtSearchStart`)の節目の木のモーダルの申告を `modal-watch` に残す(閉じた事実の材料)。
    /// 足跡は上限(`StepTraceLimits.maxEntries`)で古いものから捨てるので、毎回の読みでは残さない = 閉じたと読んだ回と救済の直前だけ
    func traceModalWatch(_ at: String, _ snapshot: SnapshotResponse) {
        guard modalAtSearchStart != nil else { return }
        var facts = ["at": at, "dropped": snapshot.modalScope.map { String($0.droppedCount) } ?? "none"]
        if let frames = snapshot.modalScope?.frames, !frames.isEmpty {
            facts["frames"] = frames.map { StepTraceFormat.frame($0) }.joined(separator: ";")
        }
        trace(.modalWatch, facts: facts)
    }

    /// **探索の始めにモーダルが開いていて、自分の送りの後の読みで閉じていたら(`ScrollSearchVerdict.modalGone`)、そこで止めて断る**
    /// (続けると閉じたモーダルの裏だった要素を押して緑になる = CMP のメニューの形: 送りがメニューでなく画面中央を含む背面の一覧へ届き、
    /// 1本目の直後に閉じた。どの容器へ届くかはブリッジが実際の AX の木で決めるので、送る前には言えない)。反例 = シートの中の一覧を送る探索は
    /// 申告が残る(E2EX-CMP: 5本送って `dropped=1` のまま)。木が対象アプリのものでない回は見ない(落ちた・前面を離れた = 呼び手の別の門)。
    /// **送りの帰属は文に書かない**(閉じたのが送りのせいか、自分で閉じたのかを分ける材料が無い)
    func modalClosedBySearchResult(_ snapshot: SnapshotResponse, step: FlowStep, base: String?, viaXCUITest: Bool, hintJumps: Int,
                                   swipes: Int) -> ScrollSearchResult? {
        guard swipes > 0, let start = modalAtSearchStart,
              base == nil || snapshot.sessionBundleID == nil || snapshot.sessionBundleID == base,
              ScrollSearchVerdict.modalGone(start: start, now: snapshot) else { return nil }
        traceModalWatch("search-read", snapshot)
        let frames = start.frames.map { StepExecutor.traceRectText($0) }.joined(separator: ", ")
        var result = ScrollSearchResult(found: false, fallback: nil, viaXCUITest: viaXCUITest, hintJumps: hintJumps, swipes: swipes)
        result.immediateRefusal = "element not found: \(step.locatorSummary) — a modal at \(frames) was open when the search began, and after"
            + " \(swipes) scroll(s) it was no longer reported and elements outside its frame were back in the tree, so the search stopped"
            + " instead of acting on what is now on the screen. If the target is behind the modal, close it first; if it is inside, name"
            + " the scroll area inside the modal with scrollFrame:"
        result.modalStopped = true
        return result
    }
}
