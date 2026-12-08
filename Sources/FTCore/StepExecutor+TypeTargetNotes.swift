import Foundation

extension StepExecutor {
    /// setSliderValue の失敗に添える(DSL の文言。MCP は MCPServer+GesturesTools に別の文言を持つ)
    static let valueLessSemanticsSliderNote =
        ". XCUITest sees this slider only as an element with no value (a custom-drawn slider, as Flutter and Compose Multiplatform publish them);"
        + " in inapp-boost mode the in-app bridge reads the slider itself and can adjust it — a range slider then shows its two thumbs as separate"
        + " sliders, to be named one at a time"

    /// 曖昧なスライダーの断りの末尾(DSL の文言。MCP は別の文言)。候補自身の id があればそれ(`#id`)・子孫で入れ物に id があれば `#id >> .slider[n]`・
    /// それ以外は使えるラベルで書く。どちらも無い候補は載せない(全部無ければ名指せないと言う)
    static func ambiguousSliderNaming(containerIdentifier: String?, candidates: [SliderTarget.Candidate]) -> String {
        let named: [String] = candidates.compactMap { candidate in
            let now = candidate.value.map { " (now \($0))" } ?? ""
            if let own = candidate.identifier, !own.isEmpty { return "#\(own)" + now }
            if let ordinal = candidate.ordinal, let id = containerIdentifier { return "#\(id) >> .slider[\(ordinal)]" + now }
            if let label = candidate.label { return "\"\(label)\"" + now }
            return nil
        }
        guard !named.isEmpty else { return ". None of them has an id or a usable label, and the container has no id to count them from, so none can be named by a selector" }
        return ": " + named.joined(separator: ", ")
    }

    /// 入力欄の型(type の対象として複数一致を数えるもの)
    static let inputFieldTypes: Set<String> = ["textField", "secureTextField", "searchField", "textView"]

    /// 既に値のある欄へ追記する注記に添える一文: セレクタが同じ画面の入力欄に複数当たり、先頭へ打った。
    /// 標準アプリのリマインダーは行ごとに題名の欄 `textField "タイトル"` を持ち、`.textField&&タイトル` が残っていた行の欄に追記し続けた。
    /// 添字・相対の指定があるとき・1つしか当たらないときは空(注記を増やさない)
    static func severalFieldsMatchedNote(_ step: FlowStep, in elements: [ElementInfo]) -> String {
        guard let locator = step.locator, locator.index == nil, locator.relative?.isEmpty ?? true,
              let matched = LocatorResolver.resolvedCandidates(locator, elements: elements) else { return "" }
        let fields = matched.filter { inputFieldTypes.contains($0.type) }.count
        guard fields > 1 else { return "" }
        return " — the selector matches \(fields) input fields on this screen and this typed into the first one;"
            + " if you meant a new or other field, narrow the selector (an id, or [n])"
    }
}
