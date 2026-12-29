// 対象外の回し直し(DR-214)の子(ScenarioQueue)と親(DynamicDispatcher)をつないだ結合。デバイス不要。
// 破ると: 2台のマシンがそれぞれ別の対象外のシナリオを手元で回し直している最中に、どちらの空いたレーンも親に保留され、
// 手元に戻ったシナリオを取れるレーンが居なくなって run が終わらない(親が保留中のレーンへ `recheck` を返さない・
// 子が回し直し中の未試行のシナリオを待たずに親へ頼む)/ 回し直し中に他のマシンが先に終わって「未試行の台が落ちた」赤になる。

import XCTest
@testable import FTCore
@testable import fleetest

final class NotApplicableMutualHandOnTests: XCTestCase {

    /// 子の配り手を親へ同じプロセスの中でつなぐ(ワイヤの代わり。返事の読み方は StdioPullSource.deliver と同じ)
    private final class Bridge: ScenarioPullSource, @unchecked Sendable {
        // @unchecked の根拠: 可変状態は LockedValue の中。dispatcher は組み立て後に1回だけ入れる
        let entry: Int
        let dispatcher = LockedValue<DynamicDispatcher?>(nil)
        private let waiters = LockedValue<[Int: CheckedContinuation<PullAnswer, Never>]>([:])
        private let nextReq = LockedValue(1)

        /// 単位の返事をキューへ渡す前に待たせる口(レーンの順序を固定するため)と、待たせた回数
        let holdUnitAnswers = LockedValue<(@Sendable () async -> Void)?>(nil)
        let unitAnswersHeld = LockedValue(0)
        /// 要求を親へ届ける前に待たせる口(`kept` との行き違いを作る)と、待たせた回数・届いた `kept`(on)の数
        let holdWants = LockedValue<(@Sendable () async -> Void)?>(nil)
        let wantsHeld = LockedValue(0)
        let keptNotes = LockedValue(0)

        init(entry: Int) { self.entry = entry }

        /// 親の返事を待っている要求の数(親に保留されたレーン)
        var waitingCount: Int { waiters.withLock { $0.count } }

        func next(platform: String, lane: String) async -> PullAnswer {
            if let hold = holdWants.value {
                wantsHeld.withLock { $0 += 1 }
                await hold()
            }
            let answer = await withCheckedContinuation { (continuation: CheckedContinuation<PullAnswer, Never>) in
                let req = nextReq.withLock { value -> Int in defer { value += 1 }; return value }
                waiters.withLock { $0[req] = continuation }
                if let reply = dispatcher.value?.handle(
                    WorkQueueProtocol.Want(req: req, lane: lane, platform: platform), fromEntry: entry) {
                    deliver(reply)
                }
            }
            if answer.unit != nil, let hold = holdUnitAnswers.value {
                unitAnswersHeld.withLock { $0 += 1 }
                await hold()
            }
            return answer
        }

        func deliver(_ reply: WorkQueueProtocol.Reply) {
            let continuation = waiters.withLock { $0.removeValue(forKey: reply.req) }
            if reply.again == true {
                continuation?.resume(returning: .recheck)
            } else {
                continuation?.resume(returning: reply.unit.map(PullAnswer.unit) ?? .exhausted)
            }
        }

        func stopWaiting() {}

        func declareNotApplicable(platform: String, lane: String, unit: ScenarioUnitKey,
                                  departedUntried: Bool, kinds: Set<String>) async -> NotApplicableHandoff.Verdict {
            let reply = dispatcher.value?.handleNotApplicable(
                WorkQueueProtocol.NotApplicable(req: 0, unit: unit, lane: lane, platform: platform, dep: departedUntried, kinds: kinds),
                fromEntry: entry)
            return reply?.verdict.flatMap(NotApplicableHandoff.Verdict.init(wire:)) ?? .skipped
        }

        func noteKept(unit: ScenarioUnitKey, on: Bool) {
            defer { if on { keptNotes.withLock { $0 += 1 } } }
            dispatcher.value?.handleKept(WorkQueueProtocol.Kept(unit: unit, on: on), fromEntry: entry)
        }

        func noteLaneEnded(platform: String, lane: String) {
            dispatcher.value?.handleLaneGone(WorkQueueProtocol.LaneGone(lane: lane, platform: platform), fromEntry: entry)
        }
    }

