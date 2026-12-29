// run の要約 Markdown(RunSummaryReport)の純粋な生成と、finish が書いて run.json に summaryPath を載せること。

import XCTest
@testable import FTCore

final class RunSummaryReportTests: XCTestCase {

    private let reportDir = URL(fileURLWithPath: "/tmp/fleetest-summary-test/reports", isDirectory: true)
    private let utc = TimeZone(identifier: "UTC")!
    private let settings = EffectiveSettingsRecord(heal: false, fmTextVisibilityCheck: false,
                                                   screenLooksLike: false, ocrTextVisibilityCheck: false)

    private func meta(interrupted: Bool? = nil, workerModes: [WorkerModeRecord]? = nil) -> RunMetaRecord {
        RunMetaRecord(runID: "20260101-000000Z-0a1b2c3d", project: "P", profile: "prof", host: "H",
                      trigger: "cli", startedAt: "2026-01-01T00:00:00Z", finishedAt: "2026-01-01T00:01:05Z",
                      total: 4, passed: 1, failed: 1, interrupted: interrupted, workerModes: workerModes)
    }

    private func record(_ id: String, passed: Bool, title: String? = nil, worker: String? = "w1",
                        report: String? = nil, failed: [FailedStepRecord]? = nil, errorLogs: [String]? = nil,
                        skipKind: ScenarioSkipKind? = nil, timedOut: Bool? = nil) -> ScenarioRunRecord {
        ScenarioRunRecord(scenarioID: id, title: title, platform: "ios", worker: worker, passed: passed,
                          timedOut: timedOut, startedAt: "2026-01-01T00:00:01Z", durationMs: 10,
                          steps: StepCountsRecord(total: 1, passed: 0, failed: 0, skipped: 0, healed: 0, passedViaFallback: 0),
                          reportPath: report, failedSteps: failed, errorLogs: errorLogs, skipKind: skipKind)
    }

    private func render(_ records: [ScenarioRunRecord], superseded: [ScenarioRunRecord] = [],
                        language: RunSummaryReport.Language = .english,
                        meta: RunMetaRecord? = nil, exists: Bool = true) -> String {
        RunSummaryReport.render(meta: meta ?? self.meta(), records: records, superseded: superseded,
                                reportDir: reportDir, language: language, packageRoot: nil,
                                timeZone: utc, reportExists: { _ in exists })
    }

    func testFailuresTableComesBeforePassedList() throws {
        let failed = record("S2", passed: false, report: "/tmp/fleetest-summary-test/reports/scenario-x.md",
                            failed: [FailedStepRecord(index: 3, section: "expectation", description: "d",
                                                      command: "assertScreen", detail: "first line\nsecond")])
        let md = render([record("S1", passed: true), failed])
        let failures = try XCTUnwrap(md.range(of: "## Failures (1)"))
        let passedList = try XCTUnwrap(md.range(of: "<summary>Passed (1)</summary>"))
        XCTAssertLessThan(failures.lowerBound, passedList.lowerBound)
        XCTAssertTrue(md.contains("| S2 | w1 | expectation | assertScreen | first line | [scenario-x.md](scenario-x.md) |"))
        XCTAssertFalse(md.contains("second"))
    }

    /// 失敗に数えたのに記録が無い run(始まる前に止まった)は、数と「失敗なし」を並べず、記録が無いことだけを言う
    func testFailedCountWithoutRecordsSaysTheRecordsAreMissing() {
        let md = render([])
        XCTAssertTrue(md.contains("## Failures (0)\n\n1 scenario(s) counted as failed have no scenario record."), md)
        XCTAssertFalse(md.contains("No failures."), md)
        var clean = meta()
        clean.failed = 0
        XCTAssertTrue(render([], meta: clean).contains("No failures."))
    }

