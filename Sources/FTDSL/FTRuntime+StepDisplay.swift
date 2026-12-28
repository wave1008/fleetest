// ステップの表示(実行ログ・レポートの1行)を決める部分: ソースコメント・`describeCommand` の予約(DR-273)・コメントが覆う範囲(DR-275)・ブロックの入れ子の深さ・まとまり(procedure 等)。
// 記録そのもの(recordStep)は FTRuntime.swift。ここの関数は stateLock の中で呼ぶもの(source* / resolveOwnComment / stepDepth)と、
// DSL スレッドから呼ぶもの(setPending / flush / runGroup)に分かれる(各 doc)

import Foundation
import FTCore

/// FTDriveCore._stepDisplay の中身
struct StepDisplayState {
    /// `describeCommand` が置いた説明(直後のステップの表示になる)
    var pending: (text: String, file: String, line: Int)?
    /// `describeCommand` を使ったステップの行。**同じ行でつないだ続き**(まだその行で出ていないコマンド)にだけ同じ説明を付けて畳む
    /// (ループで同じ行に戻った2回目以降は「直後」ではないので付けない)。key は行の続きの鍵(回ごとに別 = 前の回に畳まない)
    var dynamicLine: (file: String, line: Int, key: String, text: String, commands: Set<String>)?
    var dynamicSeq = 0
    /// いちばん外のまとまり(procedure 等)を呼んだ行の深さ(中のステップの字下げ)
    var groupDepth = 0
    /// 開いているまとまりの種類(groupStack と並ぶ。true = procedure・false = repeatWhileCanSelect / doUntilTrue の周回)と、いちばん外を呼んだ位置
    var groupIsProcedure: [Bool] = []
    var groupCall: (file: String, line: Int)?
    /// 記録中のスキップが、記録の直後にシナリオを打ち切る(`skipScenarioNotApplicable`)= 範囲の表示の行も区切りも来ない
    /// (`closeCommentRanges` は打ち切り後に出さない)ので、範囲のコメントはそのスキップの行で出す
    var skipEndsScenario = false
    /// 開いた、コメントが覆う範囲(開いた順。DR-275)。表示の行で出し、区切りまでに出さなかった範囲は区切りで1行出す
    var openRanges: [OpenCommentRange] = []
    /// 区切りの1行(`closeCommentRanges` が記録する command "comment")の説明と、字下げを取る行(範囲の最初の文)
    var rowComment: String?
    var rowDepthLine: Int?
    /// 表示の段(`DisplayDepthStack`)と、それを始め直す区切りの鍵(scene・節。画像の後も始め直す)
    var depthStack = DisplayDepthStack()
    var depthKey: String?
    /// if 文の見出しの行の判定の控え(DR-284。`FTRuntime+BranchHeading.swift`)
    var branch = BranchHeadingState()
}

/// 表示の段(実行ログ・レポート・拡張が字下げに使う ScenarioEvent.depth / DSLStepRecord.depth)を記録の時に1回だけ決める(DR-281)。
/// ソースの段(DR-274)のうち、前に出した行の中で今の行の祖先(ソースの段が浅い)だけを数える。
/// Markdown の入れ子は直前の項目より1段深くまで(2段以上深い字下げは段落の続き・コードの段になる)で、自分の行を持たないブロック
/// (Swift の if 等)が重なるとソースの段は飛ぶ。直前の行の段 + 1 で詰める形は、節の先頭で繰り返す段(ループの中の if 等)で1周目だけ
/// 段 0 に詰まり2周目以降が1周目の子に見えた = 詰めた量を同じ段の続く行へ持ち越す必要がある
struct DisplayDepthStack {
    private var open: [Int] = []
    /// 今の行の段。読むだけ(出さない行 = 畳んだ続きで祖先を崩さない)
    func shown(for depth: Int) -> Int { open.filter { $0 < depth }.count }
    /// 出した行で祖先を更新する(同じ段以上の前の行は閉じる)。失敗の行は積まない = 下は理由の子の項目なので、
    /// 次の行を同じ段より深くしない
    mutating func record(_ depth: Int, failed: Bool) {
        close(from: depth)
        if !failed { open.append(depth) }
    }
    /// 出さない行(節の外の成功・スキップ)も、同じ段以上の前の行の終わりを言う = 後ろの行を隠れた行の前の行の子に見せない(DR-296)
    mutating func close(from depth: Int) {
        while let last = open.last, last >= depth { open.removeLast() }
    }
}

/// コメントが覆う範囲の、実行中の控え。開いたら区切り(節・scene・前後処理・scenario の終わり)まで閉じない
/// (範囲を抜けた瞬間は行の順から決められない = 関数呼び出し・verify の記録の順・ループで割れる)
struct OpenCommentRange {
    let file: String
    let id: Int
    let display: Int
    var comment: String
    /// 表示の行で出した(区切りの1行を出さない)
    var displayed = false
    /// 範囲の中で失敗した(その場でコメントに ❌ を出した = 打ち切りで飛んだ表示の行を出さない)
    var failed = false
}

