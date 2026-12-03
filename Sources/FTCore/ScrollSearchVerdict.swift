// ScrollSearchVerdict.swift
// スクロール探索の失敗の判定と文(注記側と文言側で同じ条件を使う・払う前に断る門)。呼び手は StepExecutor+ScrollSearch.swift

import Foundation

enum ScrollSearchVerdict {
    /// 「半開きのシートの中で止まった」(注記 `sheet-collapsed` と失敗文のシート展開ヒント)を言う条件の**唯一の定義**。
    /// MCP は注記でシートを広げる自動の操作へ分岐するので、注記側と文言側が別々に持つと食い違う。
    /// シートは縦の概念(横の探索には出さない)・覆いの下のままだった対象には出さない(一覧はシートの中ではなく裏)
    static func sheetCollapsed(stoppedUnmoving: Bool, containerIsPartialHeight: Bool, found: Bool,
                               vertical: Bool, targetStayedCovered: Bool) -> Bool {
        !found && stoppedUnmoving && containerIsPartialHeight && vertical && !targetStayedCovered
    }

    /// 払いの始点が全面の押せる幕の上のとき、その名指し(失敗文が「端に着いた」と言わないための材料)。
    /// 注記(`StepExecutor.noteScrimStart`)と同じ門: Android・枠なしの払い・利用者が枠を書いていない
    static func scrimStartName(isAndroid: Bool, path: FTSwipePath?, hasScrollFrame: Bool, in snapshot: SnapshotResponse,
                               finger: FTSwipeDirection, intent: FTSwipeIntent) -> String? {
        guard isAndroid, path == nil, !hasScrollFrame else { return nil }
        let start = ScrollStartCover.androidDefaultSwipeStart(finger: finger, intent: intent, screen: snapshot.screen)
        return ScrollStartCover.coveringScrim(in: snapshot, at: start).map(TapTargetGeometry.describe)
    }

    /// 始点が幕の上だった探索が「動かなくなった」ときの括弧書き。中身が止まったのは端のせいではなく、払いが幕に落ちて
    /// シート・ダイアログを閉じたせいかもしれない(閉じた後の木は変わらない)ので、端とは言わない
    static func scrimStartStopped(name: String) -> String {
        " (the swipe started on \(name), a full-screen touchable, so it may have dismissed a sheet or dialog —"
            + " the content stopped moving after that, which may be the sheet closing rather than the list ending, and raising maxSwipes will not help;"
            + " if one was dismissed, reopen it and name the list inside it with scrollFrame:)"
    }

    /// 点(`start`。XCUITest の木の救済が押す点)が、ブリッジが申告したモーダルの枠のどれの中にもないとき true
    static func startsOutsideModalScope(_ scope: ModalScopeCover, at start: (x: Double, y: Double)) -> Bool {
        scope.droppedCount > 0 && !scope.frames.isEmpty
            && !scope.frames.contains { $0.containsClosed(x: start.x, y: start.y) }
    }

    /// 探索が送るものがモーダルの外か。①容器を名指した探索はその枠がどのモーダルの枠にも収まらないとき ②名指していなければ
    /// (ブリッジの既定の送り = どの容器を送るかはブリッジが決める)木の申告された送れる容器が1つも枠に収まらないとき。
    /// **申告された容器が無ければ掛ける** —— in-app の木はモーダルの裏の要素を外すので、申告が無い = モーダルの中に送れる物が無い。
    /// それでもブリッジの既定の送り(自前描画は画面中央を含む要素への AX の scroll)は裏の一覧まで辿って動かし、Compose のダイアログが
    /// 閉じた(E2E-CMP のダイアログ 85,403 232x96・`modal-watch` で1本目の送りの直後に申告が消えた 3/3)。**点では見ない** ——
    /// ダイアログが画面中央に載ると門を素通りした。反例の形(E2EX-CMP のシート 0,0 402x893 の中の一覧)は中の容器を申告する
    static func searchesOutsideModalScope(_ scope: ModalScopeCover, container: FTRect?, scrollables: [FTRect]) -> Bool {
        guard scope.droppedCount > 0, !scope.frames.isEmpty else { return false }
        func insideModal(_ r: FTRect) -> Bool { scope.frames.contains { TapTargetGeometry.contains($0, r) } }
        if let container { return !insideModal(container) }
        return !scrollables.contains(where: insideModal)
    }

    /// 対象が木に無くモーダルが開いていて、探索がモーダルの外を送るとき、払わずに断る文。
    /// Compose のポップアップの層は外の操作で閉じ、払った後の探索は背面の要素を押す(誤った成功)
    static func modalStartRefusal(locator: String, container: FTRect?, scrollables: [FTRect], modalHint: String) -> String {
        let what = container.map { "the scroll area to search at \(StepExecutor.traceRectText($0)) is outside the open modal's frame" }
            ?? (scrollables.isEmpty ? "nothing inside the open modal is reported as a scroll area (if a list inside it scrolls, name it with scrollFrame:)"
                : "the scroll areas on the screen (\(scrollables.map { StepExecutor.traceRectText($0) }.joined(separator: ", "))) are outside the open modal's frame")
        return "element not found: \(locator) — scroll search not started: \(what), and scrolling"
            + " behind it can dismiss the modal and then act on what is behind it (nothing was swiped)" + modalHint
    }

    /// `modal-gate` の足跡の facts(枠は `;` 区切り)
    static func modalGateFacts(_ scope: ModalScopeCover, container: FTRect?, scrollables: [FTRect], refused: Bool) -> [String: String] {
        var facts = ["dropped": String(scope.droppedCount), "frames": scope.frames.map { StepTraceFormat.frame($0) }.joined(separator: ";"),
                     "scrollables": scrollables.map { StepTraceFormat.frame($0) }.joined(separator: ";"), "refused": StepTraceFormat.bool(refused)]
        if let container { facts["container"] = StepTraceFormat.frame(container) }
        return facts
    }

    /// 探索の始めに開いていたモーダル(`start`)が、今の木(`now`)で**閉じた**と言えるか。申告が消えた(外した要素なし)だけでは言わない ——
    /// 全画面のカバーは呈示元の view を階層から外すので、開いたまま申告が消える。**もとのモーダルの枠の外の要素が木に戻った**ときだけ閉じたと読む
    /// (CMP のダイアログ・メニューは閉じると背面の要素が枠の外に戻る)。探索の止め(`modalClosedBySearchResult`)と XCUITest の木の救済が共有する
    static func modalGone(start: ModalScopeCover, now: SnapshotResponse) -> Bool {
        guard (now.modalScope?.droppedCount ?? 0) == 0, !start.frames.isEmpty else { return false }
        return now.elements.contains { e in
            e.frame.width > 0 && e.frame.height > 0 && !start.frames.contains { TapTargetGeometry.contains($0, e.frame) }
        }
    }
}
