// FrontAlertTarget.swift
// 前面のシステムアラートとステップの対象の関係(決めるのは StepExecutor.frontAlertTarget(of:…))

import Foundation

enum FrontAlertTarget: Equatable {
    /// アラートの中に対象は無い・在っても操作の相手とは言えない(題名の文字・予備の節だけの一致)= アプリの要素を指している
    case none
    /// アラートの木でだけ解ける = シナリオがアラートを操作している(ドライバ切替が拾う)
    case alertOnly
    /// 両方の木で解け、アラートの側は押せるボタン。`button` の ref はアラートの木を撮った直後だけ有効
    case buttonOverTwin(button: ElementInfo, title: String?)

    static func == (a: FrontAlertTarget, b: FrontAlertTarget) -> Bool {
        switch (a, b) {
        case (.none, .none), (.alertOnly, .alertOnly): return true
        case (.buttonOverTwin(let x, let s), .buttonOverTwin(let y, let t)): return x.ref == y.ref && s == t
        default: return false
        }
    }
}
