// TargetSchedule.swift
// マシンをまたぐ複数対象の run で、空いたマシンに次の対象(対象1つ = 子 run 1本)を今始めるか・加わるか・待つかの判定(RR-8.2)。
// 純粋関数: 時計も I/O も持たない。時刻[ms]は呼び手が決めた単調な1本の軸。DynamicSplit(シナリオ単位)と同じ規則を対象の単位へ上げたもの。
//
// 規則(ユーザー指示):
// - 候補 = まだ誰も始めていない対象のうちこのマシンで回せるもの。マシンでの見込みの長い順(同着は ID 昇順 = LPT・決定的)
// - 未着手の対象を全部(このマシンで回せないものも = 他マシンを塞ぐ)LPT の順に「終わり = 空く時刻 + 固定費 + 見込み」が
//   一番早いマシンへ仮に積み(BacklogPlacement。同着はこのマシン)、このマシンに最初に積まれた対象を始める。
//   控えが1本なら here = 今 + 固定費 + 見込み <= alt = 他マシンの一番早い終わり、と同じ
// - 1本も積まれなければ、**後から加われるので先に始める**(DR-259): 他マシンごとの控えの最後の1本ごとに、そのマシンを担当(積まれた時刻に空く)・
//   このマシンを先に始める側(今 + 固定費に空く)として、待った場合(積まれた先が始め、このマシンは後から加わる)より終わりがどれだけ早まるか
//   (呼び手が `startAheadGain` = 配り手の動きを写したシナリオ単位の仮積みで出す)を見て、正で最大のものを始める。積まれた先のマシンは
//   空いたとき終わり際の加わる規則で加わるので、積まれた先が回せる未着手の対象が全部その控えにあるときだけ(他に積まれた対象があると加わらない)。
//   早まらない(遅いマシンが一番長い1本を抱えて全体を引き延ばす形を含む)なら待たせる。
//   他マシンに控えている対象を数えずに比べると、控えの山を前に遅いマシンが待ち続ける
// - 安全弁: 他マシンが見込みの時刻を過ぎても空かないときは、超過した分だけ空く時刻を後ろへ倒す(固まったマシンを待ち続けない)。
//   見込みの無い busy マシンは空く時刻を無限遠とみなす(待たない)。待たせた判断が変わりうる時刻は reconsiderAt で返す
// - 加わる(終わり際): 始められる候補がそもそも無い(このマシンで回せる未着手の対象が無い)ときだけ。
//   走っている対象 J(未配のシナリオあり・このマシンはまだ加わっていない・回せる)ごとに joinGainMs(J, このマシン)
//   (呼び手が joinGain で出す)が正で最大のものに加わる。nil・0 以下は加わらない
public enum TargetSchedule {

    /// 先に始める(DR-259)のに要る最小の早まり[ms]。根拠: 見込みは ms の単位で、同着(早まらない)でも足す順の違いで浮動小数の誤差が残る。
    /// 1 ms 未満の差は早まらないとみなす(同着は待たせる)
    public static let startAheadMinimumGainMs: Double = 1

    /// 止まったマシンを待つ間に、先に始めて早まり始める時刻を探す刻み[ms]。根拠: 見直しの時刻の精度で、シナリオ1本(秒の単位)より十分細かい。
    /// 粗いと少し遅れて見直すだけ(誤って始めはしない = 見直した時刻に判断し直す)
    public static let startAheadProbeResolutionMs: Double = 100

    /// 上の探索で試す回数の上限(対象ごと)。根拠: 判断は配り手のロックの中で走るので、1回の判断の仮積みを対象ごとに 100 回までに抑える
    /// (見直しの範囲が広ければ刻みを広げる)。尽きる(範囲 / 刻み がこれを超える)と刻みが粗くなり、早まる窓が刻みより短いと見落とす
    /// = 次の見直しの時刻まで待つ
    public static let startAheadProbeLimit = 100

    public enum Decision: Equatable, Sendable {
        /// まだ誰も始めていない対象をこのマシンで始める
        case start(String)
        /// 走っている対象に2台目以降として加わる(終わり際だけ)
        case join(String)
        /// 何もしないで待つ。この時刻[ms]になれば判断が変わりうる(nil = 他のマシンの知らせを待つだけ)
        case hold(reconsiderAt: Double?)
        /// このマシンにできることはもう無い
        case done
    }