    private func item(_ id: String) -> ScenarioRunItem {
        ScenarioRunItem(info: ScenarioInfo(id: id, title: id, platform: "ios"), variant: nil)
    }

    private typealias Finals = LockedValue<[String: NotApplicableHandoff.Verdict]>

    /// どの台でも対象外になるシナリオを走らせるレーン(RunOrchestrator.resolveNotApplicable と同じ順: 機械の中 → 親)。
    /// `first` = 先に配られていた1本(宣言してから次を取りに行く)
    private static func runLane(_ lane: String, first: ScenarioRunItem?, queue: ScenarioQueue, bridge: Bridge,
                                finals: Finals) async {
        func declare(_ got: ScenarioRunItem) async {
            let local = await queue.noteNotApplicable(got, lane: lane, reason: "needs a foldable device")
            if local == .handOn { return }
            let verdict = await bridge.declareNotApplicable(
                platform: "ios", lane: lane, unit: got.unitKey, departedUntried: await queue.hasDepartedUntried(got),
                kinds: await queue.triedKinds(got))
            if verdict != .handOn { finals.withLock { $0[got.info.id] = verdict } }
        }
        if let first { await declare(first) }
        while let got = await queue.next(lane: lane) { await declare(got) }
        _ = await queue.laneEnded(lane)
    }

    /// 1台のマシン(子)。全レーンが終わったら親へ子の終わりを知らせる。
    /// 空いたレーン(lanes[1])が親に保留されるのを待ってから、配られていた1本を対象外と宣言する(回し直しより先に保留が
    /// 始まる形 = 保留中のレーンが手元に戻った item を取れない形。宣言が先だと空いたレーンが手元で取ってしまい、待ち合いが起きない)
    private static func runMachine(entry: Int, first: ScenarioRunItem, lanes: [String], queue: ScenarioQueue,
                                   bridge: Bridge, dispatcher: DynamicDispatcher, finals: Finals,
                                   bothHeld: @escaping @Sendable () async -> Void) async {
        await withTaskGroup(of: Void.self) { group in
            group.addTask { await runLane(lanes[1], first: nil, queue: queue, bridge: bridge, finals: finals) }
            group.addTask {
                await bothHeld()
                await runLane(lanes[0], first: first, queue: queue, bridge: bridge, finals: finals)
            }
        }
        dispatcher.childExited(entry: entry)
    }

    /// 2台のマシンがそれぞれ別の対象外のシナリオを手元で回し直す: 待ち合わずに終わり、全台が試した対象外(緑)で確定する
    func testTwoMachinesHandingOnLocallyAtOnceFinishWithoutWaitingOnEachOther() async throws {
        let ids = ["Fold.S1", "Fold.S2"]
        let bridges = [Bridge(entry: 0), Bridge(entry: 1)]
        let dispatcher = DynamicDispatcher(
            scenarios: ids.map { DynamicSplit.Scenario(id: $0, variant: nil, platform: "ios") },
            estimateMs: { _, _ in 1000 }, lpt: true,
            entryPlatforms: [0: ["ios"], 1: ["ios"]],
            entryCandidate: { _, _ in true },
            entryKinds: { _ in [:] },
            send: { entry, reply in bridges[entry].deliver(reply) })
        for bridge in bridges { bridge.dispatcher.withLock { $0 = dispatcher } }
        let queues = bridges.map { bridge -> ScenarioQueue in
            let catalog = Dictionary(uniqueKeysWithValues: ids.map { (ScenarioUnitKey(id: $0, variant: nil), [item($0)]) })
            return ScenarioQueue(pulled: ScenarioQueue.PullState(
                source: bridge, platform: "ios", catalog: LockedValue(catalog), onHandOut: { _ in }, onUnknownID: { _ in }))
        }
        let lanes = [["a0", "b0"], ["a1", "b1"]]
        for (queue, names) in zip(queues, lanes) { for name in names { await queue.laneJoined(name) } }

        // 1本ずつ別のマシンへ配らせてから(互いに回し直す形)、残りのレーンを走らせる
        let got0 = await queues[0].next(lane: "a0")
        let got1 = await queues[1].next(lane: "a1")
        let first0 = try XCTUnwrap(got0)
        let first1 = try XCTUnwrap(got1)
        XCTAssertNotEqual(first0.info.id, first1.info.id)

        let finals = Finals([:])
        let finished = LockedValue(false)
        let firsts = [first0, first1]
        let bothHeld: @Sendable () async -> Void = {
            for _ in 0..<200 where bridges.contains(where: { $0.waitingCount == 0 }) {
                try? await Task.sleep(for: .milliseconds(10))
            }
        }
        let run = Task.detached {
            await withTaskGroup(of: Void.self) { group in
                for entry in 0..<2 {
                    group.addTask {
                        await NotApplicableMutualHandOnTests.runMachine(
                            entry: entry, first: firsts[entry], lanes: lanes[entry], queue: queues[entry],
                            bridge: bridges[entry], dispatcher: dispatcher, finals: finals, bothHeld: bothHeld)
                    }
                }
            }
            finished.withLock { $0 = true }
        }
        for _ in 0..<150 where !finished.value { try await Task.sleep(for: .milliseconds(100)) }
        XCTAssertEqual(bridges.map(\.waitingCount).filter { $0 > 0 }.count, 0, "親に保留されたまま残ったレーンがある")
        XCTAssertTrue(finished.value, "2台のマシンが互いの回し直しを待ち合って終わらない")
        run.cancel()
        XCTAssertEqual(finals.value, ["Fold.S1": .skipped, "Fold.S2": .skipped], "全台が試した対象外は対象外(緑)で確定する")
    }

