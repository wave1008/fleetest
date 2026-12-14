// アプリの木が空で、前面にシステムの UI(アプリの外。写真の選択シート等)が出ているときの失敗文の言い分(判定は1箇所・呼び手が呼ぶ)

import Foundation

public enum SystemUIOverEmptyTree {

    /// 言ってよい形か = 最後の読みの木が空で、このステップでシステムの UI を待った事実(注記 `waited-for-system-ui`)がある。
    /// 木が空なだけでは言わない(起動直後・メニューが閉じる間・全画面のキーボードも空の木)
    public static func applies(_ snapshot: SnapshotResponse?, waitedForSystemUI: Bool) -> Bool {
        waitedForSystemUI && snapshot.map(EmptyTreeAbsence.isEmpty) == true
    }

    /// 事実の節。待っても閉じる印は無い(「閉じている途中」と言わない)
    public static let fact = "the app's screen tree is empty because system UI in front of the app (outside the app, such as a photo picker)"
        + " is covering it, so nothing in the app could be checked"

    /// 対処の行
    public static let remedy = "Close or answer that system UI first — waiting will not bring the app's screen tree back"
}
