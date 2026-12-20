// if 文の表(DR-284): if / else if / else の本体の行・条件のソース・直前のコメント・本体に DSL のコマンドがあるか、
// if 文と ifCanSelect が範囲を作らないこと(直前のコメントは見出しの行のもの = 中のステップを覆わない)。
// 表に載るのは condition / action / expectation の中の if だけ = 各テストは関数の本体を同じ行の `action {` で包む(行番号を変えない)

import SwiftParser
import SwiftSyntax
import SwiftSyntaxMacroExpansion
import SwiftSyntaxMacros
import XCTest
@testable import FTDSLMacros

final class IfChainCollectorTests: XCTestCase {

    private func parse(_ text: String) throws -> (cls: ClassDeclSyntax, context: BasicMacroExpansionContext) {
        let source = Parser.parse(source: text)
        let context = BasicMacroExpansionContext(
            sourceFiles: [source: .init(moduleName: "M", fullFilePath: "/tmp/A.swift")])
        return (try XCTUnwrap(source.statements.first?.item.as(ClassDeclSyntax.self)), context)
    }

    private func coverage(_ text: String) throws -> DescribeCommandCollector.Coverage {
        let (cls, context) = try parse(text)
        return DescribeCommandCollector.coverage(within: cls.memberBlock, context: context)
    }

    func testIfElseIfElseChainCarriesBranchLinesConditionsAndTheCommentAbove() throws {
        let result = try coverage("""
        @TestClass
        class A {
            func S0010() { action {
                tap("#a")
                // ログイン画面なら
                if exist("#login") {
                    tap("#user")
                } else if flag {
                    tap("#b")
                } else {
                    tap("#c")
                }
                tap("#z")
            } }
        }
        """)
        XCTAssertEqual(result.ifChains, [
            .init(line: 6, end: 12, scopeStart: 3, scopeEnd: 13, comment: "ログイン画面なら", hasFinalElse: true, branches: [
                .init(condition: "exist(\"#login\")", start: 7, end: 7, hasCommands: true, surelyRecords: true, containsLoop: false),
                .init(condition: "flag", start: 9, end: 9, hasCommands: true, surelyRecords: true, containsLoop: false),
                .init(condition: "", start: 11, end: 11, hasCommands: true, surelyRecords: true, containsLoop: false),
            ], repeatable: true),  // 素材の関数は @Test を持たない = 何度も呼ばれうる本体
        ])
    }

    /// 本体に DSL のコマンドを1つも含まない if は載せない(枝が走ってもステップが記録されない = 真でも偽に見える)。
    /// 値を返すだけ・ブロックの動かし方だけを変える名前は数えない
    func testAnIfWithoutRecordingCommandsIsNotListed() throws {
        let result = try coverage("""
        @TestClass
        class A {
            func S0010() { action {
                if flag {
                    count += 1
                }
                if flag {
                    let id = account("a")
                    withScrollDown { }
                    ios { }
                }
                if flag {
                    helper()
                } else {
                    tap("#a")
                }
            } }
        }
        """)
        XCTAssertEqual(result.ifChains.map(\.line), [12])
        XCTAssertEqual(result.ifChains.first?.branches.map(\.hasCommands), [false, true])
    }

    func testNestedIfsAndIfsInLoopsAreListedWithTheirEnclosingBody() throws {
        let result = try coverage("""
        @TestClass
        class A {
            func S0010() { action {
                for i in 0..<3 {
                    tap("#a")
                    if flag {
                        if inner {
                            tap("#b")
                        }
                    }
                }
            } }
        }
        """)
        XCTAssertEqual(result.ifChains.map(\.line), [6, 7])
        XCTAssertEqual(result.ifChains.map(\.scopeStart), [4, 6], "ループの本体・外の if の本体の波括弧の行")
        XCTAssertEqual(result.ifChains.map(\.scopeEnd), [10, 9], "同じ本体の最後の文の末尾行")
        XCTAssertEqual(result.ifChains.map(\.end), [10, 9])
    }

