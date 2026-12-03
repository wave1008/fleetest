// TargetSchedule.decide(RR-8.2)。期待値は手計算で固定する。

import XCTest
@testable import FTCore

final class TargetScheduleTests: XCTestCase {

    private typealias State = TargetSchedule.MachineState

    private func idle(_ m: Int) -> State { State(machine: m, currentTarget: nil, expectedFreeAt: nil) }
    private func busy(_ m: Int, _ unit: String = "x", until: Double?) -> State {
        State(machine: m, currentTarget: unit, expectedFreeAt: until)
    }

    /// unit → [machine: 見込み]。載っていないマシンでは回せない
    private func decide(
        _ machine: Int, now: Double = 1000, unstarted: [String] = [], running: [String: Set<Int>] = [:],
        pending: Set<String>? = nil, machines: [State], alone: [String: [Int: Double]],
        overhead: [Int: Double] = [:], join: [String: [Int: Double]] = [:],
        ahead: [String: [Int: Double]] = [:], asked: ((String, Int, Double) -> Void)? = nil,
        aheadAt: ((Double, Double) -> Double?)? = nil, lpt: Bool = true,
        trace: ((TargetSchedule.HoldTrace) -> Void)? = nil, startedAhead: ((TargetSchedule.StartAhead) -> Void)? = nil
    ) -> TargetSchedule.Decision {
        TargetSchedule.decide(
            for: machine, now: now, unstarted: unstarted, running: running,
            hasPending: { pending?.contains($0) ?? true }, machines: machines,
            aloneMs: { alone[$0]?[$1] }, overheadMs: { overhead[$0] ?? 0 }, joinGainMs: { join[$0]?[$1] },
            startAheadGainMs: { unit, on, at, startAt in
                asked?(unit, on, at)
                return aheadAt.map { $0(at, startAt) } ?? ahead[unit]?[on]
            }, lpt: lpt, holdTrace: trace, startedAhead: startedAhead)
    }

    private typealias Verdict = TargetSchedule.Verdict

    /// 待ちの中身: 控えの最後の1本ごとに、始めなかった理由を判断と同じ順(空き → 回せない → 他の仕事 → 早まり)で返す
    private func traced(_ machine: Int, unstarted: [String], running: [String: Set<Int>] = [:], pending: Set<String>? = nil,
                        machines: [State], alone: [String: [Int: Double]], ahead: [String: [Int: Double]] = [:])
        -> TargetSchedule.HoldTrace? {
        var got: TargetSchedule.HoldTrace?
        _ = decide(machine, unstarted: unstarted, running: running, pending: pending, machines: machines, alone: alone,
                   ahead: ahead, trace: { got = $0 })
        return got
    }

    func testHoldTraceNamesWhyEachCandidateWasNotStarted() {
        // 機械1 の控えの最後 j は機械1 が k も回せる(k は機械2 の控え)ので外れる。k はこのマシンで回せない(機械2 は j も回せるが、
        // 回せない理由が先 = 判断と同じ順)
        let other = traced(0, unstarted: ["j", "k"], machines: [idle(0), busy(1, until: 1200), busy(2, until: 1100)],
                           alone: ["j": [0: 1000, 1: 100, 2: 300], "k": [1: 300, 2: 100]], ahead: ["j": [1: 50]])
        XCTAssertEqual(other?.machine, 0)
        XCTAssertEqual(other?.reconsiderAt, 1100)
        XCTAssertEqual(other?.candidates.map(\.unit), ["j", "k"])
        XCTAssertEqual(other?.candidates.map(\.placedOn), [1, 2])
        XCTAssertEqual(other?.candidates.map(\.placedAt), [1200, 1100])
        XCTAssertEqual(other?.candidates.map(\.verdict), [.placedMachineHasOtherWork(unit: "k", on: 2), .cannotRunHere])

        let join = traced(0, unstarted: ["j"], running: ["x": [2]], machines: [idle(0), busy(1, until: 1200), busy(2, "x", until: 1500)],
                          alone: ["j": [0: 1000, 1: 100], "x": [1: 300, 2: 300]], ahead: ["j": [1: 50]])
        XCTAssertEqual(join?.candidates.map(\.verdict), [.placedMachineCouldJoin(unit: "x")])

        let gains = traced(0, unstarted: ["j"], machines: [idle(0), busy(1, until: 1200)], alone: ["j": [0: 1000, 1: 100]],
                           ahead: ["j": [1: 0.5]])
        XCTAssertEqual(gains?.candidates.map(\.verdict), [.gain(0.5)])
        let none = traced(0, unstarted: ["j"], machines: [idle(0), busy(1, until: 1200)], alone: ["j": [0: 1000, 1: 100]])
        XCTAssertEqual(none?.candidates.map(\.verdict), [.gain(nil)])

        let idleThere = traced(0, unstarted: ["j"], machines: [idle(0), idle(1)], alone: ["j": [0: 1000, 1: 100]])
        XCTAssertEqual(idleThere?.candidates.map(\.verdict), [.placedMachineIdle])
    }