    // MARK: - 台の条件に合わないレーンが引いた単位(手元に戻して合うレーンに取らせる)

    private struct Rig {
        let bridges: [Bridge]
        let queues: [ScenarioQueue]
    }

    /// 各マシンに、条件(foldable)に合う fit と合わない unfit
    private func rig(_ ids: [String], machines: Int) async -> Rig {
        func traits(foldable: Bool) -> DeviceTraits { DeviceTraits(platform: "ios", physical: false, foldable: foldable) }
        let bridges = (0..<machines).map { Bridge(entry: $0) }
        let dispatcher = DynamicDispatcher(
            scenarios: ids.map { DynamicSplit.Scenario(id: $0, variant: nil, platform: "ios") },
            estimateMs: { _, _ in 1000 }, lpt: true,
            entryPlatforms: Dictionary(uniqueKeysWithValues: (0..<machines).map { ($0, ["ios"]) }),
            entryCandidate: { _, _ in true },
            entryKinds: { _ in [:] },
            send: { entry, reply in bridges[entry].deliver(reply) })
        for bridge in bridges { bridge.dispatcher.withLock { $0 = dispatcher } }
        var queues: [ScenarioQueue] = []
        for bridge in bridges {
            let catalog = Dictionary(uniqueKeysWithValues: ids.map { id in
                (ScenarioUnitKey(id: id, variant: nil), [ScenarioRunItem(
                    info: ScenarioInfo(id: id, title: id, platform: "ios",
                                       deviceRequirements: DeviceRequirementSet(required: [.foldable])), variant: nil)])
            })
            let queue = ScenarioQueue(pulled: ScenarioQueue.PullState(
                source: bridge, platform: "ios", catalog: LockedValue(catalog), onHandOut: { _ in }, onUnknownID: { _ in }))
            await queue.laneJoined("fit", traits: traits(foldable: true))
            await queue.laneJoined("unfit", traits: traits(foldable: false))
            queues.append(queue)
        }
        return Rig(bridges: bridges, queues: queues)
    }

