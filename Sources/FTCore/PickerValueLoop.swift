// Android の NumberPicker を値で合わせるホスト側のループ(ブリッジは1段ずつ送って値を読み返すだけ)。
// 止める条件は観測できる事象だけ(回数の定数を置かない): 一致した / 送れなかった・値が読めなかった /
// 値が動かなかった(端) / 既出の移り(前の値 → 次の値)に戻った(一周)。値の集合は有限なので必ず終わる。
// **一周を既出の値だけで決めない**: 日の輪は月をまたぐと行の範囲が変わる(4/30 → 5/1 … 5/30 → 5/31)。30 をもう一度見た所で止めると
// 次の 31 に届かない。30 の次が前と同じ 1 なら一周、違えば範囲が変わっただけ = 続ける。
// 1回撃つごとに読む(届いたか分からない送りを重ねない)。

import Foundation

public struct PickerStepResult: Sendable, Equatable {
    public var performed: Bool
    public var value: String?
    public init(performed: Bool, value: String?) {
        self.performed = performed
        self.value = value
    }
}

/// 合わせた後に読めた値と、送った回数(iOS は adjust に渡した候補の数)。
/// `tappedWheelChanges` = iOS で隣の行を押して合わせた回に、押す前と後の木で他の輪が変わった事実(押していない回は空。
/// MCP の iOS は合わせた後の木を読み足さないので、これが無いとアプリの連動 = 日付を変えると時刻が 0時 に戻る を黙る)
public struct PickerValueOutcome: Sendable, Equatable {
    public var value: String
    public var steps: Int
    public var tappedWheelChanges: [PickerValueMatch.WheelChange]
    /// Android で送った途中に、合わせた輪が端から反対の端へ回った(= この輪が隣を繰り上げえた。`PickerCarryRepair` が読む)
    public var crossedEnd = false
    public init(value: String, steps: Int, tappedWheelChanges: [PickerValueMatch.WheelChange] = []) {
        self.value = value
        self.steps = steps
        self.tappedWheelChanges = tappedWheelChanges
    }
}

public enum PickerValueLoop {

    public typealias Outcome = PickerValueOutcome

    public enum Failure: Error, Sendable, Equatable, CustomStringConvertible {
        /// 値が一致しないまま止まった。`lastValue` = 止まったときに読めていた値、`reason` = 止まった事実
        case stopped(lastValue: String?, wanted: String, reason: String)

        public var description: String {
            switch self {
            case let .stopped(last, wanted, reason):
                return "the picker stopped at \(last.map { "'\($0)'" } ?? "an unreadable value"), not '\(wanted)': \(reason)"
            }
        }
    }

    /// `start` = 呼び手が持っている現在の値(木から。nil = 読めていない)。`step` = ブリッジへ1段送って読み直す
    /// **まず入力欄へ打ち、合わなければ1段ずつ送る**(Android)。`type` = 打つ(typed:false = 何も撃っていない)。打って合えば1段で済み、
    /// 途中の値を通らない(ただし境の値どうしの飛び = 日 31 → 1 はピッカー自身が隣の輪を繰る。戻すのは呼び手の PickerCarryRepair)。打てなかった・打っても合わなかった(範囲の外で戻された等)ときは、読み直した値から `run`。
    /// 既に合っていれば何も撃たない。返す段数は打った1回を含む
    public static func typingFirst(start: String?, wanted: String,
                                   type: (String) async throws -> (typed: Bool, value: String?),
                                   step: (PickerValueMatch.Step) async throws -> PickerStepResult) async throws -> Outcome {
        if let now = start, PickerValueMatch.matches(current: now, wanted: wanted) {
            return Outcome(value: now, steps: 0)
        }
        let typed = try await type(wanted)
        guard typed.typed else { return try await run(start: start, wanted: wanted, step: step) }
        // 打った後に読めなければ送らない(打つ前の値から向きを決めると、打って変わった値を逆へ回す = run の読めない回と同じ)
        guard let read = typed.value else {
            throw Failure.stopped(lastValue: nil, wanted: wanted, reason: "the value could not be read after typing")
        }
        if PickerValueMatch.matches(current: read, wanted: wanted) {
            return Outcome(value: read, steps: 1)
        }
        var outcome = try await run(start: read, wanted: wanted, step: step)
        outcome.steps += 1
        return outcome
    }

