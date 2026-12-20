// Swift の if 文の見出しの行(`<コメント> → true|false` / `if <条件> → true|false`。DR-284)を、ステップを記録する直前に記録する。
// マクロは関数の本体を書き換えない = 実行時に条件の値を取れないので、表(`FTIfChain`)の枝の本体の行に属するステップが記録されたことで走った枝を決め、
// 中のステップが1つも記録されないまま後ろのステップが来たことで「偽だった else の無い if」を決める。
// 見出しは command "branch"(説明だけの1行 = ✅ を付けない・検証に数えない。`StepLogLayout.marksPassedStep`)。
// 判定は DSL スレッドの recordStep の入口(stateLock の外)で呼ぶ

import Foundation
import FTCore

/// 見出しの判定の控え(scene・節が変わったら捨てる = `DisplayDepthStack` と同じ区切り)
struct BranchHeadingState {
    /// 連なりごと(鍵は `branchHeadings` の `entryKey`)の、今入っている枝と、そこで最後に記録されたステップ
    struct Entry {
        var branch: Int
        var lastLine: Int
        /// `lastLine` の行で今の入り方に記録したコマンド(同じ行の同じコマンドが再び来たら入り直し = ループ)
        var commandsAtLastLine: Set<String>
    }
    var sectionKey: String?
    var entries: [String: Entry] = [:]
    /// 連なりごとの「今回の通過を言い終えた」印 = この通過で if の後ろに来た最後のステップの行(枝に入ったときは if の終わりの行)。
    /// 後ろのステップがこれより後ろなら同じ通過の続き(もう言わない)・前か同じ行に戻ったら次の通過(ループ・同じ関数の2回目の呼び出し)。
    /// if より前のステップ(同じ本体の中)が来たら捨てる
    var passed: [String: Int] = [:]
    /// `passed` の行で記録したコマンド(同じ行の鎖の2つ目 = 別のコマンド → 同じ通過の続き・同じコマンドが再び来たら次の通過)
    var passedCommands: [String: Set<String>] = [:]
}

extension FTDriveCore {
    /// 見出しだけの行(`comment` / `describeCommand` / `branch`)は手順でも判定の根拠でもない
    static func isDisplayOnly(_ command: String?) -> Bool { command == "comment" || command == "describeCommand" || command == "branch" }

    /// このステップ(file・line)の前に要る見出しの行を記録する。procedure の中(周回だけのまとまりは含めない = 周ごとに出す)・打ち切りの後・位置の無いステップでは何もしない
    /// (まとまりは呼んだ行で入口に1回呼ぶ = `runGroup`)。`command` = 同じ行の入り直し(ループ)の判定に使う(まとまりの入口は procedure だけ)
    func recordBranchHeadings(file: String, line: Int, command: String? = nil) {
        guard line != 0, !insideProcedureGroup, !scenarioAborted else { return }
        let stepFile = relativePath(file)
        let headings = withState { branchHeadings(stepFile: stepFile, line: line, command: command) }
        for heading in headings {
            withState { _stepDisplay.rowComment = heading.text; _stepDisplay.rowDepthLine = heading.line }
            recordStep(description: "branch \"\(heading.text)\"", status: .passed, file: stepFile, line: heading.line, command: "branch")
        }
    }