    /// if より後ろのループの文全体の範囲を持つ(@Test の本体 = 1回しか通らない)
    func testLaterLoopsAreListedWhenTheIfIsInATestBody() throws {
        let result = try coverage("""
        @TestClass
        class A {
            @Test("t") func S0010() { action {
                if flag { tap("#a") }
                for i in 0..<3 {
                    tap("#b")
                }
                while readMemo("k") != "done" {
                    tap("#c")
                }
            } }
        }
        """)
        XCTAssertEqual(result.ifChains.map(\.laterLoops), [[5...7, 8...10]], "while の条件の行も範囲に入る")
    }

    /// if が囲むループの中・@Test でない関数(複数回呼ばれうる)の中なら、後ろのループの範囲を持たない
    func testLaterLoopsAreEmptyWhenTheIfCanBePassedAgain() throws {
        let inLoop = try coverage("""
        @TestClass
        class A {
            @Test("t") func S0010() { action {
                for j in 0..<2 {
                    if flag { tap("#a") }
                    for i in 0..<3 {
                        tap("#b")
                    }
                }
            } }
        }
        """)
        XCTAssertEqual(inLoop.ifChains.map(\.laterLoops), [[]])
        let inHelper = try coverage("""
        @TestClass
        class A {
            func helper() { action {
                if flag { tap("#a") }
                for i in 0..<3 {
                    tap("#b")
                }
            } }
        }
        """)
        XCTAssertEqual(inHelper.ifChains.map(\.laterLoops), [[]])
    }

    /// 節のクロージャも囲む本体(偽の検出が節をまたがない = 次の節の最初のステップの直前に前の節の if の見出しを出さない)
    func testTheSectionClosureIsTheEnclosingBody() throws {
        let result = try coverage("""
        @TestClass
        class A {
            func S0010() {
                scenario {
                    scene(1, "t") {
                        action {
                            if flag { tap("#a") }
                        }
                    }
                }
            }
        }
        """)
        XCTAssertEqual(result.ifChains.map(\.scopeStart), [6])
        XCTAssertEqual(result.ifChains.map(\.scopeEnd), [7])
    }

    /// condition / action / expectation の外の if は載せない(ユーザー決定。scene の本体・関数の本体・フック・節の中で宣言した関数)
    func testIfsOutsideConditionActionExpectationAreNotListed() throws {
        let result = try coverage("""
        @TestClass
        class A {
            func S0010() {
                if flag { tap("#a") }
                scenario {
                    scene(1, "t") {
                        if flag { tap("#b") }
                        condition { if flag { tap("#c") } }
                        action {
                            func helper() { if flag { tap("#d") } }
                            if flag { tap("#e") }
                        }
                        expectation { withScrollDown { if flag { tap("#f") } } }
                    }
                }
            }
        }
        """)
        XCTAssertEqual(result.ifChains.map(\.line), [8, 11, 13])
    }

    /// 枝が走れば必ず記録されるか: 直下の文のコマンドは必ず・入れ子の if / ループ / クロージャの中・飛び出しの後ろは必ずではない。ループの有無。入れ子の if(`if c`)も自分の表を持つ
    func testSurelyRecordsCountsOnlyCommandsTheBranchAlwaysReaches() throws {
        let result = try coverage("""
        @TestClass
        class A {
            func S0010() { action {
                if a { tap("#a") }
                if b { if c { tap("#b") } }
                if d { for v in list { tap(v) } }
                if e { withScrollDown { tap("#e") } }
                if f { guard g else { return }; tap("#f") }
                if h { let x = 1; select("#h").textIs("x") }
            } }
        }
        """)
        XCTAssertEqual(result.ifChains.map { $0.branches[0].surelyRecords }, [true, false, true, false, false, false, true])
        XCTAssertEqual(result.ifChains.map { $0.branches[0].hasCommands }, [true, true, true, true, true, true, true])
        XCTAssertEqual(result.ifChains.map { $0.branches[0].containsLoop }, [false, false, false, true, false, false, false])
    }

    /// 枝の中の if は、後ろにコマンドがあっても必ずではない(if の中の return で抜けうる)
    func testAnInnerIfBeforeTheCommandMakesTheBranchNotSure() throws {
        let result = try coverage("""
        @TestClass
        class A {
            func S0010() { action {
                if k { if c { return }; tap("#k") }
            } }
        }
        """)
        XCTAssertEqual(result.ifChains.first?.branches[0].surelyRecords, false)
    }

