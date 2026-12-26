// iPad の数字の欄が出すテンキーの吹き出し(ポップオーバー)だけが読めている木の判定と言い分(判定は1箇所・文言の組み立ては呼び手)

import Foundation

public enum KeypadPopover {

    /// UIKit のキーの並びの名前。**普通のキーボードの中にも同じ名前がある**が、そちらは `.keyboard` の部分木ごと木に載らない
    public static let layoutIdentifier = "UIKeyboardLayoutStar Preview"

    /// 木がテンキーの吹き出しだけ = アプリの要素が1つも読めていない。XCUITest は吹き出しの間、裏を木に出さず、`.keyboard` も出さない
    /// (iPad Pro 11・iOS 27.3)。iPadOS が「ハードウェアキーボードを使っている」と見なした後の数字の欄で出る(本物のキー1つで
    /// 切り替わり、OS の再起動まで続く)。in-app の木には出ない
    public static func hidesApp(_ snapshot: SnapshotResponse) -> Bool { frame(snapshot) != nil }

    /// 上の形のときの吹き出しの枠。アプリの要素が1つでもあれば nil
    public static func frame(_ snapshot: SnapshotResponse) -> FTRect? {
        guard let first = snapshot.elements.first,
              snapshot.elements.allSatisfy({ $0.identifier == layoutIdentifier }) else { return nil }
        return first.frame
    }

    /// 吹き出しを閉じるために叩く点 = 左右の広い側の空きの中央・高さは吹き出しの中央。吹き出しの外への最初のタッチは
    /// 吹き出しが閉じることに使い、裏のアプリへ渡さない(UIKit)。どちらの側にも指1本ぶん(44pt)の空きが無ければ nil
    public static func dismissPoint(popover: FTRect, screen: FTRect) -> (x: Double, y: Double)? {
        let left = popover.x - screen.x
        let right = (screen.x + screen.width) - (popover.x + popover.width)
        // 縁の飾り(矢印・影)を避ける
        guard max(left, right) >= 44 else { return nil }
        let x = right >= left ? popover.x + popover.width + right / 2 : screen.x + left / 2
        return (x, popover.y + popover.height / 2)
    }

    /// 事実の節
    public static let fact = "iPadOS is showing the number pad as a popover, and while it is open the screen tree holds only"
        + " the popover, so nothing in the app could be checked"

    /// 対処の行(DSL)。inapp-boost モードでも、スコープの照会(DR-199)が XCUITest の木を読んだ回に出る。そこでは hideKeyboard が
    /// 吹き出しを見ない(`closeKeypadPopoverIfShown`)ので、効くモードを添える
    public static let remedy = "Close the number pad first (hideKeyboard() does it in xcuitest mode), then check again. iPadOS keeps"
        + " using the popover until the device is restarted"
}
