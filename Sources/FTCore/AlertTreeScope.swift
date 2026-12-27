// アラートが前面にある間の木の範囲。**MCP(snapshotBody)と DSL(失敗レポートの要素一覧)が共有する**(DR-64:
// 背面の木を今の画面として見せると、読み手は押せない要素から次の手や原因を探してしまう)。
// システムアラート(SpringBoard)は木に載らないので呼び手が照会で知る。DSL は一覧ごと伏せ、MCP は閉じた後に使える操作要素だけを載せる。
// アプリ内のアラート(木の中の alert)はここで見つけ、その部分木だけを残す。

import Foundation

public enum AlertTreeScope {

    /// アプリの木の中の alert。いちばん手前 = 木の順で最後の1つ。**画面に描かれているものだけ**(枠が0・画面の外の
    /// alert は閉じた後の残りかもしれない。それで木を伏せると、読み手には押しても何も起きないアラートだけの画面が見え続ける)
    public static func frontInAppAlert(in snapshot: SnapshotResponse) -> ElementInfo? {
        front(of: ["alert"], in: snapshot)
    }

    /// 手前の alert と手前のアクションシート(`sheet` = UIAlertController の actionSheet)を**別々に**(在るものだけ)。
    /// **`/hittable` が中のボタンを引き当てない面の判定だけに使う**(カレンダーの削除確認シートで押せば届くのに引き当てられなかった)。
    /// 型ごとに取る = 両方が描かれているとき、木の順で後ろの片方だけを見ると、もう片方のボタンが除外から外れる。
    /// 閉じた後の古い面が新しい画面の裏に残っている形は見分けられない(塗り順が木に無い)。木を伏せる・ボタンを並べる側は alert のまま
    public static func frontInAppAlertAndActionSheet(in snapshot: SnapshotResponse) -> [ElementInfo] {
        [front(of: ["alert"], in: snapshot), front(of: ["sheet"], in: snapshot)].compactMap { $0 }
    }

    private static func front(of types: Set<String>, in snapshot: SnapshotResponse) -> ElementInfo? {
        snapshot.elements.last { isDrawn($0, of: types, screen: snapshot.screen) }
    }

    /// 描かれている alert 全部(「前から在ったか」を比べる側。いちばん手前に絞らない = 2枚重なったアラートの手前を閉じて
    /// 裏の1枚が見えた形を「新しく出た」と読まない)
    public static func drawnAlerts(in elements: [ElementInfo], screen: FTRect) -> [ElementInfo] {
        elements.filter { isDrawn($0, of: ["alert"], screen: screen) }
    }

    private static func isDrawn(_ element: ElementInfo, of types: Set<String>, screen: FTRect) -> Bool {
        types.contains(ElementInfo.normalizedType(element.type)) && element.frame.width > 0 && element.frame.height > 0
            && ScrollGeometry.intersection(element.frame, screen) != nil
    }

    /// アラートとその子孫だけの木(ref・枠はそのまま = 一覧の ref でそのまま押せる)
    public static func alertOnly(_ alert: ElementInfo, in snapshot: SnapshotResponse) -> SnapshotResponse {
        var only = snapshot
        only.elements = [alert] + subtree(of: alert, in: snapshot)
        return only
    }

    /// アラートの子孫のうち同じ窓の行。**オーバーレイの窓の行は深さでは見分けられず部分木に並ぶ**(`inOverlayWindow` の違いで外す)
    private static func subtree(of alert: ElementInfo, in snapshot: SnapshotResponse) -> [ElementInfo] {
        LocatorResolver.descendants(of: alert, in: snapshot.elements)
            .filter { ($0.inOverlayWindow == true) == (alert.inOverlayWindow == true) }
    }

    /// アラートの中の押せる要素のラベル(注記に並べる)。**アラートの枠に収まるものだけ** —— 入力欄つきの
    /// アラートではキーボード(予測変換の候補)が部分木に入り、ボタンとして並んでしまう
    public static func buttonLabels(of alert: ElementInfo, in snapshot: SnapshotResponse) -> [String] {
        buttonElements(of: alert, in: snapshot).compactMap { $0.label.map(SnapshotRenderer.displayText) }
    }

    /// `buttonLabels` と同じ集合の要素(ref つきで案内するため。ラベルとの対応が崩れないよう定義を1つにする)
    public static func buttonElements(of alert: ElementInfo, in snapshot: SnapshotResponse) -> [ElementInfo] {
        subtree(of: alert, in: snapshot)
            .filter { BridgeSnapshotThinning.operableTypes.contains($0.type) }
            .filter { TapTargetGeometry.contains(alert.frame, $0.frame) }
            .filter { $0.label.map(SnapshotRenderer.displayText).map { !$0.isEmpty } ?? false }
    }
}
