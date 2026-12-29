// Swift の if 文(else if / else の連なり)の表(DR-284)。実行ログ・レポートが分岐の見出しの行(`<コメント> → true|false` /
// `if <条件> → true|false`)を出すための材料で、マクロは関数の本体を書き換えない PeerMacro = 実行時に条件の値を直接は取れないので、
// 実行時は「どの枝の本体の行のステップが記録されたか」から走った枝を決める(FTDSL の `FTRuntime+BranchHeading.swift`)。
// 行番号は DescribeCommandCollector.coverage と同じ数え方(文の先頭トークンの行)

import Foundation
import SwiftSyntax
import SwiftSyntaxMacros

extension DescribeCommandCollector {

    /// 見出しに出す条件のソースの長さの上限(文字数)。根拠: 実行ログの1行は字下げ + `else if ` + 条件 + ` → false` で、
    /// 80 桁前後の端末で折り返さない長さ。超えたら先頭から切って `…` を付ける(条件の全文は結果 JSON でなくソースにある)
    static let branchConditionMaxCharacters = 60

    /// 呼んでもステップを記録しない DSL の名前(値を返すだけ・状態を変えるだけ・ブロックの動かし方だけを変える)。
    /// 枝の本体にこれしか無い if は、枝が走ってもステップが記録されない = 見出しを出せない(偽に見える)ので表に載せない
    static let nonRecordingCommandNames: Set<String> = flatBlockCalls.subtracting(["verify"])
        .union(["account", "currentVariant", "data", "dataFile", "lastElement", "describeCommand",
                "disableHandler", "enableHandler", "iosAlertHandler", "irregularHandler"])

    /// 枝の本体にあればステップを記録する DSL の名前
    static let recordingCommandNames: Set<String> = commandNames.subtracting(nonRecordingCommandNames)

    struct IfBranch: Equatable {
        /// `else` は空文字列
        var condition: String
        /// 本体の最初の文の行〜最後の文の最後の行(文が無ければ波括弧の行)
        var start: Int
        var end: Int
        /// 本体(入れ子の中を含む)に、ステップを記録する DSL のコマンドがある
        var hasCommands: Bool
        /// 枝が走れば必ずステップが記録される(本体の直下の文に、入れ子の if・switch・ループ・guard・クロージャ・飛び出し(return 等)より前に
        /// 記録するコマンドがある)。偽だった else の無い if の検出はこれが全部の枝で立つときだけ(入れ子の中だけにコマンドがあると、
        /// 枝が走っても記録されないことがある = 真を偽と言う)
        var surelyRecords: Bool
        /// 本体にループ(for / while / repeat・forEach)がある。同じ枝の中で行が戻っても入り直しと見なさない(見出しを周ごとに繰り返さない)
        var containsLoop: Bool
    }

    struct IfChain: Equatable {
        /// 最初の `if` の行(= 見出しの行の字下げを取る行)
        var line: Int
        /// if 文全体の最後の行
        var end: Int
        /// 囲む本体(関数・ループ・if・クロージャ。scene・節のクロージャも本体)の開き / 閉じの波括弧の行。偽だった if の検出は、この本体の中で
        /// if より後ろのステップが記録されたことを根拠にする(Swift はブロックの途中へ飛び込めない = 後ろが走ったなら if を通った)
        var scopeStart: Int
        var scopeEnd: Int
        var comment: String?
        var hasFinalElse: Bool
        var branches: [IfBranch]
        /// if 文より後ろにあるループ(for / while / repeat・forEach)の本体の行の範囲(同じ本体の中。if を囲むループは含めない)。
        /// 後ろのループの周で行が戻っても「次の通過」ではない。if が複数回通りうる本体の中(`isInsideRepeatableBody`)なら空
        var laterLoops: [ClosedRange<Int>] = []
        /// 行の範囲から走った枝を決められない形: if の最初 / 最後の行を連なりの外の文と共有する(`tap("#z"); if a { }` / `if a { }; tap("#z")`)・
        /// 1行に収めた枝の本体に入れ子の if か2つ目の文がある。実行時は見出しを出さない(行の一致だけでは別の文のステップを枝のものと誤る)
        var sharesLine: Bool = false
        /// if が複数回通りうる本体の中(`isInsideRepeatableBody`)。false なら同じ行の同名コマンドは次の通過ではなく同じ通過の続き
        var repeatable: Bool = false
    }

