// maxSwipes を使い切った読みで、対象は木に居るのに一覧の枠の外(1画素も描かれていない)のときの寄せの上限

import Foundation

/// 見つかったにすると描かれていない行で scrollTo が通り、そのまま失敗にすると、あと数本で届く行(窓の外の行も木に出す Compose の低い一覧)まで
/// 赤になる。近ければ本数を使い切った後も寄せを続け、遠い・寄せ切れないなら本数を使い切った失敗にする
enum PastBudgetRecovery {
    /// 使い切った後に送る寄せの上限(本)。根拠: 既定の本数 15 の約半分 = 書かれた本数を大きく超えない。実測の形(高さ 48 の一覧の 128pt 先)は
    /// 1本 48pt で 3〜4 本。尽きたら本数を使い切った失敗文(maxSwipes を案内する)
    static let limit = 8

    /// 探索軸で `shown`(一覧の見えている枠)と重ならない対象の、縁までの距離。枠に掛かって見えている・直交する向きにも外れているなら nil
    static func gap(_ frame: FTRect, outside shown: FTRect, vertical: Bool) -> Double? {
        guard frame.width > 0, frame.height > 0 else { return nil }
        func span(_ f: FTRect, _ along: Bool) -> (from: Double, to: Double) {
            along == vertical ? (f.y, f.y + f.height) : (f.x, f.x + f.width)
        }
        func overlap(_ along: Bool) -> Double {
            min(span(frame, along).to, span(shown, along).to) - max(span(frame, along).from, span(shown, along).from)
        }
        let visible = overlap(true)
        guard visible <= TapTargetGeometry.clipTolerance, overlap(false) > 0 else { return nil }
        return max(0, -visible)
    }

    /// 寄せを1本も撃っていない回(最後の読みで初めて木に出た・寄せの始点が押せる要素の脇で断った)に、対象が直前の払いと一緒に動いた物か:
    /// 払う前の木に居なかったか、枠が払う軸に動いた。前の木が無い回は言えないので false(= 従来どおり見つかった)
    static func movedWithLastSwipe(_ element: ElementInfo, step: FlowStep, previous: SnapshotResponse?, vertical: Bool) -> Bool {
        guard let previous else { return false }
        // 枠を名指した探索は枠の中の一致で比べる(枠の外の同じ指定の要素と比べると、動いていない対象まで動いたと読む)
        guard let (earlier, _) = ScrollFrameResolution.searchMatch(step, in: previous).match else { return true }
        return abs(vertical ? element.frame.y - earlier.frame.y : element.frame.x - earlier.frame.x) > 1
    }

    /// あと `limit - sent` 本で枠に入ると見込めるか。1本で運べる量は枠の長さの半分と見る(始点と終点の余白・押せる要素を避けた分で縮む)
    static func mayReach(gap: Double, extent: Double, sent: Int) -> Bool {
        guard extent > 0, sent < limit else { return false }
        return (gap / (extent / 2)).rounded(.up) <= Double(limit - sent)
    }
}
