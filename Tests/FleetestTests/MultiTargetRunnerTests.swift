// 複数対象の1回実行(RR-8.2)の配り手と CLI の口。デバイスもプロセスも使わない
// (子の起動は偽物・時計とタイマーは手動)。

import XCTest
import ArgumentParser
import FTCore
import FTRemote
@testable import fleetest

final class MultiTargetRunnerTests: XCTestCase {

    // MARK: - 偽の環境

    private final class Harness: @unchecked Sendable {
        // @unchecked の根拠: 可変状態は全部 LockedValue の中
        let clock = LockedValue(0.0)
        let timers = LockedValue<[(afterMs: Double, fire: @Sendable () -> Void)]>([])
        let launches = LockedValue<[(unit: String, machine: Int)]>([])
        let finishers = LockedValue<[String: @Sendable (Int32) -> Void]>([:])
        let pending = LockedValue<[String: [DynamicSplit.Scenario]]>([:])
        let exited = LockedValue<[(unit: String, entry: Int)]>([])
        let interrupted = LockedValue<[String]>([])
        /// 起動の口が呼ばれた直後に呼ぶ(起動の合間に中断が来る順序を作る)
        let onLaunch = LockedValue<(@Sendable () -> Void)?>(nil)
        let outMachines = LockedValue<[(machine: Int, code: Int32)]>([])
        /// 取り直しの口が呼ばれたマシン / その答え(false = 取れない)
        let reacquireCalls = LockedValue<[Int]>([])
        let reacquireResult = LockedValue<Bool>(false)
        /// 取り直しの口の中で呼ぶ処理(順序を作るテスト用)
        let onReacquire = LockedValue<(@Sendable () -> Void)?>(nil)
        /// 外す口の中で呼ぶ処理(順序を作るテスト用)
        let onOut = LockedValue<(@Sendable () -> Void)?>(nil)
        let logs = LockedValue<[String]>([])
        var coordinator: MultiTargetCoordinator!

        static func key(_ unit: String, _ machine: Int) -> String { "\(unit)#\(machine)" }

        /// lanes: 対象 → そのマシンの添字の集合(entry はマシンの添字と同じにする)。scenarios: 対象 → 本数。
        /// msPerScenario: マシン → 1本の見込み[ms](無ければ 1000)。overheadMs: マシン → 固定費[ms](無ければ 0)
        init(machines: Int, lanes: [String: Set<Int>], scenarios: [String: Int], order: [String],
             msPerScenario: [Int: Double] = [:], overheadMs: [Int: Double] = [:]) {
            for (unit, count) in scenarios {
                pending.withLock {
                    $0[unit] = (0..<count).map { DynamicSplit.Scenario(id: "\(unit).s\($0)", variant: nil, platform: "ios") }
                }
            }
            let specs = order.map { id -> MultiTargetCoordinator.TargetUnit in
                var laneMap: [Int: MultiTargetCoordinator.Lane] = [:]
                for machine in lanes[id] ?? [] {
                    laneMap[machine] = .init(entry: machine, devices: 1, platforms: ["ios"])
                }
                return MultiTargetCoordinator.TargetUnit(
                    id: id, lanes: laneMap,
                    pending: { [self] in pending.withLock { $0[id] ?? [] } },
                    estimateMs: { _, entry in msPerScenario[entry] ?? 1000 },
                    childExited: { [self] entry in exited.withLock { $0.append((id, entry)) } },
                    interrupt: { [self] in interrupted.withLock { $0.append(id) } })
            }
            coordinator = MultiTargetCoordinator(
                units: specs, machineCount: machines, overheadMs: (0..<machines).map { overheadMs[$0] ?? 0 },
                nowMs: { [self] in clock.withLock { $0 } },
                timer: { [self] afterMs, fire in
                    timers.withLock { $0.append((afterMs, fire)) }
                    return {}
                },
                machineLabels: (0..<machines).map { "m\($0)" },
                launch: { [self] unit, machine, finished in
                    launches.withLock { $0.append((unit, machine)) }
                    finishers.withLock { $0[Self.key(unit, machine)] = finished }
                    onLaunch.withLock { $0 }?()
                },
                log: { [self] line in logs.withLock { $0.append(line) } },
                onMachineOut: { [self] machine, code in
                    outMachines.withLock { $0.append((machine, code)) }
                    onOut.withLock { hook in defer { hook = nil }; return hook }?()
                },
                tryReacquire: { [self] machine in
                    reacquireCalls.withLock { $0.append(machine) }
                    onReacquire.withLock { $0 }?()
                    return reacquireResult.withLock { $0 }
                })
        }

        /// 張られている(まだ撃っていない)タイマーの待ち[ms]
        var timerDelays: [Double] { timers.withLock { $0.map(\.afterMs) } }

        /// 張られたタイマーを全部撃つ(手動の時計を進めたあとに呼ぶ)
        func fireTimers() {
            let pendingTimers = timers.withLock { list -> [(afterMs: Double, fire: @Sendable () -> Void)] in
                defer { list = [] }
                return list
            }
            for timer in pendingTimers { timer.fire() }
        }

        var launched: [String] { launches.withLock { $0.map { "\($0.unit)@\($0.machine)" } } }

        /// 対象の残りを配り切った状態にしてから、その子を終わらせる
        func finish(_ unit: String, _ machine: Int, code: Int32 = 0, drain: Bool = true) {
            if drain { pending.withLock { $0[unit] = [] } }
            let finisher = finishers.withLock { $0[Self.key(unit, machine)] }
            XCTAssertNotNil(finisher, "\(unit)@\(machine) の子が起こされていない")
            finisher?(code)
        }
    }

    // MARK: - 配り手

