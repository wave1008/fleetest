// 「どこで落ちたか」を結果 JSON から**機械可読に**読めることの固定。
//
// 受け手の運用: 落ちた run を「条件フェーズ(共有フローや端末の準備)」と「検証フェーズ
// (テスト内容)」に仕分ける。前者は再実行・後者はシナリオ修正で**対応が正反対**なので、
// Markdown レポートを人が読まないと決められない状態は毎回のコストになる。
//
// **ここで固定するのは事実の運搬だけ**。「環境要因の失敗か」という分類はツールが持たない
// (アプリが重いのかマシンが混んでいるのかは区別できない。推測を混ぜると誤った緑・赤を作る)。

import XCTest
@testable import FTCore

/// この種のテストが finish() へ渡す effectiveSettings は値そのものを検査しないので固定の1値でよい
private let testEffectiveSettings = EffectiveSettingsRecord(
    heal: false, fmTextVisibilityCheck: false, screenLooksLike: true, ocrTextVisibilityCheck: true)

/// 呼ばれない前提のドライバ(このテストは worker の識別子だけを見る)
private struct QuietDriver: AppDriver {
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

final class FailureFactsTests: XCTestCase {

    // MARK: - 失敗ステップの素性が results/ まで運ばれるか

    func testFailedStepCarriesPhaseCommandKindAndNotes() {
        var builder = ScenarioRecordBuilder(scenarioID: "Foo.a", variant: nil, platform: "ios",
                                            title: nil, worker: nil, mode: nil)
        builder.consume(stepEvent(index: 1, status: "passed", section: "condition",
                                  command: "launchApp"))
        var failure = stepEvent(index: 2, status: "failed", section: "condition",
                                command: "tap")
        failure.detail = "cannot resolve the locator: id=nav_input"
        failure.failureKind = StepFailureKind.notFound.rawValue
        failure.notes = [StepNote.interruptionDismissed.rawValue]
        builder.consume(failure)

        let record = builder.build(passed: false, timedOut: false, startedAt: Date(),
                                   durationMs: 1, packageRoot: nil)

        XCTAssertEqual(record.failedSteps?.count, 1, "落ちたステップだけが載る")
        guard let step = record.failedSteps?.first else {
            XCTFail("失敗ステップが記録されていない"); return
        }
        XCTAssertEqual(step.section, "condition")
        XCTAssertEqual(step.command, "tap")
        XCTAssertEqual(step.failureKind, "not-found")
        XCTAssertEqual(step.notes, ["interruption-dismissed"])
        XCTAssertEqual(step.detail, "cannot resolve the locator: id=nav_input")
    }

    /// 注記が無いステップに空配列を書かない(旧レコードと同じ形を保つ)
    func testFailedStepWithoutNotesOmitsTheKey() {
        var builder = ScenarioRecordBuilder(scenarioID: "Foo.a", variant: nil, platform: "ios",
                                            title: nil, worker: nil, mode: nil)
        var failure = stepEvent(index: 1, status: "failed", section: "expectation",
                                command: "textIs")
        failure.notes = []
        builder.consume(failure)

        let record = builder.build(passed: false, timedOut: false, startedAt: Date(),
                                   durationMs: 1, packageRoot: nil)

        XCTAssertNil(record.failedSteps?.first?.notes)
    }

    /// 新しい欄を持たない過去の results/ が読めること(後発 Optional の契約)
    func testLegacyFailedStepStillDecodes() throws {
        let json = """
        {"index":3,"description":"tap \\"#a\\"","section":"action"}
        """
        let step = try JSONDecoder().decode(FailedStepRecord.self, from: Data(json.utf8))
        XCTAssertEqual(step.section, "action")
        XCTAssertNil(step.command)
        XCTAssertNil(step.failureKind)
        XCTAssertNil(step.notes)
    }

    // MARK: - 素性の仕分け(推測しない)

    /// **エラーの型だけ**で仕分ける。文言一致で分けると、文言を直した瞬間に静かに壊れる
    func testThrownErrorsAreClassifiedByType() {
        let context = DriverErrorContext(bridge: .iosXCUITest, physicalDevice: false)
        XCTAssertEqual(StepFailureKind.of(thrown: DriverError.bridgeUnreachable(context: context, detail: "x")),
                       .driverUnreachable)
        XCTAssertEqual(StepFailureKind.of(thrown: DriverError.bridgeConnectionRefused(context: context, detail: "x")),
                       .driverUnreachable)
        XCTAssertEqual(StepFailureKind.of(thrown: DriverError.badResponse(status: 500, body: "x")),
                       .driverError)
    }