    /// 各マシンで unfit に単位を引かせてから fit を始め、fit は最初の1本をブリッジ不達で落とす(全マシンが落とすまで待つ =
    /// 互いに待ち合う形)。`fitDeparts` = 落とした後に離脱する。戻り値 = 全マシンが終わったか・走った「レーン:id」
    private func runDroppingFirst(_ rig: Rig, fitDeparts: Bool) async throws -> (finished: Bool, ran: [String]) {
        let ran = LockedValue<[String]>([])
        let done = LockedValue(0), dropped = LockedValue(0)
        let machines = rig.queues.count
        var tasks: [Task<Void, Never>] = []
        for (machine, queue) in rig.queues.enumerated() {
            let bridge = rig.bridges[machine]
            let lane: @Sendable (String) async -> Void = { name in
                var first = true
                while let got = await queue.next(lane: name) {
                    if name == "fit", first {
                        first = false
                        dropped.withLock { $0 += 1 }
                        for _ in 0..<200 where dropped.value < machines { try? await Task.sleep(for: .milliseconds(10)) }
                        _ = await queue.requeue(got, avoiding: name)
                        if fitDeparts { break }
                        continue
                    }
                    ran.withLock { $0.append("\(name):\(got.info.id)") }
                }
                _ = await queue.laneEnded(name)
            }
            tasks.append(Task.detached {
                await withTaskGroup(of: Void.self) { group in
                    group.addTask { await lane("unfit") }
                    group.addTask {
                        try? await Task.sleep(for: .milliseconds(100))
                        await lane("fit")
                    }
                }
                bridge.dispatcher.value?.childExited(entry: machine)
                done.withLock { $0 += 1 }
            })
        }
        for _ in 0..<60 where done.value < machines { try await Task.sleep(for: .milliseconds(100)) }
        tasks.forEach { $0.cancel() }
        return (done.value == machines, ran.value.sorted())
    }

    /// 合うレーンが親に保留された後で、合わないレーンが引いた単位を手元に戻す: 保留が起こされて合うレーンが取る
    func testParkedUnitWakesTheFittingLaneHeldByTheDispatcher() async throws {
        let rig = await rig(["Fold.S"], machines: 1)
        let bridge = rig.bridges[0], queue = rig.queues[0]
        let gate = LockedValue(false)
        bridge.holdUnitAnswers.withLock { $0 = { while !gate.value { try? await Task.sleep(for: .milliseconds(5)) } } }
        let unfit = Task.detached { _ = await queue.next(lane: "unfit") }
        for _ in 0..<200 where bridge.unitAnswersHeld.value == 0 { try await Task.sleep(for: .milliseconds(5)) }
        XCTAssertEqual(bridge.unitAnswersHeld.value, 1, "前提: unfit が単位を引いた")
        let taken = LockedValue<String?>(nil)
        let fit = Task.detached {
            let got = await queue.next(lane: "fit")
            taken.withLock { $0 = got?.info.id }
        }
        for _ in 0..<200 where bridge.waitingCount == 0 { try await Task.sleep(for: .milliseconds(5)) }
        XCTAssertEqual(bridge.waitingCount, 1, "前提: fit が親に保留されている")
        gate.withLock { $0 = true }
        for _ in 0..<60 where taken.value == nil { try await Task.sleep(for: .milliseconds(50)) }
        XCTAssertEqual(taken.value, "Fold.S", "手元に戻した単位を取れるレーンが親に保留されたまま")
        unfit.cancel()
        fit.cancel()
    }

    /// 合うレーンがブリッジ不達で落とした単位は、ほかに取れるレーンが居なければ自分で取り直す(1台・互いに待ち合う2台のマシン)
    func testDroppedParkedUnitIsRetriedInsteadOfWaitingForever() async throws {
        for machines in 1...2 {
            let ids = (0..<machines).map { "Fold.S\($0)" }
            let result = try await runDroppingFirst(await rig(ids, machines: machines), fitDeparts: false)
            XCTAssertTrue(result.finished, "\(machines) 台のマシンで終わらない")
            XCTAssertEqual(result.ran, ids.map { "fit:\($0)" })
        }
    }

    /// 合うレーンが離脱して誰も取れなくなった単位の知らせを残すと、2台のマシンが互いの終わりを待ち合う
    func testUnreachableParkedUnitsDoNotHoldOtherMachines() async throws {
        let result = try await runDroppingFirst(await rig(["Fold.S0", "Fold.S1"], machines: 2), fitDeparts: true)
        XCTAssertTrue(result.finished, "取れるレーンの居ない単位を待ち合って終わらない")
        XCTAssertEqual(result.ran, [])
    }

