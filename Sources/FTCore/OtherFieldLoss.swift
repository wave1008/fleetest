// OtherFieldLoss.swift
// 1つの欄へ打つ・消す間に、指定していない別の入力欄の中身が消えたか。読みは足さない(type の途中で元から撮っている木を比べるだけ)

import Foundation

enum OtherFieldLoss {
    struct Loss {
        let field: ElementInfo
        let priorCount: Int
    }

    /// ステップの間だけ持つ控え
    struct Watch {
        /// 置き換えの消去の前の木(打つ前の木は消去の後に撮り直されるので、比べる相手にならない)
        var beforeClear: [ElementInfo]?
        /// 足跡を残した段(読み返しの周回ごとに同じ足跡を積まない)
        var traced: Set<String> = []
    }

    static func hasOtherFilledInput(target: ElementInfo, in elements: [ElementInfo]) -> Bool {
        elements.contains {
            TypeReadback.isTextInput($0) && !TypeReadback.isTargetField($0, target: target) && !TypeReadback.normalizedValue(of: $0).isEmpty
        }
    }

    /// 前の木で中身があり、後の木で空と読めた、対象以外の入力欄。前の木で同じ欄が1つに決まらないもの・後の木に居ないものは数えない
    static func emptied(target: ElementInfo, before: [ElementInfo], after: [ElementInfo]) -> [Loss] {
        func same(_ a: ElementInfo, _ b: ElementInfo) -> Bool {
            if let identifier = a.identifier, !identifier.isEmpty { return b.identifier == identifier }
            return TypeReadback.sameUnidentifiedInput(a, b)
        }
        let filled = before.filter {
            TypeReadback.isTextInput($0) && !TypeReadback.isTargetField($0, target: target) && !TypeReadback.normalizedValue(of: $0).isEmpty
        }
        return filled.compactMap { was in
            guard before.filter({ TypeReadback.isTextInput($0) && same(was, $0) }).count == 1 else { return nil }
            let now = after.filter { TypeReadback.isTextInput($0) && same(was, $0) }
            guard now.count == 1, !TypeReadback.isTargetField(now[0], target: target),
                  TypeReadback.normalizedValue(of: now[0]).isEmpty else { return nil }
            return Loss(field: was, priorCount: TypeReadback.normalizedValue(of: was).count)
        }
    }
}

extension StepExecutor {
    /// 消した後・打った後の木を、打つ前の木と比べて足跡と注記に残す。最後に見た木の答えを注記にする
    /// (途中の木で空に見えただけの欄を言わない)
    func noteOtherFieldLoss(target: ElementInfo, before: [ElementInfo], after: [ElementInfo], stage: String) {
        let lost = OtherFieldLoss.emptied(target: target, before: before, after: after)
        guard let first = lost.first else {
            noteCodesThisStep.remove(.otherFieldEmptied)
            return
        }
        noteCodesThisStep.insert(.otherFieldEmptied)
        guard otherFieldWatch.traced.insert(stage).inserted else { return }
        let focus = after.first { $0.focused == true }
        trace(.otherFieldEmptied, [
            "after": stage, "target": TapTargetGeometry.describe(target), "field": TapTargetGeometry.describe(first.field),
            "priorCount": String(first.priorCount), "n": String(lost.count),
            "focused": focus.map { TapTargetGeometry.describe($0) } ?? "none",
        ])
    }

    /// 伏せ字の欄は値を読み返さないので、別の欄に中身があったときだけ1回読む(読めなければ何も言わない)
    func watchOtherFieldsAfterMaskedType(_ driver: AppDriver, element: ElementInfo, before: [ElementInfo],
                                         phase: inout PhaseAccumulator) async {
        guard OtherFieldLoss.hasOtherFilledInput(target: element, in: before) else { return }
        let clock = ContinuousClock()
        let start = clock.now
        let snap = try? await driver.snapshot()
        phase.snapshotMs += DurationConversion.milliseconds(clock.now - start)
        if let snap { noteOtherFieldLoss(target: element, before: before, after: snap.elements, stage: "type") }
    }
}
