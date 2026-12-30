// Android のピッカーで、合わせた輪につられて動いた隣の輪を元の値へ戻す(DSL の setPickerValue と MCP の ft_set_picker_value が共有)。
// NumberPicker は1段ずつ送るので、日付・時刻のピッカーは途中で隣の輪を繰る(分 59 ↔ 00 で時・12 時間制の時 11 ↔ 12 で午前午後)。
// どちらの向きに回しても繰る境はありうる(12 時間制の時は数の向きでも 11 ↔ 12 を通る)ので、近い向きで回した後に戻す。
// iOS は adjust で値を直接置くので途中の値を通らない = 呼ばない。
// **戻すのは繰られた裏付けがある輪だけ**: 動いた先が撃つ前の木でその輪の隣の行に見えていて、かつ戻す先(前の値)が
// 直後の木でその輪の隣の行に見えている(両向きで1行)。日の詰め(31 → 30 / 28)は直後の隣が 29 と 1 で 31 が見えない・
// 連動する輪の入れ替え(国 → 都市)は動いた先が見えていないので戻さない(戻すと日の一周で月を繰る・アプリが決めた値を壊す)。
// **1行でない輪が端を越えていたら、どの輪も戻さない**(`crossedEdge`): うるう年の2月29日から年を変えると OS は 3/1 へ送る(日 29 → 1・
// 月 2 → 3)。月だけが1行の移動に見え、戻すと OS も人も作らない 2/1 になる。日の詰め(31 → 28)は端を越えないので、年の繰り上がりは戻す。
// **合わせた輪自身が端を越えた回(59 → 00)は別**: 隣が動いたのはその輪が繰り上げたから = 従来どおり戻す(戻し切れなければ赤)。
// **戻すこと自体がまた隣を繰る**(日付が前年の 12/31 へ戻ったとき、年を先に戻してから月を 12 → 1 へ戻すと 12 → 1 を越えて年が
// また繰られる = 実機で 2027 になった)ので、戻した輪がまた動いたらもう一度戻す。1本につき `attemptsPerWheel` 回まで(輪の数で必ず終わる)。

import Foundation

public enum PickerCarryRepair {

    public struct Report: Sendable, Equatable {
        /// 戻せた輪(動いた値 → 戻した値)
        public var restored: [PickerValueMatch.WheelChange] = []
        /// 最後に読んだ木でまだ前と違う輪(戻さなかった = 1行の移動ではない・戻せなかった)
        public var remaining: [PickerValueMatch.WheelChange] = []
        /// 戻そうとしたのに最後に読んだ木で元の値と確かめられない輪(まだ違う・引けない = ツールが動かした値を残しているかもしれない = 呼び手は失敗にする)
        public var unrestored: [PickerValueMatch.WheelChange] = []
        /// 最後に読んだ木の合わせた輪の値(輪の対応が付かなければ nil = 確かめられていない)
        public var targetValue: String?
    }

