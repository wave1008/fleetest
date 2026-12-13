// 結果 JSON・レポートの記録の直し: 入れ子の scene(開いた順・外の節・外の合否)・scene の所要(壁時計)・
// 飛ばされた verify / procedure を expectation の警告に数えない・verify の説明でレポートの言語を決める。

import XCTest
@testable import FTDSL
@testable import FTCore

final class SceneRecordFixTests: XCTestCase {

    private final class Sink: @unchecked Sendable {
        private let lock = NSLock()
        private var items: [ScenarioEvent] = []
        func add(_ event: ScenarioEvent) { lock.lock(); items.append(event); lock.unlock() }
        var events: [ScenarioEvent] { lock.lock(); defer { lock.unlock() }; return items }
    }

    private final class StubDriver: AppDriver {
        func status() async throws -> StatusResponse {
            StatusResponse(ready: true, device: "stub", osVersion: "-", sessionBundleID: nil)
        }
        func install(packagePath: String) async throws -> String? { nil }
        func uninstall(bundleID: String) async throws {}
        func isAppForeground(bundleID: String) async throws -> Bool { false }
        func launch(bundleID: String) async throws {}
        func snapshot() async throws -> SnapshotResponse {
            SnapshotResponse(sessionBundleID: nil, screen: FTRect(x: 0, y: 0, width: 400, height: 800),
                             elements: [ElementInfo(ref: 1, type: "button", identifier: "counter", label: "count",
                                                    value: nil, placeholder: nil, enabled: true,
                                                    frame: FTRect(x: 100, y: 200, width: 50, height: 40), depth: 1)],
                             truncatedCount: 0)
        }
        func tap(ref: Int) async throws {}
        func tap(x: Double, y: Double) async throws {}
        func type(ref: Int?, text: String) async throws {}
        func swipe(_ direction: FTSwipeDirection) async throws {}
        func press(ref: Int, duration: Double) async throws {}
        func screenshot() async throws -> Data { Data() }
        func terminate() async throws {}
    }

    private let sink = Sink()
    private var dir: URL!

    override func setUpWithError() throws {
        dir = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("ft-scenerec-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    override func tearDown() { try? FileManager.default.removeItem(at: dir) }

    private func makeCore() -> FTDriveCore {
        FTDriveCore(driver: StubDriver(), platform: "ios", app: "com.example.app",
                    scenarioID: "T.S0010", scenarioTitle: "t",
                    delegate: nil, healingEnabled: false, tunables: RunTunables(),
                    visionClassifierProjectRoot: dir, dryRun: false,
                    fingerprintCacheURL: dir.appendingPathComponent("fp.json"),
                    emit: { [sink] in sink.add($0) })
    }

    private func runRecord() -> ScenarioRunRecord {
        var builder = ScenarioRecordBuilder(scenarioID: "T.S0010", variant: nil, platform: "ios", title: "t", worker: nil, mode: nil)
        for event in sink.events { builder.consume(event) }
        return builder.build(passed: false, timedOut: false, startedAt: Date(), durationMs: 1, packageRoot: nil)
    }

    func testNestedScenesAreRecordedInOpeningOrderAndTheOuterFailsWithTheInner() {
        let core = makeCore()
        FTRuntime.bootstrap(core: core, dslThread: Thread.current)
        defer { FTRuntime.tearDown() }

        scenario {
            scene(1, "外") {
                action { tap("#counter", settle: false) }
                scene(2, "内で落ちる") {
                    action { tap("#missing", settle: false, waitSeconds: 0) }
                }
                action { tap("#counter", settle: false) }
            }
        }
        let record = runRecord()
        XCTAssertEqual(record.scenes.map(\.scene), [1, 2], "開いた順(md・timeline と同じ)")
        XCTAssertEqual(record.scenes.map(\.passed), [false, false], "内が赤なら外も赤")
        // 内の scene の後に書いた外のステップは外の節(action)に戻る
        let afterInner = core.finalRecord.scenes.first { $0.number == 1 }?.steps.last
        XCTAssertEqual(afterInner?.section, "action")
    }

    func testSceneDurationIsWallClockAndNeverExceedsTheEnclosingTime() {
        let core = makeCore()
        FTRuntime.bootstrap(core: core, dslThread: Thread.current)
        defer { FTRuntime.tearDown() }
        let start = ContinuousClock.now
        scenario {
            scene(1, "s") {
                action {
                    procedure("入れ子") { tap("#counter", settle: false); tap("#counter", settle: false) }
                }
            }
        }
        let elapsed = DurationConversion.milliseconds(ContinuousClock.now - start)
        let finished = sink.events.first { $0.kind == "sceneFinished" }
        XCTAssertNotNil(finished?.durationMs, "sceneFinished が壁時計の所要を持つ")
        XCTAssertLessThanOrEqual(finished?.durationMs ?? .max, elapsed)
        XCTAssertEqual(runRecord().scenes.first?.durationMs, finished?.durationMs)
    }

    func testSkippedVerifyAndProcedureDoNotMakeTheExpectationLookEmpty() {
        let core = makeCore()
        FTRuntime.bootstrap(core: core, dslThread: Thread.current)
        defer { FTRuntime.tearDown() }
        scenario {
            scene(1, "s") {
                action { tap("#missing", settle: false, waitSeconds: 0) }
                FTDSL.expectation {
                    verify("あとの検証") { exist("#counter") }
                    procedure("あとの手順") {}
                }
            }
        }
        XCTAssertFalse(core.finalRecord.fixSuggestions.contains { $0.message.contains("contains no assertions") },
                       "飛ばされたブロックは「検証が無い」と数えない")
    }

    /// verify だけの expectation(procedure の印に頼らない)でも、飛ばされた verify は「検証が無い」と数えない
    func testASkippedVerifyAloneDoesNotMakeTheExpectationLookEmpty() {
        let core = makeCore()
        FTRuntime.bootstrap(core: core, dslThread: Thread.current)
        defer { FTRuntime.tearDown() }
        scenario {
            scene(1, "s") {
                action { tap("#missing", settle: false, waitSeconds: 0) }
                FTDSL.expectation { verify("あとの検証") { exist("#counter") } }
            }
        }
        XCTAssertFalse(core.finalRecord.fixSuggestions.contains { $0.message.contains("contains no assertions") },
                       "飛ばされた verify は「検証が無い」と数えない")
    }

    func testReportLanguageCountsTheVerifyDescription() {
        let core = makeCore()
        FTRuntime.bootstrap(core: core, dslThread: Thread.current)
        defer { FTRuntime.tearDown() }
        scenario {
            scene(1, "s") {
                FTDSL.expectation { verify("結果は誤り") { exist("#counter") } }
            }
        }
        XCTAssertEqual(ReportLanguage.of(core.finalRecord), .japanese)
    }
}
