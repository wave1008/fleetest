// @TestClass のクラス本体(と @DescribeCommands の関数)から「文の行番号 → コメント」と「文の行番号 → 入れ子の深さ」を集める
// (実行ログをコメントで表示し、ブロックの中を字下げするため。FTDescribeCommands)。
// - 文の直前に空行なしで続く `//` 行(複数行は空白で連結)。無ければ同じ行の行末コメント
// - 行番号は文の先頭トークンの行 = ステップの `#line`(呼び出し位置)と同じ数え方
// - 行番号は context.location(of:) の整数リテラルから読む(読めない文は載せない = コマンドのまま表示)

import Foundation
import SwiftSyntax
import SwiftSyntaxMacros

enum DescribeCommandCollector {

    /// クラス本体の全ての文(関数本体・クロージャの中を含む)について、行番号 → コメント
    static func collect(in declaration: some DeclGroupSyntax,
                        context: some MacroExpansionContext) -> [Int: String] {
        collect(within: declaration.memberBlock, context: context)
    }

    /// 任意の節の中の全ての文(`@DescribeCommands` の関数本体。DR-273)。規則は `@TestClass` と同じ
    static func collect(within node: some SyntaxProtocol,
                        context: some MacroExpansionContext) -> [Int: String] {
        let visitor = Visitor(viewMode: .sourceAccurate)
        visitor.walk(node)
        var byLine: [Int: String] = [:]
        for item in visitor.items {
            guard let comment = comment(for: item),
                  let location = context.location(of: item, at: .afterLeadingTrivia, filePathMode: .filePath),
                  let line = location.line.as(IntegerLiteralExprSyntax.self)
                    .flatMap({ Int($0.literal.text) }) else { continue }
            // 同じ行に2文あるときは先の文のコメントを残す
            if byLine[line] == nil { byLine[line] = comment }
        }
        return byLine
    }

    /// 文の行番号 → 入れ子の深さ(実行ログの字下げ。0 は載せない)。数えるのは、いちばん近い節の境界までにある
    /// Swift の制御構文の本体(if / else / for / while / repeat / do / catch / guard / defer・switch の case)と、
    /// 呼び出しに渡したクロージャ(ifCanSelect 等の DSL のブロック・利用者の関数のブロック)。
    /// 境界 = 関数・イニシャライザ・アクセサの本体と、`ScopeBoundaryCalls` の呼び出しのクロージャ(そこで 0 に戻る)
    static func depths(within node: some SyntaxProtocol,
                       context: some MacroExpansionContext) -> [Int: Int] {
        let visitor = Visitor(viewMode: .sourceAccurate)
        visitor.walk(node)
        var byLine: [Int: Int] = [:]
        for item in visitor.items {
            let depth = depth(of: item)
            guard depth > 0,
                  let location = context.location(of: item, at: .afterLeadingTrivia, filePathMode: .filePath),
                  let line = location.line.as(IntegerLiteralExprSyntax.self)
                    .flatMap({ Int($0.literal.text) }) else { continue }
            if byLine[line] == nil { byLine[line] = depth }
        }
        return byLine
    }

    /// クロージャの深さを 0 に戻す呼び出し(シナリオの骨組み。ここに入れたクロージャの中は節の見出しの直下に出る)
    static let scopeBoundaryCalls: Set<String> = ["scenario", "scene", "condition", "action", "expectation"]
    /// クロージャが深さを足さない呼び出し(DR-274)。verify は中のステップの後に自分の1行を記録する・他は中の動かし方だけを変え自分の行も
    /// 分岐も無い = どれも字下げすると直前の行の子に見えるだけ。中が走るかを決めるブロック(ios / ifCanSelect 等)はここに入れない
    static let flatBlockCalls: Set<String> = [
        "verify", "withScrollDown", "withScrollUp", "withScrollLeft", "withScrollRight", "withoutScroll",
        "suppressHandler", "useHandler", "withoutContainerInference",
    ]
    /// クロージャが深さを足す呼び出し(中が走るかを決める・自分の行を持つ。DR-274)。上の2つと合わせて、ブロックを受ける DSL の公開関数を
    /// 全部どれか1つに分類する(`DSLBlockCallClassificationTests` が FTDSL を走査して漏れと重複を落とす = 新しいブロックのコマンドは扱いを
    /// 決めてから足す)。`depth(of:)` は上の2つ以外を全部 +1 するので、この集合は分類の表として持つ
    static let indentingBlockCalls: Set<String> = [
        "ifCanSelect", "ifElse", "ios", "android", "repeatWhileCanSelect", "doUntilTrue", "group", "procedure",
        "hold", "gesture", "withRunLock",
    ]

