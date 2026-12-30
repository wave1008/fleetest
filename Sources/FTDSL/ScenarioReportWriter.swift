// シナリオ実行結果の Markdown レポート(成否問わず常に出力)。
// 階層: シナリオ → scene → CAE セクション → ステップ。
// 言語はステップの説明と表示のコメントの言葉で決める(ReportLanguage.of。CLI の英語だけの規則 DR-9 の例外 = DR-272)。日本語の文は
// この型と FTCore の ScenarioReportText に置き、writer の外で作る文(提案・注記)は英日の両方を受け取る

import Foundation
import FTCore

/// レポートの言語。DSL がステップのコマンドから作る説明(StepDescription.describe。ステップ一覧の「説明」列と同じ文)のうち、
/// 日本語の文(「〜が表示されていること」「〜をタップする」)が1つでもあれば日本語(ユーザー決定)。説明を作れない
/// ステップ(procedure・未知のコマンド)は見ない。説明が1つも無ければ英語
public enum ReportLanguage: Sendable, Equatable {
    case english, japanese

    public static func of(_ record: ScenarioRecordData) -> ReportLanguage {
        // 英語の文はラベル・値に日本語を含まないときだけ作られる(StepDescription)ので、日本語を含む = 日本語の文。
        // 表示に使うコメント(`//`・describeCommand・procedure の名前 = step.comment)も数える(読み手が見る行で決める。DR-272)
        let japanese = record.scenes.flatMap(\.steps).contains { step in
            (StepDescription.describe(command: step.description).map { StepDescription.isJapanese($0) } ?? false)
                || (step.comment.map { StepDescription.isJapanese($0) } ?? false)
                // verify("…") の説明は describe が文を作らず comment も持たない = 利用者の文はここでしか拾えない
                || (step.command == "verify" && StepDescription.isJapanese(step.description))
        }
        return japanese || record.scenes.contains(where: \.skippedBodyHasJapanese) ? .japanese : .english
    }

    func pick(_ english: String, _ japanese: String) -> String { self == .japanese ? japanese : english }
}

/// writer の外で作った注記。同じ事実を英日の両方で持つ(どちらを載せるかは ReportLanguage が決める)
public struct ReportNotice: Sendable, Equatable {
    public let english: String
    public let japanese: String
    public init(english: String, japanese: String) { self.english = english; self.japanese = japanese }
}

/// 先頭に載せる実行の条件(親が子へ引数で渡す)。nil の欄は行ごと出さない
public struct ReportRunContext: Sendable, Equatable {
    public var profile: String?
    public var mode: String?
    public var displaySettings: ReportNotice?
    public init(profile: String? = nil, mode: String? = nil, displaySettings: ReportNotice? = nil) {
        self.profile = profile; self.mode = mode; self.displaySettings = displaySettings
    }
}

public enum ScenarioReportWriter {

