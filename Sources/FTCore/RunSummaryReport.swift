// run ごとの要約 Markdown(`run-<yyyyMMdd>-<HHmmss>-<runID 末尾8桁>.md`)の純粋な生成部。
// 書くのは `RunRecorder.finish` の1箇所。名前の形は `RetentionSweeper.reportDay` との契約
// (拡張の scenarioReports.ts は `scenario-` で始まる名前だけを読むので混ざらない)。
// 失敗の記録に置くのは事実だけ(DR-1): 欄が無いものは空のまま、「その他」へ丸めない。

import Foundation

/// 日本語(かな・カナ・CJK 漢字・半角カナ)を含むかの判定の唯一の定義(`StepDescription.isJapanese` はこれを呼ぶ)
public enum JapaneseText {
    public static func isPresent(in value: String) -> Bool {
        value.unicodeScalars.contains { scalar in
            (0x3040...0x30FF).contains(scalar.value)        // ひらがな・カタカナ
                || (0x4E00...0x9FFF).contains(scalar.value) // CJK 漢字
                || (0xFF66...0xFF9D).contains(scalar.value) // 半角カナ
        }
    }
}

/// 利用者が書いた文字列を Markdown の箇条書きの1項目の中で文字どおりに出す(シナリオのレポートと run の要約が共有する唯一の定義)。
/// 行の中で書式・HTML になる記号と、項目の頭で見出し・入れ子の箇条書き・引用・番号付きの箇条書きになる記号だけを `\` で外す
/// (`_` は語の中では強調にならず id を読みにくくするだけなので外さない)
public enum MarkdownText {
    public static func literal(_ text: String) -> String {
        var out = ""
        // 改行は空白に(項目の中で改行すると次の片が別の項目・見出しになり、応答時間の目印も別の片へ落ちる)
        for ch in text {
            if ch.isNewline { out.append(" "); continue }
            if "\\`*<>[]~&".contains(ch) { out.append("\\") }
            out.append(ch)
        }
        // 頭の空白は項目の中で入れ子・コードの段になる = 落としてから頭の記号を見る
        out = String(out.drop(while: { $0 == " " || $0 == "\t" }))
        if let first = out.first, "#-+>".contains(first) { return "\\" + out }
        if let dot = out.firstIndex(where: { !$0.isASCII || !$0.isNumber }), dot != out.startIndex,
           out[dot] == "." || out[dot] == ")" {
            out.insert("\\", at: dot)
        }
        return out
    }
}

public enum RunSummaryReport {
    public enum Language: Sendable, Equatable {
        case english, japanese
        func pick(_ english: String, _ japanese: String) -> String { self == .japanese ? japanese : english }
    }

    /// 失敗文を表のセルに入れる長さの上限(文字数)。長い失敗文は先頭だけで足りる(全文はレポートが持つ)。尽きたら「…」
    static let failureTextLimit = 200

    // MARK: - 言語

    /// シナリオのレポートと同じ材料(ステップの説明・コメント)に日本語が1つでもあれば日本語(DR-272)。
    /// DSL の `StepDescription.describe` は FTCore から呼べないので、記録に残る素の説明(コマンド)・コメントで見る
    public static func language(records: [ScenarioRunRecord]) -> Language {
        for record in records {
            // ツールが合成した記録の説明は英語の定型文にクラス名を差し込んだだけ = 利用者の言語の材料ではない
            if record.skipKind?.isToolComposed == true { continue }
            // 題名は数えない(シナリオのレポートの `ReportLanguage.of` と同じ材料 = ステップの説明とコメントだけ。DR-272)
            var texts: [String] = []
            for step in record.timeline ?? [] {
                texts.append(step.description)
                if let comment = step.comment { texts.append(comment) }
            }
            for step in record.failedSteps ?? [] {
                texts.append(step.description)
                if let comment = step.comment { texts.append(comment) }
            }
            if texts.contains(where: JapaneseText.isPresent(in:)) { return .japanese }
        }
        return .english
    }

    // MARK: - 置き場と名前

    /// `run-<yyyyMMdd>-<HHmmss>-<runID の末尾8桁>.md`。日時は run の開始のローカル時刻
    public static func fileName(runID: String, startedAt: String, timeZone: TimeZone = .current) -> String {
        let date = ISO8601DateFormatter().date(from: startedAt) ?? Date()
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = timeZone
        return "run-\(formatter.string(from: date))-\(runID.suffix(8)).md"
    }