    /// 連なりの最初 / 最後の行を、連なりの外のトークンと共有しているか(外側の `{` / `}` だけの共有は数えない)
    static func sharesLineOutsideChain(_ item: CodeBlockItemSyntax, line: Int, end: Int, lineOf: (Syntax, PositionInSyntaxNode) -> Int?) -> Bool {
        if let prev = item.firstToken(viewMode: .sourceAccurate)?.previousToken(viewMode: .sourceAccurate),
           prev.tokenKind != .leftBrace, lineOf(Syntax(prev), .beforeTrailingTrivia) == line { return true }
        if let next = item.lastToken(viewMode: .sourceAccurate)?.nextToken(viewMode: .sourceAccurate),
           next.tokenKind != .rightBrace, lineOf(Syntax(next), .afterLeadingTrivia) == end { return true }
        return false
    }

    /// 波括弧を1行に収めた枝の本体に、入れ子の if(分岐の文)か2つ目の文があるか
    static func isCrowdedSingleLineBody(_ block: CodeBlockSyntax, lineOf: (Syntax, PositionInSyntaxNode) -> Int?) -> Bool {
        guard let open = lineOf(Syntax(block.leftBrace), .afterLeadingTrivia),
              let close = lineOf(Syntax(block.rightBrace), .afterLeadingTrivia), open == close else { return false }
        if block.statements.count >= 2 { return true }
        let nested = BranchStatementVisitor(viewMode: .sourceAccurate)
        nested.walk(block)
        return !nested.items.isEmpty
    }

    /// 文が Swift の if 文か(else if / else を含む連なり全体で1つの文)
    static func ifExpr(of item: CodeBlockItemSyntax) -> IfExprSyntax? {
        item.item.as(ExpressionStmtSyntax.self)?.expression.as(IfExprSyntax.self) ?? item.item.as(IfExprSyntax.self)
    }

    /// 文が `ifCanSelect(…) { }`(`.ifElse { }` をつないだものを含む)か
    static func isIfCanSelectStatement(_ item: CodeBlockItemSyntax) -> Bool {
        guard let call = item.item.as(FunctionCallExprSyntax.self) else { return false }
        return StatementCallVisitor.chainNames(call).contains("ifCanSelect")
    }

    /// 範囲を作らず、見出しの行を持つ文(if 文・ifCanSelect)
    static func isBranchStatement(_ item: CodeBlockItemSyntax) -> Bool {
        ifExpr(of: item) != nil || isIfCanSelectStatement(item)
    }

    /// 文の並びの中の分岐の文(深く入れ子のものも)
    final class BranchStatementVisitor: SyntaxVisitor {
        var items: [CodeBlockItemSyntax] = []
        override func visit(_ node: ClosureExprSyntax) -> SyntaxVisitorContinueKind { DescribeCommandCollector.isServerBlock(node) ? .skipChildren : .visitChildren }
        override func visit(_ node: CodeBlockItemSyntax) -> SyntaxVisitorContinueKind {
            if DescribeCommandCollector.isBranchStatement(node) { items.append(node) }
            return .visitChildren
        }
    }

    /// 本体の中に、ステップを記録する DSL のコマンドの呼び出しがあるか
    private final class RecordingCallVisitor: SyntaxVisitor {
        var found = false
        override func visit(_ node: FunctionCallExprSyntax) -> SyntaxVisitorContinueKind {
            let name = node.calledExpression.as(DeclReferenceExprSyntax.self)?.baseName.text
                ?? node.calledExpression.as(MemberAccessExprSyntax.self)?.declName.baseName.text
            if let name, DescribeCommandCollector.recordingCommandNames.contains(name) { found = true }
            return found ? .skipChildren : .visitChildren
        }
    }

