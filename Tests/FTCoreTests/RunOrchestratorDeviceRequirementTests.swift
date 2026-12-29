// 台の条件(DR-237)の結論: 合う台が無いまま残った item は、読めなかった台があれば失敗・全台が読めて合わなければ対象外(緑)。
// 実際のデバイスは加わらない(ドレインの結論の関数を本物の RunOrchestrator で通す)。
import FTTestSupport
import XCTest
@testable import FTCore

private struct NoteUnusedDriver: AppDriver {
    func status() async throws -> StatusResponse {
        StatusResponse(ready: true, device: "-", osVersion: "-", sessionBundleID: nil)
    }
    func install(packagePath: String) async throws -> String? { nil }
    func uninstall(bundleID: String) async throws {}
    func launch(bundleID: String) async throws {}
    func isAppForeground(bundleID: String) async throws -> Bool { false }
    func snapshot() async throws -> SnapshotResponse {
        SnapshotResponse(sessionBundleID: nil, screen: FTRect(x: 0, y: 0, width: 0, height: 0),
                         elements: [], truncatedCount: 0)
    }
    func tap(ref: Int) async throws {}
    func tap(x: Double, y: Double) async throws {}
    func type(ref: Int?, text: String) async throws {}
    func swipe(_ direction: FTSwipeDirection) async throws {}
    func press(ref: Int, duration: Double) async throws {}
    func screenshot() async throws -> Data { Data() }
    func terminate() async throws {}
}