    /// 2台のマシンで `fit` が S を落として親に保留された後、譲る相手だったレーンが居なくなる / 対象外を宣言する:
    /// `fit` しか取れなくなったことを知らせて起こす(知らせないと互いの `kept` を待ち合う)
    func testHeldLaneIsWokenWhenItBecomesTheOnlyTaker() async throws {
        for yieldDeparts in [true, false] {
            let rig = await rig(["Fold.S0", "Fold.S1"], machines: 2)
            var idle: [Task<Void, Never>] = []
            var pulls: [ScenarioRunItem] = []
            for queue in rig.queues {
                for lane in ["first", "other"] {
                    await queue.laneJoined(lane, traits: DeviceTraits(platform: "ios", physical: false, foldable: true))
                }
                let pulled = await queue.next(lane: "first")
                pulls.append(try XCTUnwrap(pulled))
            }
            // 全マシンに1本ずつ配ってから(先に空いたレーンが2本目も引かないように)、手元の回し直しを始める(kept)→
            // fit が取ってブリッジ不達で落とす
            for (queue, pulled) in zip(rig.queues, pulls) {
                let verdict = await queue.noteNotApplicable(pulled, lane: "first", reason: "n/a")
                XCTAssertEqual(verdict, .handOn)
                // 宣言したレーンは次を取りに行く(走らせていた印がここで消える)
                idle.append(Task.detached { _ = await queue.next(lane: "first") })
                for _ in 0..<200 where rig.bridges.filter({ $0.waitingCount > 0 }).count < idle.count {
                    try await Task.sleep(for: .milliseconds(5))
                }
                let retaken = await queue.next(lane: "fit")
                _ = await queue.requeue(try XCTUnwrap(retaken), avoiding: "fit")
            }
            let taken = LockedValue(0)
            let waits = rig.queues.map { queue in
                Task.detached { if await queue.next(lane: "fit") != nil { taken.withLock { $0 += 1 } } }
            }
            for _ in 0..<200 where rig.bridges.contains(where: { $0.waitingCount < 2 }) { try await Task.sleep(for: .milliseconds(5)) }
            XCTAssertEqual(rig.bridges.map(\.waitingCount), [2, 2], "前提: 両方の fit(と宣言済みの first)が親に保留されている")
            for queue in rig.queues {
                if yieldDeparts {
                    _ = await queue.laneEnded("other")
                } else {
                    let got = await queue.next(lane: "other")
                    let verdict = await queue.noteNotApplicable(try XCTUnwrap(got), lane: "other", reason: "n/a")
                    XCTAssertEqual(verdict, .handOn)
                }
            }
            for _ in 0..<60 where taken.value < 2 { try await Task.sleep(for: .milliseconds(50)) }
            XCTAssertEqual(taken.value, 2, "yieldDeparts=\(yieldDeparts): 取れるレーンが親に保留されたまま")
            (waits + idle).forEach { $0.cancel() }
        }
    }

    /// 手元に戻した単位を引いたレーンは要求していないので「空き」と数えない(数えると、遅いマシンの空いたレーンへ渡せる残りを
    /// 見直しの時刻なしに保留する)
    func testLaneThatParkedAUnitIsNotCountedAsIdle() {
        let estimates: [String: Double] = ["A.Long": 100_000, "A.Parked": 50_000, "A.Rest": 1000]
        let dispatcher = DynamicDispatcher(
            scenarios: estimates.keys.sorted().map { DynamicSplit.Scenario(id: $0, variant: nil, platform: "ios") },
            estimateMs: { scenario, entry in estimates[scenario.id]! * (entry == 0 ? 10 : 1) },
            nowMs: { 0 }, timer: { _, _ in {} }, lpt: true,
            entryPlatforms: [0: ["ios"], 1: ["ios"]],
            entryCandidate: { _, _ in true }, entryKinds: { _ in [:] }, send: { _, _ in })
        func want(_ req: Int, _ lane: String, _ entry: Int) -> String? {
            dispatcher.handle(WorkQueueProtocol.Want(req: req, lane: lane, platform: "ios"), fromEntry: entry)?.unit?.id
        }
        XCTAssertEqual(want(1, "fit", 1), "A.Long")
        XCTAssertEqual(want(2, "unfit", 1), "A.Parked")
        dispatcher.handleKept(WorkQueueProtocol.Kept(unit: ScenarioUnitKey(id: "A.Parked", variant: nil), on: true), fromEntry: 1)
        XCTAssertEqual(want(3, "slow", 0), "A.Rest")
    }