    /// 直下の文のどこかに、条件・繰り返しに関係なく必ず走る記録するコマンドがあるか(入れ子の制御構文・クロージャの中は数えない)
    private final class SureRecordingCallVisitor: SyntaxVisitor {
        var found = false
        override func visit(_ node: ClosureExprSyntax) -> SyntaxVisitorContinueKind { .skipChildren }
        override func visit(_ node: IfExprSyntax) -> SyntaxVisitorContinueKind { .skipChildren }
        override func visit(_ node: SwitchExprSyntax) -> SyntaxVisitorContinueKind { .skipChildren }
        override func visit(_ node: FunctionCallExprSyntax) -> SyntaxVisitorContinueKind {
            let name = node.calledExpression.as(DeclReferenceExprSyntax.self)?.baseName.text
                ?? node.calledExpression.as(MemberAccessExprSyntax.self)?.declName.baseName.text
            if let name, DescribeCommandCollector.recordingCommandNames.contains(name) { found = true }
            return found ? .skipChildren : .visitChildren
        }
    }

    /// 枝の本体が走れば必ずステップが記録されるか(`IfBranch.surelyRecords`)。直下の文を順に見て、制御構文・飛び出しに当たる前に
    /// 記録するコマンドがあれば true。分からなければ false(偽の見出しを出さない側)
    static func surelyRecords(_ block: CodeBlockSyntax) -> Bool {
        for item in block.statements {
            let node = item.item
            if ifExpr(of: item) != nil || node.is(ForStmtSyntax.self) || node.is(WhileStmtSyntax.self) || node.is(RepeatStmtSyntax.self)
                || node.is(GuardStmtSyntax.self) || node.is(ReturnStmtSyntax.self) || node.is(ContinueStmtSyntax.self)
                || node.is(BreakStmtSyntax.self) || node.is(ThrowStmtSyntax.self)
                || node.as(ExpressionStmtSyntax.self)?.expression.is(SwitchExprSyntax.self) == true
                || node.is(SwitchExprSyntax.self) { return false }
            let calls = SureRecordingCallVisitor(viewMode: .sourceAccurate)
            calls.walk(item)
            if calls.found { return true }
        }
        return false
    }

    /// 本体にループがあるか(`IfBranch.containsLoop`)
    private final class LoopVisitor: SyntaxVisitor {
        var found = false
        override func visit(_ node: ForStmtSyntax) -> SyntaxVisitorContinueKind { found = true; return .skipChildren }
        override func visit(_ node: WhileStmtSyntax) -> SyntaxVisitorContinueKind { found = true; return .skipChildren }
        override func visit(_ node: RepeatStmtSyntax) -> SyntaxVisitorContinueKind { found = true; return .skipChildren }
        override func visit(_ node: MemberAccessExprSyntax) -> SyntaxVisitorContinueKind {
            if node.declName.baseName.text == "forEach" { found = true }
            return .visitChildren
        }
    }

    /// ループ(for / while / repeat・forEach のクロージャ)の本体の行の範囲(`IfChain.laterLoops` の材料)
    private final class LoopRangeVisitor: SyntaxVisitor {
        var ranges: [ClosedRange<Int>] = []
        let lineOf: (Syntax, PositionInSyntaxNode) -> Int?
        init(lineOf: @escaping (Syntax, PositionInSyntaxNode) -> Int?) { self.lineOf = lineOf; super.init(viewMode: .sourceAccurate) }
        private func add(_ node: Syntax) {
            if let start = lineOf(node, .afterLeadingTrivia), let end = lineOf(node, .beforeTrailingTrivia), end >= start { ranges.append(start...end) }
        }
        // 範囲は文全体(while / repeat の条件の行のステップも周ごとに戻る)
        override func visit(_ node: ForStmtSyntax) -> SyntaxVisitorContinueKind { add(Syntax(node)); return .visitChildren }
        override func visit(_ node: WhileStmtSyntax) -> SyntaxVisitorContinueKind { add(Syntax(node)); return .visitChildren }
        override func visit(_ node: RepeatStmtSyntax) -> SyntaxVisitorContinueKind { add(Syntax(node)); return .visitChildren }
        override func visit(_ node: FunctionCallExprSyntax) -> SyntaxVisitorContinueKind {
            if node.calledExpression.as(MemberAccessExprSyntax.self)?.declName.baseName.text == "forEach", let closure = node.trailingClosure {
                add(Syntax(closure))
            }
            return .visitChildren
        }
    }

