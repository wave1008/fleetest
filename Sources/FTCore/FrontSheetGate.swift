// 木に sheet の型の要素(アプリ自身のアクションシート・確認ダイアログ)が前面にあるとき、その外を探す探索を払う前に断る判定(純粋関数)。
// 申告(`modalScope`)を持たない木(XCUITest の木)の関所。申告のある木は `ScrollSearchVerdict.searchesOutsideModalScope` が見る

import Foundation

enum FrontSheetGate {
    /// 前面の面として数える型(1か所)。**alert は含めない**: アプリ自身のアラートは `AlertTreeScope` が名指す
    static let types: Set<String> = ["sheet"]

    enum Verdict: Equatable {
        case clear
        /// `target` = 木に居た対象の枠(木に居なければ nil)
        case refuse(sheet: FTRect, target: FTRect?)
    }

    /// いちばん手前の sheet(木の順で最後)。**画面に描かれているものだけ**(枠が0・画面の外は閉じた後の残りかもしれない)
    static func frontSheet(in snapshot: SnapshotResponse) -> ElementInfo? {
        snapshot.elements.last {
            types.contains(ElementInfo.normalizedType($0.type)) && $0.frame.width > 0 && $0.frame.height > 0
                && ScrollGeometry.intersection($0.frame, snapshot.screen) != nil
        }
    }

    /// 払う前に断るか。**断る**のは前面に sheet があり、探す対象が sheet の外にある(木に居ない・中心が sheet の枠の外)とき。
    /// 払いが sheet を閉じて裏の対象を押す(誤った緑)ため。**断らない**: sheet が無い / 申告のあるモーダル(別の関所) /
    /// 対象の中心が sheet の枠の中 / 名指しの容器(`scrollFrame:`)が sheet の枠の中(利用者が sheet の中を送ると言っている)
    static func verdict(_ snapshot: SnapshotResponse, target: ElementInfo?, namedContainer: FTRect?) -> Verdict {
        guard snapshot.modalScope == nil, let sheet = frontSheet(in: snapshot) else { return .clear }
        if let namedContainer, TapTargetGeometry.contains(sheet.frame, namedContainer) { return .clear }
        if let target, sheet.frame.containsClosed(x: target.frame.centerX, y: target.frame.centerY) { return .clear }
        return .refuse(sheet: sheet.frame, target: target?.frame)
    }

    /// 断りの文。`ScrollSearchVerdict.modalStartRefusal`(申告のあるモーダルの関所)と同じ形: 始めない理由・払うと閉じて裏を触る・何も払っていない + 対処
    static func refusal(headline: String, locator: String, sheet: FTRect) -> String {
        "\(headline): \(locator) — scroll search not started: a sheet (the app's own action sheet or confirmation dialog) is in front at"
            + " \(StepTraceFormat.rect(sheet)) and the target is outside it, and scrolling behind it can dismiss the sheet and then act on"
            + " what is behind it (nothing was swiped)"
            + FailureTextLayout.remedyLine("If the target is behind the sheet, close it first; if it is inside, name the scroll area inside it with scrollFrame:")
    }

    /// `modal-gate` の足跡の facts
    static func facts(sheet: FTRect, target: FTRect?) -> [String: String] {
        var facts = ["kind": "sheet-element", "frames": StepTraceFormat.frame(sheet), "refused": "true"]
        if let target { facts["target"] = StepTraceFormat.frame(target) }
        return facts
    }
}
