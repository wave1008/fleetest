// RemoteRunDispatcher+Collect.swift
// リモートの run の成果物回収(結果 JSON・レポート・JUnit・録画の削除・ホストの実測の保存)。本体は RemoteRunDispatcher.swift

import FTAndroid
import FTBridgeClient
import FTCore
import FTRemote
import Foundation

extension RemoteRunDispatcher {
    // MARK: - 5. 成果物回収

    /// 回収の失敗は run 全体の成否を変えない(実行結果は既に確定している。
    /// writeJUnitIfRequested と同じ規律)。ディスパッチ単位の reportDir だけを引く
    /// (--delete は付けない = リモートの reports/ 丸ごとは触らない。同じマシンで走る
    /// ローカル実行のレポート・録画と混ざらない)。
    /// **interrupted**: このディスパッチが自分から中断した(SIGINT/SIGTERM)かどうか。
    /// 中断は正常に閉じて0件なだけで「失敗」ではない(実測: 4機ファンアウトへの
    /// SIGTERM 中断でも「the run failed」と出ていた。reportsMissingNote の宣言参照)
    /// files = 今回転送されたファイルの reports/ からの相対パス(`--out-format=%n`。一部だけ転送できた回もその分)。
    /// complete = ランナーに取り残したレポートが無い(回収できた、または元が無い)
    func collectReports(project: TestProject, remoteReportDir: String, interrupted: Bool,
                                exitCode: Int32) -> (files: [String], complete: Bool) {
        log("==> collecting reports")
        let localReports = project.reportsDir
        try? FileManager.default.createDirectory(at: localReports, withIntermediateDirectories: true)
        let remoteReports = "\(host.sshTarget):\(remoteReportDir)/"
        // --safe-links の理由は RemoteArtifactCollection.rsyncArgs のコメント(回収は共有ディレクトリからの入力)
        // `-8` が無いと日本語のファイル名が `\#203…` で出て、転送の一覧が実在のファイルに一致しない(resultsRsyncArgs と同じ)
        let (collected, sourceMissing, output) = collectRsyncCapturingOutput(
            ["rsync", "-az", "--safe-links", "-8", "--out-format=%n"] + SSHOptions.rsyncRemoteShellArgs
                + [remoteReports, localReports.path + "/"],
            what: "reports", missingNote: Self.reportsMissingNote(interrupted: interrupted, exitCode: exitCode))
        return (output.split(whereSeparator: \.isNewline).map(String.init), collected || sourceMissing)
    }

    /// 回収した reports/ 直下の .md / .failure.json に残るリモートの隔離先パス(リモートの絶対パスで書かれた参照)を
    /// 回収先へ直す。stamp を含むファイルだけ書き換える。失敗は黙って飛ばす(run の成否は変えない)。
    /// **読むのは今回転送されたファイルだけ**(`transferred`。reports/ 全体を読み直すと手元に溜まった 1 万件超を回収のたびに読む)
    func relinkCollectedReportTexts(project: TestProject, stamp: String, transferred: [String]) {
        let dir = project.reportsDir
        var relinked = 0
        for name in transferred where !name.contains("/") && (name.hasSuffix(".md") || name.hasSuffix(".failure.json")) {
            let url = dir.appendingPathComponent(name)
            guard let text = try? String(contentsOf: url, encoding: .utf8) else { continue }
            let rewritten = RemoteReportLink.rewriteCollectedReportText(text, stamp: stamp, localReportsDir: dir.path)
            if rewritten != text, (try? rewritten.write(to: url, atomically: true, encoding: .utf8)) != nil { relinked += 1 }
        }
        if relinked > 0 { log("==> relinked paths inside \(relinked) collected report file(s)") }
    }

