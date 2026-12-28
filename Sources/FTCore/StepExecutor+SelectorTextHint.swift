// 指定の書き方そのもの(`id=2` の形)が画面の文字になっている回の案内(判定は `LocatorResolver.selectorTextShownAsLabel`)

import Foundation

extension StepExecutor {
    /// 失敗は対処の行で `text=` を案内する。「無い」で通った notExist・countIs 0 は合否を変えずに注記だけ立てる
    func annotatedWithSelectorTextOnScreen(_ status: StepResult.Status, step: FlowStep) -> StepResult.Status {
        let absencePassed = status.isSuccess && (step.assert == "notExists" || (step.assert == "count" && step.expectedCount == 0))
        if absencePassed, let tree = lastTreeThisStep, !step.locatorChain.isEmpty,
           step.locatorChain.allSatisfy({ LocatorResolver.referenceIsAbsent($0, in: tree.elements, screen: tree.screen) }) {
            noteCodesThisStep.insert(.absenceReferenceMissing)
        }
        if case .failed(let message) = status, let tree = lastTreeThisStep,
           let hint = countSelectorHint(step) ?? fieldValueHint(step, in: tree) {
            return .failed(message + FailureTextLayout.remedyLine(hint))
        }
        guard let tree = lastTreeThisStep,
              let written = LocatorResolver.selectorTextShownAsLabel(
                  [step.locator].compactMap { $0 } + (step.fallbacks ?? []), in: tree.elements),
              LocatorResolver.resolve(step: step, in: tree) == nil else { return status }
        if case .failed(let message) = status {
            return .failed(message + FailureTextLayout.remedyLine(
                "An element on the screen has the label \"\(written)\"; to match it as text, write text=\(written)"))
        }
        if absencePassed {
            noteCodesThisStep.insert(.selectorTextOnScreen)
        }
        return status
    }

    /// `countIs` に番号・相対セレクタを書いた(番号は数に効かない・相対は1つを選ぶ)
    private func countSelectorHint(_ step: FlowStep) -> String? {
        guard step.assert == "count" else { return nil }
        if step.locatorChain.contains(where: { $0.index != nil }) {
            return "countIs does not apply the [n] in the selector: it counts every match. To check that there is no n-th match, use notExist"
        }
        guard step.expectedCount ?? 0 > 1, step.locatorChain.contains(where: { !($0.relative ?? []).isEmpty }) else { return nil }
        return "A relative selector picks one element, so countIs never counts more than 1 for it. Count inside a container instead (#list >> label)"
    }

    /// ラベルで指した文字が、入力欄の値として画面にある(ラベルの指定は値に一致しない)
    private func fieldValueHint(_ step: FlowStep, in tree: SnapshotResponse) -> String? {
        let written = step.locatorChain.filter { $0.label != nil && $0.id == nil && $0.value == nil && ($0.scope ?? []).isEmpty && ($0.relative ?? []).isEmpty }
        guard !written.isEmpty, LocatorResolver.resolve(step: step, in: tree) == nil else { return nil }
        for field in tree.elements where SnapshotRenderer.textInputTypes.contains(field.type) {
            guard let value = field.value, !value.isEmpty, field.label != value else { continue }
            var asLabel = field
            asLabel.label = value
            guard written.contains(where: { LocatorResolver.resolvedCandidates($0, elements: [asLabel])?.isEmpty == false }) else { continue }
            let name = field.identifier.map { "#\($0)" } ?? ".\(field.type)"
            return "The text is the value of the input field \(name), and a label does not match a value;"
                + " check it with select(\"\(name)\").valueIs(…), or write value=\(value)"
        }
        return nil
    }
}
