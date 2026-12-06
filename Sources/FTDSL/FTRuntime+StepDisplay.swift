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
    /// 記録中のスキップが、記録の直後にシナリオを打ち切る(`skipScenarioNotApplicable`)= 範囲の表示の行も区切りも来ない
    /// (`closeCommentRanges` は打ち切り後に出さない)ので、範囲のコメントはそのスキップの行で出す
    var skipEndsScenario = false
    /// 開いた、コメントが覆う範囲(開いた順。DR-275)。表示の行で出し、区切りまでに出さなかった範囲は区切りで1行出す
    var openRanges: [OpenCommentRange] = []
    /// 区切りの1行(`closeCommentRanges` が記録する command "comment")の説明と、字下げを取る行(範囲の最初の文)
    var rowComment: String?
    var rowDepthLine: Int?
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
        for open in closed where !open.displayed && !open.failed && !scenarioAborted {
            withState { _stepDisplay.rowComment = open.comment; _stepDisplay.rowDepthLine = open.id }
            recordStep(description: "comment \"\(open.comment)\"", status: .passed, file: open.file, line: open.display, command: "comment")
        }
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

    /// `describeCommand`(DR-273)。前の説明がまだ使われていなければ先に1行で出す
    func setPendingDescription(_ text: String, file: String, line: Int) {
        flushPendingDescription(closingRanges: false)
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
    func runGroup(_ title: String, file: String, line: Int, closesInside: Bool, _ body: () -> Void) {
        // 直前の describeCommand は procedure 等の名前の行にも中の最初のステップにも当てず、1行で出す(DR-273)。ただし呼んだ行がその説明自身の
        // 範囲(DR-275)の中なら、その範囲をその説明で開く(範囲の後の文が説明で出る。1行に出し切ると後の文がコマンドのまま出る)
        openPendingDescriptionRange(file: file, line: line, closesInside: closesInside)
        flushPendingDescription(closingRanges: false)
        if groupStack.isEmpty {
            withState { _stepDisplay.groupDepth = sourceDepth(relativeFile: relativePath(file), line: line) }
        }
        groupStack.append(title)
        body()
        // 中で置いて使われなかった説明は中の1行として出し切る(出口で残すと外の次のステップの表示を奪う)
        flushPendingDescription(closingRanges: false)
        groupStack.removeLast()
        if closesInside, groupStack.isEmpty { closeCommentRanges(endingAt: (relativePath(file), line)) }
    }

    /// recordStep の表示の欄: いちばん外のまとまり・ステップ自身の説明・表示(まとまりの中はその名前)・行の続き・字下げの深さ。stateLock の中で呼ぶ。
    /// まとまりの中のステップは全部その名前をコメントに持つ行の続き(成功なら畳む。失敗は名前の行に ❌ と理由)・いちばん外の procedure の締めだけが
    /// 名前の行(DR-275)。
    /// stepFile は relativePath を通したもの(呼び手の file は生の #filePath のことも相対化済みのこともある)
    /// skippedOnItsOwn = 打ち切りでなく自分の理由で飛ばしたステップ(select が見つけられなかった・FM が使えない等)。行の続きにしない =
    /// 畳まずに自分の行で出す(続きのスキップを畳む `StepLineFolding` は、頭の行と同じ打ち切りで走らなかった続きだけを畳む前提)
    /// measured = 応答時間を測ったステップ(畳まない = レポートの計測値と後から足す目印を残す)
    func stepDisplay(stepFile: String, line: Int, command: String?, status: StepResult.Status, measured: Bool = false, redact: (String) -> String)
        -> (outerGroup: String?, ownComment: String?, comment: String?, continuesLine: Bool, depth: Int) {
        let outerGroup = groupStack.first.map(redact)
        let skippedOnItsOwn = status.eventStatus.status == "skipped" && !scenarioAborted
        let failed = !["passed", "skipped"].contains(status.eventStatus.status)  // 畳まない結果(失敗・代替で解決・自己修復・判定不能)
        let aborts: Bool = { if case .failed = status { return true }; return false }()
        if command == "comment" {
            // 区切りの1行(`closeCommentRanges`)= 範囲のコメントをそのまま出す
            let text = _stepDisplay.rowComment.map(redact)
            let depthLine = _stepDisplay.rowDepthLine ?? line
            _stepDisplay.rowComment = nil
            _stepDisplay.rowDepthLine = nil
            return (nil, text, text, false, sourceDepth(relativeFile: stepFile, line: depthLine))
        }
        if outerGroup == nil, command != "describeCommand",
           let ranged = rangedDisplay(stepFile: stepFile, line: line, command: command, shown: failed || skippedOnItsOwn || measured, aborts: aborts,
                                      ownSkip: skippedOnItsOwn && !failed && !measured && !_stepDisplay.skipEndsScenario, redact: redact) {
            // 字下げはコメントを書いた位置(範囲の最初の文)の深さ = 表示の行がブロックの中でも、書いたコードの深さで出す
            guard let rangedComment = ranged.comment else {
                // 範囲の途中の自分の理由のスキップ = コマンドの形で出す(コメントは表示の行・区切りで1回だけ)
                return (nil, nil, nil, false, stepDepth(stepFile: stepFile, line: line, insideGroup: false))
            }
            return (nil, rangedComment, rangedComment, ranged.continuesLine && !skippedOnItsOwn && !measured,
                    sourceDepth(relativeFile: stepFile, line: ranged.idLine))
        }
        let (ownComment, dynamicKey) = resolveOwnComment(stepFile: stepFile, line: line, command: command,
                                                         insideGroup: outerGroup != nil, redact: redact)
        let comment = outerGroup ?? ownComment
        let continuesLine: Bool
        if outerGroup != nil {
            // 中は全部畳み、いちばん外の procedure の締めだけが名前の行(DR-275)。procedure だけを覆う範囲は開かない(中のステップは範囲を
            // 通らず、表示の行の候補は procedure 以外を優先する = DescribeCommandCollector)= コメントは procedure の名前の行に任せる
            continuesLine = !(groupStack.count == 1 && command == "procedure")
        } else {
            continuesLine = _lineContinuation.next(
                lineKey: dynamicKey ?? (comment == nil ? nil : "\(stepFile):\(line)"), command: command)
        }
        return (outerGroup, ownComment, comment, continuesLine && !skippedOnItsOwn,
                stepDepth(stepFile: stepFile, line: line, insideGroup: outerGroup != nil))
    }

    /// コメントが覆う範囲の中のステップの表示(DR-275)。範囲の外・範囲のコメントが無いなら nil。連なり(内 → 外)のうち開いていない範囲を外から開く。
    /// いちばん内の範囲の表示の行のステップが行の頭(同じ行でつないだ続きは畳む・ループの次の周の同じコマンドはもう一度出る)・それ以外は続き
    /// (成功・打ち切りのスキップは畳み、失敗はその場でコメントに ❌ = その範囲は出したことにする)。予約の説明は開く範囲・同じ範囲の開き直し
    /// (ループの中の describeCommand)に当て、どちらでもなければこのステップに当てて使い切る(describeCommand は `//` より優先)。stateLock の中で呼ぶ
    /// `shown` = このステップが範囲の途中でも自分の行で出る(失敗・代替で解決・自己修復・判定不能・自分の理由のスキップ)= 範囲は出したことにする
    /// (区切りで同じコメントをもう1行出さない)。`aborts` = 失敗(打ち切り)= 表示の行をもう一度出さない
    /// `ownSkip` = 自分の理由のスキップ(失敗でない)。表示の行でなく、表示の行がその飛ばしたブロックの中でもなければ comment を nil で返す
    /// (範囲は出したことにしない = 表示の行で1回だけ出す。範囲のコメントに付けると表示の行でもう1行出て、どちらがどのステップか読めない)
    func rangedDisplay(stepFile: String, line: Int, command: String?, shown: Bool, aborts: Bool, ownSkip: Bool = false,
                       redact: (String) -> String) -> (comment: String?, continuesLine: Bool, idLine: Int)? {
        let chain = sourceRanges(relativeFile: stepFile, line: line)
        guard let innermost = chain.first else { return nil }
        for range in chain.reversed() {
            // 予約はその describeCommand 自身の範囲(id = 呼び出しの行)にだけ当てる。それ以外は下でこのステップに当てる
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
        guard let index = _stepDisplay.openRanges.lastIndex(where: { $0.file == stepFile && $0.id == innermost.id }) else { return nil }
        if let pending = _stepDisplay.pending {
            _stepDisplay.pending = nil
            _stepDisplay.openRanges[index].displayed = true
            return (redact(pending.text), false, innermost.id)
        }
        let open = _stepDisplay.openRanges[index]
        // 表示の行がこのステップより深い後ろの行(飛ばしたブロックの中 = 走らない)なら従来どおりこの行で出す(区切りまで残すと後の手順の後ろへずれる)
        if ownSkip, line != innermost.display,
           !(innermost.display > line && sourceDepth(relativeFile: stepFile, line: innermost.display) > sourceDepth(relativeFile: stepFile, line: line)) {
            return (nil, false, innermost.id)
        }
        if shown {
            // 失敗(打ち切り)だけ、表示の行をもう一度出さない。他はその行を出し、表示の行でも出す(ループの次の周を隠さない)
            _stepDisplay.openRanges[index].displayed = true
            if aborts { _stepDisplay.openRanges[index].failed = true }
            return (open.comment, true, innermost.id)
        }
        if line == innermost.display, !open.failed {
            _stepDisplay.openRanges[index].displayed = true
            return (open.comment, _lineContinuation.next(lineKey: "\(stepFile):\(line)#range", command: command), innermost.id)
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
