import XCTest
@testable import FTCore

final class DisplayFreezeDetectorTests: XCTestCase {

    func testDigestIsStableAndDistinguishesBytes() {
        let a = Data("frame-a".utf8)
        XCTAssertEqual(DisplayFreezeDetector.digest(a), DisplayFreezeDetector.digest(Data("frame-a".utf8)))
        XCTAssertNotEqual(DisplayFreezeDetector.digest(a), DisplayFreezeDetector.digest(Data("frame-b".utf8)))
        XCTAssertEqual(DisplayFreezeDetector.digest(a).count, 64)
    }

    func testNoPreviousSampleIsNotSuspect() {
        let current = DisplayFreezeDetector.Sample(digest: "x", at: 1000)
        XCTAssertEqual(DisplayFreezeDetector.judge(previous: nil, current: current), .none)
    }

    func testDifferentFrameIsNotSuspectEvenAfterALongSpan() {
        let previous = DisplayFreezeDetector.Sample(digest: "x", at: 0)
        let current = DisplayFreezeDetector.Sample(digest: "y", at: 10_000)
        XCTAssertEqual(DisplayFreezeDetector.judge(previous: previous, current: current), .none)
    }

    func testSameFrameWithinTheMinimumSpanIsNotSuspect() {
        let previous = DisplayFreezeDetector.Sample(digest: "x", at: 100)
        let current = DisplayFreezeDetector.Sample(digest: "x", at: 100 + DisplayFreezeDetector.minSpanSeconds - 0.001)
        XCTAssertEqual(DisplayFreezeDetector.judge(previous: previous, current: current), .none)
    }

    func testSameFrameAtOrBeyondTheMinimumSpanIsSuspect() {
        let previous = DisplayFreezeDetector.Sample(digest: "x", at: 100)
        let atBoundary = DisplayFreezeDetector.Sample(digest: "x", at: 100 + DisplayFreezeDetector.minSpanSeconds)
        XCTAssertEqual(DisplayFreezeDetector.judge(previous: previous, current: atBoundary),
                       .suspect(spanSeconds: DisplayFreezeDetector.minSpanSeconds))
        let later = DisplayFreezeDetector.Sample(digest: "x", at: 100 + 500)
        XCTAssertEqual(DisplayFreezeDetector.judge(previous: previous, current: later), .suspect(spanSeconds: 500))
    }

    /// 既定値をリテラルで固定する(ステータスバーの時計が 1 分に 1 回変わる、が根拠)
    func testMinimumSpanIsPinnedToOneMinute() {
        XCTAssertEqual(DisplayFreezeDetector.minSpanSeconds, 60)
    }

    func testInjectedKeysAreParsedFromTheEnvironment() {
        XCTAssertEqual(DisplayFreezeDetector.injectedKeys(environment: [:]), [])
        XCTAssertEqual(DisplayFreezeDetector.injectedKeys(
            environment: [DisplayFreezeDetector.frozenFrameInjectionKey: "emulator-5554, ABC , ,"]),
            ["emulator-5554", "ABC"])
    }
}

/// 境目の表示の確認の、RunOrchestrator 側の純粋な部品(終了イベントの書き換え・前面へ戻すアプリの解決)
final class LaneDisplayCheckOrchestratorPartsTests: XCTestCase {

    private let url = URL(fileURLWithPath: "/tmp/Foo.swift")

    func testFailedFinishTurnsAPassIntoAFailureAndKeepsTheOtherFields() {
        let passed = RunEvent.flowFinished(worker: "w", flowURL: url, passed: true,
                                           reportURL: URL(fileURLWithPath: "/tmp/r.md"), fm: nil, appCrash: nil,
                                           notApplicableReason: nil)
        guard case .flowFinished(let worker, let flowURL, let ok, let report, _, _, let na, let discarded, _) =
                RunOrchestrator.failedFinish(passed, discardReason: "a blank screen") else { return XCTFail("not a flowFinished") }
        XCTAssertFalse(ok)
        XCTAssertEqual(worker, "w")
        XCTAssertEqual(flowURL, url)
        XCTAssertEqual(report?.lastPathComponent, "r.md")
        XCTAssertNil(na)
        XCTAssertEqual(discarded, "a blank screen")
    }

