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

    /// キーを送っても消し残りが減らなかった周に、カーソルをなるべく後ろへ置くために押す点(欄の見えている部分の右下)。押せなければ nil。
    /// キーは届かないことがある: 仮想のキーボードをつないだ後、アプリがキーの受け口を登録しない起動があり、⌘+↓ は2回とも SpringBoard へ渡る
    /// (Flutter・iOS 27.3。文字と削除キーは同じ回でも届く)。最後の行がキーボードの裏でも、見えている行の末尾まで消せば残りの行が上がる。
    /// 別の押せる要素の下なら押さない(別の物を押す)。`field` を丸ごと包む要素(容器)は別の物に数えない
    public static func lastLineTapPoint(field: FTRect, keyboard: FTRect?, elements: [ElementInfo]) -> (x: Double, y: Double)? {
        let bottom = min(field.y + field.height, coveredTop(keyboard: keyboard, elements: elements) ?? .infinity)
        let x = field.x + field.width - edgeInset, y = bottom - edgeInset
        guard y > field.y else { return nil }
        let blocked = elements.contains { e in
            let f = e.frame
            let isPressable = e.clickable == true || ElementInfo.normalizedType(e.type) == "button"
            let holdsField = f.x <= field.x && f.y <= field.y && f.x + f.width >= field.x + field.width && f.y + f.height >= field.y + field.height
            return isPressable && !TypeReadback.isTextInput(e) && !holdsField
                && x >= f.x && x <= f.x + f.width && y >= f.y && y <= f.y + f.height
        }
        return blocked ? nil : (x, y)
    }

    /// 欄の右端の、縦の中央。中央がキーボードの裏なら見えている部分の右下(`lastLineTapPoint`)。全部裏なら nil
    public static func rightEdgeTapPoint(field: FTRect, keyboard: FTRect?, elements: [ElementInfo]) -> (x: Double, y: Double)? {
        let y = field.y + field.height / 2
        if let top = coveredTop(keyboard: keyboard, elements: elements), y >= top {
            return lastLineTapPoint(field: field, keyboard: keyboard, elements: elements)
        }
        return (field.x + field.width - edgeInset, y)
    }

    /// キーボードが覆い始める高さ。申告の枠はキーの面だけで、すぐ上の予測変換の帯を含まない(実測: 申告 583・帯の上端 538)。
    /// 帯を押すとカーソルは動かず候補が入りうるので、接している部品まで広げる(ホスト側は `KeyboardOcclusion`)
    static func coveredTop(keyboard: FTRect?, elements: [ElementInfo]) -> Double? {
        guard let keyboard else { return nil }
        // 横向きの XCUITest は縦の座標系のままの枠(844x390 の画面で 164,75 44x694)を混ぜる。画面(= キーボードの下端)以上の高さの部品は数えない
        // (`KeyboardOcclusion.isPlausibleKeyboard` と同じ向き。数えると見えている欄まで「裏」と読み、押さない)
        let parts = elements.filter { $0.identifier.map(BridgeAPI.keyboardWindowMarkers.contains) ?? false }.map(\.frame)
            .filter { $0.height < keyboard.y + keyboard.height }
            .sorted { $0.y > $1.y }
        return parts.reduce(keyboard.y) { top, f in
            f.height > 0 && f.y + f.height >= top - 1 && f.y < top ? f.y : top
        }
    }

    /// 欄の縁から内側へ入れる量(pt)。右端を押す手(ランナーの `tapFieldEndIfHittable`)と同じ値
    static let edgeInset = 4.0
}

/// 空と読めた欄への当て推量の削除(読めない空白への備え)を省いてよいか。打鍵は欄でなくアプリの入力先へ届くので、入力先が
/// まだ前の欄を向いていると、前の欄の末尾を消す(Flutter で、パスワード欄への `type` の間に前の欄の8文字 = 削除の本数ぶんが消えた)
public enum BlindDeletePolicy {
    /// Web の書式を付けられる欄(contenteditable)は、空でも詰め物の改行を1つ持ち、XCUITest の値は "\n" になる(削除では消えない)。
    /// 本物の改行は削除で消えるので、**欄の右端を押してから(2周目)消しても減らなかった**ときだけ詰め物とみなす
    public static func isWebFillerBreak(_ text: String, isTextView: Bool, rounds: Int, stagnantRounds: Int, onWebPage: () -> Bool) -> Bool {
        text == "\n" && isTextView && rounds >= 2 && stagnantRounds >= 1 && onWebPage()
    }

    /// Web の欄は空白だけの中身も値に出る(`TypeReadback.whitespaceOnlyValueIsReadable`)ので、値が無ければ空。空の欄で削除を
    /// 受けると前の欄へ戻るページ(桁ごとの確認コード)があり、当て推量の削除が前の桁を消す。値がプレースホルダと同じ形はどちらか
    /// 決まらないのでここでは空と言わない
    public static func isKnownEmptyWebField(value: String?, onWebPage: () -> Bool) -> Bool {
        (value ?? "").isEmpty && onWebPage()
    }

    /// 伏せ字の欄は空白も伏せ字で値に出る(実測: Flutter・React Native・Compose・SwiftUI で空白3つが `•••`)ので、値が空なら中身は無い。
    /// 例外はプレースホルダ自体が伏せ字の並びの欄(`••••••`)= 値がどちらか決まらないので、空と言わない
    public static func isKnownEmpty(isMasked: Bool, value: String?, placeholder: String?) -> Bool {
        guard isMasked else { return false }
        guard let value, !value.isEmpty else { return true }
        return value == placeholder && !value.allSatisfy { "•●∙·*＊".contains($0) }
    }
}