    /// 条件に合わないレーンが2本: 1本が条件つきの P を手元に戻し、もう1本は条件の無い U を終えて手元で待つ。
    /// U の印が親に残ると、fit は U の終わりを、2本は P が取られるのを待って終わらない。
    /// `crossed` = fit の要求が、P を戻した知らせの後に親へ届く(知らせでは起こされない)
    func testSecondUnfitLaneWaitingLocallyDoesNotKeepTheFittingLaneHeld() async throws {
        for (placement, crossed) in [(ClassPlacement?.none, false), (.none, true), (.singleMachine, false), (.singleMachine, true)] {
            let bridge = Bridge(entry: 0)
            func info(_ id: String) -> ScenarioInfo {
                id == "P.S"
                    ? ScenarioInfo(id: id, title: id, platform: "ios", placement: placement,
                                   deviceRequirements: DeviceRequirementSet(required: [.foldable]))
                    : ScenarioInfo(id: id, title: id, platform: "ios")
            }
            let infos = [info("P.S"), info("U.S")]
            let estimates = ["P.S": 2000.0, "U.S": 1000.0]
            let dispatcher = DynamicDispatcher(
                scenarios: infos.map { DynamicSplit.Scenario(id: $0.id, variant: nil, platform: "ios", group: DynamicDispatcher.group(of: $0)) },
                estimateMs: { scenario, _ in estimates[scenario.id]! }, lpt: true, entryPlatforms: [0: ["ios"]],
                entryCandidate: { _, _ in true }, entryKinds: { _ in [:] },
                send: { _, reply in bridge.deliver(reply) })
            bridge.dispatcher.withLock { $0 = dispatcher }
            let queue = ScenarioQueue(pulled: ScenarioQueue.PullState(
                source: bridge, platform: "ios",
                catalog: LockedValue(Dictionary(uniqueKeysWithValues: infos.map {
                    (ScenarioUnitKey(id: $0.id, variant: nil), [ScenarioRunItem(info: $0, variant: nil)])
                })), onHandOut: { _ in }, onUnknownID: { _ in }))
            for lane in ["unfit1", "unfit2", "fit"] {
                await queue.laneJoined(lane, traits: DeviceTraits(platform: "ios", physical: false, foldable: lane == "fit"))
            }
            let label = "placement=\(String(describing: placement)) crossed=\(crossed)"
            let gate = LockedValue(false)
            bridge.holdUnitAnswers.withLock { $0 = { while !gate.value { try? await Task.sleep(for: .milliseconds(5)) } } }
            // unfit1 が P を、unfit2 が U を引く(返事は gate まで届かない)
            let unfit1 = Task.detached { _ = await queue.next(lane: "unfit1") }
            for _ in 0..<200 where bridge.unitAnswersHeld.value < 1 { try await Task.sleep(for: .milliseconds(5)) }
            let unfit2 = Task.detached {
                let got = await queue.next(lane: "unfit2")
                XCTAssertEqual(got?.info.id, "U.S", label)
                // P が手元に戻り、fit が保留されるまで U を走らせている
                for _ in 0..<200 where bridge.waitingCount == 0 { try? await Task.sleep(for: .milliseconds(5)) }
                _ = await queue.next(lane: "unfit2")
            }
            for _ in 0..<200 where bridge.unitAnswersHeld.value < 2 { try await Task.sleep(for: .milliseconds(5)) }
            XCTAssertEqual(bridge.unitAnswersHeld.value, 2, label)
            bridge.holdUnitAnswers.withLock { $0 = nil }
            let wantGate = LockedValue(false)
            if crossed { bridge.holdWants.withLock { $0 = { while !wantGate.value { try? await Task.sleep(for: .milliseconds(5)) } } } }
            let taken = LockedValue<String?>(nil)
            let fit = Task.detached {
                let got = await queue.next(lane: "fit")
                taken.withLock { $0 = got?.info.id }
            }
            for _ in 0..<200 where (crossed ? bridge.wantsHeld.value : bridge.waitingCount) == 0 { try await Task.sleep(for: .milliseconds(5)) }
            gate.withLock { $0 = true }
            if crossed {
                for _ in 0..<200 where bridge.keptNotes.value == 0 { try await Task.sleep(for: .milliseconds(5)) }
                XCTAssertGreaterThan(bridge.keptNotes.value, 0, "前提: 知らせが先に届いた \(label)")
                bridge.holdWants.withLock { $0 = nil }
                wantGate.withLock { $0 = true }
            }
            for _ in 0..<60 where taken.value == nil { try await Task.sleep(for: .milliseconds(50)) }
            XCTAssertEqual(taken.value, "P.S", "合うレーンが親に保留されたまま \(label)")
            [unfit1, unfit2, fit].forEach { $0.cancel() }
        }
    }

