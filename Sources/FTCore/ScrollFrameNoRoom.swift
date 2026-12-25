// 書き手が名指した scrollFrame に、払いを置ける幅が残っていない(DR-386)。画面全体を払うとシートが閉じる・別の一覧が動くので、
// 払わずに失敗で止める。ツールが内部で借りた枠・スコープから推定した枠は対象外(従来どおりブリッジ既定の払い)。

import Foundation

/// 書き手が名指した scrollFrame の、失敗文に出す名前(`#id` 等)。矩形(MCP の ref)なら nil
struct NamedScrollFrame: Equatable {
    let name: String?

    /// 枠を書いていないステップは nil
    init?(_ step: FlowStep) {
        guard step.scrollFrame != nil || step.scrollFrameRect != nil else { return nil }
        name = step.scrollFrame.map { FTSelector.serialize(primary: $0, fallbacks: []) }
    }

    /// 矩形で持つ枠(MCP の ref・行を囲む容器・XCUITest の木で解いた枠)を、キーボードを閉じて組み直された木の同じ要素の枠へ替える。
    /// 同じ要素を1つに決められなければそのまま(セレクタの枠は毎回解き直すので触らない)
    static func reframed(_ step: FlowStep, before: SnapshotResponse, after: SnapshotResponse) -> FlowStep {
        guard let rect = step.scrollFrameRect else { return step }
        let same = before.elements.filter { ContainerGeometry.sameFrame($0.frame, rect) }
        guard let old = same.first(where: { $0.scrollable == true }) ?? same.first else { return step }
        let matches = after.elements.filter {
            $0.type == old.type && $0.identifier == old.identifier && ($0.scrollable == true) == (old.scrollable == true)
        }
        guard matches.count == 1 else { return step }
        var reframed = step
        reframed.scrollFrameRect = matches[0].frame
        return reframed
    }
}

/// 失敗の素性(`StepFailureKindProviding`)は名乗らない —— 合う種類が無い(引数の検査でもブリッジの断りでもない)ので欄ごと省く
struct ScrollFrameNoRoom: Error, LocalizedError, Equatable {
    let name: String?
    let frame: FTRect
    /// 枠のうち指を置ける部分(画面・キーボード・手前の層で切った後)。残っていなければ nil
    let reachable: FTRect?
    /// 書き手が余白の比を指定したか(対処に余白を挙げるのはこのときだけ)
    let marginsGiven: Bool
    /// キーボードを閉じようとした結果の事実(閉じなかった・閉じても余地が無い・閉じたら画面が変わった)
    var keyboardFact: String?

    static func reachable(_ frame: FTRect, in viewport: FTRect) -> FTRect? {
        ScrollGeometry.intersection(frame, viewport).flatMap { $0.width > 0 && $0.height > 0 ? $0 : nil }
    }

    /// 失敗の本文(`what` = 送らなかった操作の名前)
    func message(what: String) -> String {
        let named = name.map { "scrollFrame \"\($0)\"" } ?? "the scrollFrame"
        let room = reachable.map { "only \(Int(saturating: $0.width))x\(Int(saturating: $0.height)) of it can be touched" }
            ?? "none of it can be touched"
        return "\(named) \(StepTraceFormat.rect(frame)) has no room to swipe in: \(room)"
            + (keyboardFact.map { ", and \($0)" } ?? "")
            + ". This \(what) was not sent — over the whole screen it could close a sheet or move another list."
            + FailureTextLayout.remedyLine("Bring more of the scrollFrame into view first (expand the sheet it sits in, or scroll the area around it)"
                + (marginsGiven ? ", or lower startMarginRatio / endMarginRatio" : "")
                + ". Leave scrollFrame out only if a swipe over the whole screen is what you want.")
    }

    var errorDescription: String? { message(what: "swipe") }
}

extension StepExecutor {
    /// 名指しの枠で軌跡を作れなかった払いの出口。キーボードが枠を隠しているなら(人と同じく)閉じて静止した木で作り直し、
    /// それでも作れなければ投げて止める(1本も送っていない)。返す木は閉じた後のもの = 以後のキーボードの判定はこれで行う
    func framedPathOrStop(_ noRoom: ScrollFrameNoRoom, direction: FTSwipeDirection, intent: FTSwipeIntent,
                          in snapshot: SnapshotResponse?, step: FlowStep?,
                          phase: inout PhaseAccumulator) async throws -> (path: FTSwipePath, snapshot: SnapshotResponse) {
        guard let snapshot, let step else { throw noRoom }
        let after = try await closeKeyboardHidingNamedFrame(noRoom, in: snapshot, step: step, phase: &phase)
        keyboardClosedBeforeSwipe = after
        var framed = NamedScrollFrame.reframed(step, before: snapshot, after: after)
        framed.direction = direction.rawValue
        let path = scrollPath(step: framed, intent: intent, in: after)
        var still = scrollFrameNoRoomThisStep ?? noRoom
        scrollFrameNoRoomThisStep = nil
        guard let path else {
            still.keyboardFact = "closing the soft keyboard did not make room"
            throw still
        }
        return (path, after)
    }

    /// 枠を隠しているキーボードを副作用の無い手段で閉じ、静止した木を返す。閉じる物が無い・閉じない・閉じたら画面が変わった回は投げる。
    /// 探索は閉じた後の木で対象を探し直してから払う(閉じて見えた対象を、確かめずに払って通り過ぎない)
    func closeKeyboardHidingNamedFrame(_ noRoom: ScrollFrameNoRoom, in snapshot: SnapshotResponse, step: FlowStep,
                                       phase: inout PhaseAccumulator) async throws -> SnapshotResponse {
        // 画面の外の枠はキーボードを閉じても見えない = 触らない
        guard KeyboardWait.isShown(snapshot), ScrollFrameNoRoom.reachable(noRoom.frame, in: snapshot.screen) != nil else { throw noRoom }
        var stopped = noRoom
        let closing = try await closeKeyboardWithoutSideEffects(step: step, phase: &phase)
        if case .notClosed(let tried) = closing {
            stopped.keyboardFact = "the soft keyboard on screen could not be closed (\(tried))"
            throw stopped
        }
        let after = try await settledSignature(phase: &phase).snapshot
        guard case .closed(let closedNote, _, _) = closing else { return after }
        // iOS の閉じるタップがダイアログの幕等を叩いて画面を変えた回は払わない(`keyboardCloseStoppedSearch` と同じ判定。Android は窓の縮みで見ない)
        if !isAndroid, let keyboard = KeyboardOcclusion.resolve(reported: snapshot.keyboardFrame, in: snapshot.elements, screen: snapshot.screen).frame {
            let gone = Self.allElementsGoneAfterKeyboardClose(keyboard: keyboard, before: snapshot, after: after)
            if !gone.isEmpty {
                stopped.keyboardFact = "after the step \(closedNote), \(gone.count) element(s) that were above the keyboard"
                    + " (\(gone.prefix(3).joined(separator: ", "))) are gone, so the screen may have changed"
                throw stopped
            }
        }
        if pendingScrollFrameNote == nil {
            pendingScrollFrameNote = "the soft keyboard left no room to swipe inside the scrollFrame, so the step \(closedNote) before swiping"
        }
        return after
    }
}