    /// 文が、複数回通りうる本体の中にあるか: 囲む for / while / repeat・forEach のクロージャ、または `@Test` でない関数(手順の関数は複数回呼ばれうる)。
    /// 行番号だけでは「後ろのループの次の周」と「外側の次の周 / 関数の2回目の呼び出し」を区別できないので、このとき `laterLoops` は空にする
    /// (後ろのループの周ごとに `→ false` が重複して出うるが、事実が消えるより重複の側に倒す)
    static func isInsideRepeatableBody(_ item: CodeBlockItemSyntax) -> Bool {
        var node = Syntax(item).parent
        while let current = node {
            if current.is(ForStmtSyntax.self) || current.is(WhileStmtSyntax.self) || current.is(RepeatStmtSyntax.self) { return true }
            // 周回の呼び出し(`repeatWhileCanSelect` / `doUntilTrue`)のクロージャも周ごとに同じ行を通る = for と同じく繰り返しうる
            if let closure = current.as(ClosureExprSyntax.self),
               let callee = calleeName(ofClosure: closure), ["forEach", "repeatWhileCanSelect", "doUntilTrue"].contains(callee) { return true }
            if let function = current.as(FunctionDeclSyntax.self) {
                return !function.attributes.contains {
                    $0.as(AttributeSyntax.self)?.attributeName.trimmedDescription == "Test"
                }
            }
            node = current.parent
        }
        return false
    }

    /// 1行に詰めた条件のソース(空白の連なりは1つの空白・長ければ切る)
    static func conditionText(_ source: String) -> String {
        let oneLine = source.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard oneLine.count > branchConditionMaxCharacters else { return oneLine }
        return String(oneLine.prefix(branchConditionMaxCharacters - 1)) + "…"
    }

    /// 囲む本体の開きの行と、最後の文の末尾行(無ければ nil)。節(action 等)のクロージャも本体 = 偽の検出が節をまたがない。
    /// 終わりを閉じ括弧の行にしない: `}.expectation { exist(...) }` のように次の節のステップが閉じ括弧と同じ行に乗ると、囲む本体の中に数えられる
    private static func scope(of item: CodeBlockItemSyntax, lineOf: (Syntax, PositionInSyntaxNode) -> Int?) -> (start: Int, end: Int)? {
        var node = Syntax(item).parent
        while let current = node {
            if current.is(CodeBlockSyntax.self) || current.is(ClosureExprSyntax.self) || current.is(SwitchCaseSyntax.self) {
                let statements: CodeBlockItemListSyntax
                if let block = current.as(CodeBlockSyntax.self) { statements = block.statements }
                else if let closure = current.as(ClosureExprSyntax.self) { statements = closure.statements }
                else if let switchCase = current.as(SwitchCaseSyntax.self) { statements = switchCase.statements }
                else { return nil }
                guard let start = lineOf(current, .afterLeadingTrivia), let last = statements.last,
                      let end = lineOf(Syntax(last), .beforeTrailingTrivia), end >= start else { return nil }
                return (start, end)
            }
            node = current.parent
        }
        return nil
    }

    /// 見出しを出す節(DR-284。ユーザー決定: if 関連の見出しは condition / action / expectation のブロックの中で呼んだときだけ)。
    /// FTCore の `StepLogLayout.displaySections`・拡張の stepDisplayText.ts の `DISPLAY_SECTIONS` と同じ集合(片方だけ変えない。マクロは FTCore を参照しない)
    static let branchHeadingSections: Set<String> = ["condition", "action", "expectation"]