    /// 先に始めたときは、選んだ候補(早まりが最大)の積まれた先・時刻・早まりを返す。ふつうに始める・待つときは返さない
    func testStartedAheadReportsTheChosenCandidate() {
        let alone: [String: [Int: Double]] = ["a": [0: 2000, 1: 100], "b": [0: 2000, 2: 100]]
        let machines = [idle(0), busy(1, until: 1100), busy(2, until: 1300)]
        var got: [TargetSchedule.StartAhead] = []
        XCTAssertEqual(decide(0, unstarted: ["a", "b"], machines: machines, alone: alone, ahead: ["a": [1: 10], "b": [2: 30]],
                              startedAhead: { got.append($0) }), .start("b"))
        XCTAssertEqual(got, [.init(unit: "b", placedOn: 2, placedAt: 1300, gainMs: 30)])
        got = []
        _ = decide(0, unstarted: ["j"], machines: [idle(0), busy(1, until: 1200)], alone: ["j": [0: 1000, 1: 100]],
                   ahead: ["j": [1: 0]], startedAhead: { got.append($0) })
        _ = decide(0, unstarted: ["j"], machines: [idle(0), idle(1)], alone: ["j": [0: 100, 1: 1000]], startedAhead: { got.append($0) })
        XCTAssertEqual(got, [], "待つ・ふつうに始めるときは返さない")
    }

    /// 始める・加わる判断では中身を出さない(待たせたときだけ)
    func testHoldTraceIsOnlyReportedForHolds() {
        XCTAssertNil(traced(0, unstarted: ["j"], machines: [idle(0), busy(1, until: 1200)], alone: ["j": [0: 1000, 1: 100]],
                            ahead: ["j": [1: 50]]))
    }

    // MARK: 先に始める(DR-259)

    /// 終わり際: 最後の対象が速い busy のマシンに積まれても、先に始めて早まるなら遅い空きマシンが始める(後から速いマシンが加わる)
    func testIdleMachineStartsAheadWhenTheGainIsPositive() {
        let alone: [String: [Int: Double]] = ["j": [0: 1000, 1: 100]]
        var seen: [(String, Int, Double)] = []
        XCTAssertEqual(
            decide(0, unstarted: ["j"], machines: [idle(0), busy(1, until: 1200)], alone: alone,
                   ahead: ["j": [1: 50]], asked: { seen.append(($0, $1, $2)) }),
            .start("j"))
        XCTAssertEqual(seen.map(\.0), ["j"])
        XCTAssertEqual(seen.map(\.1), [1])
        XCTAssertEqual(seen.map(\.2), [1200], "積まれた先が手を付ける時刻 = 空く見込み")
    }

    /// 早まらない(0 以下)・このマシンが先に1本も取れない(nil)なら待たせる
    func testHoldsWhenStartingAheadDoesNotHelp() {
        let alone: [String: [Int: Double]] = ["j": [0: 1000, 1: 100]]
        let machines = [idle(0), busy(1, until: 1200)]
        XCTAssertEqual(decide(0, unstarted: ["j"], machines: machines, alone: alone, ahead: ["j": [1: 0]]),
                       .hold(reconsiderAt: 1200))
        XCTAssertEqual(decide(0, unstarted: ["j"], machines: machines, alone: alone, ahead: ["j": [1: -10]]),
                       .hold(reconsiderAt: 1200))
        XCTAssertEqual(decide(0, unstarted: ["j"], machines: machines, alone: alone), .hold(reconsiderAt: 1200))
    }

