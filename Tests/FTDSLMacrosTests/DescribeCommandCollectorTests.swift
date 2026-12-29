// DescribeCommandCollector(@TestClass のクラス本体 → 行番号 → コメント)の境界。
// 行番号は BasicMacroExpansionContext の location(実コンパイルと同じ数え方 = 文の先頭トークンの行)

import SwiftParser
import SwiftSyntax
import SwiftSyntaxMacroExpansion
import SwiftSyntaxMacros
import XCTest
@testable import FTDSLMacros

final class DescribeCommandCollectorTests: XCTestCase {

    private func collect(_ text: String) throws -> (byLine: [Int: String], argument: String) {
        let source = Parser.parse(source: text)
        let context = BasicMacroExpansionContext(
            sourceFiles: [source: .init(moduleName: "M", fullFilePath: "/tmp/A.swift")])
        let cls = try XCTUnwrap(source.statements.first?.item.as(ClassDeclSyntax.self))
        return (DescribeCommandCollector.collect(in: cls, context: context),
                TestClassMacro.describeCommandsArgument(in: cls, context: context))
    }

    func testCommentsAboveStepsInsideNestedClosuresAreKeyedByTheStepLine() throws {
        let result = try collect("""
        @TestClass
        class A {
            func setUpDevice() {
                // アプリを起動する
                launchApp()
            }
            func S0010() {
                scenario {
                    scene(1, "t") {
                        condition {
                            // ホーム画面が表示されていること
                            exist("#screen_home")
                        }
                    }
                }
            }
        }
        """)
        XCTAssertEqual(result.byLine, [5: "アプリを起動する", 12: "ホーム画面が表示されていること"])
    }

    /// リクエストが届いた時に別のスレッドで動くブロックの中は、ステップの説明にも字下げにも使わない
    func testBlocksThatAnswerRequestsAreNotSteps() throws {
        let source = Parser.parse(source: """
        class A {
            func S0010() {
                // 在庫を無くす
                stub("GET /a") { request in
                    // 本物の応答
                    var response = request.forward()
                    if flag { select("#x") }
                    return response
                }
                fake("/b", state: 0) { f in
                    // 一覧
                    f.on("GET /b") { _, _ in .status(200) }
                }
                tap("#a")
            }
        }
        """)
        let context = BasicMacroExpansionContext(sourceFiles: [source: .init(moduleName: "M", fullFilePath: "/tmp/A.swift")])
        let cls = try XCTUnwrap(source.statements.first?.item.as(ClassDeclSyntax.self))
        let result = DescribeCommandCollector.coverage(within: cls.memberBlock, context: context)
        XCTAssertEqual(Set(result.commentByLine.values), ["在庫を無くす"])
        XCTAssertEqual(Set(result.rangeByLine.values), [4])
        XCTAssertEqual(result.displayByRange, [4: 14])
        XCTAssertEqual(DescribeCommandCollector.depths(within: cls.memberBlock, context: context), [:])
    }

    func testConsecutiveCommentLinesAreJoinedAndABlankLineCutsThemOff() throws {
        let result = try collect("""
        @TestClass
        class A {
            func S0010() {
                // 離れたコメント

                // 複数行の
                // コメント
                exist("#a")
                // 空行の上のコメント

                exist("#b")
                exist("#c")
            }
        }
        """)
        XCTAssertEqual(result.byLine, [8: "複数行の コメント"])
    }

    func testTrailingCommentIsUsedOnlyWhenNoCommentPrecedes() throws {
        let result = try collect("""
        @TestClass
        class A {
            func S0010() {
                exist("#a")   // 行末のコメント
                // 前のコメント
                exist("#b")   // 行末は使わない
                exist("#c")
            }
        }
        """)
        // 行末のコメントは自分の文だけ・前のコメントは空行の無い次の文まで覆う(DR-275)
        XCTAssertEqual(result.byLine, [4: "行末のコメント", 6: "前のコメント", 7: "前のコメント"])
    }

    func testBlockCommentsAreNotUsed() throws {
        let result = try collect("""
        @TestClass
        class A {
            func S0010() {
                /* ブロック */
                exist("#a")
            }
        }
        """)
        XCTAssertEqual(result.byLine, [:])
    }

