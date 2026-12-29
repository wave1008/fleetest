// 登録されずに黙って落ちる宣言の警告と、ステップを記録しない DSL の名前

import SwiftDiagnostics
import SwiftParser
import SwiftSyntax
import SwiftSyntaxMacroExpansion
import SwiftSyntaxMacros
import XCTest
@testable import FTDSLMacros

final class IgnoredDeclarationTests: XCTestCase {

    private func type(_ name: String) -> TypeSyntax {
        TypeSyntax(IdentifierTypeSyntax(name: .identifier(name)))
    }

    private func warnings(_ text: String, attribute: String, expand: (AttributeSyntax, ClassDeclSyntax, TypeSyntax,
                          BasicMacroExpansionContext) throws -> Void) throws -> [String] {
        let source = Parser.parse(source: text)
        let context = BasicMacroExpansionContext(
            sourceFiles: [source: .init(moduleName: "M", fullFilePath: "/tmp/A.swift")])
        let cls = try XCTUnwrap(source.statements.first?.item.as(ClassDeclSyntax.self))
        let node = AttributeSyntax(attributeName: type(attribute))
        try expand(node, cls, type("A"), context)
        return context.diagnostics.map(\.message).filter { $0.contains("inside #if") }
    }

    private func expected(_ name: String) -> String {
        "\(name)() is inside #if, so it is not registered and never runs"
            + " — declare it outside #if (put the condition inside the method body)"
    }

    func testTestAndLifecycleMethodsInsideIfConfigAreNamed() throws {
        let found = try warnings("""
        class A {
            #if DEBUG
            @Test("t") func S0010() {}
            #else
            func beforeEach() {}
            #endif
            func helper() {}
            #if DEBUG
            func another() {}
            #endif
            @Test("u") func S0020() {}
        }
        """, attribute: "TestClass") { node, cls, extended, context in
            _ = try TestClassMacro.expansion(of: node, attachedTo: cls, providingExtensionsOf: extended,
                                             conformingTo: [type("FTTestClassDefinition")],
                                             in: context)
        }
        XCTAssertEqual(found, [expected("S0010"), expected("beforeEach")])
    }

    func testRunHooksInsideIfConfigAreNamed() throws {
        let found = try warnings("""
        class A {
            #if DEBUG
            static func afterRun() {}
            #endif
            static func beforeRun() {}
        }
        """, attribute: "RunHooks") { node, cls, extended, context in
            _ = try RunHooksMacro.expansion(of: node, attachedTo: cls, providingExtensionsOf: extended,
                                            conformingTo: [type("FTRunHooksDefinition")],
                                            in: context)
        }
        XCTAssertEqual(found, [expected("afterRun")])
    }

    func testAlertHandlerDeclarationsDoNotCountAsRecording() {
        for name in ["iosAlertHandler", "irregularHandler"] {
            XCTAssertTrue(DescribeCommandCollector.nonRecordingCommandNames.contains(name), name)
            XCTAssertFalse(DescribeCommandCollector.recordingCommandNames.contains(name), name)
        }
    }
}