    /// 候補は他マシンごとの控えの最後の1本だけで、その控えの後ろの時刻を渡す(途中の1本は積まれた先が自分の控えを片付けるまで加われない)
    func testStartsAheadOnlyTheLastJobOfEachMachinesBacklog() {
        // 機械1 は 1050 に空く。a(長い)→ 機械1 で 1050 から・b → 機械1 で 1250 から(a の 200 の後)
        let alone: [String: [Int: Double]] = ["a": [0: 2000, 1: 200], "b": [0: 2000, 1: 100]]
        var seen: [String: Double] = [:]
        XCTAssertEqual(
            decide(0, unstarted: ["a", "b"], machines: [idle(0), busy(1, until: 1050)], alone: alone,
                   ahead: ["a": [1: 99], "b": [1: 30]], asked: { seen[$0] = $2 }),
            .start("b"))
        XCTAssertEqual(seen, ["b": 1250], "途中の a は聞かない")
    }

    /// 控えの最後の1本が複数のマシンにあれば、早まる量が一番大きいものを選ぶ
    func testStartsAheadTheLargestGainAcrossMachines() {
        let alone: [String: [Int: Double]] = ["a": [0: 2000, 1: 100], "b": [0: 2000, 2: 100]]
        let machines = [idle(0), busy(1, until: 1100), busy(2, until: 1100)]
        XCTAssertEqual(decide(0, unstarted: ["a", "b"], machines: machines, alone: alone,
                              ahead: ["a": [1: 10], "b": [2: 30]]), .start("b"))
        XCTAssertEqual(decide(0, unstarted: ["a", "b"], machines: machines, alone: alone,
                              ahead: ["a": [1: 40], "b": [2: 30]]), .start("a"))
    }

    /// 積まれた先が回せる未着手の対象が別のマシンに積まれていれば、空いたときそちらを始める・待つので加わらない = 先に始めない
    func testDoesNotStartAheadWhenThePlacedMachineHasOtherWork() {
        // j は機械1 の控えの最後。k は機械1 でも回せるが機械2 に積まれる → 機械1 は空いても j に加わるとは限らない
        let alone: [String: [Int: Double]] = ["j": [0: 1000, 1: 100], "k": [1: 300, 2: 100]]
        let machines = [idle(0), busy(1, until: 1200), busy(2, until: 1100)]
        XCTAssertEqual(decide(0, unstarted: ["j", "k"], machines: machines, alone: alone, ahead: ["j": [1: 50]]),
                       .hold(reconsiderAt: 1100))
        let kOnlyOn2: [String: [Int: Double]] = ["j": [0: 1000, 1: 100], "k": [2: 100]]
        XCTAssertEqual(decide(0, unstarted: ["j", "k"], machines: machines, alone: kOnlyOn2, ahead: ["j": [1: 50]]),
                       .start("j"))
    }

    /// 積まれた先が今空いていれば先に始めない(そのマシンが自分の要求で始める)
    func testDoesNotStartAheadAJobPlacedOnAnIdleMachine() {
        let alone: [String: [Int: Double]] = ["j": [0: 1000, 1: 100]]
        XCTAssertEqual(decide(0, unstarted: ["j"], machines: [idle(0), idle(1)], alone: alone, ahead: ["j": [1: 500]]),
                       .hold(reconsiderAt: nil))
    }

    /// 積まれた先が加われる走っている対象(残りがあり・まだ加わっていない)があれば、空いたときそちらに加わりうるので先に始めない
    func testDoesNotStartAheadWhenThePlacedMachineCouldJoinAnotherRunningJob() {
        let alone: [String: [Int: Double]] = ["j": [0: 1000, 1: 100], "x": [1: 300, 2: 300]]
        let machines = [idle(0), busy(1, until: 1200), busy(2, "x", until: 1500)]
        XCTAssertEqual(decide(0, unstarted: ["j"], running: ["x": [2]], machines: machines, alone: alone, ahead: ["j": [1: 50]]),
                       .hold(reconsiderAt: 1200))
        XCTAssertEqual(decide(0, unstarted: ["j"], running: ["x": [2]], pending: ["j"], machines: machines, alone: alone,
                              ahead: ["j": [1: 50]]), .start("j"), "x に残りが無ければ加わらない")
    }

