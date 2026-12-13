// ft_draft_scenario の `source: "live"`: VSCode 拡張のライブ操作の操作記録(人が手で操作した行)を読んで下書きの材料にする。
//
// ファイル契約(書き手 = vscode-fleetest。片方だけ変えない):
//   <受け手のパッケージ = ScenarioHost.packageRoot()>/.fleetest/live-oplog/<platform>-<id>.ndjson(id = udid / serial、他の機械のデバイスは `<udid|serial>@<機械>`。[A-Za-z0-9._-] 以外を `_` に置換)
//   1行1JSON: {"device","platform","at","label","ok","error","app","step"}。古い順・最大200行・ログを消すとファイルも消える。
//   step = actionResult の `step`(FlowStep。ApiLiveCommand.swift 冒頭の契約。type は既定で text 空 + note に TODO。入力した欄に平文で載った回だけ値が入る = LiveTypedValueEcho)
// 読めない行は捨てずに数えて header で言う。デバイス不要(ファイルを読むだけ)。

import Foundation
import FTCore

enum LiveOperationLogSource {

    struct Record: Decodable {
        let device: String
        let platform: String
        let at: String?
        let label: String
        let ok: Bool
        let error: String?
        let app: String?
        let step: FlowStep?
    }

    static let generatedBy = "fleetest live control (ft_draft_scenario source: live)"

    static let directoryComponents = [".fleetest", "live-oplog"]

    struct LogFile {
        let url: URL
        let modified: Date
        /// `ios-<id>` / `android-<id>`(拡張子なし)
        var stem: String { url.deletingPathExtension().lastPathComponent }
        /// 表示用の鍵。**行の device の綴り**(`android:<serial>@<機械>` = ヘッダ・案内文と同じ。`device:` に渡せる)。
        /// ファイル名の stem は置換後の綴り(`_<機械>`)なので、読めない・空のときだけ stem から組む(`ios:<id>`)
        var displayKey: String {
            if let text = try? String(contentsOf: url, encoding: .utf8),
               let device = LiveOperationLogSource.parse(text).records.last?.device { return device }
            return stemKey
        }
        private var stemKey: String {
            guard let dash = stem.firstIndex(of: "-") else { return stem }
            return String(stem[..<dash]) + ":" + String(stem[stem.index(after: dash)...])
        }
    }

    static func sanitized(_ id: String) -> String {
        String(id.unicodeScalars.map { scalar -> Character in
            let ok = (scalar.value < 128) && (CharacterSet.alphanumerics.contains(scalar) || "._-".unicodeScalars.contains(scalar))
            return ok ? Character(scalar) : "_"
        })
    }

    /// `ios:<udid>` / `android:<serial>`(他の機械は末尾に `@<機械>`)→ ファイルの stem。接頭辞の無い素の id は nil
    static func stem(forKey key: String) -> String? {
        for prefix in ["ios:", "android:"] where key.hasPrefix(prefix) {
            return String(prefix.dropLast()) + "-" + sanitized(String(key.dropFirst(prefix.count)))
        }
        return nil
    }

