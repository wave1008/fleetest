// シナリオ実行結果の Markdown レポート(成否問わず常に出力)。
// 階層: シナリオ → scene → CAE セクション → ステップ。

import Foundation
import FTCore

public enum ScenarioReportWriter {

    /// notices: シナリオ全体に関わる注意書き(例: 実機の画面が実行中に消えていた)。
    /// 判定はこの関数の外(呼び出し側)で確定させてから渡すこと —— ここでは事実をそのまま載せるだけ。
    /// 既存の呼び手は空のまま(挙動不変)
    @discardableResult
    /// notApplicableReason: 子が対象外を宣言した理由(FTDriveCore.notApplicableReason)。非 nil なら
    /// Result を skipped にして理由を載せる(合否は変えない)
    /// elapsedSeconds: シナリオの開始(scenarioStarted)から書き出しまで。nil は見出しに出さない
    public static func write(record: ScenarioRecordData, to dir: URL, notices: [String] = [],
                             notApplicableReason: String? = nil, variant: String? = nil,
                             elapsedSeconds: Double? = nil) throws -> URL {
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

        let baseName = try reserveBaseName(scenarioSlug: slug(variant.map { "\(record.id)@\($0)" } ?? record.id), at: Date(), in: dir)

        // `account()` の値を Markdown と証跡 JSON(失敗時の要素一覧)から伏せる。画素(スクリーンショット)は伏せられない
        let secrets = SecretRedactor.shared
        var md = "# Scenario run report\n"
        md += "- Scenario: \(record.id)"
        if let variant { md += " [\(variant)]" }
        if !record.title.isEmpty { md += " — \(record.title)" }
        md += "\n"
        md += "- App: \(record.app)\n"
        md += "- Platform: \(record.platform)\n"
        if let deviceLine = deviceLine(name: record.deviceName, identifier: record.deviceIdentifier) {
            md += "- Device: \(deviceLine)\n"
        }
        if let reason = notApplicableReason, record.passed {
            md += "- Result: ⏭ skipped (not applicable) — \(reason)\n"
        } else {
            md += "- Result: \(record.passed ? "✅ passed" : "❌ failed")\n"
        }
        if let elapsedSeconds { md += "- Elapsed: \(String(format: "%.2fs", elapsedSeconds))\n" }
        md += "- Timestamp: \(ISO8601DateFormatter().string(from: Date()))\n"
        for notice in notices {
            md += "\n> ⚠️ \(notice)\n"
        }

        var screenshots: [(name: String, data: Data)] = []
        var evidenceScenes: [FailureEvidence.Scene] = []

        for scene in record.scenes {
            md += gapBeforeHeading(md) + "## scene \(scene.number)"
            if !scene.title.isEmpty { md += ": \(scene.title)" }
            if let mark = sceneMark(scene) { md += " — \(mark)" }
            md += "\n"

            var section: String? = "(uncategorized)"
            for step in scene.steps {
                // procedure の中のステップは畳む(Shirates の procedure = describe + silent)。失敗・判定不能・
                // フォールバック通過・自己修復と screenshot() の画像は畳まない(原因・セレクタの直し方・利用者が
                // 明示的に撮った絵を見えなくしない)
                if step.insideProcedure, step.screenshotData == nil {
                    switch step.status {
                    case .failed, .inconclusive, .passedViaFallback, .healed: break
                    default: continue
                    }
                }
                if step.section != section {
                    section = step.section
                    if let section { md += gapBeforeHeading(md) + "### \(section)\n" } else { md += "\n" }
                }
                md += line(for: step)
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
                md += "\n> ⚠️ **The app process is not running** (it may have crashed): "
                md += scene.failureAppProcess.joined(separator: " / ")
                md += "\n"
            }
            if !scene.failureForegroundWindows.isEmpty {
                // 要素一覧より前に置く: アプリが覆われていたなら、要素の中身を読む前にこれが答え
                md += "\n> ⚠️ **Another window is in front of the app**: "
                md += scene.failureForegroundWindows.joined(separator: ", ")
                md += scene.failureForegroundMaySwallow
                    ? ". Input may have been swallowed by it, so `tap` can report success while nothing happened" : ""
                // アプリ自身のダイアログ・PopupWindow だけなら「別のプロセスの窓」とは言わない(印は ownDialogs が付ける)
                md += scene.failureForegroundWindows.allSatisfy { $0.hasSuffix(StepExecutor.ownDialogWindowMarker) }
                    ? " (the app's own dialog or popup window takes what is behind it out of the app element list).\n"
                    : " (windows owned by other processes never appear in the app element list).\n"
            }
            // **一覧を伏せた理由を言う**(FTRuntime.handleFailure がシステムアラートの下の失敗では一覧を載せない)。
            // 黙って消すと「取り損ねた」のか「わざと省いた」のか読み手が区別できない
            if scene.failureUnderSystemAlert, scene.failureElements == nil {
                md += "\n> ⚠️ **A system alert was in front of the app at the failure**, so the app's element list is"
                md += " left out — nothing in it could be reached. The failure message names the alert;"
                md += " handle it in the scenario first.\n"
            }
            if let elements = scene.failureElements, !elements.isEmpty {
                // 直すための一次情報。スクショより先に置く(モデルは PNG から #id を読めない)
                md += "\n<details><summary>Element list at the moment of failure</summary>\n\n```\n"
                md += elements
                md += "\n```\n</details>\n"
            }
            let failureImageName = scene.failureScreenshot.map { _ in "\(baseName)-scene\(scene.number).png" }
            if scene.failureElements != nil || failureImageName != nil
                || !scene.failureForegroundWindows.isEmpty || !scene.failureAppProcess.isEmpty {
                // 白フレームは凍結でもアラート中でも証跡として無効 = 判定を挟まず evidenceBlank をそのまま渡す
                evidenceScenes.append(FailureEvidence.Scene(
                    number: scene.number, title: scene.title,
                    elements: scene.failureElements.flatMap { $0.isEmpty ? nil : secrets.redact($0) },
                    screenshotFile: failureImageName, screenshotBlank: scene.evidenceBlank,
                    foregroundWindows: scene.failureForegroundWindows,
                    appProcess: scene.failureAppProcess))
            }
            if let screenshot = scene.failureScreenshot, let imageName = failureImageName {
                screenshots.append((imageName, screenshot))
                // 縮小表示+クリックでフルサイズ(markdown プレビューはインライン HTML を描画する。
                // ![...]() 直埋めだと端末縦解像度のまま表示され確認しづらい)
                md += gapBeforeHeading(md) + "### Screenshot at failure (click for full size)\n"
                if let note = scene.failureScreenshotNote { md += "> ⚠️ \(note.text)\n\n" }
                // 「凍結」と書くかは凍結の判定(markDeviceFrozen)と同じ FrozenFrameJudgement で決める
                if FrozenFrameJudgement.shouldMarkFrozen(evidenceBlank: scene.evidenceBlank,
                                                         systemAlertPresent: scene.failureUnderSystemAlert) {
                    md += "\n> ⚠️ The evidence screenshot is a blank frame (frozen device display), so it is not valid evidence.\n"
                } else if scene.evidenceBlank {
                    md += "\n> ⚠️ The evidence screenshot is a blank frame because a system alert was in front of"
                        + " the app (the in-app screenshot goes blank while the app is inactive), so it is not"
                        + " valid evidence. This is not counted as a frozen display.\n"
                }
                md += "<a href=\"\(imageName)\"><img src=\"\(imageName)\" width=\"320\"/></a>\n"
            }
        }

        if !record.fixSuggestions.isEmpty {
            md += gapBeforeHeading(md) + "## Suggested fixes\n"
            for suggestion in record.fixSuggestions {
                md += "- \(suggestion.isStrong ? "💡" : "・") \(suggestion.message)\n"
            }
            md += "\n(Sources are not rewritten automatically. Applying the above removes the dependency on self-healing.)\n"
        }

        if let line = uncheckedActionLine(record.scenes) { md += "\n\(line)\n" }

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
    static func uncheckedActionLine(_ scenes: [SceneRecordData]) -> String? {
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
        return "ℹ️ \(count) passed step(s) in `action` blocks are not directly followed by an `expectation` block:"
            + " they were only confirmed to have been delivered (counted by block, not by what each step does)."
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
        return last.hasPrefix("- ") || last.hasPrefix("  - ") || last.hasPrefix("#") ? "" : "\n"
    }

    static func sceneMark(_ scene: SceneRecordData) -> String? {
        if !scene.passed { return "❌" }
        return scene.isSkipped ? "⚠️ skipped" : nil
    }

    static func line(for step: DSLStepRecord) -> String {
        if StepLineFolding.folds(continuesLine: step.continuesLine, status: step.status.eventStatus.status) { return "" }
        let location = step.file.isEmpty ? "" : " (\(URL(fileURLWithPath: step.file).lastPathComponent):\(step.line))"
        // 所要時間と番号は出さない(ユーザー決定。所要は結果 JSON の timeline に残る)。応答の計測値だけ出し、その行には
        // 後から最初のフレームを足すための目印(ResponseReportPatch.anchor。プレビューでは見えない)を末尾に置く
        let duration = responseText(step.response)
            + (step.response == nil ? "" : " " + ResponseReportPatch.anchor(stepIndex: step.index))
        // 利用者が読む文書なのでソースコメントがあればそれだけを出す(コマンドは結果 JSON に残る。失敗の行は位置も出る)
        let text = step.comment ?? step.description
        // 印は文の後ろ(実行ログと同じ。ユーザー決定)。応答の計測値と目印はその後 = 最初のフレームを後から足す位置を変えない。
        // 成功の ✅ は expectation だけ(実行ログと同じ規則)。失敗・スキップ等の印は節を問わず付ける
        let pass = StepLogLayout.marksPassedStep(section: step.section) ? " ✅" : ""
        switch step.status {
        case .passed:
            return "- \(text)\(pass)\(duration)\n"
        case .passedViaFallback(let locator):
            return "- \(text) (resolved via fallback \(locator.summary))\(pass)\(duration)\n"
        case .healed(let locator):
            return "- \(text) → self-healed: \(locator.summary)\(location) 🔧\(duration)\n"
        case .failed(let reason):
            return "- \(text)\(location) ❌\(duration)\n  - \(reason)\n"
        case .skipped(let reason):
            return "- \(text) (skipped: \(reason)) ⚠️\(duration)\n"
        case .inconclusive(let reason):
            return "- \(text) (inconclusive: \(reason)) ❓\(duration)\n"
        }
    }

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