    /// 1 ms 未満の早まりは同着(足す順の浮動小数の誤差)とみなして待たせる
    func testSubMillisecondGainIsATie() {
        let alone: [String: [Int: Double]] = ["j": [0: 1000, 1: 100]]
        let machines = [idle(0), busy(1, until: 1200)]
        XCTAssertEqual(decide(0, unstarted: ["j"], machines: machines, alone: alone, ahead: ["j": [1: 0.5]]),
                       .hold(reconsiderAt: 1200))
        XCTAssertEqual(TargetSchedule.startAheadMinimumGainMs, 1)
        XCTAssertEqual(TargetSchedule.startAheadProbeResolutionMs, 100)
        XCTAssertEqual(TargetSchedule.startAheadProbeLimit, 100)
    }

    /// 積まれた先が見込みを過ぎている間は、先に始めて早まり始める時刻を見直しの時刻に入れる(安全弁の時刻より前)。
    /// 機械1 は見込み 900 を超過(now 1000 で空く時刻 1100)。j は機械1 の控えの最後に 1100。安全弁の時刻は 900 + 1000 - 100 = 1800。
    /// 早まりを「積まれた時刻 - 先に始める時刻 - 150」とすると、t の積まれた時刻は 1100 + 2(t - 1000) なので t - 1050 >= 1 → 1051 から。
    /// 刻み 100 で前から探して(1000〜1800)1100
    func testOverdueHoldReconsidersWhenStartingAheadTurnsPositive() {
        let alone: [String: [Int: Double]] = ["j": [0: 1000, 1: 100]]
        XCTAssertEqual(
            decide(0, now: 1000, unstarted: ["j"], machines: [idle(0), busy(1, until: 900)], alone: alone,
                   aheadAt: { placedAt, startAt in placedAt - startAt - 150 }),
            .hold(reconsiderAt: 1100))
        XCTAssertEqual(
            decide(0, now: 1000, unstarted: ["j"], machines: [idle(0), busy(1, until: 900)], alone: alone,
                   aheadAt: { _, _ in nil }),
            .hold(reconsiderAt: 1800), "早まらないなら安全弁の時刻だけ")
    }

    /// 見込みを過ぎていなくても、遅く始めるほうが早まる窓がある(遅いマシンが2本目を抱えずに済む)ので見直しの時刻に入れる。
    /// 遅いマシン L・M 各 10s / 速いマシン各 1s・15s に空く。今始めると L(0〜10s)と M(10〜20s)= 20s > 待つ 17s。
    /// t に始めると t >= 5s で M を速いマシンへ残せる → max(t + 10s, 16s) < 17s は 5s〜7s。刻み max(100, 15000 / 100) = 150 → 5100
    func testHoldReconsidersAtALaterWindowWhereStartingAheadPays() {
        let alone: [String: [Int: Double]] = ["j": [0: 20000, 1: 2000]]
        let pending = scenarios("L", "M")
        XCTAssertEqual(
            decide(0, now: 0, unstarted: ["j"], machines: [idle(0), busy(1, until: 15000)], alone: alone,
                   aheadAt: { placedAt, startAt in
                       TargetSchedule.startAheadGain(
                           pending: pending, here: self.joinLane(0, devices: 1, at: startAt),
                           there: self.joinLane(1, devices: 1, at: placedAt), thereDecidesAt: placedAt, hereJoinsAt: placedAt,
                           estimateMs: { _, entry in entry == 0 ? 10000 : 1000 })
                   }),
            .hold(reconsiderAt: 5100))
    }

    /// このマシンで回せない対象は先に始めない(候補に入らない)
    func testNeverStartsAheadAJobThisMachineCannotRun() {
        let alone: [String: [Int: Double]] = ["x": [1: 100]]
        var asked = false
        XCTAssertEqual(
            decide(0, unstarted: ["x"], machines: [idle(0), busy(1, until: 1200)], alone: alone,
                   ahead: ["x": [1: 50]], asked: { _, _, _ in asked = true }),
            .done)
        XCTAssertFalse(asked)
    }

    /// `--no-lpt`: 見込みの長さではなく宣言の順に試す
    func testNoLPTTriesJobsInDeclarationOrder() {
        let alone: [String: [Int: Double]] = ["a": [0: 100, 1: 100], "b": [0: 300, 1: 300]]
        XCTAssertEqual(
            decide(0, unstarted: ["a", "b"], machines: [idle(0), idle(1)], alone: alone, lpt: false), .start("a"))
    }

