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

    /// 注記が無くても言える形 = in-app の木が空で、同じ時点のアプリの XCUITest の木に要素がある(in-app ブリッジが読まない物が前に出ている)。
    /// 登録の手がアラートを押したのが前のステップで、選択シートが出て木が空になったのが次のステップの形を拾う。
    /// 何が出ているか(アプリの外か・待てば閉じるか)は言わない: 写真の選択シートと閉じかけの SwiftUI の Menu はどちらも in-app の木を空にする
    public static func xcuitestReadsInFront(inApp: SnapshotResponse?, xcuitest: SnapshotResponse?) -> Bool {
        guard let inApp, EmptyTreeAbsence.isEmpty(inApp), let xcuitest else { return false }
        return !EmptyTreeAbsence.isEmpty(xcuitest)
    }

    /// 上の形の事実の節(覆いとは言い切らない = 読み上げの仕組みにだけ出る描き方が画面を占めても同じ形になる)。名指すのは XCUITest の木の先頭の、呼び名(id・ラベル)を持つ要素2つまで
    public static func xcuitestFact(_ xcuitest: SnapshotResponse) -> String {
        let named = xcuitest.elements
            .filter { !($0.identifier ?? "").isEmpty || !($0.label ?? "").isEmpty }
            .prefix(2).map(TapTargetGeometry.describe)
        return "the in-app screen tree is empty, while XCUITest reads \(xcuitest.elements.count) element(s) in the app"
            + (named.isEmpty ? "" : " (" + named.joined(separator: ", ") + ")")
            + ": what is on the screen is something the in-app bridge cannot read (for example a system sheet shown over the app),"
            + " so nothing in the app could be checked"
    }

    /// 上の形の対処の行(待てば戻るかは言わない)
    public static let xcuitestRemedy = "Close or answer what is shown there first (see the failure screenshot), then check again"

    /// 操作・exist 系の失敗文へ足す節(モーダルの申告が無い空の木でも言う。tap と exist で同じ文 = 割れない)
    public static func emptyTreeClause(inApp: SnapshotResponse?, xcuitest: SnapshotResponse?) -> String? {
        guard let xcuitest, xcuitestReadsInFront(inApp: inApp, xcuitest: xcuitest) else { return nil }
        return " — the screen tree had 0 elements at the last read: " + xcuitestFact(xcuitest)
            + FailureTextLayout.remedyLine(xcuitestRemedy)
    }
}