extension FTDriveCore {
    /// 表示の段を1回だけ決める(DR-281。stepDisplay から stateLock の中で呼ぶ)。実行ログ・レポート・拡張は字下げするだけ = 描き手ごとに詰め直さない
    func displayDepth(sourceDepth: Int, continuesLine: Bool, status: StepResult.Status, note: String?, hasImage: Bool) -> Int {
        let key = "\(currentSceneIndex.map(String.init) ?? "-"):\(currentSection ?? "")"
        if key != _stepDisplay.depthKey { _stepDisplay.depthStack = DisplayDepthStack(); _stepDisplay.depthKey = key }
        // 打ち切りの後に飛ばされたステップは、分岐を評価していない = 前の行の子に並べず段 0 で出す(積まない)
        if scenarioAborted, status.eventStatus.status == "skipped", note == nil { return 0 }
        let shown = _stepDisplay.depthStack.shown(for: sourceDepth)
        if !StepLineFolding.folds(continuesLine: continuesLine, status: status.eventStatus.status) {
            if StepLogLayout.hiddenOutsideSections(section: currentSection, status: status.eventStatus.status, note: note) {
                _stepDisplay.depthStack.close(from: sourceDepth)
            } else {
                _stepDisplay.depthStack.record(sourceDepth, failed: { if case .failed = status { return true }; return false }())
            }
        }
        // 画像(レポートでは項目の外の HTML)の後は箇条書きが切れる = 次の行は段 0 から
        if hasImage { _stepDisplay.depthStack = DisplayDepthStack() }
        return shown
    }

    /// ステップの位置のソースコメント(@TestClass の表 → @DescribeCommands の表の順。stateLock の中で呼ぶ)
    func sourceComment(relativeFile: String, line: Int) -> String? {
        guard line != 0 else { return nil }
        if let table = describeCommands, relativePath(table.file) == relativeFile, let text = table.byLine[line] { return text }
        for table in sharedDescribeCommands where relativePath(table.file) == relativeFile {
            if let text = table.byLine[line] { return text }
        }
        return nil
    }

    /// ステップの行が属する範囲の連なり(内 → 外。id と表示の行)。stateLock の中で呼ぶ
    func sourceRanges(relativeFile: String, line: Int) -> [(id: Int, display: Int, dynamic: Bool)] {
        guard line != 0 else { return [] }
        let tables = [describeCommands].compactMap { $0 } + sharedDescribeCommands
        for table in tables where relativePath(table.file) == relativeFile {
            guard var id = table.rangeByLine[line] else { continue }
            var chain: [(id: Int, display: Int, dynamic: Bool)] = []
            while chain.count < 64 {  // 循環の防ぎ(表はマクロが作る = 起きない)
                chain.append((id, table.displayByRange[id] ?? id, table.dynamicRanges.contains(id)))
                guard let parent = table.parentByRange[id] else { break }
                id = parent
            }
            return chain
        }
        return []
    }

    /// 開いた範囲を全部閉じる(区切り = 節・scene・前後処理・scenario の終わり)。表示の行が走らなかった範囲(最後の文が分岐で通らなかった等)は、
    /// 説明だけの1行(command "comment"。✅ は付けない = 最後の確認は走っていない)を開いた順に出す。打ち切りの後は出さない(失敗の行が既に出ている)
    /// `endingAt`: その行(procedure の呼び出し)を表示の行に持つ範囲だけを閉じる。procedure の締めはまとまりの中で記録されて範囲を通らないので、
    /// 範囲が procedure を2つ以上覆うと(表示の行 = 後ろの procedure)区切りまで残り、ループでは全周の説明が節の終わりに並んだ
    func closeCommentRanges(endingAt: (file: String, line: Int)? = nil) {
        let closed = withState { () -> [OpenCommentRange] in
            guard let endingAt else {
                let closed = _stepDisplay.openRanges
                _stepDisplay.openRanges = []
                return closed
            }
            let ending = { (r: OpenCommentRange) in r.file == endingAt.file && r.display == endingAt.line }
            let closed = _stepDisplay.openRanges.filter(ending)
            _stepDisplay.openRanges.removeAll(where: ending)
            return closed
        }
        recordUnshownRanges(closed)
    }

    /// 閉じた範囲のうち表示の行で出さなかったものを、説明だけの1行(command "comment")で出す(打ち切りの後は出さない)
    private func recordUnshownRanges(_ closed: [OpenCommentRange]) {
        for open in closed where !open.displayed && !open.failed && !scenarioAborted {
            withState { _stepDisplay.rowComment = open.comment; _stepDisplay.rowDepthLine = open.id }
            recordStep(description: "comment \"\(open.comment)\"", status: .passed, file: open.file, line: open.display, command: "comment")
        }
    }