    /// 実績 JSON(run.json/scenarios/*.json/host-metrics.ndjson)と録画を含め results/ を
    /// 丸ごと回収する。失敗は warn のみ(run の成否は変えない。collectReports と同じ規律)。
    /// **戻り値 = この回収で実際に転送された scenario JSON の相対パス**(rsync
    /// `--out-format=%n` の出力から拾う。一部だけ転送できた回もその分は返す。何も転送されなかったときは空配列 ——
    /// `collectedScenarioTexts` はこの一覧しか読まないので、そのときは何も読めない)
    /// 転送された run.json・superseded の記録・events の記録の相対パスも併せて返す(どれも回収先へのパスの向け直しに使う)
    @discardableResult
    func collectArtifacts(project: TestProject, layout: RemoteLayout, stamp: String)
        -> (scenarioJSONs: [String], runJSONs: [String], supersededJSONs: [String], eventLogs: [String]) {
        let localResults = project.rootURL.appendingPathComponent("results")
        try? FileManager.default.createDirectory(at: localResults, withIntermediateDirectories: true)
        let localProjectsDir = project.rootURL.deletingLastPathComponent().path

        log("==> collecting recordings and run logs")
        // 引くのはこのディスパッチの run のフォルダだけ(印より新しいもの。理由は resultsRsyncArgs)
        let runDirs: [String]
        do {
            runDirs = RemoteArtifactCollection.parseRunDirs(try sshCapture(RemoteArtifactCollection.runDirsCommand(
                project: project.name, layout: layout, marker: layout.dispatchRunMarker(stamp: stamp))))
        } catch {
            log("warning: could not list the run directories on \(host.sshTarget) (\(describe(error)))"
                + " — recordings and run logs are left there (`fleetest remote clean` removes them later)")
            return ([], [], [], [])
        }
        guard !runDirs.isEmpty else {
            log("note: the remote produced no recordings or run logs")
            return ([], [], [], [])
        }
        let listFile = FileManager.default.temporaryDirectory
            .appendingPathComponent("fleetest-collect-\(stamp)-\(UUID().uuidString).txt")
        defer { try? FileManager.default.removeItem(at: listFile) }
        do {
            try (runDirs.joined(separator: "\n") + "\n").write(to: listFile, atomically: true, encoding: .utf8)
        } catch {
            log("warning: could not write the list of run directories to collect (\(describe(error)))")
            return ([], [], [], [])
        }
        let args = ["rsync"] + RemoteArtifactCollection.resultsRsyncArgs(
            project: project.name, layout: layout, sshTarget: host.sshTarget,
            localProjectsDir: localProjectsDir, runDirsListFile: listFile.path)
        let (collected, _, output) = collectRsyncCapturingOutput(
            args, what: "recordings and run logs",
            missingNote: "note: the remote produced no recordings or run logs")
        // **回収できたときだけ**リモートの録画を消す(RR-15.4:
        // 録画にはテスト資格情報の入力画面が写り込み、共有ランナーでは同じ UNIX アカウントの
        // 全員が読める)。回収に失敗したまま消すと唯一の証拠を失うので、失敗時は残す
        if collected { deleteRemoteRecordings(project: project, layout: layout, runDirs: runDirs) }
        // 一部だけ転送できた回も、転送できた分は読む(collectRsyncCapturingOutput が出力を返す)
        return (RemoteArtifactCollection.transferredScenarioJSONPaths(rsyncOutput: output),
                RemoteArtifactCollection.transferredRunJSONPaths(rsyncOutput: output),
                RemoteArtifactCollection.transferredSupersededJSONPaths(rsyncOutput: output),
                RemoteArtifactCollection.transferredEventLogPaths(rsyncOutput: output))
    }

