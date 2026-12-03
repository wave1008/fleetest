// setPickerValue の失敗文(判定は呼び手 `StepExecutor+Actions` の case "setPickerValue" が持つ)。

import Foundation

extension StepExecutor {
    /// 対象が pickerWheel でなかったときの断りの文。**木に pickerWheel が1つも無いとき**は「ホイールを名指せ」と言わない
    /// (従えない対処文。Flutter の CupertinoPicker のように、独自描画のホイールは pickerWheel として木に出ない)
    static func setPickerValueNotAWheelMessage(element: ElementInfo, treeHasPickerWheel: Bool) -> String {
        let head = "setPickerValue needs a pickerWheel (an iOS picker wheel or an Android NumberPicker), but the selector"
            + " resolved to a \(element.type)\(element.label.map { " \"\($0)\"" } ?? "")."
        if treeHasPickerWheel {
            return head + " Name the wheel itself (for example .pickerWheel with an index, or its #id), not the picker around it"
        }
        return head + " The screen tree has no pickerWheel at all (a wheel drawn by a custom or cross-platform widget, such as"
            + " Flutter's CupertinoPicker, is not exposed as one), so this picker cannot be set by value — turn it with"
            + " swipe or drag on the wheel and read the result back"
    }
}
