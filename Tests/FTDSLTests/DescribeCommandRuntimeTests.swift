// describeCommand と @DescribeCommands の表(DR-273)の実行時の解決: 予約は次のステップが消費し、`//` の表より優先する・
// 使われなかった予約は区切りで説明だけの1行(command "describeCommand")になる・procedure の前の予約は procedure に当てない・
// クラスの表に無い行は @DescribeCommands の共有の表から引く

import XCTest
@testable import FTDSL
import FTCore

final class DescribeCommandRuntimeTests: XCTestCase {

    fileprivate func run(shared: [FTDescribeCommands] = [], _ body: @escaping () -> Void) -> [DSLStepRecord] {
        let core = FTDriveCore(driver: NoDeviceDriver(), platform: "ios", app: "com.example.app",
                               scenarioID: "T.S0010", scenarioTitle: "t",
                               delegate: nil, healingEnabled: false, tunables: RunTunables(), dryRun: false,
                               fingerprintCacheURL: URL(fileURLWithPath: NSTemporaryDirectory())
                                   .appendingPathComponent("ft-step-comment-\(UUID().uuidString).json"),
                               emit: { _ in })
        core.sharedDescribeCommands = shared
        FTRuntime.bootstrap(core: core, dslThread: Thread.current)
        defer { FTRuntime.tearDown() }
        scenario { scene(1, "s") { action { body() } } }
        return core.finalRecord.scenes.flatMap(\.steps)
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
    func testDepthFallsBackToTheSharedTableForTheSameFile() {
        let line = #line + 11
        let classTable = FTDescribeCommands(file: #filePath, byLine: [1: "x"], depthByLine: [2: 1])
        let shared = FTDescribeCommands(file: #filePath, byLine: [:], depthByLine: [line: 2])
        let core = FTDriveCore(driver: NoDeviceDriver(), platform: "ios", app: "com.example.app",
                               scenarioID: "T.S0010", scenarioTitle: "t", delegate: nil, healingEnabled: false,
                               tunables: RunTunables(), dryRun: false, fingerprintCacheURL: URL(fileURLWithPath: NSTemporaryDirectory())
                                   .appendingPathComponent("ft-describe-\(UUID().uuidString).json"), emit: { _ in })
        core.describeCommands = classTable
        core.sharedDescribeCommands = [shared]
        FTRuntime.bootstrap(core: core, dslThread: Thread.current)
        defer { FTRuntime.tearDown() }
        scenario { scene(1, "s") { action { "a".thisIs("a") } } }
        XCTAssertEqual(core.finalRecord.scenes.flatMap(\.steps).map(\.depth), [2])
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

    /// procedure の中で自分の理由で飛ばしたステップは畳まない(⚠️ を出す)
    func testASkipOfItsOwnInsideAProcedureIsShown() {
        var core: FTDriveCore?
        let steps = run {
            procedure("x") {
                core = FTRuntime.requireCore(command: "test")
                core?.recordStep(description: "ifCanSelect", status: .skipped("condition not met"), file: "\(#filePath)", line: #line, command: "ifCanSelect")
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

/// デバイスに触れるコマンドを呼ばないテスト用(thisIs 系・describeCommand・procedure だけを使う)
private final class NoDeviceDriver: AppDriver {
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
