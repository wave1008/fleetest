// StepActionTraits.swift
// DSL の操作名から決まる性質(`scroll:` を書けるか・findImage 系か・当たり判定の断りに向きの案内を渡すか)

import Foundation

enum StepActionTraits {
    /// DSL で `scroll:` を書ける操作(tap・hold・type・clearInput)
    static func acceptsScrollArgument(_ action: String?) -> Bool {
        coveredTouchAcceptsScroll(action) || action == "type" || action == "clearInput"
    }

    static func isFindImageAction(_ action: String) -> Bool {
        action == "findImage" || action == "findImages" || action == "existImage"
    }

    /// DSL で `scroll:` を書ける触る操作(tap・hold = holdStart)。シート・パネルの覆いを探索が避けるのはこれだけ(`searchTouchBlock`)
    static func coveredTouchAcceptsScroll(_ action: String?) -> Bool {
        action == "tap" || action == "holdStart"
    }

    /// 当たり判定の断りに渡すステップ: `scroll:` を書いた手だけ渡す(書いた向きの案内)。書いていない手は nil =
    /// `scroll:` を勧めない(塗り順の無い木の探索は当たり判定を見ないので、足しても同じ断りになる)
    static func hitTestRemedyStep(_ step: FlowStep) -> FlowStep? { step.direction != nil ? step : nil }
}