    /// 新しい順。ディレクトリが無い・空なら []
    static func files(in directory: URL) -> [LogFile] {
        let urls = (try? FileManager.default.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        return urls.filter { $0.pathExtension == "ndjson" }.map { url in
            let date = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
            return LogFile(url: url, modified: date ?? .distantPast)
        }.sorted { $0.modified != $1.modified ? $0.modified > $1.modified : $0.stem < $1.stem }
    }

    enum Pick {
        case chosen(LogFile, others: [LogFile])
        case none
        case notFound(asked: String, available: [LogFile])
    }

    /// asked = `ios:<udid>` / `android:<serial>`(他の機械は `@<機械>` 付き)または素の udid / serial。省略 = 最も新しく更新されたファイル
    static func pick(from files: [LogFile], asked: String?) -> Pick {
        guard !files.isEmpty else { return .none }
        guard let asked else { return .chosen(files[0], others: Array(files.dropFirst())) }
        let matches: [LogFile]
        if let stem = stem(forKey: asked) {
            matches = files.filter { $0.stem == stem }
        } else {
            // 素の id は丸ごと一致だけ(udid・serial は - を含むので、末尾一致だと `5554` が `emulator-5554` に当たる)
            let id = sanitized(asked)
            let exact = files.filter { $0.stem == "ios-" + id || $0.stem == "android-" + id }
            // 丸ごと一致が無ければ他の機械のデバイス(`<id>_<機械>`)を見る。1件に決まるときだけ
            matches = exact.isEmpty
                ? files.filter { $0.stem.hasPrefix("ios-" + id + "_") || $0.stem.hasPrefix("android-" + id + "_") }
                : exact
        }
        guard matches.count == 1, let one = matches.first else { return .notFound(asked: asked, available: files) }
        return .chosen(one, others: files.filter { $0.url != one.url })
    }

    static func parse(_ text: String) -> (records: [Record], badLines: Int) {
        var records: [Record] = []
        var bad = 0
        let decoder = JSONDecoder()
        for line in text.split(whereSeparator: \.isNewline) where !line.allSatisfy(\.isWhitespace) {
            if let data = line.data(using: .utf8), let record = try? decoder.decode(Record.self, from: data) {
                records.append(record)
            } else {
                bad += 1
            }
        }
        return (records, bad)
    }

    /// 記録 → 下書きの材料。restartApp = launch(最初なら condition の launchApp()・以後は TODO restartApp)・
    /// 失敗は `failure`(failedStepsAsTodo が TODO にする)・step なしは unresolved の TODO
    static func entries(from records: [Record]) -> [InteractionLog.Entry] {
        records.map { record in
            let platform = record.platform
            // serve が restartApp の step を組むのは成功したときだけ(対象は撃った後に決まる)。失敗は下の step なしの失敗へ落ちる
            if let step = record.step, step.action == "restartApp", record.ok {
                return InteractionLog.Entry(step: nil, unresolved: nil, isLaunch: true, bundleID: step.text, platform: platform,
                                            summary: record.label, deviceKey: record.device)
            }
            guard let step = record.step else {
                // **失敗した step なしの行は unresolved にしない** —— 「セレクタが決まらなかった手」に数えられ、
                // 範囲の最初の launch より前の手扱いになって後の再起動が condition に写らない(失敗した再起動がこの形)
                if !record.ok {
                    var failed = InteractionLog.Entry(step: nil, unresolved: nil, platform: platform, summary: record.label,
                                                      deviceKey: record.device)
                    failed.todoNote = "TODO: this operation FAILED during the live operation (\(record.label): \(record.error ?? "unknown error"))"
                        + " — it is not written as a line; add the step back only if it is needed"
                    return failed
                }
                return InteractionLog.Entry(step: nil,
                                            unresolved: "\(record.label) — the live control recorded no DSL line for this operation",
                                            platform: platform, summary: record.label, deviceKey: record.device)
            }
            var entry = InteractionLog.Entry(step: step, unresolved: nil, bundleID: record.app, platform: platform,
                                             summary: record.label, deviceKey: record.device)
            if !record.ok { entry.failure = record.error ?? "failed" }
            return entry
        }
    }

    static func log(from records: [Record]) -> InteractionLog {
        var log = InteractionLog()
        log.targetFromLastAppWithoutLaunch = true
        log.failureOrigin = "the live operation"
        for entry in entries(from: records) { log.record(entry) }
        return log
    }
}

extension MCPServer {

    var liveOperationLogDirectory: URL? {
        if let override = liveOperationLogDirectoryOverride { return override }
        // **ツールのクローン(RepoRoot)ではなく受け手のパッケージ** —— 書き手は拡張の workspaceRoot(TestProjects/ のある作業フォルダ)で、
        // 外部構成ではクローンと別の場所。MCP の cwd はその作業フォルダ(Scripts/mcp-server.sh が cwd を変えない)
        guard let root = ScenarioHost.packageRoot() else { return nil }
        return LiveOperationLogSource.directoryComponents.reduce(root) { $0.appendingPathComponent($1) }
    }

    func draftFromLiveLog(_ args: [String: Any]) throws -> String {
        let asked = (args["device"] as? String).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .flatMap { $0.isEmpty ? nil : $0 }
        let noLog = "No live-control operation log found. Operate the device by hand in the VSCode monitor's live control first"
            + " (each operation becomes a row in its operation log); clearing the log there deletes it."
        guard let directory = liveOperationLogDirectory else { return noLog }
        let files = LiveOperationLogSource.files(in: directory)
        switch LiveOperationLogSource.pick(from: files, asked: asked) {
        case .none:
            return noLog
        case let .notFound(asked, available):
            return "No live-control operation log for device \"\(asked)\". Logged devices: "
                + available.map(\.displayKey).joined(separator: ", ") + " (use ios:<udid> / android:<serial>, with @<machine> for another machine's device)."
        case let .chosen(file, others):
            let text = (try? String(contentsOf: file.url, encoding: .utf8)) ?? ""
            let (records, badLines) = LiveOperationLogSource.parse(text)
            guard !records.isEmpty else {
                return "The live-control operation log \(file.url.lastPathComponent) has no readable rows"
                    + (badLines > 0 ? " (\(badLines) unreadable line(s) skipped)." : ".") + " " + noLog
            }
            var prefix = "Source: live-control operation log (the operations a person did by hand in the monitor), device "
                + (records.last?.device ?? file.displayKey) + ", \(records.count) row(s).\n"
            if !others.isEmpty {
                prefix += "Other logged devices (pick one with device:): " + others.map(\.displayKey).joined(separator: ", ") + ".\n"
            }
            if badLines > 0 {
                prefix += "⚠️ \(badLines) unreadable line(s) in the log file were skipped.\n"
            }
            var forwarded = args
            forwarded["device"] = nil
            return try renderDraft(args: forwarded, log: LiveOperationLogSource.log(from: records),
                                   generatedBy: LiveOperationLogSource.generatedBy, headerPrefix: prefix,
                                   defaultTitle: "from the live-control operation log (draft)")
        }
    }
}
