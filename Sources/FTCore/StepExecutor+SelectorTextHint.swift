// 指定の書き方そのもの(`id=2` の形)が画面の文字になっている回の案内(判定は `LocatorResolver.selectorTextShownAsLabel`)

import Foundation

extension StepExecutor {
    /// 失敗は対処の行で `text=` を案内する。「無い」で通った notExist・countIs 0 は合否を変えずに注記だけ立てる
    func annotatedWithSelectorTextOnScreen(_ status: StepResult.Status, step: FlowStep) -> StepResult.Status {
        guard let tree = lastTreeThisStep,
              let written = LocatorResolver.selectorTextShownAsLabel(
                  [step.locator].compactMap { $0 } + (step.fallbacks ?? []), in: tree.elements),
              LocatorResolver.resolve(step: step, in: tree) == nil else { return status }
        if case .failed(let message) = status {
            return .failed(message + FailureTextLayout.remedyLine(
                "An element on the screen has the label \"\(written)\"; to match it as text, write text=\(written)"))
        }
        if status.isSuccess, step.assert == "notExists" || (step.assert == "count" && step.expectedCount == 0) {
            noteCodesThisStep.insert(.selectorTextOnScreen)
        }
        return status
    }
}