    /// 回収した results の `reportPath` と記録(`eventLogPaths`)の中のパスを、回収先(ローカルの `TestProjects/<project>/reports/`)へ
    /// 向け直す。リモートは**ディスパッチ単位の隔離先**を記録しており、そこは回収後に消えるので、
    /// 直さないと**リモート実行の結果だけ results からレポートへ飛べない**(規則は
    /// `RemoteReportLink`)。`texts` は `collectedScenarioTexts` の結果を呼び出し側と共有したもの
    /// (同じ走査を2回行わない)。失敗は warn のみ(run の成否は変えない)
    func relinkCollectedReports(project: TestProject, stamp: String,
                                        texts: [(url: URL, text: String)], runJSONPaths: [String], eventLogPaths: [String]) {
        let reportsFromRepoRoot = "\(RemoteLayout.projectsDirName)/\(project.name)/reports"
        var relinked = 0
        for (url, text) in texts {
            // reportPath は手元の run と同じリポジトリルート基準の形へ。他の欄(可視性検証の `cropDump` 等)は絶対パスのまま回収先へ
            var rewrittenText = text
            if let recorded = Self.recordedField(in: text, key: "reportPath"),
               let rewritten = RemoteReportLink.rewrittenReportPath(
                recorded: recorded, stamp: stamp, projectReportsPathFromRepoRoot: reportsFromRepoRoot) {
                rewrittenText = text.replacingOccurrences(of: recorded, with: rewritten)
            }
            rewrittenText = RemoteReportLink.rewriteCollectedReportText(rewrittenText, stamp: stamp, localReportsDir: project.reportsDir.path)
            guard rewrittenText != text else { continue }
            if (try? rewrittenText.write(to: url, atomically: true, encoding: .utf8)) != nil { relinked += 1 }
        }
        // run の要約(run.json の `summaryPath`。DR-282)も隔離先を指すので同じ規則で向け直す。run.json は scenarios/ の1つ上
        // 転送された run.json も足す(記録が1本も無い run の要約は scenario JSON から引けない)
        let localResults = project.rootURL.appendingPathComponent("results")
        let runJSONs = Set(texts.map { $0.url.deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("run.json") }
                           + runJSONPaths.map { localResults.appendingPathComponent($0) })
        for url in runJSONs {
            guard let text = try? String(contentsOf: url, encoding: .utf8),
                  let recorded = Self.recordedField(in: text, key: "summaryPath"),
                  let rewritten = RemoteReportLink.rewrittenReportPath(
                    recorded: recorded, stamp: stamp,
                    projectReportsPathFromRepoRoot: reportsFromRepoRoot) else { continue }
            if (try? text.replacingOccurrences(of: recorded, with: rewritten)
                .write(to: url, atomically: true, encoding: .utf8)) != nil { relinked += 1 }
        }
        // `fleetest results log` が読む記録。手元の run の記録と同じく絶対パスで持つ
        for relative in eventLogPaths {
            let url = localResults.appendingPathComponent(relative)
            guard let text = try? String(contentsOf: url, encoding: .utf8) else { continue }
            let rewritten = RemoteReportLink.rewriteCollectedReportText(text, stamp: stamp, localReportsDir: project.reportsDir.path)
            if rewritten != text, (try? rewritten.write(to: url, atomically: true, encoding: .utf8)) != nil { relinked += 1 }
        }
        if relinked > 0 { log("==> relinked \(relinked) report path(s) to the collected copies") }
    }

    /// **今回の回収で転送された** scenario JSON だけを読む。
    /// 「当月+前月の runs ディレクトリを全件 String で読み `contains(stamp)`」という走査を
    /// `saveHostFacts`/`relinkCollectedReports` がそれぞれ独立に行うと、
    /// 手元の E2E-CMP 規模(46,945 ファイル)で1回23.6秒 × 2回 = ディスパッチごとに約50秒
    /// 手元レーンを遊ばせる。`transferredScenarioPaths` は `collectArtifacts` が
    /// rsync `--out-format=%n` から拾った一覧(このディスパッチで新規に転送されたファイルだけ)
    /// なので、件数は「今回走った本数」程度で済む。**中身が stamp を含むかは見ない**(転送の対象はこのディスパッチの印より
    /// 新しい run のフォルダだけ = 一覧で足りる。stamp はレポートのパスにしか現れないので、reportPath の無い記録
    /// = 打ち切り・異常終了・beforeAll の失敗で走らせなかった分・earlierTestFailed を落とし、`--failed` が拾わなかった)。
    /// 呼び出し側は結果を1回だけ作り、saveHostFacts/relinkCollectedReports/writeLastResults へ渡す
    // internal(not private): RemoteDispatcherScenarioTextsTests exercises this directly with a
    // fake results/ tree to prove the "only the transferred paths" scoping
    func collectedScenarioTexts(
        project: TestProject, transferredScenarioPaths: [String]
    ) -> [(url: URL, text: String)] {
        let localResults = project.rootURL.appendingPathComponent("results")
        var results: [(URL, String)] = []
        for relative in transferredScenarioPaths {
            let url = localResults.appendingPathComponent(relative)
            guard let text = try? String(contentsOf: url, encoding: .utf8) else { continue }
            results.append((url, text))
        }
        return results
    }

