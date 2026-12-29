import Foundation

/// RunEvent → 表示行の共通整形(CLI の出力と呼び出し側の実行レーン表示が共用)
public enum RunLogFormatter {
    /// `mode` = シナリオを走らせたデバイスの実効モード(分かる呼び手だけが渡す。見出しの末尾に付く)
    public static func lines(for event: RunEvent, mode: String? = nil) -> [String] {
        switch event {
        case .runStarted, .workerReady, .runFinished, .flowStartedAt, .flowEndedAt:
            return []
        case .sceneStarted:
            // 表示は flowStarted〜flowFinished 間の step 行だけで完結させる方針のため、
            // scene 区切り用の専用行は意図的に出さない(scene/sceneTitle は各 step 行の
            // 構造化フィールドとして参照できる)
            return []
        case .sceneFinished(_, _, let scene, let sceneTitle, _, let skipped):
            // 飛ばした scene だけは言う(本体の記録は節の外の合成ステップで、実行ログから消えるため)
            return skipped ? [StepLogLayout.skippedSceneLine(scene: scene, title: sceneTitle)] : []
        case .workerFailed(let worker, let message):
            return ["❌ Worker \(worker) \(message)"]
        case .workerLog(let worker, let message):
            return ["ℹ️ [\(worker)] \(message)"]
        case .flowRequeued(_, _, let reason, let attempt, let limit):
            // 復活したデバイスへ再キューされることがあり、「別のデバイス」と断定すると事実と違う
            // (元の物理デバイスのまま・ポートだけ新しいケースがある)
            return ["  🔁 Re-queued because of \(reason) (\(attempt)/\(limit))"]
        case .flowStarted(let worker, let flowURL, let flowName, let isDirty, _):
            // バリアントの run は同じ ID が並ぶので `ID@variant` で出す(バリアントの無い run は今のまま)
            let unit = ScenarioUnitKey(id: flowName, variant: ScenarioRunItem.variant(in: flowURL))
            var lines = ["▶ \(unit) [\(worker)\(mode.map { " \($0)" } ?? "")]"]
            if isDirty { lines.append("  ⚠️ This flow is dirty (needs review)") }
            return lines
        case .step(_, _, let result):
            return lines(for: result)
        case .flowPaused(_, _, let index, let description, _, _):
            return ["  ⏸ Paused before \(index). \(description)"]
        case .fixSuggestion:
            return []
        case .flowFinished(_, _, let passed, let reportURL, _, _, let notApplicableReason, let resultDiscardedReason, let stubUsage):
            var lines: [String] = []
            let standIn = ScenarioHeaderLayout.standInSuffix(stubUsage)
            if let notApplicableReason {
                lines.append("  → ⏭ skipped (not applicable): \(notApplicableReason)\(standIn)")
            } else if passed {
                lines.append("  → ✅ passed\(standIn)")
            } else if let resultDiscardedReason {
                let report = reportURL.map { " — report: \($0.path)" } ?? ""
                lines.append("  → 🗑 result discarded: \(resultDiscardedReason)\(standIn)\(report)")
            } else {
                if let reportURL {
                    lines.append("  → ❌ failed\(standIn) — report: \(reportURL.path)")
                } else {
                    lines.append("  → ❌ failed\(standIn)")
                }
            }
            lines.append("")
            return lines
        case .flowSkipped(let worker, let flowURL, let reason):
            let name = flowURL.lastPathComponent.removingPercentEncoding
                ?? flowURL.lastPathComponent
            let device = worker.map { " [\($0)]" } ?? ""
            return ["⚠️ Cannot run \(name)\(device): \(reason)", ""]
        case .recordingFinalizing:
            return ["🎬 All scenarios finished — extracting the per-scenario recording clips..."]
        }
    }

    public static func lines(for step: StepResult) -> [String] {
        if StepLineFolding.folds(continuesLine: step.continuesLine, status: step.status.eventStatus.status) { return [] }
        let text = step.comment ?? step.description
        // index 0・synthetic = ステップ以外の情報行(修正提案・ユーザー print 等。番号を付けると実際のステップと番号が重なる)。節を持たないが出す
        if step.index == 0 || step.synthetic, case .passed = step.status { return ["  \(text)"] }
        if StepLogLayout.hiddenOutsideSections(section: step.section, status: step.status.eventStatus.status, note: step.note) { return [] }
        let (status, detail) = step.status.eventStatus
        return StepLogLayout.lines(indent: "  ", section: step.section, command: step.command,
                                   startsSection: step.startsSection == true, depth: step.depth ?? 0, text: text, note: step.note,
                                   status: status, detail: detail)
    }
}

/// 並列 run の標準出力: 1シナリオの行を終了まで溜めて一括で出す(行の混線を防ぐ)。
/// **シナリオに属する行を出すイベントは全部ここで溜める** —— 1つでも即時に流すと見出し(▶)より前に出る。
/// 一時停止だけは即時(溜めると、止まって待っていることが見えない)
public struct ScenarioLogBuffer {
    private let quiet: Bool
    private var buffers: [URL: [String]] = [:]
    private var names: [URL: String] = [:]

    /// quiet: 成功シナリオは結果1行のみ・失敗シナリオは溜めた全体を出す
    public init(quiet: Bool) { self.quiet = quiet }

    /// `lines` = そのイベントの整形済みの行。戻り値 = 今出す文字列(nil = 出さない)
    public mutating func consume(_ event: RunEvent, lines: [String]) -> String? {
        switch event {
        case .flowStarted(_, let url, let flowName, _, _):
            names[url] = flowName
            buffers[url, default: []].append(contentsOf: lines)
            return nil
        case .step(_, let url, _), .sceneFinished(_, let url, _, _, _, _), .flowRequeued(_, let url, _, _, _):
            buffers[url, default: []].append(contentsOf: lines)
            return nil
        case .flowFinished(_, let url, let passed, _, _, _, let notApplicableReason, _, let stubUsage):
            let all = (buffers.removeValue(forKey: url) ?? []) + lines
            guard quiet else { return all.joined(separator: "\n") }
            let name = names[url] ?? url.lastPathComponent
            let standIn = ScenarioHeaderLayout.standInSuffix(stubUsage)
            if notApplicableReason != nil { return "⏭ \(name)\(standIn)" }
            return passed ? "✅ \(name)\(standIn)" : "❌ \(name)\(standIn)\n" + all.joined(separator: "\n")
        case .flowSkipped(_, let url, _):
            // 振り直しの後に実行できなかった回は、溜めた行がここで最後の出口になる
            let all = (buffers.removeValue(forKey: url) ?? []) + lines
            return all.joined(separator: "\n")
        default:
            return lines.isEmpty ? nil : lines.joined(separator: "\n")
        }
    }
}
