// シナリオの合間の準備(prepareBeforeScenario)の順序をソース走査で固定する。子プロセスを起こさずに
// RunOrchestrator のループを回す口が無い(ScenarioHost.run が実プロセスを起こす)ので、動作ではなく構造で見る。
// 動作は inapp-boost のデバイス実行で、合間(前のシナリオの終了 → 次の子の起動)の短縮として確かめる

import XCTest

final class PrepareBeforeScenarioWiringTests: XCTestCase {

    private func source() throws -> String {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        return try String(contentsOf: root.appendingPathComponent("Sources/FTCore/RunOrchestrator.swift"), encoding: .utf8)
    }

    /// 準備の完了(または最初のシナリオの同期呼び出し)が clearResidualSystemAlert より前
    func testPreparationCompletesBeforeClearingAlert() throws {
        let text = try source()
        let loop = try XCTUnwrap(text.range(of: "let item = await nextItem(worker, queue: queue)"))
        let wait = try XCTUnwrap(text.range(of: "let prepareNotice: String? = if let prepared { await prepared.value } else { await prepareBeforeScenario?(worker) ?? nil }",
                                            range: loop.upperBound..<text.endIndex))
        let clear = try XCTUnwrap(text.range(of: "await clearResidualSystemAlert?(worker)", range: loop.upperBound..<text.endIndex))
        XCTAssertLessThan(wait.lowerBound, clear.lowerBound)
    }

    /// 次の準備は runOne が返った後・checkLaneDisplay の呼び出しより前に始める(並走させる)
    func testPreparationStartsAfterScenarioAndBeforeDisplayCheck() throws {
        let text = try source()
        let loop = try XCTUnwrap(text.range(of: "let item = await nextItem(worker, queue: queue)"))
        let rest = loop.upperBound..<text.endIndex
        let runOne = try XCTUnwrap(text.range(of: "await ScenarioRunner.runOne(", range: rest))
        let start = try XCTUnwrap(text.range(of: "pending.withLock { $0 = Task { await prepare(worker) } }", range: rest))
        let check = try XCTUnwrap(text.range(of: "await checkLaneDisplay(", range: rest))
        XCTAssertLessThan(runOne.lowerBound, start.lowerBound)
        XCTAssertLessThan(start.lowerBound, check.lowerBound)
        let guardLine = try XCTUnwrap(text.range(of: "if outcome != .frozen, let prepare = prepareBeforeScenario,", range: rest))
        XCTAssertLessThan(guardLine.lowerBound, start.lowerBound)
    }

    /// 全ての出口は runWorker の1箇所を通り、裏の準備の完了を待ってから返す。runWorkerLoop の中に await の出口を散らさない
    func testEveryExitAwaitsPendingPreparationInWrapper() throws {
        let text = try source()
        let wrapper = try XCTUnwrap(text.range(of: "private func runWorker(_ worker: RunWorker, queue: ScenarioQueue, revived: Bool) async -> WorkerExit {"))
        let body = String(text[wrapper.upperBound...].prefix(500))
        XCTAssertTrue(body.contains("await runWorkerLoop(worker, queue: queue, revived: revived, pending: pending)"))
        let awaitIdx = try XCTUnwrap(body.range(of: "await task.value"))
        let returnIdx = try XCTUnwrap(body.range(of: "return exit"))
        XCTAssertLessThan(awaitIdx.lowerBound, returnIdx.lowerBound)
        XCTAssertEqual(text.components(separatedBy: "runWorkerLoop(").count - 1, 2, "ループの呼び手はラッパーだけ")
    }

    /// init に既定値を置かない
    func testInitParameterHasNoDefault() throws {
        let text = try source()
        XCTAssertTrue(text.contains("prepareBeforeScenario: (@Sendable (RunWorker) async -> String?)?,"))
        XCTAssertFalse(text.contains("prepareBeforeScenario: (@Sendable (RunWorker) async -> String?)? = nil"))
    }

    /// 準備の警告(上限切れ等)はそのシナリオのログへ出す(捨てると「尽きたときの発話」が消える)
    func testPreparationNoticeReachesScenarioLog() throws {
        let text = try source()
        XCTAssertTrue(text.contains("hostNotices: [prepareNotice, residualAlertNotice, positionNotice].compactMap { $0 },"))
    }

    /// ランナーを起動し直した回は、それより前に終わったかもしれない裏の準備を捨てる(次のシナリオの前に同期で撃ち直す)
    func testRunnerRestartDiscardsPendingPreparation() throws {
        let text = try source()
        let restarted = try XCTUnwrap(text.range(of: "case .restarted:"))
        let anomaly = try XCTUnwrap(text.range(of: "recovery: .runnerRestart", range: restarted.upperBound..<text.endIndex))
        let body = text[restarted.upperBound..<anomaly.lowerBound]
        XCTAssertTrue(body.contains("await discardPendingPreparation(pending, worker: worker)"))
    }

    /// 凍結の確認が home を押して SUT を戻した回も、裏の準備を捨てて撃ち直す(画面と前面のアプリを動かしたため)
    func testNudgedDisplayCheckDiscardsPendingPreparation() throws {
        let text = try source()
        XCTAssertTrue(text.contains("case .nudged: await discardPendingPreparation(pending, worker: worker)"))
        let helper = try XCTUnwrap(text.range(of: "private static func takePending("))
        let end = try XCTUnwrap(text.range(of: "\n    }", range: helper.upperBound..<text.endIndex))
        XCTAssertTrue(text[helper.upperBound..<end.lowerBound].contains("defer { t = nil }"), "捨てずに残すと次のシナリオが撃ち直さない")
    }
}
