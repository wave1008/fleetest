// ステップの表示(実行ログ・レポートの1行)を決める部分: ソースコメント・`describeCommand` の予約(DR-273)・ブロックの入れ子の深さ・group。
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
    /// いちばん外の group を呼んだ行の深さ(中のステップの字下げ)
    var groupDepth = 0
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
        flushPendingDescription()
        // 改行は空白に(実行ログの1行・レポートの1項目を割らない)・空の説明は置かない(コマンドのまま出す = 空の行を出さない)
        let oneLine = String(text.map { $0.isNewline ? " " : $0 }).trimmingCharacters(in: .whitespaces)
        guard !oneLine.isEmpty else { return }
        withState { _stepDisplay.pending = (oneLine, file, line) }
    }

    /// 使われなかった describeCommand を、説明だけの1行(コマンド `describeCommand`。実行ログ・レポートは ✅ を付けない)として記録する。
    /// 区切り(節・scene・前後処理・scenario の終わり、group / procedure の入口と出口)で呼ぶ
    func flushPendingDescription() {
        guard let pending = withState({ _stepDisplay.pending }) else { return }
        // 記録が pending を消費する(comment = 説明の文字列)
        recordStep(description: "describeCommand \"\(pending.text)\"",
                   status: scenarioAborted ? .skipped(skipReason) : .passed,
                   file: pending.file, line: pending.line, command: "describeCommand")
    }

    /// 名前付きの共通ステップ(group)。記録上の見え方だけを変え、実行・失敗セマンティクスは素の列と同じ
    /// file / line: group を呼んだ位置(中のステップの字下げ = いちばん外の group を呼んだ行の深さ)
    func runGroup(_ title: String, file: String, line: Int, _ body: () -> Void) {
        // 直前の describeCommand は group / procedure の名前の行にも中の最初のステップにも当てず、1行で出す(DR-273)
        flushPendingDescription()
        if groupStack.isEmpty {
            withState {
                groupOccurrence += 1
                _stepDisplay.groupDepth = sourceDepth(relativeFile: relativePath(file), line: line)
            }
        }
        groupStack.append(title)
        body()
        // 中で置いて使われなかった説明は中の1行として出し切る(出口で残すと group の外の次のステップの表示を奪う)
        flushPendingDescription()
        groupStack.removeLast()
    }

    /// recordStep の表示の欄: いちばん外の group・ステップ自身の説明・表示(group の中は group の名前)・行の続き・字下げの深さ。stateLock の中で呼ぶ。
    /// group は中のコマンドをひとまとめにする = 実行ログには「いちばん外の group の名前」の1行だけを出す(ユーザー決定)。
    /// 中のステップは全部その名前をコメントに持ち、同じ section の2つ目以降は行の続き(成功なら畳む。失敗は名前の行に ❌ と理由)。
    /// section を鍵に含める = group の中で action → expectation と変わったら見出しと ✅ を出す。中のコメントは使わない。
    /// stepFile は relativePath を通したもの(呼び手の file は生の #filePath のことも相対化済みのこともある)
    /// skippedOnItsOwn = 打ち切りでなく自分の理由で飛ばしたステップ(select が見つけられなかった・FM が使えない等)。行の続きにしない =
    /// 畳まずに自分の行で出す(続きのスキップを畳む `StepLineFolding` は、頭の行と同じ打ち切りで走らなかった続きだけを畳む前提)
    func stepDisplay(stepFile: String, line: Int, command: String?, skippedOnItsOwn: Bool = false, redact: (String) -> String)
        -> (outerGroup: String?, ownComment: String?, comment: String?, continuesLine: Bool, depth: Int) {
        let outerGroup = groupStack.first.map(redact)
        let (ownComment, dynamicKey) = resolveOwnComment(stepFile: stepFile, line: line, command: command,
                                                         insideGroup: outerGroup != nil, redact: redact)
        let comment = outerGroup ?? ownComment
        let continuesLine: Bool
        if outerGroup != nil {
            continuesLine = _lineContinuation.nextInGroup("group:\(groupOccurrence):\(currentSection ?? "")")
        } else {
            continuesLine = _lineContinuation.next(
                lineKey: dynamicKey ?? (comment == nil ? nil : "\(stepFile):\(line)"), command: command)
        }
        return (outerGroup, ownComment, comment, continuesLine && !skippedOnItsOwn,
                stepDepth(stepFile: stepFile, line: line, insideGroup: outerGroup != nil))
    }

    /// ステップ自身の説明(`describeCommand` の予約 → `//` の表の順)と、行の続きの鍵(describeCommand を使った行だけ)。stateLock の中で呼ぶ。
    /// group の中では予約を消費するが、行の続きは group の束で決まるので鍵を作らない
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

    /// ステップの字下げの深さ。group の中は名前の1行にまとまるので、いちばん外の group を呼んだ行の深さ。stateLock の中で呼ぶ
    func stepDepth(stepFile: String, line: Int, insideGroup: Bool) -> Int {
        insideGroup ? _stepDisplay.groupDepth : sourceDepth(relativeFile: stepFile, line: line)
    }
}
