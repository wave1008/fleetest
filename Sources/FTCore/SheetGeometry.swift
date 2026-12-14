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

    /// 幾何が合い、かつ**シートと言える材料がある**矩形。**幾何だけではシートと読まない** —— 下端まで伸びて上端が画面の上 1/4 より下から
    /// 始まる一覧は、シートの無い画面(選択モード・読み込み中の本文の一覧、横向きの固定ヘッダの下の本文)にも普通にあり、
    /// 幾何は区別できない(実測 E2EY-RN の選択モード・読み込みの状態、E2EY-Flutter・RN の横向き A11)
    public static func isPlausibleSheet(frame: FTRect, in snapshot: SnapshotResponse) -> Bool {
        looksLikeBottomSheet(frame: frame, screen: snapshot.screen) && hasSheetEvidence(in: snapshot)
    }

    /// **利用者が `scrollFrame:` で名指した枠**を、探索の中でシートとして広げるドラッグ(`sheetExpandDrag`)を試してよいか。材料(`hasSheetEvidence`)は
    /// 求めない —— 背面を操作できる半開きのシート(E2EY-CMP の xcuitest)は申告・グラバー・暗幕のどれも木に無く、求めると広げずに赤になった。
    /// 名指しの枠だけ・広がったかを後で確かめるので、材料の無い画面で誤って引いても注記は出ない。横向きはグラバーがあるときだけ(本文の一覧と区別できない)
    public static func mayExpandNamedFrame(_ frame: FTRect, in snapshot: SnapshotResponse) -> Bool {
        looksLikeBottomSheet(frame: frame, screen: snapshot.screen)
            && (snapshot.screen.width <= snapshot.screen.height || grabber(in: snapshot) != nil)
    }

    /// 木に**シートの材料**があるか(判定は1箇所)。どれか1つ: モーダルの申告(`modalScope` = iOS の in-app が申告するモーダル・
    /// Compose のポップアップの層)・グラバー(`grabber`)・全面を覆う押せる幕(暗幕。`ScrollStartCover.hasFullScreenTouchable`)。
    /// どれも木に無い画面は、幾何が合ってもシートと読まない(シートの注記と、MCP のシートを広げる自動の操作の引き金になるため。DR-258)
    public static func hasSheetEvidence(in snapshot: SnapshotResponse) -> Bool {
        snapshot.modalScope != nil || grabber(in: snapshot) != nil
            || ScrollStartCover.hasFullScreenTouchable(in: snapshot)
    }

    /// `scrollFrame` 未指定のときの、**申告された(scrollable)容器だけ**からの判定
    /// (推測まで混ぜると全画面リストでも鳴る)
    public static func declaredSheetExists(in snapshot: SnapshotResponse) -> Bool {
        snapshot.elements.contains {
            $0.scrollable == true && isPlausibleSheet(frame: $0.frame, in: snapshot)
        }
    }

    /// シートの一覧の**見えている高さ** = 画面と重なる部分の高さ(重ならなければ 0)。伸び縮みはこれで言う ——
    /// 素の枠の高さだと、画面の下へはみ出した一覧(E2EY-RN の半分のシートの `#list_queue` 568..1176)が広がらなくても
    /// 306 → 608 に「伸びた」と読み、事実と違う「the sheet was expanded」を言った。DSL の探索と MCP の救済が共有する
    public static func visibleHeight(_ frame: FTRect, screen: FTRect) -> Double {
        ScrollGeometry.intersection(frame, screen)?.height ?? 0
    }

    /// シートを広げた後に一覧が伸びたか(引数はどちらも `visibleHeight`)。+1 は同じ高さの描画の揺らぎ(pt/px)。
    /// 測れなかったときの倒し方は呼び手ごとに違う(DSL = 伸びていない・MCP = 救済を奪わない)ので、ここでは持たない
    public static func expansionGrew(beforeVisibleHeight: Double, afterVisibleHeight: Double) -> Bool {
        afterVisibleHeight > beforeVisibleHeight + 1
    }
}

extension SheetGeometry {
    /// **半開きシートを広げるドラッグ**(探索が半開きシートの中で1度も動かずに止まったときに1回だけ撃つ)。
    /// 探索の送りは短く遅い(容器基準・速度 50pt/s)ので、一覧の上の払いを先にシートの伸縮へ使う作り
    /// (Compose の ModalBottomSheet・SwiftUI の detents)では、しきい値に届かず元の高さへ戻って「動かない」になる
    /// (E2EY-CMP のシート S0020・XCUITest: 64pt を 1.3 秒で払って毎回戻った。同じ容器の中で 166pt を 0.3 秒で払うと
    /// 全開になった)。始点は容器の下端(画面下端の a11y 空白帯は避ける)・終点は容器の上端 = 容器の高さぶん。
    /// **利用者が scrollFrame で指した容器の中だけを払う**(当てずっぽうに画面を動かさない)。
    /// 払える距離が無ければ nil
    /// `bottomGestureBand` は Android の下端のジェスチャ帯の高さ(px。iOS・3 ボタンは 0)。**帯の中から払うとホームへ抜ける**
    /// (E2EY-Flutter のシート S0020: 床が iOS の pt の空白帯 48 のままで、Android の px の木では帯 84px の中 = y 2375 から払い、
    /// ランチャーが前面になった)ので、大きいほうを床にする
    static func sheetExpandDrag(container: FTRect, screen: FTRect,
                                bottomGestureBand: Double) -> (x: Double, fromY: Double, toY: Double)? {
        let fromY = min(container.y + container.height - 1,
                        screen.y + screen.height - max(ScrollGeometry.bottomUncoveredBand, bottomGestureBand) - 1)
        let toY = container.y + 1
        guard fromY - toY >= minSheetExpandDistance else { return nil }
        return (container.x + container.width / 2, fromY, toY)
    }

    /// これより払える距離が短ければ撃たない(pt)。探索の1本(実測 64pt)より短い払いでは広げられない
    static let minSheetExpandDistance: Double = 64

    /// シートを広げるドラッグの後に一覧が伸びたか(`before` は画面と交わった枠)。判定は `SheetGeometry.expansionGrew`(MCP の救済と共有)。
    /// 広げた後の容器が引けなければ伸びていない
    static func sheetExpandGrew(before: FTRect, after: FTRect?, screen: FTRect) -> Bool {
        guard let after else { return false }
        return SheetGeometry.expansionGrew(beforeVisibleHeight: SheetGeometry.visibleHeight(before, screen: screen),
                                           afterVisibleHeight: SheetGeometry.visibleHeight(after, screen: screen))
    }
}