    /// 緑でも途中でアプリが居なくなっていた事実は警告に出る。合否・失敗の表は変えない。欄が無い記録は何も足さない
    func testAppLossNoticesOfAPassedScenarioAreWarnedWithoutChangingTheResult() throws {
        var lost = record("S1", passed: true)
        lost.appLossNotices = ["the app crashed while this scenario was running, but no step observed it: /x.ips"]
        let md = render([lost, record("S3", passed: true)])
        XCTAssertTrue(md.contains("- ⚠️ S1: the app crashed while this scenario was running, but no step observed it: /x.ips"), md)
        XCTAssertEqual(md.components(separatedBy: "⚠️").count - 1, 1, md)
        XCTAssertTrue(md.contains("## Failures (1)") || md.contains("## Failures (0)"), md)
        let encoded = try JSONEncoder().encode(lost)
        XCTAssertEqual(try JSONDecoder().decode(ScenarioRunRecord.self, from: encoded).appLossNotices, lost.appLossNotices)
        XCTAssertFalse(String(decoding: try JSONEncoder().encode(record("S3", passed: true)), as: UTF8.self).contains("appLossNotices"),
                       "見つからなかった回はキーごと省略")
    }

    func testStandInScenariosAreCountedInOneLine() throws {
        var stubbed = record("S1", passed: true)
        stubbed.stubUsage = StubUsage(stubs: 1, fakes: [], stubReplies: 1, fakeReplies: 0, realReplies: 0)
        var faked = record("S2", passed: true)
        faked.stubUsage = StubUsage(stubs: 0, fakes: ["Shop"], stubReplies: 0, fakeReplies: 1, realReplies: 0)
        let records = [stubbed, faked, record("S3", passed: true)]
        let md = render(records)
        XCTAssertTrue(md.contains("- Server stand-ins: 2 of 3 scenarios used [STUB]/[FAKE]: S1, S2\n"), md)
        XCTAssertTrue(render(records, language: .japanese).contains("- サーバーの代役: 3本中2本が [STUB]/[FAKE] を使用: S1, S2\n"))
        XCTAssertEqual(StandInScenarios.summaryLine(records: records),
                       "Server stand-ins: 2 of 3 scenarios used [STUB]/[FAKE]: S1, S2")
        XCTAssertFalse(render([record("S3", passed: true)]).contains("stand-in"))
        XCTAssertNil(StandInScenarios.summaryLine(records: [record("S3", passed: true)]))
    }

    func testStubUsageIsWrittenToTheRecordFromTheFinishedEvent() throws {
        let usage = StubUsage(stubs: 1, fakes: ["Shop"], stubReplies: 3, fakeReplies: 5, realReplies: 12)
        var event = ScenarioEvent(kind: "scenarioFinished")
        event.passed = true
        event.stubUsage = usage
        var builder = ScenarioRecordBuilder(scenarioID: "S1", variant: nil, platform: "ios", title: nil, worker: nil,
                                            mode: nil)
        builder.consume(event)
        let built = builder.build(passed: true, timedOut: false, startedAt: Date(), durationMs: 1, packageRoot: nil)
        let data = try JSONEncoder().encode(built)
        XCTAssertEqual(try JSONDecoder().decode(ScenarioRunRecord.self, from: data).stubUsage, usage)
        XCTAssertFalse(String(decoding: try JSONEncoder().encode(record("S3", passed: true)), as: UTF8.self)
            .contains("stubUsage"))
    }

    func testMissingFieldsStayEmptyAndFactsOnlyFill() {
        let md = render([record("S2", passed: false, errorLogs: ["boom\nmore"], timedOut: true)])
        XCTAssertTrue(md.contains("| S2 | w1 |  |  | boom / timed out | (no report) |"), md)
    }

    func testPipeAndNewlineAreEscapedInCells() {
        let step = FailedStepRecord(index: 1, description: "a|b", command: "x|y", detail: "a|b <c> [d]\nz")
        let md = render([record("S|2", passed: false, title: "t|u", failed: [step])])
        XCTAssertTrue(md.contains("S\\|2 — t\\|u"), md)
        XCTAssertTrue(md.contains("a\\|b \\<c\\> \\[d\\]"), md)
        XCTAssertFalse(md.contains("\nz"))
    }

    func testLongFailureIsTruncated() {
        let long = String(repeating: "a", count: 300)
        let md = render([record("S2", passed: false, failed: [FailedStepRecord(index: 1, description: "d", detail: long)])])
        XCTAssertTrue(md.contains(String(repeating: "a", count: 200) + "…"))
        XCTAssertFalse(md.contains(String(repeating: "a", count: 201)))
    }

