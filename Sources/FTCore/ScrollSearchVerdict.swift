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

    /// 払いの始点(`start`)が、ブリッジが申告したモーダルの枠のどれの中にもないとき true。
    /// 枠が画面全体のシートなら始点は必ず枠の中 = 掛からない(シートの中の一覧を探す探索を止めない)
    static func startsOutsideModalScope(_ scope: ModalScopeCover, at start: (x: Double, y: Double)) -> Bool {
        scope.droppedCount > 0 && !scope.frames.isEmpty
            && !scope.frames.contains { $0.containsClosed(x: start.x, y: start.y) }
    }

    /// 探索が送るものがモーダルの外か。①容器を名指した探索はその枠がどのモーダルの枠にも収まらないとき ②名指していなければ
    /// (ブリッジの既定の送り = どの容器を送るかはブリッジが決める)木のスクロール容器が1つも枠に収まらないとき(どれを送っても裏を動かす)
    /// ③スクロール容器も無ければ払いの始点で見る。**点では見ない** —— 背面の一覧の中央・画面の中央がダイアログの枠に入り、門を素通りした
    static func searchesOutsideModalScope(_ scope: ModalScopeCover, container: FTRect?, scrollables: [FTRect],
                                          start: (x: Double, y: Double)) -> Bool {
        guard scope.droppedCount > 0, !scope.frames.isEmpty else { return false }
        func insideModal(_ r: FTRect) -> Bool { scope.frames.contains { TapTargetGeometry.contains($0, r) } }
        if let container { return !insideModal(container) }
        if !scrollables.isEmpty { return !scrollables.contains(where: insideModal) }
        return startsOutsideModalScope(scope, at: start)
    }

    /// 対象が木に無くモーダルが開いていて、探索がモーダルの外を送るとき、払わずに断る文。
    /// Compose のポップアップの層は外の操作で閉じ、払った後の探索は背面の要素を押す(誤った成功)
    static func modalStartRefusal(locator: String, container: FTRect?, start: (x: Double, y: Double), modalHint: String) -> String {
        let what = container.map { "the scroll area to search at \(StepExecutor.traceRectText($0)) is" }
            ?? "the search swipe would begin at (\(Int(saturating: start.x)),\(Int(saturating: start.y))),"
        return "element not found: \(locator) — scroll search not started: \(what) outside the open modal's frame, and scrolling"
            + " behind it can dismiss the modal and then act on what is behind it (nothing was swiped)" + modalHint
    }

    /// `modal-gate` の足跡の facts(枠は `;` 区切り)
    static func modalGateFacts(_ scope: ModalScopeCover, container: FTRect?, scrollables: [FTRect], start: (x: Double, y: Double),
                                refused: Bool) -> [String: String] {
        var facts = ["dropped": String(scope.droppedCount), "frames": scope.frames.map { StepTraceFormat.frame($0) }.joined(separator: ";"),
                     "scrollables": scrollables.map { StepTraceFormat.frame($0) }.joined(separator: ";"), "refused": StepTraceFormat.bool(refused),
                     "start": StepTraceFormat.number(start.x) + "," + StepTraceFormat.number(start.y)]
        if let container { facts["container"] = StepTraceFormat.frame(container) }
        return facts
    }
}