    /// 周回(repeatWhileCanSelect / doUntilTrue)の1周の出口で、その周の本体の中の範囲(id が呼んだ行より後ろ)を閉じる。表示の行がその周に走らなかった
    /// (自分の理由のスキップ等)範囲は、次の周に持ち越すと周ごとに出ず、ループの後ろで1回だけ出る
    private func closeLoopBodyRanges(file: String, callLine: Int) {
        let stepFile = relativePath(file)
        let closed = withState { () -> [OpenCommentRange] in
            // 同じ関数の中だけ(ループを含む関数が呼び手より上の行にあると、呼び手の範囲も id > callLine になる)
            let inBody = { (r: OpenCommentRange) in
                r.file == stepFile && r.id > callLine && self.sameFunction(relativeFile: stepFile, line: r.id, other: callLine)
            }
            let closed = _stepDisplay.openRanges.filter(inBody)
            _stepDisplay.openRanges.removeAll(where: inBody)
            return closed
        }
        recordUnshownRanges(closed)
    }

    /// このステップより前に終わった範囲を閉じる: 範囲の表示の行が走らないまま(今の OS で走らない `ios { }` の中・走らなかった `if` の中)、
    /// 次の範囲(同じファイルの別の範囲に属するステップ)が始まったら、説明だけの1行をその前に出す(区切りまで残すと後の範囲の行より後ろへずれる)。
    /// 閉じるのは、範囲と同じ関数の中で、範囲の終わりの行(ブロックの閉じ括弧まで)より後ろのステップだけ。範囲に属さないステップ・別のファイル・
    /// 呼んだ別の関数の中・範囲のブロックの中(verify の本体の for 等)では閉じない = 閉じて表示の行で開き直すと、同じコメントが2回出る。
    /// recordStep の入口(stateLock の外)で呼ぶ
    func closeRangesFinished(before file: String, line: Int) {
        let finished = withState { () -> [OpenCommentRange] in
            guard !_stepDisplay.openRanges.isEmpty, !scenarioAborted else { return [] }
            let stepFile = relativePath(file)
            let ids = Set(sourceRanges(relativeFile: stepFile, line: line).map(\.id))
            guard !ids.isEmpty else { return [] }
            let done = { (r: OpenCommentRange) in
                r.file == stepFile && !ids.contains(r.id) && !r.displayed && !r.failed
                    && line > self.rangeEnd(relativeFile: stepFile, id: r.id, display: r.display)
                    && self.sameFunction(relativeFile: stepFile, line: r.id, other: line)
            }
            let finished = _stepDisplay.openRanges.filter(done)
            _stepDisplay.openRanges.removeAll(where: done)
            return finished
        }
        for open in finished {
            withState { _stepDisplay.rowComment = open.comment; _stepDisplay.rowDepthLine = open.id }
            recordStep(description: "comment \"\(open.comment)\"", status: .passed, file: open.file, line: open.display, command: "comment")
        }
    }

    /// 範囲が終わる行(表に無ければ表示の行)。stateLock の中で呼ぶ
    private func rangeEnd(relativeFile: String, id: Int, display: Int) -> Int {
        for table in [describeCommands].compactMap({ $0 }) + sharedDescribeCommands where relativePath(table.file) == relativeFile {
            if let end = table.endByRange[id] { return end }
        }
        return display
    }

    /// 1行でつないだ DSL のコマンドの最後の名前(表の `chainTailByLine`)。stateLock の中で呼ぶ
    private func chainTail(relativeFile: String, line: Int) -> String? {
        for table in [describeCommands].compactMap({ $0 }) + sharedDescribeCommands where relativePath(table.file) == relativeFile {
            if let tail = table.chainTailByLine[line] { return tail }
        }
        return nil
    }

    /// 鎖に同じコマンド名が2回以上入る行の、鎖のコマンド数(表の `chainLengthByLine`)。stateLock の中で呼ぶ
    private func chainLength(relativeFile: String, line: Int) -> Int? {
        for table in [describeCommands].compactMap({ $0 }) + sharedDescribeCommands where relativePath(table.file) == relativeFile {
            if let length = table.chainLengthByLine[line] { return length }
        }
        return nil
    }

    /// 2つの行が同じ関数の中か(関数の表が無いファイルは同じとみなす)。表のどれにも入らない行(別の登録の関数・表の外)は別の関数。stateLock の中で呼ぶ
    func sameFunction(relativeFile: String, line a: Int, other b: Int) -> Bool {
        var spans: [Int: Int] = [:]
        for table in [describeCommands].compactMap({ $0 }) + sharedDescribeCommands where relativePath(table.file) == relativeFile {
            spans.merge(table.functionSpans) { first, _ in first }
        }
        guard !spans.isEmpty else { return true }
        func innermost(_ line: Int) -> Int? { spans.filter { $0.key <= line && line <= $0.value }.keys.max() }
        guard let x = innermost(a), let y = innermost(b) else { return false }
        return x == y
    }

    /// ステップの位置のブロックの入れ子の深さ(実行ログ・レポートの字下げ。表の無いファイル・行は 0。stateLock の中で呼ぶ)
    func sourceDepth(relativeFile: String, line: Int) -> Int {
        guard line != 0 else { return 0 }
        // 同じファイルに @TestClass と @DescribeCommands の関数が同居しうる = クラスの表に無ければ共有の表も見る(sourceComment と同じ)
        if let table = describeCommands, relativePath(table.file) == relativeFile, let depth = table.depthByLine[line] {
            return depth
        }
        for table in sharedDescribeCommands where relativePath(table.file) == relativeFile {
            if let depth = table.depthByLine[line] { return depth }
        }
        return 0
    }