    func testTwoJobsTwoMachinesStartAtOnceLongestFirst() {
        let h = Harness(machines: 2, lanes: ["A": [0, 1], "B": [0, 1]],
                        scenarios: ["A": 10, "B": 2], order: ["B", "A"])
        h.coordinator.start()
        XCTAssertEqual(h.launched.count, 2, "空いている2台が両方すぐ対象を取る: \(h.launched)")
        XCTAssertEqual(h.launched.first, "A@0", "見込みの長い対象から取る(宣言順 B,A に依らない)")
        XCTAssertEqual(Set(h.launched), ["A@0", "B@1"])
    }

    /// 速いマシンの対象が見込みより遅れている(残りが減らない)とき、遅いマシンは待ち続けず未着手の対象を取る。
    /// 終わる見込みを毎回「今 + 残り」で作り直すと期限を過ぎた側へ倒れず、安全弁が効かなかった。
    /// B は1本だけ(先に始めて早まる時刻 = 安全弁が倒れる時刻になり、先に始める規則 DR-259 と切り分けられる)
    func testSlowerMachineStopsWaitingOnceTheFastMachineIsOverdue() {
        let h = Harness(machines: 2, lanes: ["A": [0], "B": [0, 1]],
                        scenarios: ["A": 10, "B": 1], order: ["A", "B"], msPerScenario: [0: 1000, 1: 30000])
        h.coordinator.start()
        XCTAssertEqual(h.launched, ["A@0"], "遅いマシンは速いマシンが空くのを待つ(10s + 1s < 30s)")
        // A は 10s の見込み。超過ぶん倒した空き時刻 2t - 10s + 1s >= t + 30s になるのは 39s から
        h.clock.withLock { $0 = 38000 }
        h.fireTimers()
        XCTAssertEqual(h.launched, ["A@0"], "まだ待つほうが早い: \(h.launched)")
        h.clock.withLock { $0 = 40000 }
        h.fireTimers()
        XCTAssertEqual(h.launched, ["A@0", "B@1"], "速いマシンが見込みを大きく過ぎたら遅いマシンが取る: \(h.launched)")
    }

    /// 速いマシンが見込みを過ぎている間、B が複数本なら、安全弁(t + 60s <= 2t - 10s + 2s = 68s)より前に先に始める側(DR-259)で取る。
    /// 先に始めると遅いマシンが B の1本を t + 30s まで・速いマシンが 2t - 10s から残りの1本。待てば 2t - 8s → 38s を過ぎると早まる。
    /// 見直しのタイマーはその時刻(30s〜68s を 100 回 = 刻み 380ms で前から探して 38.36s)に張られる。早まるのは 41s ごろまでの窓だけ(遅すぎると遅いマシンが
    /// 2本とも1台で回して早まらない)
    func testOverdueFastMachineWithSeveralScenariosLetsTheSlowMachineStartAhead() throws {
        let h = Harness(machines: 2, lanes: ["A": [0], "B": [0, 1]],
                        scenarios: ["A": 10, "B": 2], order: ["A", "B"], msPerScenario: [0: 1000, 1: 30000])
        h.coordinator.start()
        XCTAssertEqual(h.launched, ["A@0"])
        h.clock.withLock { $0 = 30000 }
        h.fireTimers()
        XCTAssertEqual(h.launched, ["A@0"], "30s では先に始めても早まらない: \(h.launched)")
        let due = try XCTUnwrap(h.timerDelays.min()) + 30000
        XCTAssertTrue((38000...38400).contains(due), "見直しは早まり始める 38s 台(安全弁の 68s ではない): \(due)")
        h.clock.withLock { $0 = due }
        h.fireTimers()
        XCTAssertEqual(h.launched, ["A@0", "B@1"], "見直しの時刻に先に始める: \(h.launched)")
    }

    /// 終わり際の最後の対象が速いマシンの控えに積まれても、先に始めて終わりが早まるなら遅い空きマシンが始め、
    /// 速いマシンは空いたら加わる(DR-259)。B は 2 本: 速いマシンだけなら 10s から 12s、遅いマシンが 1 本先に回せば 11s
    func testIdleSlowMachineStartsAheadAndTheFastMachineJoinsLater() {
        let h = Harness(machines: 2, lanes: ["A": [0], "B": [0, 1]],
                        scenarios: ["A": 10, "B": 2], order: ["A", "B"], msPerScenario: [0: 1000, 1: 10000])
        h.coordinator.start()
        XCTAssertEqual(h.launched, ["A@0", "B@1"], "遅いマシンが待たずに B を始める: \(h.launched)")
        let aheads = h.logs.withLock { $0 }.filter { $0.hasPrefix("[schedule] m1 starts B ahead of m0") }
        XCTAssertEqual(aheads.count, 1, "先に始めた判断をログに出していない: \(h.logs.withLock { $0 })")
        h.clock.withLock { $0 = 10000 }
        h.finish("A", 0)
        XCTAssertEqual(h.launched, ["A@0", "B@1", "B@0"], "速いマシンは空いたら B に加わる: \(h.launched)")
    }

    /// 置かれた先の固定費を足して比べる。A は 9.8s に空き、マシン0 の固定費 0.5s で B を始めるのは 10.3s。遅いマシン(1本 10s)が
    /// 先に始めると 10s に1本目を終えて2本目も取る = 20s、待てば 12.3s → 待つ(固定費を足さないと 9.8s に始まり、1本目の後は待つ側が取る = 先に始める)
    func testStartAheadCountsTheOverheadOfThePlacedMachine() {
        let h = Harness(machines: 2, lanes: ["A": [0], "B": [0, 1]],
                        scenarios: ["A": 10, "B": 2], order: ["A", "B"], msPerScenario: [0: 980, 1: 10000],
                        overheadMs: [0: 500])
        h.coordinator.start()
        XCTAssertEqual(h.launched, ["A@0"], "置かれた先の固定費を足していない: \(h.launched)")
    }