    /// notices: シナリオ全体に関わる注意書き(例: 実機の画面が実行中に消えていた)。
    /// 判定はこの関数の外(呼び出し側)で確定させてから渡すこと —— ここでは事実をそのまま載せるだけ。
    /// 既存の呼び手は空のまま(挙動不変)
    @discardableResult
    /// notApplicableReason: 子が対象外を宣言した理由(FTDriveCore.notApplicableReason)。非 nil なら
    /// Result を skipped にして理由を載せる(合否は変えない)
    /// startedAt: シナリオの開始(scenarioStarted)。終了は書き出した時刻、経過時間はその差。nil なら開始と経過時間を出さない
    public static func write(record: ScenarioRecordData, to dir: URL, notices: [ReportNotice] = [],
                             notApplicableReason: String? = nil, variant: String? = nil,
                             startedAt: Date? = nil, context: ReportRunContext = ReportRunContext(),
                             stubUsage: StubUsage? = nil) throws -> URL {
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

        let baseName = try reserveBaseName(scenarioSlug: slug(variant.map { "\(record.id)@\($0)" } ?? record.id), at: Date(), in: dir)

        // `account()` の値を Markdown と証跡 JSON(失敗時の要素一覧)から伏せる。画素(スクリーンショット)は伏せられない
        let secrets = SecretRedactor.shared
        let lang = ReportLanguage.of(record)
        var md = lang.pick("# Scenario run report", ScenarioReportText.title) + "\n"
        md += lang.pick("- Scenario: ", "- シナリオ: ") + record.id
        if let variant { md += " [\(variant)]" }
        if !record.title.isEmpty { md += " — \(record.title)" }
        if let stubUsage { md += " \(stubUsage.marks)" }
        md += "\n"
        md += lang.pick("- App: ", "- アプリ: ") + "\(record.app)\n"
        md += lang.pick("- Platform: ", "- プラットフォーム: ") + "\(record.platform)\n"
        if let deviceLine = deviceLine(name: record.deviceName, identifier: record.deviceIdentifier) {
            md += lang.pick("- Device: ", "- デバイス: ") + "\(deviceLine)\n"
        }
        if let profile = context.profile { md += lang.pick("- Profile: ", "- プロファイル: ") + "\(profile)\n" }
        if let mode = context.mode { md += lang.pick("- Mode: ", "- モード: ") + "\(mode)\n" }
        if let display = context.displaySettings {
            md += lang.pick("- Display settings: ", "- 表示設定: ") + lang.pick(display.english, display.japanese) + "\n"
        }
        if let reason = notApplicableReason, record.passed {
            md += lang.pick("- Result: ⏭ skipped (not applicable) — ", "- 結果: ⏭ 対象外でスキップ — ") + "\(reason)\n"
        } else {
            md += lang.pick("- Result: ", "- 結果: ")
                + (record.passed ? lang.pick("✅ passed", "✅ 成功") : lang.pick("❌ failed", "❌ 失敗")) + "\n"
        }
        if let stubUsage { md += lang.pick("- Server stand-ins: ", "- サーバーの代役: ") + lang.pick(markdownLiteral(stubUsage.summary), ScenarioReportText.standIns(stubUsage)) + "\n" }
        // 時刻は実行したマシンの時刻帯で、オフセット付き(UTC の Z だと読み手が換算する)
        let endedAt = Date()
        let clock = ISO8601DateFormatter()
        clock.timeZone = .current
        if let startedAt { md += lang.pick("- Started: ", "- 開始: ") + clock.string(from: startedAt) + "\n" }
        md += lang.pick("- Ended: ", "- 終了: ") + clock.string(from: endedAt) + "\n"
        if let startedAt {
            let seconds = endedAt.timeIntervalSince(startedAt)
            md += lang.pick("- Elapsed: \(String(format: "%.2fs", seconds))\n", "- 経過時間: \(String(format: "%.2f秒", seconds))\n")
        }
        for notice in notices {
            md += "\n> ⚠️ \(lang.pick(notice.english, notice.japanese))\n"
        }

        var screenshots: [(name: String, data: Data)] = []
        var evidenceScenes: [FailureEvidence.Scene] = []

        var shownSceneNumbers: [Int: Int] = [:]
        for scene in record.scenes {
            // scene の外のステップの受け皿(scene 0)で、出す行も印も失敗の証跡も無いものは見出しだけが残る = 出さない(DR-296)
            if scene.number == 0, sceneMark(scene, language: lang) == nil, !scene.hasFailureEvidence,
               !scene.steps.contains(where: { $0.screenshotData != nil || !line(for: $0, language: lang).isEmpty }) { continue }
            // 同じ番号の scene が2つ目以降なら画像名に通し番号を足す(scene の前と後ろの scene 0・番号の重複 = 同じ名前だと前の証跡を上書きする)
            let occurrence = shownSceneNumbers[scene.number, default: 0]
            shownSceneNumbers[scene.number] = occurrence + 1
            let sceneStem = occurrence == 0 ? "scene\(scene.number)" : "scene\(scene.number)-\(occurrence + 1)"
            md += gapBeforeHeading(md) + "## scene \(scene.number)"
            if !scene.title.isEmpty { md += ": \(scene.title)" }
            if let mark = sceneMark(scene, language: lang) { md += " — \(mark)" }
            md += "\n"

            var section: String? = "(uncategorized)"
            // 出す行・畳む行・段は記録の時に決まっている(DR-281)= ここで詰め直したり畳み直したりしない(実行ログと食い違う)。
            // 畳んだ行の screenshot() の画像は出す(利用者が明示的に撮った絵)
            for step in scene.steps {
                let text = line(for: step, language: lang)
                if text.isEmpty && step.screenshotData == nil { continue }
                if step.section != section {
                    section = step.section
                    // 節の外の行にも見出しを出す(空行だけだと直前の節の続きに読める = DR-296)
                    md += gapBeforeHeading(md) + "### \(section ?? lang.pick("(outside sections)", "(節の外)"))\n"
                }
                md += text
                if let data = step.screenshotData {
                    let stem = step.screenshotLabel ?? "screenshot"
                    let stemNoExt = stem.hasSuffix(".png") ? String(stem.dropLast(4)) : stem
                    let imageName = "\(baseName)-scene\(scene.number)-step\(step.index)-\(slug(stemNoExt)).png"
                    screenshots.append((imageName, data))
                    md += "<a href=\"\(imageName)\"><img src=\"\(imageName)\" width=\"320\"/></a>\n\n"
                }
            }

            if !scene.failureAppProcess.isEmpty {
                // window の覆いより前に置く: プロセスが無いなら、その先の容疑は無意味な情報になる
                md += lang.pick("\n> ⚠️ **The app process is not running** (it may have crashed): ",
                                "\n> ⚠️ **アプリのプロセスが動いていません**(クラッシュしたのかもしれません): ")
                md += scene.failureAppProcess.joined(separator: " / ")
                md += "\n"
            }
            if !scene.failureForegroundWindows.isEmpty {
                // 要素一覧より前に置く: アプリが覆われていたなら、要素の中身を読む前にこれが答え
                md += lang.pick("\n> ⚠️ **Another window is in front of the app**: ",
                                "\n> ⚠️ **アプリの手前に別のウィンドウがあります**: ")
                md += scene.failureForegroundWindows.joined(separator: ", ")
                md += scene.failureForegroundMaySwallow
                    ? lang.pick(". Input may have been swallowed by it, so `tap` can report success while nothing happened",
                                "。入力がそのウィンドウに吸われたおそれがあり、何も起きていなくても `tap` は成功を返すことがあります") : ""
                // アプリ自身のダイアログ・PopupWindow だけなら「別のプロセスの窓」とは言わない(印は `AndroidForegroundWindows.ownDialogs` が付ける)
                md += scene.failureForegroundWindows.allSatisfy { $0.hasSuffix(OwnDialogWindows.marker) }
                    ? lang.pick(" (the app's own dialog or popup window takes what is behind it out of the app element list).\n",
                                "(アプリ自身のダイアログ・ポップアップのウィンドウは、その後ろにあるものをアプリの要素一覧から外します)。\n")
                    : lang.pick(" (windows owned by other processes never appear in the app element list).\n",
                                "(他のプロセスのウィンドウはアプリの要素一覧に出ません)。\n")
            }
            // **一覧を伏せた理由を言う**(FTRuntime.handleFailure がシステムアラートの下の失敗では一覧を載せない)。
            // 黙って消すと「取り損ねた」のか「わざと省いた」のか読み手が区別できない
            if scene.failureUnderSystemAlert, scene.failureElements == nil {
                md += lang.pick("\n> ⚠️ **A system alert was in front of the app at the failure**, so the app's element list is"
                                + " left out — nothing in it could be reached. The failure message names the alert;"
                                + " handle it in the scenario first.\n",
                                "\n> ⚠️ **失敗したとき、アプリの手前にシステムのアラートがありました**。アプリの要素一覧はどれにも届かない状態だったので"
                                + "載せていません。失敗の文がアラートを名指ししているので、まずシナリオでアラートを処理してください。\n")
            }
            if let elements = scene.failureElements, !elements.isEmpty {
                // 直すための一次情報。スクショより先に置く(モデルは PNG から #id を読めない)
                md += "\n<details><summary>" + lang.pick("Element list at the moment of failure", "失敗した時点の要素一覧")
                    + "</summary>\n\n```\n"
                md += elements
                md += "\n```\n</details>\n"
            }
            let failureImageName = scene.failureScreenshot.map { _ in "\(baseName)-\(sceneStem).png" }
            if scene.failureElements != nil || failureImageName != nil || scene.failureScreenshotMissing != nil
                || !scene.failureForegroundWindows.isEmpty || !scene.failureAppProcess.isEmpty {
                // 白フレームは凍結でもアラート中でも証跡として無効 = 判定を挟まず evidenceBlank をそのまま渡す
                evidenceScenes.append(FailureEvidence.Scene(
                    number: scene.number, title: scene.title,
                    elements: scene.failureElements.flatMap { $0.isEmpty ? nil : secrets.redact($0) },
                    screenshotFile: failureImageName, screenshotBlank: scene.evidenceBlank,
                    foregroundWindows: scene.failureForegroundWindows,
                    appProcess: scene.failureAppProcess,
                    screenshotMissing: scene.failureScreenshotMissing.map { secrets.redact($0) }))
            }
            if scene.failureScreenshot == nil, let reason = scene.failureScreenshotMissing {
                md += gapBeforeHeading(md) + lang.pick("### Screenshot at failure\n", "### 失敗時のスクリーンショット\n")
                md += lang.pick("> ⚠️ No screenshot was saved: \(reason)\n",
                                "> ⚠️ スクリーンショットは撮れませんでした: \(reason)\n")
            }
            if let screenshot = scene.failureScreenshot, let imageName = failureImageName {
                screenshots.append((imageName, screenshot))
                // 縮小表示+クリックでフルサイズ(markdown プレビューはインライン HTML を描画する。
                // ![...]() 直埋めだと端末縦解像度のまま表示され確認しづらい)
                md += gapBeforeHeading(md) + lang.pick("### Screenshot at failure (click for full size)\n",
                                                       "### 失敗時のスクリーンショット(クリックで原寸)\n")
                if let note = scene.failureScreenshotNote { md += "> ⚠️ \(note.text)\n\n" }
                // 「凍結」と書くかは凍結の判定(markDeviceFrozen)と同じ FrozenFrameJudgement で決める
                if FrozenFrameJudgement.shouldMarkFrozen(evidenceBlank: scene.evidenceBlank,
                                                         systemAlertPresent: scene.failureUnderSystemAlert,
                                                         capturedFromAppWindowOnly: scene.evidenceFromAppWindowOnly,
                                                         screenOff: scene.failureWithScreenOff) {
                    md += lang.pick("\n> ⚠️ The evidence screenshot is a blank frame (frozen device display), so it is not valid evidence.\n",
                                    "\n> ⚠️ 証跡のスクリーンショットが真っ白なフレーム(デバイスの画面の凍結)なので、証跡として使えません。\n")
                } else if scene.evidenceBlank, scene.failureWithScreenOff {
                    md += lang.pick("\n> ⚠️ The evidence screenshot is a blank frame because the device screen was off or locked."
                                    + " This is not counted as a frozen display.\n",
                                    "\n> ⚠️ 証跡のスクリーンショットが一色なのは、デバイスの画面が消灯かロック中だったためです。"
                                    + "画面の凍結には数えません。\n")
                } else if scene.evidenceBlank, scene.evidenceFromAppWindowOnly, !scene.failureUnderSystemAlert {
                    md += lang.pick("\n> ⚠️ The evidence screenshot is a blank frame, but it is a redraw of the app's own window"
                                    + " (the screenshot of the screen as a whole could not be taken), so it is not valid evidence."
                                    + " This is not counted as a frozen display.\n",
                                    "\n> ⚠️ 証跡のスクリーンショットが真っ白なフレームですが、アプリ自身のウィンドウの描き直しです"
                                    + "(画面全体のスクリーンショットは撮れませんでした)。証跡として使えません。"
                                    + "画面の凍結には数えていません。\n")
                } else if scene.evidenceBlank {
                    md += lang.pick("\n> ⚠️ The evidence screenshot is a blank frame because a system alert was in front of"
                                    + " the app (the in-app screenshot goes blank while the app is inactive), so it is not"
                                    + " valid evidence. This is not counted as a frozen display.\n",
                                    "\n> ⚠️ アプリの手前にシステムのアラートがあったため、証跡のスクリーンショットが真っ白なフレームです"
                                    + "(アプリが非アクティブの間は in-app のスクリーンショットが白くなります)。証跡として使えません。"
                                    + "画面の凍結には数えていません。\n")
                }
                md += "<a href=\"\(imageName)\"><img src=\"\(imageName)\" width=\"320\"/></a>\n"
            }
        }

        if !record.fixSuggestions.isEmpty {
            md += gapBeforeHeading(md) + lang.pick("## Suggested fixes\n", "## 修正の提案\n")
            for suggestion in record.fixSuggestions {
                md += "- \(suggestion.isStrong ? "💡" : "・") \(lang.pick(suggestion.message, suggestion.japanese))\n"
            }
            if record.fixSuggestions.contains(where: \.dependsOnHealing) {
                md += lang.pick("\n(Sources are not rewritten automatically. Applying the above removes the dependency on self-healing.)\n",
                                "\n(ソースは自動では書き換えません。上の修正を当てると自己修復への依存がなくなります。)\n")
            } else {
                md += lang.pick("\n(Sources are not rewritten automatically.)\n", "\n(ソースは自動では書き換えません。)\n")
            }
        }

        if let line = uncheckedActionLine(record.scenes, language: lang) { md += "\n\(line)\n" }

        for (name, data) in screenshots {
            try data.write(to: dir.appendingPathComponent(name))
        }

        let url = dir.appendingPathComponent("\(baseName).md")
        md = secrets.redact(md)
        try md.write(to: url, atomically: true, encoding: .utf8)
        // 読み手(ft_run_scenario)は証跡が無くても失敗を報告できるので、書けなくても md は返す
        if !evidenceScenes.isEmpty {
            try? FailureEvidence(scenes: evidenceScenes).write(forReport: url)
        }
        return url
    }