    /// ステップの表示にソースコメント・`describeCommand` の説明・分岐の見出しを使う節か(condition / action / expectation の中だけ。ユーザー決定。
    /// 集合は `StepLogLayout.displaySections`)。外(scene の直下・前後処理)のステップはコマンドの形で出す
    var commentsShownInCurrentSection: Bool { StepLogLayout.displaySections.contains(currentSection ?? "") }

    /// `describeCommand`(DR-273)。前の説明がまだ使われていなければ先に1行で出す。condition / action / expectation の外では置かない(何も出さない)
    func setPendingDescription(_ text: String, file: String, line: Int) {
        flushPendingDescription(closingRanges: false)
        guard commentsShownInCurrentSection else { return }
        // 改行は空白に(実行ログの1行・レポートの1項目を割らない)・空の説明は置かない(コマンドのまま出す = 空の行を出さない)
        let oneLine = String(text.map { $0.isNewline ? " " : $0 }).trimmingCharacters(in: .whitespaces)
        guard !oneLine.isEmpty else { return }
        withState { _stepDisplay.pending = (oneLine, file, line) }
    }

    /// 使われなかった describeCommand を、説明だけの1行(コマンド `describeCommand`。実行ログ・レポートは ✅ を付けない)として記録する。
    /// 区切り(節・scene・前後処理・scenario の終わり、procedure 等のまとまり・verify の入口と出口)で呼ぶ。`closingRanges` = 範囲も閉じる
    /// (節・scene・前後処理・scenario の終わりだけ。まとまり・verify の入口と出口は範囲の中にありうる = 閉じると表示の行で開き直して2回出る)
    func flushPendingDescription(closingRanges: Bool = true) {
        if closingRanges { closeCommentRanges() }
        guard let pending = withState({ _stepDisplay.pending }) else { return }
        // 記録が pending を消費する(comment = 説明の文字列)
        recordStep(description: "describeCommand \"\(pending.text)\"",
                   status: scenarioAborted ? .skipped(skipReason) : .passed,
                   file: pending.file, line: pending.line, command: "describeCommand")
    }

    /// 予約の説明が、`line` を含むその説明自身の範囲(id = describeCommand の行)を持つなら、その範囲を説明で開いて予約を使い切る。
    /// `closesInside`(procedure = 締めの行をまとまりの中で記録する)で、範囲の表示の行が `line` そのもの(procedure の呼び出しで範囲が終わる)
    /// なら開かない = 予約は呼び手が1行で出す(締めの行は範囲を通らないので、開くと節の区切りまで残り、ループでは全周の説明が節の終わりに
    /// 並んだ)。周回(repeatWhileCanSelect / doUntilTrue)の締めはまとまりの外で範囲を通るので、従来どおり開く(締めの行に説明が付く)
    func openPendingDescriptionRange(file: String, line: Int, closesInside: Bool) {
        withState {
            let stepFile = relativePath(file)
            guard let pending = _stepDisplay.pending, relativePath(pending.file) == stepFile,
                  let range = sourceRanges(relativeFile: stepFile, line: line).first(where: { $0.id == pending.line }),
                  !(closesInside && range.display == line) else { return }
            _stepDisplay.pending = nil
            _stepDisplay.openRanges.append(OpenCommentRange(file: stepFile, id: range.id, display: range.display, comment: pending.text))
        }
    }

    /// 名前付きのまとまり(procedure と repeatWhileCanSelect / doUntilTrue の周回が使う)。記録上の見え方だけを変え、実行・失敗セマンティクスは
    /// 素の列と同じ。中のステップは名前の行の続き(成功は畳む)で、名前の行は呼び手が記録する(procedure の締め・周回のコマンドの行)。
    /// file / line: 呼んだ位置(中のステップの字下げ = いちばん外を呼んだ行の深さ)
    /// closesInside: 締めの行をまとまりの中で記録する(procedure)か。周回は false(締めはまとまりの外)
    /// procedure のまとまりの中か(周回だけのまとまりは含めない)。レポートが畳むのは procedure の中の行だけ
    var insideProcedureGroup: Bool { withState { _stepDisplay.groupIsProcedure.contains(true) } }