    /// 待たせた判断の中身をログへ1行出し、同じ判断が続く間は出し直さない(測る口。DR-259 が始めなかった理由を回帰のログから読む)
    func testHoldIsLoggedOnceWithItsReason() {
        let h = Harness(machines: 2, lanes: ["A": [0], "B": [0, 1]],
                        scenarios: ["A": 10, "B": 2], order: ["A", "B"], msPerScenario: [0: 980, 1: 10000],
                        overheadMs: [0: 500])
        h.coordinator.start()
        let holds = { h.logs.withLock { $0 }.filter { $0.hasPrefix("[schedule]") } }
        XCTAssertEqual(holds().count, 1, "\(holds())")
        XCTAssertTrue(holds().first?.hasPrefix("[schedule] m1 waits — B (placed on m0 at +") == true, "\(holds())")
        XCTAssertTrue(holds().first?.contains("starting now would gain -") == true, "\(holds())")
        h.timers.withLock { $0 }.last?.fire()   // 同じ時刻に判断し直す = 同じ判断
        XCTAssertFalse(h.launched.contains("B@1"), "\(h.launched)")
        XCTAssertEqual(holds().count, 1, "同じ判断を出し直した: \(holds())")
    }

    func testStartAheadLineNamesThePlacedMachineAndTheGain() {
        XCTAssertEqual(MultiTargetCoordinator.startAheadLine(
            .init(unit: "J", placedOn: 0, placedAt: 31000, gainMs: 8250), machine: 1, now: 1000, labels: ["local", "M4Max"]),
            "[schedule] M4Max starts J ahead of local (placed there at +30.0s; expected to finish 8.2s earlier than waiting)")
    }

    func testHoldLineNamesTheOtherWorkOfThePlacedMachine() {
        let trace = TargetSchedule.HoldTrace(machine: 1, reconsiderAt: 3000, candidates: [
            .init(unit: "J", placedOn: 0, placedAt: 2000, verdict: .placedMachineHasOtherWork(unit: "K", on: 2)),
            .init(unit: "K", placedOn: 2, placedAt: 1500, verdict: .placedMachineCouldJoin(unit: "X")),
        ])
        XCTAssertEqual(MultiTargetCoordinator.holdLine(trace, now: 1000, labels: ["local", "M4Max", "M1Max"]),
                       "[schedule] M4Max waits — J (placed on local at +1.0s): local can also run K, placed on M1Max;"
                       + " K (placed on M1Max at +0.5s): M1Max could join X; reconsider at +2.0s")
    }

    func testThirdMachineJoinsTheLongestRunningJobWhenNothingIsUnstarted() {
        let h = Harness(machines: 3, lanes: ["A": [0, 1, 2], "B": [0, 1, 2]],
                        scenarios: ["A": 10, "B": 2], order: ["A", "B"])
        h.coordinator.start()
        XCTAssertTrue(h.launched.contains("A@2"), "未開始が無い終わり際は残りの多い対象に加わる: \(h.launched)")
    }

    /// 加わっても1本ももらえないなら加わらない(子 run の後始末のぶん終わりを延ばした)。
    /// A・B は各 2 本 × 1s を1台ずつで回す。マシン2 は固定費 1.5s → 2.5s にしか空かず、2本目も担当が 2s で終える。
    /// 量を割れるものとして見ると 2s → 1.75s に早まる計算になり加わっていた
    func testMachineDoesNotJoinWhenItWouldReceiveNoScenario() {
        let h = Harness(machines: 3, lanes: ["A": [0, 1, 2], "B": [0, 1, 2]],
                        scenarios: ["A": 2, "B": 2], order: ["A", "B"], overheadMs: [2: 1500])
        h.coordinator.start()
        XCTAssertEqual(Set(h.launched), ["A@0", "B@1"], "1本ももらえないマシン2が加わった: \(h.launched)")
    }

    func testMachineWithoutALaneNeverGetsTheJob() {
        let h = Harness(machines: 2, lanes: ["C": [0], "D": [0, 1]],
                        scenarios: ["C": 10, "D": 4], order: ["C", "D"])
        h.coordinator.start()
        h.finish("D", 1)
        h.finish("C", 0)
        XCTAssertFalse(h.launched.contains("C@1"), "レーンの無いマシンへ配った: \(h.launched)")
        XCTAssertTrue(h.launched.allSatisfy { !$0.hasPrefix("C@") || $0 == "C@0" })
    }

    func testChildExitStartsTheNextJobOnThatMachine() {
        let h = Harness(machines: 1, lanes: ["A": [0], "B": [0]],
                        scenarios: ["A": 5, "B": 1], order: ["A", "B"])
        h.coordinator.start()
        XCTAssertEqual(h.launched, ["A@0"], "マシンは同時に1つの子だけ")
        h.finish("A", 0)
        XCTAssertEqual(h.launched, ["A@0", "B@0"])
        XCTAssertEqual(h.exited.withLock { $0.map { "\($0.unit):\($0.entry)" } }, ["A:0"],
                       "子が終わったら対象の配り手へ知らせる")
        h.finish("B", 0)
        XCTAssertEqual(h.coordinator.statuses, [.finished])
    }

    func testWaitUntilFinishedReturnsAfterEverythingEnds() async {
        let h = Harness(machines: 1, lanes: ["A": [0]], scenarios: ["A": 1], order: ["A"])
        h.coordinator.start()
        h.finish("A", 0)
        await h.coordinator.waitUntilFinished()
        XCTAssertTrue(h.coordinator.unstartedTargets.isEmpty)
    }