    /// 待たせた判断の中身(先に始める候補ごとに、なぜ始めなかったか)。判断は変えない・呼び手がログへ写すだけ(測る口)
    public struct HoldTrace: Equatable, Sendable {
        public let machine: Int
        public let reconsiderAt: Double?
        /// 他マシンごとの控えの最後の1本(マシン番号の昇順)
        public let candidates: [Candidate]
        public init(machine: Int, reconsiderAt: Double?, candidates: [Candidate]) {
            self.machine = machine
            self.reconsiderAt = reconsiderAt
            self.candidates = candidates
        }
    }

    public struct Candidate: Equatable, Sendable {
        public let unit: String
        public let placedOn: Int
        /// 仮に積んだとき積まれた先が始める時刻[ms]
        public let placedAt: Double
        public let verdict: Verdict
        public init(unit: String, placedOn: Int, placedAt: Double, verdict: Verdict) {
            self.unit = unit
            self.placedOn = placedOn
            self.placedAt = placedAt
            self.verdict = verdict
        }
    }

    public enum Verdict: Equatable, Sendable {
        /// 積まれた先が今空いている(そのマシンの要求で判断される)
        case placedMachineIdle
        /// このマシンでは回せない
        case cannotRunHere
        /// 積まれた先が回せる未着手の対象が別のマシンの控えにある(空いたときそちらを始めうる)
        case placedMachineHasOtherWork(unit: String, on: Int)
        /// 積まれた先が加わりうる走っている対象がある
        case placedMachineCouldJoin(unit: String)
        /// 比べた結果の早まり[ms](nil = 先に始めても1本も取れない・測れない)。最小の早まり未満なので始めなかった
        case gain(Double?)
    }

    /// 先に始めた判断(DR-259)。判断は変えない・呼び手がログへ写すだけ(測る口。緑の run で規則が発火したかを数える)
    public struct StartAhead: Equatable, Sendable {
        public let unit: String
        public let placedOn: Int
        /// 仮に積んだとき積まれた先が始める時刻[ms]
        public let placedAt: Double
        /// 待った場合より終わりが早まる見込み[ms]
        public let gainMs: Double
        public init(unit: String, placedOn: Int, placedAt: Double, gainMs: Double) {
            self.unit = unit
            self.placedOn = placedOn
            self.placedAt = placedAt
            self.gainMs = gainMs
        }
    }

    /// マシンの今。currentTarget nil = 空いて次を待っている。expectedFreeAt = 走っている対象が終わる見込み[ms](busy のとき。nil = 見込み無し)
    public struct MachineState: Sendable {
        public let machine: Int
        public let currentTarget: String?
        public let expectedFreeAt: Double?
        public init(machine: Int, currentTarget: String?, expectedFreeAt: Double?) {
            self.machine = machine
            self.currentTarget = currentTarget
            self.expectedFreeAt = expectedFreeAt
        }
    }

