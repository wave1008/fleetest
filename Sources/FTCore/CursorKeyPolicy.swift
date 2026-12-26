// 消去の途中で、カーソルを文書の末尾へ送るキー(⌘+↓)をいつ送るか。XCUITest ランナーが使う純粋関数

import Foundation

public enum CursorKeyPolicy {

    /// `keySwitchesKeyboard` = 送るとキーボードの出し方が変わる機種(iPad。`KeypadPopover` の doc)。
    /// `isTextView` は欄へのライブクエリなので、送る周で他の条件が決めなかったときだけ読む。
    /// `left` = いまの消し残り、`before` = [最初に読んだ値, 直近の木の値]、`refocusKeyDeferred` = 焦点を取り戻した直後の1回を見送った。
    ///
    /// - iPhone: 右端を押した2周目に、複数行の欄(型・改行・カーソルより後ろだけが残った形)へ送る。
    /// - iPad: 右端を押して消し直しても残った3周目以降に1回だけ(`alreadySent`)、**残りが前の値の末尾の一部**(= 消せる欄で、残りはカーソルより後ろにある)か、
    ///   見送った1回があるときだけ送る。「値が変わった」では見ない: Compose の検索欄は空になると読み上げの文を値として返し、
    ///   カーソルを動かしても消えない。実測(iPad Pro 11・iOS 27.3): 3行・1行の値はキー無しで消え、8行の値は残りにだけ要る
    public static func sendsOnResidual(round: Int, keySwitchesKeyboard: Bool, isTextView: @autoclosure () -> Bool, refocusKeyDeferred: Bool,
                                       alreadySent: Bool, left: String, before: [String]) -> Bool {
        guard !alreadySent, keySwitchesKeyboard ? round >= 3 : round == 2 else { return false }
        let leftBehindCursor = TypeReadback.leftAfterCursor([left] + before)
        if keySwitchesKeyboard { return refocusKeyDeferred || leftBehindCursor }
        return leftBehindCursor || TypeReadback.holdsLineBreak([left] + before) || isTextView()
    }
}
