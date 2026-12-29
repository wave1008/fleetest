import Foundation

extension StepExecutor {
    /// 全面の層が閉じ終わるのを待つ上限(秒)。**根拠**: iOS の RN で選んだ直後の tap が閉じる途中の全面の層(`button "Close menu"`)で赤になり、
    /// 選んだ直後に `wait(1)` を挟むと 6/6 緑だった。閉じるアニメーションは約 0.3〜0.5 秒・SwiftUI のメニューの 0 要素の窓は約 1.2 秒。
    /// **尽きたときの発話**: 待ちを打ち切って従来の断り(層の名指し + 閉じてから撃て)へ進み、注記に「N ms 待ったが層は残っていた」と事実を言う
    static let closingFullScreenLayerWaitSeconds: Double = 1.5

    struct ClosingLayerWait {
        /// 待ちの後の木で引き当て直した対象(nil = 待つうちに木から消えた)。**撃つ前の ref は読み直しで無効**
        var element: ElementInfo?
        var snapshot: SnapshotResponse
        var note: String
    }

    /// 撃つ前に断る覆い(`coveredTouch` の `.tooThin`)が画面を収める層なら、その層。**塗り順の本物の木(iOS の RN・UIKit)だけ**
    /// (塗り順の無い木の覆いの候補 `otherLayerCoverCandidates` は対象を丸ごと含む相手を外すので、全面の層は元から候補にならない)。名前は見ない
    private func fullScreenCover(_ element: ElementInfo, _ snapshot: SnapshotResponse, step: FlowStep) -> ElementInfo? {
        guard paintOrderIsReal(snapshot.elements),
              case .tooThin(_, _, let over)? = TapTargetGeometry.coveredTouch(
                for: element, in: snapshot.elements, screen: snapshot.screen, inferring: step.containerInference ?? true,
                scale: driver.pointScale, zIsPaintOrder: true) else { return nil }
        return ScrollStartCover.coversScreen(over.frame, screen: snapshot.screen) ? over : nil
    }

    /// **iOS の触る操作(tap・長押し・doubleTap・要素のドラッグ)を撃つ前に、対象の中心を覆う全面の層が消えるのを短く待つ**(閉じ始めた層を覆いと見て撃たずに赤にしない)。
    /// 待つのは、撃つ前に断る覆いが画面を収める層のときだけ = 断る手前の回に限る(覆いの無い大多数の tap には往復を足さない)。
    /// 待った結果は呼び手が撮り直した木・対象で続ける(待った後も層が残れば従来の断りが出る)。待たなかった回は nil
    func awaitClosingFullScreenLayer(_ element: ElementInfo, in snapshot: SnapshotResponse, step: FlowStep,
                                     phase: inout PhaseAccumulator) async throws -> ClosingLayerWait? {
        guard !isAndroid, let first = fullScreenCover(element, snapshot, step: step) else { return nil }
        let name = TapTargetGeometry.describe(first)
        let clock = ContinuousClock()
        let began = clock.now
        let deadline = began.advanced(by: .seconds(Self.closingFullScreenLayerWaitSeconds))
        var backoff = PollBackoff()
        var current = snapshot
        var currentElement = element
        while clock.now < deadline {
            var start = clock.now
            try await Task.sleep(for: backoff.nextDelay())
            phase.waitMs += DurationConversion.milliseconds(clock.now - start)
            start = clock.now
            current = try await freshSnapshot(.afterOwnMove)
            phase.snapshotMs += DurationConversion.milliseconds(clock.now - start)
            // 撃つと決めた要素を引き直す(セレクタの先頭へ乗り換えない)
            guard let (found, _) = SameTargetResolution.resolve(step: step, original: element,
                                                                originalElements: snapshot.elements, in: current) else {
                return ClosingLayerWait(element: nil, snapshot: current,
                                        note: "waited for the full-screen layer \(name) over the target to go away, and the target left the tree meanwhile")
            }
            currentElement = found
            if fullScreenCover(found, current, step: step) == nil {
                return ClosingLayerWait(element: found, snapshot: current,
                                        note: "waited \(DurationConversion.milliseconds(clock.now - began)) ms for the full-screen layer \(name) that covered the target to go away (it was closing)")
            }
        }
        return ClosingLayerWait(element: currentElement, snapshot: current,
                                note: "waited \(DurationConversion.milliseconds(clock.now - began)) ms for the full-screen layer \(name) over the target to go away, but it was still there")
    }
}