    func testEqualIdleMachinesStartLongest() {
        let alone: [String: [Int: Double]] = ["a": [0: 100, 1: 100], "b": [0: 300, 1: 300]]
        XCTAssertEqual(
            decide(0, unstarted: ["a", "b"], machines: [idle(0), idle(1)], alone: alone), .start("b"))
    }

    func testTieBreaksByJobIdAscending() {
        let alone: [String: [Int: Double]] = ["b": [0: 100, 1: 100], "a": [0: 100, 1: 100]]
        XCTAssertEqual(
            decide(0, unstarted: ["b", "a"], machines: [idle(0), idle(1)], alone: alone), .start("a"))
    }

    func testSlowMachineHoldsWhenFastIdleMachineExistsButStartsJobOnlyItCanRun() {
        // 機械0は遅い(1000)・機械1は速い(100)で空いている。j は両方で回せる → 待つ。k は機械0だけ → 始める
        let both: [String: [Int: Double]] = ["j": [0: 1000, 1: 100]]
        XCTAssertEqual(
            decide(0, unstarted: ["j"], machines: [idle(0), idle(1)], alone: both), .hold(reconsiderAt: nil))
        let withK: [String: [Int: Double]] = ["j": [0: 1000, 1: 100], "k": [0: 50]]
        XCTAssertEqual(
            decide(0, unstarted: ["j", "k"], machines: [idle(0), idle(1)], alone: withK), .start("k"))
    }

    func testSlowHoldsUntilFastBusyMachineFreesSoon() {
        // 機械1は 1200 に空く見込み。alt = 1200 + 100 = 1300 < here = 2000 → 待つ・1200 に再判断
        let alone: [String: [Int: Double]] = ["j": [0: 1000, 1: 100]]
        XCTAssertEqual(
            decide(0, unstarted: ["j"], machines: [idle(0), busy(1, until: 1200)], alone: alone),
            .hold(reconsiderAt: 1200))
    }

    func testSlowMachineStartsWhenFastMachineHasBacklog() {
        // 機械1(速い)は 1050 に空く。j1 は機械1 で 1150 に終わる → 機械1へ積む。j2 は機械1 だと 1250・機械0 だと 1200 → 機械0 が始める
        let alone: [String: [Int: Double]] = ["j1": [0: 200, 1: 100], "j2": [0: 200, 1: 100]]
        let machines = [idle(0), busy(1, until: 1050)]
        XCTAssertEqual(decide(0, unstarted: ["j1", "j2"], machines: machines, alone: alone), .start("j2"))
        XCTAssertEqual(decide(0, unstarted: ["j1"], machines: machines, alone: alone), .hold(reconsiderAt: 1050))
    }

    func testJobOnlyOtherMachineCanRunCountsAsItsBacklog() {
        // x は機械1 だけ(2000)。先に積むと機械1 は 3000 まで塞がる → j は機械0 で 2000 < 機械1 で 3100 → 始める
        let alone: [String: [Int: Double]] = ["j": [0: 1000, 1: 100], "x": [1: 2000]]
        XCTAssertEqual(
            decide(0, unstarted: ["j", "x"], machines: [idle(0), idle(1)], alone: alone), .start("j"))
    }

    func testOverdueReconsiderTimeCountsBacklog() {
        // 機械1 は見込み 900 を超過(freeAt 1100)。a → 機械1(1200)・b → 機械1(1300)で待つ。
        // b の反転は 900 + 1000 - 100 - (1200 - 1100) = 1700。now=1700: freeAt 2500・a → 機械1(2600)・b は 2700 で同着 → 始める
        let alone: [String: [Int: Double]] = ["a": [0: 1000, 1: 100], "b": [0: 1000, 1: 100]]
        let machines = [idle(0), busy(1, until: 900)]
        XCTAssertEqual(
            decide(0, now: 1000, unstarted: ["a", "b"], machines: machines, alone: alone), .hold(reconsiderAt: 1700))
        XCTAssertEqual(decide(0, now: 1700, unstarted: ["a", "b"], machines: machines, alone: alone), .start("b"))
    }

