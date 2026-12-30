// 撃つ前の当たり判定の断り(`touchLandsOnUnrelatedElement`)が、失敗文で名指す要素の選び方。断るかどうかの判定は変えない。

import Foundation

extension TapTargetGeometry {
    /// 断りの失敗文で名指す要素。`lands` に届いた聞いた相手(`asked`)のうち、**枠が対象の中心 `centre` を含むもの**を先に、無ければ
    /// 断りの根拠になった `decided`(= `touchLandsOnUnrelatedElement` の答え)を返す。
    /// 根拠: 断りの根拠はグラバーのように枠が中心を含まないのに当たり判定だけ広い要素でも立つが、そのまま名指すと中心に居ない相手
    /// (戻るボタン 38,24 44x44 に対し中心 437,70.7 はナビゲーションバー 0,24 874x54)を「当たる」と言い、読み手の探す先がずれる
    public static func landedNameTarget(_ answer: TouchLandsResponse?, asked: [ElementInfo],
                                        centre: (x: Double, y: Double), decided: ElementInfo) -> ElementInfo {
        guard let answer else { return decided }
        let reached = asked.filter { answer.lands.contains($0.ref) }
        return reached.first { f in
            let r = f.frame
            return centre.x >= r.x && centre.x < r.x + r.width && centre.y >= r.y && centre.y < r.y + r.height
        } ?? decided
    }

    /// 本物のタッチが対象に届かず、**枠が触れる点を含む**別の要素に届いたとき、その要素(`touchLandsOnUnrelatedElement` が断らない側)。
    /// 不透明な固定バーの裏の行と、対象と同じ枠の透明なボタンの兄弟は、枠でも答えでも見分けられない(固定バー自身が押せるボタンのことも、行を
    /// 丸ごと含むこともある)= 断る材料にはしない。in-app の直押しは人が押せない行のアクションまで走らせるので、本物のタッチへ回す(DR-306 と同じ扱い。
    /// ブリッジの `hitAreaMiss` は、バーを直に描く SwiftUI の土台の view が行の祖先になるので名指さない)
    public static func touchLandsOnElementAtCentre(_ answer: TouchLandsResponse?, target: Int, centre: (x: Double, y: Double),
                                                   asked: [ElementInfo]) -> ElementInfo? {
        guard let answer, !answer.unresolved.contains(target), !answer.lands.contains(target) else { return nil }
        return asked.first { answer.lands.contains($0.ref) && $0.frame.containsClosed(x: centre.x, y: centre.y) }
    }
}