    func testFailedFinishKeepsStubUsage() {
        let usage = StubUsage(stubs: 1, fakes: [], stubReplies: 1, fakeReplies: 0, realReplies: 0)
        let passed = RunEvent.flowFinished(worker: "w", flowURL: url, passed: true, reportURL: nil, fm: nil,
                                           notApplicableReason: nil, stubUsage: usage)
        guard case .flowFinished(_, _, _, _, _, _, _, _, let kept) =
                RunOrchestrator.failedFinish(passed, discardReason: "a blank screen") else { return XCTFail("not a flowFinished") }
        XCTAssertEqual(kept, usage)
    }

    /// 赤で終わった回の結果は子の赤のまま(捨てた理由を出すのは「緑だったのに」の回だけ)
    func testFailedFinishDoesNotCallARedRunDiscarded() {
        let failed = RunEvent.flowFinished(worker: "w", flowURL: url, passed: false, reportURL: nil, fm: nil,
                                           appCrash: nil, notApplicableReason: nil)
        guard case .flowFinished(_, _, _, _, _, _, _, let discarded, _) =
                RunOrchestrator.failedFinish(failed, discardReason: "a blank screen") else { return XCTFail("not a flowFinished") }
        XCTAssertNil(discarded)
    }

    func testDiscardedNoticeGoesRightAfterTheHeaderListAndKeepsTheResultLine() {
        let report = "# Scenario run report\n- Result: ✅ passed\n- Ended: t\n- Elapsed: 1.00s\n## scene 1\n"
        let lines = ScenarioReportNotice.withDiscardedNotice(report, reason: "a blank screen")
            .components(separatedBy: "\n")
        XCTAssertTrue(lines.contains("- Result: ✅ passed"))
        let last = lines.firstIndex(of: "- Elapsed: 1.00s")!
        XCTAssertEqual(lines[last + 1], "", "\(lines)")
        XCTAssertTrue(lines[last + 2].hasPrefix("> ⚠️ This result was discarded: a blank screen"), "\(lines)")
        XCTAssertEqual(lines[last + 3], "## scene 1")
    }

    func testDiscardedNoticeFollowsTheReportLanguage() {
        let report = "# シナリオの実行レポート\n- 結果: ✅ 成功\n- 終了: t\n## scene 1\n"
        let lines = ScenarioReportNotice.withDiscardedNotice(report, reason: "a blank screen").components(separatedBy: "\n")
        XCTAssertTrue(lines[4].hasPrefix("> ⚠️ この結果は捨てました"), "\(lines)")
    }

    func testDiscardedNoticeLeavesAReportWithoutTheHeaderAlone() {
        XCTAssertEqual(ScenarioReportNotice.withDiscardedNotice("no header", reason: "x"), "no header")
    }

    /// 親が開始前にしたこと(残ったアラートを閉じた等)はレポートの冒頭の並びの直後へ入る。書式の違うファイルは触らない
    func testHostNoticesGoRightAfterTheHeaderList() {
        let report = "# Scenario run report\n- Result: ✅ passed\n- Elapsed: 1.00s\n## scene 1\n"
        let lines = ScenarioReportNotice.withHostNotices(report, notices: ["🧹 pressed “許可しない”"]).components(separatedBy: "\n")
        let last = lines.firstIndex(of: "- Elapsed: 1.00s")!
        XCTAssertEqual(lines[last + 1], "")
        XCTAssertEqual(lines[last + 2], "> 🧹 pressed “許可しない”")
        XCTAssertEqual(lines[last + 3], "## scene 1")
        XCTAssertEqual(ScenarioReportNotice.withHostNotices("no header", notices: ["x"]), "no header")
    }

    func testFailedFinishLeavesANotApplicableDeclarationAlone() {
        let skipped = RunEvent.flowFinished(worker: "w", flowURL: url, passed: true, reportURL: nil, fm: nil,
                                            appCrash: nil, notApplicableReason: "android only")
        guard case .flowFinished(_, _, let ok, _, _, _, let na, _, _) = RunOrchestrator.failedFinish(skipped, discardReason: "a blank screen")
        else { return XCTFail("not a flowFinished") }
        XCTAssertTrue(ok)
        XCTAssertEqual(na, "android only")
    }

    /// 前面へ戻すのは実行プロファイルのアプリ。決まらなければ戻さない
    func testRestoreAppFollowsTheRunProfile() {
        XCTAssertEqual(RunOrchestrator.restoreAppID(fromProfile: "com.a", scenarioID: "X.S1"), "com.a")
        XCTAssertNil(RunOrchestrator.restoreAppID(fromProfile: nil, scenarioID: "X.S1"))
    }
}