    /// scenario JSON の `"<key>": "…"` の値だけを取り出す(JSON を再エンコードすると
    /// 鍵の順序や表現が変わり、他のツールが読む記録を無用に書き換えるため文字列置換にする)
    // internal(not private): tested directly (RemoteDispatcherScenarioTextsTests)
    static func recordedField(in json: String, key: String) -> String? {
        guard let keyRange = json.range(of: "\"\(key)\"") else { return nil }
        let rest = json[keyRange.upperBound...]
        guard let open = rest.range(of: "\""), let close = rest[open.upperBound...].range(of: "\"") else {
            return nil
        }
        return String(rest[open.upperBound..<close.lowerBound])
    }

    /// FleetSplit の機械別見積り(ディスパッチ固定費・実績のホスト解決・RR-8 の事前係数)の供給源として、
    /// このディスパッチが分かったホストの事実をキャッシュする。**鍵は ssh 宛先(ホスト名/IP)**で、
    /// ローカルエイリアスは使わない(RemoteHostFactsStore.fileKey)。host はプローブでなく
    /// 回収済みレコードから採る —— プローブの推測は FT_MACHINE 上書きやホスト名変化とズレるが、
    /// レコードの値は実績照合そのものに使われている正だから。**CPU 情報(processorModel/coreCount)は
    /// これと逆にプローブ由来**(machdep.cpu.brand_string/hw.ncpu はレコードに乗らない)。
    /// いずれも今回採れなかった項目は既存の facts の値を保持する(上書きで消さない)。
    /// concurrentDevices はレコードの "worker" の相異なる値の個数(この stamp のぶんだけ)。
    /// hostLabel が無い構築箇所(旧経路)では何もしない。失敗は黙って握る(advisory キャッシュ。
    /// run の成否・ログを汚さない)
    /// **接続のたび**にハードウェア UUID を採ってキャッシュへ書く(ユーザー決定)。
    /// ここが唯一の書き手で、**run の最後(saveHostFacts)ではなく接続直後**に置く ——
    /// ロックも取れずに落ちた run でも控えが残り、「この host は前回と別の Mac を指している」を
    /// run の頭で言える。触るのは UUID 欄だけ(他の欄は既存値のまま)。
    /// 判定は `RemoteHardwareUUIDChange` の1箇所・**run は止めない**
    /// 戻り値は控えた値(= 順序の鍵。読めなければ nil)
    @discardableResult
    func cacheHardwareUUID(project: TestProject, session: RemoteSessionInfo?) -> String? {
        let dir = RemoteHostFactsStore.dir(project: project)
        let key = host.sshTarget
        let existing = RemoteHostFactsStore.load(dir: dir, host: key)
        let outcome = RemoteHardwareUUIDChange.resolve(
            cached: existing?.hardwareUUID, observed: session?.hardwareUUID, host: key)
        if let warning = outcome.warning { log(warning) }
        // 値が動いていなければ書かない(毎ディスパッチ updatedAt だけを書き換えない)
        guard outcome.stored != existing?.hardwareUUID else { return outcome.stored }
        let stamp = ISO8601DateFormatter().string(from: Date())
        var facts = existing ?? RemoteHostFacts(updatedAt: stamp)
        facts.hardwareUUID = outcome.stored
        facts.updatedAt = stamp
        RemoteHostFactsStore.save(facts, dir: dir, host: key)
        return outcome.stored
    }

    func saveHostFacts(project: TestProject, overheadSeconds: Double,
                               session: RemoteSessionInfo?, texts: [(url: URL, text: String)]) {
        let dir = RemoteHostFactsStore.dir(project: project)
        let key = host.sshTarget
        let existing = RemoteHostFactsStore.load(dir: dir, host: key)
        let recorded = recordedMachine(texts: texts) ?? existing?.host
        let concurrentDevices = recordedConcurrentDevices(texts: texts) ?? existing?.concurrentDevices
        let facts = RemoteHostFacts(
            host: recorded,
            // 表示用のエイリアス(鍵ではない。RemoteHostFacts.machineAlias の宣言参照)
            machineAlias: hostLabel ?? existing?.machineAlias,
            // 書き手は接続直後の cacheHardwareUUID だけ(ここは読み直した値を持ち越す)
            hardwareUUID: existing?.hardwareUUID,
            dispatchOverheadSeconds: overheadSeconds,
            processorModel: session?.processorModel ?? existing?.processorModel,
            coreCount: session?.coreCount ?? existing?.coreCount,
            concurrentDevices: concurrentDevices,
            updatedAt: ISO8601DateFormatter().string(from: Date()))
        RemoteHostFactsStore.save(facts, dir: dir, host: key)
    }

