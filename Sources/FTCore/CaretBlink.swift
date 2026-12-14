// CaretBlink.swift
// 整定の待ちで、最後の変化がカーソルの点滅(焦点の欄の中の細い縦線)かを見分ける

import Foundation

enum CaretBlink {
    /// カーソルの幅の上限(pt。iOS のキャレットは 2pt 前後・Android は 2dp 前後)。欄の枠の外へのはみ出しの許容(pt)
    static let caretWidthCeilingPt = 4.0

    static let caretFieldSlackPt = 2.0

    static func isTextInputType(_ type: String) -> Bool {
        SnapshotRenderer.textInputTypes.contains(type)
    }

    /// カーソルの点滅と言える入力欄: 焦点の印のある欄、印が無ければ(CMP の iOS の in-app の木は付けない)キーボードが出ている間の
    /// 入力欄のうち変化を中に含むもの(キーボードが出ている = どれかの欄に焦点がある)
    static func caretField(for change: FTRect, in snapshot: SnapshotResponse, scale: Double) -> ElementInfo? {
        let inputs = snapshot.elements.filter { isTextInputType($0.type) }
        if let focused = inputs.first(where: { $0.focused == true }) {
            return isCaretBlink(change, inside: focused.frame, scale: scale) ? focused : nil
        }
        guard KeyboardWait.isShown(snapshot) else { return nil }
        return inputs.first { isCaretBlink(change, inside: $0.frame, scale: scale) }
    }

    /// 最後の変化の矩形が、焦点の欄の中に収まる細い縦線(カーソル)か。`scale` = 木の単位 1pt あたり(Android は px)
    static func isCaretBlink(_ change: FTRect, inside field: FTRect, scale: Double) -> Bool {
        let slack = caretFieldSlackPt * scale
        return change.width <= caretWidthCeilingPt * scale && change.height <= field.height + slack
            && change.x >= field.x - slack && change.y >= field.y - slack
            && change.x + change.width <= field.x + field.width + slack
            && change.y + change.height <= field.y + field.height + slack
    }
}