    func runGroup(_ title: String, file: String, line: Int, closesInside: Bool, _ body: () -> Void) {
        // 中のステップは見出しの判定を通らない(まとまりの中の if は見出しを出さない)ので、入口の行で外の if の見出しを先に出す
        recordBranchHeadings(file: file, line: line, command: closesInside ? "procedure" : nil)
        // 直前の describeCommand は procedure 等の名前の行にも中の最初のステップにも当てず、1行で出す(DR-273)。ただし呼んだ行がその説明自身の
        // 範囲(DR-275)の中なら、その範囲をその説明で開く(範囲の後の文が説明で出る。1行に出し切ると後の文がコマンドのまま出る)
        openPendingDescriptionRange(file: file, line: line, closesInside: closesInside)
        flushPendingDescription(closingRanges: false)
        // procedure の外のまとまりの入口で、先に終わった範囲を閉じる(procedure の中では閉じない = 閉じた行が procedure の中の行になり、
        // レポートが中の成功の行として畳む。周回の中の行は畳まれないので閉じる = 次の範囲より後ろへずれない)
        if !insideProcedureGroup { closeRangesFinished(before: file, line: line) }
        withState {
            if groupStack.isEmpty {
                _stepDisplay.groupDepth = sourceDepth(relativeFile: relativePath(file), line: line)
                _stepDisplay.groupCall = (relativePath(file), line)
            }
            _stepDisplay.groupIsProcedure.append(closesInside)
        }
        groupStack.append(title)
        body()
        // 中で置いて使われなかった説明は中の1行として出し切る(出口で残すと外の次のステップの表示を奪う)
        flushPendingDescription(closingRanges: false)
        groupStack.removeLast()
        withState { _ = _stepDisplay.groupIsProcedure.popLast() }
        if closesInside, groupStack.isEmpty { closeCommentRanges(endingAt: (relativePath(file), line)) }
        if !closesInside { closeLoopBodyRanges(file: file, callLine: line) }
    }

    /// recordStep の表示の欄: いちばん外のまとまり・ステップ自身の説明・表示(まとまりの中はその名前)・行の続き・字下げの深さ。stateLock の中で呼ぶ。
    /// まとまりの中のステップは全部その名前をコメントに持つ行の続き(成功なら畳む。失敗は名前の行に ❌ と理由)・いちばん外の procedure の締めだけが
    /// 名前の行(DR-275)。周回(repeatWhileCanSelect / doUntilTrue)の本体の中で自分の `//` の範囲に属するステップだけは、まとまりの名前でなく
    /// 範囲の表示(周ごとに範囲の最後で1回・自分の理由のスキップはコマンドの形)で出す。
    /// stepFile は relativePath を通したもの(呼び手の file は生の #filePath のことも相対化済みのこともある)
    /// skippedOnItsOwn = 打ち切りでなく自分の理由で飛ばしたステップ(select が見つけられなかった・FM が使えない等)。行の続きにしない =
    /// 畳まずに自分の行で出す(続きのスキップを畳む `StepLineFolding` は、頭の行と同じ打ち切りで走らなかった続きだけを畳む前提)
    /// measured = 応答時間を測ったステップ(畳まない = レポートの計測値と後から足す目印を残す)
    /// note = 注記(警告の類。成功でも畳まない。描き手が行の下に子の行で出す = DR-283。範囲の途中ならコマンドの形で出す)
    /// depth = 表示の段(ソースの段を `displayDepth` で詰めた値。DR-281)。hasImage = このステップが画像を持つ(次の行の段を始め直す)
    /// branchTaken = ifCanSelect の成否(DR-284)。自分のコメントで出す行は `<コメント> → true|false` にする(まとまりの中は名前の行・
    /// condition / action / expectation の外 = 付けない)
    func stepDisplay(stepFile: String, line: Int, command: String?, status: StepResult.Status, measured: Bool = false, note: String? = nil,
                     hasImage: Bool = false, branchTaken: Bool? = nil, redact: (String) -> String)
        -> (outerGroup: String?, ownComment: String?, comment: String?, continuesLine: Bool, depth: Int) {
        var shown = sourceStepDisplay(stepFile: stepFile, line: line, command: command, status: status, measured: measured, note: note,
                                      redact: redact)
        if let branchTaken, shown.outerGroup == nil, commentsShownInCurrentSection, let text = shown.comment {
            shown.comment = "\(text) → \(branchTaken)"
            if shown.ownComment == text { shown.ownComment = shown.comment }
        }
        return (shown.outerGroup, shown.ownComment, shown.comment, shown.continuesLine,
                displayDepth(sourceDepth: shown.depth, continuesLine: shown.continuesLine, status: status, note: note, hasImage: hasImage))
    }