    public static func run(start: String?, wanted: String,
                           step: (PickerValueMatch.Step) async throws -> PickerStepResult) async throws -> Outcome {
        var current = start
        if let now = current, PickerValueMatch.matches(current: now, wanted: wanted) {
            return Outcome(value: now, steps: 0)
        }
        var steps = 0
        var crossedEnd = false
        func reached(_ value: String) -> Outcome {
            var outcome = Outcome(value: value, steps: steps)
            outcome.crossedEnd = crossedEnd
            return outcome
        }
        func noteCrossing(from: String?, to: String, sent: PickerValueMatch.Step) {
            guard let was = from.flatMap(PickerValueMatch.leadingInteger), let now = PickerValueMatch.leadingInteger(to) else { return }
            if sent == .forward ? now < was : now > was { crossedEnd = true }
        }
        // **一周する作りのホイールは逆向きが近いことがある**(分の 53 → 00 は前へ 7 段・後ろへ 53 段)。一周するかは端にいるとき
        // しか木から読めない(隣の行の文字は前後の値だけ)ので、数値の向きの段数 d の半分までは逆向きを試し、値が端から
        // 反対の端へ飛んだ(一周した)のが見えたら進み続ける。見えなければ戻って数値の向きで合わせる。
        // **外れたときの上乗せは試した段数の往復 = d 以下**(最悪でも数値の向きだけの2倍)。試す段数が2未満なら試さない
        // (1段で一周が見えるのは値が数個のホイールだけ)。実測(Google マップ・分の 00 合わせ): 後ろへ約50段で 17.3 秒
        if let now = current, let direction = PickerValueMatch.androidDirection(current: now, wanted: wanted),
           let from = PickerValueMatch.leadingInteger(now), let target = PickerValueMatch.numericTarget(wanted) {
            let budget = abs(target - from) / 2
            if budget >= 2 {
                let probe: PickerValueMatch.Step = direction == .forward ? .backward : .forward
                var last = from
                var wrapped = false
                var tried = 0
                probing: while wrapped || tried < budget {
                    let result = try await step(probe)
                    steps += 1
                    tried += 1
                    // 送れなかった(撃っていない)・動かない(端)= 一周しない側の端。数値の向きへ戻る
                    guard result.performed else { break probing }
                    // 読めなければ次を撃たない(届いたか分からない送りを重ねない = 下のループと同じ)
                    guard let value = result.value else {
                        throw Failure.stopped(lastValue: nil, wanted: wanted,
                                              reason: "the value could not be read after scrolling \(probe.rawValue)")
                    }
                    noteCrossing(from: current, to: value, sent: probe)
                    guard value != current, let number = PickerValueMatch.leadingInteger(value) else {
                        current = value
                        break probing
                    }
                    current = value
                    if PickerValueMatch.matches(current: value, wanted: wanted) {
                        return reached(value)
                    }
                    if !wrapped, probe == .forward ? number < last : number > last { wrapped = true }
                    // 一周した後に目当てを通り過ぎた(刻みが合わない等)= 数値の向きで合わせ直す
                    if wrapped, probe == .forward ? number > target : number < target { break probing }
                    last = number
                }
            }
        }
        // 数値で向きが決まらないときは forward を試し、端で止まったら一度だけ反対へ振る
        var direction = current.flatMap { PickerValueMatch.androidDirection(current: $0, wanted: wanted) }
        var guessed = direction == nil
        var stepDirection = direction ?? .forward
        var moves: Set<[String]> = []
        while true {
            let result = try await step(stepDirection)
            steps += 1
            guard result.performed else {
                // 向きを推した回は、端で「送れなかった」(撃っていない)も端の印 = 一度だけ反対へ振る。一周しない NumberPicker は端で
                // その向きの送りを申告せず performed:false で返り、値の不変には来ない(実測・E2EX-Android の文字の値の輪 M → S が XXL で止まった)
                if guessed {
                    guessed = false
                    stepDirection = stepDirection == .forward ? .backward : .forward
                    if let value = result.value ?? current { moves = []; current = value }
                    continue
                }
                throw Failure.stopped(lastValue: result.value ?? current, wanted: wanted,
                                      reason: "the bridge could not scroll the picker \(stepDirection.rawValue)")
            }
            guard let value = result.value else {
                throw Failure.stopped(lastValue: nil, wanted: wanted,
                                      reason: "the value could not be read after scrolling \(stepDirection.rawValue)")
            }
            noteCrossing(from: current, to: value, sent: stepDirection)
            if PickerValueMatch.matches(current: value, wanted: wanted) {
                return reached(value)
            }
            let unchanged = value == current
            let repeated = current.map { !moves.insert([$0, value]).inserted } ?? false
            if unchanged || repeated {
                if unchanged && guessed {
                    guessed = false
                    stepDirection = stepDirection == .forward ? .backward : .forward
                    moves = []
                    current = value
                    continue
                }
                throw Failure.stopped(lastValue: value, wanted: wanted,
                                      reason: unchanged ? "the value did not change (end of the list?)"
                                                        : "the picker went all the way round without reaching it")
            }
            current = value
        }
    }
}
