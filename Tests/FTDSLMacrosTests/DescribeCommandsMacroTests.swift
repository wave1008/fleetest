// @DescribeCommands(DR-273): 関数の本体のコメントを登録クラスに載せる・コメントが無ければ何も生成しない・func 以外はエラー

import SwiftSyntax
import SwiftSyntaxMacroExpansion
import SwiftSyntaxMacros
import SwiftSyntaxMacrosTestSupport
import XCTest
@testable import FTDSLMacros

final class DescribeCommandsMacroTests: XCTestCase {
    let macros: [String: MacroSpec] = ["DescribeCommands": MacroSpec(type: DescribeCommandsMacro.self)]

    func testFunctionBodyCommentsAreRegisteredByLine() {
        assertMacroExpansion(
            """
            @DescribeCommands
            func 戻す() {
                // 「リセット」をタップする
                tap("#reset")
                tap("#ok")
            }
            """,
            expandedSource:
            """
            func 戻す() {
                // 「リセット」をタップする
                tap("#reset")
                tap("#ok")
            }

            final class __FTDescribeCommands_戻す: FTDSL.FTDescribeCommandsRegistration {
                static let notGeneric = 0
                override class var describeCommands: FTDSL.FTDescribeCommands {
                    FTDSL.FTDescribeCommands(file: "test.swift", byLine: [4: "「リセット」をタップする", 5: "「リセット」をタップする"], rangeByLine: [4: 4, 5: 4], displayByRange: [4: 5], endByRange: [4: 5], functionSpans: [2: 6])
                }
            }
            """,
            macroSpecs: macros
        )
    }

    func testNoCommentsGenerateNothing() {
        assertMacroExpansion(
            """
            @DescribeCommands
            func 戻す() {
                tap("#reset")
            }
            """,
            expandedSource:
            """
            func 戻す() {
                tap("#reset")
            }
            """,
            macroSpecs: macros
        )
    }

    /// ジェネリックな型の中は登録クラスが objc の一覧に載らず黙って出ない = エラーにして何も生成しない
    func testGenericTypeIsRejected() {
        assertMacroExpansion(
            """
            struct Box<T> {
                @DescribeCommands
                static func 戻す() {
                    // 戻す
                    tap("#reset")
                }
            }
            """,
            expandedSource:
            """
            struct Box<T> {
                static func 戻す() {
                    // 戻す
                    tap("#reset")
                }
            }
            """,
            diagnostics: [
                DiagnosticSpec(message: "@DescribeCommands cannot be used inside a generic type (its comments would never be "
                               + "found at run time); move the func to a non-generic type, an extension of one, or the top level",
                               line: 2, column: 5),
            ],
            macroSpecs: macros
        )
    }

    /// 関数の中のローカル関数は登録クラスがローカルな型になり objc の一覧に載らない = エラー
    func testLocalFunctionIsRejected() {
        assertMacroExpansion(
            """
            func outer() {
                @DescribeCommands
                func inner() {
                    // 戻す
                    tap("#reset")
                }
            }
            """,
            expandedSource:
            """
            func outer() {
                func inner() {
                    // 戻す
                    tap("#reset")
                }
            }
            """,
            diagnostics: [
                DiagnosticSpec(message: "@DescribeCommands cannot be used inside a func, closure or other local scope (its comments "
                               + "would never be found at run time); move the func to a non-generic type, an extension of one, or the top level",
                               line: 2, column: 5),
            ],
            macroSpecs: macros
        )
    }

    /// ジェネリックでない型の extension の中は許す(E2E の共通関数の形)
    func testNonGenericExtensionIsAccepted() {
        assertMacroExpansion(
            """
            extension Foo {
                @DescribeCommands
                func f() {
                    tap("#reset")
                }
            }
            """,
            expandedSource:
            """
            extension Foo {
                func f() {
                    tap("#reset")
                }
            }
            """,
            macroSpecs: macros
        )
    }

    func testExtensionIsRejectedWithGuidance() {
        assertMacroExpansion(
            """
            @DescribeCommands
            extension Foo {
            }
            """,
            expandedSource:
            """
            extension Foo {
            }
            """,
            diagnostics: [
                DiagnosticSpec(message: "@DescribeCommands can only be attached to a func declaration "
                               + "(for an extension, attach it to each func inside it)",
                               line: 1, column: 1),
            ],
            macroSpecs: macros
        )
    }
}