    /// 技術メモは `/* */` で書く規約(利用者向け docs・スキル)の土台: 空行なしで続けても、メモは表示に混ざらない
    func testBlockCommentMemoAboveTheLineCommentStaysOutOfTheDisplay() throws {
        let result = try collect("""
        @TestClass
        class A {
            func S0010() {
                /* 1行のメモ */
                // 表示A
                exist("#a")
                /*
                 複数行のメモ
                 */
                // 表示B
                exist("#b")
            }
        }
        """)
        XCTAssertEqual(result.byLine, [6: "表示A", 11: "表示B"])
    }

    /// 規約の順序の制約: メモを表示用のコメントとコマンドの間に置くと、表示用のコメントは使われない(コマンドのまま出る)
    func testBlockCommentBetweenTheLineCommentAndTheStepHidesTheLineComment() throws {
        let result = try collect("""
        @TestClass
        class A {
            func S0010() {
                // 表示
                /* メモ */
                exist("#a")
            }
        }
        """)
        XCTAssertEqual(result.byLine, [:])
    }

    func testArgumentIsOmittedWithoutCommentsAndEscapesText() throws {
        XCTAssertEqual(try collect("""
        @TestClass
        class A {
            func S0010() {
                exist("#a")
            }
        }
        """).argument, "")
        let argument = try collect("""
        @TestClass
        class A {
            func S0010() {
                // 「"引用"」と \\ を含む
                exist("#a")
            }
        }
        """).argument
        XCTAssertEqual(argument, #",\#n            describeCommands: FTDSL.FTDescribeCommands(file: "/tmp/A.swift", byLine: [5: "「\"引用\"」と \\ を含む"])"#)
    }
}

extension DescribeCommandCollectorTests {
    /// 深さ: 制御構文の本体と呼び出しのクロージャで1段ずつ・scene / 節のクロージャと関数の本体で 0 に戻る・0 は載らない
    func testDepthsCountControlFlowAndClosuresAndResetAtSections() throws {
        let source = Parser.parse(source: """
        @TestClass
        class A {
            func S0010() {
                for i in 0..<2 {
                    scene(i, "t") {
                        action {
                            tap("#a")
                            ifCanSelect("#b") {
                                tap("#b")
                                if true {
                                    tap("#c")
                                }
                            }
                            switch 1 {
                            case 1:
                                tap("#d")
                            default:
                                break
                            }
                        }.expectation {
                            exist("#e")
                        }
                    }
                }
            }
        }
        """)
        let context = BasicMacroExpansionContext(
            sourceFiles: [source: .init(moduleName: "M", fullFilePath: "/tmp/A.swift")])
        let cls = try XCTUnwrap(source.statements.first?.item.as(ClassDeclSyntax.self))
        let depths = DescribeCommandCollector.depths(within: cls.memberBlock, context: context)
        // 5 = scene(for の中 = ループは段を足さない = 0 → 載らない)・7 = tap #a(action の直下 = 0 → 載らない)
        XCTAssertEqual(depths, [9: 1, 10: 1, 11: 2, 16: 1, 18: 1])
        XCTAssertEqual(try collect("""
        @TestClass
        class A {
            func S0010() {
                if true {
                    count += 1
                }
            }
        }
        """).argument, #",\#n            describeCommands: FTDSL.FTDescribeCommands(file: "/tmp/A.swift", byLine: [:], depthByLine: [5: 1])"#)
    }

    /// verify のブロックは深さを足さない(中のステップの後に verify の1行が記録される = 字下げすると前の行の子に見える)
    func testVerifyBlockDoesNotAddDepth() throws {
        let source = Parser.parse(source: """
        @TestClass
        class A {
            func S0010() {
                if true {
                    verify("m") {
                        exist("#a")
                    }
                }
            }
        }
        """)
        let context = BasicMacroExpansionContext(
            sourceFiles: [source: .init(moduleName: "M", fullFilePath: "/tmp/A.swift")])
        let cls = try XCTUnwrap(source.statements.first?.item.as(ClassDeclSyntax.self))
        XCTAssertEqual(DescribeCommandCollector.depths(within: cls.memberBlock, context: context), [5: 1, 6: 1])
    }

    /// 1行に書いたブロック付きの文は、中の文でなくその文自身の段(いちばん外の文)で行を取る
    func testOneLineBlockStatementTakesTheOutermostStatementDepth() throws {
        let source = Parser.parse(source: """
        @TestClass
        class A {
            @Test("t") func S0010() {
                action {
                    ifCanSelect("#x") { tap("#x") }
                    ifCanSelect("#y") {
                        tap("#y")
                        ifCanSelect("#z") { tap("#z") }
                    }
                }
            }
        }
        """)
        let context = BasicMacroExpansionContext(
            sourceFiles: [source: .init(moduleName: "M", fullFilePath: "/tmp/A.swift")])
        let cls = try XCTUnwrap(source.statements.first?.item.as(ClassDeclSyntax.self))
        // 5 の ifCanSelect は action 直下(0 → 載らない)・7 の tap #y は段 1・8 の ifCanSelect も段 1(中の tap #z の段 2 ではない)
        XCTAssertEqual(DescribeCommandCollector.depths(within: cls.memberBlock, context: context), [7: 1, 8: 1])
    }

    /// 自分の行を持たないブロック(withScroll* 等・ios / android)は段を足さない・自分の行を持つブロック(ifCanSelect)は足す(DR-274・DR-296)
    func testBlocksWithoutTheirOwnRowDoNotAddDepthButIfCanSelectDoes() throws {
        let source = Parser.parse(source: """
        @TestClass
        class A {
            func S0010() {
                withScrollDown {
                    exist("#a")
                    suppressHandler {
                        exist("#b")
                    }
                }
                ifCanSelect("#x") {
                    exist("#c")
                }
                ios {
                    exist("#d")
                }
                android {
                    exist("#e")
                }
            }
        }
        """)
        let context = BasicMacroExpansionContext(
            sourceFiles: [source: .init(moduleName: "M", fullFilePath: "/tmp/A.swift")])
        let cls = try XCTUnwrap(source.statements.first?.item.as(ClassDeclSyntax.self))
        XCTAssertEqual(DescribeCommandCollector.depths(within: cls.memberBlock, context: context), [11: 1])
    }

    /// 分類の表(indentingBlockCalls)は飾りでない: 下げる側の全部の名前で、ブロックの中が実際に1段下がる
    func testEveryIndentingBlockCallAddsOneLevel() throws {
        for name in DescribeCommandCollector.indentingBlockCalls.sorted() {
            let source = Parser.parse(source: """
            @TestClass
            class A {
                func S0010() {
                    \(name) {
                        exist("#a")
                    }
                }
            }
            """)
            let context = BasicMacroExpansionContext(
                sourceFiles: [source: .init(moduleName: "M", fullFilePath: "/tmp/A.swift")])
            let cls = try XCTUnwrap(source.statements.first?.item.as(ClassDeclSyntax.self))
            XCTAssertEqual(DescribeCommandCollector.depths(within: cls.memberBlock, context: context), [5: 1], name)
        }
    }

    private func coverage(_ text: String) throws -> DescribeCommandCollector.Coverage {
        let source = Parser.parse(source: text)
        let context = BasicMacroExpansionContext(
            sourceFiles: [source: .init(moduleName: "M", fullFilePath: "/tmp/A.swift")])
        let cls = try XCTUnwrap(source.statements.first?.item.as(ClassDeclSyntax.self))
        return DescribeCommandCollector.coverage(within: cls.memberBlock, context: context)
    }

    /// コメントは空行の無い次の文まで覆い、表示の行は最後の文(DR-275)。空行で範囲が切れる
    func testCommentCoversFollowingStatementsUntilABlankLine() throws {
        let result = try coverage("""
        @TestClass
        class A {
            func S0010() {
                // aとbが存在すること
                exist("a")
                exist("b")

                exist("c")
            }
        }
        """)
        XCTAssertEqual(result.commentByLine, [5: "aとbが存在すること", 6: "aとbが存在すること"])
        XCTAssertEqual(result.rangeByLine, [5: 5, 6: 5])
        XCTAssertEqual(result.displayByRange, [5: 6])
    }

    /// 次のコメントで範囲が切れる・1文だけの範囲は範囲の表に載せない(従来どおりその文に付く)
    func testTheNextCommentEndsTheRangeAndSingleStatementRangesAreNotListed() throws {
        let result = try coverage("""
        @TestClass
        class A {
            func S0010() {
                // aが存在すること
                exist("a")
                // bが存在すること
                exist("b")
            }
        }
        """)
        XCTAssertEqual(result.commentByLine, [5: "aが存在すること", 7: "bが存在すること"])
        XCTAssertEqual(result.rangeByLine, [:])
    }

    /// ブロックを持つ文はブロックの中まで覆う・中で自分のコメントを持つ文はその文の範囲が上書きする
    func testBlocksAreCoveredAndInnerCommentsOverride() throws {
        let result = try coverage("""
        @TestClass
        class A {
            func S0010() {
                // 許可があれば押す
                withScrollDown {
                    tap("#allow")
                    // 結果を戻す
                    tap("#reset")
                }
            }
        }
        """)
        XCTAssertEqual(result.commentByLine[6], "許可があれば押す")
        XCTAssertEqual(result.commentByLine[8], "結果を戻す")
        XCTAssertEqual(result.rangeByLine[5], 5)
        XCTAssertEqual(result.rangeByLine[6], 5)
        XCTAssertEqual(result.displayByRange[5], 6, "表示の行は範囲に直接属する最後の呼び出し(ifCanSelect の中の tap。中で自分のコメントを持つ行は除く)")
        XCTAssertEqual(result.rangeByLine[8], 8, "範囲の中の範囲は1文でも載せる")
        XCTAssertEqual(result.parentByRange, [8: 5], "外の範囲を持つ")
    }

    /// describeCommand の範囲: 呼び出しの行を id にし、コメントは載せない(実行時の文字列)
    func testDescribeCommandRangeIsKeyedByItsCallLine() throws {
        let result = try coverage("""
        @TestClass
        class A {
            func S0010() {
                describeCommand("aとbが存在すること")
                exist("a")
                exist("b")
            }
        }
        """)
        XCTAssertEqual(result.rangeByLine, [5: 4, 6: 4])
        XCTAssertEqual(result.displayByRange, [4: 6])
        XCTAssertEqual(result.commentByLine, [:])
    }

    /// `/* */` も範囲を切る(次のコメント)
    func testABlockCommentEndsTheRange() throws {
        let result = try coverage("""
        @TestClass
        class A {
            func S0010() {
                // aを確かめる
                exist("a")
                /* b は別の理由 */
                exist("b")
            }
        }
        """)
        XCTAssertEqual(result.commentByLine, [5: "aを確かめる"])
        XCTAssertEqual(result.rangeByLine, [:])
    }

    /// scene の上のコメントは範囲を作らない(scene・節の中のステップを覆わない)
    func testACommentAboveASceneDoesNotCoverItsSteps() throws {
        let result = try coverage("""
        @TestClass
        class A {
            func S0010() {
                scenario {
                    // 保守者のメモ
                    scene(1, "s") {
                        action {
                            tap("a")
                        }
                    }
                }
            }
        }
        """)
        XCTAssertNil(result.commentByLine[8])
        XCTAssertEqual(result.rangeByLine, [:])
    }

    /// 複数行にわたる1文(つないだ呼び出し)は範囲になる = 行ごとのステップを1回にまとめる
    func testAMultiLineStatementIsARange() throws {
        let result = try coverage("""
        @TestClass
        class A {
            func S0010() {
                // 状態を確かめる
                select("#txt")
                    .textIs("x")
            }
        }
        """)
        XCTAssertEqual(result.rangeByLine, [5: 5, 6: 5])
        XCTAssertEqual(result.displayByRange, [5: 5])
    }

    /// 表示の行は範囲に直接属する最後の呼び出しの行(`ios { }` のようにその行でステップを記録しない文が最後でも、中の最後の確認で出す)
    func testTheDisplayLineIsTheLastCallInTheRange() throws {
        let result = try coverage("""
        @TestClass
        class A {
            func S0010() {
                // a と b が表示されていること
                ios {
                    exist("#a")
                    exist("#b")
                }
            }
        }
        """)
        XCTAssertEqual(result.displayByRange, [5: 7])
    }

    /// describeCommand の範囲は表で見分けられる(id の行のコメントは外の範囲のもの = 使わない)
    func testDescribeCommandRangesAreMarkedDynamic() throws {
        let result = try coverage("""
        @TestClass
        class A {
            func S0010() {
                // 外
                ifCanSelect("x") {
                    describeCommand(name)
                    tap("a")
                    tap("b")
                }
            }
        }
        """)
        XCTAssertEqual(result.dynamicRanges, [6])
        XCTAssertEqual(result.displayByRange[6], 8)
    }

    /// `// コメント` の直後の `ifCanSelect { }.ifElse { }` は範囲を作らず、コメントは ifCanSelect の行だけに付く(else の中の tap に付けない)。
    /// 後ろの repeatWhileCanSelect も範囲に入らない = 不成立でも「コメント → false」が1回だけ出る
    func testCommentAboveIfCanSelectWithIfElseMakesNoRangeAndIsNotOnTheElseBody() throws {
        let result = try coverage("""
        @TestClass
        class A {
            func S0010() {
                // 範囲Q
                ifCanSelect("#a") {
                    tap("#a")
                }.ifElse {
                    tap("#b")
                }
                repeatWhileCanSelect("#c", maxLoopCount: 1) {
                    tap("#c")
                }
            }
        }
        """)
        XCTAssertEqual(result.commentByLine[5], "範囲Q")
        XCTAssertNil(result.commentByLine[8], "else の中の tap にコメントを付けない")
        XCTAssertTrue(result.rangeByLine.isEmpty, "範囲を作らない: \(result.rangeByLine)")
        XCTAssertNil(result.commentByLine[10])
    }

    /// ループ(for / while / repeat)の本体は段を足さない(自分の行が無く、直前の無関係な行の子に見えるだけ = DR-274)。
    /// 中の分岐は段を足し、ループを囲むブロックの段はそのまま
    func testLoopBodiesDoNotAddDepth() throws {
        let source = Parser.parse(source: """
        @TestClass
        class A {
            func S0010() {
                for x in xs {
                    tap(x)
                }
                while more() {
                    tap("w")
                }
                repeat {
                    tap("r")
                } while more()
                ifCanSelect("#list") {
                    for i in 0..<3 {
                        tap("#item")
                        if i == 1 {
                            tap("#one")
                        }
                    }
                }
            }
        }
        """)
        let context = BasicMacroExpansionContext(
            sourceFiles: [source: .init(moduleName: "M", fullFilePath: "/tmp/A.swift")])
        let cls = try XCTUnwrap(source.statements.first?.item.as(ClassDeclSyntax.self))
        let depths = DescribeCommandCollector.depths(within: cls.memberBlock, context: context)
        // 5・8・11 = ループの中(0 → 載らない)・14 = ifCanSelect の中の for・15 = その for の中(ifCanSelect の1段だけ)・16 = その中の if・17 = if の中
        XCTAssertEqual(depths, [14: 1, 15: 1, 16: 1, 17: 2])
    }

    /// ループの文はコメントの範囲に入らない(まとめる仕掛けを作らない = 中の文は中のコメントで周ごとに出る)。ループの直前のコメントもループを覆わない
    func testLoopsAreNotCoveredByARange() throws {
        let result = try coverage("""
        @TestClass
        class A {
            func S0010() {
                // 開く
                tap("open")
                for x in xs {
                    tap(x)
                }
                // 全部押す
                while more() {
                    // 押す
                    tap("b")
                }
            }
        }
        """)
        XCTAssertEqual(result.commentByLine, [5: "開く", 12: "押す"])
        XCTAssertEqual(result.rangeByLine, [:])
    }

    /// repeatWhileCanSelect / doUntilTrue の呼び出しも for / while と同じく範囲を切る(直前のコメントの範囲に入れると周の行が前のステップの子に並ぶ)。
    /// 周の中に書いたコメントは周ごとに出る・procedure は切らない(範囲に入る)
    func testLoopCallsCutRangesLikeLoopStatements() throws {
        let result = try coverage("""
        @TestClass
        class A {
            func S0010() {
                // 開く
                tap("open")
                doUntilTrue("戻す", maxLoopCount: 2) {
                    // 押す
                    tap("b")
                    return true
                }
                // 閉じる
                repeatWhileCanSelect("#c", maxLoopCount: 1) {
                    tap("c")
                }
                // 後
                tap("d")
            }
        }
        """)
        XCTAssertEqual(result.commentByLine[5], "開く")
        XCTAssertEqual(result.commentByLine[8], "押す")
        XCTAssertEqual(result.commentByLine[16], "後")
        XCTAssertNil(result.rangeByLine[6], "doUntilTrue の行は前の範囲に入らない")
        XCTAssertNil(result.rangeByLine[12], "repeatWhileCanSelect の行は直前のコメントの範囲に入らない")
    }

    /// 複数行の verify で終わる範囲は verify の行で出す(verify は自分の行を中の後に記録する = 中の呼び出しを表示の行にしない)
    func testAMultiLineVerifyIsTheDisplayLine() throws {
        let result = try coverage("""
        @TestClass
        class A {
            func S0010() {
                // 合計が正しいこと
                verify("合計") {
                    exist("#a")
                }
            }
        }
        """)
        XCTAssertEqual(result.displayByRange, [5: 5])
    }

    /// 範囲が終わる行(ブロックの閉じ括弧まで)と関数の行の範囲を載せる(実行時が、同じ関数の中で範囲の終わりより後ろのステップだけで範囲を閉じる)
    func testRangeEndAndFunctionSpansAreRecorded() throws {
        let result = try coverage("""
        @TestClass
        class A {
            func S0010() {
                // 開く
                tap("#a")
                withScrollDown {
                    tap("#c")
                }
            }
            func helper() {
                // 送る
                tap("#x")
                tap("#y")
            }
        }
        """)
        XCTAssertEqual(result.endByRange, [5: 8, 12: 13], "表示の行(withScrollDown の行 6)でなくブロックの閉じ括弧の行")
        XCTAssertEqual(result.functionSpans, [3: 9, 10: 14])
    }

    /// @DescribeCommands は関数の本体だけを渡す = 本体を関数の範囲として載せる
    func testAFunctionBodyIsRecordedAsTheFunctionSpan() throws {
        let text = """
        func f() {
            // a
            tap("#a")
            tap("#b")
        }
        """
        let source = Parser.parse(source: text)
        let context = BasicMacroExpansionContext(sourceFiles: [source: .init(moduleName: "M", fullFilePath: "/tmp/A.swift")])
        let fn = try XCTUnwrap(source.statements.first?.item.as(FunctionDeclSyntax.self))
        let result = DescribeCommandCollector.coverage(within: try XCTUnwrap(fn.body), context: context)
        XCTAssertEqual(result.functionSpans, [1: 5])
        XCTAssertEqual(result.endByRange, [3: 4])
    }

    /// 覆った分岐のブロックの中のループの本体も覆わない(ループはまとめない)
    func testALoopInsideACoveredBlockIsNotCovered() throws {
        let result = try coverage("""
        @TestClass
        class A {
            func S0010() {
                // 一覧を押す
                withScrollDown {
                    tap("#a")
                    for i in 0..<3 {
                        tap("#item")
                    }
                }
            }
        }
        """)
        XCTAssertNil(result.rangeByLine[8], "ループの本体の行")
        XCTAssertEqual(result.displayByRange[5], 6, "表示の行はループの外の最後の呼び出し")
    }

    /// 利用者の関数の呼び出しは表示の行にしない(関数のステップは関数のファイル・行で記録される)= 範囲の最後の DSL のコマンドで出す
    func testAUserFunctionCallIsNotTheDisplayLine() throws {
        let result = try coverage("""
        @TestClass
        class A {
            func S0010() {
                // ログインして開く
                tap("x")
                login()
            }
        }
        """)
        XCTAssertEqual(result.displayByRange, [5: 5])
    }

    /// 1行でつないだ DSL のコマンド(2つ以上)の行 → 最後に走るコマンド。1つだけ・DSL でない名前・複数行にまたがる鎖は載せない
    func testChainTailIsCollectedForSingleLineChainsOfCommands() throws {
        let result = try coverage("""
        @TestClass
        class A {
            func S0010() {
                // 結果を確かめる
                select("#a").textIs("x")
                exist("#b").textIs("y")
                tap("#c")
                ifCanSelect("#d") { tap("#d") }.ifElse { tap("#e") }
                select("#f")
                    .textIs("z")
            }
        }
        """)
        XCTAssertEqual(result.chainTailByLine, [5: "textIs", 6: "textIs"])
        XCTAssertTrue(result.chainLengthByLine.isEmpty)
    }

    /// 同じコマンド名が鎖に2回以上入る行だけ鎖のコマンド数を載せる
    func testChainLengthRecordedOnlyForRepeatedNames() throws {
        let result = try coverage("""
        @TestClass
        class A {
            func S0010() {
                // 2回押す
                tap("#a").tap()
                tap("#a").tap().tap()
                select("#a").tap()
            }
        }
        """)
        XCTAssertEqual(result.chainLengthByLine, [5: 2, 6: 3])
    }
}
