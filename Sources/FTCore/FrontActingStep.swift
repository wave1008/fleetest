// FrontActingStep.swift
// 対象を持たずに前面の何にでも効きうるステップの分類。止めた・居なくなったアプリへの門(StepExecutor+AppLeftRefusal)が使う純粋関数

import Foundation

enum FrontActingStep {
    /// セレクタ無しの打鍵・消去(焦点のある欄へ効く = 止めたアプリの後は前面の別の物に効く)
    static func typesIntoFocus(_ step: FlowStep) -> Bool {
        step.locator == nil && ["type", "clearInput"].contains(step.action ?? "")
    }

    /// 送り(`scrollDown()` 等 = scroll・`scrollToBottom()` 等 = scrollToEdge・`scrollTo`)。前面がアプリでないときに撃つと別のアプリの面を動かす
    static func sendsScrolls(_ step: FlowStep) -> Bool {
        ["scroll", "scrollToEdge", "scrollTo"].contains(step.action ?? "")
    }
}