    /// `kept`(on)の後の親の見直し。entry 0 は entry 1 の10倍遅い
    private func slowFastDispatcher(_ ids: [String], sent: LockedValue<[String]>, entries: Int) -> DynamicDispatcher {
        DynamicDispatcher(
            scenarios: ids.map { DynamicSplit.Scenario(id: $0, variant: nil, platform: "ios") },
            estimateMs: { scenario, entry in (scenario.id == "A.First" ? 1000 : 900) * (entry == 0 ? 10 : 1) },
            nowMs: { 0 }, timer: { _, _ in {} }, lpt: true,
            entryPlatforms: Dictionary(uniqueKeysWithValues: (0..<entries).map { ($0, ["ios"]) }),
            entryCandidate: { _, _ in true }, entryKinds: { _ in [:] },
            send: { entry, reply in
                sent.withLock { $0.append("\(entry):\(reply.unit?.id ?? (reply.again == true ? "again" : "none"))") }
            })
    }

    /// 印を消したら、それを理由に保留していた他のマシンの要求も見直す(次の出来事まで待たせない)
    func testKeptReconsidersRequestsHeldForOtherMachines() {
        let sent = LockedValue<[String]>([])
        let d = slowFastDispatcher(["A.First", "A.Rest"], sent: sent, entries: 2)
        XCTAssertEqual(d.handle(.init(req: 1, lane: "unfit", platform: "ios"), fromEntry: 1)?.unit?.id, "A.First")
        XCTAssertNil(d.handle(.init(req: 1, lane: "slow", platform: "ios"), fromEntry: 0), "前提: 速いマシンの終わりを待たせている")
        d.handleKept(.init(unit: ScenarioUnitKey(id: "A.First", variant: nil), on: true), fromEntry: 1)
        XCTAssertEqual(sent.value, ["0:A.Rest"])
    }

    /// `again` で起こしたレーンは手元の単位を取りに行ったので、空きと数えて他のマシンを待たせない
    func testWokenLaneIsNotCountedAsIdle() {
        let sent = LockedValue<[String]>([])
        let d = slowFastDispatcher(["A.First", "A.Rest"], sent: sent, entries: 3)
        XCTAssertEqual(d.handle(.init(req: 1, lane: "unfit", platform: "ios"), fromEntry: 1)?.unit?.id, "A.First")
        XCTAssertEqual(d.handle(.init(req: 1, lane: "third", platform: "ios"), fromEntry: 2)?.unit?.id, "A.Rest")
        XCTAssertNil(d.handle(.init(req: 2, lane: "fit", platform: "ios"), fromEntry: 1), "前提: fit は保留される")
        d.handleKept(.init(unit: ScenarioUnitKey(id: "A.First", variant: nil), on: true), fromEntry: 1)
        XCTAssertEqual(sent.value, ["1:again"])
        // 3台目が A.Rest を対象外と宣言して残りに戻る
        let verdict = d.handleNotApplicable(
            .init(req: 2, unit: ScenarioUnitKey(id: "A.Rest", variant: nil), lane: "third", platform: "ios", dep: false, kinds: []),
            fromEntry: 2)
        XCTAssertEqual(verdict.verdict, NotApplicableHandoff.Verdict.handOn.wire)
        XCTAssertEqual(d.handle(.init(req: 1, lane: "slow", platform: "ios"), fromEntry: 0)?.unit?.id, "A.Rest")
    }