    func testBusyMachineWithoutEstimateIsNotWaitedFor() {
        let alone: [String: [Int: Double]] = ["j": [0: 1000, 1: 100]]
        XCTAssertEqual(
            decide(0, unstarted: ["j"], machines: [idle(0), busy(1, until: nil)], alone: alone), .start("j"))
    }

    func testOverdueValveFlips() {
        // 機械1の見込み 900 は now=1000 を過ぎている(超過100)。freeAt = 1100 → alt = 1200 < here = 2000 → 待つ
        // 反転時刻 t = 900 + 1000 - 100 = 1800。now=1800 では freeAt = 1800+900=2700 → alt 2800 >= here 2800 → 始める
        let alone: [String: [Int: Double]] = ["j": [0: 1000, 1: 100]]
        let machines = [idle(0), busy(1, until: 900)]
        XCTAssertEqual(
            decide(0, now: 1000, unstarted: ["j"], machines: machines, alone: alone), .hold(reconsiderAt: 1800))
        XCTAssertEqual(
            decide(0, now: 1800, unstarted: ["j"], machines: machines, alone: alone), .start("j"))
    }

    func testOverheadIsCountedOnBothSides() {
        // here = 1000 + 500 + 100 = 1600 / alt = 1000 + 0 + 100 = 1100 → 待つ
        let alone: [String: [Int: Double]] = ["j": [0: 100, 1: 100]]
        XCTAssertEqual(
            decide(0, unstarted: ["j"], machines: [idle(0), idle(1)], alone: alone, overhead: [0: 500]),
            .hold(reconsiderAt: nil))
    }

    func testJoinOnlyWhenNoUnstartedCandidate() {
        // 未着手 u があるうちは join せず待つ(u は機械1が速く空いている)
        let alone: [String: [Int: Double]] = ["u": [0: 1000, 1: 100], "r": [0: 1000, 1: 1000]]
        XCTAssertEqual(
            decide(
                0, unstarted: ["u"], running: ["r": [1]], machines: [idle(0), busy(1, "r", until: 5000)],
                alone: alone),
            .start("u"))
        let blocked: [String: [Int: Double]] = ["u": [0: 1000, 1: 100], "r": [0: 1000, 1: 1000]]
        XCTAssertEqual(
            decide(
                0, unstarted: ["u"], running: ["r": [1]], machines: [idle(0), idle(1)], alone: blocked),
            .hold(reconsiderAt: nil))
        // 未着手が無ければ join
        XCTAssertEqual(
            decide(0, running: ["r": [1]], machines: [idle(0), busy(1, "r", until: 5000)], alone: alone,
                   join: ["r": [0: 500]]),
            .join("r"))
    }

    func testJoinChoosesLargestGain() {
        let alone: [String: [Int: Double]] = [
            "r1": [0: 1000, 1: 1000], "r2": [0: 1000, 2: 4000],
        ]
        XCTAssertEqual(
            decide(
                0, running: ["r1": [1], "r2": [2]],
                machines: [idle(0), busy(1, "r1", until: nil), busy(2, "r2", until: nil)], alone: alone,
                join: ["r1": [0: 500], "r2": [0: 3200]]),
            .join("r2"))
    }

    func testJoinRejectedWhenGainIsNotPositive() {
        // 早まらない(0)・1本ももらえない(nil)→ 加わらない・走っている対象があるので待つ
        let alone: [String: [Int: Double]] = ["r": [0: 1000, 1: 1000]]
        for join: [String: [Int: Double]] in [["r": [0: 0]], [:]] {
            XCTAssertEqual(
                decide(0, running: ["r": [1]], machines: [idle(0), busy(1, "r", until: nil)], alone: alone, join: join),
                .hold(reconsiderAt: nil))
        }
    }

    private func joinLane(_ entry: Int, devices: Int, at t: Double, _ platforms: Set<String> = ["ios"]) -> TargetSchedule.JoinLane {
        TargetSchedule.JoinLane(entry: entry, devices: devices, platforms: platforms, availableAt: t)
    }

    private func scenarios(_ ids: String...) -> [DynamicSplit.Scenario] {
        ids.map { DynamicSplit.Scenario(id: $0, variant: nil, platform: "ios") }
    }