    func testInterruptStopsStartingAndWaitsForRunningChildren() async {
        let h = Harness(machines: 1, lanes: ["A": [0], "B": [0]],
                        scenarios: ["A": 5, "B": 5], order: ["A", "B"])
        h.coordinator.start()
        h.coordinator.interrupt()
        XCTAssertEqual(Set(h.interrupted.withLock { $0 }), ["A", "B"], "全対象の配り手へ中断を伝える")
        h.finish("A", 0, drain: false)
        await h.coordinator.waitUntilFinished()
        XCTAssertEqual(h.launched, ["A@0"], "中断後は子を起こさない")
        XCTAssertEqual(h.coordinator.unstartedTargets, ["B"])
        XCTAssertTrue(h.coordinator.isInterrupted)
    }

    /// 1回の判定で2台ぶん予約し、1台目を起こした直後に中断が来たら、2台目は起こさずに終わる
    func testInterruptBetweenReservedLaunchesStartsNoMoreChildren() async {
        let h = Harness(machines: 2, lanes: ["A": [0, 1], "B": [0, 1]],
                        scenarios: ["A": 10, "B": 10], order: ["A", "B"])
        h.onLaunch.withLock { $0 = { [h] in h.coordinator.interrupt() } }
        h.coordinator.start()
        XCTAssertEqual(h.launched.count, 1, "中断のあとに予約済みの子を起こした: \(h.launched)")
        // 起こされた子は全部終わらせてから待つ(変異で2台目が起きても待ちが詰まらない)
        for launched in h.launches.withLock({ $0 }) { h.finish(launched.unit, launched.machine, drain: false) }
        await h.coordinator.waitUntilFinished()
        XCTAssertTrue(h.coordinator.isInterrupted)
    }

    /// ロックを取るのは残った対象が使うマシンだけ(飛ばした対象だけが使うマシンは取らない)・添字の順のまま
    func testLabelsInUseKeepOnlyMachinesOfRemainingJobs() {
        let labels = ["local", "M1Ultra", "M1Max"]
        XCTAssertEqual(MultiTargetRunner.labelsInUse(labels, entryMaps: [[0], [2]]), ["local", "M1Max"])
        XCTAssertEqual(MultiTargetRunner.labelsInUse(labels, entryMaps: [[2, 0]]), ["local", "M1Max"])
        XCTAssertEqual(MultiTargetRunner.labelsInUse(labels, entryMaps: []), [])
    }

    func testAbnormalExitRetiresTheMachine() {
        let h = Harness(machines: 2, lanes: ["A": [0, 1], "B": [0, 1]],
                        scenarios: ["A": 10, "B": 10], order: ["A", "B"])
        h.coordinator.start()
        h.finish("A", 0, code: 137, drain: false)
        XCTAssertEqual(h.coordinator.statuses[0], .finished, "異常終了したマシンには以後配らない")
        XCTAssertTrue(h.coordinator.deadMachines.contains(0))
        XCTAssertEqual(h.launched.filter { $0.hasSuffix("@0") }, ["A@0"])
    }

    /// 担当1台の子が落ちても、まだ誰にも渡していない残りはほかのマシンが始める(落ちたマシンには配らない)
    func testUnhandedRestOfACrashedJobGoesToAnotherMachine() {
        let h = Harness(machines: 2, lanes: ["A": [0, 1], "B": [0, 1]],
                        scenarios: ["A": 10, "B": 10], order: ["A", "B"])
        h.coordinator.start()
        XCTAssertEqual(Set(h.launched), ["A@0", "B@1"])
        h.finish("A", 0, code: 137, drain: false)
        h.finish("B", 1)
        XCTAssertEqual(h.launched, ["A@0", "B@1", "A@1"], "落ちた1台の残りを誰も取っていない: \(h.launched)")
        XCTAssertEqual(h.coordinator.unstartedTargets, [], "一度起こした対象を「一度も起こしていない」と数えている")
    }

    /// **配り終えた後に戻ってきた残りは、先に仕事が無くて終えたマシンも取る**(対象外の回し直し = DR-214 は試していないマシンへ戻す)。
    /// 11/23 昼の回帰: M1Ultra は B を終えた時点で A の残りが空で終わり、A の折りたたみ2本が戻っても誰も取らず赤になった
    func testWorkHandedBackAfterAMachineFinishedRevivesThatMachine() {
        let h = Harness(machines: 3, lanes: ["A": [0, 1, 2], "B": [2]],
                        scenarios: ["A": 2, "B": 1], order: ["A", "B"])
        h.coordinator.start()
        XCTAssertTrue(h.launched.contains("B@2"), "前提: マシン 2 は B を回す: \(h.launched)")
        let aMachines = h.launched.filter { $0.hasPrefix("A@") }
        XCTAssertFalse(aMachines.isEmpty, "前提: A はマシン 0/1 で回る: \(h.launched)")
        // A の残りを配り切った後に B が終わる → マシン 2 には配る物が無く終わる
        h.pending.withLock { $0["A"] = [] }
        h.finish("B", 2)
        XCTAssertEqual(h.coordinator.statuses[2], .finished, "前提: 配る物が無いマシンは終わる")
        // 対象外の回し直しで A の1本が戻ってきた状態のまま、A の子が全部終わる
        h.pending.withLock { $0["A"] = [DynamicSplit.Scenario(id: "A.back", variant: nil, platform: "ios")] }
        for name in aMachines { h.finish("A", Int(name.dropFirst(2))!, drain: false) }
        XCTAssertTrue(h.launched.contains("A@2"), "戻ってきた残りを、まだ A を起こしていないマシン 2 が取っていない: \(h.launched)")
        XCTAssertFalse(h.launched.filter { $0 == "A@0" || $0 == "A@1" }.count > aMachines.count,
                       "一度 A を回したマシンで A を起こし直した: \(h.launched)")
    }