    /// `scenario-<yyyyMMdd>-<HHmmss>-<SSS>-<slug>`(形は拡張の `scenarioReports.ts` と `RetentionSweeper.reportDay` との契約)。
    /// **`.md` を O_EXCL で作って名前を取る**: `--broadcast` は別プロセスの複数台が同じシナリオを同じミリ秒に終え、
    /// 後から書いた台が先の台の md・png・failure.json を黙って上書きしていた(18周目 ilocal・im4 F1: 24 件中 3〜4 件)。
    /// 取られていたらミリ秒を1つ進める(形を変えないため。辞書順 = 時刻順も保つ)。中身は呼び手が後から atomically で書き換える
    static func reserveBaseName(scenarioSlug: String, at date: Date, in dir: URL) throws -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd-HHmmss-SSS"
        for offset in 0..<maxReserveAttempts {
            let stamp = formatter.string(from: date.addingTimeInterval(Double(offset) / 1000))
            let baseName = "scenario-\(stamp)-\(scenarioSlug)"
            let fd = open(dir.appendingPathComponent("\(baseName).md").path, O_CREAT | O_EXCL | O_WRONLY | O_NOFOLLOW, 0o644)
            if fd >= 0 { close(fd); return baseName }
            guard errno == EEXIST else { throw CocoaError(.fileWriteUnknown) }
        }
        throw CocoaError(.fileWriteFileExists)
    }
    /// 同じミリ秒に同じシナリオを終える台数の上限より十分大きい数(1台 1 ms ずつ進めるので、尽きるのは同時に 1000 台を超えたときだけ)
    static let maxReserveAttempts = 1000

    /// 届いたことしか確かめていない操作の数(事実の1行。合否は変えない)。数え方は「`action` ブロックのうち、直後が `expectation`
    /// ブロックでないものの、成功したステップ」(区分で数える。ステップの中身は読まない = 検証を呼ぶ操作の判別は description に頼らない)。
    /// 無ければ nil。数えるのはレポートの1行だけで結果 JSON には出さない
    static func uncheckedActionLine(_ scenes: [SceneRecordData], language: ReportLanguage) -> String? {
        var count = 0
        for scene in scenes {
            let steps = scene.steps
            var i = 0
            while i < steps.count {
                guard steps[i].section == "action" else { i += 1; continue }
                var j = i
                while j < steps.count, steps[j].section == "action" { j += 1 }
                if !(j < steps.count && steps[j].section == "expectation") {
                    count += steps[i..<j].filter {
                        switch $0.status {
                        case .passed, .passedViaFallback, .healed: return true
                        default: return false
                        }
                    }.count
                }
                i = j
            }
        }
        guard count > 0 else { return nil }
        return language.pick(
            "ℹ️ \(count) passed step(s) in `action` blocks are not directly followed by an `expectation` block:"
                + " they were only confirmed to have been delivered (counted by block, not by what each step does).",
            "ℹ️ 直後に `expectation` ブロックが無い `action` ブロックに、成功したステップが \(count) 件あります。"
                + "これらは届いたことしか確かめていません(ステップの中身ではなくブロックで数えています)。")
    }

    /// 実行デバイス行のテキスト(論理名+括弧で技術識別子)。両方 nil なら行自体を省略するため nil を返す
    static func deviceLine(name: String?, identifier: String?) -> String? {
        switch (name, identifier) {
        case let (name?, identifier?): return "\(name) (\(identifier))"
        case let (name?, nil): return name
        case let (nil, identifier?): return "(\(identifier))"
        case (nil, nil): return nil
        }
    }

    /// scene 見出しの印。成功した scene には付けない(nil。ユーザー決定)。打ち切りで本体を飛ばした scene は失敗した手順を
    /// 持たないので passed が true のまま —— 手順が全部 skipped なら skipped と言う(印が無いと実行していない scene が成功に見える)
    /// 見出しの前の空行。直前が箇条書き・見出しなら見出しがそのまま区切るので入れない。HTML(`<a>`・`</details>`)と
    /// 引用・段落の後は入れる(HTML の塊は空行まで続き、見出しまで飲み込む)。既に空行で終わっていれば足さない
    static func gapBeforeHeading(_ md: String) -> String {
        if md.isEmpty || md.hasSuffix("\n\n") { return "" }
        let last = md.dropLast().split(separator: "\n", omittingEmptySubsequences: false).last ?? ""
        return ReportListItem.isItem(last) || last.hasPrefix("#") ? "" : "\n"
    }

    static func sceneMark(_ scene: SceneRecordData, language: ReportLanguage) -> String? {
        if !scene.passed { return "❌" }
        return scene.isSkipped ? language.pick("⚠️ skipped", "⚠️ スキップ") : nil
    }

    /// 表示の段(DSLStepRecord.depth。記録の時に詰めてある = DR-281)を Markdown の入れ子の箇条書き(1段2字)で出す = 直前の浅い行の子になる
    static func line(for step: DSLStepRecord, language: ReportLanguage) -> String {
        let text = flatLine(for: step, language: language)
        let depth = step.depth
        guard depth > 0, !text.isEmpty else { return text }
        let nested = String(repeating: "  ", count: depth)
        return text.split(separator: "\n", omittingEmptySubsequences: false)
            .map { $0.isEmpty ? "" : nested + $0 }.joined(separator: "\n")
    }

    /// 失敗の理由を、行ごとに1段深い子の項目にする(各行は `markdownLiteral` を通す。1項目へ潰すと候補の一覧・対処文が読めない)
    static func markdownSubItems(_ text: String) -> String {
        let lines = text.split(whereSeparator: \.isNewline)
        guard !lines.isEmpty else { return "  - \n" }
        return lines.map { "  - \(markdownLiteral(String($0)))\n" }.joined()
    }

    /// 注記(成功のステップの警告。DR-283)は行(失敗なら理由も)の下の子の項目。畳まれる行は注記を持たない(記録の側が畳まない)
    private static func flatLine(for step: DSLStepRecord, language: ReportLanguage) -> String {
        var text = statusLine(for: step, language: language)
        if let note = step.note, !text.isEmpty { text += "  - ⚠️ \(markdownLiteral(note))\n" }
        // 前の行に畳まれるステップでも代役の行は出す(差し替えた箇所が消える)。節の外で隠れるステップには親の行が無い = 自分が行になる
        let indent = text.isEmpty && !step.continuesLine ? "" : "  "
        return text + step.serverReplies.map { "\(indent)- ↳ \(markdownLiteral($0))\n" }.joined()
    }

    private static func statusLine(for step: DSLStepRecord, language: ReportLanguage) -> String {
        if StepLineFolding.folds(continuesLine: step.continuesLine, status: step.status.eventStatus.status)
            || StepLogLayout.hiddenOutsideSections(section: step.section, status: step.status.eventStatus.status, note: step.note) { return "" }
        let location = step.file.isEmpty ? "" : " (\(URL(fileURLWithPath: step.file).lastPathComponent):\(step.line))"
        // 所要時間と番号は出さない(ユーザー決定。所要は結果 JSON の timeline に残る)。応答の計測値だけ出し、その行には
        // 後から最初のフレームを足すための目印(ResponseReportPatch.anchor。プレビューでは見えない)を末尾に置く
        let duration = responseText(step.response)
            + (step.response == nil ? "" : " " + ResponseReportPatch.anchor(stepIndex: step.index))
        // 利用者が読む文書なのでソースコメントがあればそれだけを出す(コマンドは結果 JSON に残る。失敗の行は位置も出る)
        let text = markdownLiteral(step.comment ?? step.description)
        // 印は文の後ろ(実行ログと同じ。ユーザー決定)。応答の計測値と目印はその後 = 最初のフレームを後から足す位置を変えない。
        // 成功の ✅ は expectation だけ(実行ログと同じ規則)。失敗・スキップ等の印は節を問わず付ける
        let pass = StepLogLayout.marksPassedStep(section: step.section, command: step.command) ? " ✅" : ""
        switch step.status {
        case .passed:
            return "- \(text)\(pass)\(duration)\n"
        case .passedViaFallback(let locator):
            return "- \(text) " + language.pick("(resolved via fallback \(markdownLiteral(locator.summary)))", "(フォールバック \(markdownLiteral(locator.summary)) で解決)")
                + "\(pass)\(duration)\n"
        case .healed(let locator):
            return "- \(text) → " + language.pick("self-healed: ", "自己修復: ") + "\(markdownLiteral(locator.summary))\(location) 🔧\(duration)\n"
        case .failed(let reason):
            return "- \(text)\(location) ❌\(duration)\n" + markdownSubItems(reason)
        case .skipped(let reason) where StepLogLayout.isUnmetBranch(command: step.command, section: step.section, status: "skipped", detail: reason,
                                                                    text: step.comment ?? step.description):
            return "- \(text)\(duration)\n"  // 不成立の ifCanSelect は行が結果を言う(`→ false`)= 印も理由も付けない(実行ログと同じ)
        case .skipped(let reason):
            // 理由はステップの実行が作った文(CLI と共有の英語)のまま
            return "- \(text) " + language.pick("(skipped: \(markdownLiteral(reason)))", "(スキップ: \(markdownLiteral(reason)))") + " ⚠️\(duration)\n"
        case .inconclusive(let reason):
            return "- \(text) " + language.pick("(inconclusive: \(markdownLiteral(reason)))", "(判定不能: \(markdownLiteral(reason)))") + " ❓\(duration)\n"
        }
    }

    /// 利用者が書いた文字列(コメント・describeCommand・コマンドの引数)と、それを引く失敗・スキップの理由(規則は FTCore.MarkdownText)
    static func markdownLiteral(_ text: String) -> String { MarkdownText.literal(text) }

    /// 計測ステップの値の列(例: " · first frame 54 ms · ready 72 ms")。事実だけを並べる。計測なし・判定なしの部分は出さない
    static func responseText(_ response: ResponseMeasurementRecord?) -> String {
        guard let response else { return "" }
        var text = ""
        if let ms = response.firstFrameMs {
            text += " · first frame \(ms) ms"
        } else if let missing = response.firstFrameMissing {
            text += " · first frame - (\(missing.rawValue))"
        }
        if let ms = response.readyMs {
            text += " · ready \(ms) ms"
        } else if let missing = response.readyMissing {
            text += " · ready - (\(missing))"
        }
        return text
    }

    /// シナリオ ID からファイル名用スラッグを作る(日本語可、記号は _ に)。**拡張の `scenarioReports.ts` の `reportSlug` と同じ規則**
    /// (拡張はこの名前でレポートを探す。表 `ReportSlugContractTests` / `scenarioReports.test.mjs` を両側で同じにする)。
    /// 長さはバイトで切る: 最も長い名前 `scenario-<stamp>-<slug>-scene<n>-step<m>-<slug>.png` が NAME_MAX(255 バイト)に収まる上限。
    /// 切るのは最後の `.` より前(クラス名)の側で、後ろ(`S0010`)は残す(文字数 24 で切っていた頃は長いクラス名で `_S001` になった)
    static let slugByteBudget = 96

    static func slug(_ text: String) -> String {
        if let dot = text.lastIndex(of: "."), dot != text.startIndex {
            let head = sanitizedSlug(String(text[..<dot])), tail = sanitizedSlug(String(text[text.index(after: dot)...]))
            if !head.isEmpty, !tail.isEmpty {
                let whole = head + "_" + tail
                if whole.utf8.count <= slugByteBudget { return whole }
                let headBudget = slugByteBudget - tail.utf8.count - 1
                if headBudget > 0 { return byteTruncated(head, to: headBudget) + "_" + tail }
            }
        }
        let whole = sanitizedSlug(text)
        return whole.isEmpty ? "scenario" : byteTruncated(whole, to: slugByteBudget)
    }

    private static func sanitizedSlug(_ text: String) -> String {
        var sanitized = ""
        for scalar in text.unicodeScalars {
            if CharacterSet.alphanumerics.contains(scalar) ||
               scalar.properties.isIdeographic ||
               (0x3040...0x30FF).contains(Int(scalar.value)) {  // ひらがな・カタカナ
                sanitized.unicodeScalars.append(scalar)
            } else {
                sanitized.append("_")
            }
        }
        while sanitized.contains("__") {
            sanitized = sanitized.replacingOccurrences(of: "__", with: "_")
        }
        return sanitized.trimmingCharacters(in: CharacterSet(charactersIn: "_"))
    }

    /// 文字(書記素)の境目でだけ切る(バイトの途中で切ると UTF-8 として壊れる)。末尾の `_` は落とす
    private static func byteTruncated(_ text: String, to budget: Int) -> String {
        var out = ""
        for ch in text {
            if out.utf8.count + String(ch).utf8.count > budget { break }
            out.append(ch)
        }
        return out.trimmingCharacters(in: CharacterSet(charactersIn: "_"))
    }
}

