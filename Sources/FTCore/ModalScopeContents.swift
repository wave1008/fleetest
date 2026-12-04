// ModalScopeContents.swift
// 木の `modalScope`(モーダルの枠)の中に残った要素の選び出し(失敗文の添え書きの材料。判定は合否に使わない)。呼び手は StepExecutor+TypeClear.swift

import Foundation

enum ModalScopeContents {
    /// モーダルの枠(`modalScope.frames`)の中心に入る、押せる型で、書ける id(`SelectorNaming.isWritableIdentifier`)を持ち、
    /// ラベルも値も無い要素(木の順)。`modalScope` が無ければ空
    static func labellessOperables(in snapshot: SnapshotResponse) -> [ElementInfo] {
        guard let scope = snapshot.modalScope else { return [] }
        return snapshot.elements.filter { e in
            guard BridgeSnapshotThinning.operableTypes.contains(e.type),
                  let id = e.identifier, !id.isEmpty, SelectorNaming.isWritableIdentifier(id),
                  (e.label ?? "").isEmpty, (e.value ?? "").isEmpty else { return false }
            return scope.frames.contains { $0.contains(e.frame) }   // FTRect.contains = 中心点
        }
    }

    /// 失敗文に挙げる id の上限(件)。根拠: アラート・ダイアログのボタンは多くて 3〜4 個で、それより多いモーダル(一覧のシート)は
    /// 名前を並べても対象を絞れない。超えた分は「, …」とだけ言う
    static let listedIdLimit = 4
}