    /// depth = ソースの段(DR-274)
    private func sourceStepDisplay(stepFile: String, line: Int, command: String?, status: StepResult.Status, measured: Bool, note: String?,
                                   redact: (String) -> String)
        -> (outerGroup: String?, ownComment: String?, comment: String?, continuesLine: Bool, depth: Int) {
        let outerGroup = groupStack.first.map(redact)
        // まとまり(周・procedure)の中の不成立の ifCanSelect は分岐の結果であって自分の理由のスキップではない = 畳む
        let unmetBranchStatus: Bool = {
            if command == "ifCanSelect", case .skipped(let reason) = status { return reason == StepLogLayout.unmetBranchReason }
            return false
        }()
        let unmetBranchInGroup = outerGroup != nil && note == nil && unmetBranchStatus
        let skippedOnItsOwn = status.eventStatus.status == "skipped" && !scenarioAborted && !unmetBranchInGroup
        let failed = !["passed", "skipped"].contains(status.eventStatus.status)  // 畳まない結果(失敗・代替で解決・自己修復・判定不能)
        let aborts: Bool = { if case .failed = status { return true }; return false }()
        let noted = note != nil && status.eventStatus.status == "passed"
        if command == "comment" || command == "branch" {
            // 区切りの1行(`closeCommentRanges`)・if 文の見出しの行(`recordBranchHeadings`)= 控えたコメントをそのまま出す
            let text = _stepDisplay.rowComment.map(redact)
            let depthLine = _stepDisplay.rowDepthLine ?? line
            _stepDisplay.rowComment = nil
            _stepDisplay.rowDepthLine = nil
            return (nil, text, text, false, sourceDepth(relativeFile: stepFile, line: depthLine))
        }
        if outerGroup == nil, !commentsShownInCurrentSection {
            // condition / action / expectation の外はコメントを使わずコマンドの形で出す(ユーザー決定。DR-284 の追記)
            _ = _lineContinuation.next(lineKey: nil, command: command)
            return (nil, nil, nil, false, stepDepth(stepFile: stepFile, line: line, insideGroup: false))
        }
        // 周回(procedure を含まないまとまり)の本体の中で、自分の範囲を持つステップは範囲の表示を通す
        let inLoopBody = outerGroup != nil && !_stepDisplay.groupIsProcedure.contains(true) && startsInsideGroupBody(stepFile: stepFile, line: line)
        if outerGroup == nil || inLoopBody, command != "describeCommand",
           let ranged = rangedDisplay(stepFile: stepFile, line: line, command: command, shown: failed || skippedOnItsOwn || measured, aborts: aborts,
                                      ownSkip: skippedOnItsOwn && !failed && !measured && !_stepDisplay.skipEndsScenario, noted: noted,
                                      redact: redact) {
            // 周回の本体の失敗は、ループを呼んだ行の範囲も失敗にする(成功の行で出さない。まとまりの中の失敗と同じ)
            if inLoopBody && aborts { failRangesAtGroupCall(redact: redact) }
            // 字下げはコメントを書いた位置(範囲の最初の文)の深さ = 表示の行がブロックの中でも、書いたコードの深さで出す
            guard let rangedComment = ranged.comment else {
                // 範囲の途中の自分の理由のスキップ・注記つきのステップ = コマンドの形で出す(コメントは表示の行・区切りで1回だけ)
                return (outerGroup, nil, nil, false, stepDepth(stepFile: stepFile, line: line, insideGroup: false))
            }
            return (outerGroup, rangedComment, rangedComment,
                    ranged.continuesLine && !skippedOnItsOwn && !measured && !noted,
                    sourceDepth(relativeFile: stepFile, line: ranged.idLine))
        }
        let (ownComment, dynamicKey) = resolveOwnComment(stepFile: stepFile, line: line, command: command,
                                                         insideGroup: outerGroup != nil, redact: redact)
        var comment = outerGroup ?? ownComment
        let continuesLine: Bool
        if outerGroup != nil {
            // 中は全部畳み、いちばん外の procedure の締めだけが名前の行(DR-275)。procedure だけを覆う範囲は開かない(中のステップは範囲を
            // 通らず、表示の行の候補は procedure 以外を優先する = DescribeCommandCollector)= コメントは procedure の名前の行に任せる
            continuesLine = !(groupStack.count == 1 && command == "procedure")
            // 失敗は中のステップの行に出る = 外の範囲はその場で出したことにする(後の表示の行のスキップで「走らなかった」と出し直さない)
            if aborts { failRangesAtGroupCall(redact: redact) }
            // 周回の中の自分の理由のスキップは、周の名前に畳まずコマンドの形で出す(周全体が飛んだように読める)
            // procedure の中の自分の理由のスキップ(不成立の ifCanSelect・ダイアログの裏の select の空要素。注記の有無を問わない = xcuitest
            // モードの空要素は注記が付かない)も同じ: 名前を付けて先に出すと、締めの名前の行と2回出て、1行目が「procedure が飛ばされた」と読める
            // verify の締めの失敗も同じ: 中の失敗の行が名前を持つので、名前を付けると同じ名前の ❌ が2行並ぶ
            if skippedOnItsOwn || (command == "verify" && aborts) { comment = nil }
        } else {
            continuesLine = _lineContinuation.next(
                lineKey: dynamicKey ?? (comment == nil ? nil : "\(stepFile):\(line)"), command: command,
                chainTail: chainTail(relativeFile: stepFile, line: line),
                chainLength: chainLength(relativeFile: stepFile, line: line))
        }
        if noted, let text = comment {
            // まとまりの中の注記つきは、範囲の途中と同じくコマンドの形で出す(注記は note 欄)。名前を注記つきで先に出すと、締めの名前の行と2回出る
            comment = outerGroup != nil && !(groupStack.count == 1 && command == "procedure") ? nil : text
        }
        let folded = continuesLine && !skippedOnItsOwn && !noted && !measured  // 計測したステップは畳まない(範囲の経路と同じ)
        // 頭が畳まれずに出た(失敗・注記つき・代替で解決 等)= つないだ呼び出しの後ろは続き(同じコメントを2行にしない・打ち切りのスキップも畳む)
        if outerGroup == nil, !folded || failed { _lineContinuation.headShown() }
        return (outerGroup, ownComment, comment, folded,
                stepDepth(stepFile: stepFile, line: line, insideGroup: outerGroup != nil))
    }

