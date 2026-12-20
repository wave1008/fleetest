// setPickerValue の失敗文(判定は呼び手 `StepExecutor+Actions` の case "setPickerValue" が持つ)。

import Foundation

extension StepExecutor {
    /// 対象が pickerWheel でなかったときの断りの文。**木に pickerWheel が1つも無いとき**は「ホイールを名指せ」と言わない
    /// (従えない対処文。Flutter の CupertinoPicker のように、独自描画のホイールは pickerWheel として木に出ない)
    static let menuOrSegmentTypes: Set<String> = ["button", "segmentedControl", "menuItem", "radioButton"]

    static func setPickerValueNotAWheelMessage(element: ElementInfo, treeHasPickerWheel: Bool) -> String {
        let head = "setPickerValue needs a pickerWheel (an iOS picker wheel or an Android NumberPicker), but the selector"
            + " resolved to a \(element.type)\(element.label.map { " \"\($0)\"" } ?? "")."
        // 掴んだ物がスライダーなら、ホイールの話(払って回せ)は従えない = setSliderValue を案内する(型は要素の型そのもの)
        if element.type == "slider" {
            return head + FailureTextLayout.remedyLine("Use setSliderValue for a slider")
        }
        if treeHasPickerWheel {
            return head + " Name the wheel itself (for example .pickerWheel with an index, or its #id), not the picker around it"
        }
        // 押して開くメニューのボタン・押して選ぶ分割の項目(SwiftUI の Picker(.menu) / Picker(.segmented))はホイールではない =
        // 「ホイールを回せ」は従えない。選ぶ手は tap
        if Self.menuOrSegmentTypes.contains(element.type) {
            return head + " This is not a wheel picker, so there is nothing to turn" + FailureTextLayout.remedyLine(
                "Choose the item by tapping: tap the menu button to open it and then tap the item (for example tap(\"#picker\")"
                + " then tap(\"item\")), or tap the segment itself for a segmented picker")
        }
        return head + " The screen tree has no pickerWheel at all (a wheel drawn by a custom or cross-platform widget, such as"
            + " Flutter's CupertinoPicker, is not exposed as one), so this picker cannot be set by value — turn it with"
            + " swipe or drag on the wheel and read the result back"
    }
}

extension StepExecutor {
    /// setPickerValue の後で他の輪が動いたときの注記(戻した輪 / 戻していない・戻せなかった輪)。両方空なら nil
    /// ft_batch で落ち着き確認を省いて続けたピッカーの手の間に、どの手も合わせていない輪が変わった(最後の手が言う。`pickerRunBaseline`)
    static func pickerRunChangeNote(_ changes: [PickerValueMatch.WheelChange]) -> String? {
        changes.isEmpty ? nil : "another picker wheel changed during these picker steps: "
            + changes.map { "\"\($0.before)\" → \"\($0.after)\"" }.joined(separator: ", ")
    }

    static func pickerCarryNote(_ restored: [PickerValueMatch.WheelChange], _ remaining: [PickerValueMatch.WheelChange]) -> String? {
        var parts: [String] = []
        if !restored.isEmpty {
            parts.append("turning it moved another picker wheel, set back: "
                + restored.map { "\"\($0.after)\" → \"\($0.before)\"" }.joined(separator: ", "))
        }
        if !remaining.isEmpty {  // 何が動かしたかは木から言えない(繰り上がり・日の詰め・連動する輪)ので事実だけ
            parts.append("another picker wheel changed while turning this one: "
                + remaining.map { "\"\($0.before)\" → \"\($0.after)\"" }.joined(separator: ", "))
        }
        return parts.isEmpty ? nil : parts.joined(separator: " / ")
    }
}
