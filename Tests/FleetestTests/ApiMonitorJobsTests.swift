// monitorRuns.jobs(DS-18)の変換・中継・配線の検証。
// 守るもの: ①死んだ pid の running は canceled として出す(生きていれば running のまま・pid 無しは触らない)
// ②並びは startedAt → jobID で固定 ③mine は issuer 一致のときだけ(nil は false)
// ④中継は machines の "local" だけをその機械名へ書き換える ⑤run / api run の両経路が RunExitGuard の jobRun を渡す
// ⑥複数対象の run はジョブの行を受け持つ ⑦リモートの run は FT_JOB_ID と FT_JOB_MARKED=1 を一緒に運ぶ

import XCTest
import FTCore
import FTRemote
import FTTestSupport
@testable import fleetest

final class ApiMonitorJobsTests: XCTestCase {
    private let now = ISO8601DateFormatter().date(from: "2026-11-18T10:10:00Z")!

    private func record(_ id: String, startedAt: String = "2026-11-18T10:00:00Z", issuer: String? = "me",
                        runs: [JobRunEntry]) -> JobProgressRecord {
        JobProgressRecord(jobID: id, title: "t", issuer: issuer, ownerPid: 1, startedAt: startedAt, runs: runs)
    }

    func testRunningRunWithDeadPidIsShownCanceled() {
        let runs = [JobRunEntry(project: "A", profile: "p", state: .running, pid: 10),
                    JobRunEntry(project: "B", profile: "p", state: .running, pid: 11),
                    JobRunEntry(project: "C", profile: "p", state: .running, machines: ["local"]),
                    JobRunEntry(project: "D", profile: "p", state: .passed)]
        let out = ApiMonitorCommand.monitorJobs(records: [record("j", runs: runs)], now: now, myIssuer: "me",
                                                isAlive: { $0 == 11 })
        XCTAssertEqual(out[0].runs.map(\.state), ["canceled", "running", "running", "passed"])
        XCTAssertEqual(out[0].elapsedSeconds, 600)
    }

    /// 変化の判定に使う「死んだ実行中の行の pid」。台帳が変わらないまま run が死んでも1行出し直すため
    func testOrphanedJobPidsAreOnlyDeadRunningRows() {
        let runs = [JobRunEntry(project: "A", profile: "p", state: .running, pid: 10),
                    JobRunEntry(project: "B", profile: "p", state: .running, pid: 11),
                    JobRunEntry(project: "C", profile: "p", state: .running),
                    JobRunEntry(project: "D", profile: "p", state: .passed, pid: 12)]
        XCTAssertEqual(ApiMonitorCommand.orphanedJobPids(records: [record("j", runs: runs)], isAlive: { $0 == 11 }), [10])
    }