extension FTDriveCore {
    /// 記録に載ったステップの位置が属する関数(シナリオ)のソースに、ステップの文の材料の日本語があるか。分からなければ false(英語側 = 従来どおり)。
    /// 飛ばした scene の本体のステップの文は作れないので、書き方(ソース)で見る(`SceneRecordData.skippedBodyHasJapanese`)。
    /// **見る材料は `ReportLanguage.of`(最後まで回った回)と同じ** = ステップのコメント(表の `byLine`)と DSL 呼び出しの文字列引数(ラベル)だけ。
    /// scene の題・`@Test` の属性・宣言(let / var)・コメント行の文字列は見ない(日本語の題だけのシナリオで、回り切った回と打ち切りの回の言語が割れる)
    func scenarioSourceHasJapanese() -> Bool {
        // 範囲は `scenario { }` を呼んだ関数(@Test の関数)に固定する。最後のステップの関数だと、beforeEach・別ファイルの手順で落ちた回に
        // シナリオの本体を見ない。呼んだ位置が無いとき(`scenario` を通らない形)だけ最後のステップの関数
        let anchor: (file: String, line: Int)? = withState {
            scenarioCallSite ?? record.scenes.flatMap(\.steps).last { $0.line != 0 && !$0.file.isEmpty }.map { (file: $0.file, line: $0.line) }
        }
        guard let anchor else { return false }
        let stepFile = relativePath(anchor.file)
        for table in [describeCommands].compactMap({ $0 }) + sharedDescribeCommands where relativePath(table.file) == stepFile {
            let spans = table.functionSpans.filter { $0.key <= anchor.line && anchor.line <= $0.value }
            guard let span = spans.max(by: { $0.key < $1.key }),
                  let source = try? String(contentsOfFile: table.file, encoding: .utf8) else { continue }
            let lines = source.split(separator: "\n", omittingEmptySubsequences: false)
            guard span.key >= 1, span.value <= lines.count else { continue }
            if table.byLine.contains(where: { span.key <= $0.key && $0.key <= span.value && JapaneseText.isPresent(in: $0.value) }) { return true }
            return lines[(span.key - 1)..<span.value].contains { Self.dslStringLiteralsHaveJapanese(in: String($0)) }
        }
        return false
    }

    /// 1行の DSL 呼び出しの文字列引数に日本語があるか。scene の題・属性・宣言・コメントの行は材料にしない
    static func dslStringLiteralsHaveJapanese(in line: String) -> Bool {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        let nonMaterial = ["//", "scene(", "@", "let ", "var ", "func ", "print("]
        guard !nonMaterial.contains(where: trimmed.hasPrefix), JapaneseText.isPresent(in: trimmed),
              let literal = try? NSRegularExpression(pattern: #""(?:[^"\\]|\\.)*""#) else { return false }
        let ns = trimmed as NSString
        return literal.matches(in: trimmed, range: NSRange(location: 0, length: ns.length))
            .contains { JapaneseText.isPresent(in: ns.substring(with: $0.range)) }
    }
}