    /// つないだ節(`}.expectation { }` / `}.action { }`)の中の if も載る(直前のコメントは見出しのもの)
    func testIfsInChainedSectionsAreListed() throws {
        let result = try coverage("""
        @TestClass
        class A {
            func S0010() {
                scenario {
                    scene(1, "t") {
                        condition {
                            tap("#a")
                        }.expectation {
                            // 許可があれば
                            if flag { tap("#b") }
                        }.action {
                            if flag { tap("#c") }
                        }
                    }
                }
            }
        }
        """)
        XCTAssertEqual(result.ifChains.map(\.line), [10, 12])
        XCTAssertEqual(result.ifChains.first?.comment, "許可があれば")
    }

    func testConditionIsOneLineAndCutAtTheNamedLimit() throws {
        let long = String(repeating: "x", count: DescribeCommandCollector.branchConditionMaxCharacters + 10)
        let result = try coverage("""
        @TestClass
        class A {
            func S0010() { action {
                if a &&
                    b {
                    tap("#a")
                }
                if \(long) {
                    tap("#b")
                }
            } }
        }
        """)
        XCTAssertEqual(result.ifChains.first?.branches.first?.condition, "a && b")
        let cut = try XCTUnwrap(result.ifChains.last?.branches.first?.condition)
        XCTAssertEqual(cut.count, DescribeCommandCollector.branchConditionMaxCharacters)
        XCTAssertTrue(cut.hasSuffix("…"))
    }

    /// if 文は範囲を作らない: 直前のコメントは中のステップを覆わず、外の範囲も if の手前で切れる(ループと同じ扱い)
    func testAnIfDoesNotMakeARangeAndEndsTheOuterOne() throws {
        let result = try coverage("""
        @TestClass
        class A {
            func S0010() { action {
                // 開く
                tap("#a")
                tap("#b")
                // 条件の説明
                if flag {
                    tap("#c")
                    tap("#d")
                }
                tap("#e")
            } }
        }
        """)
        XCTAssertEqual(result.commentByLine, [5: "開く", 6: "開く"])
        XCTAssertEqual(result.rangeByLine, [5: 5, 6: 5])
        XCTAssertEqual(result.ifChains.first?.comment, "条件の説明")
    }

    /// ifCanSelect も範囲を作らない: コメントは自分の行のもの・中は覆わず・外の範囲のコメントも外す
    func testIfCanSelectTakesItsCommentOnItsOwnLineAndDoesNotCoverItsBody() throws {
        let result = try coverage("""
        @TestClass
        class A {
            func S0010() { action {
                // 許可があれば押す
                ifCanSelect("#allow") {
                    tap("#allow")
                }.ifElse {
                    tap("#skip")
                }
                tap("#z")
            } }
        }
        """)
        XCTAssertEqual(result.commentByLine, [5: "許可があれば押す"])
        XCTAssertEqual(result.rangeByLine, [:])
        XCTAssertEqual(result.ifChains, [], "ifCanSelect は Swift の if 文の表に載せない(自分の行で成否を記録する)")
    }

    func testIfCanSelectInsideACoveredBlockIsNotCoveredByTheOuterComment() throws {
        let result = try coverage("""
        @TestClass
        class A {
            func S0010() { action {
                // 全部やる
                withScrollDown {
                    tap("#a")
                    ifCanSelect("#allow") {
                        tap("#allow")
                    }
                    tap("#b")
                }
            } }
        }
        """)
        XCTAssertEqual(result.commentByLine[6], "全部やる")
        XCTAssertNil(result.commentByLine[7], "ifCanSelect の行は外のコメントでなく自分のコメント(無ければコマンドの形)")
        XCTAssertNil(result.commentByLine[8], "ifCanSelect の中")
        XCTAssertEqual(result.commentByLine[10], "全部やる")
    }

    /// 閉じ括弧の行に次の節のステップが乗る形(`}.expectation { exist(...) }`)で、その行が囲む本体の外になる
    func testScopeEndIsTheLastStatementLineNotTheClosingBraceLine() throws {
        let result = try coverage("""
        @TestClass
        class A {
            func S0010() {
                scene(1, "t") {
                    action {
                        if n == 1 { tap("#a") }
                    }.expectation { exist("#b") }
                }
            }
        }
        """)
        XCTAssertEqual(result.ifChains.map(\.scopeEnd), [6], "閉じ括弧の行(7)ではなく最後の文の末尾行")
    }