    func testExitCodeOneIsAScenarioFailureNotACrash() {
        let h = Harness(machines: 1, lanes: ["A": [0], "B": [0]],
                        scenarios: ["A": 1, "B": 1], order: ["A", "B"])
        h.coordinator.start()
        h.finish("A", 0, code: 1)
        XCTAssertEqual(h.launched, ["A@0", "B@0"], "シナリオの失敗(1)でマシンを外さない")
        XCTAssertTrue(h.coordinator.deadMachines.isEmpty)
    }

    /// 適合チェックの拒否(全対象で同じ理由)は1回で見切り、そのマシンへ以後配らない。残りは別のマシンが取る
    func testCompatibilityRefusalRetiresTheMachineAfterOneAttempt() {
        let ids = (0..<6).map { "T\($0)" }
        let h = Harness(machines: 2, lanes: Dictionary(uniqueKeysWithValues: ids.map { ($0, Set([0, 1])) }),
                        scenarios: Dictionary(uniqueKeysWithValues: ids.map { ($0, 1) }), order: ids)
        h.coordinator.start()
        let refused = h.launches.withLock { $0.first { $0.machine == 0 }! }
        h.finish(refused.unit, 0, code: RemoteDispatchExit.incompatible, drain: false)
        XCTAssertTrue(h.coordinator.deadMachines.contains(0))
        XCTAssertEqual(h.launched.filter { $0.hasSuffix("@0") }.count, 1, "拒否したマシンに続けて配った: \(h.launched)")
    }

    /// 以後使わないと決めたマシンは、run の終わりを待たずその場で `onMachineOut`(= dispatch.lock の解放)が呼ばれる。
    /// 0/1 で終わっただけのマシンには呼ばない(起こし直しうる)。呼び出しを消せば落ちる
    func testMachineOutCallbackFiresOnlyForAbnormalExit() {
        let ids = (0..<6).map { "T\($0)" }
        let h = Harness(machines: 2, lanes: Dictionary(uniqueKeysWithValues: ids.map { ($0, Set([0, 1])) }),
                        scenarios: Dictionary(uniqueKeysWithValues: ids.map { ($0, 1) }), order: ids)
        h.coordinator.start()
        let first0 = h.launches.withLock { $0.first { $0.machine == 0 }! }
        let first1 = h.launches.withLock { $0.first { $0.machine == 1 }! }
        h.finish(first1.unit, 1, code: 1)
        XCTAssertTrue(h.outMachines.withLock { $0.isEmpty }, "シナリオの失敗(1)で外した")
        h.finish(first0.unit, 0, code: RemoteDispatchExit.incompatible, drain: false)
        let out = h.outMachines.withLock { $0 }
        XCTAssertEqual(out.map(\.machine), [0])
        XCTAssertEqual(out.map(\.code), [RemoteDispatchExit.incompatible])
    }