    /// セッションが止めたアプリへの操作の接続断は driverUnreachable にしない(run が「不達ブリッジ」として再キューする = 二重実行になりうる)。
    /// 分けるのは同伴データの `appFate`(文言ではない)。run の結果は再キュー対象外の `.failed` になる
    func testSessionStoppedAppIsNotDriverUnreachable() {
        let stopped = DriverErrorContext(bridge: .iosInApp, physicalDevice: false, appFate: .stoppedBySession)
        let crashed = DriverErrorContext(bridge: .iosInApp, physicalDevice: false, appFate: .crashed)
        for error in [DriverError.bridgeUnreachable(context: stopped, detail: "x"),
                      DriverError.bridgeConnectionRefused(context: stopped, detail: "x")] {
            XCTAssertEqual(StepFailureKind.of(thrown: error), .appStoppedBySession)
        }
        // removeApp の後もこの文になる = 入れ直しの手順も言う(launchApp だけでは従えない。33周目 im4)
        let stoppedText = DriverError.bridgeConnectionRefused(context: stopped, detail: "x").localizedDescription
        XCTAssertTrue(stoppedText.contains("installApp"), stoppedText)
        XCTAssertEqual(StepFailureKind.of(thrown: DriverError.bridgeConnectionRefused(context: crashed, detail: "x")),
                       .appNotRunning)
        XCTAssertEqual(StepFailureKind.appNotRunning.rawValue, "app-not-running")
        // 答えないだけ(プロセスは生きている)・運命を測れない接続断は、従来どおり振り直しの対象
        for fate in [AppFate.aliveButNotAnswering, nil] {
            let context = DriverErrorContext(bridge: .iosInApp, physicalDevice: true, appFate: fate)
            XCTAssertEqual(StepFailureKind.of(thrown: DriverError.bridgeUnreachable(context: context, detail: "x")), .driverUnreachable)
        }
        let kind = StepFailureKind.appStoppedBySession
        XCTAssertEqual(kind.rawValue, "app-stopped-by-session")
        let outcome = ScenarioRunner.outcome(passed: false, frozen: false, environmentFault: false,
                                             driverUnreachable: kind == .driverUnreachable,
                                             notApplicable: false)
        XCTAssertEqual(outcome, .failed)
        XCTAssertFalse(ScenarioRunner.requeuesWithoutRetiring(outcome: outcome))
    }

    /// **知らない型は nil**(「その他」に丸めない = 読み手が「言えていない」と分かる)
    func testUnknownErrorsAreNotGuessed() {
        struct Unknown: Error {}
        XCTAssertNil(StepFailureKind.of(thrown: Unknown()))
        XCTAssertNil(StepFailureKind.of(thrown: URLError(.timedOut)))
    }

    /// rawValue は results/ に永続化されるので固定(変えると過去の run と比較できなくなる)
    func testRawValuesArePersistedIdentifiers() {
        XCTAssertEqual(StepFailureKind.selectorSyntax.rawValue, "selector-syntax")
        XCTAssertEqual(StepFailureKind.notFound.rawValue, "not-found")
        XCTAssertEqual(StepFailureKind.assertion.rawValue, "assertion")
        XCTAssertEqual(StepFailureKind.driverUnreachable.rawValue, "driver-unreachable")
        XCTAssertEqual(StepFailureKind.driverError.rawValue, "driver-error")
        XCTAssertEqual(StepFailureKind.timeout.rawValue, "timeout")
        XCTAssertEqual(StepFailureKind.appNotInstalled.rawValue, "app-not-installed")
    }

    // MARK: - ワーカー異常(run.json)

    /// prose(degradedWorkers)と構造化(workerAnomalies)は**同じ事象を同時に**持つ。
    /// 構造化側の worker はシナリオ記録の worker と同じ規則 = join できる
    func testWorkerAnomalyJoinsScenarioRecordsByWorkerID() {
        let worker = RunWorker(label: "Pixel 9(Android 15)-02(android:emulator-5556)",
                               platform: "android", driver: QuietDriver(),
                               connection: DriverConnection(platform: "android", physical: false),
                               logicalName: "Pixel 9(Android 15)-02", deviceKind: nil)

        XCTAssertEqual(RunOrchestrator.workerID(worker), "android:Pixel 9(Android 15)-02")
    }