    /// 手元に戻した単位を取ったレーンがブリッジ不達で落とす: 親に保留されている別の合うレーンを起こして取らせる
    func testDroppedParkedUnitWakesAnotherFittingLane() async throws {
        let rig = await rig(["Fold.S0", "Fold.S1"], machines: 2)
        let queue = rig.queues[0], bridge = rig.bridges[0]
        await queue.laneJoined("fit2", traits: DeviceTraits(platform: "ios", physical: false, foldable: true))
        // 両方のマシンの unfit が1本ずつ手元に戻す(もう片方のマシンの分が fit2 を保留させる)
        let unfits = rig.queues.map { queue in Task.detached { _ = await queue.next(lane: "unfit") } }
        for _ in 0..<200 where rig.bridges.contains(where: { $0.keptNotes.value == 0 }) { try await Task.sleep(for: .milliseconds(5)) }
        let pulled = await queue.next(lane: "fit")
        let got = try XCTUnwrap(pulled)
        let taken = LockedValue<String?>(nil)
        let fit2 = Task.detached {
            let item = await queue.next(lane: "fit2")
            taken.withLock { $0 = item?.info.id }
        }
        // fit2 と、単位を取られて聞き直した unfit
        for _ in 0..<200 where bridge.waitingCount < 2 { try await Task.sleep(for: .milliseconds(5)) }
        XCTAssertEqual(bridge.waitingCount, 2, "前提: fit2 が親に保留されている")
        _ = await queue.requeue(got, avoiding: "fit")
        for _ in 0..<60 where taken.value == nil { try await Task.sleep(for: .milliseconds(50)) }
        XCTAssertEqual(taken.value, got.info.id)
        (unfits + [fit2]).forEach { $0.cancel() }
    }

    /// 取れるレーンの居ない単位は、手元に別の待ちがあっても知らせない(終わらせる者が居ず、他のマシンを待たせ続ける)
    func testParkedUnitNobodyCanTakeIsNotAnnounced() async throws {
        let bridge = Bridge(entry: 0)
        let requirements: [String: DeviceRequirementSet] = [
            "A.Nobody": DeviceRequirementSet(required: [.homeButton]), "B.Fold": DeviceRequirementSet(required: [.foldable])]
        let ids = requirements.keys.sorted()
        let dispatcher = DynamicDispatcher(
            scenarios: ids.map { DynamicSplit.Scenario(id: $0, variant: nil, platform: "ios") },
            estimateMs: { _, _ in 1000 }, lpt: false, entryPlatforms: [0: ["ios"]],
            entryCandidate: { _, _ in true }, entryKinds: { _ in [:] }, send: { _, reply in bridge.deliver(reply) })
        bridge.dispatcher.withLock { $0 = dispatcher }
        let queue = ScenarioQueue(pulled: ScenarioQueue.PullState(
            source: bridge, platform: "ios",
            catalog: LockedValue(Dictionary(uniqueKeysWithValues: ids.map { id in
                (ScenarioUnitKey(id: id, variant: nil), [ScenarioRunItem(
                    info: ScenarioInfo(id: id, title: id, platform: "ios", deviceRequirements: requirements[id]), variant: nil)])
            })), onHandOut: { _ in }, onUnknownID: { _ in }))
        for lane in ["unfit1", "unfit2", "fit"] {
            await queue.laneJoined(lane, traits: DeviceTraits(platform: "ios", physical: false, foldable: lane == "fit", homeButton: false))
        }
        // unfit1 の返事(A.Nobody)を止めておき、先に unfit2 が B.Fold を手元に戻す
        let gate = LockedValue(false)
        bridge.holdUnitAnswers.withLock { $0 = { while !gate.value { try? await Task.sleep(for: .milliseconds(5)) } } }
        let unfit1 = Task.detached { _ = await queue.next(lane: "unfit1") }
        for _ in 0..<200 where bridge.unitAnswersHeld.value == 0 { try await Task.sleep(for: .milliseconds(5)) }
        bridge.holdUnitAnswers.withLock { $0 = nil }
        let unfit2 = Task.detached { _ = await queue.next(lane: "unfit2") }
        for _ in 0..<200 where bridge.keptNotes.value == 0 { try await Task.sleep(for: .milliseconds(5)) }
        XCTAssertEqual(bridge.keptNotes.value, 1, "前提: B.Fold だけが知らされた")
        gate.withLock { $0 = true }
        // unfit1 が手元の待ちに入る = A.Nobody を手元に戻し終えた
        var waiting = false
        for _ in 0..<200 where !waiting {
            try await Task.sleep(for: .milliseconds(5))
            waiting = await queue.waitDescriptions()["unfit1"]?.contains("another lane") == true
        }
        XCTAssertTrue(waiting, "前提: unfit1 が手元で待っている")
        XCTAssertEqual(bridge.keptNotes.value, 1, "取れるレーンの居ない A.Nobody まで知らせた")
        unfit1.cancel()
        unfit2.cancel()
    }
}