    /// 記録の `reportPath`(絶対、またはパッケージルート相対)を解く。解けなければ nil
    static func resolve(reportPath: String, packageRoot: URL?) -> URL? {
        if reportPath.hasPrefix("/") { return URL(fileURLWithPath: reportPath) }
        return packageRoot?.appendingPathComponent(reportPath)
    }

    /// 要約を置くフォルダ。各記録のレポートのフォルダが1つに揃っていればそこ、無い・割れていれば `fallback`(プロジェクトの reports)
    public static func reportDirectory(records: [ScenarioRunRecord], packageRoot: URL?, fallback: URL) -> URL {
        var dirs: Set<String> = []
        for record in records {
            guard let path = record.reportPath,
                  let url = resolve(reportPath: path, packageRoot: packageRoot) else { continue }
            dirs.insert(url.deletingLastPathComponent().standardizedFileURL.path)
        }
        guard dirs.count == 1, let only = dirs.first else { return fallback }
        return URL(fileURLWithPath: only, isDirectory: true)
    }

    // MARK: - 描画

    /// - reportDir: 要約を置くフォルダ(リンクの基準)
    /// - packageRoot: 相対の `reportPath` を解く基準
    /// - reportExists: レポートの実在確認(テストで差し替える)
    public static func render(
        meta: RunMetaRecord, records: [ScenarioRunRecord], superseded: [ScenarioRunRecord],
        reportDir: URL, language: Language, packageRoot: URL? = nil,
        timeZone: TimeZone = .current,
        reportExists: (URL) -> Bool = { FileManager.default.fileExists(atPath: $0.path) }
    ) -> String {
        let ordered = records.sorted { ($0.startedAt, $0.scenarioID) < ($1.startedAt, $1.scenarioID) }
        // 失敗は run.json の `failed` と同じ数え方(デバイスなし・中断で未開始は失敗に数える = `ScenarioSkipKind` の doc)。対象外だけが失敗でない
        let failed = ordered.filter { !$0.passed && $0.skipKind != .notApplicable }
        let skipped = ordered.filter { $0.skipKind == .notApplicable }
        let passed = ordered.filter { $0.passed && $0.skipKind == nil }

        func link(_ record: ScenarioRunRecord) -> String {
            guard let path = record.reportPath,
                  let url = resolve(reportPath: path, packageRoot: packageRoot),
                  reportExists(url) else { return language.pick("(no report)", "(レポートなし)") }
            let target = relativePath(of: url, from: reportDir)
            return "[\(escapeLinkText(url.lastPathComponent))](\(escapeLinkTarget(target)))"
        }

        var md = "# \(language.pick("Run summary", "run の要約")) \(escapeInline(meta.runID))\n\n"

        // 見出しの情報
        md += "- \(language.pick("Project", "プロジェクト")): \(escapeInline(meta.project))\n"
        md += "- \(language.pick("Profile", "プロファイル")): \(meta.profile.map(escapeInline) ?? "-")\n"
        md += "- \(language.pick("Machine", "マシン")): \(escapeInline(meta.host))\n"
        md += "- \(language.pick("Started", "開始")): \(localTime(meta.startedAt, timeZone: timeZone))\n"
        md += "- \(language.pick("Finished", "終了")): \(meta.finishedAt.map { localTime($0, timeZone: timeZone) } ?? "-")\n"
        if let elapsed = elapsed(from: meta.startedAt, to: meta.finishedAt) {
            md += "- \(language.pick("Elapsed", "経過")): \(elapsed)\n"
        }
        let total = meta.total ?? ordered.count
        let passedCount = meta.passed ?? passed.count
        let failedCount = meta.failed ?? failed.count
        md += language.pick(
            "- Scenarios: \(total) total · \(passedCount) passed · \(failedCount) failed · \(skipped.count) not applicable\n",
            "- シナリオ: 合計 \(total) · 成功 \(passedCount) · 失敗 \(failedCount) · 対象外 \(skipped.count)\n")
        if let standIns = StandInScenarios.usage(records: ordered) {
            let names = standIns.names.map(escapeInline).joined(separator: ", ")
            md += language.pick(
                "- Server stand-ins: \(standIns.names.count) of \(standIns.total) scenarios used \(standIns.marks): \(names)\n",
                "- サーバーの代役: \(standIns.total)本中\(standIns.names.count)本が \(standIns.marks) を使用: \(names)\n")
        }

        // 警告
        var warnings: [String] = []
        if meta.interrupted == true {
            warnings.append(language.pick("The run was interrupted.", "run は中断されました。"))
        }
        if let reason = meta.abortReason {
            warnings.append(language.pick("Aborted: ", "打ち切り: ") + escapeInline(reason))
        }
        for mode in (meta.workerModes ?? []) where mode.requested != mode.effective {
            let reason = mode.reason.map { " (\(escapeInline($0)))" } ?? ""
            warnings.append(language.pick(
                "Device \(escapeInline(mode.worker)) ran in mode \(escapeInline(mode.effective)) although \(escapeInline(mode.requested)) was requested\(reason)",
                "デバイス \(escapeInline(mode.worker)) は \(escapeInline(mode.requested)) を要求したが \(escapeInline(mode.effective)) モードで動きました\(reason)"))
        }
        for anomaly in meta.workerAnomalies ?? [] {
            let worker = anomaly.worker ?? anomaly.label
            warnings.append(language.pick("Device event ", "デバイスの事象 ")
                + "\(escapeInline(anomaly.kind)) (\(escapeInline(worker))): \(escapeInline(anomaly.reason))")
        }
        // 緑でも、途中でアプリが居なくなっていた(見たステップが無い)シナリオ。合否は変えない(結果 JSON の appLossNotices)
        for record in ordered {
            for notice in record.appLossNotices ?? [] {
                warnings.append("\(escapeInline(record.unitKey.description)): \(escapeInline(notice))")
            }
        }
        for slow in meta.slowWorkers ?? [] {
            warnings.append(language.pick("Slow device: ", "遅いデバイス: ") + escapeInline(slow))
        }
        if !warnings.isEmpty {
            md += "\n"
            for warning in warnings { md += "- ⚠️ \(warning)\n" }
        }

        // 失敗(先頭)
        md += "\n## \(language.pick("Failures", "失敗")) (\(failed.count))\n\n"
        if failed.isEmpty {
            // 失敗に数えたのに記録が1本も無い(始まる前に止まった run)= 数と表を食い違わせない。理由は推測しない
            md += failedCount > 0
                ? language.pick("\(failedCount) scenario(s) counted as failed have no scenario record.\n",
                                "失敗に数えた \(failedCount) 本のシナリオには記録がありません。\n")
                : language.pick("No failures.\n", "失敗はありません。\n")
        } else {
            md += language.pick(
                "| Scenario | Device | Phase | Command | Failure | Report |\n",
                "| シナリオ | デバイス | 段階 | コマンド | 失敗 | レポート |\n")
            md += "|---|---|---|---|---|---|\n"
            for record in failed {
                let first = record.failedSteps?.first
                md += "| \(scenarioCell(record)) | \(cell(record.worker)) | \(cell(first?.section))"
                    + " | \(cell(first?.command)) | \(failureCell(record, first: first, language: language))"
                    + " | \(link(record)) |\n"
            }
        }

        // 対象外(意図された未実行。失敗に数えない)
        if !skipped.isEmpty {
            md += "\n## \(language.pick("Not applicable", "対象外")) (\(skipped.count))\n\n"
            for record in skipped {
                let reason = record.skipReason ?? record.failedSteps?.first?.description
                md += "- \(escapeInline(record.unitKey.description))"
                    + (reason.map { ": \(escapeInline(truncate(firstLine($0))))" } ?? "")
                    + " · \(link(record))\n"
            }
        }

        // 取り消し(superseded)
        if !superseded.isEmpty {
            md += "\n## \(language.pick("Superseded records", "取り消された記録")) (\(superseded.count))\n\n"
            md += language.pick(
                "Records replaced by a re-run of the same scenario (kept as evidence under `superseded/`).\n\n",
                "同じシナリオの再実行に置き換えられた記録(`superseded/` に証跡として残っています)。\n\n")
            for record in superseded.sorted(by: { ($0.startedAt, $0.scenarioID) < ($1.startedAt, $1.scenarioID) }) {
                let state = record.passed ? language.pick("passed", "成功") : language.pick("failed", "失敗")
                md += "- \(escapeInline(record.unitKey.description))"
                    + (record.worker.map { " (\(escapeInline($0)))" } ?? "")
                    + ": \(state) · \(link(record))\n"
            }
        }

        // 成功(折りたたみ)
        if !passed.isEmpty {
            md += "\n<details>\n<summary>\(language.pick("Passed", "成功")) (\(passed.count))</summary>\n\n"
            for record in passed {
                md += "- \(escapeInline(record.unitKey.description))"
                    + (record.title.map { " — \(escapeInline($0))" } ?? "")
                    + (record.worker.map { " (\(escapeInline($0)))" } ?? "")
                    + " · \(link(record))\n"
            }
            md += "\n</details>\n"
        }
        return md
    }

