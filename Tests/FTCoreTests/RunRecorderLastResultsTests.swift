// `fleetest run --failed` の「直近失敗」に、始まらなかったシナリオ(noWorker / interrupted)を
// 含め、意図された対象外(notApplicable)を含めない規則の固定。
// 置き場は引数で注入した一時フォルダだけ(実リポジトリの .fleetest/last-results を触らない)。

import XCTest
@testable import FTCore

final class RunRecorderLastResultsTests: XCTestCase {

    private var root: URL!
    private var stateDir: URL!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent("fleetest-lastresults-recorder-\(UUID().uuidString)")
        stateDir = root.appendingPathComponent("last-results")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: root)
    }

    private func makeRecorder(lastResultsDir: URL?) -> RunRecorder {
        RunRecorder.begin(project: TestProject(name: "P", rootURL: root), profile: "ios", trigger: "test",
                          captureHostMetrics: false, lastResultsDir: lastResultsDir)
    }

    /// 規則の本体: 事故は失敗に数え、意図された対象外は数えない
    func testSkipKindRuleCountsAccidentsButNotNotApplicable() {
        XCTAssertTrue(ScenarioSkipKind.noWorker.countsAsFailedLastTime)
        XCTAssertTrue(ScenarioSkipKind.interrupted.countsAsFailedLastTime)
        XCTAssertTrue(ScenarioSkipKind.earlierTestFailed.countsAsFailedLastTime)
        XCTAssertFalse(ScenarioSkipKind.notApplicable.countsAsFailedLastTime)
    }

    func testRecordSkippedNoWorkerAndInterruptedAreFailedLastTime() {
        let recorder = makeRecorder(lastResultsDir: stateDir)
        recorder.recordSkipped(unit: ScenarioUnitKey(id: "A.one", variant: nil), title: nil, platform: "ios", worker: nil,
                               reason: "no worker available (platform: ios)")
        recorder.recordSkipped(unit: ScenarioUnitKey(id: "B.two", variant: nil), title: nil, platform: "ios", worker: nil,
                               reason: RunRecorder.interruptedBeforeStartReason, kind: .interrupted)
        XCTAssertEqual(LastResultsStore.failedIDs(stateDir: stateDir), ["A.one", "B.two"])
    }

    func testRecordSkippedNotApplicableIsNotFailedLastTime() {
        let recorder = makeRecorder(lastResultsDir: stateDir)
        recorder.recordSkipped(unit: ScenarioUnitKey(id: "C.three", variant: nil), title: nil, platform: "android", worker: nil,
                               reason: "declared for another platform", kind: .notApplicable)
        XCTAssertEqual(LastResultsStore.failedIDs(stateDir: stateDir), [])
        XCTAssertEqual(LastResultsStore.recordedCount(stateDir: stateDir), 0, "対象外は記録自体を作らない")
    }

    /// 宣言による対象外の合成レコードも、子が宣言した形と同じく `skipReason` を持つ(noWorker は持たない)
    func testDeclaredNotApplicableRecordCarriesSkipReason() throws {
        let recorder = makeRecorder(lastResultsDir: nil)
        recorder.recordSkipped(unit: ScenarioUnitKey(id: "C.three", variant: nil), title: nil, platform: "android", worker: nil,
                               reason: "not applicable: declared platform ios", kind: .notApplicable)
        recorder.recordSkipped(unit: ScenarioUnitKey(id: "A.one", variant: nil), title: nil, platform: "ios", worker: nil, reason: "no worker")
        let dir = recorder.runDir.appendingPathComponent("scenarios")
        var reasons: [String: String?] = [:]
        for file in try FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) {
            let r = try JSONDecoder().decode(ScenarioRunRecord.self, from: Data(contentsOf: file))
            reasons[r.scenarioID] = .some(r.skipReason)
        }
        XCTAssertEqual(reasons["C.three"] ?? nil, "not applicable: declared platform ios")
        XCTAssertNil(reasons["A.one"] ?? nil)
        XCTAssertEqual(reasons.count, 2)
    }

    /// 始まらなかったシナリオは、前回緑だった記録を失敗で上書きする(後勝ち)
    func testSkippedOverwritesAnEarlierPass() {
        LastResultsStore.record(stateDir: stateDir, scenarioID: "A.one", passed: true)
        let recorder = makeRecorder(lastResultsDir: stateDir)
        recorder.recordSkipped(unit: ScenarioUnitKey(id: "A.one", variant: nil), title: nil, platform: "ios", worker: nil, reason: "x")
        XCTAssertEqual(LastResultsStore.failedIDs(stateDir: stateDir), ["A.one"])
    }

    func testRecordInterruptedBeforeStartWritesFailures() {
        let recorder = makeRecorder(lastResultsDir: stateDir)
        let infos = [ScenarioInfo(id: "D.four", title: "t", platform: nil)]
        recorder.recordInterruptedBeforeStart(infos.map { ($0, nil) }, defaultPlatform: "ios")
        XCTAssertEqual(LastResultsStore.failedIDs(stateDir: stateDir), ["D.four"])
    }

    /// 供給段の例外で始まらなかった分(`recordLastResultsFailed`)
    func testRecordLastResultsFailedMarksEveryGivenScenario() {
        let recorder = makeRecorder(lastResultsDir: stateDir)
        recorder.recordLastResultsFailed(["E.five", "F.six"].map { ScenarioUnitKey(id: $0, variant: nil) })
        XCTAssertEqual(LastResultsStore.failedIDs(stateDir: stateDir), ["E.five", "F.six"])
    }

    /// 置き場を渡さない recorder(テスト・既定)は何も書かない
    func testNoLastResultsDirWritesNothing() {
        let recorder = makeRecorder(lastResultsDir: nil)
        recorder.recordSkipped(unit: ScenarioUnitKey(id: "A.one", variant: nil), title: nil, platform: "ios", worker: nil, reason: "x")
        recorder.recordLastResultsFailed([ScenarioUnitKey(id: "B.two", variant: nil)])
        XCTAssertEqual(LastResultsStore.recordedCount(stateDir: stateDir), 0)
    }

    /// 拡張(lastResults.ts)はプロファイルのディレクトリの更新時刻で読み直しを決める。その場で上書きする書き方では動かない
    func testRecordReplacesTheFileSoTheDirectoryModificationTimeMoves() throws {
        func stamp(_ url: URL) throws -> (inode: UInt64, mtime: [Int]) {
            var s = stat()
            guard lstat(url.path, &s) == 0 else { throw CocoaError(.fileReadNoSuchFile) }
            return (UInt64(s.st_ino), [Int(s.st_mtimespec.tv_sec), Int(s.st_mtimespec.tv_nsec)])
        }
        let file = stateDir.appendingPathComponent("A.one")
        for variant in [nil, "dark"] as [String?] {
            // 控え(`.A.one.run`)の書き込みに頼らず、ID の記録だけで動くことを見る(runID なし)
            func record(_ passed: Bool) {
                LastResultsStore.record(stateDir: stateDir, unit: ScenarioUnitKey(id: "A.one", variant: variant), passed: passed,
                                        runID: nil, declaredVariants: variant.map { [$0] } ?? [])
            }
            record(true)
            let before = (try stamp(file), try stamp(stateDir))
            record(false)
            XCTAssertEqual(try String(contentsOf: file, encoding: .utf8), "failed")
            XCTAssertNotEqual(try stamp(file).inode, before.0.inode, "\(variant ?? "-")")
            XCTAssertNotEqual(try stamp(stateDir).mtime, before.1.mtime, "\(variant ?? "-")")
        }
    }

    func testNothingFailedMessageSeparatesNeverRunFromAllPassed() {
        XCTAssertTrue(LastResultsStore.nothingFailedMessage(recordedCount: 0, failedCount: 0).contains("nothing has run"))
        XCTAssertTrue(LastResultsStore.nothingFailedMessage(recordedCount: 3, failedCount: 0)
            .contains("every recorded scenario passed"))
        // 直近失敗が選んだ範囲の外にだけある: 「全部緑」と言わない
        let outside = LastResultsStore.nothingFailedMessage(recordedCount: 3, failedCount: 2)
        XCTAssertFalse(outside.contains("every recorded scenario passed"), outside)
        XCTAssertTrue(outside.contains("2 scenario(s) outside this selection"), outside)
        LastResultsStore.record(stateDir: stateDir, scenarioID: "A.one", passed: true)
        XCTAssertEqual(LastResultsStore.recordedCount(stateDir: stateDir), 1)
    }

    /// 振り直しで捨てた失敗は直近結果からも消す(残すと同じ run の passed で上書きできない)。
    /// `--broadcast` の別の台の失敗が残るうちは消さない
    func testDiscardedFailureIsRetractedUnlessAnotherDeviceFailedToo() {
        for variant in [nil, "dark"] as [String?] {
            let unit = ScenarioUnitKey(id: "A.\(variant ?? "one")", variant: variant)
            let recorder = RunRecorder.begin(project: TestProject(name: "P", rootURL: root), profile: "ios", trigger: "test",
                                             captureHostMetrics: false, lastResultsDir: stateDir,
                                             declaredVariants: variant.map { [$0] } ?? [])
            func failed() -> Bool {
                LastResultsStore.failedIDs(stateDir: stateDir, declaredVariants: variant.map { [$0] } ?? []).contains(unit)
            }
            for worker in ["ios:a", "ios:b"] {
                recorder.recordSkipped(unit: unit, title: nil, platform: "ios", worker: worker, reason: "x")
            }
            recorder.discardLast(unit: unit, worker: "ios:a")
            XCTAssertTrue(failed(), "別の台の失敗が残っている")
            recorder.discardLast(unit: unit, worker: "ios:b")
            XCTAssertFalse(failed())
            LastResultsStore.record(stateDir: stateDir, unit: unit, passed: true, runID: recorder.runID,
                                    declaredVariants: variant.map { [$0] } ?? [])
            XCTAssertFalse(failed())
        }
    }
}