    /// 監視の周期が死んだ pid の集合の変化でも出し直すこと(記録の比較だけに戻すと、死んだ run が実行中のまま見え続ける)
    func testMonitorLoopEmitsWhenOrphanedPidsChange() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let source = try String(contentsOf: root.appendingPathComponent("Sources/fleetest/ApiMonitorCommand.swift"), encoding: .utf8)
        XCTAssertTrue(source.contains("|| orphanedJobPids != lastOrphanedJobPids"))
    }

    /// 台帳の本数の2欄をそのまま運ぶ(nil は nil のまま = 未確定・不明)
    func testScenarioCountsAreCarriedFromTheLedger() {
        let runs = [JobRunEntry(project: "A", profile: "p", state: .passed, scenarios: 8, scenariosDone: 7),
                    JobRunEntry(project: "B", profile: "p", state: .pending)]
        let out = ApiMonitorCommand.monitorJobs(records: [record("j", runs: runs)], now: now, myIssuer: "me",
                                                isAlive: { _ in true })
        XCTAssertEqual(out[0].runs.map(\.scenarios), [8, nil])
        XCTAssertEqual(out[0].runs.map(\.scenariosDone), [7, nil])
    }

    func testOrderingAndMine() {
        let a = record("b", startedAt: "2026-11-18T10:00:00Z", runs: [])
        let b = record("a", startedAt: "2026-11-18T10:00:00Z", issuer: nil, runs: [])
        let c = record("c", startedAt: "2026-11-18T09:00:00Z", issuer: "other", runs: [])
        let out = ApiMonitorCommand.monitorJobs(records: [a, b, c], now: now, myIssuer: "me", isAlive: { _ in true })
        XCTAssertEqual(out.map(\.jobID), ["c", "a", "b"])
        XCTAssertEqual(out.map(\.mine), [false, false, true])
    }

    func testFanoutRewritesOnlyLocalMachineNames() {
        let job = ApiMonitorJob(jobID: "j", title: "t", issuer: nil, mine: false, elapsedSeconds: 0, runs: [
            ApiMonitorJobRun(project: "A", profile: "p", state: "running", machines: ["local", "M3"])],
            preparing: [ApiMonitorJobPreparing(machine: "local", stage: "checkingRunner", project: "A", profile: "p"),
                        ApiMonitorJobPreparing(machine: "M3", stage: "startingRun", project: "A", profile: "p")])
        let out = RemoteMonitorFanout.machineStamped(jobs: [job], machine: "M1Ultra")
        XCTAssertEqual(out[0].runs[0].machines, ["M1Ultra", "M3"])
        XCTAssertEqual(out[0].preparing.map(\.machine), ["M1Ultra", "M3"], "準備中の機械名の local もその機械名へ書き換える")
    }

    /// 準備中の段階は機械名順で、台帳の値をそのまま運ぶ。無ければ空配列
    func testPreparingIsEmittedSortedByMachine() {
        var r = record("j", runs: [])
        r.preparing = ["M2": JobPreparingActivity(stage: .sendingScenarios, project: "A", profile: "p"),
                       "M1": JobPreparingActivity(stage: .collectingResults, project: "B", profile: "q")]
        let out = ApiMonitorCommand.monitorJobs(records: [r, record("k", runs: [])], now: now, myIssuer: "me",
                                                isAlive: { _ in true })
        XCTAssertEqual(out[0].preparing, [
            ApiMonitorJobPreparing(machine: "M1", stage: "collectingResults", project: "B", profile: "q"),
            ApiMonitorJobPreparing(machine: "M2", stage: "sendingScenarios", project: "A", profile: "p")])
        XCTAssertEqual(out[1].preparing, [])
    }

    func testFanoutIngestStampsJobsInRelayedMonitorRunsLine() throws {
        let relayed = LockedValue<[String]>([])
        let fanout = RemoteMonitorFanout(machines: ["M1Ultra"], project: "P", profile: nil, interval: 2, maxWidth: 960,
                                         log: { _ in }, relayLine: { line in relayed.withLock { $0.append(line) } })
        let event = ApiMonitorRunsEvent(runs: [], services: [], jobs: [
            ApiMonitorJob(jobID: "j", title: "t", issuer: nil, mine: false, elapsedSeconds: 0, runs: [
                ApiMonitorJobRun(project: "A", profile: "p", state: "running", machines: ["local"])],
                preparing: [ApiMonitorJobPreparing(machine: "local", stage: "startingRun", project: "A", profile: "p")])])
        fanout.ingest(line: String(data: try JSONEncoder().encode(event), encoding: .utf8)!, machine: "M1Ultra")
        let out = try XCTUnwrap(relayed.withLock { $0.first })
        let decoded = try JSONDecoder().decode(ApiMonitorRunsEvent.self, from: Data(out.utf8))
        XCTAssertEqual(decoded.jobs[0].runs[0].machines, ["M1Ultra"])
        XCTAssertEqual(decoded.jobs[0].preparing[0].machine, "M1Ultra")
        XCTAssertEqual(decoded.machine, "M1Ultra")
    }

    // MARK: 配線(ソース走査)

    private static func code(_ path: String) throws -> String {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        return try path == "Sources/FTCore/RunOrchestrator.swift"
            ? SplitSource.read(path, root: root)
            : String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)
    }

    func testBothRunPathsPassJobRunToTheExitGuard() throws {
        for path in ["Sources/fleetest/Fleetest.swift", "Sources/fleetest/ApiRunCommand.swift"] {
            let text = try Self.code(path)
            XCTAssertTrue(text.contains("RunExitGuard.run(log:") && text.contains("jobRun: jobRunTarget"),
                          "\(path): RunExitGuard.run に jobRun を渡していない(この経路の run はジョブの行を受け持たない)")
            XCTAssertTrue(text.contains("dryRun ? nil"), "\(path): dry-run は受け持たない")
        }
        let guardText = try Self.code("Sources/fleetest/RunExitGuard.swift")
        XCTAssertTrue(guardText.contains("JobMembership.claim("))
        XCTAssertGreaterThanOrEqual(guardText.components(separatedBy: "JobMembership.finish(exitCode:").count - 1, 2,
                                    "正常終了と例外の両方の出口で finish する")
    }

    /// シナリオの本数をジョブの行へ書く呼び場所(抜けるとその経路の行は「未確定」のまま = 緑のまま映らない)。
    /// 全体の本数と終えた本数の両方を、経路ごとに固定する
    func testScenarioCountsAreWrittenOnEveryClaimingPath() throws {
        let both: [(path: String, why: String)] = [
            ("Sources/fleetest/ApiRunMachineFanout.swift", "api run の機械分担"),
            ("Sources/fleetest/DeviceMachineRunner.swift", "run の機械分担(done は記録から)"),
            ("Sources/FTCore/RunOrchestrator.swift", "run / api run の単機・並列"),
        ]
        for (path, why) in both {
            let text = try Self.code(path)
            XCTAssertTrue(text.contains("JobMembership.noteScenarioTotal("), "\(why): 全体の本数を書いていない(\(path))")
            XCTAssertTrue(text.contains("JobMembership.noteScenariosDone("), "\(why): 終えた本数を書いていない(\(path))")
        }
        // api run の単機の書き手は RunOrchestrator だけ(ApiRunCommand の runFinished の skipped は対象外を足すが runStarted の total は含めない =
        // 両方が書くと終えた本数が全体を超える)
        let apiRun = try Self.code("Sources/fleetest/ApiRunCommand.swift")
        XCTAssertFalse(apiRun.contains("JobMembership.noteScenarioTotal(") || apiRun.contains("JobMembership.noteScenariosDone("))
        let fleetest = try Self.code("Sources/fleetest/Fleetest.swift")
        XCTAssertTrue(fleetest.contains("JobMembership.noteScenarioTotal(items.count)"), "プロファイル無しの run")
        XCTAssertTrue(fleetest.contains("JobMembership.noteScenariosDone(items.count)"), "プロファイル無しの逐次経路")
        let observer = try Self.code("Sources/fleetest/ApiRunCommand.swift")
        XCTAssertTrue(observer.contains("dispatcher.runLineObserver = RunLineCounts.observer"), "api run --runner")
        let multi = try Self.code("Sources/fleetest/MultiTargetRunner.swift")
        XCTAssertTrue(multi.contains("job?.noteTotal(") && multi.contains("job?.noteDone("), "複数対象")
        // 子の total は全体ではない: 機械分担の子の経路(ApiRunMachineFanout の中継)に観測口を付けない
        XCTAssertFalse(try Self.code("Sources/fleetest/ApiRunMachineFanout.swift").contains("runLineObserver"))
    }

    func testRunLineCountsParsesOnlyRunStartedAndFinished() {
        XCTAssertEqual(RunLineCounts.parse(#"{"kind":"runStarted","total":12}"#), .total(12))
        XCTAssertEqual(RunLineCounts.parse(#"{"kind":"runFinished","passed":5,"failed":1,"skipped":2}"#), .done(8))
        XCTAssertNil(RunLineCounts.parse(#"{"kind":"runFinished","passed":5,"failed":1}"#), "欠けた欄は推測で埋めない")
        XCTAssertNil(RunLineCounts.parse(#"{"kind":"workersReady","total":3}"#))
        XCTAssertNil(RunLineCounts.parse("🚀 Starting"))
    }

    func testMultiTargetRunnerOwnsRowsAndDoesNotClaim() throws {
        let text = try Self.code("Sources/fleetest/MultiTargetRunner.swift")
        XCTAssertTrue(text.contains("MultiTargetJobTracker.begin("))
        XCTAssertTrue(text.contains("job?.closeOut()"))
        XCTAssertTrue(text.contains("state: .skipped"))
        XCTAssertFalse(text.contains("JobMembership.claim("), "複数対象の run は MultiTargetRunner が行を受け持つ")
    }

    func testRemoteRunCommandCarriesJobIDWithMarker() {
        let layout = RemoteLayout(base: "/b", issuer: "me", home: "/h")
        let run = RemoteShell.remoteRunCommand(layout: layout, fleetestArgs: ["run"], streamOwner: nil, jobID: "J-1")
        XCTAssertTrue(run.contains("export FT_JOB_ID='J-1'") || run.contains("export FT_JOB_ID=J-1"))
        XCTAssertTrue(run.contains("export FT_JOB_MARKED=1"), "リモートの run は行を受け持たない")
        let none = RemoteShell.remoteRunCommand(layout: layout, fleetestArgs: ["run"], streamOwner: nil, jobID: nil)
        XCTAssertFalse(none.contains("FT_JOB"))
    }
}