    /// ステップの行が、いちばん外のまとまりを呼んだ行より後ろ(= まとまりの本体の中)の範囲に属するか。stateLock の中で呼ぶ
    private func startsInsideGroupBody(stepFile: String, line: Int) -> Bool {
        guard let call = _stepDisplay.groupCall, call.file == stepFile,
              let innermost = sourceRanges(relativeFile: stepFile, line: line).first else { return false }
        return innermost.id > call.line && sameFunction(relativeFile: stepFile, line: innermost.id, other: call.line)
    }

    /// まとまり(procedure 等)の中の失敗で、それを呼んだ行の範囲を失敗にする(範囲を開いていなければ開く)。stateLock の中で呼ぶ
    private func failRangesAtGroupCall(redact: (String) -> String) {
        guard commentsShownInCurrentSection, let call = _stepDisplay.groupCall else { return }  // 節の外は範囲を開かない(コメントを使わない)
        let chain = sourceRanges(relativeFile: call.file, line: call.line)
        guard let innermost = chain.first else { return }
        openRanges(chain, stepFile: call.file, redact: redact)
        if let index = _stepDisplay.openRanges.lastIndex(where: { $0.file == call.file && $0.id == innermost.id }) {
            _stepDisplay.openRanges[index].failed = true
        }
    }

    /// 連なり(内 → 外)のうち開いていない範囲を外から開く。予約の説明はその describeCommand 自身の範囲(id = 呼び出しの行)にだけ当てる。stateLock の中で呼ぶ
    private func openRanges(_ chain: [(id: Int, display: Int, dynamic: Bool)], stepFile: String, redact: (String) -> String) {
        for range in chain.reversed() {
            let pendingHere = _stepDisplay.pending.flatMap { pending -> String? in
                relativePath(pending.file) == stepFile && pending.line == range.id ? pending.text : nil
            }
            if _stepDisplay.openRanges.contains(where: { $0.file == stepFile && $0.id == range.id }) {
                // 同じ範囲の describeCommand がもう一度呼ばれた(ループの次の周)= 新しい説明で別に開く(前の周の控えは残す = 表示の行が
                // 走らなかった周の説明も区切りで出る)。以後は新しいほう(lastIndex)を使う
                if let text = pendingHere {
                    _stepDisplay.pending = nil
                    _stepDisplay.openRanges.append(OpenCommentRange(file: stepFile, id: range.id, display: range.display, comment: redact(text)))
                }
                continue
            }
            // describeCommand の範囲の id の行は呼び出しの行 = そこのコメントは外の範囲のもの(使わない)
            var comment = range.dynamic ? nil : sourceComment(relativeFile: stepFile, line: range.id).map(redact)
            if let text = pendingHere {
                _stepDisplay.pending = nil
                comment = redact(text)
            }
            guard let comment else { continue }
            _stepDisplay.openRanges.append(OpenCommentRange(file: stepFile, id: range.id, display: range.display, comment: comment))
        }
    }