    private func recordedMachine(texts: [(url: URL, text: String)]) -> String? {
        for (_, text) in texts {
            if let host = Self.recordedField(in: text, key: "host") { return host }
        }
        return nil
    }

    /// この stamp の回収済みレコードに乗っている "worker" の相異なる**デバイス**の個数
    /// (worker label はブリッジのポートを含み回復で変わるので RunWorker.laneKey でデバイスに寄せる。
    /// 0 = 何も取れなかった = 呼び出し側で既存値を保持させる)
    private func recordedConcurrentDevices(texts: [(url: URL, text: String)]) -> Int? {
        var workers = Set<String>()
        for (_, text) in texts {
            if let worker = Self.recordedField(in: text, key: "worker") {
                workers.insert(RunWorker.laneKey(fromLabel: worker))
            }
        }
        return workers.isEmpty ? nil : workers.count
    }

    /// リモートで走ったシナリオの `--failed` 記録を手元へ書く。リモート機の
    /// `ScenarioHost.run()` はリモート機自身の `.fleetest/last-results/` へ書くだけなので、
    /// 手元は何も記録されず `--failed` がリモートで落ちた分を拾えなかった
    /// )。回収済み scenario JSON の
    /// `scenarioID`/`passed`/`profile`(profile は `RunRecorder` が既に書いている実効プロファイル名。
    /// profile-less な run では欄自体が無い = nil → `LastResultsStore.noProfileKey` へ畳まれる)
    /// から直接書く。**同じ stamp に複数シナリオが乗る(broadcast 含む)のは後勝ちでよい** ——
    /// LastResultsStore はローカル実行でも「直近の1件」の記録
    // internal(not private): tested directly (RemoteDispatcherScenarioTextsTests)
    /// 自己修復の修正提案を**手元の**シナリオへ書き戻す(ランナー機の子は `FT_DISPATCHED_RUN` で書かない)。
    /// 記録の `file` はランナー機のパスなので `HealWriteBack.plan` が手元へ読み替える
    func writeBackHealedSelectors(texts: [(url: URL, text: String)], project: TestProject) {
        let decoder = JSONDecoder()
        let records = texts.compactMap { try? decoder.decode(ScenarioRunRecord.self, from: Data($0.text.utf8)) }
        HealSourceWriteBack.run(records: records, project: project) { log($0) }
    }

    func writeLastResults(texts: [(url: URL, text: String)], project: TestProject) {
        // 回収した記録に現れたバリアントを、ID の記録の集約の母集団にする(リモート機の run.json は読まない)
        let declared = Array(Set(texts.compactMap { Self.recordedField(in: $0.text, key: "variant") })).sorted()
        for (_, text) in texts {
            guard let scenarioID = Self.recordedField(in: text, key: "scenarioID"),
                  let passed = Self.recordedBoolField(in: text, key: "passed") else { continue }
            // 意図された対象外(notApplicable)は合成の passed:false を持つが「失敗」ではない
            // (ローカルの RunRecorder.recordSkipped と同じ判定 = ScenarioSkipKind.countsAsFailedLastTime)
            if let raw = Self.recordedField(in: text, key: "skipKind"),
               let kind = ScenarioSkipKind(rawValue: raw), !kind.countsAsFailedLastTime { continue }
            LastResultsStore.record(
                project: project,
                unit: ScenarioUnitKey(id: scenarioID, variant: Self.recordedField(in: text, key: "variant")),
                passed: passed, profile: Self.recordedField(in: text, key: "profile"),
                runID: Self.recordedField(in: text, key: "runID"), declaredVariants: declared)
        }
    }

