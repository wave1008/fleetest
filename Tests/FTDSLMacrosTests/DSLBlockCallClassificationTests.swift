// ブロック(クロージャ)を受ける DSL の公開関数が、実行ログの字下げの扱い(DR-274)のどれか1つに分類されているか。新しいブロックのコマンドを
// 足した日に扱いを決めずに済ませると、自分の行を持たないブロックの中が直前の行の子に見える形(withScrollDown)を取りこぼす

import Foundation
import SwiftParser
import SwiftSyntax
import XCTest
@testable import FTDSLMacros

final class DSLBlockCallClassificationTests: XCTestCase {

    /// マクロが生成するだけで利用者のソースに現れない呼び出し(字下げは利用者のソースの入れ子から数えるので扱いが要らない)
    private static let generatedOnlyCalls: Set<String> = [
        "ftRunBeforeAll", "ftRunAfterAll", "ftRunBeforeEach", "ftRunAfterEach", "ftRunSetUpDevice", "ftRunTearDownDevice",
        "ftRunBeforeRun", "ftRunAfterRun",
    ]

    /// FTDSL の public な関数のうち、関数の型の引数(`() -> Void` 等)を持つものの名前
    static func blockTakingPublicFunctions(in source: String) -> Set<String> {
        final class Visitor: SyntaxVisitor {
            var names: Set<String> = []
            override func visit(_ node: FunctionDeclSyntax) -> SyntaxVisitorContinueKind {
                let isPublic = node.modifiers.contains { $0.name.tokenKind == .keyword(.public) || $0.name.tokenKind == .keyword(.open) }
                let takesBlock = node.signature.parameterClause.parameters.contains { param in
                    var type = param.type
                    // `@escaping` 等の属性・オプショナル・括弧を外して関数の型か見る
                    while true {
                        if let t = type.as(AttributedTypeSyntax.self) { type = t.baseType }
                        else if let t = type.as(OptionalTypeSyntax.self) { type = t.wrappedType }
                        else if let t = type.as(ImplicitlyUnwrappedOptionalTypeSyntax.self) { type = t.wrappedType }
                        else if let t = type.as(TupleTypeSyntax.self), t.elements.count == 1, let only = t.elements.first { type = only.type }
                        else { break }
                    }
                    return type.is(FunctionTypeSyntax.self)
                }
                // `@available(*, unavailable)` の受け止め(UnavailableCommands。呼べない)はコマンドでない
                let unavailable = node.attributes.contains { $0.trimmedDescription.contains("unavailable") }
                if isPublic, takesBlock, !unavailable { names.insert(node.name.text) }
                return .skipChildren
            }
        }
        let visitor = Visitor(viewMode: .sourceAccurate)
        visitor.walk(Parser.parse(source: source))
        return visitor.names
    }

    func testEveryBlockTakingDSLFunctionIsClassifiedExactlyOnce() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let dir = root.appendingPathComponent("Sources/FTDSL")
        var found: Set<String> = []
        let files = (FileManager.default.enumerator(atPath: dir.path)?.compactMap { $0 as? String } ?? [])  // サブフォルダも見る
        for name in files where name.hasSuffix(".swift") {
            found.formUnion(Self.blockTakingPublicFunctions(
                in: try String(contentsOf: dir.appendingPathComponent(name), encoding: .utf8)))
        }
        XCTAssertGreaterThan(found.count, 20, "走査が空回りしていない")
        let sets = [DescribeCommandCollector.scopeBoundaryCalls, DescribeCommandCollector.flatBlockCalls,
                    DescribeCommandCollector.indentingBlockCalls, DescribeCommandCollector.serverBlockCalls, Self.generatedOnlyCalls]
        let unclassified = found.filter { name in !sets.contains { $0.contains(name) } }
        XCTAssertEqual(unclassified.sorted(), [],
                       "ブロックを受ける DSL の関数を、DR-274 の基準で DescribeCommandCollector の scopeBoundaryCalls(節の骨組み)・"
                       + "flatBlockCalls(中の動かし方だけを変える・自分の行が中の後)・indentingBlockCalls(中が走るかを決める・自分の行を持つ)・serverBlockCalls(ステップを記録しない)の"
                       + "どれかに入れる")
        for (i, a) in sets.enumerated() {
            for b in sets.dropFirst(i + 1) { XCTAssertTrue(a.isDisjoint(with: b), "同じ名前を2つの分類に入れない: \(a.intersection(b))") }
        }
        let stale = sets.dropLast().reduce(Set<String>()) { $0.union($1) }.subtracting(found)
        XCTAssertEqual(stale.sorted(), [], "FTDSL に無い名前を分類に残さない(改名・削除の追随)")
    }

    func testTheScanFindsBlockParametersIncludingEscapingAndThrowing() {
        let names = Self.blockTakingPublicFunctions(in: """
        public func a(_ body: () -> Void) {}
        public func b(x: Int, _ body: @escaping () throws -> Void) {}
        public func c(_ x: Int) {}
        public func f(_ body: (() -> Void)? = nil) {}
        func d(_ body: () -> Void) {}
        extension T { public func e(_ body: () -> Void) {} }
        @available(*, unavailable, message: "x") public func g(_ body: () -> Void) {}
        """)
        XCTAssertEqual(names, ["a", "b", "e", "f"])
    }
}