    func testJoinGainIsNilWhenFastMembersTakeEverythingBeforeJoinerArrives() {
        // 担当 2 台が a・b を 10 で終える。加わる側は固定費の後 30 に空く → 1本も積まれない
        XCTAssertNil(TargetSchedule.joinGain(
            pending: scenarios("a", "b"), members: [joinLane(0, devices: 2, at: 0)], joiner: joinLane(1, devices: 1, at: 30),
            estimateMs: { _, _ in 10 }))
    }

    func testJoinGainIgnoresScenariosNeitherSideCanRun() {
        // x は android(担当にも加わる側にも回せない = 他のマシンの担当分)。積まずに ios の4本だけで見る → 15 早まる
        let pending = scenarios("a", "b", "c", "d") + [DynamicSplit.Scenario(id: "x", variant: nil, platform: "android")]
        XCTAssertEqual(TargetSchedule.joinGain(
            pending: pending, members: [joinLane(0, devices: 1, at: 0)],
            joiner: joinLane(1, devices: 1, at: 5), estimateMs: { _, _ in 10 }), 15)
    }

    func testJoinGainCountsDiscreteScenarios() {
        // 担当 1 台(0 に空く)・加わる側 1 台(5 に空く)・各 10。a → 担当 10・b → 加わる側 15・c → 担当 20・d → 加わる側 25
        // 加わると 25・加わらないと 40 → 15 早まる
        XCTAssertEqual(TargetSchedule.joinGain(
            pending: scenarios("a", "b", "c", "d"), members: [joinLane(0, devices: 1, at: 0)],
            joiner: joinLane(1, devices: 1, at: 5), estimateMs: { _, _ in 10 }), 15)
    }

    // MARK: startAheadGain(DR-259。配り手の動きを写す)

    /// 遅いマシン(entry 0・速いマシンの 10 倍)。L は速いマシンで 10s・S は 1s
    private func tenTimesSlower(_ s: DynamicSplit.Scenario, _ entry: Int) -> Double {
        (s.id == "L" ? 10000 : 1000) * (entry == 0 ? 10 : 1)
    }

    /// 先に始めると、配り手は遅いマシンだけを知るので一番長い L を渡す(100s)。待てば速いマシンが 5s から L を、
    /// 遅いマシンが後から加わって S を1本取り 17s に終わる → 早まらない(負)
    func testStartAheadCountsTheLongestScenarioTheLoneSlowLaneReceives() throws {
        let gain = try XCTUnwrap(TargetSchedule.startAheadGain(
            pending: scenarios("L", "S1", "S2", "S3"), here: joinLane(0, devices: 1, at: 0),
            there: joinLane(1, devices: 1, at: 5000), thereDecidesAt: 5000, hereJoinsAt: 5000, estimateMs: tenTimesSlower))
        XCTAssertEqual(gain, 17000 - 100000)
    }

    /// 終わり際の2本: 遅いマシンが1本(0〜10s)・速いマシンが空いた 10s から残り1本(11s)。待てば速いマシンだけで 12s → 1s 早まる
    func testStartAheadGainOnTheLastTwoScenarios() {
        XCTAssertEqual(TargetSchedule.startAheadGain(
            pending: scenarios("B1", "B2"), here: joinLane(0, devices: 1, at: 0),
            there: joinLane(1, devices: 1, at: 10000), thereDecidesAt: 10000, hereJoinsAt: 10000,
            estimateMs: { _, entry in entry == 0 ? 10000 : 1000 }), 1000)
    }

    /// 待った場合も遅いマシンは後から加われる。3本・遅いマシンは2倍・速いマシンは 2s に空く: 先に始めると 4s・待って速いマシンだけなら 5s・
    /// 待って遅いマシンが 2s から加われば 4s → 早まらない(0)。後から加わる時刻を数えないと 1s 早まると読む
    func testStartAheadComparesAgainstJoiningLater() {
        let pending = scenarios("B1", "B2", "B3")
        let estimate: (DynamicSplit.Scenario, Int) -> Double = { _, entry in entry == 0 ? 2000 : 1000 }
        XCTAssertEqual(TargetSchedule.startAheadGain(
            pending: pending, here: joinLane(0, devices: 1, at: 0), there: joinLane(1, devices: 1, at: 2000), thereDecidesAt: 2000,
            hereJoinsAt: 2000, estimateMs: estimate), 0)
        XCTAssertEqual(TargetSchedule.startAheadGain(
            pending: pending, here: joinLane(0, devices: 1, at: 0), there: joinLane(1, devices: 1, at: 2000), thereDecidesAt: 2000,
            hereJoinsAt: .infinity, estimateMs: estimate), 1000)
    }