    /// 本番の配線: onMachineOut が DispatchPrelock.release(machine:) へ繋がっている(ソース走査)
    func testRunWiresMachineOutToPrelockRelease() throws {
        let src = try String(contentsOfFile: #filePath.replacingOccurrences(
            of: "Tests/FleetestTests/MultiTargetRunnerTests.swift", with: "Sources/fleetest/MultiTargetRunner.swift"))
        XCTAssertTrue(src.contains("onMachineOut:"), "コーディネータへ onMachineOut を渡していない")
        XCTAssertTrue(src.contains(".release(machine: labelsForPrelock[machine]"), "onMachineOut が prelock の機械単位の解放へ繋がっていない")
        XCTAssertTrue(src.contains("if isOut { onMachineOut(machine, exitCode) }"))
    }

    private func unreachableHarness() -> Harness {
        let ids = (0..<6).map { "T\($0)" }
        return Harness(machines: 2, lanes: Dictionary(uniqueKeysWithValues: ids.map { ($0, Set([0, 1])) }),
                       scenarios: Dictionary(uniqueKeysWithValues: ids.map { ($0, 1) }), order: ids)
    }

    /// 122(届かなかっただけ)は dead にせず、ロックは外す。他のマシンの子が終わったとき、取り直せれば未着手の別の対象を起こす
    func testUnreachableMachineIsNotDeadAndIsRetriedAfterAnotherChildFinishes() {
        let h = unreachableHarness()
        h.reacquireResult.withLock { $0 = true }
        h.coordinator.start()
        let first0 = h.launches.withLock { $0.first { $0.machine == 0 }! }
        let first1 = h.launches.withLock { $0.first { $0.machine == 1 }! }
        h.finish(first0.unit, 0, code: RemoteDispatchExit.unreachable, drain: false)
        XCTAssertFalse(h.coordinator.deadMachines.contains(0), "122 を dead にした")
        XCTAssertEqual(h.coordinator.unreachableMachines, [0])
        XCTAssertEqual(h.outMachines.withLock { $0.map(\.code) }, [RemoteDispatchExit.unreachable], "ロックを外していない")
        XCTAssertTrue(h.reacquireCalls.withLock { $0.isEmpty }, "自分の終了では試し直さない(他のマシンの子が終わってから)")
        h.finish(first1.unit, 1)
        XCTAssertEqual(h.reacquireCalls.withLock { $0 }, [0], "他のマシンの子が終わっても試し直さない")
        XCTAssertTrue(h.coordinator.unreachableMachines.isEmpty)
        let on0 = h.launches.withLock { $0.filter { $0.machine == 0 }.map(\.unit) }
        XCTAssertEqual(on0.count, 2, "取り直せたマシンへ別の対象を起こしていない: \(h.launched)")
        XCTAssertEqual(Set(on0).count, 2, "同じ (対象, マシン) を起こし直した")
    }

    /// 取り直す前に見えた未着手が、間の配り直しで別のマシンへ渡ったら、取ったロックをその場で外す(握ったまま run の終わりまで残さない)
    func testRetakenLockIsReleasedWhenTheLastUnstartedTargetWentElsewhere() {
        let h = Harness(machines: 2, lanes: ["T0": [0, 1], "T1": [0, 1], "T2": [0]],
                        scenarios: ["T0": 1, "T1": 1, "T2": 5], order: ["T0", "T1", "T2"])
        h.reacquireResult.withLock { $0 = true }
        h.coordinator.start()
        let first0 = h.launches.withLock { $0.first { $0.machine == 0 }! }
        let first1 = h.launches.withLock { $0.first { $0.machine == 1 }! }
        XCTAssertEqual(first0.unit, "T2")
        // T1 は1本だけ = 起こした子が取った時点で配る分が無くなる(加われる対象にもならない)
        h.onLaunch.withLock { $0 = { h.pending.withLock { $0["T1"] = [] } } }
        h.finish(first0.unit, 0, code: RemoteDispatchExit.unreachable, drain: false)
        h.finish(first1.unit, 1)
        XCTAssertEqual(h.reacquireCalls.withLock { $0 }, [0], "試し直していない(前提が崩れた)")
        XCTAssertEqual(h.launches.withLock { $0.filter { $0.machine == 0 }.count }, 1, "回せる対象が無いのに起こした")
        XCTAssertEqual(h.outMachines.withLock { $0.filter { $0.machine == 0 }.count }, 2, "取り直したロックを外していない")
        XCTAssertEqual(h.coordinator.unreachableMachines, [0])
    }

    /// 未着手が無くても、走っていて加われる対象があれば取り直したマシンは残す(配り手は .join で途中から加える)
    func testRetakenMachineStaysWhenItCanJoinARunningTarget() {
        let h = Harness(machines: 3, lanes: ["T0": [1, 2], "T1": [0, 1], "T2": [0]],
                        scenarios: ["T0": 1, "T1": 5, "T2": 9], order: ["T0", "T1", "T2"])
        h.reacquireResult.withLock { $0 = true }
        h.coordinator.start()
        let on = { (m: Int) in h.launches.withLock { $0.filter { $0.machine == m }.map(\.unit) } }
        XCTAssertEqual(on(0), ["T2"])
        XCTAssertEqual(on(1), ["T1"])
        XCTAssertEqual(on(2), ["T0"])
        h.finish("T2", 0, code: RemoteDispatchExit.unreachable, drain: false)
        h.finish("T0", 2)
        XCTAssertEqual(h.reacquireCalls.withLock { $0 }, [0], "加われる対象があるのに試し直さなかった")
        XCTAssertTrue(h.coordinator.unreachableMachines.isEmpty, "加われる対象があるのに取り直したマシンを外した")
        XCTAssertEqual(h.outMachines.withLock { $0.filter { $0.machine == 0 }.count }, 1, "取り直したロックを使わずに外した")
        XCTAssertEqual(on(0), ["T2", "T1"], "残したのに加わっていない(ロックを使わずに握る)")
    }

    /// 見込みでは加われても配り手が何も渡さない(残りがそのマシンの台の種類で回せない)ときは、取ったロックをその場で外す
    func testRetakenMachineGivenNothingIsReleasedAtOnce() {
        let h = Harness(machines: 3, lanes: ["T0": [1, 2], "T1": [0, 1], "T2": [0]],
                        scenarios: ["T0": 1, "T1": 5, "T2": 9], order: ["T0", "T1", "T2"])
        h.reacquireResult.withLock { $0 = true }
        h.coordinator.start()
        // T1 の残りはこのマシンの台(ios)で回せない = 加われない
        h.pending.withLock { $0["T1"] = (0..<5).map { DynamicSplit.Scenario(id: "T1.a\($0)", variant: nil, platform: "android") } }
        h.finish("T2", 0, code: RemoteDispatchExit.unreachable, drain: false)
        h.finish("T0", 2)
        XCTAssertEqual(h.reacquireCalls.withLock { $0 }, [0])
        XCTAssertEqual(h.launches.withLock { $0.filter { $0.machine == 0 }.count }, 1, "回せないのに起こした")
        XCTAssertEqual(h.outMachines.withLock { $0.filter { $0.machine == 0 }.count }, 2, "何も渡されないのに取り直したロックを外していない")
        XCTAssertEqual(h.coordinator.unreachableMachines, [0], "届かなかった状態へ戻していない")
    }

    /// 取り直せなければ何も起こさず、unreachable のまま次の出来事を待つ
    func testUnreachableMachineStaysOutWhenTheLockCannotBeRetaken() {
        let h = unreachableHarness()
        h.reacquireResult.withLock { $0 = false }
        h.coordinator.start()
        let first0 = h.launches.withLock { $0.first { $0.machine == 0 }! }
        let first1 = h.launches.withLock { $0.first { $0.machine == 1 }! }
        h.finish(first0.unit, 0, code: RemoteDispatchExit.unreachable, drain: false)
        h.finish(first1.unit, 1)
        XCTAssertEqual(h.reacquireCalls.withLock { $0 }, [0])
        XCTAssertEqual(h.coordinator.unreachableMachines, [0])
        XCTAssertEqual(h.launches.withLock { $0.filter { $0.machine == 0 }.count }, 1, "取れていないのに起こした")
    }

    /// ロックを外している間に他の子が終わっても、試し直す出来事を失わない
    func testAChildEndingWhileTheLockIsBeingReleasedStillRetriesTheMachine() {
        let h = unreachableHarness()
        h.reacquireResult.withLock { $0 = true }
        h.coordinator.start()
        let first0 = h.launches.withLock { $0.first { $0.machine == 0 }! }
        let first1 = h.launches.withLock { $0.first { $0.machine == 1 }! }
        h.onOut.withLock { $0 = { h.finish(first1.unit, 1) } }
        h.finish(first0.unit, 0, code: RemoteDispatchExit.unreachable, drain: false)
        XCTAssertEqual(h.reacquireCalls.withLock { $0 }, [0], "外している間の出来事で試し直していない")
    }

    /// 2台を試し直すとき、1台目が取れたら2台目の ssh を待たずに配る
    func testEachRetakenMachineIsFedBeforeTheNextRetry() {
        let h = Harness(machines: 3, lanes: ["T0": [0], "T1": [1], "T2": [2], "T3": [0, 1], "T4": [0, 1]],
                        scenarios: ["T0": 9, "T1": 9, "T2": 9, "T3": 2, "T4": 2], order: ["T0", "T1", "T2", "T3", "T4"])
        h.reacquireResult.withLock { $0 = true }
        h.coordinator.start()
        XCTAssertEqual(Set(h.launched), ["T0@0", "T1@1", "T2@2"])
        h.finish("T0", 0, code: RemoteDispatchExit.unreachable, drain: false)
        let launchedAtRetry = LockedValue<[Int]>([])
        h.onReacquire.withLock { $0 = { let n = h.launched.count; launchedAtRetry.withLock { $0.append(n) } } }
        h.reacquireResult.withLock { $0 = false }
        h.finish("T1", 1, code: RemoteDispatchExit.unreachable, drain: false)   // 0 の試し直しは取れない
        launchedAtRetry.withLock { $0 = [] }
        h.reacquireResult.withLock { $0 = true }
        h.finish("T2", 2)
        XCTAssertEqual(h.reacquireCalls.withLock { $0.suffix(2) }, [0, 1])
        let counts = launchedAtRetry.withLock { $0 }
        XCTAssertEqual(counts.count, 2)
        XCTAssertGreaterThan(counts.last ?? 0, counts.first ?? 0, "1台目に配る前に2台目の取り直しへ進んだ")
    }

    /// 125(中身の不一致)は試し直さない
    func testIncompatibleMachineIsNeverRetried() {
        let h = unreachableHarness()
        h.reacquireResult.withLock { $0 = true }
        h.coordinator.start()
        let first0 = h.launches.withLock { $0.first { $0.machine == 0 }! }
        let first1 = h.launches.withLock { $0.first { $0.machine == 1 }! }
        h.finish(first0.unit, 0, code: RemoteDispatchExit.incompatible, drain: false)
        h.finish(first1.unit, 1)
        XCTAssertTrue(h.reacquireCalls.withLock { $0.isEmpty })
        XCTAssertTrue(h.coordinator.unreachableMachines.isEmpty)
        XCTAssertTrue(h.coordinator.deadMachines.contains(0))
    }

    /// 取り直しの最中は run を終えない。取り直しの ssh の間に最後の子が終わっても、取れたロックを外せる状態で待つ
    func testRunDoesNotFinishWhileARetryIsInFlightAndReleasesAfterInterrupt() {
        let h = unreachableHarness()
        let inRetry = LockedValue<Bool>(false)
        h.reacquireResult.withLock { $0 = true }
        h.coordinator.start()
        let first0 = h.launches.withLock { $0.first { $0.machine == 0 }! }
        let first1 = h.launches.withLock { $0.first { $0.machine == 1 }! }
        h.finish(first0.unit, 0, code: RemoteDispatchExit.unreachable, drain: false)
        // 取り直しの最中(= tryReacquire の中)に中断が来る順序を作る
        let coordinatorRef = UncheckedTransfer(h.coordinator!)
        let outBefore = h.outMachines.withLock { $0.count }
        h.onReacquire.withLock { $0 = {
            inRetry.withLock { $0 = true }
            coordinatorRef.value.interrupt()
        } }
        h.finish(first1.unit, 1)
        XCTAssertTrue(inRetry.withLock { $0 })
        XCTAssertEqual(h.coordinator.unreachableMachines, [0], "中断後に取れたマシンを run へ戻した")
        XCTAssertEqual(h.outMachines.withLock { $0.count }, outBefore + 1, "中断後に取れたロックを外していない")
        XCTAssertEqual(h.launches.withLock { $0.filter { $0.machine == 0 }.count }, 1, "中断後に子を起こした")
    }

    /// 取り直しより先に、今空いたマシンへ配る(取り直しの ssh で待たせない)
    func testFreedMachineIsReconsideredBeforeTheRetryAttempt() {
        let h = unreachableHarness()
        h.reacquireResult.withLock { $0 = false }
        let launchedAtRetry = LockedValue<Int?>(nil)
        let ref = UncheckedTransfer(h)
        h.onReacquire.withLock { $0 = {
            launchedAtRetry.withLock { $0 = ref.value.launches.withLock { $0.filter { $0.machine == 1 }.count } }
        } }
        h.coordinator.start()
        let first0 = h.launches.withLock { $0.first { $0.machine == 0 }! }
        let first1 = h.launches.withLock { $0.first { $0.machine == 1 }! }
        h.finish(first0.unit, 0, code: RemoteDispatchExit.unreachable, drain: false)
        h.finish(first1.unit, 1)
        XCTAssertEqual(launchedAtRetry.withLock { $0 }, 2, "取り直しの時点で、空いたマシンに次の対象が起きていない")
    }

    func testRefusalExitCodeIsNotAScenarioFailureCode() {
        XCTAssertEqual(RemoteDispatchExit.incompatible, 125)
        XCTAssertNotEqual(RemoteDispatchExit.incompatible, 1)
        XCTAssertNotEqual(RemoteDispatchExit.incompatible, RemoteDispatchExit.runUnconfirmed)
        XCTAssertEqual(RemoteDispatchExit.unreachable, 122)
        // シェル・ssh が自分で出す値と、既存の専用の値に重ならない(向こうの終了コードをそのまま返す中継役と取り違えない)
        let reserved: Set<Int32> = [1, 2, 124, 125, 126, 127, 130, 255, RemoteDispatchExit.runUnconfirmed]
        XCTAssertFalse(reserved.contains(RemoteDispatchExit.unreachable))
        XCTAssertLessThan(RemoteDispatchExit.unreachable, 128)
        XCTAssertNotEqual(RemoteDispatchExit.unreachable, RemoteDispatchExit.incompatible)
    }

    func testRefusalAsExitMapsOnlyIncompatible() async throws {
        let code = try await RemoteRunDispatcher.refusalAsExit { throw RemoteDispatchError.incompatible(["git revision: x"]) }
        XCTAssertEqual(code, RemoteDispatchExit.incompatible)
        let unreachable = try await RemoteRunDispatcher.refusalAsExit { throw RemoteDispatchError.unreachable(["x"]) }
        XCTAssertEqual(unreachable, RemoteDispatchExit.unreachable)
        let passed = try await RemoteRunDispatcher.refusalAsExit { 1 }
        XCTAssertEqual(passed, 1)
        do {
            _ = try await RemoteRunDispatcher.refusalAsExit { throw RemoteDispatchError.remoteSetupFailed("x") }
            XCTFail("他の失敗は投げ直す")
        } catch {}
    }

    // MARK: - CLI の口

    private func rejected<C: ParsableCommand>(_ type: C.Type, _ arguments: [String]) -> Bool {
        (try? type.parse(arguments)) == nil
    }

    func testRepeatedProfileBecomesTargetsOfTheSameProject() throws {
        let command = try RunScenarios.parse(["--project", "A", "--profile", "p1", "--profile", "p2"])
        XCTAssertEqual(try command.multiTargets(), [
            .init(project: "A", profile: "p1"), .init(project: "A", profile: "p2")])
        XCTAssertEqual(command.common.profile, "p1", "単一経路が読む profile は先頭")
    }

    func testTargetFlagParsesProjectAndProfile() throws {
        let command = try RunScenarios.parse(["--target", "A:p1", "--target", "B:p2"])
        XCTAssertEqual(try command.multiTargets(), [
            .init(project: "A", profile: "p1"), .init(project: "B", profile: "p2")])
    }

    func testSingleProfileIsNotMultiTarget() throws {
        XCTAssertEqual(try RunScenarios.parse(["--profile", "p"]).multiTargets(), [])
        XCTAssertEqual(try RunScenarios.parse([]).multiTargets(), [])
        // --target 1個は通常の経路へ読み替える(対象として返る)
        XCTAssertEqual(try RunScenarios.parse(["--target", "A:p"]).multiTargets(),
                       [.init(project: "A", profile: "p")])
    }

    func testTargetParsingRejectsMalformedSpecs() {
        for spec in ["A", ":p", "A:", ""] {
            XCTAssertThrowsError(try MultiTargetRunner.parse(spec), "\(spec)")
        }
        XCTAssertEqual(try MultiTargetRunner.parse("A:p:q"), .init(project: "A", profile: "p:q"))
    }

    func testRunRejectsUnsupportedCombinationsWithSeveralTargets() {
        let two = ["--profile", "p", "--profile", "q"]
        for extra in [["--broadcast"], ["--fleet", "f"], ["--runner", "m1"], ["--dry-run"],
                      ["--scenario", "K.m"], ["--folder", "x"], ["--failed"], ["--port", "8123"],
                      ["--platform", "ios"], ["--serial", "R58M"], ["--device", "d"]] {
            XCTAssertTrue(rejected(RunScenarios.self, two + extra), "\(extra) は複数対象と併用できない")
        }
        XCTAssertFalse(rejected(RunScenarios.self, two + ["--set", "record=false", "--no-lpt", "--quiet",
                                                          "--junit", NSTemporaryDirectory() + "mt.xml",
                                                          "--wait-lock", "30", "--performance"]),
                       "引き渡す側のオプションは通る")
    }

    func testTargetCannotBeCombinedWithProjectOrProfileOrDuplicates() {
        XCTAssertTrue(rejected(RunScenarios.self, ["--target", "A:p", "--profile", "q"]))
        XCTAssertTrue(rejected(RunScenarios.self, ["--target", "A:p", "--project", "A"]))
        XCTAssertTrue(rejected(RunScenarios.self, ["--target", "A:p", "--target", "A:p"]))
        XCTAssertTrue(rejected(RunScenarios.self, ["--profile", "p", "--profile", "p"]))
        XCTAssertTrue(rejected(RunScenarios.self, ["--target", "nocolon"]))
    }

    func testApiRunRejectsSeveralProfilesAndHasNoTargetFlag() {
        XCTAssertTrue(rejected(ApiRunCommand.self, ["--scenario", "K.m", "--profile", "p", "--profile", "q"]))
        XCTAssertTrue(rejected(ApiRunCommand.self, ["--scenario", "K.m", "--target", "A:p"]))
        XCTAssertFalse(rejected(ApiRunCommand.self, ["--scenario", "K.m", "--profile", "p"]))
    }

    func testFirstRejectionNamesTheFirstSetFlagInTheGivenOrder() {
        XCTAssertNil(MultiTargetRunner.firstRejection(flags: [("--a", false), ("--b", false)]))
        XCTAssertEqual(MultiTargetRunner.firstRejection(flags: [("--a", false), ("--b", true), ("--c", true)]),
                       "--b cannot be combined with several targets (repeated --profile or --target)")
    }
}