    /// reports が1件も回収できなかったときの注記(純粋関数)。**中断(こちらから
    /// SIGINT/SIGTERM で止めた)と本当の失敗(何も書く前に落ちた)を混同しない** —— 中断は
    /// 正常に閉じて0件なだけで「失敗」ではない
    // internal(not private): tested directly (RemoteDispatcherScenarioTextsTests)
    /// **ssh 自身の失敗(255)も「失敗」と言わない** —— 接続前のタイムアウト(banner exchange)でも 255 になり、
    /// その回は run が始まったかどうかすら分からない(負荷テストで飽和した M1Max で実測)
    static func reportsMissingNote(interrupted: Bool, exitCode: Int32) -> String {
        if interrupted {
            return "note: the remote produced no reports (the run was interrupted before writing any)"
        }
        if exitCode == sshConnectionFailureStatus {
            return "note: the remote produced no reports (ssh exited 255, so whether the run started at all is unknown)"
        }
        // **exit 0 は失敗と言わない**: 終わり際にシナリオ単位で手伝いに入った子は、取る前に他のマシンが全部取り終えると
        // 1本も回さずに 0 で抜ける(10/27 の回帰: M1Max の E2EY-CMP xcuitest が test time "-"・exit 0 なのに「failed」と出た)
        // 言えるのは「0 で抜けた・レポートが無い」まで(回したが取りこぼした形と区別できない)
        if exitCode == 0 {
            return "note: the remote produced no reports (it exited 0)"
        }
        return "note: the remote produced no reports (the run failed before writing any)"
    }

    /// ssh が自身の失敗(接続できない・途中で切れた)に返す終了コード(ssh(1) の規約。リモートのコマンドの
    /// 終了コードはそのまま返る)。ロックの取得・セットアップの経路も同じ値で到達不能を判定している
    static let sshConnectionFailureStatus: Int32 = 255

    /// run の終わりの1行。255 は ssh 自身の失敗なので、向こうの run が「終わった」とは言わない。
    /// **中断(こちらが SIGINT/SIGTERM を受けて止めた)を先に見る**(reportsMissingNote と同じ順) ——
    /// 中断でも ssh は 255 で返り、「接続が切れた」と環境のせいにしていた(負荷テストの SIGTERM の注入で実測)
    /// `remoteEndUnconfirmed`: 止めた回にランナー側の終わりを確かめられなかった(`awaitRemoteRunEnd` が `.kept`)。
    /// そのときは「止めた」と言わない —— 根拠は手元が信号を受けたことだけで、ランナー側は台の用意の途中なら
    /// ブリッジの起動が終わるまで止まらない(親なしのまま残り、ロックを持ち続けた実例)
    static func finishedLine(exitCode: Int32, interrupted: Bool, remoteEndUnconfirmed: Bool = false) -> String {
        if interrupted, remoteEndUnconfirmed {
            return "==> this run received SIGINT/SIGTERM and closed the connection (exit \(exitCode)); the remote run's end "
                + "was not confirmed, so it may still be running there — the next dispatch to that machine waits for it"
        }
        if interrupted {
            return "==> remote run stopped (this run received SIGINT/SIGTERM and stopped it; exit \(exitCode))"
        }
        return exitCode == sshConnectionFailureStatus
            ? "==> ssh exited 255 (the connection failed or dropped) — the remote run's own result is unknown"
            : "==> remote run finished (exit \(exitCode))"
    }

    /// scenario JSON の `"<key>": true|false` の値を取り出す(`recordedField` は引用符付きの
    /// 文字列専用なので、Bool の `passed` はこちらで読む)
    // internal(not private): tested directly (RemoteDispatcherScenarioTextsTests)
    static func recordedBoolField(in json: String, key: String) -> Bool? {
        guard let keyRange = json.range(of: "\"\(key)\"") else { return nil }
        let rest = json[keyRange.upperBound...]
        guard let colon = rest.firstIndex(of: ":") else { return nil }
        let afterColon = rest[rest.index(after: colon)...].drop(while: { $0 == " " })
        if afterColon.hasPrefix("true") { return true }
        if afterColon.hasPrefix("false") { return false }
        return nil
    }