    /// 論理名を持たない経路(--port 等)では worker を作らない(label だけで照合させる)
    func testWorkerIDIsNilWithoutALogicalName() {
        let worker = RunWorker(label: "ios:8100", platform: "ios", driver: QuietDriver(),
                               connection: DriverConnection(platform: "ios", physical: false), logicalName: nil, deviceKind: nil)

        XCTAssertNil(RunOrchestrator.workerID(worker))
    }

    /// **run.json まで実際に書かれる**こと(prose と構造化を同時に持つ)。
    /// 一時ディレクトリに書く = 並列テストが既定のパスで競合しないため
    func testRecorderWritesWorkerAnomaliesIntoRunJSON() throws {
        let root = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("ft-anomaly-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let project = TestProject(name: "SampleApp",
                                  rootURL: root.appendingPathComponent("TestProjects/SampleApp"))
        let recorder = RunRecorder.begin(project: project, profile: "android", trigger: "test",
                                         captureHostMetrics: false)

        recorder.finish(total: 1, passed: 1, failed: 0,
                        degradedWorkers: ["Pixel(android:emulator-5556): dropped out"],
                        workerAnomalies: [WorkerAnomalyRecord(
                            kind: "degraded", worker: "android:Pixel",
                            label: "Pixel(android:emulator-5556)", reason: "dropped out")],
                        performanceMode: false,
                        effectiveSettings: testEffectiveSettings, setOverrides: nil, servicesWarnings: [], responseMeasurement: nil)

        let runDir = RunResultsStore.runDir(
            resultsDir: RunResultsStore.resultsDir(projectRoot: project.rootURL),
            runID: recorder.runID)
        let data = try Data(contentsOf: runDir.appendingPathComponent("run.json"))
        let meta = try JSONDecoder().decode(RunMetaRecord.self, from: data)

        XCTAssertEqual(meta.workerAnomalies?.count, 1)
        XCTAssertEqual(meta.workerAnomalies?.first?.kind, "degraded")
        XCTAssertEqual(meta.workerAnomalies?.first?.worker, "android:Pixel",
                       "scenarios/*.json の worker と join できる形で書かれること")
        XCTAssertEqual(meta.degradedWorkers?.count, 1, "表示用の1行も従来どおり残る")
    }

    /// 異常が無い run には欄を書かない(旧レコードと同じ形 = 「異常なし」を欄の不在で表せる)
    func testQuietRunOmitsTheAnomalyKey() throws {
        let root = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("ft-anomaly-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let project = TestProject(name: "SampleApp",
                                  rootURL: root.appendingPathComponent("TestProjects/SampleApp"))
        let recorder = RunRecorder.begin(project: project, profile: nil, trigger: "test",
                                         captureHostMetrics: false)

        recorder.finish(total: 1, passed: 1, failed: 0, performanceMode: false, effectiveSettings: testEffectiveSettings, setOverrides: nil, servicesWarnings: [], responseMeasurement: nil)

        let runDir = RunResultsStore.runDir(
            resultsDir: RunResultsStore.resultsDir(projectRoot: project.rootURL),
            runID: recorder.runID)
        let text = try String(contentsOf: runDir.appendingPathComponent("run.json"),
                              encoding: .utf8)
        XCTAssertFalse(text.contains("workerAnomalies"))
    }

    /// cause/recovery は enum から rawValue へ変換され、JSON を round-trip できる
    /// (WorkerAnomalyCause/WorkerRecoveryKind の値の集合の固定)
    func testWorkerAnomalyCauseAndRecoveryRoundTrip() throws {
        let anomaly = WorkerAnomalyRecord(
            kind: "degraded", worker: "ios:iPhone 17", label: "iPhone 17",
            reason: "dropped out because of a frozen screen", cause: .frozen)
        let data = try JSONEncoder().encode(anomaly)
        let decoded = try JSONDecoder().decode(WorkerAnomalyRecord.self, from: data)
        XCTAssertEqual(decoded.cause, "frozen")
        XCTAssertNil(decoded.recovery)

        let recovered = WorkerAnomalyRecord(
            kind: "recovered", worker: "ios:iPhone 17", label: "iPhone 17",
            reason: "restarted the xcuitest bridge", recovery: .runnerRestart)
        let recoveredData = try JSONEncoder().encode(recovered)
        let recoveredDecoded = try JSONDecoder().decode(WorkerAnomalyRecord.self, from: recoveredData)
        XCTAssertEqual(recoveredDecoded.recovery, "runnerRestart")
        XCTAssertNil(recoveredDecoded.cause)
    }