    // MARK: - 部品

    private static func scenarioCell(_ record: ScenarioRunRecord) -> String {
        let id = escapeCell(record.unitKey.description)
        guard let title = record.title, !title.isEmpty else { return id }
        return "\(id) — \(escapeCell(title))"
    }

    private static func cell(_ value: String?) -> String {
        value.map(escapeCell) ?? ""
    }

    /// 失敗の列。`failedSteps` があればその先頭の `detail`(無ければ `description`)の1行目。
    /// 空なら errorLogs・skipKind・timedOut・interrupted の事実だけ(推測で埋めない)
    private static func failureCell(_ record: ScenarioRunRecord, first: FailedStepRecord?, language: Language) -> String {
        if let first {
            let text = first.detail.flatMap { $0.isEmpty ? nil : $0 } ?? first.description
            return escapeCell(truncate(firstLine(text)))
        }
        var facts: [String] = []
        // 始まらなかった失敗(デバイスなし・中断で未開始)は、その種類と理由を言う
        switch record.skipKind {
        case .noWorker: facts.append(language.pick("no device", "デバイスなし"))
        case .interrupted: facts.append(language.pick("interrupted before start", "中断で未開始"))
        case .earlierTestFailed: facts.append(language.pick("not run (earlier test failed)", "前のテストの失敗で未実行"))
        case .earlierSetupFailed: facts.append(language.pick("not run (earlier setup failed)", "前段の失敗で未実行"))
        case .notApplicable, nil: break
        }
        if let reason = record.skipReason { facts.append(truncate(firstLine(reason))) }
        if let log = record.errorLogs?.first { facts.append(truncate(firstLine(log))) }
        if record.timedOut == true { facts.append(language.pick("timed out", "タイムアウト")) }
        if record.interrupted == true { facts.append(language.pick("interrupted", "中断")) }
        return escapeCell(facts.joined(separator: " / "))
    }