    /// 積まれた先が空いた時刻に加わるかは加わる判定と同じ見方(担当は今空くとみなす)で決める。同じ速さの2台・s1 = 10s・s2 = 1s:
    /// 先に始めると here が s1(0〜10s)。there は 5s に空くが、加わる判定では here が 5s に空くとみなして同着で s2 を here に置く = 加わらない。
    /// よって s2 も here(10〜11s)→ 11s。待てば there が s1(5〜15s)・here が 5s から加わって s2 → 15s。早まりは 4s(加わると読むと 5s)
    func testStartAheadUsesTheJoinDecisionOfThePlacedMachine() {
        XCTAssertEqual(TargetSchedule.startAheadGain(
            pending: scenarios("s1", "s2"), here: joinLane(0, devices: 1, at: 0),
            there: joinLane(1, devices: 1, at: 5000), thereDecidesAt: 5000, hereJoinsAt: 5000,
            estimateMs: { s, _ in s.id == "s1" ? 10000 : 1000 }), 4000)
    }

    /// 加わる判定が見る残りは、there が決める時刻(固定費を払う前)にまだ配られていない分 = here がその後に取る分も入る。
    /// here は各 1s・there は各 0.1s。there は 1s に決め 6s に加わる。here は a〜f を 0〜6s に取り、そのうち b〜f は 1s より後。
    /// 残り b〜g で見ると there は g を取る = 加わる → g は there(6〜6.1s)で 6.1s。待てば there が 6s から全部(6.7s)・here は加わる判定で
    /// there が 1s に空くとみなされ1本ももらえない = 加わらない → 0.6s 早まる(g だけで見ると加わらず、g を here が 6〜7s で回す = 0.3s 遅れると読む)
    func testJoinDecisionSeesScenariosDealtAfterTheDecision() {
        XCTAssertEqual(TargetSchedule.startAheadGain(
            pending: scenarios("a", "b", "c", "d", "e", "f", "g"), here: joinLane(0, devices: 1, at: 0),
            there: joinLane(1, devices: 1, at: 6000), thereDecidesAt: 1000, hereJoinsAt: 1000,
            estimateMs: { _, entry in entry == 0 ? 1000 : 100 }) ?? .nan, 600, accuracy: 0.001)
    }

    /// 速いマシンが加わるまでに遅いマシンが1本も始められなければ nil
    func testStartAheadIsNilWhenTheSlowLaneCannotStartBeforeTheJoin() {
        XCTAssertNil(TargetSchedule.startAheadGain(
            pending: scenarios("B1", "B2"), here: joinLane(0, devices: 1, at: 5000),
            there: joinLane(1, devices: 1, at: 5000), thereDecidesAt: 5000, hereJoinsAt: 5000, estimateMs: { _, _ in 1000 }))
    }

    func testJoinSkipsJobWithoutPendingOrAlreadyJoined() {
        let alone: [String: [Int: Double]] = ["r": [0: 1000, 1: 1000]]
        XCTAssertEqual(
            decide(
                0, running: ["r": [1]], pending: [], machines: [idle(0), busy(1, "r", until: nil)], alone: alone),
            .done)
        XCTAssertEqual(
            decide(
                0, running: ["r": [0, 1]], machines: [busy(0, "r", until: nil), busy(1, "r", until: nil)],
                alone: alone),
            .hold(reconsiderAt: nil))
    }

    func testDoneWhenNothingLeft() {
        XCTAssertEqual(decide(0, machines: [idle(0)], alone: [:]), .done)
    }

    func testMachineNeverGetsJobItCannotRun() {
        // 機械0では回せない対象しか無い → start でも join でもない
        let alone: [String: [Int: Double]] = ["u": [1: 100], "r": [1: 100]]
        XCTAssertEqual(
            decide(
                0, unstarted: ["u"], running: ["r": [1]], machines: [idle(0), busy(1, "r", until: nil)],
                alone: alone),
            .done)
    }
}