    /// 記録する見出し(連なりの行の昇順)。控えを更新する。stateLock の中で呼ぶ
    private func branchHeadings(stepFile: String, line: Int, command: String?) -> [(line: Int, text: String)] {
        let key = "\(currentSceneIndex.map(String.init) ?? "-"):\(currentSection ?? "")"
        if key != _stepDisplay.branch.sectionKey { _stepDisplay.branch = BranchHeadingState(); _stepDisplay.branch.sectionKey = key }
        let chains = ([describeCommands].compactMap { $0 } + sharedDescribeCommands)
            .filter { relativePath($0.file) == stepFile }.flatMap(\.ifChains).sorted { $0.line < $1.line }
        guard !chains.isEmpty else { return [] }
        var headings: [(line: Int, text: String)] = []
        // 行だけを鍵にすると、同じ行に外と内が乗る1行の入れ子が控えを共有し、外の更新が内の「通過」を食い違わせる。条件の並びも鍵に入れる
        func entryKey(_ chain: FTIfChain) -> String {
            "\(stepFile)#\(chain.line)#\(chain.end)#" + chain.branches.map(\.condition).joined(separator: "\u{1F}")
        }
        // 行に2つ以上の枝が乗る連なり(1行に書いた `if c { A } else { B }`)は、行から走った枝を決められない = 見出しを出さない(DR-1)。
        // その枝の中に入れ子になった連なりも、外の枝が走ったか分からないので出さない
        let ambiguous = chains.filter { $0.branches.filter { $0.start <= line && line <= $0.end }.count >= 2 }
        for chain in chains where sameFunction(relativeFile: stepFile, line: chain.line, other: line) {
            let entry = _stepDisplay.branch.entries[entryKey(chain)]
            let isAmbiguous = ambiguous.contains(chain) || chain.sharesLine
            // 同じ行に外と内が乗る1行の入れ子もあるので、行番号でなく連なりそのもので見分ける
            let insideAmbiguous = ambiguous.contains { outer in
                outer != chain && outer.branches.contains { $0.start <= chain.line && chain.line <= $0.end }
            }
            if isAmbiguous || insideAmbiguous {
                // 通過は言わずに済ませた扱い(後ろのステップで偽と言わない)。入った枝の控えは持たない
                _stepDisplay.branch.entries[entryKey(chain)] = nil
                _stepDisplay.branch.passed[entryKey(chain)] = chain.end
                _stepDisplay.branch.passedCommands[entryKey(chain)] = nil
                continue
            }
            if let active = chain.branches.firstIndex(where: { $0.start <= line && line <= $0.end }) {
                // 行が戻る・同じ行の同じコマンド = 入り直し(if を囲むループ)。枝の中にループがあれば、それは枝の中の周 = 入り直しではない
                let loopsInside = chain.branches[active].containsLoop
                let reenters = entry.map {
                    $0.branch != active || (!loopsInside && (line < $0.lastLine
                        || (line == $0.lastLine && command.map($0.commandsAtLastLine.contains) == true)))
                } ?? true
                if reenters {
                    headings.append((chain.line, headingText(chain, branch: active, stepFile: stepFile)))
                }
                var commands = reenters ? [] : entry?.commandsAtLastLine ?? []
                if let command { commands.insert(command) }
                _stepDisplay.branch.entries[entryKey(chain)] = .init(branch: active, lastLine: line, commandsAtLastLine: commands)
                _stepDisplay.branch.passed[entryKey(chain)] = chain.end  // この通過は枝で言った(後ろのステップで偽と言わない)
                _stepDisplay.branch.passedCommands[entryKey(chain)] = nil
                continue
            }
            // この連なりの外のステップ = 枝から出た(次に入るときは見出しをもう一度出す)
            _stepDisplay.branch.entries[entryKey(chain)] = nil
            guard chain.scopeStart < line, line <= chain.scopeEnd else { continue }  // 囲む本体の外 = この if を通ったかは言えない
            if line <= chain.line {
                _stepDisplay.branch.passed[entryKey(chain)] = nil
                _stepDisplay.branch.passedCommands[entryKey(chain)] = nil
                continue
            }  // if より前 = 次の通過の始まり
            guard line > chain.end else { continue }  // if 文の中で枝の本体でない行(`} else {` 等)= 根拠にしない
            // if より後ろのステップ。同じ通過の続き(前に言い終えた行より後ろ)なら何もしない
            // 続きに数えるのは: 前に言い終えた行より後ろ / if より後ろのループの本体の中(周で行が戻る)/ 同じ行の鎖の2つ目(別のコマンド)。
            // 同じ行に同じコマンドが再び来る(ループ以外・if を囲むループの周)は次の通過
            if let said = _stepDisplay.branch.passed[entryKey(chain)] {
                // 続きと見るのは、前に言い終えた行も同じループの中のとき(別のループの周から来た行は次の通過)
                let inLaterLoop = chain.laterLoops.contains { $0.contains(line) && $0.contains(said) }
                // 繰り返さない本体の if なら、同じ行の同名コマンド(1行に並べた2つ目の `tap`)も同じ通過の続き
                let chainedOnSameLine = line == said && command.map {
                    !chain.repeatable || !(_stepDisplay.branch.passedCommands[entryKey(chain)] ?? []).contains($0)
                } == true
                if line > said || inLaterLoop || chainedOnSameLine {
                    if line > said { _stepDisplay.branch.passed[entryKey(chain)] = line; _stepDisplay.branch.passedCommands[entryKey(chain)] = nil }
                    if line >= said, let command { _stepDisplay.branch.passedCommands[entryKey(chain), default: []].insert(command) }
                    continue
                }
            }
            _stepDisplay.branch.passed[entryKey(chain)] = line
            _stepDisplay.branch.passedCommands[entryKey(chain)] = command.map { [$0] } ?? []
            // 偽だった else の無い if: 同じ本体の中で if より後ろのステップが、中が1つも記録されずに来た(ブロックの途中へは飛び込めない = if を通った)。
            // 入れ子の if は囲む枝の中のステップでしかここへ来ない(囲む if は行の昇順で先に見る = その枝に入った控えが先に立つ)
            guard !chain.hasFinalElse, chain.branches.allSatisfy(\.surelyRecords) else { continue }
            headings.append((chain.line, headingText(chain, branch: nil, stepFile: stepFile)))
        }
        return headings.sorted { $0.line < $1.line }
    }

    /// 見出しの文。branch = 走った枝(nil = どの枝も走らなかった = 偽)。直前の `describeCommand` が残っていれば、その説明を直前のコメントとして使い切る。
    /// 最初の if の枝・偽は `<最初の if> → true|false`(`<最初の if>` = コメントか `if <条件>`)。else if / else の枝は評価した条件を順に
    /// `<最初の if> → false / else if <条件> → false / … / else if <走った条件> → true`(else が走ったら末尾は `else`)。stateLock の中で呼ぶ
    private func headingText(_ chain: FTIfChain, branch: Int?, stepFile: String) -> String {
        var comment = chain.comment
        if let pending = _stepDisplay.pending, relativePath(pending.file) == stepFile,
           pending.line < chain.line, pending.line > chain.scopeStart {
            _stepDisplay.pending = nil
            comment = pending.text
        }
        // 最初の if はコメントがあればコメント(コメントは最初の if の説明)
        let first = comment ?? "if \(chain.branches[0].condition)"
        guard let branch, branch > 0 else { return "\(first) → \(branch == 0)" }
        // else if / else の枝: そこへ来るまでに評価した条件を順に並べる(偽だった条件を読めるようにする。ユーザー決定)
        var parts = ["\(first) → false"]
        for index in 1..<branch { parts.append("else if \(chain.branches[index].condition) → false") }
        let taken = chain.branches[branch].condition
        parts.append(taken.isEmpty ? "else" : "else if \(taken) → true")
        return parts.joined(separator: " / ")
    }
}
