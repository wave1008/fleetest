// 画面を送る払い(探索・scroll・端送り)の始点がピッカーのホイールの上に落ちるかの幾何判定と、ずらした始点。
// Android の NumberPicker(型 `pickerWheel`)は縦の払いを自分で受けて値を送り、外の一覧へ渡さない = 始点がホイールの上だと
// ページは動かず値だけ黙って変わる(E2EX-Android の固有部品: 既定の始点 (640, 0.7h) が日付ピッカーの日の輪の上で、1本でページは
// 0px・日が 20 → 26)。**縦の払いだけ**(横の払いでホイールは回らない)。型はブリッジが部品のクラスから付ける語で、名前・ラベルは見ない。
// ずらすのは横だけ(高さ = 送る距離と向きは変えない)。

import Foundation

public enum PickerSwipeStart {

    public enum Decision {
        /// 始点はホイールの上ではない(払いは変えない)
        case keep
        /// 同じ高さでホイールの無い区間へ横にずらした払い。`wheel` = 元の始点の下にあったホイール
        case moved(FTSwipePath, wheel: ElementInfo)
        /// 同じ高さに、ずらす先(ホイールの無い区間)が無い
        case blocked(wheel: ElementInfo)
    }

    /// ずらす先の区間の最小の幅(dp。木の単位へは呼び手が `pointScale` で換算する)。根拠: 指の接地の幅 = Material の押せる大きさ 48dp。
    /// これより狭い隙間の中央は指の縁が隣のホイールや画面の縁(戻るの帯)に掛かる。尽きたら `.blocked`(元の始点のまま撃ち注記)
    public static let minimumFreeSpanDp: Double = 48

    /// ずらす先は、始点の高さでホイールが占める横の区間を除いた残りのうち**いちばん広い区間の中央**
    /// (近さで選ぶとホイールの間の数 px の隙間へ置き、枠の丸めで隣の輪に落ちる)。横の範囲は、始点を含むいちばん内側の
    /// 送れる容器(ホイール以外)と画面と `aim` の交わり = 送るつもりだった一覧の外へ指を出さない。容器が木に無ければ画面
    /// `aim` = 払いが狙った枠(scrollFrame の容器・寄せの窓)。**ホイールの内側の枠を狙った払いはずらさない**(ホイール自体を回すのが目的)。
    /// 必須にしてある = 狙いを持つ呼び手が渡し忘れない(無ければ nil)
    /// `minimumSpan` = `minimumFreeSpanDp` を木の単位へ換算した値(既定を置かない = 換算の渡し忘れをコンパイルで止める)
    public static func decide(path: FTSwipePath, vertical: Bool, aim: FTRect?, elements: [ElementInfo], screen: FTRect,
                              minimumSpan: Double) -> Decision {
        guard vertical else { return .keep }
        let wheels = elements.filter { $0.type == "pickerWheel" && $0.frame.width > 0 && $0.frame.height > 0 }
        guard let hit = wheels.first(where: { $0.frame.containsClosed(x: path.fromX, y: path.fromY) }) else { return .keep }
        if let aim, hit.frame.containsClosed(x: aim.centerX, y: aim.centerY),
           aim.width <= hit.frame.width + 1, aim.height <= hit.frame.height + 1 { return .keep }
        let container = elements
            .filter { $0.scrollable == true && $0.type != "pickerWheel" && $0.frame.containsClosed(x: path.fromX, y: path.fromY) }
            .min { $0.frame.width * $0.frame.height < $1.frame.width * $1.frame.height }
        let inList = container.flatMap { ScrollGeometry.intersection($0.frame, screen) } ?? screen
        // 狙った枠(寄せのドラッグの窓・scrollFrame)の外へも出さない
        let bounds: FTRect
        if let aim {
            guard let both = ScrollGeometry.intersection(inList, aim) else { return .blocked(wheel: hit) }
            bounds = both
        } else {
            bounds = inList
        }
        let right = bounds.x + bounds.width
        let row = wheels
            .filter { $0.frame.y <= path.fromY && path.fromY <= $0.frame.y + $0.frame.height }
            .map { (lo: $0.frame.x, hi: $0.frame.x + $0.frame.width) }
            .sorted { $0.lo < $1.lo }
        var free: [(lo: Double, hi: Double)] = []
        var cursor = bounds.x
        for span in row {
            if span.lo > cursor { free.append((cursor, min(span.lo, right))) }
            cursor = max(cursor, span.hi)
        }
        if cursor < right { free.append((cursor, right)) }
        guard let widest = free.filter({ $0.hi - $0.lo >= minimumSpan }).max(by: { $0.hi - $0.lo < $1.hi - $1.lo }) else {
            return .blocked(wheel: hit)
        }
        let x = (widest.lo + widest.hi) / 2
        return .moved(FTSwipePath(fromX: x, fromY: path.fromY, toX: x + (path.toX - path.fromX), toY: path.toY, region: path.region),
                      wheel: hit)
    }
}