    func testLinksAreRelativeToSummaryFolder() {
        let other = "/tmp/fleetest-summary-test/other/scenario-y.md"
        let md = render([record("S1", passed: true, report: other)])
        XCTAssertTrue(md.contains("(../other/scenario-y.md)"), md)
    }

    func testMissingReportIsMarked() {
        XCTAssertTrue(render([record("S1", passed: true, report: "/x/scenario-a.md")], exists: false).contains("(no report)"))
        XCTAssertTrue(render([record("S1", passed: true)], language: .japanese).contains("(レポートなし)"))
    }

    /// ツールが合成した記録(クラス名を差し込んだ英語の定型文)は言語の材料にしない。見分けは skipKind
    func testToolComposedRecordsDoNotSwitchTheLanguage() {
        for kind in [ScenarioSkipKind.noWorker, .interrupted, .earlierTestFailed, .earlierSetupFailed] {
            let composed = record("S1", passed: false,
                                  failed: [FailedStepRecord(index: 0, description: "beforeAll of 前処理A failed earlier in this run")],
                                  skipKind: kind)
            XCTAssertEqual(RunSummaryReport.language(records: [composed]), .english, "\(kind)")
        }
        let notComposed = record("S2", passed: false, failed: [FailedStepRecord(index: 0, description: "前処理A")])
        XCTAssertEqual(RunSummaryReport.language(records: [notComposed]), .japanese)
    }

    func testLanguageFollowsJapaneseInAnyMaterial() {
        XCTAssertEqual(RunSummaryReport.language(records: [record("S1", passed: true, title: "login")]), .english)
        // 題名は数えない(シナリオのレポートの ReportLanguage.of と同じ材料)
        XCTAssertEqual(RunSummaryReport.language(records: [record("S1", passed: true, title: "ログイン")]), .english)
        let japaneseComment = record("S2", passed: false, failed: [FailedStepRecord(index: 1, description: "tap(\"#ok\")",
                                                                                    comment: "ログインする")])
        XCTAssertEqual(RunSummaryReport.language(records: [japaneseComment]), .japanese)
        let japaneseLabel = record("S3", passed: false, failed: [FailedStepRecord(index: 1, description: "tap(\"ログイン\")")])
        XCTAssertEqual(RunSummaryReport.language(records: [japaneseLabel]), .japanese)
        XCTAssertTrue(render([record("S1", passed: true)], language: .japanese).contains("# run の要約"))
        XCTAssertTrue(render([record("S1", passed: true)]).contains("# Run summary"))
    }

    func testSkippedAndSupersededSectionsAndWarnings() {
        let modes = [WorkerModeRecord(worker: "w1", requested: "inapp-boost", effective: "xcuitest", reason: "r")]
        let md = render([record("S3", passed: true, skipKind: .notApplicable)],
                        superseded: [record("S4", passed: false)],
                        meta: meta(interrupted: true, workerModes: modes))
        XCTAssertTrue(md.contains("## Not applicable (1)"))
        XCTAssertTrue(md.contains("## Superseded records (1)"))
        XCTAssertTrue(md.contains("The run was interrupted."))
        XCTAssertTrue(md.contains("although inapp-boost was requested"))
        XCTAssertTrue(md.contains("1m 05s"))
    }

    /// デバイスなし・中断で未開始は失敗に数える(run.json の `failed` と同じ)= 失敗の表に種類つきで並び、見出しの件数と表が食い違わない
    func testNoDeviceAndInterruptedRecordsAreListedAsFailures() {
        let noDevice = record("S5", passed: false, skipKind: .noWorker)
        let interrupted = record("S6", passed: false, skipKind: .interrupted)
        let md = render([noDevice, interrupted, record("S7", passed: true, skipKind: .notApplicable)])
        XCTAssertTrue(md.contains("## Failures (2)"), md)
        XCTAssertTrue(md.contains("no device"), md)
        XCTAssertTrue(md.contains("interrupted before start"), md)
        XCTAssertFalse(md.contains("have no scenario record"), md)
        XCTAssertTrue(md.contains("## Not applicable (1)"), md)
    }