    /// `after` = 合わせた直後に読んだ木。`read` = 木を読み直す。`set` = その木の要素(ref はその木のもの)を値へ合わせる。
    /// 合わせ直しの失敗(ドライバの 422 = 止まった)は投げずに `remaining` に残す。それ以外の失敗(ブリッジが居ない等)は投げる
    /// `targetCrossedEnd` = 送った途中で合わせた輪が端を越えた(`PickerValueOutcome.crossedEnd`)。入力欄へ打って境の値どうしを飛んだ回
    /// (59 → 00)は送っていないので、撃つ前の木の隣の行から見る
    public static func run(before: [ElementInfo], after: [ElementInfo], target: FTRect, targetCrossedEnd: Bool,
                           read: () async throws -> [ElementInfo],
                           set: (ElementInfo, String) async throws -> Void) async throws -> Report {
        var report = Report()
        var current = after
        var tried: [FTRect] = []
        // 輪の枠は撃つ前の木のもの(輪の名前)。読み直した木では、輪がまとめて動いた分(ページの送り)を差し引いて引く
        func now(_ frame: FTRect, in tree: [ElementInfo]) -> ElementInfo? {
            PickerValueMatch.wheel(at: frame, shiftedBy: PickerValueMatch.wheelShift(before: before, after: tree), in: tree)
        }
        let turned = PickerValueMatch.siblingWheelChanges(before: before, after: after, target: target)
        let targetTurned = before.first { $0.type == "pickerWheel" && $0.frame == target }?.value.flatMap { was in
            now(target, in: after)?.value.map { PickerValueMatch.WheelChange(frame: target, before: was, after: $0) }
        }
        let targetCarried = targetCrossedEnd || targetTurned.map { crossedEdge($0, before: before) } == true
        let carriedTogether = !targetCarried && turned.contains { !movedOneRow($0, before: before, after: after) && crossedEdge($0, before: before) }
        while !carriedTogether,
              let change = PickerValueMatch.siblingWheelChanges(before: before, after: current, target: target)
                .first(where: { wheel in tried.filter { $0 == wheel.frame }.count < attemptsPerWheel
                                && movedOneRow(wheel, before: before, after: current) }) {
            tried.append(change.frame)
            // ref は今読んだ木から引く(ブリッジの ref は最後に撮った木の中でだけ有効)
            guard let wheel = now(change.frame, in: current) else { break }
            do {
                try await set(wheel, change.before)
            } catch DriverError.badResponse(let status, _) where status == 422 {
                // 止まった(一周しても届かない)= もう試さない(回し直しても同じ所で止まる)。読み直して次の輪へ
                tried.append(contentsOf: Array(repeating: change.frame, count: attemptsPerWheel))
            }
            current = try await read()
            // 戻せた = 読み直した木でその輪を引けて、元の値に戻っている(引けない = 確かめられていない = 戻せたと言わない)
            if let back = now(change.frame, in: current)?.value,
               PickerValueMatch.canonical(back) == PickerValueMatch.canonical(change.before) {
                report.restored.append(change)
            }
        }
        report.remaining = PickerValueMatch.siblingWheelChanges(before: before, after: current, target: target)
        // 戻そうとした輪のうち、最後の木で元の値と確かめられないもの(まだ違う・引けない)
        let triedWheels = tried.reduce(into: [FTRect]()) { if !$0.contains($1) { $0.append($1) } }
        report.unrestored = triedWheels.compactMap { frame -> PickerValueMatch.WheelChange? in
            guard let was = before.first(where: { $0.type == "pickerWheel" && $0.frame == frame })?.value else { return nil }
            let shown = now(frame, in: current)?.value
            if let shown, PickerValueMatch.canonical(shown) == PickerValueMatch.canonical(was) { return nil }
            return PickerValueMatch.WheelChange(frame: frame, before: was, after: shown ?? "(could not be read)")
        }
        report.targetValue = now(target, in: current)?.value
        return report
    }

    /// 1本の輪を戻す回数の上限。2 = 自分を戻した後に、別の輪を戻した繰り上がりでもう一度動いた分まで(繰り上がりは隣の輪へ1段ずつ
    /// 伝わるだけで、戻しの連鎖は輪の数を超えない)。尽きたら `unrestored` に残り、呼び手が失敗にする
    static let attemptsPerWheel = 2

    /// 両向きで1行の移動か: 動いた先が撃つ前の木で、戻す先が直後の木で、その輪の枠の中の隣の行(輪以外の要素の文字)に見えている
    static func movedOneRow(_ change: PickerValueMatch.WheelChange, before: [ElementInfo], after: [ElementInfo]) -> Bool {
        let shift = PickerValueMatch.wheelShift(before: before, after: after)
        let moved = FTRect(x: change.frame.x + shift.dx, y: change.frame.y + shift.dy, width: change.frame.width, height: change.frame.height)
        return showsNeighbour(change.after, besides: change.before, in: change.frame, of: before)
            && showsNeighbour(change.before, besides: change.after, in: moved, of: after)
    }

    /// 端を越えて隣の行へ動いたか: 動いた先が撃つ前の木でその輪の隣の行に見えていて、数の増減がその行の向きと逆(下の行なのに小さい・
    /// 上の行なのに大きい)。日の詰め(31 → 30)は上の行で小さい = 当たらない。数で読めない輪は false
    static func crossedEdge(_ change: PickerValueMatch.WheelChange, before: [ElementInfo]) -> Bool {
        guard let was = PickerValueMatch.leadingInteger(change.before), let now = PickerValueMatch.leadingInteger(change.after),
              was != now else { return false }
        return neighbours(change.after, besides: change.before, in: change.frame, of: before).contains { row in
            let below = row.frame.y + row.frame.height / 2 > change.frame.y + change.frame.height / 2
            return below ? now < was : now > was
        }
    }

    private static func showsNeighbour(_ text: String, besides current: String, in box: FTRect, of elements: [ElementInfo]) -> Bool {
        !neighbours(text, besides: current, in: box, of: elements).isEmpty
    }

    /// `box` の中の輪以外の要素に `text` と同じ行があり、それが現在の行(`current` = 入力欄の値)ではないものを返す
    private static func neighbours(_ text: String, besides current: String, in box: FTRect, of elements: [ElementInfo]) -> [ElementInfo] {
        elements.filter { row in
            guard row.type != "pickerWheel",
                  row.frame.x >= box.x, row.frame.y >= box.y,
                  row.frame.x + row.frame.width <= box.x + box.width,
                  row.frame.y + row.frame.height <= box.y + box.height else { return false }
            return [row.label, row.value].contains { shown in
                shown.map { PickerValueMatch.sameRow($0, text) && !PickerValueMatch.sameRow($0, current) } ?? false
            }
        }
    }
}
