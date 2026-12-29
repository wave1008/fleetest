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
        coverage(within: node, context: context).commentByLine
    }

    /// コメント(`//` と `describeCommand`)が覆う範囲(DR-275)。範囲は、コメントを持つ文か `describeCommand(…)` の文から始まり、同じ並びの
    /// 次の文へ空行なしで続く限り広がる(空行・自分のコメントを持つ文・`describeCommand`・並びの終わりで閉じる)。範囲の文がブロックを持てば
    /// その中の行も覆う(中で自分のコメントを持つ文は、その文の範囲が上書きする = 外の並びを先に処理する)。行末コメントは自分の文だけ。
    /// - `commentByLine`: 覆った各行 → コメント(`describeCommand` の範囲は実行時の文字列なので載せず、上書きで外す)
    /// - `rangeByLine` / `displayByRange` / `parentByRange`: 2文以上を覆う範囲と、範囲の中の範囲だけ。行 → いちばん内の範囲の id(先頭の文の行。
    ///   `describeCommand` の範囲はその呼び出しの行)・id → 表示の行(範囲の最後の文の行 = 実行ログがそこで1回だけコメントを出す)・id → 外の範囲。
    ///   どの範囲にも入らない1文だけの範囲は載せない(その文に付く)
    struct Coverage: Equatable {
        var commentByLine: [Int: String] = [:]
        var rangeByLine: [Int: Int] = [:]
        var displayByRange: [Int: Int] = [:]
        /// id → 外の範囲の id(入れ子の範囲だけ)
        var parentByRange: [Int: Int] = [:]
        /// `describeCommand` の範囲の id(コメントは実行時の文字列 = id の行のコメントを使わない)
        var dynamicRanges: Set<Int> = []
        /// id → 範囲が終わる行(最後の文の最後の行 = ブロックの閉じ括弧まで。表示の行とは別)。実行時が「範囲が終わった」と言える行の下限
        var endByRange: [Int: Int] = [:]
        /// 関数・イニシャライザの本体の行の範囲(開始行 → 終了行)。同じ関数の中のステップだけが先の範囲を閉じられる(呼んだ別の関数の中では閉じない)
        var functionSpans: [Int: Int] = [:]
        /// 1行に収まる文で DSL のコマンドを2つ以上つないだ呼び出し(`select(…).textIs(…)`)の行 → 最後に走るコマンドの名前。実行ログはその行を
        /// 最後のコマンドで1行に出す(頭の `select` の ✅ を先に出すと、後ろの失敗の ❌ と2行になる)
        var chainTailByLine: [Int: String] = [:]
        /// `chainTailByLine` の行のうち同じコマンド名が鎖に2回以上入る行(`tap("#a").tap()`)→ 鎖のコマンド数。実行時は名前でなく位置で鎖の続きを数える
        var chainLengthByLine: [Int: Int] = [:]
        /// Swift の if 文(else if / else の連なり)ごとの表。実行時が見出しの行を記録する(DR-284)。本体に DSL のコマンドを含む連なりだけ
        var ifChains: [IfChain] = []
    }

    static func coverage(within node: some SyntaxProtocol, context: some MacroExpansionContext) -> Coverage {
        let visitor = ListVisitor(viewMode: .sourceAccurate)
        visitor.walk(node)
        func line(_ node: some SyntaxProtocol, _ position: PositionInSyntaxNode) -> Int? {
            context.location(of: node, at: position, filePathMode: .filePath)?.line
                .as(IntegerLiteralExprSyntax.self).flatMap { Int($0.literal.text) }
        }
        func lines(of item: CodeBlockItemSyntax) -> ClosedRange<Int>? {
            guard let start = line(item, .afterLeadingTrivia), let end = line(item, .beforeTrailingTrivia), end >= start else { return nil }
            return start...end
        }
        var result = Coverage()
        let functions = FunctionVisitor(viewMode: .sourceAccurate)
        functions.walk(node)
        // @DescribeCommands は関数の本体だけを渡す = 本体の波括弧を関数の範囲として載せる
        let spans = (node.is(CodeBlockSyntax.self) ? [Syntax(node)] : []) + functions.spans
        for decl in spans {
            if let start = line(decl, .afterLeadingTrivia), let end = line(decl, .beforeTrailingTrivia), end >= start { result.functionSpans[start] = end }
        }
        // 外の並びを先に(訪問は前順)= 中の範囲が上書きする
        for list in visitor.lists {
            var setInThisList: Set<Int> = []
            func record(_ comment: String?, rangeID: Int, items: [CodeBlockItemSyntax]) {
                let spans = items.compactMap(lines(of:))
                guard let last = spans.last else { return }
                // 中のループの本体は覆わない(ループはまとめない = DR-275)。ループの頭の行は覆う(ステップを記録しない)
                let loopBodies = Set(items.flatMap { item -> [Int] in
                    let loops = LoopVisitor(viewMode: .sourceAccurate)
                    loops.walk(item)
                    let branches = BranchStatementVisitor(viewMode: .sourceAccurate)
                    branches.walk(item)
                    // if 文・ifCanSelect の文も本体(最初の行の次から)を覆わない(DR-284)
                    return (loops.bodies.map { Syntax($0) } + branches.items.map { Syntax($0) }).flatMap { body -> [Int] in
                        guard let start = line(body, .afterLeadingTrivia), let end = line(body, .beforeTrailingTrivia), end > start else { return [] }
                        return Array((start + 1)...end)
                    }
                })
                let covered = spans.flatMap { Array($0) }.filter { !loopBodies.contains($0) }
                let statements = Set(items.flatMap { item -> [Int] in
                    let inner = Visitor(viewMode: .sourceAccurate)
                    inner.walk(item)
                    return [item].compactMap { line($0, .afterLeadingTrivia) } + inner.items.compactMap { line($0, .afterLeadingTrivia) }
                })
                // 外の範囲(先に処理した外の並びがこの行まで覆っている)の中の範囲は、1文でも載せる = 実行時が外の範囲を閉じずに入れ子で持つ
                let parent = result.rangeByLine[rangeID].flatMap { $0 == rangeID ? nil : $0 }
                // 2文以上・複数行にわたる1文(行ごとにステップの `#line` が変わる = つないだ呼び出し)・範囲の中の範囲を載せる
                let listed = statements.count > 1 || covered.count > 1 || parent != nil
                for covering in covered where !setInThisList.contains(covering) {
                    setInThisList.insert(covering)
                    result.commentByLine[covering] = comment
                    result.rangeByLine[covering] = listed ? rangeID : nil
                }
                if listed {
                    result.endByRange[rangeID] = last.upperBound
                    result.displayByRange[rangeID] = last.lowerBound  // 仮(全部の並びを処理した後に、範囲に直接属する最後の呼び出しの行へ直す)
                    if let parent { result.parentByRange[rangeID] = parent }
                    if comment == nil { result.dynamicRanges.insert(rangeID) }
                }
            }
            var current: (comment: String?, rangeID: Int, items: [CodeBlockItemSyntax])?
            func close() {
                if let run = current, !run.items.isEmpty { record(run.comment, rangeID: run.rangeID, items: run.items) }
                current = nil
            }
            for item in list {
                let lead = item.firstToken(viewMode: .sourceAccurate)?.leadingTrivia ?? []
                // scene・節(condition / action / expectation)の呼び出しを含む文と、ループの文(for / while / repeat)は範囲を作らず切る
                // (中の並びは別に処理する)。ループ(`repeatWhileCanSelect` / `doUntilTrue` の呼び出しを含む)はまとめる仕掛けを作らない = 中の文は周ごとにそのまま出る(ユーザー決定。DR-275)
                if containsScopeBoundaryCall(item) || isLoopStatement(item) || isLoopCallStatement(item) {
                    close()
                    continue
                }
                // if 文と ifCanSelect も範囲を作らない(ループと同じ。DR-284)。直前のコメントは見出しの行のもの = ifCanSelect は自分の行に付け(外の範囲の
                // コメントを外す)、if 文は `ifChains` が運ぶ。中の文は自分のコメントかコマンドの形で出る
                if isBranchStatement(item), let at = line(item, .afterLeadingTrivia) {
                    close()
                    if isIfCanSelectStatement(item) {
                        result.commentByLine[at] = comment(for: item)
                        result.rangeByLine[at] = nil
                    }
                    continue
                }
                if isDescribeCommandCall(item), let at = line(item, .afterLeadingTrivia) {
                    close()
                    current = (nil, at, [])
                    continue
                }
                if let preceding = precedingComment(lead), let at = line(item, .afterLeadingTrivia) {
                    close()
                    current = (preceding, at, [item])
                } else if let trailing = item.lastToken(viewMode: .sourceAccurate).flatMap({ trailingComment($0.trailingTrivia) }),
                          let at = line(item, .afterLeadingTrivia) {
                    close()
                    record(trailing, rangeID: at, items: [item])
                } else if hasBlankLine(lead) || current == nil || hasComment(lead) {
                    // `/* */`・空の `//` も範囲を切る(次のコメント)
                    close()
                } else {
                    current?.items.append(item)
                }
            }
            close()
        }
        // 表示の行 = 範囲に直接属する(いちばん内の範囲がこの範囲の)行のうち、呼び出しが始まる最後の行(DR-275)。文の最初の行では、その行で
        // ステップを記録しない文(ios { }・if・let)や、中より先に記録する文(ifCanSelect)で、コメントが出ない・中の確認の前に出る
        // 候補は文そのものの呼び出し(文の頭の行 = ステップの `#line`)だけ。引数の中の呼び出し・`let x = f()`・ステップを記録しないブロック
        // (`stepLessBlockCalls`)は数えない。まとまり(procedure 等)は、範囲に他の候補が無いときだけ
        let callVisitor = StatementCallVisitor(viewMode: .sourceAccurate)
        callVisitor.walk(node)
        var callLines: [Int: Bool] = [:]  // 行 → まとまりの呼び出しか
        for (item, grouping) in callVisitor.calls { if let at = line(item, .afterLeadingTrivia) { callLines[at] = (callLines[at] ?? true) && grouping } }
        for (item, _) in callVisitor.calls {
            guard let call = item.item.as(FunctionCallExprSyntax.self), let span = lines(of: item), span.lowerBound == span.upperBound else { continue }
            let commands = StatementCallVisitor.chainNames(call).filter(DescribeCommandCollector.commandNames.contains)  // 外 → 内 = 最後に走るものが先頭
            if commands.count >= 2, let tail = commands.first {
                result.chainTailByLine[span.lowerBound] = tail
                if Set(commands).count < commands.count { result.chainLengthByLine[span.lowerBound] = commands.count }
            }
        }
        var lastCall: [Int: (line: Int, grouping: Bool)] = [:]
        for (covered, id) in result.rangeByLine {
            guard let grouping = callLines[covered] else { continue }
            if let current = lastCall[id], (current.grouping == false && grouping) || (current.grouping == grouping && current.line > covered) { continue }
            lastCall[id] = (covered, grouping)
        }
        for (id, display) in lastCall { result.displayByRange[id] = display.line }
        result.ifChains = ifChains(within: node) { line($0, $1) }
        return result
    }

    /// 文そのものが呼び出し(つないだ呼び出しを含む)の文と、それがまとまり(`groupingCalls`)か。まとまりの中は見ない = まとまりは呼び出しの行で
    /// 名前の1行になる(表示の行がその中に入ると、まとまりの中は範囲の表示を通らず、コメントが区切りまで出ない)
    final class StatementCallVisitor: SyntaxVisitor {
        var calls: [(CodeBlockItemSyntax, Bool)] = []
        override func visit(_ node: ClosureExprSyntax) -> SyntaxVisitorContinueKind { DescribeCommandCollector.isServerBlock(node) ? .skipChildren : .visitChildren }

        static func chainNames(_ call: FunctionCallExprSyntax) -> [String] {
            var names: [String] = []
            var current: ExprSyntax? = ExprSyntax(call)
            while let expr = current, let call = expr.as(FunctionCallExprSyntax.self) {
                if let name = call.calledExpression.as(DeclReferenceExprSyntax.self)?.baseName.text { names.append(name); break }
                guard let member = call.calledExpression.as(MemberAccessExprSyntax.self) else { break }
                names.append(member.declName.baseName.text)
                current = member.base
            }
            return names
        }
        override func visit(_ node: CodeBlockItemSyntax) -> SyntaxVisitorContinueKind {
            guard let call = node.item.as(FunctionCallExprSyntax.self) else { return .visitChildren }
            let name = call.calledExpression.as(DeclReferenceExprSyntax.self)?.baseName.text
                ?? call.calledExpression.as(MemberAccessExprSyntax.self)?.declName.baseName.text
            if let name, DescribeCommandCollector.stepLessBlockCalls.contains(name) { return .visitChildren }
            // つないだ呼び出し(`select(…).textIs(…)`・`ifCanSelect(…) { }.ifElse { }`)はどれかが DSL のコマンドなら候補
            guard Self.chainNames(call).contains(where: DescribeCommandCollector.commandNames.contains) else { return .visitChildren }
            let grouping = name.map { DescribeCommandCollector.groupingCalls.contains($0) } ?? false
            calls.append((node, grouping))
            // まとまりと verify は自分の行を中の後に記録する = 中の呼び出しを表示の行にしない(verify の行で出す)
            return grouping || name == "verify" ? .skipChildren : .visitChildren
        }
    }

    /// 関数・イニシャライザの宣言(本体を持つもの)
    private final class FunctionVisitor: SyntaxVisitor {
        var spans: [Syntax] = []
        override func visit(_ node: FunctionDeclSyntax) -> SyntaxVisitorContinueKind {
            if node.body != nil { spans.append(Syntax(node)) }
            return .visitChildren
        }
        override func visit(_ node: InitializerDeclSyntax) -> SyntaxVisitorContinueKind {
            if node.body != nil { spans.append(Syntax(node)) }
            return .visitChildren
        }
    }

    /// ループ(for-in / while / repeat-while)の本体
    private final class LoopVisitor: SyntaxVisitor {
        var bodies: [CodeBlockSyntax] = []
        override func visit(_ node: ForStmtSyntax) -> SyntaxVisitorContinueKind { bodies.append(node.body); return .visitChildren }
        override func visit(_ node: WhileStmtSyntax) -> SyntaxVisitorContinueKind { bodies.append(node.body); return .visitChildren }
        override func visit(_ node: RepeatStmtSyntax) -> SyntaxVisitorContinueKind { bodies.append(node.body); return .visitChildren }
    }

    /// DSL のコマンドの名前(`FTCore.DSLCommandIndex.all` と一致 = `DescribeCommandCollectorIndexSyncTests`。マクロは FTCore を引かない)。
    /// 表示の行の候補はこの名前の呼び出しだけ = 利用者の関数(ステップは関数のファイル・行で記録される)を表示の行にしない
    static let commandNames: Set<String> = [
        "account", "action", "addMedia", "android", "appIs", "appSwitcher", "back", "checkIsOFF", "checkIsON", "clearAppData",
        "clearInput", "clearMemo", "clearRunMemo", "clearStubs", "condition", "countIs", "currentVariant", "data", "dataFile", "describeCommand",
        "disableHandler", "doUntilTrue", "doubleTap", "enableHandler", "enabledIsFalse", "enabledIsTrue", "exist", "existImage",
        "expectation", "fake", "findImage", "findImages", "flickBottomToTop", "flickCenterToBottom", "flickCenterToLeft", "flickCenterToRight",
        "flickCenterToTop", "flickLeftToRight", "flickRightToLeft", "flickTopToBottom", "fold", "gesture", "hideKeyboard", "hinge", "hold",
        "home", "httpRequest", "idIs", "ifCanSelect", "imageIs", "installApp", "ios", "iosAlertHandler", "irregularHandler",
        "keyboardIsNotShown", "keyboardIsShown", "lastElement", "launchApp", "memoTextAs", "notExist", "openURL", "pinchIn", "pinchOut",
        "pressEnter", "procedure", "readMemo", "readRunMemo", "receivedRequests", "recordRequests", "removeApp", "repeatWhileCanSelect", "restartApp", "rotateTo",
        "runMemoTextAs", "scenario", "scene", "screenLooksLike", "screenshot", "scrollDown", "scrollLeft", "scrollRight", "scrollTo",
        "scrollToBottom", "scrollToLeftEdge", "scrollToRightEdge", "scrollToTop", "scrollUp", "select", "setAppearance", "setPickerValue",
        "setSliderValue", "setTextSize", "stub", "suppressHandler", "swipe", "swipeBy", "swipeElementToElement", "swipePointToPoint", "tap",
        "tapAppIcon", "terminateApp", "textContains", "textContainsNot", "textEndsWith", "textEndsWithNot", "textIs", "textIsEmpty",
        "textIsNot", "textIsNotEmpty", "textMatches", "textMatchesDateFormat", "textMatchesNot", "textStartsWith", "textStartsWithNot",
        "thisContains", "thisContainsNot", "thisEndsWith", "thisEndsWithNot", "thisIs", "thisIsBlank", "thisIsEmpty", "thisIsFalse",
        "thisIsGreaterThan", "thisIsGreaterThanOrEqual", "thisIsLessThan", "thisIsLessThanOrEqual", "thisIsNot", "thisIsNotBlank",
        "thisIsNotEmpty", "thisIsTrue", "thisMatches", "thisMatchesDateFormat", "thisMatchesNot", "thisStartsWith", "thisStartsWithNot",
        "type", "unfold", "useHandler", "valueContains", "valueContainsNot", "valueEndsWith", "valueEndsWithNot", "valueIs",
        "valueIsEmpty", "valueIsNot", "valueIsNotEmpty", "valueMatches", "valueMatchesDateFormat", "valueMatchesNot", "valueStartsWith",
        "valueStartsWithNot", "verify", "wait", "waitForClose", "waitForDisplay", "waitForSettle", "withRunLock", "withScrollDown",
        "withScrollLeft", "withScrollRight", "withScrollUp", "withoutContainerInference", "withoutFastSwipe", "withoutScroll", "writeMemo", "writeRunMemo"
    ]

    /// 自分の行でステップを記録しないブロックの呼び出し(表示の行の候補にしない)
    static let stepLessBlockCalls: Set<String> = flatBlockCalls.subtracting(["verify"])

    /// 中のステップを名前の行にまとめる呼び出し(`FTDriveCore.runGroup` を使う)
    static let groupingCalls: Set<String> = ["procedure", "repeatWhileCanSelect", "doUntilTrue"]

    /// 文がループ(for-in / while / repeat-while)か
    static func isLoopStatement(_ item: CodeBlockItemSyntax) -> Bool {
        item.item.is(ForStmtSyntax.self) || item.item.is(WhileStmtSyntax.self) || item.item.is(RepeatStmtSyntax.self)
    }

    /// 文が周回の呼び出し(`repeatWhileCanSelect` / `doUntilTrue`)か。for / while と同じく範囲を切る(直前のコメントの範囲に入れると周の行が前のステップの子に並ぶ)
    static func isLoopCallStatement(_ item: CodeBlockItemSyntax) -> Bool {
        guard let call = item.item.as(FunctionCallExprSyntax.self) else { return false }
        return StatementCallVisitor.chainNames(call).contains { $0 == "repeatWhileCanSelect" || $0 == "doUntilTrue" }
    }

    /// 文が `scopeBoundaryCalls`(scene・節)の呼び出しを含むか
    static func containsScopeBoundaryCall(_ item: CodeBlockItemSyntax) -> Bool {
        final class CallVisitor: SyntaxVisitor {
            var found = false
            override func visit(_ node: FunctionCallExprSyntax) -> SyntaxVisitorContinueKind {
                let name = node.calledExpression.as(DeclReferenceExprSyntax.self)?.baseName.text
                    ?? node.calledExpression.as(MemberAccessExprSyntax.self)?.declName.baseName.text
                if let name, DescribeCommandCollector.scopeBoundaryCalls.contains(name) { found = true; return .skipChildren }
                return .visitChildren
            }
        }
        let visitor = CallVisitor(viewMode: .sourceAccurate)
        visitor.walk(item)
        return visitor.found
    }

    /// 文が `describeCommand(…)` の呼び出しか
    static func isDescribeCommandCall(_ item: CodeBlockItemSyntax) -> Bool {
        guard let call = item.item.as(FunctionCallExprSyntax.self) else { return false }
        return (call.calledExpression.as(DeclReferenceExprSyntax.self)?.baseName.text
            ?? call.calledExpression.as(MemberAccessExprSyntax.self)?.declName.baseName.text) == "describeCommand"
    }

    /// 先頭トークンの前にコメント(種類を問わない)があるか
    static func hasComment(_ trivia: Trivia) -> Bool {
        trivia.pieces.contains {
            switch $0 {
            case .lineComment, .docLineComment, .blockComment, .docBlockComment: return true
            default: return false
            }
        }
    }

    /// 先頭トークンの前に空行(改行が2つ以上続く所)があるか
    static func hasBlankLine(_ trivia: Trivia) -> Bool {
        var newlines = 0
        for piece in trivia.pieces {
            switch piece {
            case .spaces, .tabs: continue
            case .newlines(let n), .carriageReturnLineFeeds(let n), .carriageReturns(let n):
                newlines += n
                if newlines >= 2 { return true }
            default: newlines = 0
            }
        }
        return false
    }

    /// 文の行番号 → 入れ子の深さ(実行ログの字下げ。0 は載せない)。数えるのは、いちばん近い節の境界までにある
    /// Swift の制御構文の本体(if / else / do / catch / guard / defer・switch の case。ループ = for / while / repeat は足さない)と、
    /// 呼び出しに渡したクロージャ(ifCanSelect 等の DSL のブロック・利用者の関数のブロック)。
    /// 境界 = 関数・イニシャライザ・アクセサの本体と、`ScopeBoundaryCalls` の呼び出しのクロージャ(そこで 0 に戻る)
    static func depths(within node: some SyntaxProtocol,
                       context: some MacroExpansionContext) -> [Int: Int] {
        let visitor = Visitor(viewMode: .sourceAccurate)
        visitor.walk(node)
        var byLine: [Int: Int] = [:]
        var seenLines = Set<Int>()
        for item in visitor.items {
            let depth = depth(of: item)
            guard let location = context.location(of: item, at: .afterLeadingTrivia, filePathMode: .filePath),
                  let line = location.line.as(IntegerLiteralExprSyntax.self)
                    .flatMap({ Int($0.literal.text) }) else { continue }
            // 前順 = 行で始まるいちばん外の文が先に来る。1行に書いたブロック付きの文は、中の文の段を取らない
            guard seenLines.insert(line).inserted, depth > 0 else { continue }
            byLine[line] = depth
        }
        return byLine
    }

    /// クロージャの深さを 0 に戻す呼び出し(シナリオの骨組み。ここに入れたクロージャの中は節の見出しの直下に出る)
    static let scopeBoundaryCalls: Set<String> = ["scenario", "scene", "condition", "action", "expectation"]
    /// クロージャが深さを足さない呼び出し(DR-274)。verify は中のステップの後に自分の1行を記録する・他は自分の行を持たない
    /// = どれも字下げすると直前の行の子に見えるだけ。ios / android は中が走るかを決めるが、自分の行も見出しも無いのでここ(DR-296)。
    /// 中が走るかを決め自分の行を持つブロック(ifCanSelect 等)はここに入れない
    static let flatBlockCalls: Set<String> = [
        "verify", "withScrollDown", "withScrollUp", "withScrollLeft", "withScrollRight", "withoutScroll",
        "suppressHandler", "useHandler", "withoutContainerInference", "withoutFastSwipe", "ios", "android",
        "update",  // Fake の状態の書き換え(中で DSL のコマンドは使わない)
    ]
    /// クロージャが深さを足す呼び出し(中が走るかを決める・自分の行を持つ。DR-274)。上の2つと合わせて、ブロックを受ける DSL の公開関数を
    /// 全部どれか1つに分類する(`DSLBlockCallClassificationTests` が FTDSL を走査して漏れと重複を落とす = 新しいブロックのコマンドは扱いを
    /// 決めてから足す)。`depth(of:)` は上の2つ以外を全部 +1 するので、この集合は分類の表として持つ
    static let indentingBlockCalls: Set<String> = [
        "ifCanSelect", "ifElse", "repeatWhileCanSelect", "doUntilTrue", "procedure",
        "hold", "gesture", "withRunLock",
    ]

    /// リクエストが届いた時に別のスレッドで動くブロック。中にステップは無いので、コメント・字下げ・if の見出しのどれにも使わない
    static let serverBlockCalls: Set<String> = ["stub", "fake"]

    static func isServerBlock(_ closure: ClosureExprSyntax) -> Bool {
        calleeName(ofClosure: closure).map(serverBlockCalls.contains) ?? false
    }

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
                // 関数等の本体はここで終わる(次の周回で宣言に当たる)。ループ(for / while / repeat)の本体は段を足さない
                // (自分の行が無く、直前の無関係な行の子に見えるだけ = DR-274)。それ以外の本体は制御構文 = 1段
                if let parent = block.parent,
                   !(parent.is(FunctionDeclSyntax.self) || parent.is(InitializerDeclSyntax.self)
                     || parent.is(DeinitializerDeclSyntax.self) || parent.is(AccessorDeclSyntax.self)
                     || parent.is(ForStmtSyntax.self) || parent.is(WhileStmtSyntax.self) || parent.is(RepeatStmtSyntax.self)) {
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
    static func calleeName(ofClosure closure: ClosureExprSyntax) -> String? {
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

    private final class ListVisitor: SyntaxVisitor {
        var lists: [CodeBlockItemListSyntax] = []
        override func visit(_ node: ClosureExprSyntax) -> SyntaxVisitorContinueKind { DescribeCommandCollector.isServerBlock(node) ? .skipChildren : .visitChildren }
        override func visit(_ node: CodeBlockItemListSyntax) -> SyntaxVisitorContinueKind {
            lists.append(node)
            return .visitChildren
        }
    }

    private final class Visitor: SyntaxVisitor {
        var items: [CodeBlockItemSyntax] = []
        override func visit(_ node: ClosureExprSyntax) -> SyntaxVisitorContinueKind { DescribeCommandCollector.isServerBlock(node) ? .skipChildren : .visitChildren }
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