    /// 写像できない reason(cause 省略)は nil のまま残る(「その他」に丸めない)
    func testWorkerAnomalyCauseIsOmittedWhenNotGiven() {
        let anomaly = WorkerAnomalyRecord(kind: "degraded", worker: "ios:iPhone 17",
                                          label: "iPhone 17", reason: "some future reason")
        XCTAssertNil(anomaly.cause)
        XCTAssertNil(anomaly.recovery)
    }

    // MARK: - preRunTriage

    /// 除外・修復したデバイスそのものから worker 鍵つき anomaly を作る(label からデバイスを引き直さない)
    func testPreRunTriageUsesTheWorkersThemselves() {
        let excludedWorker = RunWorker(
            label: "iPhone 17(ios:8100)", platform: "ios", driver: QuietDriver(),
            connection: DriverConnection(platform: "ios", physical: false), logicalName: "iPhone 17", deviceKind: nil)
        let repairedWorker = RunWorker(
            label: "Pixel 9(android:emulator-5554)", platform: "android", driver: QuietDriver(),
            connection: DriverConnection(platform: "android", physical: false), logicalName: "Pixel 9", deviceKind: nil)
        let records = WorkerAnomalyRecord.preRunTriage(excluded: [excludedWorker], repaired: [repairedWorker])

        XCTAssertEqual(records.count, 2)
        let excluded = records.first { $0.kind == "preRunExcluded" }
        XCTAssertEqual(excluded?.worker, "ios:iPhone 17")
        XCTAssertEqual(excluded?.label, "iPhone 17(ios:8100)")
        let repaired = records.first { $0.kind == "preRunRepaired" }
        XCTAssertEqual(repaired?.worker, "android:Pixel 9")
    }

    /// 論理名を持たないデバイス(--port 等)は worker: nil のまま残す(集計側が数えないだけ。事実は落とさない)
    func testPreRunTriageKeepsWorkersWithoutALogicalName() {
        let worker = RunWorker(label: "ios:8199", platform: "ios", driver: QuietDriver(),
                               connection: DriverConnection(platform: "ios", physical: false), deviceKind: nil)
        let records = WorkerAnomalyRecord.preRunTriage(excluded: [worker], repaired: [])
        XCTAssertEqual(records.count, 1)
        XCTAssertNil(records.first?.worker)
    }

    /// 凍結以外で除外した台は、その理由を記録する(ネットワークの無い Emulator を「画面が凍結」と書かない)
    func testPreRunTriageWritesThePerWorkerExclusionReason() {
        let frozen = RunWorker(label: "Pixel 9(android:emulator-5554)", platform: "android", driver: QuietDriver(),
                               connection: DriverConnection(platform: "android", physical: false), logicalName: "Pixel 9", deviceKind: nil)
        let offline = RunWorker(label: "Pixel 9(android:emulator-5556)", platform: "android", driver: QuietDriver(),
                                connection: DriverConnection(platform: "android", physical: false), logicalName: "Pixel 9b", deviceKind: nil)
        let records = WorkerAnomalyRecord.preRunTriage(
            excluded: [frozen, offline], repaired: [],
            excludedReasons: [offline.label: "excluded before the run started: no network"])
        XCTAssertEqual(records.first { $0.label == offline.label }?.reason, "excluded before the run started: no network")
        XCTAssertEqual(records.first { $0.label == frozen.label }?.reason,
                       "excluded before the run started: the screen was frozen and could not be recovered")
    }

    // MARK: -

    private func stepEvent(index: Int, status: String, section: String?,
                           command: String?) -> ScenarioEvent {
        var event = ScenarioEvent(kind: "step")
        event.index = index
        event.description = "step \(index)"
        event.status = status
        event.section = section
        event.command = command
        return event
    }
}
