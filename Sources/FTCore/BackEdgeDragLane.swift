// back() の左端エッジスワイプの高さを決める。interactive pop が成立しない画面では同じタッチが道筋の下の要素へ渡り、
// 高さの真ん中に固定していた頃は SwiftUI の画面で道筋が横切るボタン(送信・モーダルを出すボタン)が押されて ✅ だった
// (26周目 iultra F1/F2: 6/6・back を wait に替えた対照は 0/6。始点 x=1 はボタンの外 = 押下になる仕組みは材料不足)。
// 道筋(x: fromX〜toX)が押せる要素の枠を横切らない高さを、真ん中から外へ順に探す。空きが無ければ nil = 呼び手は真ん中で撃って
// `StepNote.backCrossedTappables` を注記する(撃たないと戻れる画面の back() まで効かない。戻る身振りの無い最初の画面では行を押しうる = DR-292)

import Foundation

public enum BackEdgeDragLane {
    /// 試す高さ(画面の高さに対する比)。interactive pop は高さに依らず成立するので、真ん中から外へ 5% ずつ。
    /// 上下 25% は外す(ナビゲーションバー・タブバー・ホームインジケータの帯 = 別の身振りに取られる)
    static let fractions: [Double] = [0.5, 0.45, 0.55, 0.4, 0.6, 0.35, 0.65, 0.3, 0.7, 0.25, 0.75]
    /// キーボードが出ていて上の高さが全部塞がったときだけ試す上の帯。横向きの編集画面(874x402)では 25〜50% が欄とボタン・
    /// 55% から下がキーボードで塞がり、要素だけで決め直すとキーボードの中(0.55)を選んで効かなかった。横向きの iPhone は
    /// ステータスバーが無く、ナビゲーションバーのボタンは押せる要素として同じく避ける
    static let keyboardBlockedFractions: [Double] = [0.2, 0.15]
    /// 指の当たりの余白(pt)。枠の上下にこれだけ離れていない高さは「横切る」とみなす
    static let fingerSlop: Double = 8

    /// nil = 道筋が押せる要素の枠・出ているキーボードの枠を横切らない高さが無い。
    /// `keyboard` = 出ているキーボードの実効矩形(`KeyboardOcclusion.resolve(...).frame`。画面の外の申告は nil)。キーボードの上で撃つと
    /// 効かない(横向きの編集画面で 0.55 の高さがキーボードの中)
    public static func y(elements: [ElementInfo], screen: FTRect, fromX: Double, toX: Double, keyboard: FTRect? = nil) -> Double? {
        let operable = elements.filter { KeyboardDismissPoint.unsafeTypes.contains($0.type) }
        for fraction in fractions + (keyboard == nil ? [] : keyboardBlockedFractions) {
            let y = screen.y + screen.height * fraction
            let crosses = operable.contains { element in
                let f = element.frame
                guard f.width > 0, f.height > 0 else { return false }
                let vertical = y >= f.y - fingerSlop && y <= f.y + f.height + fingerSlop
                let horizontal = f.x < toX && f.x + f.width > fromX
                return vertical && horizontal
            }
            let underKeyboard = keyboard.map { k in
                k.width > 0 && k.height > 0 && y >= k.y - fingerSlop && y <= k.y + k.height + fingerSlop
                    && k.x < toX && k.x + k.width > fromX
            } ?? false
            if !crosses && !underKeyboard { return y }
        }
        return nil
    }
}