    public static func decide(
        for machine: Int, now: Double,
        unstarted: [String],
        running: [String: Set<Int>],
        hasPending: (String) -> Bool,
        machines: [MachineState],
        aloneMs: (String, Int) -> Double?,
        overheadMs: (Int) -> Double,
        joinGainMs: (String, Int) -> Double?,
        startAheadGainMs: (_ unit: String, _ placedOn: Int, _ placedAt: Double, _ startAt: Double) -> Double?,
        lpt: Bool = true,
        holdTrace: ((HoldTrace) -> Void)? = nil,
        startedAhead: ((StartAhead) -> Void)? = nil
    ) -> Decision {
        let overhead = overheadMs(machine)
        // lpt false(`--no-lpt`)= unstarted の並び(宣言の順)のまま試す
        let fitting: [(unit: String, alone: Double)] = unstarted
            .compactMap { unit in aloneMs(unit, machine).map { (unit: unit, alone: $0) } }
        let candidates = lpt
            ? fitting.sorted { $0.alone != $1.alone ? $0.alone > $1.alone : $0.unit < $1.unit } : fitting
        let others = machines.filter { $0.machine != machine }

        /// 他マシンが空く見込みの時刻。超過中は超過した分だけ後ろへ倒す(安全弁)・見込み無しの busy は無限遠
        func freeAt(_ state: MachineState) -> Double {
            if state.currentTarget == nil { return now }
            guard let expected = state.expectedFreeAt else { return .infinity }
            return expected >= now ? expected : now + (now - expected)
        }

        // 仮に積む順の鍵 = このマシンでの見込み(回せない対象は回せるマシンの最短)。どこでも回せない対象は積まない
        let keyed: [(unit: String, key: Double)] = unstarted.compactMap { unit in
            if let here = aloneMs(unit, machine) { return (unit, here) }
            return others.compactMap { aloneMs(unit, $0.machine) }.min().map { (unit, $0) }
        }
        let order = lpt
            ? keyed.sorted { $0.key != $1.key ? $0.key > $1.key : $0.unit < $1.unit }.map(\.unit) : keyed.map(\.unit)
        let placed = BacklogPlacement.place(
            jobs: order, requester: machine, requesterAvailable: now,
            workers: others.map { (worker: $0.machine, available: freeAt($0)) },
            cost: { unit, m in aloneMs(unit, m).map { overheadMs(m) + $0 } })
        if let first = placed.first { return .start(first) }

        // 先に始める(DR-259)。候補の条件(どれが欠けても、積まれた先が加わらず遅いマシンが1台で抱える):
        // - 他マシンごとの控えの最後の1本だけ(積まれた先は空いたらまず自分の控えを片付けてから加わる)
        // - 積まれた先が今 busy(空いているマシンは自分の要求で始める)
        // - 積まれた先が回せる未着手の対象が全部その控えにあり、加わりうる走っている対象(残りがあり・まだ加わっていない)も無い
        //   (空いたときそちらを始める・加わるので、この対象に加わるとは限らない)
        // 同着は仮に積んだ順(LPT の順・`--no-lpt` なら宣言の順)の先
        var lastOnWorker: [Int: BacklogPlacement.Placement<String, Int>] = [:]
        for p in placed.placements where p.worker != machine { lastOnWorker[p.worker] = p }
        let busyOthers = Dictionary(others.filter { $0.currentTarget != nil }.map { ($0.machine, $0) }, uniquingKeysWith: { a, _ in a })
        /// 積まれた先が空いたとき別の対象を始める・加わる理由(nil = この対象に加わる)。走っている対象は ID 順の最初を名指す
        func otherWork(_ worker: Int) -> Verdict? {
            if let p = placed.placements.first(where: { $0.worker != worker && aloneMs($0.job, worker) != nil }) {
                return .placedMachineHasOtherWork(unit: p.job, on: p.worker)
            }
            if let unit = running.keys.sorted().first(where: { unit in
                !(running[unit]?.contains(worker) ?? false) && hasPending(unit) && aloneMs(unit, worker) != nil
            }) {
                return .placedMachineCouldJoin(unit: unit)
            }
            return nil
        }
        func joinsWhenFree(_ worker: Int) -> Bool { otherWork(worker) == nil }
        let aheadCandidates = lastOnWorker.values
            .filter { p in busyOthers[p.worker] != nil && candidates.contains { $0.unit == p.job } && joinsWhenFree(p.worker) }
            .sorted { a, b in (order.firstIndex(of: a.job) ?? 0) < (order.firstIndex(of: b.job) ?? 0) }
        var ahead: (unit: String, gain: Double, placement: BacklogPlacement.Placement<String, Int>)?
        var gains: [String: Double?] = [:]
        for p in aheadCandidates {
            let measured = startAheadGainMs(p.job, p.worker, p.availableBefore, now)
            gains[p.job] = .some(measured)
            if let gain = measured, gain >= startAheadMinimumGainMs, gain > (ahead?.gain ?? 0) {
                ahead = (p.job, gain, p)
            }
        }
        if let ahead {
            startedAhead?(StartAhead(unit: ahead.unit, placedOn: ahead.placement.worker,
                                     placedAt: ahead.placement.availableBefore, gainMs: ahead.gain))
            return .start(ahead.unit)
        }

        if !candidates.isEmpty {
            // 規則が反転しうる最も早い時刻。空いている他マシンは時刻を作らない(そのマシンの要求で判断される)
            var reconsiderAt: Double?
            func consider(_ t: Double) {
                if t > now, t < (reconsiderAt ?? .infinity) { reconsiderAt = t }
            }
            for state in others {
                guard state.currentTarget != nil, let expected = state.expectedFreeAt else { continue }
                // ちょうど今は超過の側で解く(DynamicSplit と同じ理由: > now の時刻しか採らないので見込みの側だと時刻が作られない)
                if expected > now {
                    consider(expected)
                } else {
                    // 超過中は alt も here も時刻に 1:1 で伸びるので、t + (t - expected) + B + oM + aM >= t + oH + aH を解く。
                    // B = 仮に積んだときその対象より先にそのマシンへ積まれた分(0 = 控えを数えない場合の時刻。早めに見直すのは害が無い)
                    let placedOn = Dictionary(placed.placements.map { ($0.job, $0) }, uniquingKeysWith: { first, _ in first })
                    for candidate in candidates {
                        guard let aOther = aloneMs(candidate.unit, state.machine) else { continue }
                        let base = expected + (overhead + candidate.alone) - (overheadMs(state.machine) + aOther)
                        consider(base)
                        if let p = placedOn[candidate.unit], p.worker == state.machine {
                            consider(base - (p.availableBefore - freeAt(state)))
                        }
                    }
                }
            }
            // 先に始めて早まる最初の時刻も見直しの時刻に入れる。遅く始めるほうが早まることがある(遅いマシンが積まれた先の加わる前に2本目を
            // 抱えずに済む)ので今だけでは見ない。積まれた時刻は、見込みを過ぎている間は時刻の2倍で伸び(安全弁)、それ以外は動かない
            // (仮に積んだ並びは見直しの時刻までは変わらないとみなす)。**前から刻んで探す**(早まるのは窓の間だけで単調でない = 二分探索しない)。
            // 上限は今の見直しの時刻(見つかるたびに縮める)
            if let upper = reconsiderAt {
                let step = max(startAheadProbeResolutionMs, (upper - now) / Double(startAheadProbeLimit))
                for p in aheadCandidates {
                    guard let state = busyOthers[p.worker], let expected = state.expectedFreeAt else { continue }
                    let rate: Double = expected <= now ? 2 : 0
                    var t = now + step
                    while t < (reconsiderAt ?? upper) {
                        let gain = startAheadGainMs(p.job, p.worker, p.availableBefore + rate * (t - now), t)
                        if (gain ?? 0) >= startAheadMinimumGainMs {
                            consider(t)
                            break
                        }
                        // 積まれた時刻が動かないなら、先に1本も取れなくなった(nil)後はずっと nil
                        if gain == nil, rate == 0 { break }
                        t += step
                    }
                }
            }
            if let holdTrace {
                let traced = lastOnWorker.keys.sorted().compactMap { worker -> Candidate? in
                    guard let p = lastOnWorker[worker] else { return nil }
                    let verdict: Verdict
                    if busyOthers[worker] == nil { verdict = .placedMachineIdle }
                    else if !candidates.contains(where: { $0.unit == p.job }) { verdict = .cannotRunHere }
                    else if let other = otherWork(worker) { verdict = other }
                    else { verdict = .gain(gains[p.job] ?? nil) }
                    return Candidate(unit: p.job, placedOn: worker, placedAt: p.availableBefore, verdict: verdict)
                }
                holdTrace(HoldTrace(machine: machine, reconsiderAt: reconsiderAt, candidates: traced))
            }
            return .hold(reconsiderAt: reconsiderAt)
        }

        var best: (unit: String, gain: Double)?
        var couldRun = false
        for unit in running.keys.sorted() where hasPending(unit) {
            guard aloneMs(unit, machine) != nil else { continue }
            couldRun = true
            guard let members = running[unit], !members.contains(machine) else { continue }
            if let gain = joinGainMs(unit, machine), gain > 0, gain > (best?.gain ?? 0) { best = (unit, gain) }
        }
        if let best { return .join(best.unit) }
        return couldRun ? .hold(reconsiderAt: nil) : .done
    }

