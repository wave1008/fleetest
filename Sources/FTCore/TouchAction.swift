// TouchAction.swift
// 操作名(DSL の action)の分類。純粋関数

import Foundation

public enum TouchAction {

    /// **指で触る操作か**(縁にまたがった要素を寄せてから撃つ対象)。`select` は掴むだけ、
    /// `type` は入力欄が動くと厄介なので含めない(中心が容器の外に落ちた欄だけ `liftCoveredTarget` が送る)
    public static func interactsByTouch(_ action: String) -> Bool {
        // holdStart は指を下ろす操作(press と同じ)。holdEnd は何も送らないので含めない
        action == "tap" || action == "press" || action == "doubleTap" || action == "holdStart"
    }
}
