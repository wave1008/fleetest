// EmptyTreeAbsence.swift
// 要素 0 個の木を「無い」の根拠にしない判定。notExist・件数の検証・分岐の条件(DSL)と FTRuntime の読み直しが共有する純粋関数

import Foundation

public enum EmptyTreeAbsence {

    /// **要素が 0 個の木は「無い」の根拠にしない**(起動直後の木は要素 0 個で来ることがある。RN の `launchApp()` の 3ms 後の
    /// 1枚で `notExist` が緑になった)。画面が本当に空かどうかは木からは分からない = 待って読み直し、上限まで空なら通さない。
    /// iPad のテンキーの吹き出しだけの木も、アプリの要素は 0 個 = 同じ扱い(`KeypadPopover`)。
    /// 打ち切り(`truncatedCount`)・部分的な木(`TreeCoverage`)とは別の事実
    public static func isEmpty(_ snapshot: SnapshotResponse) -> Bool {
        snapshot.elements.isEmpty || KeypadPopover.hidesApp(snapshot)
    }

    /// 空の間に読み直すべき木か = `isEmpty` かつ、全画面のキーボードが窓ごと隠した木・テンキーの吹き出しだけの木ではない
    /// (隠した木は閉じるまで要素が戻らないので読み直さない)
    public static func isAwaitingRead(_ snapshot: SnapshotResponse) -> Bool {
        isEmpty(snapshot) && KeyboardWait.fullScreenKeyboardHidingTree(snapshot) == nil && !KeypadPopover.hidesApp(snapshot)
    }
}
