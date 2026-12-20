// if 文・ifCanSelect の見出しの行(DR-284)の実行時: 枝の本体の行に属するステップが記録されたことで走った枝を決め、
// その枝の最初のステップの直前に `command "branch"` の1行を記録する。表(FTIfChain)を差し込んで recordStep を見る

import XCTest
@testable import FTDSL
import FTCore

private func step(_ core: FTDriveCore, _ line: Int, _ status: StepResult.Status = .passed, command: String = "tap") {
    core.recordStep(description: command, status: status, file: #filePath, line: line, command: command)
}

final class BranchHeadingRuntimeTests: XCTestCase {

    private let base = 4000

    /// 4000: if c1 { 4001, 4002 } / 4004: else if c2 { 4004 }… 行は下の chain() の表のとおり
    private func chain(comment: String? = nil, finalElse: Bool = true, repeatable: Bool = false) -> FTIfChain {
        let b = base
        var branches = [FTIfBranch(condition: "c1", start: b + 1, end: b + 2, hasCommands: true),
                        FTIfBranch(condition: "c2", start: b + 4, end: b + 4, hasCommands: true)]
        if finalElse { branches.append(FTIfBranch(condition: "", start: b + 6, end: b + 6, hasCommands: true)) }
        return FTIfChain(line: b, end: b + 7, scopeStart: b - 5, scopeEnd: b + 50, comment: comment, hasFinalElse: finalElse, branches: branches,
                          repeatable: repeatable)
    }

    private func table(_ chains: [FTIfChain], byLine: [Int: String] = [:], depthByLine: [Int: Int] = [:]) -> FTDescribeCommands {
        FTDescribeCommands(file: #filePath, byLine: byLine, depthByLine: depthByLine,
                           functionSpans: [base - 100: base + 100, base + 200: base + 300], ifChains: chains)
    }

    /// inAction = false: scene の本体(condition / action / expectation の外)で body を呼ぶ
    private func run(_ tables: [FTDescribeCommands], dryRun: Bool = false, inAction: Bool = true,
                     _ body: @escaping (FTDriveCore) -> Void) -> [DSLStepRecord] {
        let core = FTDriveCore(driver: NoDeviceDriver(), platform: "ios", app: "com.example.app",
                               scenarioID: "T.S0010", scenarioTitle: "t",
                               delegate: nil, healingEnabled: false, tunables: RunTunables(), dryRun: dryRun,
                               fingerprintCacheURL: URL(fileURLWithPath: NSTemporaryDirectory())
                                   .appendingPathComponent("ft-branch-\(UUID().uuidString).json"),
                               emit: { _ in })
        core.sharedDescribeCommands = tables
        FTRuntime.bootstrap(core: core, dslThread: Thread.current)
        defer { FTRuntime.tearDown() }
        scenario { scene(1, "s") { if inAction { action { body(core) } } else { body(core) } } }
        return core.finalRecord.scenes.flatMap(\.steps)
    }

    private func rows(_ steps: [DSLStepRecord]) -> [String] {
        steps.map { "\($0.command ?? ""):\($0.comment ?? "-"):\($0.depth)" }
    }

    func testTheFirstBranchStepIsPrecededByAHeadingWithTheConditionSource() {
        let b = base
        let steps = run([table([chain()], depthByLine: [b + 1: 1, b + 2: 1])]) { core in
            step(core, b + 1)
            step(core, b + 2)
        }
        XCTAssertEqual(rows(steps), ["branch:if c1 → true:0", "tap:-:1", "tap:-:1"])
        XCTAssertEqual(steps.first?.status.eventStatus.status, "passed")
        XCTAssertEqual(steps.first?.line, b)
    }

    func testTheCommentAboveTheIfReplacesTheConditionSource() {
        let b = base
        let steps = run([table([chain(comment: "ログイン画面なら")])]) { core in step(core, b + 1) }
        XCTAssertEqual(steps.first?.comment, "ログイン画面なら → true")
    }

    func testElseIfAndElseNameTheirBranch() {
        let b = base
        let plain = run([table([chain()])]) { core in step(core, b + 4) }
        XCTAssertEqual(plain.first?.comment, "if c1 → false / else if c2 → true", "走った枝まで評価した条件を順に並べる")
        let viaElse = run([table([chain()])]) { core in step(core, b + 6) }
        XCTAssertEqual(viaElse.first?.comment, "if c1 → false / else if c2 → false / else")
        let commented = run([table([chain(comment: "説明")])]) { core in step(core, b + 4) }
        XCTAssertEqual(commented.first?.comment, "説明 → false / else if c2 → true", "コメントは最初の if の部分だけを置き換える")
        let commentedElse = run([table([chain(comment: "説明")])]) { core in step(core, b + 6) }
        XCTAssertEqual(commentedElse.first?.comment, "説明 → false / else if c2 → false / else")
    }

    /// else の無い if が偽 = 中のステップが記録されず、if より前のステップの後に if より後ろのステップが来る
    func testAnIfWithoutElseThatWasFalseGetsAHeadingBeforeTheNextStep() {
        let b = base
        let steps = run([table([chain(finalElse: false)])]) { core in
            step(core, b - 2)
            step(core, b + 10)
        }
        XCTAssertEqual(rows(steps), ["tap:-:0", "branch:if c1 → false:0", "tap:-:0"])
        let commented = run([table([chain(comment: "確認画面があれば", finalElse: false)])]) { core in
            step(core, b - 2)
            step(core, b + 10)
        }
        XCTAssertEqual(commented[1].comment, "確認画面があれば → false")
    }

    /// 前のステップが無くても、同じ本体の中で if より後ろのステップが来れば偽と言う(ブロック・節の最初の文の if。途中へは飛び込めない)。
    /// 後ろのステップが囲む本体の外・別の関数なら出さない(その if を通ったとは言えない)
    func testFalseHeadingNeedsALaterStepInTheSameBodyButNoPriorStep() {
        let b = base
        let noPrior = run([table([chain(finalElse: false)])]) { core in step(core, b + 10) }
        XCTAssertEqual(rows(noPrior), ["branch:if c1 → false:0", "tap:-:0"], "節の最初の文の if")
        let outsideScope = run([table([chain(finalElse: false)])]) { core in
            step(core, b - 2)
            step(core, b + 60)
        }
        XCTAssertEqual(rows(outsideScope), ["tap:-:0", "tap:-:0"], "囲む本体(b+50 まで)より後ろのステップは根拠にしない")
        let otherFunction = run([table([chain(finalElse: false)])]) { core in
            step(core, b - 2)
            step(core, b + 250)
        }
        XCTAssertEqual(rows(otherFunction), ["tap:-:0", "tap:-:0"])
    }

    /// scopeEnd = 囲む本体の最後の文の末尾行。次の節のステップがその直後の行(閉じ括弧と同じ行)に来ても、囲む本体の外
    func testAStepRightAfterTheLastStatementOfTheBodyIsOutsideTheScope() {
        let b = base
        let c = FTIfChain(line: b, end: b + 2, scopeStart: b - 5, scopeEnd: b + 2, hasFinalElse: false,
                          branches: [FTIfBranch(condition: "c1", start: b + 1, end: b + 1, hasCommands: true)])
        let steps = run([table([c])]) { core in
            step(core, b - 2)
            step(core, b + 3, command: "exist")
        }
        XCTAssertEqual(rows(steps), ["tap:-:0", "exist:-:0"])
    }

    /// else があるなら偽の検出はしない(どれかの枝が走るので、走った枝の本体にステップが無いだけ)
    func testAnIfWithAnElseNeverGetsAFalseHeading() {
        let b = base
        let steps = run([table([chain()])]) { core in
            step(core, b - 2)
            step(core, b + 10)
        }
        XCTAssertEqual(rows(steps), ["tap:-:0", "tap:-:0"])
    }

    func testAnIfWhoseBranchesHaveNoRecordingCommandIsNotDetectedAsFalse() {
        let b = base
        var branches = chain(finalElse: false).branches
        branches[1] = FTIfBranch(condition: "c2", start: b + 4, end: b + 4, hasCommands: false)
        let chain = FTIfChain(line: b, end: b + 7, scopeStart: b - 5, scopeEnd: b + 50, hasFinalElse: false, branches: branches)
        let steps = run([table([chain])]) { core in
            step(core, b - 2)
            step(core, b + 10)
        }
        XCTAssertEqual(rows(steps), ["tap:-:0", "tap:-:0"], "コマンドの無い枝が走ったのかもしれない = 偽と言わない")
    }

    /// 同じ通過の後ろのステップでは1回だけ言う。ループの次の周(後ろのステップの行が戻った・if より前のステップが来た)はもう一度言う。
    /// 枝に入った通過の後ろのステップでは偽と言わない
    func testFalseHeadingIsSaidOncePerPass() {
        let b = base
        let steps = run([table([chain(finalElse: false, repeatable: true)])]) { core in
            step(core, b + 10)
            step(core, b + 11)  // 同じ通過の続き
            step(core, b + 10)  // 次の周(前のステップ無し)
            step(core, b - 2)   // 次の周の if より前
            step(core, b + 1)   // 枝に入った
            step(core, b + 10)  // 枝に入った通過の後ろ = 偽ではない
            step(core, b + 10)  // 次の周(枝に入らず後ろへ)
        }
        XCTAssertEqual(steps.filter { $0.command == "branch" }.map(\.comment),
                       ["if c1 → false", "if c1 → false", "if c1 → true", "if c1 → false"], "\(rows(steps))")
    }

    func testStaysInTheSameBranchWithoutRepeatingTheHeading() {
        let b = base
        let steps = run([table([chain()])]) { core in
            step(core, b + 1)
            step(core, b + 2)
            step(core, b + 2, command: "textIs")
        }
        XCTAssertEqual(steps.filter { $0.command == "branch" }.count, 1)
    }

    /// ループで同じ枝へ入り直したら入るたびに出す(行が戻った・同じ行の同じコマンドが再び来た・枝の外のステップを挟んだ)
    func testReenteringTheSameBranchInALoopRepeatsTheHeading() {
        let b = base
        let wentBack = run([table([chain()])]) { core in
            for _ in 0..<2 { step(core, b + 1); step(core, b + 2) }
        }
        XCTAssertEqual(wentBack.filter { $0.command == "branch" }.count, 2)
        let sameLine = run([table([chain()])]) { core in
            for _ in 0..<3 { step(core, b + 4) }
        }
        XCTAssertEqual(sameLine.filter { $0.command == "branch" }.count, 3, "枝の本体が1行のループ")
        let chained = run([table([chain()])]) { core in
            step(core, b + 4, command: "select")
            step(core, b + 4, command: "textIs")
        }
        XCTAssertEqual(chained.filter { $0.command == "branch" }.count, 1, "1行につないだ別のコマンドは入り直しでない")
        let outside = run([table([chain()])]) { core in
            step(core, b + 4)
            step(core, b + 20)
            step(core, b + 4)
        }
        XCTAssertEqual(outside.filter { $0.command == "branch" }.count, 2, "同じ関数の中の枝の外のステップを挟んだ")
    }

    func testAStepInAnotherFunctionBetweenDoesNotLeaveTheBranch() {
        let b = base
        let steps = run([table([chain()])]) { core in
            step(core, b + 1)
            step(core, b + 250)  // 呼んだ別の関数(functionSpans の別の関数)の中
            step(core, b + 2)
        }
        XCTAssertEqual(steps.filter { $0.command == "branch" }.count, 1)
    }

    func testTheBranchChangesWhenAnotherBranchRuns() {
        let b = base
        let steps = run([table([chain()])]) { core in
            step(core, b + 1)
            step(core, b + 4)
        }
        XCTAssertEqual(steps.filter { $0.command == "branch" }.map(\.comment), ["if c1 → true", "if c1 → false / else if c2 → true"])
    }

    private func nestedTables() -> FTDescribeCommands {
        let b = base
        let outer = FTIfChain(line: b, end: b + 20, scopeStart: b - 5, scopeEnd: b + 50, hasFinalElse: false,
                              branches: [FTIfBranch(condition: "outer", start: b + 1, end: b + 19, hasCommands: true)])
        let inner = FTIfChain(line: b + 3, end: b + 6, scopeStart: b, scopeEnd: b + 20, hasFinalElse: false,
                              branches: [FTIfBranch(condition: "inner", start: b + 4, end: b + 5, hasCommands: true)])
        return table([outer, inner], depthByLine: [b + 1: 1, b + 3: 1, b + 4: 2, b + 8: 1])
    }

    /// 外の見出しが先・中の見出しは1段下(表示の段は前に出した行の祖先で詰める)
    func testNestedIfsRecordTheOuterHeadingFirst() {
        let b = base
        let steps = run([nestedTables()]) { core in step(core, b + 4) }
        XCTAssertEqual(rows(steps), ["branch:if outer → true:0", "branch:if inner → true:1", "tap:-:2"])
    }

    /// 中の if が偽 = 外の枝に入っている間に、中の if の後ろのステップが来た
    func testAFalseInnerIfInsideAnEnteredBranchIsReported() {
        let b = base
        let steps = run([nestedTables()]) { core in
            step(core, b + 1)
            step(core, b + 8)
        }
        XCTAssertEqual(rows(steps), ["branch:if outer → true:0", "tap:-:1", "branch:if inner → false:1", "tap:-:1"])
    }

    /// 枝のコマンドが入れ子の中だけ(必ずは記録されない)の if は、後ろのステップが来ても偽と言わない(真で中の if が偽だっただけかもしれない)
    func testAnIfWhoseBranchMayRecordNothingIsNotReportedFalse() {
        let b = base
        let chain = FTIfChain(line: b, end: b + 4, scopeStart: b - 5, scopeEnd: b + 50, hasFinalElse: false,
                              branches: [FTIfBranch(condition: "x", start: b + 1, end: b + 3, hasCommands: true, surelyRecords: false)])
        let steps = run([table([chain])]) { core in step(core, b + 10) }
        XCTAssertEqual(rows(steps), ["tap:-:0"])
    }

    /// 枝の中のループで行が戻っても入り直しではない = 見出しは1回
    func testALoopInsideTheBranchDoesNotRepeatTheHeading() {
        let b = base
        let chain = FTIfChain(line: b, end: b + 4, scopeStart: b - 5, scopeEnd: b + 50, hasFinalElse: false,
                              branches: [FTIfBranch(condition: "x", start: b + 1, end: b + 3, hasCommands: true, containsLoop: true)])
        let steps = run([table([chain])]) { core in
            for _ in 0..<3 { step(core, b + 2) }
        }
        XCTAssertEqual(steps.filter { $0.command == "branch" }.count, 1)
    }

    /// 囲む if が偽(別の枝)のとき、その中の if は評価されていない = 偽の見出しを出さない
    func testAnIfInsideABranchThatDidNotRunIsNotReportedFalse() {
        let b = base
        let outer = FTIfChain(line: b, end: b + 20, scopeStart: b - 5, scopeEnd: b + 50, hasFinalElse: false,
                              branches: [FTIfBranch(condition: "outer", start: b + 1, end: b + 10, hasCommands: true)])
        let inner = FTIfChain(line: b + 3, end: b + 6, scopeStart: b, scopeEnd: b + 11, hasFinalElse: false,
                              branches: [FTIfBranch(condition: "inner", start: b + 4, end: b + 5, hasCommands: true)])
        let steps = run([table([outer, inner])]) { core in
            step(core, b - 1)
            step(core, b + 15)
        }
        XCTAssertFalse(steps.contains { $0.comment == "if inner → false" }, "\(rows(steps))")
    }

    func testNoHeadingsAfterTheScenarioAbortedAndFailureStaysOnItsOwnRow() {
        let b = base
        let steps = run([table([chain(finalElse: false)])]) { core in
            step(core, b - 2)
            core.scenarioAborted = true
            step(core, b + 1, .skipped("aborted"))
            step(core, b + 10, .skipped("aborted"))
        }
        XCTAssertFalse(steps.contains { $0.command == "branch" }, "\(rows(steps))")
    }

    /// 打ち切りの後に飛ばされたステップは分岐を評価していない = 前の行の子に並べず段 0
    func testSkippedStepsAfterAbortAreNotNestedUnderThePreviousRow() {
        let b = base
        let steps = run([table([chain()], depthByLine: [b - 2: 0, b + 1: 1, b + 6: 1])]) { core in
            step(core, b - 2)
            core.scenarioAborted = true
            step(core, b + 1, .skipped("aborted"))
            step(core, b + 6, .skipped("aborted"))
        }
        XCTAssertEqual(steps.map(\.depth), [0, 0, 0], "\(rows(steps))")
    }

    /// 節の外の隠れた行(成功・スキップ)も同じ段以上の前の行を閉じる: ifCanSelect の中の失敗を無関係な直前の行の子にしない(DR-296)
    func testHiddenRowsOutsideSectionsCloseThePreviousSiblingRows() {
        let b = base + 200
        let steps = run([table([], depthByLine: [b: 0, b + 1: 0, b + 2: 1])], inAction: false) { core in
            step(core, b, .healed(FlowLocator(id: "x")))   // 節の外でも出る行(段 0 に積まれる)
            step(core, b + 1, command: "ifCanSelect")      // 節の外の成功 = 隠れる(同じ段の前の行を閉じる)
            step(core, b + 2, .failed("boom"))             // ifCanSelect の中の失敗
        }
        XCTAssertEqual(steps.map(\.depth), [0, 0, 0], "\(rows(steps))")
    }

    /// 見出しの手順の控えと区切り: scene・節が変われば控えを捨てる(同じ枝でも節の最初の入り方はもう一度出す)
    func testASectionChangeStartsOver() {
        let b = base
        let core = FTDriveCore(driver: NoDeviceDriver(), platform: "ios", app: "com.example.app",
                               scenarioID: "T.S0010", scenarioTitle: "t",
                               delegate: nil, healingEnabled: false, tunables: RunTunables(), dryRun: false,
                               fingerprintCacheURL: URL(fileURLWithPath: NSTemporaryDirectory())
                                   .appendingPathComponent("ft-branch-\(UUID().uuidString).json"),
                               emit: { _ in })
        core.sharedDescribeCommands = [table([chain()])]
        FTRuntime.bootstrap(core: core, dslThread: Thread.current)
        defer { FTRuntime.tearDown() }
        scenario {
            scene(1, "s") {
                action { step(core, b + 1) }.expectation { step(core, b + 2) }
            }
        }
        let steps = core.finalRecord.scenes.flatMap(\.steps)
        XCTAssertEqual(steps.filter { $0.command == "branch" }.map(\.section), ["action", "expectation"])
    }

    /// まとまり(procedure)の入口の行で外の if の見出しを出し、中のステップでは出さない
    func testAProcedureInsideABranchGetsTheHeadingAtItsEntryOnly() {
        let b = base
        let steps = run([table([chain()])]) { core in
            core.runGroup("手続き", file: #filePath, line: b + 1, closesInside: true) {
                step(core, b + 1)
                step(core, b + 2)
                step(core, b + 1, command: "procedure")
            }
        }
        XCTAssertEqual(steps.first?.command, "branch")
        XCTAssertEqual(steps.filter { $0.command == "branch" }.count, 1)
    }

    /// 周回(repeatWhileCanSelect / doUntilTrue のまとまり = closesInside false)の中の if は周ごとに見出しを出す。
    /// 開いたまとまりに procedure が1つでもあれば出さない(procedure の畳みは変えない)
    func testAnIfInsideALoopGroupHeadsEachPassButNotInsideAProcedure() {
        let b = base
        let steps = run([table([chain()])]) { core in
            for _ in 0..<2 {
                core.runGroup("周", file: #filePath, line: b - 1, closesInside: false) {
                    step(core, b + 1)
                    step(core, b + 2)
                }
            }
        }
        XCTAssertEqual(steps.filter { $0.command == "branch" }.map(\.comment), ["if c1 → true", "if c1 → true"], "\(rows(steps))")
        let nested = run([table([chain()])]) { core in
            core.runGroup("周", file: #filePath, line: b - 1, closesInside: false) {
                core.runGroup("手続き", file: #filePath, line: b + 1, closesInside: true) {
                    step(core, b + 1)
                    step(core, b + 2)
                    step(core, b + 1, command: "procedure")
                }
            }
        }
        XCTAssertEqual(nested.filter { $0.command == "branch" }.count, 1, "入口で1回だけ: \(rows(nested))")
    }

    /// 直前の describeCommand が残っていれば、見出しのコメントとして使い切る(中の最初のステップに当てない)
    func testAPendingDescribeCommandBecomesTheHeadingComment() {
        let b = base
        let steps = run([table([chain()])]) { core in
            core.setPendingDescription("実行時の説明", file: #filePath, line: b - 1)
            step(core, b + 1)
        }
        XCTAssertEqual(rows(steps), ["branch:実行時の説明 → true:0", "tap:-:0"])
    }

    /// 見出しは検証ではない: 節 expectation でも ✅ を付けない・結果 JSON のステップとしては passed
    func testAHeadingIsNeverMarkedAsAPassedCheck() {
        XCTAssertFalse(StepLogLayout.marksPassedStep(section: "expectation", command: "branch"))
        XCTAssertTrue(StepLogLayout.marksPassedStep(section: "expectation", command: "exist"))
    }

    // MARK: - ifCanSelect

    /// ifCanSelect の成否: コメントがあれば `<コメント> → true|false`・無ければコマンドの形のまま(説明は呼び手が `→ true|false` を付ける)
    func testIfCanSelectCommentCarriesTheVerdict() {
        let b = base
        let table = FTDescribeCommands(file: #filePath, byLine: [b: "許可があれば押す"])
        let steps = run([table]) { core in
            core.recordStep(description: "ifCanSelect \"#a\" → true", status: .passed, file: #filePath, line: b,
                            command: "ifCanSelect", branchTaken: true)
            core.recordStep(description: "ifCanSelect \"#a\" → false", status: .skipped("condition not met"), file: #filePath, line: b,
                            command: "ifCanSelect", branchTaken: false)
            core.recordStep(description: "ifCanSelect \"#b\" → true", status: .passed, file: #filePath, line: b + 5,
                            command: "ifCanSelect", branchTaken: true)
        }
        XCTAssertEqual(steps.map(\.comment), ["許可があれば押す → true", "許可があれば押す → false", nil])
        XCTAssertEqual(steps.map(\.description), ["ifCanSelect \"#a\" → true", "ifCanSelect \"#a\" → false", "ifCanSelect \"#b\" → true"])
        XCTAssertEqual(steps.map { $0.status.eventStatus.status }, ["passed", "skipped", "passed"], "記録の status は変えない")
    }

    /// condition / action / expectation の外の ifCanSelect はコメントを使わない = コマンドの形(説明の `→ true|false`)で出る(ユーザー決定)
    func testIfCanSelectOutsideTheSectionsIsShownAsTheCommand() {
        let b = base
        let table = FTDescribeCommands(file: #filePath, byLine: [b: "許可があれば押す"])
        let steps = run([table], inAction: false) { core in
            core.recordStep(description: "ifCanSelect \"#a\" → false", status: .skipped("condition not met"), file: #filePath, line: b,
                            command: "ifCanSelect", branchTaken: false)
        }
        XCTAssertEqual(steps.map(\.comment), [nil])
    }

    /// 打ち切り後・失敗は成否を持たない(branchTaken を渡さない)= コメントはそのまま
    func testIfCanSelectWithoutAVerdictKeepsTheCommentAsIs() {
        let b = base
        let table = FTDescribeCommands(file: #filePath, byLine: [b: "許可があれば押す"])
        let steps = run([table]) { core in
            core.recordStep(description: "ifCanSelect \"#a\"", status: .skipped("aborted"), file: #filePath, line: b, command: "ifCanSelect")
        }
        XCTAssertEqual(steps.first?.comment, "許可があれば押す")
    }

    /// ifCanSelect の中のステップは、自分のコメントかコマンドの形で、行の子(1段下)に出る
    func testIfCanSelectBodyStepsAreOneLevelDown() {
        let b = base
        let table = FTDescribeCommands(file: #filePath, byLine: [b: "許可があれば押す"], depthByLine: [b + 1: 1, b + 3: 1])
        let steps = run([table]) { core in
            core.recordStep(description: "ifCanSelect \"#a\" → false", status: .skipped("condition not met"), file: #filePath, line: b,
                            command: "ifCanSelect", branchTaken: false)
            step(core, b + 3)
        }
        XCTAssertEqual(rows(steps), ["ifCanSelect:許可があれば押す → false:0", "tap:-:1"])
    }

    /// 実物の ifCanSelect(dry-run = 成立側に加えて ifElse も列挙する): 説明は `→ true`
    func testRealIfCanSelectDescriptionUsesTrueAndFalse() {
        let core = FTDriveCore(driver: NoDeviceDriver(), platform: "ios", app: "com.example.app",
                               scenarioID: "T.S0010", scenarioTitle: "t",
                               delegate: nil, healingEnabled: false, tunables: RunTunables(), dryRun: true,
                               fingerprintCacheURL: URL(fileURLWithPath: NSTemporaryDirectory())
                                   .appendingPathComponent("ft-branch-\(UUID().uuidString).json"),
                               emit: { _ in })
        FTRuntime.bootstrap(core: core, dslThread: Thread.current)
        defer { FTRuntime.tearDown() }
        scenario { scene(1, "s") { action { ifCanSelect("#a") { } } } }
        let step = core.finalRecord.scenes.flatMap(\.steps).first
        XCTAssertEqual(step?.description, "ifCanSelect \"#a\" → true")
    }

    // MARK: 同じ通過の続き(同じ行の鎖の2つ目・後ろのループの周・真の枝に入った if)

    private func falseIf(laterLoops: [ClosedRange<Int>] = [], repeatable: Bool = false) -> FTIfChain {
        FTIfChain(line: base, end: base + 2, scopeStart: base - 5, scopeEnd: base + 50, hasFinalElse: false,
                  branches: [FTIfBranch(condition: "x", start: base + 1, end: base + 1, hasCommands: true)], laterLoops: laterLoops, repeatable: repeatable)
    }

    /// 偽の if の後の同じ行の鎖(`exist(..).textIs(..)`)は見出しを1回だけ
    func testSecondCommandOnTheSameLineDoesNotRepeatTheFalseHeading() {
        let b = base
        let steps = run([table([falseIf()])]) { core in
            step(core, b + 5, command: "exist")
            step(core, b + 5, command: "textIs")
        }
        XCTAssertEqual(rows(steps), ["branch:if x → false:0", "exist:-:0", "textIs:-:0"])
    }

    /// 偽の if の後ろのループは周が戻っても見出しを出し直さない
    func testALoopAfterAFalseIfDoesNotRepeatTheHeading() {
        let b = base
        let steps = run([table([falseIf(laterLoops: [(b + 5)...(b + 6)])])]) { core in
            for _ in 0..<3 { step(core, b + 5); step(core, b + 6) }
        }
        XCTAssertEqual(steps.filter { $0.command == "branch" }.count, 1)
    }

    /// 真の枝に入った if の後ろのループも、2周目から「→ false」を出さない
    func testALoopAfterATrueIfDoesNotAddFalseHeadings() {
        let b = base
        let steps = run([table([falseIf(laterLoops: [(b + 5)...(b + 5)])])]) { core in
            step(core, b + 1)
            for _ in 0..<3 { step(core, b + 5) }
        }
        XCTAssertEqual(steps.filter { $0.command == "branch" }.map { $0.comment }, ["if x → true"])
    }

    /// 前に言い終えた行が別の後ろのループにあるとき、先のループの行へ戻ったら次の通過(偽の見出しを出し直す)
    func testReturningToAnEarlierLaterLoopFromAnotherLoopIsANewPass() {
        let b = base
        let steps = run([table([falseIf(laterLoops: [(b + 5)...(b + 5), (b + 8)...(b + 8)])])]) { core in
            for _ in 0..<2 { step(core, b + 5); step(core, b + 8) }
        }
        XCTAssertEqual(steps.filter { $0.command == "branch" }.count, 2)
    }

    /// if が複数回通りうる本体の中(`laterLoops` が空)で、1周目の後ろのループの行から2周目の同じ行へ戻っても、2周目の偽の見出しを出す
    /// (行番号だけでは後ろのループの次の周と外側の次の周を区別できない = 重複しても事実を消さない側)
    func testSecondOuterPassHeadsAgainWhenLaterLoopsAreEmpty() {
        let b = base
        let steps = run([table([falseIf(repeatable: true)])]) { core in
            for _ in 0..<2 { step(core, b + 5); step(core, b + 5, command: "tap") }
        }
        XCTAssertGreaterThanOrEqual(steps.filter { $0.command == "branch" }.count, 2)
    }

    /// 繰り返さない本体の偽の if の後ろに、同じ行へ同名のコマンドが2つ並んでも(`{ tap("#a"); tap("#b") }`)見出しは1回
    func testSameNamedCommandsOnOneLineAfterAFalseIfInAOnePassBodyHeadOnce() {
        let b = base
        let steps = run([table([falseIf()])]) { core in
            step(core, b + 5, command: "tap")
            step(core, b + 5, command: "tap")
        }
        XCTAssertEqual(steps.filter { $0.command == "branch" }.count, 1)
    }

    /// 同じ並びでも、繰り返しうる本体なら次の通過として見出しを出し直す
    func testSameNamedCommandsOnOneLineInARepeatableBodyHeadAgain() {
        let b = base
        let steps = run([table([falseIf(repeatable: true)])]) { core in
            step(core, b + 5, command: "tap")
            step(core, b + 5, command: "tap")
        }
        XCTAssertEqual(steps.filter { $0.command == "branch" }.count, 2)
    }

    /// if を囲むループの周(後ろのループではない)は、偽なら周ごとに見出しを出す(従来どおり)
    func testAnEnclosingLoopStillHeadsEachFalsePass() {
        let b = base
        let steps = run([table([falseIf(repeatable: true)])]) { core in
            for _ in 0..<2 { step(core, b + 5) }
        }
        XCTAssertEqual(steps.filter { $0.command == "branch" }.count, 2)
    }

    // MARK: 1行に書いた形(行から走った枝を決められない = 見出しを出さない)

    private func oneLineChain(line: Int) -> FTIfChain {
        FTIfChain(line: line, end: line, scopeStart: base - 5, scopeEnd: base + 50, hasFinalElse: true, branches: [
            FTIfBranch(condition: "v", start: line, end: line, hasCommands: true),
            FTIfBranch(condition: "", start: line, end: line, hasCommands: true)])
    }

    func testOneLineIfElseSaysNothingAboutWhichBranchRan() {
        let b = base
        let steps = run([table([oneLineChain(line: b + 1)])]) { core in step(core, b + 1); step(core, b + 3) }
        XCTAssertEqual(steps.filter { $0.command == "branch" }.count, 0, "\(rows(steps))")
    }

    func testOneLineElseIfChainSaysNothing() {
        let b = base + 1
        let chain = FTIfChain(line: b, end: b, scopeStart: base - 5, scopeEnd: base + 50, hasFinalElse: true, branches: [
            FTIfBranch(condition: "n == 2", start: b, end: b, hasCommands: true),
            FTIfBranch(condition: "n == 1", start: b, end: b, hasCommands: true),
            FTIfBranch(condition: "", start: b, end: b, hasCommands: true)])
        let steps = run([table([chain])]) { core in step(core, b) }
        XCTAssertEqual(steps.filter { $0.command == "branch" }.count, 0)
    }

    /// 1行の入れ子: 外が決められないので、走らなかった側の内側の if の見出しも出さない
    func testOneLineNestedIfSaysNothingForTheInnerChain() {
        let b = base + 1
        let inner = FTIfChain(line: b, end: b, scopeStart: base - 5, scopeEnd: base + 50, hasFinalElse: false,
                              branches: [FTIfBranch(condition: "w", start: b, end: b, hasCommands: true)])
        let steps = run([table([oneLineChain(line: b), inner])]) { core in step(core, b) }
        XCTAssertEqual(steps.filter { $0.command == "branch" }.count, 0)
    }

    /// 1行の形の後ろのステップで、偽の else の無い if とも言わない・同じ表の複数行の形は今までどおり言う
    func testOneLineChainGetsNoFalseHeadingLaterAndMultiLineChainsStillSpeak() {
        let b = base
        let steps = run([table([chain(), oneLineChain(line: b + 20)])]) { core in
            step(core, b + 4)
            step(core, b + 20)
            step(core, b + 30)
        }
        XCTAssertEqual(steps.filter { $0.command == "branch" }.map { $0.comment }, ["if c1 → false / else if c2 → true"])
    }

    /// 最後の else が無い1行の連なり(`if a { x() } else if b { y() }`)で x() が走った後の後ろのステップでも、偽と言わない
    /// (行から走った枝を決められないので、通過は言わずに済ませた扱い)
    func testOneLineChainWithoutFinalElseGetsNoFalseHeadingLater() {
        let b = base + 1
        let chain = FTIfChain(line: b, end: b, scopeStart: base - 5, scopeEnd: base + 50, hasFinalElse: false, branches: [
            FTIfBranch(condition: "a", start: b, end: b, hasCommands: true),
            FTIfBranch(condition: "b", start: b, end: b, hasCommands: true)])
        let steps = run([table([chain])]) { core in step(core, b); step(core, b + 5) }
        XCTAssertEqual(steps.filter { $0.command == "branch" }.count, 0, "\(rows(steps))")
    }

    /// 1行の入れ子の内側(else の無い if)も、後ろのステップで偽と言わない
    func testOneLineNestedInnerGetsNoFalseHeadingLater() {
        let b = base + 1
        let inner = FTIfChain(line: b, end: b, scopeStart: base - 5, scopeEnd: base + 50, hasFinalElse: false,
                              branches: [FTIfBranch(condition: "w", start: b, end: b, hasCommands: true)])
        let steps = run([table([oneLineChain(line: b), inner])]) { core in step(core, b); step(core, b + 5) }
        XCTAssertEqual(steps.filter { $0.command == "branch" }.count, 0, "\(rows(steps))")
    }
    /// 同じ行で始まり条件の並びも同じ外と内(`if w { if w { A }` の後に外の続きの行)は、終わりの行で控えを分ける。
    /// 共有すると、外の枝の続きのステップで内の「通過」を食い違わせ、真で入った後に「→ false」を言う
    func testSameLineChainsWithTheSameConditionsKeepSeparateState() {
        let b = base + 1
        let outer = FTIfChain(line: b, end: b + 2, scopeStart: base - 5, scopeEnd: base + 50, hasFinalElse: false,
                              branches: [FTIfBranch(condition: "w", start: b, end: b + 2, hasCommands: true)])
        let inner = FTIfChain(line: b, end: b, scopeStart: base - 5, scopeEnd: base + 50, hasFinalElse: false,
                              branches: [FTIfBranch(condition: "w", start: b, end: b, hasCommands: true)])
        let steps = run([table([outer, inner])]) { core in step(core, b); step(core, b + 1); step(core, b + 5) }
        XCTAssertFalse(rows(steps).contains { $0.hasPrefix("branch:if w → false") }, "\(rows(steps))")
        XCTAssertEqual(steps.filter { $0.command == "branch" }.count, 2, "\(rows(steps))")
    }

    /// 行を外の文と共有する連なりは、同じ行のステップを枝のものと誤らない = 見出しを出さない
    func testAChainSharingALineWithAnotherStatementGetsNoHeading() {
        let b = base
        let chain = FTIfChain(line: b, end: b, scopeStart: b - 5, scopeEnd: b + 50, hasFinalElse: false,
                              branches: [FTIfBranch(condition: "a", start: b, end: b, hasCommands: true)], sharesLine: true)
        let steps = run([table([chain])]) { core in
            step(core, b)
            step(core, b + 3)
        }
        XCTAssertEqual(rows(steps), ["tap:-:0", "tap:-:0"])
    }
}