    private static func firstLine(_ text: String) -> String {
        text.split(whereSeparator: \.isNewline).first.map(String.init) ?? ""
    }

    private static func truncate(_ text: String) -> String {
        text.count > failureTextLimit ? String(text.prefix(failureTextLimit)) + "…" : text
    }

    private static func localTime(_ iso: String, timeZone: TimeZone) -> String {
        guard let date = ISO8601DateFormatter().date(from: iso) else { return iso }
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss xxx"
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = timeZone
        return formatter.string(from: date)
    }

    private static func elapsed(from start: String, to end: String?) -> String? {
        let parser = ISO8601DateFormatter()
        guard let end, let s = parser.date(from: start), let e = parser.date(from: end), e >= s else { return nil }
        let seconds = Int(e.timeIntervalSince(s))
        let (h, m, sec) = (seconds / 3600, seconds % 3600 / 60, seconds % 60)
        if h > 0 { return String(format: "%dh %02dm %02ds", h, m, sec) }
        if m > 0 { return String(format: "%dm %02ds", m, sec) }
        return "\(sec)s"
    }

    // MARK: - エスケープ

    static func escapeInline(_ text: String) -> String { MarkdownText.literal(text) }

    /// 表のセル用: `escapeInline` に加えて `|` を外す
    static func escapeCell(_ text: String) -> String {
        escapeInline(text).replacingOccurrences(of: "|", with: "\\|")
    }

    private static func escapeLinkText(_ text: String) -> String { escapeInline(text) }

    /// リンク先の `( ) < > [ ] 空白 %` だけを百分率で外す(日本語のファイル名は読めるまま残す)
    private static func escapeLinkTarget(_ path: String) -> String {
        var out = ""
        for ch in path {
            if " ()<>[]%\\".contains(ch) {
                for byte in String(ch).utf8 { out += String(format: "%%%02X", byte) }
            } else {
                out.append(ch)
            }
        }
        return out
    }

    /// `base`(フォルダ)から `url` への相対パス。同じフォルダならファイル名だけ
    static func relativePath(of url: URL, from base: URL) -> String {
        let target = url.standardizedFileURL.pathComponents
        let from = base.standardizedFileURL.pathComponents
        var common = 0
        while common < min(target.count, from.count), target[common] == from[common] { common += 1 }
        let ups = Array(repeating: "..", count: from.count - common)
        return (ups + target[common...]).joined(separator: "/")
    }
}
