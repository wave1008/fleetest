// StepCommentCollector(@TestClass のクラス本体 → 行番号 → コメント)の境界。
// 行番号は BasicMacroExpansionContext の location(実コンパイルと同じ数え方 = 文の先頭トークンの行)

import SwiftParser
import SwiftSyntax
import SwiftSyntaxMacroExpansion
import SwiftSyntaxMacros
import XCTest
@testable import FTDSLMacros

final class StepCommentCollectorTests: XCTestCase {

    private func collect(_ text: String) throws -> (byLine: [Int: String], argument: String) {
        let source = Parser.parse(source: text)
        let context = BasicMacroExpansionContext(
            sourceFiles: [source: .init(moduleName: "M", fullFilePath: "/tmp/A.swift")])
        let cls = try XCTUnwrap(source.statements.first?.item.as(ClassDeclSyntax.self))
        return (StepCommentCollector.collect(in: cls, context: context),
                TestClassMacro.stepCommentsArgument(in: cls, context: context))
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
        XCTAssertEqual(argument, #",\#n            stepComments: FTDSL.FTStepComments(file: "/tmp/A.swift", byLine: [5: "「\"引用\"」と \\ を含む"])"#)
    }
}
