// describeCommand と @DescribeCommands の表(DR-273)の実行時の解決: 予約は次のステップが消費し、`//` の表より優先する・
// 使われなかった予約は区切りで説明だけの1行(command "describeCommand")になる・procedure の前の予約は procedure に当てない・
// クラスの表に無い行は @DescribeCommands の共有の表から引く

import XCTest
@testable import FTDSL
import FTCore

final class DescribeCommandRuntimeTests: XCTestCase {

    /// inAction = false: scene の本体(condition / action / expectation の外)で body を呼ぶ
    fileprivate func run(shared: [FTDescribeCommands] = [], inAction: Bool = true, _ body: @escaping () -> Void) -> [DSLStepRecord] {
        let core = FTDriveCore(driver: NoDeviceDriver(), platform: "ios", app: "com.example.app",
                               scenarioID: "T.S0010", scenarioTitle: "t",
                               delegate: nil, healingEnabled: false, tunables: RunTunables(), dryRun: false,
                               fingerprintCacheURL: URL(fileURLWithPath: NSTemporaryDirectory())
                                   .appendingPathComponent("ft-step-comment-\(UUID().uuidString).json"),
                               emit: { _ in })
        core.sharedDescribeCommands = shared
        FTRuntime.bootstrap(core: core, dslThread: Thread.current)
        defer { FTRuntime.tearDown() }
        scenario { scene(1, "s") { if inAction { action { body() } } else { body() } } }
        return core.finalRecord.scenes.flatMap(\.steps)
    }