    func testFileNameUsesLocalStartAndRunIDTail() {
        XCTAssertEqual(RunSummaryReport.fileName(runID: "20260101-000000Z-0a1b2c3d",
                                                 startedAt: "2026-01-01T00:00:00Z", timeZone: utc),
                       "run-20260101-000000-0a1b2c3d.md")
        XCTAssertEqual(RunSummaryReport.fileName(runID: "20260101-000000Z-0a1b2c3d",
                                                 startedAt: "2026-01-01T00:00:00Z",
                                                 timeZone: TimeZone(identifier: "Asia/Tokyo")!),
                       "run-20260101-090000-0a1b2c3d.md")
    }

    func testDirectoryIsTheCommonReportFolderElseFallback() {
        let a = record("A", passed: true, report: "/r1/scenario-a.md")
        let b = record("B", passed: true, report: "/r1/scenario-b.md")
        let c = record("C", passed: true, report: "/r2/scenario-c.md")
        let fallback = URL(fileURLWithPath: "/fb", isDirectory: true)
        XCTAssertEqual(RunSummaryReport.reportDirectory(records: [a, b], packageRoot: nil, fallback: fallback).path, "/r1")
        XCTAssertEqual(RunSummaryReport.reportDirectory(records: [a, c], packageRoot: nil, fallback: fallback).path, "/fb")
        XCTAssertEqual(RunSummaryReport.reportDirectory(records: [], packageRoot: nil, fallback: fallback).path, "/fb")
    }

    func testJapaneseTextDetection() {
        XCTAssertTrue(JapaneseText.isPresent(in: "ログイン"))
        XCTAssertTrue(JapaneseText.isPresent(in: "画面"))
        XCTAssertFalse(JapaneseText.isPresent(in: "login #id"))
    }

    // MARK: - finish

    func testFinishWritesSummaryAndRecordsItsPathInRunJSON() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("fleetest-summary-recorder-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let recorder = RunRecorder.begin(project: TestProject(name: "P", rootURL: root), profile: "p",
                                         trigger: "test", captureHostMetrics: false)
        recorder.record(record("S1", passed: false, failed: [FailedStepRecord(index: 1, description: "d", detail: "boom")]))
        recorder.finish(total: 1, passed: 0, failed: 1, performanceMode: false, effectiveSettings: settings,
                        setOverrides: nil, servicesWarnings: [], responseMeasurement: nil)
        let url = try XCTUnwrap(recorder.summaryURL)
        XCTAssertTrue(url.lastPathComponent.hasPrefix("run-"))
        XCTAssertEqual(url.deletingLastPathComponent().standardizedFileURL.path,
                       root.appendingPathComponent("reports").standardizedFileURL.path)
        XCTAssertTrue(try String(contentsOf: url, encoding: .utf8).contains("boom"))
        let meta = try XCTUnwrap(RunResultsStore.meta(runDir: recorder.runDir))
        XCTAssertNotNil(meta.finishedAt)
        XCTAssertTrue(try XCTUnwrap(meta.summaryPath).hasSuffix(url.lastPathComponent))
    }

    /// 記録が1本も無い run(供給の失敗)の要約は `--report-dir` の置き場へ(リモートの子は隔離先を `--report-dir` で受ける)
    func testRunWithoutRecordsWritesSummaryToTheReportDirOverride() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("fleetest-summary-override-\(UUID().uuidString)")
        let override = root.appendingPathComponent("dispatch-reports")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let recorder = RunRecorder.begin(project: TestProject(name: "P", rootURL: root), profile: "p",
                                         trigger: "test", captureHostMetrics: false, reportDirOverride: override)
        recorder.finish(total: 1, passed: 0, failed: 1, performanceMode: false, effectiveSettings: settings,
                        setOverrides: nil, servicesWarnings: [], responseMeasurement: nil, abortReason: "supply failed")
        let url = try XCTUnwrap(recorder.summaryURL)
        XCTAssertEqual(url.deletingLastPathComponent().standardizedFileURL.path, override.standardizedFileURL.path)
    }
}
