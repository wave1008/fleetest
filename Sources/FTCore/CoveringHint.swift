// CoveringHint.swift
// 見つかったが覆われている対象への失敗文の添え書き(覆いの名指し。DSL の文言)

import Foundation

enum CoveringHint {
    /// `coveringHint` に、名指しを抑えたかを添えたもの(呼び手が注記 `occluderNamingSuppressed` を残す)
    static func coveringHintResult(element: ElementInfo?, elements: [ElementInfo], screen: FTRect,
                                   isAndroid: Bool, framework: AppUIFramework?) -> (hint: String, namingSuppressed: Bool) {
        coveringHintResult(element: element, elements: elements, screen: screen,
                           naming: OccluderNamingContext(isAndroid: isAndroid, framework: framework, paintRanks: nil))
    }

    /// `naming` に塗り順の答え(DR-235)を載せられる版
    static func coveringHintResult(element: ElementInfo?, elements: [ElementInfo], screen: FTRect,
                                   naming: OccluderNamingContext) -> (hint: String, namingSuppressed: Bool) {
        guard let element,
              // 容器の外へはみ出して描かれていない行は、覆われているのではなく描かれていない(
              // 固定領域の echo が「覆い」に見えるだけ)
              !TapTargetGeometry.isClippedAwayByItsContainer(element, in: elements),
              let chosen = OcclusionSuspicion.covering(element: element, in: elements, screen: screen)
        else { return ("", false) }
        // 塗り順が「覆いは奥」と答えた組は同じ枠の他の候補で見直す(DR-235)
        guard let cover = naming.reconsideredCover(chosen, target: element,
                                                   candidates: OcclusionSuspicion.coverings(element: element, in: elements,
                                                                                            screen: screen))
        else { return ("", false) }
        guard naming.mayName(cover, element) else { return ("", true) }
        // **`TapTargetGeometry.describe` と同じ「名指し」**。失敗文言に混ぜる
        // 説明であって、読み手がそのまま貼れるセレクタである保証はしない(エスケープ未対応)
        let label = cover.identifier.map { "#\($0)" } ?? cover.label.map { "\"\($0)\"" } ?? cover.type
        guard naming.knowsFront(cover, element, in: elements) else {
            return (" (the target's frame overlaps that of \(label); this screen does not tell which of the two is drawn"
                + " in front)", false)
        }
        return (" (the target is covered by \(label))", false)
    }
}
