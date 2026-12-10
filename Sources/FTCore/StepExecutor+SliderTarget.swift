import Foundation

// setSliderValue の撃つ前の段(StepExecutor+Actions.swift の case "setSliderValue" から分けた)。
// 入れ物の中のスライダーへ寄せる・複数なら撃たずに断る・Android は木でスライダーか(iOS はスイッチ・文字入力だけ)・範囲の外かを撃つ前に言う(判定は MCP と共有 = SliderTarget)
extension StepExecutor {
    struct SliderRefusal: Error {
        let outcome: StepOutcome
    }

    func sliderTargetOrRefusal(element: ElementInfo, snapshot: SnapshotResponse, step: FlowStep,
                               wanted: Double) -> Result<ElementInfo, SliderRefusal> {
        let target: ElementInfo
        switch SliderTarget.resolve(element, in: snapshot.elements) {
        case .target(let resolved): target = resolved
        case .ambiguous(let count, let sliders, let areDescendants):
            return .failure(SliderRefusal(outcome: StepOutcome(status: .failed(
                "setSliderValue: \(element.identifier.map { "#\($0)" } ?? element.type) holds \(count) sliders,"
                    + " so which one to move is ambiguous and nothing was sent. Name one slider"
                    + Self.ambiguousSliderNaming(containerIdentifier: element.identifier,
                                                 candidates: SliderTarget.candidates(of: sliders, areDescendants: areDescendants))))))
        }
        if !isAndroid, SliderTarget.iosHasNoSlider(target: target) {
            return .failure(SliderRefusal(outcome: StepOutcome(status: .failed(
                "setSliderValue: \(element.identifier.map { "#\($0)" } ?? element.type) is a \(target.type), not a slider,"
                    + " so nothing was sent"))))
        }
        if isAndroid {
            if SliderTarget.androidHasNoSlider(element: element, target: target, in: snapshot.elements) {
                return .failure(SliderRefusal(outcome: StepOutcome(status: .failed(
                    "setSliderValue: \(element.identifier.map { "#\($0)" } ?? element.type) is not a slider in the tree — neither it"
                        + " nor anything at its position has the slider type or a range there, so nothing was sent"))))
            }
            if let refusal = SliderTarget.outOfRangeRefusal(target, wanted: wanted) {
                return .failure(SliderRefusal(outcome: StepOutcome(status: .failed("setSliderValue \(step.text ?? "") failed: \(refusal)"))))
            }
        }
        return .success(target)
    }
}
