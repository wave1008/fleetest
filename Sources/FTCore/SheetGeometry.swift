// SheetGeometry.swift
// 半開きボトムシートの幾何判定(スクロール探索・scroll の注記・MCP が共有する)

import Foundation

/// 半開きボトムシートの幾何判定の唯一の定義元。**判定は1箇所** —— `scrollFrame` 明示時
/// (対象の容器そのもの)と未指定時(申告された scrollable 要素からの推測)のどちらもここを通す。
///
/// 高さ比だけの判定(容器の高さが画面の 15〜80%)は**位置を見ない**ため、下端が画面下端から離れた
/// 固定高リストや、シートの無い通常画面の容器にも同じ高さ比のものがあり誤って発火する
/// (実測: 逆走査で見つかった探索・シートの無いホーム画面の `tap` の両方に
/// `sheet-collapsed` が付いた)。ボトムシートは「下端が画面下端に接し、上端が画面の上のほうに
/// 無い」という**位置**が本質なので、これを主判定にする
public enum SheetGeometry {
    /// 下端が画面下端からこれ以上(**ちょうどを含む**)離れていたら「別の chrome(タブバー等)が下に居る」とみなし
    /// 対象外にする(pt/dp)。根拠: iOS のホームインジケータの標準セーフエリアが 34pt
    /// (`BridgeDTO.bottomChromeClearance` の内訳と同じ実測系列)—— これを超える隙間は
    /// 「シートが画面下端まで伸びていない」ことの印であって、量子化の揺らぎではない
    public static let bottomEdgeTolerance: Double = 34
    /// 上端がこの比率より上(画面の上のほう)にあれば全画面寄りの容器とみなし対象外にする。
    /// 半開きシートは画面下半分から現れるものなので、上から 1/4 より上に上端があるなら
    /// 「シートというより本文そのもの」と判定する
    public static let topMinRatioOfScreen: Double = 0.25

    /// 1つの矩形が半開きボトムシートの幾何に合うか
    public static func looksLikeBottomSheet(frame: FTRect, screen: FTRect) -> Bool {
        guard screen.height > 0 else { return false }
        let bottomGap = (screen.y + screen.height) - (frame.y + frame.height)
        guard bottomGap < bottomEdgeTolerance else { return false }
        return (frame.y - screen.y) > screen.height * topMinRatioOfScreen
    }

    /// 半開きシートのグラバー。**名前で特定できるときだけ**返す。下半分に居るものだけを対象にする
    /// (既に上まで開いているグラバーを更に引いても広がらず、実装によっては閉じる)。`isPlausibleSheet` 専用 ——
    /// 画面を動かす呼び手は `draggableSheetGrabber`
    public static func grabber(in snapshot: SnapshotResponse) -> ElementInfo? {
        snapshot.elements.first { element in
            let name = ((element.identifier ?? "") + " " + (element.label ?? "")).lowercased()
            guard name.contains("grabber") else { return false }
            return element.frame.centerY > snapshot.screen.height * 0.3
        }
    }

    /// 払った枠 `region` が半開きのシート(`looksLikeBottomSheet`)で、ドラッグしてよいつまみがあればそのつまみ(scroll の「動かなかった」の注記)。
    /// 形(幾何 + 上端に載ったつまみ)からの推定で、案内だけに使う(画面は動かさない)。半開きのシートは中身を広げるまで動かさず、
    /// 送りの刻み(容器の半分)では次の段まで届かずに戻ることがある(観測: Apple マップの場所カードで 188pt の送りは戻り、227pt のドラッグは全開)
    public static func halfOpenSheetGrabber(region: FTRect, in snapshot: SnapshotResponse) -> ElementInfo? {
        guard looksLikeBottomSheet(frame: region, screen: snapshot.screen) else { return nil }
        return draggableSheetGrabber(in: snapshot)
    }

    /// **ドラッグしてよい**グラバー: `grabber` に加えて、半開きシートの幾何(`looksLikeBottomSheet`)を満たす要素の**上端の縁**に
    /// 載っていること(縁の幅はグラバー自身の高さ = シートの上端の y がグラバーの縦の範囲に入る・横はシートの内側)。
    /// 名前だけで撃つと、行の並べ替えの取っ手・分割ビューのつまみなど自前で `grabber` と名付けた部品を画面の上まで引きずる
    /// (取り消せない)。実アプリの半開きシート(コーパス ios-home / ios-place / ios-maps_station / ios-maps_transit_steps)は
    /// どれもシートの容器の上端がグラバーの縦の範囲に入る。**名前だけの `grabber` は「シートらしさ」の判定(`isPlausibleSheet`)
    /// 専用** —— 画面を動かす呼び手はこちらを使う
    public static func draggableSheetGrabber(in snapshot: SnapshotResponse) -> ElementInfo? {
        snapshot.elements.first { candidate in
            let name = ((candidate.identifier ?? "") + " " + (candidate.label ?? "")).lowercased()
            guard name.contains("grabber"),
                  candidate.frame.centerY > snapshot.screen.height * 0.3 else { return false }
            let g = candidate.frame
            return snapshot.elements.contains { sheet in
                let s = sheet.frame
                return sheet.ref != candidate.ref
                    && looksLikeBottomSheet(frame: s, screen: snapshot.screen)
                    && g.y <= s.y && s.y <= g.y + g.height
                    && s.x <= g.x && g.x + g.width <= s.x + s.width
            }
        }
    }

    /// 幾何が合い、かつ**シートと言える印がある**矩形。**横向き(幅 > 高さ)では位置だけでシートと読まない** ——
    /// 固定のヘッダ・タブの下の本文の一覧は下端が画面の下端に接し上端が上 1/4 より下になるのが普通で、幾何は区別できない
    /// (実測 E2EY-Flutter・RN の A11: 隙間 0 の本文の一覧に「半開のボトムシートなら広げて」が付いた)。
    /// 横向きではグラバーが木にあるときだけシートと読む。縦向きは従来どおり幾何だけ
    public static func isPlausibleSheet(frame: FTRect, in snapshot: SnapshotResponse) -> Bool {
        guard looksLikeBottomSheet(frame: frame, screen: snapshot.screen) else { return false }
        return snapshot.screen.width <= snapshot.screen.height || grabber(in: snapshot) != nil
    }

    /// `scrollFrame` 未指定のときの、**申告された(scrollable)容器だけ**からの判定
    /// (推測まで混ぜると全画面リストでも鳴る)
    public static func declaredSheetExists(in snapshot: SnapshotResponse) -> Bool {
        snapshot.elements.contains {
            $0.scrollable == true && isPlausibleSheet(frame: $0.frame, in: snapshot)
        }
    }
}