    /// condition / action / expectation の外は `//` のコメントも describeCommand の説明も使わず、コマンドの形で出す(ユーザー決定)
    func testOutsideTheSectionsStepsAreShownAsCommands() {
        let line = #line + 3
        let table = FTDescribeCommands(file: #filePath, byLine: [line: "// のコメント"])
        let steps = run(shared: [table], inAction: false) {
            "a".thisIs("a")
            describeCommand("実行時の説明"); "b".thisIs("b")
            describeCommand("後にステップが無い")
        }
        XCTAssertEqual(steps.map(\.comment), [nil, nil])
        XCTAssertEqual(steps.map(\.command), ["thisIs", "thisIs"], "説明だけの行も出さない")
    }

    func testDescribeCommandBecomesTheNextStepsDisplayAndWinsOverTheSharedTable() {
        let line = #line + 3
        let table = FTDescribeCommands(file: #filePath, byLine: [line: "// のコメント"])
        let steps = run(shared: [table]) {
            describeCommand("実行時の説明"); "a".thisIs("a")
        }
        XCTAssertEqual(steps.map(\.comment), ["実行時の説明"])
        XCTAssertEqual(steps.first?.command, "thisIs")
    }

    func testSharedTableGivesTheCommentWithoutDescribeCommand() {
        let line = #line + 3
        let table = FTDescribeCommands(file: #filePath, byLine: [line: "共通関数のコメント"])
        let steps = run(shared: [table]) {
            "a".thisIs("a")
        }
        XCTAssertEqual(steps.map(\.comment), ["共通関数のコメント"])
    }

    func testEachLoopIterationGetsItsOwnDescription() {
        let steps = run {
            for name in ["x", "y"] {
                describeCommand("「\(name)」を確かめる")
                name.thisIs(name)
            }
        }
        XCTAssertEqual(steps.map(\.comment), ["「x」を確かめる", "「y」を確かめる"])
    }

    func testUnusedDescribeCommandIsRecordedAsItsOwnLineAtTheEndOfTheSection() {
        let steps = run {
            "a".thisIs("a")
            describeCommand("後にステップが無い")
        }
        XCTAssertEqual(steps.map(\.comment), [nil, "後にステップが無い"])
        XCTAssertEqual(steps.last?.command, "describeCommand")
        XCTAssertEqual(steps.last.map { "\($0.status)" }, "passed")
    }

    func testCallingDescribeCommandTwiceFlushesTheFirstAsItsOwnLine() {
        let steps = run {
            describeCommand("1つ目")
            describeCommand("2つ目")
            "a".thisIs("a")
        }
        XCTAssertEqual(steps.map(\.comment), ["1つ目", "2つ目"])
        XCTAssertEqual(steps.map(\.command), ["describeCommand", "thisIs"])
    }

    func testDescribeCommandBeforeAProcedureIsNotUsedForIt() {
        let steps = run {
            describeCommand("procedure の前")
            procedure("まとまり") {
                "a".thisIs("a")
            }
        }
        XCTAssertEqual(steps.map(\.command), ["describeCommand", "thisIs", "procedure"])
        XCTAssertEqual(steps.map(\.comment), ["procedure の前", "まとまり", "まとまり"])
    }
}

extension DescribeCommandRuntimeTests {
    /// 表の深さがステップの depth になり、procedure の中のステップは procedure を呼んだ行の深さになる
    func testDepthComesFromTheTableAndProcedureUsesItsCallLine() {
        let base = #line
        let table = FTDescribeCommands(file: #filePath, byLine: [:],
                                   depthByLine: [base + 5: 1, base + 6: 2, base + 7: 3])
        let steps = run(shared: [table]) {
            "a".thisIs("a")
            "b".thisIs("b")
            procedure("g") {
                "c".thisIs("c")
            }
        }
        XCTAssertEqual(steps.map(\.depth), [0, 1, 2, 2], "procedure の中(表では3)と締めの名前の行は procedure を呼んだ行の2")
    }
}

extension DescribeCommandRuntimeTests {
    /// 同じファイルにクラスの表と @DescribeCommands の表がある: クラスの表に無い行の深さは共有の表から引く
    /// (記録の段は表示の段 = 前に出した祖先の数で詰める(DR-281)ので、表の 1・2 が見えるように浅い行を前に置く)
    func testDepthFallsBackToTheSharedTableForTheSameFile() {
        let line = #line + 13
        let classTable = FTDescribeCommands(file: #filePath, byLine: [1: "x"], depthByLine: [2: 1, line - 1: 1])
        let shared = FTDescribeCommands(file: #filePath, byLine: [:], depthByLine: [line: 2])
        let core = FTDriveCore(driver: NoDeviceDriver(), platform: "ios", app: "com.example.app",
                               scenarioID: "T.S0010", scenarioTitle: "t", delegate: nil, healingEnabled: false,
                               tunables: RunTunables(), dryRun: false, fingerprintCacheURL: URL(fileURLWithPath: NSTemporaryDirectory())
                                   .appendingPathComponent("ft-describe-\(UUID().uuidString).json"), emit: { _ in })
        core.describeCommands = classTable
        core.sharedDescribeCommands = [shared]
        FTRuntime.bootstrap(core: core, dslThread: Thread.current)
        defer { FTRuntime.tearDown() }
        scenario { scene(1, "s") { action { "z".thisIs("z")
            "b".thisIs("b")
            "a".thisIs("a") } } }
        XCTAssertEqual(core.finalRecord.scenes.flatMap(\.steps).map(\.depth), [0, 1, 2], "最後の行の 2 は共有の表から")
    }

    /// 表示の段は記録の時に1回だけ詰める(DR-281): 節の先頭のループの各周は同じ段に並び、2段以上飛ぶ段は直前の祖先 + 1 まで。
    /// 記録(レポート)とイベント(実行ログ・拡張)が同じ値を持つ = 描き手ごとに詰め直さない
    func testDisplayDepthIsDecidedOnceForTheRecordAndTheEvent() {
        let loopLine = #line + 14
        let table = FTDescribeCommands(file: #filePath, byLine: [:],
                                       depthByLine: [loopLine: 1, loopLine + 2: 0, loopLine + 3: 3])
        let events = LockedValue<[ScenarioEvent]>([])
        let core = FTDriveCore(driver: NoDeviceDriver(), platform: "ios", app: "com.example.app",
                               scenarioID: "T.S0010", scenarioTitle: "t", delegate: nil, healingEnabled: false,
                               tunables: RunTunables(), dryRun: false, fingerprintCacheURL: URL(fileURLWithPath: NSTemporaryDirectory())
                                   .appendingPathComponent("ft-depth-\(UUID().uuidString).json"),
                               emit: { event in if event.kind == "step" { events.withLock { $0.append(event) } } })
        core.sharedDescribeCommands = [table]
        FTRuntime.bootstrap(core: core, dslThread: Thread.current)
        defer { FTRuntime.tearDown() }
        scenario { scene(1, "s") { action {
            for name in ["x", "y", "z"] {
                name.thisIs(name)
            }
            "a".thisIs("a")
            "b".thisIs("b")
        } } }
        let recorded = core.finalRecord.scenes.flatMap(\.steps).map(\.depth)
        XCTAssertEqual(recorded, [0, 0, 0, 0, 1], "ループの各周は段 0 に並び、段 3 は直前の段 0 の子(1)")
        XCTAssertEqual(events.value.map { $0.depth ?? 0 }, recorded)
    }

    /// 節の外の出さないステップ(成功)は表示の段の祖先にしない = 後ろの失敗は見えない親の子に下がらない
    func testHiddenStepsOutsideTheSectionsAreNotDepthAncestors() {
        let base = #line
        let table = FTDescribeCommands(file: #filePath, byLine: [:], depthByLine: [base + 6: 1, base + 7: 2])
        var core: FTDriveCore?
        let steps = run(shared: [table], inAction: false) {
            core = FTRuntime.requireCore(command: "test")
            "a".thisIs("a")
            core?.recordStep(description: "tap", status: .failed("x"), file: "\(#filePath)", line: base + 7, command: "tap")
        }
        XCTAssertEqual(steps.map(\.depth), [0, 0], "\(rows(steps))")
    }

    /// verify の前の予約は中の最初のステップに当てず1行で出す(procedure と同じ)
    func testDescriptionBeforeVerifyIsItsOwnLine() {
        let steps = run {
            describeCommand("verify の前")
            verify("確かめる") { "a".thisIs("a") }
        }
        XCTAssertEqual(steps.first?.command, "describeCommand")
        XCTAssertEqual(steps.first?.comment, "verify の前")
        XCTAssertNotEqual(steps.dropFirst().first?.comment, "verify の前")
    }

    /// ツールが合成したステップ(line 0)は describeCommand の予約を消費しない(利用者の次のステップに付く)
    func testSynthesizedStepDoesNotConsumeThePendingDescription() {
        var core: FTDriveCore?
        let steps = run {
            describeCommand("利用者のステップの説明")
            core = FTRuntime.requireCore(command: "test")
            core?.recordStep(description: "screen rendering check", status: .passed, file: "", line: 0)
            "a".thisIs("a")
        }
        XCTAssertEqual(steps.map(\.comment), [nil, "利用者のステップの説明"])
        XCTAssertNotNil(core)
    }
}


extension DescribeCommandRuntimeTests {
    func testDescribeCommandAtTheEndOfAProcedureStaysInsideIt() {
        let line = #line + 6
        let table = FTDescribeCommands(file: #filePath, byLine: [line: "外のステップのコメント"])
        let steps = run(shared: [table]) {
            procedure("まとまり") {
                "a".thisIs("a"); describeCommand("中で置いたまま")
            }
            "b".thisIs("b")
        }
        XCTAssertEqual(steps.map(\.command), ["thisIs", "describeCommand", "procedure", "thisIs"])
        XCTAssertEqual(steps.map(\.comment), ["まとまり", "まとまり", "まとまり", "外のステップのコメント"])
    }

    /// 説明は1行にそろえる(改行は空白)・空の説明は置かない(コマンドのまま出す)
    func testDescribeCommandIsOneLineAndAnEmptyOneIsIgnored() {
        let steps = run {
            describeCommand("1行目\n2行目"); "a".thisIs("a")
            describeCommand("  "); "b".thisIs("b")
        }
        XCTAssertEqual(steps.map(\.comment), ["1行目 2行目", nil])
        XCTAssertEqual(steps.map(\.command), ["thisIs", "thisIs"])
    }

    func testDescribeCommandAtTheEndOfAProcedureIsNotUsedForItsClosingStep() {
        let steps = run {
            procedure("手順") {
                "a".thisIs("a"); describeCommand("中で置いたまま")
            }
        }
        XCTAssertEqual(steps.map(\.command), ["thisIs", "describeCommand", "procedure"])
        XCTAssertEqual(steps.last?.comment, "手順")
    }

    /// procedure は中を畳み、締めのステップが名前の1行になる(DR-275)
    func testProcedureFoldsItsStepsAndShowsItsNameOnTheClosingStep() {
        let steps = run {
            procedure("手順") {
                "a".thisIs("a")
            }
        }
        XCTAssertEqual(steps.map(\.command), ["thisIs", "procedure"])
        XCTAssertEqual(steps.map(\.comment), ["手順", "手順"])
        XCTAssertEqual(steps.map(\.continuesLine), [true, false])
        XCTAssertEqual(steps.last?.description, "procedure \"手順\"")
    }
}


extension DescribeCommandRuntimeTests {
    /// 同じ行の続きでも、自分の理由で飛ばした(打ち切りでない)ステップには続きの印を付けない = 畳まずに自分の行で出る
    func testContinuationSkippedOnItsOwnIsNotFolded() {
        let line = #line + 7
        let table = FTDescribeCommands(file: #filePath, byLine: [line: "結果を確かめる"])
        var core: FTDriveCore?
        let steps = run(shared: [table]) {
            core = FTRuntime.requireCore(command: "test")
            let file = "\(#filePath)"
            core?.recordStep(description: "select", status: .passed, file: file, line: line, command: "select")
            core?.recordStep(description: "textIs", status: .skipped("not found"), file: file, line: line, command: "textIs")
        }
        XCTAssertEqual(steps.map(\.continuesLine), [false, false])
        XCTAssertNotNil(core)
    }
}


extension DescribeCommandRuntimeTests {
    /// コメントが2文を覆う範囲(DR-275): 両方 OK なら最後の文で1回だけ出す(先の文は行の続き = 畳む)
    func testARangeIsShownOnceAtItsLastStatement() {
        let first = #line + 5
        let table = FTDescribeCommands(file: #filePath, byLine: [first: "aとbが存在すること", first + 1: "aとbが存在すること"],
                                       rangeByLine: [first: first, first + 1: first], displayByRange: [first: first + 1])
        let steps = run(shared: [table]) {
            // (first)
            "a".thisIs("a")
            "b".thisIs("b")
        }
        XCTAssertEqual(steps.map(\.comment), ["aとbが存在すること", "aとbが存在すること"])
        XCTAssertEqual(steps.map(\.continuesLine), [true, false])
    }

    /// 途中の文が失敗したらその場でコメントに ❌(続きの印は付くが、失敗は畳まない)・後の文は打ち切りで出さない
    func testAFailureInsideARangeIsShownWhereItHappens() {
        let first = #line + 5
        let table = FTDescribeCommands(file: #filePath, byLine: [first: "aとbが存在すること", first + 1: "aとbが存在すること"],
                                       rangeByLine: [first: first, first + 1: first], displayByRange: [first: first + 1])
        let steps = run(shared: [table]) {
            // (first)
            "a".thisIs("x")
            "b".thisIs("b")
        }
        XCTAssertEqual(steps.first?.comment, "aとbが存在すること")
        XCTAssertEqual(steps.first.map { "\($0.status)".hasPrefix("failed") }, true)
        XCTAssertFalse(steps.contains { $0.command == "comment" }, "打ち切りの後に区切りの1行を出さない")
    }

    /// 表示の文が走らないまま範囲を抜けたら、区切りで説明だけの1行(command "comment")を出す
    func testARangeWhoseLastStatementDidNotRunIsShownAtTheBoundary() {
        let first = #line + 5
        let table = FTDescribeCommands(file: #filePath, byLine: [first: "aを確かめる", first + 1: "aを確かめる"],
                                       rangeByLine: [first: first, first + 1: first], displayByRange: [first: first + 1])
        let steps = run(shared: [table]) {
            // (first)
            "a".thisIs("a")
            if false { "b".thisIs("b") }
        }
        XCTAssertEqual(steps.map(\.command), ["thisIs", "comment"])
        XCTAssertEqual(steps.map(\.comment), ["aを確かめる", "aを確かめる"])
        XCTAssertEqual(steps.map(\.continuesLine), [true, false])
    }

    /// describeCommand の範囲は、呼び出しの行を id にして実行時の文字列で同じように1回だけ出す
    func testADescribeCommandRangeUsesTheRuntimeText() {
        let call = #line + 4
        let table = FTDescribeCommands(file: #filePath, byLine: [:],
                                       rangeByLine: [call + 1: call, call + 2: call], displayByRange: [call: call + 2])
        let steps = run(shared: [table]) {
            describeCommand("aとbが存在すること")
            "a".thisIs("a")
            "b".thisIs("b")
        }
        XCTAssertEqual(steps.map(\.comment), ["aとbが存在すること", "aとbが存在すること"])
        XCTAssertEqual(steps.map(\.continuesLine), [true, false])
    }
}


extension DescribeCommandRuntimeTests {
    private func rangeTable(_ first: Int, _ lines: Int, comment: String) -> FTDescribeCommands {
        let covered = Array(first..<(first + lines))
        return FTDescribeCommands(file: #filePath, byLine: Dictionary(uniqueKeysWithValues: covered.map { ($0, comment) }),
                                  rangeByLine: Dictionary(uniqueKeysWithValues: covered.map { ($0, first) }),
                                  displayByRange: [first: first + lines - 1])
    }

    /// 範囲の中の verify(・procedure)の入口で範囲を閉じない = コメントは表示の行で1回だけ
    func testVerifyInsideARangeDoesNotPrintTheCommentTwice() {
        let first = #line + 3
        let table = rangeTable(first, 2, comment: "計算して確かめる")
        let steps = run(shared: [table]) {
            "a".thisIs("a")
            verify("合計") { "b".thisIs("b") }
        }
        XCTAssertFalse(steps.contains { $0.command == "comment" }, "途中で区切りの1行を出さない: \(steps.map(\.command))")
        XCTAssertEqual(steps.filter { $0.comment == "計算して確かめる" && !$0.continuesLine }.count, 1, "コメントの行頭は1回")
    }

    /// 自分の範囲を持たない予約(直後が別の // の範囲)は、最初のステップに1行で当てて使い切る = 範囲は自分のコメントで出る・後へ持ち越さない
    func testAPendingDescriptionBeforeAnotherRangeGoesToItsFirstStep() {
        let first = #line + 4
        let table = rangeTable(first, 2, comment: "選ぶ")
        let steps = run(shared: [table]) {
            describeCommand("ユーザー1を選ぶ")
            "a".thisIs("a")
            "b".thisIs("b")
            "c".thisIs("c")
        }
        XCTAssertEqual(steps.map(\.comment), ["ユーザー1を選ぶ", "選ぶ", nil])
        XCTAssertEqual(steps.map(\.continuesLine), [false, false, false])
    }

    /// 範囲の中で自分の理由で飛ばしたステップは畳まない(⚠️ を出す)
    func testASkipOfItsOwnInsideARangeIsShown() {
        let first = #line + 5
        let table = rangeTable(first, 2, comment: "a と b を確かめる")
        var core: FTDriveCore?
        let steps = run(shared: [table]) {
            core = FTRuntime.requireCore(command: "test")
            core?.recordStep(description: "ifCanSelect", status: .skipped("condition not met"), file: "\(#filePath)", line: first, command: "ifCanSelect")
            "b".thisIs("b")
        }
        XCTAssertEqual(steps.first?.continuesLine, false)
        XCTAssertNotNil(core)
    }

    /// 範囲は区切りまで閉じない = ループで表示の行が1度も走らなければ、区切りで1行だけ出す
    func testARangeInALoopWhoseDisplayLineNeverRunsIsShownOnceAtTheBoundary() {
        let first = #line + 4
        let table = rangeTable(first, 2, comment: "開いて戻る")
        let steps = run(shared: [table]) {
            for _ in 0..<2 {
                "a".thisIs("a")
                if false { "b".thisIs("b") }
            }
        }
        XCTAssertEqual(steps.map(\.command), ["thisIs", "thisIs", "comment"])
    }
}


extension DescribeCommandRuntimeTests {
    /// procedure の上のコメントの範囲: 締めが表示の行なら範囲は出したことにする = コメントの行を重ねて出さない
    func testACommentAboveAProcedureIsNotPrintedAgain() {
        let first = #line + 5
        let table = FTDescribeCommands(file: #filePath, byLine: [first: "メモ", first + 1: "メモ"],
                                       rangeByLine: [first: first, first + 1: first], displayByRange: [first: first])
        let steps = run(shared: [table]) {
            // (first)
            procedure("同意を外す") {
                "a".thisIs("a")
            }
        }
        XCTAssertFalse(steps.contains { $0.command == "comment" }, "\(steps.map(\.command))")
    }

    /// 別のファイルのステップ(呼んだ共通関数の中)は、呼んだ側の範囲を閉じない = コメントは表示の行で1回だけ
    func testAStepFromAnotherFileDoesNotCloseTheRange() {
        let first = #line + 6
        let table = FTDescribeCommands(file: #filePath, byLine: [first: "開いてログインする", first + 1: "開いてログインする", first + 2: "開いてログインする"],
                                       rangeByLine: [first: first, first + 1: first, first + 2: first], displayByRange: [first: first + 2])
        var core: FTDriveCore?
        let steps = run(shared: [table]) {
            core = FTRuntime.requireCore(command: "test")
            "a".thisIs("a")
            core?.recordStep(description: "helper", status: .passed, file: "Other/Helper.swift", line: 3, command: "tap")
            "b".thisIs("b")
        }
        XCTAssertFalse(steps.contains { $0.command == "comment" }, "\(steps.map(\.command))")
        XCTAssertEqual(steps.filter { $0.comment == "開いてログインする" && !$0.continuesLine }.count, 1)
        XCTAssertNotNil(core)
    }

    /// procedure の中で自分の理由で飛ばしたステップは畳まない(⚠️ を出す)。不成立の ifCanSelect は分岐の結果なので畳む = 別のコマンドの形で確かめる
    func testASkipOfItsOwnInsideAProcedureIsShown() {
        var core: FTDriveCore?
        let steps = run {
            procedure("x") {
                core = FTRuntime.requireCore(command: "test")
                core?.recordStep(description: "select", status: .skipped("not visible"), file: "\(#filePath)", line: #line, command: "select")
            }
        }
        XCTAssertEqual(steps.first?.continuesLine, false)
        XCTAssertNotNil(core)
    }
}


extension DescribeCommandRuntimeTests {
    /// 複数行の verify(自分の行は中のステップの後に記録される): コメントは verify の行で1回だけ
    func testAMultiLineVerifyUnderACommentShowsItOnce() {
        let first = #line + 5
        let table = FTDescribeCommands(file: #filePath, byLine: [first: "合計が正しいこと", first + 1: "合計が正しいこと", first + 2: "合計が正しいこと"],
                                       rangeByLine: [first: first, first + 1: first, first + 2: first], displayByRange: [first: first])
        let steps = run(shared: [table]) {
            // (first)
            verify("合計") {
                "a".thisIs("a")
            }
        }
        XCTAssertFalse(steps.contains { $0.command == "comment" }, "\(steps.map(\.command))")
        XCTAssertEqual(steps.filter { $0.comment == "合計が正しいこと" && !$0.continuesLine }.count, 1)
    }

    /// 同じファイルの関数の中のステップ(行が範囲の外)でも範囲を閉じない = コメントは表示の行で1回だけ
    func testAStepOfASameFileHelperDoesNotCloseTheRange() {
        let first = #line + 5
        let table = rangeTable(first, 3, comment: "入力して確かめる")
        var core: FTDriveCore?
        let steps = run(shared: [table]) {
            core = FTRuntime.requireCore(command: "test")
            "a".thisIs("a")
            core?.recordStep(description: "helper", status: .passed, file: "\(#filePath)", line: 1, command: "tap")
            "b".thisIs("b")
        }
        XCTAssertFalse(steps.contains { $0.command == "comment" }, "\(steps.map(\.command))")
        XCTAssertEqual(steps.filter { $0.comment == "入力して確かめる" && !$0.continuesLine }.count, 1)
        XCTAssertNotNil(core)
    }

    /// ループの中の describeCommand の範囲は、周ごとの説明で出る(前の周の説明を引きずらない)
    func testADescribeCommandRangeInALoopUsesEachPassText() {
        let call = #line + 5
        let table = FTDescribeCommands(file: #filePath, byLine: [:],
                                       rangeByLine: [call + 1: call, call + 2: call], displayByRange: [call: call + 2])
        let steps = run(shared: [table]) {
            for name in ["A", "B"] {
                describeCommand("\(name)を選ぶ")
                name.thisIs(name)
                "ok".thisIs("ok")
            }
        }
        XCTAssertEqual(steps.map(\.comment), ["Aを選ぶ", "Aを選ぶ", "Bを選ぶ", "Bを選ぶ"])
        XCTAssertEqual(steps.map(\.continuesLine), [true, false, true, false])
    }

    /// 範囲の途中で失敗したら、打ち切りで飛んだ表示の行はコメントの行を重ねない(続き = 畳む)
    func testAfterAFailureTheSkippedDisplayLineIsFolded() {
        let first = #line + 5
        let table = rangeTable(first, 2, comment: "aとbを押す")
        var core: FTDriveCore?
        let steps = run(shared: [table]) {
            core = FTRuntime.requireCore(command: "test")
            core?.recordStep(description: "tap a", status: .failed("x"), file: "\(#filePath)", line: first, command: "tap")
            core?.scenarioAborted = true  // 失敗の後の打ち切り(perform が立てる)
            core?.recordStep(description: "tap b", status: .skipped("aborted"), file: "\(#filePath)", line: first + 1, command: "tap")
        }
        XCTAssertEqual(steps.prefix(2).map(\.continuesLine), [true, true])
        XCTAssertFalse(steps.contains { $0.command == "comment" })
        XCTAssertNotNil(core)
    }
}


extension DescribeCommandRuntimeTests {
    /// 範囲の途中のステップが自分の理由で飛んだら、そのスキップはコマンドの形で出し、範囲のコメントは区切りで1回だけ出す
    func testASkipOfItsOwnIsShownInCommandFormAndTheCommentOnce() {
        let first = #line + 5
        let table = rangeTable(first, 2, comment: "許可があれば押す")
        var core: FTDriveCore?
        let steps = run(shared: [table]) {
            core = FTRuntime.requireCore(command: "test")
            core?.recordStep(description: "ifCanSelect", status: .skipped("condition not met"), file: "\(#filePath)", line: first, command: "ifCanSelect")
        }
        XCTAssertNil(steps.first { $0.command == "ifCanSelect" }?.comment)
        XCTAssertEqual(steps.filter { $0.comment == "許可があれば押す" }.count, 1, "\(steps.map { "\($0.command ?? ""):\($0.comment ?? "")" })")
        XCTAssertNotNil(core)
    }

    /// 表示の行が飛ばしたブロックの中(深い後ろの行 = 走らない)なら、スキップの行でコメントを出し、区切りでもう1行出さない
    /// (区切りまで残すと、コメントが後の手順の後ろへずれて単独で並ぶ)
    func testASkipWhoseBlockHoldsTheDisplayLineShowsTheCommentOnItsRow() {
        let first = #line + 6
        let table = FTDescribeCommands(file: #filePath, byLine: [first: "許可があれば押す", first + 1: "許可があれば押す"],
                                       depthByLine: [first: 0, first + 1: 1], rangeByLine: [first: first, first + 1: first],
                                       displayByRange: [first: first + 1])
        var core: FTDriveCore?
        let steps = run(shared: [table]) {
            core = FTRuntime.requireCore(command: "test")
            core?.recordStep(description: "ifCanSelect", status: .skipped("condition not met"), file: "\(#filePath)", line: first, command: "ifCanSelect")
        }
        let rows = steps.map { "\($0.command ?? ""):\($0.comment ?? "")" }
        XCTAssertEqual(steps.first { $0.command == "ifCanSelect" }?.comment, "許可があれば押す", "\(rows)")
        XCTAssertFalse(steps.contains { $0.command == "comment" }, "\(rows)")
        XCTAssertNotNil(core)
    }

    /// 範囲の途中の自分の理由のスキップの後に表示の行が走ったら、コメントは表示の行の1回だけ(スキップの行に付けない)
    func testASkipOfItsOwnBeforeTheDisplayLineDoesNotPrintTheCommentTwice() {
        let first = #line + 5
        let table = rangeTable(first, 2, comment: "初回の案内が出ていれば閉じる")
        var core: FTDriveCore?
        let steps = run(shared: [table]) {
            core = FTRuntime.requireCore(command: "test")
            core?.recordStep(description: "ifCanSelect", status: .skipped("condition not met"), file: "\(#filePath)", line: first, command: "ifCanSelect")
            core?.recordStep(description: "tap", status: .passed, file: "\(#filePath)", line: first + 1, command: "tap")
        }
        let rows = steps.map { "\($0.command ?? ""):\($0.comment ?? "")" }
        XCTAssertEqual(steps.filter { $0.comment == "初回の案内が出ていれば閉じる" }.count, 1, "\(rows)")
        XCTAssertNil(steps.first { $0.command == "ifCanSelect" }?.comment, "\(rows)")
        XCTAssertEqual(steps.first { $0.command == "tap" }?.comment, "初回の案内が出ていれば閉じる", "\(rows)")
        XCTAssertFalse(steps.contains { $0.command == "comment" }, "\(rows)")
        XCTAssertNotNil(core)
    }
}


extension DescribeCommandRuntimeTests {
    /// describeCommand の範囲の最初の文が procedure でも、範囲を説明で開く = 範囲の後の文も説明で出る
    func testADescribeCommandRangeStartingWithAProcedureStillCoversTheRest() {
        let call = #line + 4
        let table = FTDescribeCommands(file: #filePath, byLine: [:], rangeByLine: [call + 1: call, call + 2: call],
                                       displayByRange: [call: call + 2], dynamicRanges: [call])
        let steps = run(shared: [table]) {
            describeCommand("ログイン A")
            procedure("p") { "a".thisIs("a") }
            "next".thisIs("next")
        }
        XCTAssertEqual(steps.last?.comment, "ログイン A")
        XCTAssertEqual(steps.last?.continuesLine, false)
        XCTAssertFalse(steps.contains { $0.command == "describeCommand" }, "1行に出し切らない: \(steps.map(\.command))")
    }

    /// ループで同じ describeCommand の範囲を開き直しても、表示の行が走らなかった前の周の説明は区切りで出る(消えない)
    func testAnEarlierPassDescriptionIsNotLostWhenReopened() {
        let call = #line + 5
        let table = FTDescribeCommands(file: #filePath, byLine: [:], rangeByLine: [call + 1: call, call + 2: call],
                                       displayByRange: [call: call + 2], dynamicRanges: [call])
        let steps = run(shared: [table]) {
            for (name, show) in [("A", false), ("B", true)] {
                describeCommand("\(name)を選ぶ")
                name.thisIs(name)
                if show { "ok".thisIs("ok") }
            }
        }
        XCTAssertTrue(steps.contains { $0.command == "comment" && $0.comment == "Aを選ぶ" }, "\(steps.map { "\($0.command ?? ""):\($0.comment ?? "")" })")
        XCTAssertTrue(steps.contains { $0.comment == "Bを選ぶ" && !$0.continuesLine })
    }
}

extension DescribeCommandRuntimeTests {
    private func rows(_ steps: [DSLStepRecord]) -> [String] {
        steps.map { "\($0.command ?? ""):\($0.comment ?? "-"):\($0.continuesLine ? "c" : "h")" }
    }

    /// procedure の中の注記つきの不成立の ifCanSelect は、procedure の名前を付けずコマンドの形で出す(締めの名前の行と2回出ない)
    func testANotedUnmetIfCanSelectInsideAProcedureIsShownInCommandForm() {
        var core: FTDriveCore?
        let steps = run {
            core = FTRuntime.requireCore(command: "test")
            procedure("p") {
                core?.recordStep(description: "ifCanSelect", status: .skipped(StepLogLayout.unmetBranchReason), file: "\(#filePath)", line: 0,
                                 command: "ifCanSelect", shownNote: "the element is behind a modal")
            }
        }
        let rows = steps.map { "\($0.command ?? ""):\($0.comment ?? "")" }
        XCTAssertNil(steps.first { $0.command == "ifCanSelect" }?.comment, "\(rows)")
        XCTAssertEqual(steps.filter { $0.comment == "p" }.count, 1, "名前の行は締めの1回だけ: \(rows)")
        XCTAssertNotNil(core)
    }

    /// procedure の中の注記なしの不成立の ifCanSelect は分岐の結果 = 畳む(行の続き・コメントは締めの名前の行の1回だけ)
    func testAnUnnotedUnmetIfCanSelectInsideAProcedureIsFolded() {
        var core: FTDriveCore?
        let steps = run {
            core = FTRuntime.requireCore(command: "test")
            procedure("p") {
                core?.recordStep(description: "ifCanSelect", status: .skipped(StepLogLayout.unmetBranchReason), file: "\(#filePath)", line: 0,
                                 command: "ifCanSelect")
            }
        }
        let branch = steps.first { $0.command == "ifCanSelect" }
        XCTAssertEqual(branch?.continuesLine, true, "\(rows(steps))")
        XCTAssertEqual(steps.filter { $0.comment == "p" && !$0.continuesLine }.count, 1, "名前の行は締めの1回だけ: \(rows(steps))")
        XCTAssertNotNil(core)
    }

    /// 注記つきで成功したステップは畳まない: 範囲の途中はコマンドの形(注記は note 欄)・表示の行はコメントの行にする(注記は連結しない = DR-283)
    func testANotedStepInsideARangeIsNotFolded() {
        let first = #line + 5
        let table = rangeTable(first, 2, comment: "戻って確かめる")
        var core: FTDriveCore?
        let steps = run(shared: [table]) {
            core = FTRuntime.requireCore(command: "test")
            core?.recordStep(description: "back", status: .passed, file: "\(#filePath)", line: first,
                             command: "back", shownNote: "the screen did not go back")
            core?.recordStep(description: "tap", status: .passed, file: "\(#filePath)", line: first + 1,
                             command: "tap", shownNote: "settled late")
        }
        XCTAssertNil(steps.first?.comment, "途中の注記つきはコマンドの形: \(rows(steps))")
        XCTAssertEqual(steps.first?.continuesLine, false)
        XCTAssertEqual(steps.last?.comment, "戻って確かめる", "注記はコメントに連結しない: \(rows(steps))")
        XCTAssertEqual(steps.last?.continuesLine, false)
        XCTAssertEqual(steps.map(\.note), ["the screen did not go back", "settled late"])
        XCTAssertEqual(steps.map(\.description), ["back", "tap"], "注記は説明に連結しない")
        XCTAssertNotNil(core)
    }

    /// 注記の無いステップは今までどおり畳む(注記つきだけが例外)
    func testAStepWithoutANoteIsStillFolded() {
        let first = #line + 5
        let table = rangeTable(first, 2, comment: "押して確かめる")
        var core: FTDriveCore?
        let steps = run(shared: [table]) {
            core = FTRuntime.requireCore(command: "test")
            core?.recordStep(description: "tap", status: .passed, file: "\(#filePath)", line: first, command: "tap")
            core?.recordStep(description: "tap", status: .passed, file: "\(#filePath)", line: first + 1, command: "tap")
        }
        XCTAssertEqual(steps.map(\.continuesLine), [true, false])
        XCTAssertEqual(steps.last?.comment, "押して確かめる")
        XCTAssertNotNil(core)
    }

    /// procedure の中の注記つきのステップは畳まず、コマンドの形で出す(注記は説明の括弧にある)。名前は締めの行に1回だけ
    func testANotedStepInsideAProcedureIsShownInCommandFormAndTheNameOnce() {
        let steps = run {
            procedure("ホームへ戻す") {
                let core = FTRuntime.requireCore(command: "test")
                core.recordStep(description: "back", status: .passed, file: "\(#filePath)", line: #line,
                                command: "back", shownNote: "the screen did not go back")
            }
        }
        XCTAssertNil(steps.first?.comment, "\(rows(steps))")
        XCTAssertEqual(steps.first?.continuesLine, false)
        XCTAssertEqual(steps.filter { $0.comment?.hasPrefix("ホームへ戻す") == true }.count, 1, "\(rows(steps))")
        XCTAssertEqual(steps.last?.comment, "ホームへ戻す")
    }

    /// 範囲の中の失敗が2つ(verify の中の検証 → verify の締め)でも、範囲のコメントの ❌ は1回。2つ目は verify の名前の行(コマンドの形)
    func testASecondFailureInARangeDoesNotRepeatTheComment() {
        let first = #line + 5
        let table = rangeTable(first, 2, comment: "合計を確かめる")
        var core: FTDriveCore?
        let steps = run(shared: [table]) {
            core = FTRuntime.requireCore(command: "test")
            core?.recordStep(description: "textIs", status: .failed("text does not equal"), file: "\(#filePath)", line: first, command: "textIs")
            core?.recordStep(description: "verify \"合計\"", status: .failed("合計"), file: "\(#filePath)", line: first + 1, command: "verify")
        }
        XCTAssertEqual(steps.filter { $0.comment == "合計を確かめる" }.count, 1, "\(rows(steps))")
        XCTAssertNil(steps.last?.comment)
        XCTAssertNotNil(core)
    }

    /// 節の外で procedure の中が失敗しても、呼んだ行の範囲を開かない(節の外はコメントを使わない)
    func testAFailureInsideAProcedureOutsideTheSectionsOpensNoRange() {
        let first = #line + 6
        let table = FTDescribeCommands(file: #filePath, byLine: [first: "手順をやり直す", first + 3: "手順をやり直す"],
                                       rangeByLine: [first: first, first + 3: first], displayByRange: [first: first + 3])
        var core: FTDriveCore?
        let steps = run(shared: [table], inAction: false) {
            core = FTRuntime.requireCore(command: "test")
            core?.runGroup("p", file: "\(#filePath)", line: first, closesInside: true) {
                core?.recordStep(description: "tap", status: .failed("not found"), file: "\(#filePath)", line: 1, command: "tap")
            }
        }
        XCTAssertFalse(steps.contains { $0.comment == "手順をやり直す" }, "\(rows(steps))")
    }

    /// 範囲の中の procedure が失敗したら、範囲は出したことにする = 後の表示の行のスキップで範囲のコメントを「走らなかった」と出し直さない
    func testAFailureInsideAProcedureOfARangeIsNotReprintedAsSkipped() {
        let first = #line + 6
        let table = FTDescribeCommands(file: #filePath, byLine: [first: "手順をやり直す", first + 3: "手順をやり直す"],
                                       rangeByLine: [first: first, first + 3: first], displayByRange: [first: first + 3])
        var core: FTDriveCore?
        let steps = run(shared: [table]) {
            core = FTRuntime.requireCore(command: "test")
            core?.runGroup("p", file: "\(#filePath)", line: first, closesInside: true) {
                core?.recordStep(description: "tap", status: .failed("not found"), file: "\(#filePath)", line: 1, command: "tap")
            }
            core?.scenarioAborted = true
            core?.recordStep(description: "tap", status: .skipped("aborted"), file: "\(#filePath)", line: first + 3, command: "tap")
        }
        XCTAssertFalse(steps.contains { $0.command == "comment" }, "\(rows(steps))")
        let reprinted = steps.filter { $0.comment == "手順をやり直す" && !$0.continuesLine }
        XCTAssertTrue(reprinted.isEmpty, "範囲のコメントを skipped の頭の行で出さない: \(rows(steps))")
    }

    /// 表示の行が走らないまま次の範囲が始まったら、前の範囲の説明だけの1行を次の範囲のステップより前に出す
    func testARangeWhoseDisplayLineDidNotRunClosesWhenTheNextRangeStarts() {
        let first = #line + 8
        let table = FTDescribeCommands(
            file: #filePath,
            byLine: [first: "A", first + 1: "A", first + 3: "B", first + 4: "B"],
            rangeByLine: [first: first, first + 1: first, first + 3: first + 3, first + 4: first + 3],
            displayByRange: [first: first + 1, first + 3: first + 4])
        var core: FTDriveCore?
        let steps = run(shared: [table]) {
            core = FTRuntime.requireCore(command: "test")
            core?.recordStep(description: "tap a", status: .passed, file: "\(#filePath)", line: first, command: "tap")
            core?.recordStep(description: "tap b1", status: .passed, file: "\(#filePath)", line: first + 3, command: "tap")
            core?.recordStep(description: "tap b2", status: .passed, file: "\(#filePath)", line: first + 4, command: "tap")
        }
        XCTAssertEqual(steps.map(\.command), ["tap", "comment", "tap", "tap"], "\(rows(steps))")
        XCTAssertEqual(steps[1].comment, "A")
        XCTAssertEqual(steps.filter { $0.comment == "A" && $0.command == "comment" }.count, 1)
        XCTAssertNotNil(core)
    }

    /// 範囲の最後の文(表示の行)が自分の理由でスキップしたら、コマンドの形で出し、範囲のコメントは区切りで1回だけ出す
    /// (コメントを skipped の1行にして、先に通ったステップを消さない)
    func testASkipOfTheDisplayLineItselfIsShownInCommandFormAndTheCommentOnce() {
        let first = #line + 5
        let table = rangeTable(first, 2, comment: "押して在れば閉じる")
        var core: FTDriveCore?
        let steps = run(shared: [table]) {
            core = FTRuntime.requireCore(command: "test")
            core?.recordStep(description: "tap", status: .passed, file: "\(#filePath)", line: first, command: "tap")
            core?.recordStep(description: "ifCanSelect", status: .skipped("condition not met"), file: "\(#filePath)", line: first + 1, command: "ifCanSelect")
        }
        XCTAssertNil(steps.first { $0.command == "ifCanSelect" }?.comment, "\(rows(steps))")
        XCTAssertEqual(steps.filter { $0.comment == "押して在れば閉じる" }.count, 2, "先の文の続きと区切りの1行: \(rows(steps))")
        XCTAssertEqual(steps.last?.command, "comment")
        XCTAssertNotNil(core)
    }

    /// 周回の本体の中の `//` の範囲は、周ごとに範囲の最後で出す(周の名前に畳まない)
    func testARangeInsideALoopBodyIsShownEachRoundAtItsLastStatement() {
        let call = #line + 4
        let table = FTDescribeCommands(file: #filePath, byLine: [call + 1: "開く", call + 2: "開く"],
                                       rangeByLine: [call + 1: call + 1, call + 2: call + 1], displayByRange: [call + 1: call + 2])
        var core: FTDriveCore?
        let steps = run(shared: [table]) {
            core = FTRuntime.requireCore(command: "test")
            for round in 1...2 {
                core?.runGroup("repeat \"#x\" #\(round)", file: "\(#filePath)", line: call, closesInside: false) {
                    core?.recordStep(description: "tap", status: .passed, file: "\(#filePath)", line: call + 1, command: "tap")
                    core?.recordStep(description: "tap", status: .passed, file: "\(#filePath)", line: call + 2, command: "tap")
                }
            }
        }
        XCTAssertEqual(steps.map(\.comment), ["開く", "開く", "開く", "開く"], "\(rows(steps))")
        XCTAssertEqual(steps.map(\.continuesLine), [true, false, true, false])
    }

    /// 周回の中の自分の理由のスキップは、周の名前に畳まずコマンドの形で出す。成功は今までどおり周の名前に畳む
    func testASkipOfItsOwnInsideALoopBodyIsShownInCommandForm() {
        var core: FTDriveCore?
        let steps = run {
            core = FTRuntime.requireCore(command: "test")
            core?.runGroup("repeat \"#x\" #1", file: "\(#filePath)", line: #line, closesInside: false) {
                core?.recordStep(description: "tap", status: .passed, file: "\(#filePath)", line: 1, command: "tap")
                core?.recordStep(description: "select", status: .skipped("not visible"), file: "\(#filePath)", line: 2, command: "select")
            }
        }
        XCTAssertEqual(steps.first?.comment, "repeat \"#x\" #1")
        XCTAssertEqual(steps.first?.continuesLine, true)
        XCTAssertNil(steps.last?.comment, "\(rows(steps))")
        XCTAssertEqual(steps.last?.continuesLine, false)
        XCTAssertNotNil(core)
    }
}

extension DescribeCommandRuntimeTests {
    /// まとまりの中の不成立の ifCanSelect でも、注記つきなら畳まずに自分の行(コマンドの形)で出す
    func testANotedUnmetIfCanSelectInsideAGroupIsNotFolded() {
        var core: FTDriveCore?
        let steps = run {
            core = FTRuntime.requireCore(command: "test")
            core?.runGroup("repeat \"#x\" #1", file: "\(#filePath)", line: #line, closesInside: false) {
                core?.recordStep(description: "ifCanSelect", status: .skipped("condition not met"), file: "\(#filePath)", line: 2,
                                 command: "ifCanSelect", shownNote: "the element is behind a modal")
            }
        }
        XCTAssertEqual(steps.last?.continuesLine, false, "\(rows(steps))")
        XCTAssertNil(steps.last?.comment, "\(rows(steps))")
        XCTAssertNotNil(core)
    }
}

private func step(_ core: FTDriveCore?, _ line: Int, _ status: StepResult.Status = .passed, command: String = "tap", file: String = #filePath) {
    core?.recordStep(description: command, status: status, file: file, line: line, command: command)
}

extension DescribeCommandRuntimeTests {
    /// 範囲の途中で同じファイルの下の方のヘルパー関数を呼んでも、ヘルパーの中のステップでは外の範囲を閉じない(説明だけの行を出して表示の行で開き直し、2回出ない)
    func testAHelperFunctionCalledInTheMiddleOfARangeDoesNotCloseIt() {
        let b = 1000
        let table = FTDescribeCommands(
            file: #filePath,
            byLine: [b: "ログインする", b + 1: "ログインする", b + 2: "ログインする", b + 31: "IDを入れて送る", b + 32: "IDを入れて送る"],
            rangeByLine: [b: b, b + 1: b, b + 2: b, b + 31: b + 31, b + 32: b + 31],
            displayByRange: [b: b + 2, b + 31: b + 32], endByRange: [b: b + 2, b + 31: b + 32],
            functionSpans: [b - 1: b + 20, b + 30: b + 40])
        var core: FTDriveCore?
        let steps = run(shared: [table]) {
            core = FTRuntime.requireCore(command: "test")
            step(core, b)
            step(core, b + 1, command: "login")
            step(core, b + 31)
            step(core, b + 32)
            step(core, b + 2, command: "exist")
        }
        XCTAssertFalse(steps.contains { $0.command == "comment" }, "\(rows(steps))")
        XCTAssertEqual(steps.filter { $0.comment == "ログインする" && !$0.continuesLine }.count, 1, "外の範囲は表示の行で1回: \(rows(steps))")
        XCTAssertEqual(steps.filter { $0.comment == "IDを入れて送る" && !$0.continuesLine }.count, 1, "\(rows(steps))")
    }

    /// 陽性対照: 同じ関数の中で範囲の終わりより後ろの別の範囲が始まったら、前の範囲は説明だけの1行で閉じる(閉じる条件が全部効かなくなっていないこと)
    func testARangeIsClosedByANextRangeOfTheSameFunction() {
        let b = 1100
        let table = FTDescribeCommands(
            file: #filePath,
            byLine: [b: "A", b + 1: "A", b + 3: "B", b + 4: "B"],
            rangeByLine: [b: b, b + 1: b, b + 3: b + 3, b + 4: b + 3],
            displayByRange: [b: b + 1, b + 3: b + 4], endByRange: [b: b + 1, b + 3: b + 4], functionSpans: [b - 1: b + 10])
        var core: FTDriveCore?
        let steps = run(shared: [table]) {
            core = FTRuntime.requireCore(command: "test")
            step(core, b)
            step(core, b + 3)
            step(core, b + 4)
        }
        XCTAssertEqual(steps.map(\.command), ["tap", "comment", "tap", "tap"], "\(rows(steps))")
    }

    /// verify の本体の for の中の `//` の範囲(ループの本体は外の範囲に入らない)のステップでは、外の範囲を閉じない
    func testARangeInsideAForLoopInAVerifyBodyDoesNotCloseTheOuterRange() {
        let b = 1200
        let table = FTDescribeCommands(
            file: #filePath,
            byLine: [b: "確かめる", b + 1: "確かめる", b + 2: "確かめる", b + 6: "確かめる", b + 3: "中", b + 4: "中"],
            rangeByLine: [b: b, b + 1: b, b + 2: b, b + 6: b, b + 3: b + 3, b + 4: b + 3],
            displayByRange: [b: b + 1, b + 3: b + 4], endByRange: [b: b + 6, b + 3: b + 4], functionSpans: [b - 1: b + 10])
        var core: FTDriveCore?
        let steps = run(shared: [table]) {
            core = FTRuntime.requireCore(command: "test")
            step(core, b)
            step(core, b + 3)
            step(core, b + 4)
            step(core, b + 1, command: "verify")
        }
        XCTAssertFalse(steps.contains { $0.command == "comment" }, "\(rows(steps))")
        XCTAssertEqual(steps.filter { $0.comment == "確かめる" && !$0.continuesLine }.count, 1, "\(rows(steps))")
    }

    /// 範囲に属さないステップでは閉じない(区切りで1回だけ出る)
    func testAStepOutsideAnyRangeDoesNotCloseAnOpenRange() {
        let first = #line + 5
        let table = FTDescribeCommands(file: #filePath, byLine: [first: "A", first + 1: "A"],
                                       rangeByLine: [first: first, first + 1: first], displayByRange: [first: first + 1])
        var core: FTDriveCore?
        let steps = run(shared: [table]) {
            core = FTRuntime.requireCore(command: "test")
            step(core, first)
            step(core, first + 50)
            step(core, first + 51)
        }
        XCTAssertEqual(steps.map(\.command), ["tap", "tap", "tap", "comment"], "\(rows(steps))")
    }

    /// 別のファイルのステップでは閉じない
    func testAStepOfAnotherFileDoesNotCloseAnOpenRangeEvenWithItsOwnRange() {
        let first = #line + 8
        let other = "/nonexistent/Other.swift"
        let table = FTDescribeCommands(file: #filePath, byLine: [first: "A", first + 1: "A"],
                                       rangeByLine: [first: first, first + 1: first], displayByRange: [first: first + 1])
        let otherTable = FTDescribeCommands(file: other, byLine: [first + 40: "O", first + 41: "O"],
                                            rangeByLine: [first + 40: first + 40, first + 41: first + 40], displayByRange: [first + 40: first + 41])
        var core: FTDriveCore?
        let steps = run(shared: [table, otherTable]) {
            core = FTRuntime.requireCore(command: "test")
            step(core, first)
            step(core, first + 40, file: other)
            step(core, first + 41, file: other)
        }
        XCTAssertEqual(steps.map(\.command), ["tap", "tap", "tap", "comment"], "\(rows(steps))")
        XCTAssertEqual(steps.last?.comment, "A")
    }

    /// 表示の行が `android { }` の中(今の OS で走らない)なら、範囲の説明は区切りで1回だけ出る
    func testARangeWhoseDisplayLineIsInsideAnOtherPlatformBlockIsShownAtTheBoundary() {
        let first = #line + 4
        let table = FTDescribeCommands(file: #filePath, byLine: [first: "A", first + 1: "A", first + 2: "A"],
                                       rangeByLine: [first: first, first + 1: first, first + 2: first], displayByRange: [first: first + 2])
        let steps = run(shared: [table]) {
            "a".thisIs("a")
            android {
                "b".thisIs("b")
            }
        }
        XCTAssertEqual(steps.map(\.command), ["thisIs", "comment"], "\(rows(steps))")
        XCTAssertEqual(steps.last?.comment, "A")
    }

    /// ループの本体の中の失敗は、ループを呼んだ行の範囲も失敗にする(その後のループの行が範囲のコメントを成功で出さない)
    func testAFailureInsideALoopBodyFailsTheRangeOfTheLoopCall() {
        let call = 1300
        let table = FTDescribeCommands(
            file: #filePath,
            byLine: [call - 1: "繰り返す", call: "繰り返す", call + 10: "中", call + 11: "中"],
            rangeByLine: [call - 1: call - 1, call: call - 1, call + 10: call + 10, call + 11: call + 10],
            displayByRange: [call - 1: call, call + 10: call + 11], endByRange: [call - 1: call + 12, call + 10: call + 11],
            functionSpans: [call - 5: call + 20])
        var core: FTDriveCore?
        let steps = run(shared: [table]) {
            core = FTRuntime.requireCore(command: "test")
            core?.runGroup("repeat #1", file: #filePath, line: call, closesInside: false) {
                step(core, call + 10)
                step(core, call + 11, .failed("not found"))
            }
            step(core, call, command: "repeatWhileCanSelect")
        }
        let shownAsPassed = steps.contains { record in
            if case .passed = record.status { return record.comment == "繰り返す" && !record.continuesLine }
            return false
        }
        XCTAssertFalse(shownAsPassed, "ループの行が範囲のコメントを成功で出さない: \(rows(steps))")
    }

    /// 自分の理由のスキップで表示の行が走らなかった周は、その周の出口で説明だけの1行を出す(次の周に持ち越して、ループの後ろで1回だけ出さない)
    func testARangeOfALoopRoundWhoseDisplayLineSkippedIsShownAtTheEndOfThatRound() {
        let call = 1400
        let table = FTDescribeCommands(
            file: #filePath, byLine: [call + 1: "開く", call + 2: "開く"],
            rangeByLine: [call + 1: call + 1, call + 2: call + 1], displayByRange: [call + 1: call + 2],
            endByRange: [call + 1: call + 2], functionSpans: [call - 5: call + 20])
        var core: FTDriveCore?
        let steps = run(shared: [table]) {
            core = FTRuntime.requireCore(command: "test")
            for round in 1...2 {
                core?.runGroup("repeat #\(round)", file: #filePath, line: call, closesInside: false) {
                    step(core, call + 1)
                    step(core, call + 2, .skipped("not visible"), command: "select")
                }
            }
        }
        XCTAssertEqual(steps.map(\.command), ["tap", "select", "comment", "tap", "select", "comment"], "\(rows(steps))")
    }

    /// ループの中のループ: 内側の周ごとに範囲の最後で出る(外側の周の出口で閉じる範囲と混ざらない)
    func testARangeInsideANestedLoopIsShownEachInnerRound() {
        let call = 1500
        let table = FTDescribeCommands(
            file: #filePath, byLine: [call + 11: "開く", call + 12: "開く"],
            rangeByLine: [call + 11: call + 11, call + 12: call + 11], displayByRange: [call + 11: call + 12],
            endByRange: [call + 11: call + 12], functionSpans: [call - 5: call + 20])
        var core: FTDriveCore?
        let steps = run(shared: [table]) {
            core = FTRuntime.requireCore(command: "test")
            for outer in 1...2 {
                core?.runGroup("outer #\(outer)", file: #filePath, line: call, closesInside: false) {
                    for inner in 1...2 {
                        core?.runGroup("inner #\(inner)", file: #filePath, line: call + 5, closesInside: false) {
                            step(core, call + 11)
                            step(core, call + 12)
                        }
                    }
                }
            }
        }
        XCTAssertEqual(steps.filter { $0.comment == "開く" && !$0.continuesLine }.count, 4, "\(rows(steps))")
        XCTAssertFalse(steps.contains { $0.command == "comment" }, "\(rows(steps))")
    }

    /// ループの中の procedure は、中のステップを畳み、範囲の説明を別に出さない(procedure だけを覆う `//` は出ない = 現時点の制約)
    func testAProcedureInsideALoopBodyFoldsItsSteps() {
        let call = 1600
        var core: FTDriveCore?
        let steps = run {
            core = FTRuntime.requireCore(command: "test")
            core?.runGroup("repeat #1", file: #filePath, line: call, closesInside: false) {
                core?.runGroup("手順", file: #filePath, line: call + 1, closesInside: true) {
                    step(core, call + 2)
                }
            }
        }
        XCTAssertEqual(steps.map(\.continuesLine), [true], "\(rows(steps))")
        XCTAssertFalse(steps.contains { $0.command == "comment" }, "\(rows(steps))")
    }
}

/// デバイスに触れるコマンドを呼ばないテスト用(thisIs 系・describeCommand・procedure だけを使う)
final class NoDeviceDriver: AppDriver {
    func status() async throws -> StatusResponse {
        StatusResponse(ready: true, device: "stub", osVersion: "-", sessionBundleID: nil)
    }
    func install(packagePath: String) async throws -> String? { nil }
    func uninstall(bundleID: String) async throws {}
    func isAppForeground(bundleID: String) async throws -> Bool { false }
    func launch(bundleID: String) async throws {}
    func clearAppData(bundleID: String) async throws {}
    func snapshot() async throws -> SnapshotResponse {
        SnapshotResponse(sessionBundleID: nil, screen: FTRect(x: 0, y: 0, width: 400, height: 800),
                         elements: [], truncatedCount: 0)
    }
    func tap(ref: Int) async throws {}
    func tap(x: Double, y: Double) async throws {}
    func type(ref: Int?, text: String) async throws {}
    func clearInput(ref: Int?) async throws {}
    func swipe(_ direction: FTSwipeDirection) async throws {}
    func press(ref: Int, duration: Double) async throws {}
    func screenshot() async throws -> Data { Data() }
    func terminate() async throws {}

}

extension DescribeCommandRuntimeTests {
    /// 範囲が procedure の呼び出しで終わる describeCommand は、その周の procedure の前に1行で出る
    /// (範囲を開いたままにすると締めの行が範囲を通らず、全周の説明が節の終わりに並んだ)
    func testDescribeCommandRangeEndingAtAProcedurePrintsBeforeItEachRound() {
        let first = #line + 6
        let table = FTDescribeCommands(file: #filePath, byLine: [:],
                                       rangeByLine: [first: first, first + 1: first], displayByRange: [first: first + 1],
                                       dynamicRanges: [first])
        let steps = run(shared: [table]) {
            for i in 1...2 {
                describeCommand("説明\(i)")
                procedure("手順\(i)") {
                    "a".thisIs("a")
                }
            }
        }
        let shown = steps.filter { !$0.continuesLine }.map { "\($0.command ?? ""):\($0.comment ?? "")" }
        XCTAssertEqual(shown, ["describeCommand:説明1", "procedure:手順1", "describeCommand:説明2", "procedure:手順2"])
        XCTAssertFalse(steps.contains { $0.command == "comment" }, "\(steps.map(\.command))")
    }
}


extension DescribeCommandRuntimeTests {
    /// 範囲の途中でシナリオを打ち切るスキップ(この端末では対象外)は、範囲のコメントをそのスキップの行で出す
    /// (表示の行も区切りも来ないので、コマンドの形にするとコメントが1度も出ない)
    func testASkipThatEndsTheScenarioKeepsTheRangeComment() {
        let first = #line + 5
        let table = rangeTable(first, 2, comment: "折りたたみを確かめる")
        var core: FTDriveCore?
        let steps = run(shared: [table]) {
            core = FTRuntime.requireCore(command: "test")
            core?.skipScenarioNotApplicable(description: "unfold", command: "unfold", reason: "not foldable",
                                            file: #filePath, line: UInt(first))
        }
        let rows = steps.map { "\($0.command ?? ""):\($0.comment ?? "")" }
        XCTAssertEqual(steps.first { $0.command == "unfold" }?.comment, "折りたたみを確かめる", "\(rows)")
        XCTAssertNotNil(core)
    }

    /// describeCommand の範囲が procedure を2つ覆う(表示の行 = 後ろの procedure)とき、説明は節の終わりでなく各周の後ろの procedure の後に出る
    func testDescribeCommandRangeOverTwoProceduresPrintsEachRound() {
        let first = #line + 6
        let table = FTDescribeCommands(file: #filePath, byLine: [:],
                                       rangeByLine: [first: first, first + 1: first, first + 4: first], displayByRange: [first: first + 4],
                                       dynamicRanges: [first])
        let steps = run(shared: [table]) {
            for i in 1...2 {
                describeCommand("説明\(i)")
                procedure("前\(i)") {
                    "a".thisIs("a")
                }
                procedure("後\(i)") {
                    "b".thisIs("b")
                }
            }
        }
        let shown = steps.filter { !$0.continuesLine }.map { "\($0.command ?? ""):\($0.comment ?? "")" }
        XCTAssertEqual(shown, ["procedure:前1", "procedure:後1", "comment:説明1", "procedure:前2", "procedure:後2", "comment:説明2"], "\(shown)")
    }
}

extension DescribeCommandRuntimeTests {
    /// ループを持つヘルパーが呼び手より上に定義されていても、その周の出口で呼び手の開いている範囲を閉じない(閉じるのはループと同じ関数の範囲だけ)
    func testALoopInAHelperAboveTheCallerDoesNotCloseTheCallersRange() {
        let b = 1600
        let table = FTDescribeCommands(
            file: #filePath,
            byLine: [b + 50: "呼び手", b + 51: "呼び手", b + 52: "呼び手"],
            rangeByLine: [b + 50: b + 50, b + 51: b + 50, b + 52: b + 50],
            displayByRange: [b + 50: b + 52], endByRange: [b + 50: b + 52],
            functionSpans: [b: b + 20, b + 40: b + 60])
        var core: FTDriveCore?
        let steps = run(shared: [table]) {
            core = FTRuntime.requireCore(command: "test")
            step(core, b + 50)
            core?.runGroup("repeat #1", file: #filePath, line: b + 5, closesInside: false) {
                step(core, b + 10)
            }
            step(core, b + 51)
            step(core, b + 52)
        }
        XCTAssertFalse(steps.contains { $0.command == "comment" }, "\(rows(steps))")
        XCTAssertEqual(steps.filter { $0.comment == "呼び手" && !$0.continuesLine }.count, 1, "\(rows(steps))")
    }

    /// 前の範囲(表示の行が走らなかった)を procedure の呼び出しで閉じるとき、説明だけの行は procedure の外の行になる(中に入るとレポートが畳んで消す)
    func testAProcedureCallClosesAnEarlierRangeOutsideItself() {
        let b = 1700
        let table = FTDescribeCommands(
            file: #filePath,
            byLine: [b: "A", b + 1: "A", b + 3: "B", b + 4: "B"],
            rangeByLine: [b: b, b + 1: b, b + 3: b + 3, b + 4: b + 3],
            displayByRange: [b: b + 1, b + 3: b + 4], endByRange: [b: b + 1, b + 3: b + 4],
            functionSpans: [b - 1: b + 10, b + 29: b + 40])
        var core: FTDriveCore?
        let steps = run(shared: [table]) {
            core = FTRuntime.requireCore(command: "test")
            step(core, b)
            core?.runGroup("p", file: #filePath, line: b + 3, closesInside: true) {
                step(core, b + 30)
            }
            step(core, b + 4)
        }
        let comment = steps.firstIndex { $0.command == "comment" }
        XCTAssertEqual(comment, 1, "procedure の中の行より前に出る: \(rows(steps))")
        XCTAssertEqual(comment.map { steps[$0].comment }, "A")
        XCTAssertEqual(comment.map { steps[$0].continuesLine }, false, "\(rows(steps))")
    }

    /// 周回の中でも、表示の行が走らなかった範囲は次の範囲が始まった所で閉じる(周の出口まで遅らせて次の範囲の後ろへずらさない)
    func testARangeInsideALoopBodyClosesWhenTheNextRangeStarts() {
        let call = 1800
        let table = FTDescribeCommands(
            file: #filePath,
            byLine: [call + 1: "A", call + 2: "A", call + 4: "B", call + 5: "B"],
            rangeByLine: [call + 1: call + 1, call + 2: call + 1, call + 4: call + 4, call + 5: call + 4],
            displayByRange: [call + 1: call + 2, call + 4: call + 5], endByRange: [call + 1: call + 2, call + 4: call + 5],
            functionSpans: [call - 5: call + 20])
        var core: FTDriveCore?
        let steps = run(shared: [table]) {
            core = FTRuntime.requireCore(command: "test")
            core?.runGroup("repeat #1", file: #filePath, line: call, closesInside: false) {
                step(core, call + 1)
                step(core, call + 4)
                step(core, call + 5)
            }
        }
        XCTAssertEqual(steps.map(\.command), ["tap", "comment", "tap", "tap"], "\(rows(steps))")
        XCTAssertEqual(steps[1].comment, "A")
    }

    /// procedure の本体(同じ関数のクロージャ)の中のステップが自分の範囲を持っていても、そこでは前の範囲を閉じない
    /// (閉じた行が procedure の中の行になるとレポートが畳んで消す)。閉じるのは procedure の外
    func testAStepInsideAProcedureBodyDoesNotCloseAnEarlierRange() {
        let b = 1900
        let table = FTDescribeCommands(
            file: #filePath,
            byLine: [b + 1: "A", b + 2: "A", b + 5: "B", b + 6: "B", b + 8: "C"],
            rangeByLine: [b + 1: b + 1, b + 2: b + 1, b + 5: b + 5, b + 6: b + 5, b + 8: b + 8],
            displayByRange: [b + 1: b + 2, b + 5: b + 6, b + 8: b + 8], endByRange: [b + 1: b + 2, b + 5: b + 6, b + 8: b + 8],
            functionSpans: [b: b + 20])
        var core: FTDriveCore?
        let steps = run(shared: [table]) {
            core = FTRuntime.requireCore(command: "test")
            step(core, b + 1)
            core?.runGroup("p", file: #filePath, line: b + 4, closesInside: true) {
                step(core, b + 5)
                step(core, b + 6)
            }
            step(core, b + 8)
        }
        let comment = steps.firstIndex { $0.command == "comment" && $0.comment == "A" }
        XCTAssertNotNil(comment, "\(rows(steps))")
        XCTAssertEqual(comment.map { steps[$0].continuesLine }, false, "procedure の外の行: \(rows(steps))")
        XCTAssertGreaterThan(comment ?? 0, 2, "procedure の中のステップより後: \(rows(steps))")
    }

    /// 1行でつないだ呼び出しの後ろが失敗したら、同じコメントは ❌ の1行だけ(頭の ✅ を先に出さない)。成功なら ✅ の1行
    func testAChainedCallOnACommentedLineIsShownOnceAtItsLastCommand() {
        let b = 2000
        let table = FTDescribeCommands(file: #filePath, byLine: [b: "結果を確かめる"], chainTailByLine: [b: "textIs"])
        var core: FTDriveCore?
        let failed = run(shared: [table]) {
            core = FTRuntime.requireCore(command: "test")
            step(core, b, command: "select")
            step(core, b, .failed("text does not equal"), command: "textIs")
        }
        XCTAssertEqual(failed.filter { $0.comment == "結果を確かめる" && !($0.continuesLine && Self.isPassed($0)) }.count, 1, "\(rows(failed))")
        XCTAssertEqual(failed.first?.continuesLine, true, "頭の select は畳む: \(rows(failed))")
        let passed = run(shared: [table]) {
            core = FTRuntime.requireCore(command: "test")
            step(core, b, command: "select")
            step(core, b, command: "textIs")
        }
        XCTAssertEqual(passed.map(\.continuesLine), [true, false], "\(rows(passed))")
    }

    /// 範囲の表示の行がつないだ呼び出しでも同じ: 後ろの失敗は ❌ の1行だけ。頭の select だけで止まっても、説明は区切りで出る(消えない)
    func testAChainedCallOnARangeDisplayLineIsShownOnceAtItsLastCommand() {
        let b = 2100
        let table = FTDescribeCommands(file: #filePath, byLine: [b: "A", b + 1: "A"], rangeByLine: [b: b, b + 1: b],
                                       displayByRange: [b: b + 1], chainTailByLine: [b + 1: "textIs"])
        var core: FTDriveCore?
        let failed = run(shared: [table]) {
            core = FTRuntime.requireCore(command: "test")
            step(core, b)
            step(core, b + 1, command: "select")
            step(core, b + 1, .failed("text does not equal"), command: "textIs")
        }
        XCTAssertEqual(failed.filter { $0.comment == "A" && !($0.continuesLine && Self.isPassed($0)) }.count, 1, "\(rows(failed))")
        let headOnly = run(shared: [table]) {
            core = FTRuntime.requireCore(command: "test")
            step(core, b)
            step(core, b + 1, command: "select")
        }
        XCTAssertEqual(headOnly.filter { $0.command == "comment" && $0.comment == "A" }.count, 1, "区切りで説明が出る: \(rows(headOnly))")
    }

    /// 頭が自分の行で出たら(失敗で打ち切り・注記つき)、後ろのコマンドは続き = 同じコメントは1行だけ(範囲の外と、範囲の表示の行)
    func testAChainWhoseHeadIsShownOnItsOwnDoesNotShowTheCommentAgain() {
        let b = 2200
        let single = FTDescribeCommands(file: #filePath, byLine: [b: "結果を確かめる"], chainTailByLine: [b: "textIs"])
        let ranged = FTDescribeCommands(file: #filePath, byLine: [b: "A", b + 1: "A"], rangeByLine: [b: b, b + 1: b],
                                        displayByRange: [b: b + 1], chainTailByLine: [b + 1: "textIs"])
        func shownRows(_ steps: [DSLStepRecord], _ comment: String) -> Int {
            steps.filter { $0.comment?.hasPrefix(comment) == true && !($0.continuesLine && ($0.status.isPassedOrSkipped)) }.count
        }
        var core: FTDriveCore?
        for (table, line, comment) in [(single, b, "結果を確かめる"), (ranged, b + 1, "A")] {
            let aborted = run(shared: [table]) {
                core = FTRuntime.requireCore(command: "test")
                if line != b { step(core, b) }
                step(core, line, .failed("not found"), command: "exist")
                core?.scenarioAborted = true
                step(core, line, .skipped("aborted"), command: "textIs")
            }
            XCTAssertEqual(shownRows(aborted, comment), 1, "打ち切り: \(rows(aborted))")
            let noted = run(shared: [table]) {
                core = FTRuntime.requireCore(command: "test")
                if line != b { step(core, b) }
                core?.recordStep(description: "findImage", status: .passed, file: "\(#filePath)", line: line, command: "findImage", shownNote: "distance 0.05")
                step(core, line, command: "tap")
            }
            XCTAssertEqual(shownRows(noted, comment), 1, "注記つきの頭: \(rows(noted))")
        }
    }

    /// 表示の行の頭が代替で解決して出たら、後ろの成功は続き(同じコメントを2行にしない)。範囲の外で計測した頭は畳まない(計測値の行を残す)
    func testAChainWhoseHeadIsShownByFallbackOrMeasurementKeepsOneCommentAndTheMeasuredRow() {
        let b = 2300
        let ranged = FTDescribeCommands(file: #filePath, byLine: [b: "A", b + 1: "A"], rangeByLine: [b: b, b + 1: b],
                                        displayByRange: [b: b + 1], chainTailByLine: [b + 1: "textIs"])
        var core: FTDriveCore?
        let fallback = run(shared: [ranged]) {
            core = FTRuntime.requireCore(command: "test")
            step(core, b)
            step(core, b + 1, .passedViaFallback(FlowLocator(id: "new")), command: "select")
            step(core, b + 1, command: "textIs")
        }
        XCTAssertEqual(fallback.filter { $0.comment == "A" && !($0.continuesLine && Self.isPassed($0)) }.count, 1, "\(rows(fallback))")
        let single = FTDescribeCommands(file: #filePath, byLine: [b + 10: "ログインする"], chainTailByLine: [b + 10: "textIs"])
        let measured = run(shared: [single]) {
            core = FTRuntime.requireCore(command: "test")
            core?.recordStep(description: "tap", status: .passed, file: "\(#filePath)", line: b + 10, command: "tap",
                             response: ResponseMeasurementRecord(busyBeforeAction: false, quietWaitMs: 5, firstFrameMs: 40,
                                                                 firstFrameMissing: nil, downTimeMs: 10))
            step(core, b + 10, command: "textIs")
        }
        XCTAssertEqual(measured.first?.continuesLine, false, "計測した頭は畳まない: \(rows(measured))")
        XCTAssertEqual(measured.filter { $0.comment == "ログインする" && !($0.continuesLine && Self.isPassed($0)) }.count, 1, "\(rows(measured))")
    }

    private static func isPassed(_ record: DSLStepRecord) -> Bool { if case .passed = record.status { return true }; return false }
}

private extension StepResult.Status {
    var isPassedOrSkipped: Bool {
        switch self { case .passed, .skipped: return true; default: return false }
    }
}
