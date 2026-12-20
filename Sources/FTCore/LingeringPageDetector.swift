import Foundation

/// 操作の直後の木に、操作前の木の要素の多くが「同じ量だけ横にずれて」残っているか(push 遷移の終わり際に前のページが視差の終点で
/// 止まったまま木に残る形。xcuitest の `captureSettled` が一時的な静止を拾う)。幾何だけで決める(id・語に依らない)。
/// 読み直すかの判定にだけ使う(合否・操作は変えない)。
public enum LingeringPageDetector {
    /// 同じ要素と見なす対の最低数。根拠: 画面1つぶんの木で数件の一致は偶然(同名の行・固定ヘッダー)でも起きる。
    /// 一覧と見出しが並ぶ最小の画面を想定した下限
    public static let minimumShiftedCount = 5
    /// 前の木の「名前を持つ要素」のうち、ずれて残っている割合の下限(0〜1)。根拠: 遷移元の画面の要素の過半が同じ量だけ
    /// 動いて残っているなら、1つの要素の動きではなくページごとの残りと読める
    public static let minimumShiftedFraction = 0.5
    /// ずれと見なす最小の量(pt/px)。根拠: 丸め・微小なスクロールの揺れ(数 pt)をずれと数えない。
    /// 実測の push の視差は画面幅の約 30%(402 pt の画面で 121 pt)
    public static let minimumShift = 8.0
    /// 「同じ量」の許容(pt/px)。根拠: 同じページの要素は同じ量だけ動くので、丸めの1〜2 だけ許す
    public static let shiftTolerance = 2.0

    /// 要素の対応は (type, identifier, label, 幅, 高さ, y) の一致。x だけが違う対を「ずれた」と数え、
    /// 最頻のずれの量に収まる対が `minimumShiftedCount` 件以上かつ前の木の名前付き要素の `minimumShiftedFraction` 以上なら true
    public static func previousPageLingers(before: [ElementInfo], after: [ElementInfo]) -> Bool {
        let named = before.filter { !($0.identifier ?? "").isEmpty || !($0.label ?? "").isEmpty }
        guard named.count >= minimumShiftedCount else { return false }
        func key(_ e: ElementInfo) -> String {
            "\(e.type)|\(e.identifier ?? "")|\(e.label ?? "")|\(e.frame.width)|\(e.frame.height)|\(e.frame.y)"
        }
        var afterByKey: [String: [ElementInfo]] = [:]
        for e in after { afterByKey[key(e), default: []].append(e) }
        var shifts: [Double] = []
        for b in named {
            guard let candidates = afterByKey[key(b)] else { continue }
            // 同じ位置に同じ要素が居る(動いていない)なら、ずれた対とは数えない
            if candidates.contains(where: { abs($0.frame.x - b.frame.x) < minimumShift }) { continue }
            if let c = candidates.first { shifts.append(c.frame.x - b.frame.x) }
        }
        guard shifts.count >= minimumShiftedCount else { return false }
        let best = shifts.map { s in shifts.filter { abs($0 - s) <= shiftTolerance }.count }.max() ?? 0
        return best >= minimumShiftedCount && Double(best) >= Double(named.count) * minimumShiftedFraction
    }
}
