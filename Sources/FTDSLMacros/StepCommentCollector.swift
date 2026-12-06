// @TestClass のクラス本体から「文の行番号 → コメント」を集める(実行ログをコメントで表示するため。FTStepComments)。
// - 文の直前に空行なしで続く `//` 行(複数行は空白で連結)。無ければ同じ行の行末コメント
// - 行番号は文の先頭トークンの行 = ステップの `#line`(呼び出し位置)と同じ数え方
// - 行番号は context.location(of:) の整数リテラルから読む(読めない文は載せない = コマンドのまま表示)

import Foundation
import SwiftSyntax
import SwiftSyntaxMacros

enum StepCommentCollector {

    /// クラス本体の全ての文(関数本体・クロージャの中を含む)について、行番号 → コメント
    static func collect(in declaration: some DeclGroupSyntax,
                        context: some MacroExpansionContext) -> [Int: String] {
        let visitor = Visitor(viewMode: .sourceAccurate)
        visitor.walk(declaration.memberBlock)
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
