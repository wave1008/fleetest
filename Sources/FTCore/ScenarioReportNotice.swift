// 子が書き終えたシナリオのレポート(.md)へ、親だけが知っている事実を追記する。
// 書式の相手: FTDSL の ScenarioReportWriter(先頭の `- ` の並び(シナリオ〜終了・経過時間)の直後に `> ⚠️ ...` の注記を並べる。
// 言語は題名の行(ScenarioReportText.title)で見分ける)

import Foundation

public enum ScenarioReportNotice {
    /// 結果を捨てたことをレポートに残す。`- Result:` は書き換えない(子の実行が記録した事実)。読めなければ何もしない
    static func addDiscarded(reason: String, to report: URL) {
        guard let text = try? String(contentsOf: report, encoding: .utf8) else { return }
        try? withDiscardedNotice(text, reason: reason).write(to: report, atomically: true, encoding: .utf8)
    }

    /// 親がシナリオの開始前にしたこと(残ったシステムアラートを閉じた等)を、子が書いたレポートの冒頭の並びの直後へ追記する。
    /// 読めない・書式の違うファイルなら何もしない。文は親が組んだ英語の1行(`🧹 …`)
    static func addHostNotices(_ notices: [String], to report: URL) {
        guard !notices.isEmpty, let text = try? String(contentsOf: report, encoding: .utf8) else { return }
        try? withHostNotices(text, notices: notices).write(to: report, atomically: true, encoding: .utf8)
    }

    static func withHostNotices(_ report: String, notices: [String]) -> String {
        var lines = report.components(separatedBy: "\n")
        var end = 1
        while end < lines.count, ReportListItem.isTopLevelItem(lines[end]) { end += 1 }
        guard end > 1 else { return report }
        lines.insert(contentsOf: [""] + notices.map { "> " + $0 }, at: end)
        return lines.joined(separator: "\n")
    }

    static func withDiscardedNotice(_ report: String, reason: String) -> String {
        var lines = report.components(separatedBy: "\n")
        let notice = lines.first == ScenarioReportText.title ? ScenarioReportText.discarded(reason: reason)
            : "> ⚠️ This result was discarded: \(reason) was found when the scenario ended, so checks that passed"
                + " may not have looked at the screen. The scenario was handed back to the run; see the re-run's report."
        // 先頭の `- ` の並びの最後の行の後ろ(題名の直後から続く。並びが無ければ書式の違うファイルなので触らない)
        var end = 1
        while end < lines.count, ReportListItem.isTopLevelItem(lines[end]) { end += 1 }
        guard end > 1 else { return report }
        lines.insert(contentsOf: ["", notice], at: end)
        return lines.joined(separator: "\n")
    }
}