    /// 文が condition / action / expectation に渡したクロージャの中にあるか(`action { }` も、つないだ `}.expectation { }` も)。
    /// 関数の宣言で止める(入れ子の関数は呼ばれた所が分からない)
    static func isInsideBranchHeadingSection(_ item: CodeBlockItemSyntax) -> Bool {
        var node = Syntax(item).parent
        while let current = node {
            if current.is(FunctionDeclSyntax.self) { return false }
            if let closure = current.as(ClosureExprSyntax.self), let name = calleeName(ofClosure: closure),
               branchHeadingSections.contains(name) { return true }
            node = current.parent
        }
        return false
    }

    /// 本体に DSL のコマンドを含む if 文の表(行の昇順)。scene・節の呼び出しを含む if 文・節(`branchHeadingSections`)の外の if 文・
    /// 行が取れない文は載せない
    static func ifChains(within node: some SyntaxProtocol, lineOf: (Syntax, PositionInSyntaxNode) -> Int?) -> [IfChain] {
        let visitor = BranchStatementVisitor(viewMode: .sourceAccurate)
        visitor.walk(node)
        func branch(_ condition: String, _ block: CodeBlockSyntax) -> IfBranch? {
            let first = block.statements.first.map { Syntax($0) } ?? Syntax(block)
            let last = block.statements.last.map { Syntax($0) } ?? Syntax(block)
            guard let start = lineOf(first, .afterLeadingTrivia), let end = lineOf(last, .beforeTrailingTrivia), end >= start else { return nil }
            let calls = RecordingCallVisitor(viewMode: .sourceAccurate)
            calls.walk(block)
            let loops = LoopVisitor(viewMode: .sourceAccurate)
            loops.walk(block)
            return IfBranch(condition: condition, start: start, end: end, hasCommands: calls.found,
                            surelyRecords: surelyRecords(block), containsLoop: loops.found)
        }
        let loopRanges = withoutActuallyEscaping(lineOf) { escapable -> [ClosedRange<Int>] in
            let loopVisitor = LoopRangeVisitor(lineOf: escapable)
            loopVisitor.walk(node)
            return loopVisitor.ranges
        }
        var chains: [IfChain] = []
        for item in visitor.items {
            guard !containsScopeBoundaryCall(item), isInsideBranchHeadingSection(item), let head = ifExpr(of: item),
                  let line = lineOf(Syntax(item), .afterLeadingTrivia), let end = lineOf(Syntax(item), .beforeTrailingTrivia), end >= line
            else { continue }
            var branches: [IfBranch] = []
            var hasFinalElse = false
            var complete = true
            var crowded = false
            var current: IfExprSyntax? = head
            while let ifNode = current {
                guard let body = branch(conditionText(ifNode.conditions.trimmedDescription), ifNode.body) else { complete = false; break }
                branches.append(body)
                crowded = crowded || isCrowdedSingleLineBody(ifNode.body, lineOf: lineOf)
                switch ifNode.elseBody {
                case .ifExpr(let next): current = next
                case .codeBlock(let block):
                    guard let tail = branch("", block) else { complete = false; current = nil; break }
                    branches.append(tail)
                    crowded = crowded || isCrowdedSingleLineBody(block, lineOf: lineOf)
                    hasFinalElse = true
                    current = nil
                case nil: current = nil
                }
            }
            guard complete, branches.contains(where: \.hasCommands) else { continue }
            guard let scope = scope(of: item, lineOf: lineOf) else { continue }
            let leading = item.firstToken(viewMode: .sourceAccurate)?.leadingTrivia ?? []
            let repeatable = isInsideRepeatableBody(item)
            chains.append(IfChain(line: line, end: end, scopeStart: scope.start, scopeEnd: scope.end,
                                  comment: precedingComment(leading), hasFinalElse: hasFinalElse, branches: branches,
                                  laterLoops: repeatable ? [] : loopRanges.filter { $0.lowerBound > end && $0.upperBound <= scope.end },
                                  sharesLine: crowded || sharesLineOutsideChain(item, line: line, end: end, lineOf: lineOf),
                                  repeatable: repeatable))
        }
        return chains.sorted { $0.line < $1.line }
    }
}