    /// コメントが覆う範囲の中のステップの表示(DR-275)。範囲の外・範囲のコメントが無いなら nil。連なり(内 → 外)のうち開いていない範囲を外から開く。
    /// いちばん内の範囲の表示の行のステップが行の頭(同じ行でつないだ続きは畳む・ループの次の周の同じコマンドはもう一度出る)・それ以外は続き
    /// (成功・打ち切りのスキップは畳み、失敗はその場でコメントに ❌ = その範囲は出したことにする)。予約の説明は開く範囲・同じ範囲の開き直し
    /// (ループの中の describeCommand)に当て、どちらでもなければこのステップに当てて使い切る(describeCommand は `//` より優先)。stateLock の中で呼ぶ
    /// `shown` = このステップが範囲の途中でも自分の行で出る(失敗・代替で解決・自己修復・判定不能・自分の理由のスキップ)= 範囲は出したことにする
    /// (区切りで同じコメントをもう1行出さない)。`aborts` = 失敗(打ち切り)= 表示の行をもう一度出さない
    /// `ownSkip` = 自分の理由のスキップ(失敗でない)。コメントは付けず(nil)、範囲は出したことにしない = 表示の行・区切りで1回だけ出す
    /// (範囲のコメントに付けると表示の行でもう1行出て、どちらがどのステップか読めない。表示の行そのもののスキップも同じ = 通った先の文の確認を
    /// 「走らなかった」ことにしない)。例外: 表示の行がそのスキップより深い後ろの行(飛ばしたブロックの中 = 走らない)なら、このスキップの行で出す
    /// `noted` = 注記つきで成功したステップ。表示の行でなければコマンドの形で出す(注記は note 欄)
    func rangedDisplay(stepFile: String, line: Int, command: String?, shown: Bool, aborts: Bool, ownSkip: Bool = false, noted: Bool = false,
                       redact: (String) -> String) -> (comment: String?, continuesLine: Bool, idLine: Int)? {
        let chain = sourceRanges(relativeFile: stepFile, line: line)
        guard let innermost = chain.first else { return nil }
        openRanges(chain, stepFile: stepFile, redact: redact)
        guard let index = _stepDisplay.openRanges.lastIndex(where: { $0.file == stepFile && $0.id == innermost.id }) else { return nil }
        if let pending = _stepDisplay.pending {
            _stepDisplay.pending = nil
            _stepDisplay.openRanges[index].displayed = true
            return (redact(pending.text), false, innermost.id)
        }
        let open = _stepDisplay.openRanges[index]
        if noted, line != innermost.display { return (nil, false, innermost.id) }
        if ownSkip {
            if line == innermost.display { return (nil, false, innermost.id) }
            if !(innermost.display > line && sourceDepth(relativeFile: stepFile, line: innermost.display) > sourceDepth(relativeFile: stepFile, line: line)) {
                return (nil, false, innermost.id)
            }
        }
        if shown {
            // 範囲の中の失敗が2つ目(verify の中の検証 → verify の締め)は、同じコメントの ❌ を重ねずコマンドの形(verify の名前)で出す
            if aborts, open.failed { return (nil, false, innermost.id) }
            // 失敗(打ち切り)だけ、表示の行をもう一度出さない。他はその行を出し、表示の行でも出す(ループの次の周を隠さない)
            _stepDisplay.openRanges[index].displayed = true
            if aborts { _stepDisplay.openRanges[index].failed = true }
            if line == innermost.display {  // 表示の行の頭が出た = つないだ呼び出しの後ろは続き(同じコメントを2行にしない)
                _ = _lineContinuation.next(lineKey: "\(stepFile):\(line)#range", command: command,
                                           chainTail: chainTail(relativeFile: stepFile, line: line),
                chainLength: chainLength(relativeFile: stepFile, line: line))
                _lineContinuation.headShown()
            }
            return (open.comment, true, innermost.id)
        }
        if line == innermost.display, !open.failed {
            let continues = _lineContinuation.next(lineKey: "\(stepFile):\(line)#range", command: command,
                                                   chainTail: chainTail(relativeFile: stepFile, line: line),
                chainLength: chainLength(relativeFile: stepFile, line: line))
            // 出したと記録するのは行が出たときだけ(つないだ呼び出しの前のコマンドは畳む = 最後のコマンドが行を記録しなくても区切りで説明が出る)。
            // 注記つきは畳まずに出る(呼び手が続きの印を外す)= 頭が出たので後ろは続き
            if !continues || noted { _stepDisplay.openRanges[index].displayed = true; _lineContinuation.headShown() }
            return (open.comment, continues, innermost.id)
        }
        return (open.comment, true, innermost.id)
    }

    /// ステップ自身の説明(`describeCommand` の予約 → `//` の表の順)と、行の続きの鍵(describeCommand を使った行だけ)。stateLock の中で呼ぶ。
    /// まとまり(procedure 等)の中では予約を消費するが、行の続きはまとまりの名前の行で決まるので鍵を作らない
    func resolveOwnComment(stepFile: String, line: Int, command: String?, insideGroup: Bool,
                           redact: (String) -> String) -> (comment: String?, dynamicKey: String?) {
        var ownComment = sourceComment(relativeFile: stepFile, line: line).map(redact)
        // describeCommand(DR-273): 直後のステップの説明は `//` より優先。同じ行でつないだ続きにも同じ説明(畳む)
        var dynamicKey: String?
        // line 0 = ツールが合成したステップ(描画崩壊の確認・スレッド違反)。予約は利用者の次のステップのものなので消費しない
        if line != 0, let pending = _stepDisplay.pending {
            _stepDisplay.pending = nil
            ownComment = redact(pending.text)
            if !insideGroup {
                _stepDisplay.dynamicSeq += 1
                let key = "\(stepFile):\(line)#\(_stepDisplay.dynamicSeq)"
                _stepDisplay.dynamicLine = (stepFile, line, key, redact(pending.text), command.map { [$0] } ?? [])
                dynamicKey = key
            }
        } else if !insideGroup {
            if let dynamic = _stepDisplay.dynamicLine, line != 0, dynamic.file == stepFile, dynamic.line == line,
               let command, !dynamic.commands.contains(command) {
                _stepDisplay.dynamicLine?.commands.insert(command)
                ownComment = dynamic.text
                dynamicKey = dynamic.key
            } else {
                _stepDisplay.dynamicLine = nil
            }
        }
        return (ownComment, dynamicKey)
    }

    /// ステップの字下げの深さ。まとまりの中は名前の1行にまとまるので、いちばん外のまとまりを呼んだ行の深さ。stateLock の中で呼ぶ
    func stepDepth(stepFile: String, line: Int, insideGroup: Bool) -> Int {
        insideGroup ? _stepDisplay.groupDepth : sourceDepth(relativeFile: stepFile, line: line)
    }
}
