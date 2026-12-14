// ScrollSearchRemedy.swift
// スクロール探索が見つけられなかったときの失敗文に足す対処の文(呼び手が文言を持つ。判定は含めない)

import Foundation

public enum ScrollSearchRemedy {
    /// 半開のボトムシートの中で止まった探索の総称ヒント(失敗文の末尾)。**MCP はシート展開の救済を撃った回にこれを
    /// 失敗文から外す**(救済が同じことを試して結果を名指ししているので、残すと「3回目もうまくいかない」の直後に
    /// 「広げて再試行」と言う矛盾になる)
    public static let halfOpenSheet = FailureTextLayout.remedyLine("If the list sits inside a half-open bottom sheet, expand the sheet first"
        + " (drag its grabber upward) and retry.")
}