    /// 加わる判定のための1つのレーン(マシンのその対象のデバイス群)。availableAt = そのデバイスたちが次を取れる時刻[ms]
    public struct JoinLane: Sendable {
        public let entry: Int
        public let devices: Int
        public let platforms: Set<String>
        public let availableAt: Double
        public init(entry: Int, devices: Int, platforms: Set<String>, availableAt: Double) {
            self.entry = entry
            self.devices = devices
            self.platforms = platforms
            self.availableAt = availableAt
        }
    }

    /// 加わると全体の終わりがどれだけ早まるか[ms]。配っていないシナリオを今の担当のデバイスだけ / 加わるデバイスも含めて
    /// 1本ずつ仮に積み(BacklogPlacement。配る側の DynamicSplit と同じ見方)、終わりの差を返す。
    /// 加わるデバイスに1本も積まれなければ nil —— 量を割れるものとして速さの和で見ると、固定費を払って加わったのに
    /// 速い担当が先に全部取り、1本ももらえないまま子 run の後始末のぶん全体の終わりを延ばした(PT-8.1)。
    /// 担当のデバイスは今すぐ空くとみなす(回しているシナリオの残りを数えない = 加わらない側へ倒れる)。
    /// 担当にも加わる側にも回せないシナリオは積まない(他のマシンの担当分。残すと「加わった場合」も無限遠になり加われない)
    public static func joinGain(
        pending: [DynamicSplit.Scenario], members: [JoinLane], joiner: JoinLane,
        estimateMs: (DynamicSplit.Scenario, Int) -> Double
    ) -> Double? {
        let all = members + [joiner]
        let order = backlogOrder(pending, lanes: all, estimateMs: estimateMs)
        let memberSlots = slots(members, offset: 0)
        let without = finish(order, memberSlots, lanes: all, estimateMs: estimateMs)
        let with = finish(order, memberSlots + slots([joiner], offset: members.count), lanes: all, estimateMs: estimateMs)
        guard with.tookBy.contains(members.count), with.end.isFinite else { return nil }
        return without.end - with.end
    }