    /// 回収の rsync。**転送元不在(= run が成果物を作る前に落ちた)は警告にしない** ——
    /// 本当の失敗理由の下にノイズを積まないため(RemoteArtifactCollection.isMissingSourceFailure)。
    /// stderr を見る必要があるので継承ではなく捕捉する(回収は少量で進行表示が要らない)
    /// 戻り値の ok = 転送が成功したか(**回収できていない物を消さない**ための判定に使う。
    /// 転送元不在は「消す物も無い」なので成功と同じ扱いでよいが、区別できるよう false を返す)。
    /// output = rsync の出力(`--out-format=%n` を付けた呼び出しから転送済みファイル一覧を得るため)
    private func collectRsyncCapturingOutput(
        _ args: [String], what: String, missingNote: String
    ) -> (ok: Bool, sourceMissing: Bool, output: String) {
        guard let result = try? Shell.run(args) else {
            log("warning: failed to collect \(what) from the remote (could not run rsync)")
            return (false, false, "")
        }
        guard result.status != 0 else { return (true, false, result.output) }
        if RemoteArtifactCollection.isMissingSourceFailure(status: result.status, stderr: result.tail) {
            log(missingNote)
            return (false, true, "")
        }
        log("warning: failed to collect \(what) from the remote (rsync exited with \(result.status))\n\(result.tail)")
        // **出力は捨てない** —— 一部だけ転送(23/24 等)でも、`--out-format=%n` の行は実際に転送できた
        // ファイルだけなので、その分の後処理(relink・facts・`--failed` の記録)は進められる
        return (false, false, result.output)
    }

    /// 回収済みの録画をランナーから消す。実績 JSON(run.json / scenarios/*.json)は**消さない** ——
    /// LPT がリモートの実績を見るのはランナー側のファイルではなく回収した手元のものだが、
    /// 向こうの results をまるごと消すと `remote clean` の保持ポリシーと二重管理になる。
    /// 失敗は warn のみ(run の成否を変えない)
    private func deleteRemoteRecordings(project: TestProject, layout: RemoteLayout, runDirs: [String]) {
        do {
            _ = try sshCapture(RemoteArtifactCollection.deleteRecordingsCommand(
                project: project.name, layout: layout, runDirs: runDirs))
        } catch {
            log("warning: failed to delete the collected recordings on \(host.sshTarget)"
                + " (\(error.localizedDescription)) — `fleetest remote clean` removes them later")
        }
    }

    func collectJUnit(remotePath: String, localPath: String, layout: RemoteLayout,
                              stamp: String, project: String, localRoot: String) {
        guard let xml = try? sshCapture("cat \(RemoteShell.quote(remotePath))"), !xml.isEmpty else {
            log("warning: failed to collect the remote JUnit report (\(remotePath))")
            return
        }
        // **ディスパッチ単位の隔離先 → 回収先(reports/)を先に当ててから** workDir → localRoot を
        // 当てる。順序を逆にする(workDir 置換だけ)と、隔離先(回収後にリモートで削除される)
        // を指す**手元に存在しないパス**が JUnit の report 属性に残る
        let reportsRedirected = RemoteReportLink.rewriteDispatchReportPaths(
            xml, stamp: stamp, project: project)
        // **写す先は workDir**(base ではない)。base のまま置換すると `users/<issuer>/work` が
        // 残って手元に存在しないパスができる(実害。RR-18.6 の発行者ネームスペースを
        // 足したときに追随し損ねていた)
        let rewritten = RemotePathRewrite.rewrite(
            reportsRedirected, remoteRoot: layout.workDir, localRoot: localRoot)
        let url = URL(fileURLWithPath: localPath)
        do {
            try FileManager.default.createDirectory(
                at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try rewritten.write(to: url, atomically: true, encoding: .utf8)
            log("📄 JUnit report: \(localPath)")
        } catch {
            log("warning: failed to write the JUnit report: \(localPath) (\(error.localizedDescription))")
        }
    }

    /// ディスパッチ単位ディレクトリを消してよいか。回収できなかったレポートの唯一の控えと、
    /// まだ走っているかもしれない run の書き先は残す
    static func shouldRemoveDispatchDir(reportsComplete: Bool, lockDisposition: LockDisposition) -> Bool {
        reportsComplete && lockDisposition != .kept
    }

    /// ディスパッチ単位ディレクトリ(reports/junit の親)をリモートから削除する。
    /// 失敗は run の成否を変えない(warn のみ。同じ規律を上の回収群と共有)
    func cleanupDispatchDir(layout: RemoteLayout, stamp: String) {
        let dispatchDir = layout.workDir + "/.fleetest/dispatch/\(stamp)"
        do {
            _ = try sshCapture("rm -rf \(RemoteShell.quote(dispatchDir))")
        } catch {
            log("warning: failed to remove the remote dispatch directory: \(dispatchDir)")
        }
    }
}
