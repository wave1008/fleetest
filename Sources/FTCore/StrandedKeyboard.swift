import Foundation

/// iOS で、キーボードが出ているのに焦点の欄が無い形(検索の確定の後などに残る)の判定。DSL と MCP が共有する
public enum StrandedKeyboard {
    /// 木のどの要素も焦点を申告していない。**木に載らない隠し入力欄・Web の欄が焦点を持つ形とは見分けられない**ので、
    /// これだけで操作を撃たない(撃つのは閉じることを頼まれて、画面のタップで閉じなかった後だけ)。注記は事実だけを言う。
    /// 要素の上限で切れた木でも答える(操作できる要素は最後まで残す間引きなので、焦点の欄が切られるのは稀。地図の画面は切れるのが普通)
    public static func isStranded(_ snapshot: SnapshotResponse) -> Bool {
        KeyboardWait.isShown(snapshot) && !snapshot.elements.contains { $0.focused == true }
    }

    static let manualRemedy = "Close it with the app's own control, or tap the input field the keyboard belongs to and run"
        + " hideKeyboard() again; if neither works, relaunch the app (its screen state is lost)"
}