    /// 空いたマシン(here)が、他のマシン(there)の控えの最後に積まれた対象を**先に始める**と、待った場合より終わりがどれだけ早まるか[ms]
    /// (DR-259)。配り手(DynamicSplit)の動きを写す:
    /// - 先に始める: there が加わる(there.availableAt)までは配り手のレーンが here だけなので、here のデバイスが空くたびに残りの長い順の
    ///   1本を取る(他のレーンを知らない配り手は要求した側に渡す = 遅いマシンが一番長い1本を抱える形もそのまま数える)。there が空いた時刻
    ///   (thereDecidesAt)に加わるかは、終わり際の加わる判定と同じ `joinGain`(here は今空くとみなす)で決め、加われば残りを2台へ・加わらなければ
    ///   here だけで回す
    /// - 待つ: there が始め、here は hereJoinsAt に加わる(加わる規則と同じ仮積み。here に1本も積まれなければ there だけ)
    /// here が先に1本も取れなければ nil。どちらにも回せないシナリオ(他のマシンの担当分)は積まない
    public static func startAheadGain(
        pending: [DynamicSplit.Scenario], here: JoinLane, there: JoinLane, thereDecidesAt: Double, hereJoinsAt: Double,
        estimateMs: (DynamicSplit.Scenario, Int) -> Double
    ) -> Double? {
        let lanes = [here, there]
        let order = backlogOrder(pending, lanes: lanes, estimateMs: estimateMs)
        var hereSlots = slots([here], offset: 0)
        var deferred: [DynamicSplit.Scenario] = []
        // there が加わるかを決める時刻(thereDecidesAt)にまだ配られていない分 = 加わる判定が見る残り(here がその後に取る分も入る)
        var undealtAtDecision: [DynamicSplit.Scenario] = []
        var took = false
        for scenario in order {
            guard here.platforms.contains(scenario.platform),
                  let i = hereSlots.indices.min(by: { hereSlots[$0].available < hereSlots[$1].available }),
                  hereSlots[i].available < there.availableAt else {
                deferred.append(scenario)
                undealtAtDecision.append(scenario)
                continue
            }
            if hereSlots[i].available >= thereDecidesAt { undealtAtDecision.append(scenario) }
            hereSlots[i].available += estimateMs(scenario, here.entry)
            took = true
        }
        guard took else { return nil }
        let thereSlots = slots([there], offset: 1)
        let hereAtDecision = JoinLane(entry: here.entry, devices: here.devices, platforms: here.platforms, availableAt: thereDecidesAt)
        let thereJoins = (joinGain(pending: undealtAtDecision, members: [hereAtDecision], joiner: there, estimateMs: estimateMs) ?? 0) > 0
        let ahead = finish(deferred, hereSlots + (thereJoins ? thereSlots : []), lanes: lanes, estimateMs: estimateMs,
                           floor: hereSlots.map(\.available).max() ?? 0)
        let alone = finish(order, thereSlots, lanes: lanes, estimateMs: estimateMs)
        let hereLater = JoinLane(entry: here.entry, devices: here.devices, platforms: here.platforms, availableAt: hereJoinsAt)
        // 待つ側で here が加わるかも、加わる判定と同じ見方(担当は決める時刻に空くとみなす)で決める
        let thereAtDecision = JoinLane(entry: there.entry, devices: there.devices, platforms: there.platforms, availableAt: thereDecidesAt)
        let hereJoinsLater = (joinGain(pending: order, members: [thereAtDecision], joiner: hereLater, estimateMs: estimateMs) ?? 0) > 0
        let wait = hereJoinsLater
            ? finish(order, thereSlots + slots([hereLater], offset: 0), lanes: lanes, estimateMs: estimateMs).end : alone.end
        guard ahead.end.isFinite else { return nil }
        return wait - ahead.end
    }