final class RunOrchestratorDeviceRequirementTests: XCTestCase {
    private let fold = DeviceRequirementSet(required: [.foldable])
    private func traits(foldable: Bool?) -> DeviceTraits {
        DeviceTraits(platform: "ios", physical: false, foldable: foldable, homeButton: false, osVersion: "iOS 27.2", model: "iPhone")
    }
    private func item(_ id: String, requires: DeviceRequirementSet? = nil) -> ScenarioRunItem {
        ScenarioRunItem(info: ScenarioInfo(id: id, title: id, platform: "ios", deviceRequirements: requires), variant: nil)
    }
    private struct Fixture {
        let orchestrator: RunOrchestrator
        let recorder: RunRecorder
    }
    private func fixture() throws -> Fixture {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("RunOrchestratorDeviceRequirementTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: root) }
        let project = TestProject(name: "DeviceGap", rootURL: root)
        let recorder = RunRecorder.begin(project: project, profile: nil, trigger: "test", captureHostMetrics: false)
        let orchestrator = RunOrchestrator(
            project: project, workspaceRoot: project.rootURL, workers: [], settings: ScenarioExecutionSettings(fm: FMConfig(enabled: false)),
            reportDir: root.appendingPathComponent("reports"), recorder: recorder, progressHistory: LPTHistory(projectRoot: root, runs: 1),
            clearResidualSystemAlert: nil, prepareBeforeScenario: nil)
        return Fixture(orchestrator: orchestrator, recorder: recorder)
    }
    private func records(_ recorder: RunRecorder) throws -> [ScenarioRunRecord] {
        let dir = recorder.runDir.appendingPathComponent("scenarios")
        let names = (try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []
        return try names.filter { $0.hasSuffix(".json") }.map {
            try JSONDecoder().decode(ScenarioRunRecord.self, from: Data(contentsOf: dir.appendingPathComponent($0)))
        }
    }
    private func nextEvents(_ orchestrator: RunOrchestrator, _ count: Int) async -> [RunEvent] {
        var iterator = orchestrator.events.makeAsyncIterator()
        var out: [RunEvent] = []
        for _ in 0..<count { if let e = await iterator.next() { out.append(e) } }
        return out
    }

    /// 全台が読めてどれも合わない = 対象外(緑)。失敗に数えず(0)、`notApplicable` として記録し、サマリの数に入る
    func testAllReadableAndNoneFitsIsAGreenNotApplicable() async throws {
        let f = try fixture()
        let queue = ScenarioQueue([])
        await queue.laneJoined("a", traits: traits(foldable: false))
        await queue.laneJoined("b", traits: traits(foldable: false))
        let counted = await f.orchestrator.concludeDeviceRequirementGap(
            item("C.S0010", requires: fold), queue: queue, platform: "ios", worker: nil, perDevice: false)
        XCTAssertEqual(counted, 0)
        XCTAssertEqual(f.orchestrator.deviceGapSkipped.value, 1)
        let record = try XCTUnwrap(records(f.recorder).first)
        XCTAssertEqual(record.skipKind, .notApplicable)
        XCTAssertTrue(record.passed)
        XCTAssertTrue(record.skipReason?.contains("no matching device") == true, "\(record.skipReason ?? "")")
        XCTAssertTrue(record.skipReason?.contains(".foldable") == true)
        let events = await nextEvents(f.orchestrator, 2)
        guard case .flowFinished(_, _, let passed, _, _, _, let reason, _, _)? = events.last else { return XCTFail("flowFinished expected") }
        XCTAssertTrue(passed)
        XCTAssertNotNil(reason)
    }

    /// 読めなかった台が1台でもあれば失敗(緑にしない)。事実(台と読めなかった性質)を理由に載せる
    func testAnUnreadableLaneMakesItARedWithFacts() async throws {
        let f = try fixture()
        let queue = ScenarioQueue([])
        await queue.laneJoined("a", traits: traits(foldable: false))
        await queue.laneJoined("blind", traits: traits(foldable: nil))
        let counted = await f.orchestrator.concludeDeviceRequirementGap(
            item("C.S0010", requires: fold), queue: queue, platform: "ios", worker: nil, perDevice: false)
        XCTAssertEqual(counted, 1)
        XCTAssertEqual(f.orchestrator.deviceGapSkipped.value, 0)
        let record = try XCTUnwrap(records(f.recorder).first)
        XCTAssertEqual(record.skipKind, .noWorker)
        XCTAssertFalse(record.passed)
        let reason = try XCTUnwrap(record.failedSteps?.first?.description)
        XCTAssertTrue(reason.contains("blind: unreadable (foldable)"), reason)
        let events = await nextEvents(f.orchestrator, 1)
        guard case .flowSkipped(_, _, let skipReason)? = events.first else { return XCTFail("flowSkipped expected") }
        XCTAssertEqual(skipReason, reason)
    }

    /// 合う台が参加しなかった(供給失敗)だけで、残りの台が全部合わないとき: 緑の対象外にしない(赤・その台を名指す)。
    /// 緑にできるのは、参加しなかった台も含めて全台が読めて合わないときだけ
    func testAFittingDeviceThatNeverJoinedMakesItARedNotAGreenSkip() async throws {
        let f = try fixture()
        let queue = ScenarioQueue([])
        await queue.laneNeverJoined("duo", traits: traits(foldable: true))
        await queue.laneJoined("pro", traits: traits(foldable: false))
        let counted = await f.orchestrator.concludeDeviceRequirementGap(
            item("C.S0010", requires: fold), queue: queue, platform: "ios", worker: nil, perDevice: false)
        XCTAssertEqual(counted, 1)
        XCTAssertEqual(f.orchestrator.deviceGapSkipped.value, 0)
        let record = try XCTUnwrap(records(f.recorder).first)
        XCTAssertEqual(record.skipKind, .noWorker)
        XCTAssertFalse(record.passed)
        let reason = try XCTUnwrap(record.failedSteps?.first?.description)
        XCTAssertTrue(reason.contains("duo: fits but did not take part"), reason)
    }

    /// 参加しなかった台の性質が分からない(観測していない)ときも緑にしない。読めて合わない台なら緑のまま
    func testAnUnreadableOrUnfitAbsentDevice() async throws {
        let blind = try fixture()
        let q1 = ScenarioQueue([])
        await q1.laneNeverJoined("ghost")
        await q1.laneJoined("pro", traits: traits(foldable: false))
        let red = await blind.orchestrator.concludeDeviceRequirementGap(
            item("C.S0010", requires: fold), queue: q1, platform: "ios", worker: nil, perDevice: false)
        XCTAssertEqual(red, 1)
        let reason = try XCTUnwrap(records(blind.recorder).first?.failedSteps?.first?.description)
        XCTAssertTrue(reason.contains("ghost: unreadable (traits)"), reason)

        let plain = try fixture()
        let q2 = ScenarioQueue([])
        await q2.laneNeverJoined("other", traits: traits(foldable: false))
        await q2.laneJoined("pro", traits: traits(foldable: false))
        let green = await plain.orchestrator.concludeDeviceRequirementGap(
            item("C.S0010", requires: fold), queue: q2, platform: "ios", worker: nil, perDevice: false)
        XCTAssertEqual(green, 0, "参加しなかった台も読めて合わない = 緑の対象外")
        XCTAssertEqual(plain.orchestrator.deviceGapSkipped.value, 1)
    }

    /// 合う台がある・条件が無い・台が1つも参加していない = 結論ではない(通常のドレイン)
    func testNoConclusionWhenALaneFitsOrThereIsNoConditionOrNoLane() async throws {
        let f = try fixture()
        let queue = ScenarioQueue([])
        let none = await f.orchestrator.concludeDeviceRequirementGap(
            item("C.S0010", requires: fold), queue: queue, platform: "ios", worker: nil, perDevice: false)
        XCTAssertNil(none, "台が1つも参加していない")
        await queue.laneJoined("duo", traits: traits(foldable: true))
        let fits = await f.orchestrator.concludeDeviceRequirementGap(
            item("C.S0010", requires: fold), queue: queue, platform: "ios", worker: nil, perDevice: false)
        XCTAssertNil(fits, "合う台が居たのに残った(離脱)= 通常のドレインの理由")
        let plain = await f.orchestrator.concludeDeviceRequirementGap(
            item("C.S0020"), queue: queue, platform: "ios", worker: nil, perDevice: false)
        XCTAssertNil(plain)
        XCTAssertTrue(try records(f.recorder).isEmpty)
    }

    /// broadcast: 台ごとに「条件が合わず対象外」(緑)/「読めなかった」(赤)を、そのデバイスの worker で記録する
    func testBroadcastRecordsPerDeviceOutcomes() async throws {
        let f = try fixture()
        let plainQueue = ScenarioQueue([])
        await plainQueue.laneJoined("plain", traits: traits(foldable: false))
        let blindQueue = ScenarioQueue([])
        await blindQueue.laneJoined("blind", traits: traits(foldable: nil))
        let s = item("C.S0010", requires: fold)
        let green = await f.orchestrator.concludeDeviceRequirementGap(
            s, queue: plainQueue, platform: "ios", worker: "ios:plain", perDevice: true)
        let red = await f.orchestrator.concludeDeviceRequirementGap(
            s, queue: blindQueue, platform: "ios", worker: "ios:blind", perDevice: true)
        XCTAssertEqual(green, 0)
        XCTAssertEqual(red, 1)
        let byWorker = Dictionary(uniqueKeysWithValues: try records(f.recorder).map { ($0.worker ?? "", $0) })
        XCTAssertEqual(byWorker["ios:plain"]?.skipKind, .notApplicable)
        XCTAssertTrue(byWorker["ios:plain"]?.skipReason?.contains("conditions not met") == true)
        XCTAssertEqual(byWorker["ios:blind"]?.skipKind, .noWorker)
        XCTAssertTrue(byWorker["ios:blind"]?.failedSteps?.first?.description.contains("unreadable (foldable)") == true)
    }

    /// 宣言に合う台での実行時の対象外は注記する(合わない台・条件の無い item では出さない)
    func testDeclaredMatchNoteOnlyOnAFittingLaneWithConditions() throws {
        let f = try fixture()
        let driverless = { (traits: DeviceTraits?) in
            RunWorker(label: "duo(ios:1)", platform: "ios", driver: NoteUnusedDriver(),
                      connection: DriverConnection(platform: "ios", physical: false), logicalName: "duo",
                      deviceKind: nil, deviceTraits: traits)
        }
        let withNote = f.orchestrator.declaredMatchNote(item: item("S", requires: fold), worker: driverless(traits(foldable: true)),
                                                        declared: "fold")
        XCTAssertTrue(withNote?.contains("declared device conditions matched") == true, "\(withNote ?? "")")
        XCTAssertNil(f.orchestrator.declaredMatchNote(item: item("S", requires: fold), worker: driverless(traits(foldable: false)),
                                                      declared: "fold"))
        XCTAssertNil(f.orchestrator.declaredMatchNote(item: item("S", requires: fold), worker: driverless(nil), declared: "fold"))
        XCTAssertNil(f.orchestrator.declaredMatchNote(item: item("S"), worker: driverless(traits(foldable: true)), declared: "fold"))
    }

    /// iOS のモードは観測ではなく接続の実効モードで載る(縮退した台は xcuitest)。予定の性質のモードより接続が勝つ
    func testEffectiveTraitsCarryTheConnectionsIOSMode() {
        func worker(_ platform: String, mode: String?, traits t: DeviceTraits?) -> RunWorker {
            RunWorker(label: "w(\(platform):1)", platform: platform, driver: NoteUnusedDriver(),
                      connection: DriverConnection(platform: platform, mode: mode), logicalName: "w",
                      deviceKind: nil, deviceTraits: t)
        }
        XCTAssertEqual(worker("ios", mode: IOSMode.inappBoost, traits: nil).effectiveTraits.iosMode, IOSMode.inappBoost)
        XCTAssertEqual(worker("ios", mode: nil, traits: traits(foldable: true)).effectiveTraits.iosMode, IOSMode.xcuitest)
        let planned = traits(foldable: true).withIOSMode(IOSMode.inappBoost)
        XCTAssertEqual(worker("ios", mode: nil, traits: planned).effectiveTraits.iosMode, IOSMode.xcuitest)
        XCTAssertNil(worker("android", mode: nil, traits: nil).effectiveTraits.iosMode)
    }

    /// 一覧の前の供給が観測せず(性質なしで合流)、一覧の後に観測した性質があるとき、合流するレーンはそれを引き継ぐ:
    /// 引き継がないと effectiveTraits が foldable を読めず、合う台で走るはずの item が「読めなかった」赤になる
    func testLaneJoiningWithoutTraitsTakesThePlannedOnes() {
        func worker(_ name: String, _ t: DeviceTraits?) -> RunWorker {
            RunWorker(label: "\(name)(ios:1)", platform: "ios", driver: NoteUnusedDriver(),
                      connection: DriverConnection(platform: "ios", physical: false), logicalName: name,
                      deviceKind: nil, deviceTraits: t)
        }
        let planned = ["Duo": traits(foldable: true)]
        let bare = worker("Duo", nil)
        XCTAssertFalse(DeviceRequirementGate.permits(fold, traits: bare.effectiveTraits), "前提: 引き継ぎ前は読めない")
        let carried = RunOrchestrator.carryingPlannedTraits(bare, planned: planned)
        XCTAssertTrue(DeviceRequirementGate.permits(fold, traits: carried.effectiveTraits))
        // 持っている性質は上書きしない・観測に無い台はそのまま
        let own = worker("Duo", traits(foldable: false))
        XCTAssertEqual(RunOrchestrator.carryingPlannedTraits(own, planned: planned).deviceTraits, traits(foldable: false))
        XCTAssertNil(RunOrchestrator.carryingPlannedTraits(worker("Other", nil), planned: planned).deviceTraits)
    }

    /// 合流の入口(admit)が引き継ぎを通る(通さないと上の関数は死んだコード)
    func testAdmitCarriesThePlannedTraits() throws {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let text = try SplitSource.read("Sources/FTCore/RunOrchestrator.swift", root: url)
        XCTAssertEqual(text.components(separatedBy: "Self.carryingPlannedTraits(worker, planned: plannedTraits)").count - 1, 1)
        XCTAssertTrue(text.contains("func admit(_ worker: RunWorker"))
    }
}