    static func depth(of item: CodeBlockItemSyntax) -> Int {
        var depth = 0
        var node = Syntax(item).parent
        while let current = node {
            if current.is(FunctionDeclSyntax.self) || current.is(InitializerDeclSyntax.self)
                || current.is(AccessorDeclSyntax.self) || current.is(DeinitializerDeclSyntax.self)
                || current.is(MemberBlockSyntax.self) || current.is(AccessorBlockSyntax.self) {
                break
            }
            if let block = current.as(CodeBlockSyntax.self) {
                // 関数等の本体はここで終わる(次の周回で宣言に当たる)。それ以外の本体は制御構文 = 1段
                if let parent = block.parent,
                   !(parent.is(FunctionDeclSyntax.self) || parent.is(InitializerDeclSyntax.self)
                     || parent.is(DeinitializerDeclSyntax.self) || parent.is(AccessorDeclSyntax.self)) {
                    depth += 1
                }
            } else if current.is(SwitchCaseSyntax.self) {
                depth += 1
            } else if let closure = current.as(ClosureExprSyntax.self) {
                let name = calleeName(ofClosure: closure)
                if let name, scopeBoundaryCalls.contains(name) { break }
                if name.map({ !flatBlockCalls.contains($0) }) ?? true { depth += 1 }
            }
            node = current.parent
        }
        return depth
    }

    /// クロージャを渡した呼び出しの名前(`scene(1) { }` → scene・`.action { }` → action)。呼び出しの引数でなければ nil
    private static func calleeName(ofClosure closure: ClosureExprSyntax) -> String? {
        var node = closure.parent
        while let current = node {
            if let call = current.as(FunctionCallExprSyntax.self) {
                if let ref = call.calledExpression.as(DeclReferenceExprSyntax.self) { return ref.baseName.text }
                if let member = call.calledExpression.as(MemberAccessExprSyntax.self) { return member.declName.baseName.text }
                return nil
            }
            // 引数の並び・後置クロージャの並びを上る。それ以外(式の途中)に当たったら呼び出しの引数ではない
            guard current.is(LabeledExprSyntax.self) || current.is(LabeledExprListSyntax.self)
                    || current.is(MultipleTrailingClosureElementSyntax.self)
                    || current.is(MultipleTrailingClosureElementListSyntax.self) else { return nil }
            node = current.parent
        }
        return nil
    }

    private final class Visitor: SyntaxVisitor {
        var items: [CodeBlockItemSyntax] = []
        override func visit(_ node: CodeBlockItemSyntax) -> SyntaxVisitorContinueKind {
            items.append(node)
            return .visitChildren
        }
    }

    static func comment(for item: CodeBlockItemSyntax) -> String? {
        if let first = item.firstToken(viewMode: .sourceAccurate),
           let preceding = precedingComment(first.leadingTrivia) {
            return preceding
        }
        if let last = item.lastToken(viewMode: .sourceAccurate) {
            return trailingComment(last.trailingTrivia)
        }
        return nil
    }

    /// 先頭トークンの直前に空行なしで続くコメント行(上から順に連結)
    static func precedingComment(_ trivia: Trivia) -> String? {
        var lines: [String] = []
        var newlinesSinceLast = 0
        for piece in trivia.pieces.reversed() {
            switch piece {
            case .spaces, .tabs:
                continue
            case .newlines(let n), .carriageReturnLineFeeds(let n), .carriageReturns(let n):
                newlinesSinceLast += n
                // 2つ以上 = 空行を挟む(文と離れたコメントは付けない)
                if newlinesSinceLast >= 2 { return joined(lines) }
            case .lineComment(let text):
                guard let body = body(of: text, prefix: "//") else { return joined(lines) }
                lines.insert(body, at: 0)
                newlinesSinceLast = 0
            case .docLineComment(let text):
                guard let body = body(of: text, prefix: "///") else { return joined(lines) }
                lines.insert(body, at: 0)
                newlinesSinceLast = 0
            default:
                // ブロックコメント等は使わない(そこで打ち切る)
                return joined(lines)
            }
        }
        return joined(lines)
    }

    static func trailingComment(_ trivia: Trivia) -> String? {
        for piece in trivia.pieces {
            if case .lineComment(let text) = piece { return body(of: text, prefix: "//") }
        }
        return nil
    }

    private static func body(of text: String, prefix: String) -> String? {
        guard text.hasPrefix(prefix) else { return nil }
        let body = text.dropFirst(prefix.count).trimmingCharacters(in: .whitespaces)
        return body.isEmpty ? nil : body
    }

    private static func joined(_ lines: [String]) -> String? {
        lines.isEmpty ? nil : lines.joined(separator: " ")
    }
}
