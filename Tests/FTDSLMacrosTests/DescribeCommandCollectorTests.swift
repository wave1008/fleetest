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
        XCTAssertEqual(result.byLine, [4: "行末のコメント", 6: "前のコメント"])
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
        // 5 = scene(for の中 = 1段。節の外なので表示には出ない)・7 = tap #a(action の直下 = 0 → 載らない)
        XCTAssertEqual(depths, [5: 1, 9: 1, 10: 1, 11: 2, 16: 1, 18: 1])
        XCTAssertEqual(try collect("""
        @TestClass
        class A {
            func S0010() {
                if true {
                    tap("#a")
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

    /// 中の動かし方だけを変えるブロック(withScroll* 等)は段を足さない・中が走るかを決めるブロック(ios)は足す(DR-274)
    func testModifierBlocksDoNotAddDepthButConditionalBlocksDo() throws {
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
                ios {
                    exist("#c")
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
}