    func testTheTableIsPassedToTheRuntimeAsAnArgument() throws {
        let (cls, context) = try parse("""
        @TestClass
        class A {
            func S0010() { action {
                // 説明 "あ"
                if flag {
                    tap("#a")
                }
            } }
        }
        """)
        let argument = TestClassMacro.describeCommandsArgument(in: cls, context: context)
        XCTAssertTrue(argument.contains(#"ifChains: [FTDSL.FTIfChain(line: 5, end: 7, scopeStart: 3, scopeEnd: 7, comment: "説明 \"あ\"", hasFinalElse: false, branches: [FTDSL.FTIfBranch(condition: "flag", start: 6, end: 6, hasCommands: true, surelyRecords: true, containsLoop: false)], repeatable: true)]"#), argument)
        XCTAssertTrue(argument.contains("functionSpans: [3: 8]"), "偽の if の検出が同じ関数かを引く")
    }

    // 行の範囲から走った枝を決められない形は sharesLine を立てる(見出しを出さない)
    private func sharesLines(_ body: String) throws -> [Bool] {
        let result = try coverage("""
        @TestClass
        class A {
            func S0010() { action {
        \(body)
            } }
        }
        """)
        return result.ifChains.map(\.sharesLine)
    }

    func testAnIfSharingItsLastLineWithAnotherStatementSharesTheLine() throws {
        XCTAssertEqual(try sharesLines(##"        if a { tap("#x") }; tap("#z")"##), [true])
    }

    func testAnIfSharingItsFirstLineWithAnotherStatementSharesTheLine() throws {
        XCTAssertEqual(try sharesLines(##"        tap("#z"); if a { tap("#x") }"##), [true])
    }

    func testASingleLineBodyWithANestedIfSharesTheLineOnBothChains() throws {
        XCTAssertEqual(try sharesLines(##"        if a { tap("#x"); if b { tap("#y") } }"##), [true, true])
    }

    func testTwoIfsOnOneLineShareTheLine() throws {
        XCTAssertEqual(try sharesLines(##"        if a { tap("#x") }; if b { tap("#z") }"##), [true, true])
    }

    func testAnOrdinaryMultiLineIfWithElseOnTheClosingLineDoesNotShareTheLine() throws {
        XCTAssertEqual(try sharesLines("""
                if a {
                    tap("#x")
                } else {
                    tap("#y")
                }
                tap("#z")
        """), [false])
        XCTAssertEqual(try sharesLines(##"        if a { tap("#x") }"##), [false], "外側の波括弧だけの共有・1文の1行の枝は数えない")
    }

    /// @Test の本体で繰り返さない if は repeatable を載せない(同じ行の同名コマンドを続きと見る根拠)
    func testRepeatableIsPassedOnlyForIfsThatCanBePassedAgain() throws {
        let (cls, context) = try parse("""
        @TestClass
        class A {
            @Test("t") func S0010() { action {
                if flag { tap("#a") }
            } }
            func helper() { action {
                if flag { tap("#a") }
            } }
            @Test("u") func S0020() { action {
                repeatWhileCanSelect("#row") {
                    if flag { tap("#b") }
                    tap("#row")
                }
                doUntilTrue {
                    if flag { tap("#c") }
                    return exist("#done")
                }
            } }
        }
        """)
        let argument = TestClassMacro.describeCommandsArgument(in: cls, context: context)
        // helper の1つ + 周回の呼び出しのクロージャの中の2つ(周ごとに同じ行を通る)
        XCTAssertEqual(argument.components(separatedBy: "repeatable: true").count - 1, 3, argument)
    }

    func testTheSharesLineFlagIsPassedToTheRuntimeOnlyWhenSet() throws {
        let (cls, context) = try parse("""
        @TestClass
        class A {
            func S0010() { action {
                tap("#z"); if flag { tap("#a") }
            } }
        }
        """)
        let argument = TestClassMacro.describeCommandsArgument(in: cls, context: context)
        XCTAssertTrue(argument.contains("], sharesLine: true"), argument)
    }
}