    private struct Slot: Equatable { let lane: Int; let device: Int }

    private static func slots(_ lanes: [JoinLane], offset: Int) -> [(worker: Slot, available: Double)] {
        lanes.enumerated().flatMap { i, lane in
            (0..<max(lane.devices, 1)).map { (worker: Slot(lane: offset + i, device: $0), available: lane.availableAt) }
        }
    }

    /// 仮に積む順: どれかのレーンで回せるシナリオだけ、回せるレーンの最短の見込みの長い順(同着は ID 昇順)
    private static func backlogOrder(
        _ pending: [DynamicSplit.Scenario], lanes: [JoinLane], estimateMs: (DynamicSplit.Scenario, Int) -> Double
    ) -> [DynamicSplit.Scenario] {
        // 鍵は1本につき1回だけ出す(先に始める判断は1回の判断で何度も並べ直すので、比較のたびに出さない)
        pending.compactMap { s -> (scenario: DynamicSplit.Scenario, key: Double)? in
            let keys = lanes.filter { $0.platforms.contains(s.platform) }.map { estimateMs(s, $0.entry) }
            return keys.min().map { (s, $0) }
        }.sorted { $0.key != $1.key ? $0.key > $1.key : $0.scenario.id < $1.scenario.id }.map(\.scenario)
    }

    /// 終わりの時刻と、1本でも積まれたレーン。積めないシナリオが残れば無限遠。同着は先頭の担い手の側
    /// (配る側でも同着は先に要求したレーン = 後から来る側に寄せない)。floor = 先に積んだ分の終わり(無ければ 0)
    private static func finish(
        _ order: [DynamicSplit.Scenario], _ workers: [(worker: Slot, available: Double)], lanes: [JoinLane],
        estimateMs: (DynamicSplit.Scenario, Int) -> Double, floor: Double = 0
    ) -> (end: Double, tookBy: Set<Int>) {
        func cost(_ scenario: DynamicSplit.Scenario, _ slot: Slot) -> Double? {
            let lane = lanes[slot.lane]
            return lane.platforms.contains(scenario.platform) ? estimateMs(scenario, lane.entry) : nil
        }
        guard let head = workers.first else { return (order.isEmpty ? floor : .infinity, []) }
        let placed = BacklogPlacement.place(
            jobs: order, requester: head.worker, requesterAvailable: head.available,
            workers: Array(workers.dropFirst()), cost: cost)
        if placed.placements.count < order.count { return (.infinity, []) }
        let end = placed.placements.map { $0.availableBefore + (cost($0.job, $0.worker) ?? 0) }.max() ?? 0
        return (max(end, floor), Set(placed.placements.map(\.worker.lane)))
    }
}
