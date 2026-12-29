// FleetRunner.swift
// `fleetest run --fleet <name>`(RR-13「フリート実行」)。
// 各エントリを、この fleetest バイナリ自身の子プロセスとして並行に起動する
// ("local" → `fleetest run --profile <p> …` / それ以外 → `fleetest run --runner <h> --profile <p> …`)。
// **子プロセス方式にする理由**: ローカル実行の出力は ProfileRunner 等の深い階層から直接
// stdout へ書かれており、プロセス内蔵の hook では行ごとに `[<host>] ` を前置できない
// (リモート側も RemoteRunDispatcher が stdout へ直接書く。同じ理由)。プロセス境界で捕まえれば
// local/remote を同じ仕組みで prefix できる。同一ホストへの二重ディスパッチ防止(dispatch.lock)の
// 取得そのものは子が通る RemoteRunDispatcher.acquireDispatchLock のまま ―― フリート専用の
// ロック処理を重複して持たない。**取る順序だけ**を親が決める(DispatchPrelock。子が並列に
// 取りに行くと、2つの run が互いに相手の機械を待つ循環を作れる)。

import ArgumentParser
import FTCore
import FTRemote
import Foundation

struct FleetEntryOutcome: Sendable {
    let host: String
    let profile: String
    let exitCode: Int32
    let duration: TimeInterval
}

enum FleetRunner {

    /// `--fleet` は各エントリが別の run(別のプロファイル)で、親がシナリオの一覧を持たないため、run メモ(DR-208)を
    /// マシンをまたいで1つにはしない。run メモを使うかどうかは見えないので、エントリが2つ以上なら常に1行出す
    static let runMemoPerMachineNotice = "ℹ️ writeRunMemo values are shared per machine in a --fleet run, not across machines"

    /// 「マシン有効」が off の機械のエントリを外す(純粋関数)。host は登録名か "local" で書く契約
    /// (FleetProfile.validate)なので、`MachineDispatch.normalize` で畳んで表示名と突き合わせる
    static func excludingDisabledMachines(
        _ fleet: FleetProfileDocument, disabled: Set<String>
    ) -> (fleet: FleetProfileDocument, skipped: [String]) {
        var skipped: [String] = []
        let kept = fleet.runs.filter { entry in
            let label = DeviceMachineGrouping.display(MachineDispatch.normalize(entry.host))
            guard disabled.contains(label) else { return true }
            if !skipped.contains(label) { skipped.append(label) }
            return false
        }
        return (FleetProfileDocument(runs: kept), skipped)
    }

    /// プロジェクトのシナリオのソースに `@RunHooks` の宣言があるか(`RunWideHookPlan.sourceDeclaresRunHooks`)。
    /// `_disabled/` はビルドされない(Package.swift の exclude)ので見ない = 退避しただけのクラスで --fleet を断らない
    static func declaresRunHooks(project: TestProject) -> Bool {
        RunWideHookPlan.anyScenarioSource(in: project, where: RunWideHookPlan.sourceDeclaresRunHooks)
    }

    /// 全エントリを並行起動し、1画面の集計を出す。戻り値 = FleetProfile.aggregateExitCode
    static func run(
        project: TestProject, fleetName: String, fleet: FleetProfileDocument,
        scenarios: [String], folders: [String],
        setOverrides: [String: RunProfileSetValue] = [:], noLPT: Bool, lptHistoryRuns: Int?,
        performanceMode: Bool,
        forceLock: Bool, waitLock: Int?, remoteDir: String?, remoteTimeout: Int?,
        split: Bool, quiet: Bool, junit: String?
    ) async throws -> Int32 {
        try preflightFolders(folders, project: project, fleetName: fleetName)
        // `@RunHooks`(beforeRun / afterRun)のあるプロジェクトは開始時に断る(RR-8.4)。--fleet の親は一覧を作らない(plain は
        // ビルドもしない)ので、ビルドせずにシナリオのソースを走査して見る
        if declaresRunHooks(project: project) { throw ValidationError(RunWideHookPlan.fleetRefusal) }

        // --junit: 各エントリの子プロセスへ一時パスの --junit を渡し、全エントリ終了後に
        // FTCore.JUnitMerge で1本へ結合する(RR-8)。--split でも同じ
        // 仕組みを使うため一時ディレクトリの生成・削除はここで一度だけ行う
        // --split は --junit が無くても作る(飛ばした本数を集計に出すために子の JUnit を読む = splitResultCell)
        let junitTempDir = try makeJUnitTempDir(requested: junit, always: split)
        defer { if let junitTempDir { try? FileManager.default.removeItem(at: junitTempDir) } }

        // 自己修復の書き戻しは全エントリが終わってから親が1回だけ(HealSourceWriteBack.Collection)
        let healCollection = HealSourceWriteBack.Collection()

        // --split は別経路(FleetSplit.swift の項参照)。ロックの前段(チケット・ビルド前の手元ロック・中断)は
        // ほかのマシンをまたぐ経路と同じ MachineFanoutFrontHalf
        if split {
            return try await runSplit(
                project: project, fleetName: fleetName, fleet: fleet,
                scenarios: scenarios, folders: folders,
                setOverrides: setOverrides, noLPT: noLPT, lptHistoryRuns: lptHistoryRuns,
                performanceMode: performanceMode,
                forceLock: forceLock, waitLock: waitLock, remoteDir: remoteDir, remoteTimeout: remoteTimeout,
                quiet: quiet, junit: junit, junitTempDir: junitTempDir,
                healCollection: healCollection)
        }

        // dispatch.lock の待機チケットは**この run で1回だけ**採り、全エントリの子へ同じ値を配る
        // (DispatchTicketIssuer の宣言。機械ごとに採り直すと、機械 A と機械 B で前後関係が
        // 食い違って互いに相手を待つ)。**プロセス環境へも書く** —— 親の本取得は環境のチケットを読む
        // **--fleet に runGroup は無い**(エントリごとに別の run。束ね鍵を持たない)ので pid で区別する
        let ticket = DispatchTicketIssuer.issue(runGroup: nil)
        setenv(DispatchTicket.environmentKey, ticket.environmentValue, 1)

        let binary = selfBinaryPath()
        log("==> fleet \"\(fleetName)\": launching \(fleet.runs.count) entr"
            + "\(fleet.runs.count == 1 ? "y" : "ies") in parallel")
        if fleet.runs.count > 1 { log(runMemoPerMachineNotice) }

        // **親が機械の全順序どおりに1台ずつ取り切ってから子を起こす**(DispatchPrelock)
        let prelock = DispatchPrelock(actions: DispatchPrelock.live(
            project: project, remoteDir: remoteDir, forceLock: forceLock,
            // 機械ごとに `--wait-lock` を払い直さない(期限は1つ = WaitLockDeadline。ほかのマシンをまたぐ経路と同じ)
            waitLockProvider: { [deadline = WaitLockDeadline(limitSeconds: waitLock)] in deadline.remaining() },
            runGroup: nil, mode: .cliRun, log: { FleetRunner.log($0) }))
        defer { prelock.releaseAll() }
        // false = 中断済みで握った分は外し終えている。子を1つも起こさずに抜ける(DeviceMachineRunner と同じ)
        guard prelock.acquireInOrder(machines: DispatchPrelock.machinesToLock(fleet.runs.map(\.host))) else {
            throw DeviceMachineRunner.interruptedBeforeAnySubRun  // 何が起きたかの1行は DispatchPrelock が出す
        }
        // 子タスクへ渡すのは値のコピー(prelock 自身を @Sendable な closure へ持ち込まない)
        let lockMarkers = prelock.markers

        let outcomes = await withTaskGroup(of: (Int, FleetEntryOutcome).self) { group in
            for (index, entry) in fleet.runs.enumerated() {
                group.addTask {
                    let args = buildArgs(
                        project: project.name, host: entry.host, profile: entry.profile, fleetEntry: true,
                        scenarios: scenarios, folders: folders,
                        setOverrides: setOverrides, noLPT: noLPT, lptHistoryRuns: lptHistoryRuns,
                        performanceMode: performanceMode, forceLock: forceLock,
                        remoteDir: remoteDir, remoteTimeout: remoteTimeout,
                        quiet: quiet,
                        junitPath: entryJUnitPath(tempDir: junitTempDir, index: index))
                    let start = Date()
                    let exitCode = await runEntry(binary: binary, args: args,
                                                  hostLabel: entry.host, ticket: ticket,
                                                  lockMarker: lockMarkers[entry.host],
                                                  healCollection: healCollection)
                    return (index, FleetEntryOutcome(
                        host: entry.host, profile: entry.profile, exitCode: exitCode,
                        duration: Date().timeIntervalSince(start)))
                }
            }
            var collected: [Int: FleetEntryOutcome] = [:]
            for await (index, outcome) in group {
                collected[index] = outcome
                prelock.release(afterChildOf: outcome.host, exitCode: outcome.exitCode)
            }
            return fleet.runs.indices.compactMap { collected[$0] }
        }

        printSummary(fleetName: fleetName, outcomes: outcomes)
        healCollection.finish(project: project) { log($0) }
        if let junit, let junitTempDir {
            mergeAndWriteJUnit(junit: junit, project: project.name, tempDir: junitTempDir,
                                entries: fleet.runs.enumerated().map { (host: $0.element.host, index: $0.offset) },
                                beforeRunFailures: [])  // --fleet は @RunHooks を断る(RunWideHookPlan.fleetRefusal)
        }
        return fleetExitCode(outcomes)
    }

    // MARK: - split(RR-8)

    /// **実績が無いシナリオの見積り**: このプロジェクトの既知シナリオの中央値を使う。
    /// プロジェクトごとに実行速度が大きく違うため、固定の秒数は使わない
    /// (`RemoteTimeout.seconds` の perScenario=600s はタイムアウトの悲観上限で、ここでの
    /// 「典型的な1本」の見積りとは文脈が違う定数なので流用しない)。
    ///
    /// **1件も実績が無い**(プロジェクト初回 run)ときは全シナリオが同じ重みになり、LPT は
    /// **本数での均等割り**に退化する。このとき重みの絶対値は割り当てに影響しない
    /// (全員が同じ値なら順序も選択も変わらない)ので、**根拠のある数を選ぶ問題自体が消える**。
    /// 1.0 は「重み1つぶん」という意味であって秒数ではない —— 表示する推定所要が
    /// 実時間に見えないよう、`printAssignment` は実績ゼロのとき推定を出さない。
    /// `FleetSplitTests.testAllUnknownDurationsSplitByCountRegardlessOfWeight` が
    /// 「値を変えても割り当てが変わらない」ことを固定する
    static let unknownDurationUnitWeight = 1.0

    /// `--split`: シナリオ一覧をローカルで解決 → LPT で各エントリへ割り当て → 確定した
    /// --scenario を渡して子プロセスを起動する。空バケツのエントリはディスパッチしない
    private static func runSplit(
        project: TestProject, fleetName: String, fleet: FleetProfileDocument,
        scenarios: [String], folders: [String],
        setOverrides: [String: RunProfileSetValue] = [:], noLPT: Bool, lptHistoryRuns: Int?,
        performanceMode: Bool,
        forceLock: Bool, waitLock: Int?, remoteDir: String?, remoteTimeout: Int?,
        quiet: Bool, junit: String?, junitTempDir: URL?,
        healCollection: HealSourceWriteBack.Collection
    ) async throws -> Int32 {
        // ロックを取るのは**実際にディスパッチするエントリだけ**(0本割当のエントリの機械を
        // 握ると、走らせもしない run が他人のディスパッチを止める)
        guard let (held, planned) = try MachineFanoutFrontHalf.run(
            settings: .init(
                mode: .cliRun, remoteDir: remoteDir, forceLock: forceLock, waitLock: waitLock,
                setOverrides: setOverrides, log: { FleetRunner.log($0) },
                emitLocalLockWaiting: nil, emitLocalDevicesWaiting: nil),
            build: { parentInterrupt -> (built: SplitPlan, plan: MachineFanoutFrontHalf.Plan)? in
                let planned = try parentInterrupt.stage("the scenario build", log: { FleetRunner.log($0) }) {
                    try planSplit(
                        project: project, fleetName: fleetName, fleet: fleet, scenarios: scenarios,
                        folders: folders, setOverrides: setOverrides, lptHistoryRuns: lptHistoryRuns)
                }
                guard !planned.active.isEmpty else { return nil }
                return (planned, .init(leaseChecks: [], machines: planned.active.map { $0.1.host },
                                       prelockProject: project))
            }) else { return 0 }
        defer { held.close() }
        let (active, buckets) = planned
        let ticket = held.ticket
        let prelock = held.prelock
        let lockMarkers = held.lockMarkers

        let binary = selfBinaryPath()
        log("==> fleet \"\(fleetName)\" --split: dispatching \(active.count) of \(fleet.runs.count) entr"
            + "\(fleet.runs.count == 1 ? "y" : "ies") in parallel")
        if active.count > 1 { log(runMemoPerMachineNotice) }
        try held.exitIfInterruptedBeforeLaunch(log: { FleetRunner.log($0) })
        let hidesTempJUnitLine: (@Sendable (String) -> Bool)? = junit == nil ? { @Sendable in isJUnitPathNotice($0) } : nil

        let outcomes = await withTaskGroup(of: (Int, FleetEntryOutcome).self) { group in
            for (index, entry, ids) in active {
                group.addTask {
                    let args = buildArgs(
                        project: project.name, host: entry.host, profile: entry.profile, fleetEntry: true,
                        scenarios: ids.map(\.description), folders: [],
                        setOverrides: setOverrides, noLPT: noLPT, lptHistoryRuns: lptHistoryRuns,
                        performanceMode: performanceMode, forceLock: forceLock,
                        remoteDir: remoteDir, remoteTimeout: remoteTimeout,
                        quiet: quiet,
                        junitPath: entryJUnitPath(tempDir: junitTempDir, index: index))
                    let start = Date()
                    let exitCode = await runEntry(binary: binary, args: args,
                                                  hostLabel: entry.host, ticket: ticket,
                                                  lockMarker: lockMarkers[entry.host],
                                                  healCollection: healCollection,
                                                  lineInterceptor: hidesTempJUnitLine)
                    return (index, FleetEntryOutcome(
                        host: entry.host, profile: entry.profile, exitCode: exitCode,
                        duration: Date().timeIntervalSince(start)))
                }
            }
            var collected: [Int: FleetEntryOutcome] = [:]
            for await (index, outcome) in group {
                collected[index] = outcome
                prelock.release(afterChildOf: outcome.host, exitCode: outcome.exitCode)
            }
            return active.map { collected[$0.0]! }
        }

        let skippedByHost = Dictionary(uniqueKeysWithValues: active.map { index, entry, _ in
            (entry.host, entryJUnitPath(tempDir: junitTempDir, index: index)
                .flatMap { try? String(contentsOfFile: $0, encoding: .utf8) }
                .flatMap { JUnitMerge.skippedCount(inXML: $0, host: entry.host) })
        })
        printSplitSummary(fleetName: fleetName, fleet: fleet, outcomes: outcomes, buckets: buckets,
                          skippedByHost: skippedByHost)
        healCollection.finish(project: project) { log($0) }
        // active だけを対象にする(0本割当で見送ったエントリは --junit を渡していないので
        // 「出力が無い」合成失敗の対象に含めない)
        if let junit, let junitTempDir {
            mergeAndWriteJUnit(junit: junit, project: project.name, tempDir: junitTempDir,
                                entries: active.map { (host: $0.1.host, index: $0.0) },
                                beforeRunFailures: [])  // --fleet は @RunHooks を断る(RunWideHookPlan.fleetRefusal)
        }
        return fleetExitCode(outcomes)
    }

    private typealias SplitPlan = (active: [(Int, FleetRunEntry, [ScenarioUnitKey])], buckets: [FleetSplit.Bucket])

    /// `--split` の配分(手元のロックを握っている間に走る = ビルドの直列化)。active が空 = 走らせるものが無い
    private static func planSplit(
        project: TestProject, fleetName: String, fleet: FleetProfileDocument,
        scenarios: [String], folders: [String], setOverrides: [String: RunProfileSetValue],
        lptHistoryRuns: Int?
    ) throws -> SplitPlan {
        log("==> fleet \"\(fleetName)\" --split: building \(project.name) locally to resolve"
            + " the scenario list (plain --fleet skips this build)")
        try ScenarioHost.build(project: project, log: { log($0) })
        let all = try ScenarioHost.list(project: project)
        guard !all.isEmpty else {
            throw ValidationError(
                "no scenarios (add a @TestClass under TestProjects/\(project.name)/scenarios/)")
        }
        let resolution = try ScenarioSelection.resolveReportingCollapsed(scenarios, from: all)
        if let notice = ScenarioSelection.collapsedNotice(resolution.collapsed) { log(notice) }
        var selected = resolution.selected
        if !folders.isEmpty {
            selected = try RunScenarios.filterByFolders(selected, folders: folders,
                                                         scenariosDir: project.scenariosDir)
        }
        guard !selected.isEmpty else {
            throw ValidationError("--split has 0 scenarios to distribute after filtering"
                + " (RR-8)")
        }

        if let message = ClassPlacementRules.selectionError(selected: selected, all: all) {
            throw ValidationError(message)
        }
        let entryDevices = try fleet.runs.map {
            try FleetEntryDevices.resolve($0, project: project, overrides: setOverrides)
        }
        let entryPlatforms = entryDevices.map(\.platforms)
        if let message = ClassPlacementRules.singleMachineCoverageError(
            selected, defaultPlatform: entryPlatforms.contains(where: { $0.contains("ios") }) ? "ios" : "android",
            entries: zip(fleet.runs, entryPlatforms).map { (label: $0.host, platforms: $1) }) {
            throw ValidationError(message)
        }

        let historyRuns = max(1, lptHistoryRuns ?? LPTOrdering.defaultHistoryRuns)
        let resultsDir = RunResultsStore.resultsDir(projectRoot: project.rootURL)
        let since = RunResultsStore.lptHistorySince()
        let records = RunResultsStore.scanRecords(resultsDir: resultsDir, since: since,
                                                  maxObservationsPerScenario: historyRuns)
        let durations = LPTScheduler.durations(from: records)
        // 実績ゼロ = 全員同じ重み → LPT は本数の均等割りに退化する(unknownDurationUnitWeight の項)
        let hasHistory = !durations.isEmpty
        let unknownDurationMs = medianMs(durations.map(\.medianMs)) ?? unknownDurationUnitWeight
        let machineContext = buildMachineContext(fleet: fleet, project: project, records: records)

        // 宣言 platform のデバイスが fleet のどのエントリにも無いシナリオは対象外(単機と同じ規律)
        let split = FleetSplit.applicability(
            scenarios: selected.map { (id: $0.id, variant: nil, platform: $0.platform) }, entryPlatforms: entryPlatforms)
        if !split.notApplicable.isEmpty {
            let runPlatforms = FleetSplit.runPlatforms(entryPlatforms: entryPlatforms)
            log("→ Skipped \(split.notApplicable.count) scenario(s) declared for another platform"
                + " (this fleet covers \(runPlatforms.sorted().joined(separator: ", ")))")
            for scenario in split.notApplicable {
                log("    \(scenario.id): "
                    + PlatformApplicability.reason(declared: scenario.platform ?? "", runPlatforms: runPlatforms))
            }
        }

        // 台の条件(DR-237): 宣言があるときだけ、エントリごとに台の性質を観測して候補を決める。台の条件に合うエントリが無い単位は
        // 割り当てない(対象外 = 緑)。子は自分の台を自分で観測する(--fleet の子へは運ばない)
        var candidates: [ScenarioUnitKey: Set<Int>] = [:]
        var runnable = split.runnable
        if DeviceRequirementFanout.declares(selected) {
            let jobs = fleet.runs.enumerated().map { index, entry in
                DeviceRequirementFanout.Job(
                    key: String(index), machine: entry.host == DeviceMachineGrouping.localDisplayName ? nil : entry.host,
                    profile: entry.profile, entries: entryDevices[index].entries)
            }
            let observed = DeviceRequirementFanout.observe(
                project: project.name, jobs: jobs, remote: DeviceRequirementFanout.liveFetch,
                local: { DeviceTraitsObserver.observe(entries: $0) }, log: { log($0) })
            let requirements = Dictionary(selected.compactMap { info in info.deviceRequirements.map { (info.id, $0) } },
                                          uniquingKeysWith: { first, _ in first })
            let platforms = Dictionary(selected.map { ($0.id, $0.platform) }, uniquingKeysWith: { first, _ in first })
            let candidacy = DeviceRequirementFanout.candidacy(
                units: runnable.map { ScenarioUnitKey(id: $0.id, variant: $0.variant) }, requirements: requirements,
                platformOf: { platforms[$0.id] ?? nil },
                entryDevices: fleet.runs.indices.map { index in
                    (observed[String(index)] ?? [:]).sorted { $0.key < $1.key }.map { (id: "\(index)/\($0.key)", traits: $0.value) }
                })
            let unmetIDs = Set(candidacy.unmet.map(\.id))
            let unmet = selected.filter { unmetIDs.contains($0.id) }
            for line in DeviceRequirementFanout.unmetLines(unmet, facts: candidacy.unmetFacts) { log(line) }
            runnable = runnable.filter { !unmetIDs.contains($0.id) }
            candidates = candidacy.entries
        }

        let buckets: [FleetSplit.Bucket]
        let basis: [FleetSplit.EstimateBasis]
        do {
            (buckets, basis) = try FleetSplit.plan(
                scenarios: runnable,
                durations: durations, entryPlatforms: entryPlatforms, unknownDurationMs: unknownDurationMs,
                // 実績ゼロ = unknownDurationMs が単位重みのときは context を落とす(ms の offset が
                // 重み1.0を支配して全シナリオが local へ寄る。FleetSplit.machineContext の宣言)
                machineContext: FleetSplit.machineContext(machineContext, ifHistoryExists: durations),
                groups: DynamicDispatcher.groups(of: selected, variant: nil), candidates: candidates)
        } catch let error as FleetSplit.FleetSplitError {
            throw ValidationError("fleet \"\(fleetName)\" --split: \(error.localizedDescription)")
        }

        printAssignment(fleetName: fleetName, fleet: fleet, buckets: buckets, basis: basis,
                        hasHistory: hasHistory)

        let byEntryIndex = Dictionary(uniqueKeysWithValues: buckets.map { ($0.entryIndex, $0.units) })
        let active = fleet.runs.enumerated().compactMap { index, entry -> (Int, FleetRunEntry, [ScenarioUnitKey])? in
            let ids = byEntryIndex[index] ?? []
            return ids.isEmpty ? nil : (index, entry, ids)
        }
        if active.isEmpty {
            log("==> fleet \"\(fleetName)\" --split: no entry was assigned a scenario; nothing to dispatch")
        }
        return (active, buckets)
    }

    /// エントリごとの machine 識別子と固定オフセット(ディスパッチ経路の平均秒 × 1000)。
    /// facts はディスパッチのたびに RemoteRunDispatcher が書く。初回(キャッシュ無し)は
    /// machine=nil・offset=0 で FleetSplit.MachineContext が単純な混合見積りへ退化する。
    /// **entryFallbackFactors**(RR-8): 実績が無い機械の事前係数(コア数の逆比、単位なし)。
    /// FleetSplit の優先順は 同一機実績 → 実測係数(speedFactors=共通観測)→ この事前係数 なので、
    /// 観測が貯まり次第そちらへ自然に置き換わる。基準はローカル機(混合中央値の実績は主に
    /// ローカルに貯まるため、ローカルを 1.0 として相対化するのが最も実績と整合する)
    private static func buildMachineContext(
        fleet: FleetProfileDocument, project: TestProject, records: [ScenarioRunRecord]
    ) -> FleetSplit.MachineContext {
        let factsDir = RemoteHostFactsStore.dir(project: project)
        // **鍵はホスト(ssh 宛先)**。エイリアスは変わりうるので使わない(RemoteHostFacts)
        let registry = LocalConfig.load().remoteHosts ?? []
        let localHost = RunRecorder.currentMachine()
        let entryFacts: [RemoteHostFacts?] = fleet.runs.map { entry in
            guard entry.host != "local" else { return nil }
            return RemoteHostFactsStore.load(
                dir: factsDir,
                host: RemoteHostFactsStore.hostKey(machine: entry.host, entries: registry,
                                                   localHost: localHost))
        }
        let entryMachines: [String?] = zip(fleet.runs, entryFacts).map { entry, facts in
            entry.host == "local" ? localHost : facts?.host
        }
        let entryFixedOffsetsMs = entryFacts.map { ($0?.dispatchOverheadSeconds ?? 0) * 1000 }
        let localHardware = MachineHardware.current()
        let entryFallbackFactors: [Double] = zip(fleet.runs, entryFacts).map { entry, facts in
            guard entry.host != "local" else { return 1.0 }
            guard let coreCount = facts?.coreCount, coreCount > 0 else { return 1.0 }
            return Double(localHardware.coreCount) / Double(coreCount)
        }
        saveLocalHostFacts(project: project, hardware: localHardware)
        return FleetSplit.MachineContext(
            entryMachines: entryMachines, entryFixedOffsetsMs: entryFixedOffsetsMs,
            machineDurations: LPTScheduler.machineDurations(from: records),
            entryFallbackFactors: entryFallbackFactors)
    }

    /// ローカル機の CPU 情報は RemoteRunDispatcher のプローブ経路を通らないので、ここでこの run のたびに書く。
    /// best-effort(失敗しても run の成否を変えない)
    private static func saveLocalHostFacts(project: TestProject, hardware: MachineHardware) {
        RemoteHostFactsStore.saveLocal(dir: RemoteHostFactsStore.dir(project: project),
                                       host: RunRecorder.currentMachine(), hardware: hardware)
    }

    private static func medianMs(_ values: [Double]) -> Double? {
        guard !values.isEmpty else { return nil }
        let sorted = values.sorted()
        let mid = sorted.count / 2
        return sorted.count % 2 == 0 ? (sorted[mid - 1] + sorted[mid]) / 2 : sorted[mid]
    }

    /// 実行前の割り当て表(エントリ / ホスト / 本数 / 推定所要)。0本のエントリも並べて出す
    /// —— 「なぜそのホストへ行かなかったか」を後から run ログの外で探させない。
    /// **実績が1件も無いときは推定を出さない**(重みは「1本ぶん」であって秒ではないので、
    /// 秒として見せると読み手が実時間と誤読する。`unknownDurationUnitWeight` の項)
    private static func printAssignment(fleetName: String, fleet: FleetProfileDocument,
                                        buckets: [FleetSplit.Bucket],
                                        basis: [FleetSplit.EstimateBasis], hasHistory: Bool) {
        let byIndex = Dictionary(uniqueKeysWithValues: buckets.map { ($0.entryIndex, $0) })
        let basisByIndex = Dictionary(uniqueKeysWithValues: basis.map { ($0.entryIndex, $0) })
        // BASIS = その推定が何に基づいたか(同一機の実績 / 混合実績 × 係数)。係数だけでは
        // 由来が分からず、遅い機に偏った run を後から検証できない(受け手要望)
        let header = hasHistory ? ["HOST", "PROFILE", "SCENARIOS", "EST.", "BASIS"]
                                : ["HOST", "PROFILE", "SCENARIOS"]
        var rows = [header]
        for (index, entry) in fleet.runs.enumerated() {
            let count = byIndex[index]?.units.count ?? 0
            var row = [entry.host, entry.profile, count == 0 ? "0 (skip)" : String(count)]
            if hasHistory {
                row.append(String(format: "%.1fs", (byIndex[index]?.estimatedMs ?? 0) / 1000))
                row.append(basisByIndex[index]?.summary ?? "")
            }
            rows.append(row)
        }
        let widths = (0..<header.count).map { col in rows.map { $0[col].count }.max() ?? 0 }
        let total = buckets.reduce(0) { $0 + $1.units.count }
        var lines = ["==> fleet \"\(fleetName)\" --split: assignment (\(total) scenario(s) across "
            + "\(fleet.runs.count) entr\(fleet.runs.count == 1 ? "y" : "ies"))"]
        for row in rows {
            lines.append(zip(row, widths)
                .map { text, width in text + String(repeating: " ", count: max(0, width - text.count)) }
                .joined(separator: "  "))
        }
        log(lines.joined(separator: "\n"))
    }

    /// 実行後の集計。プレーンな --fleet の printSummary とは別関数(あちらの出力を1バイトも
    /// 変えないため)。skip したエントリも1行として出す
    private static func printSplitSummary(
        fleetName: String, fleet: FleetProfileDocument,
        outcomes: [FleetEntryOutcome], buckets: [FleetSplit.Bucket], skippedByHost: [String: Int?]
    ) {
        let byIndex = Dictionary(uniqueKeysWithValues: buckets.map { ($0.entryIndex, $0.units.count) })
        let outcomeByHost = Dictionary(uniqueKeysWithValues: outcomes.map { ($0.host, $0) })
        // 静的割り当ての偏り(ストラグラー)を再配分機構を作る前に実測で貯める
        let maxDuration = outcomes.map(\.duration).max() ?? 0
        let header = ["HOST", "PROFILE", "SCENARIOS", "RESULT", "TIME", "IDLE"]
        var rows = [header]
        for (index, entry) in fleet.runs.enumerated() {
            let count = byIndex[index] ?? 0
            if let outcome = outcomeByHost[entry.host] {
                rows.append([entry.host, entry.profile, String(count),
                             splitResultCell(exitCode: outcome.exitCode, skipped: skippedByHost[entry.host] ?? nil),
                             String(format: "%.1fs", outcome.duration),
                             String(format: "%.1fs", maxDuration - outcome.duration)])
            } else {
                rows.append([entry.host, entry.profile, "0", "⏭️ skip (0 scenarios assigned)", "-", "-"])
            }
        }
        let widths = (0..<header.count).map { col in rows.map { $0[col].count }.max() ?? 0 }
        var lines = ["==> fleet \"\(fleetName)\" --split summary"]
        for row in rows {
            lines.append(zip(row, widths)
                .map { text, width in text + String(repeating: " ", count: max(0, width - text.count)) }
                .joined(separator: "  "))
        }
        let failed = outcomes.filter { $0.exitCode != 0 }.count
        let skipped = fleet.runs.count - outcomes.count
        lines.append("\(outcomes.count) entr\(outcomes.count == 1 ? "y" : "ies") dispatched: "
            + "\(outcomes.count - failed) passed, \(failed) failed, \(skipped) skipped "
            + "(aggregate exit \(fleetExitCode(outcomes)))")
        log(lines.joined(separator: "\n"))
    }

    /// 利用者が --junit を頼んでいない回に出さない子の行 = run の後に消す一時ファイルの案内(リモートの子はリモート側のパスで言うので
    /// パスでは見分けない)。書けなかった・集められなかった警告は、本数が不明になる理由なので出す
    static func isJUnitPathNotice(_ line: String) -> Bool { line.contains("📄 JUnit report: ") }

    /// SCENARIOS 欄は割り当てた本数なので、JUnit の skipped(対象外、または何も検証しなかったシナリオ)があれば結果に添える
    /// (添えないと「n 本 pass」と読める)。`skipped` nil = 子の JUnit を読めなかった
    static func splitResultCell(exitCode: Int32, skipped: Int?) -> String {
        let result = exitCode == 0 ? "✅ pass" : "❌ fail (exit \(exitCode))"
        guard let skipped else { return exitCode == 0 ? result + " (skipped count unknown)" : result }
        return skipped > 0 ? result + " (\(skipped) skipped)" : result
    }

    // MARK: - preflight

    /// `--folder` は project 全体で共有(フリート定義に per-entry のシナリオ絞り込みは無い)ので、
    /// 「どのエントリでも要らない」は project 単位で決まる。**シナリオ実体の走査には
    /// ビルド済みランナーが要る**ため、ここで判定できるのは "フォルダ名が実在するか" だけ
    /// (ScenarioFolders.list はディレクトリ一覧なのでビルド不要)。--scenario(Class.method の
    /// ID)の存在確認は各エントリの子プロセス自身の resolve() に委ねる ―— 全滅なら集約 exit code が
    /// 非0になり、結果として「全エントリ0件は中止」に相当する状態になる
    private static func preflightFolders(_ folders: [String], project: TestProject, fleetName: String) throws {
        guard !folders.isEmpty else { return }
        let available = ScenarioFolders.list(scenariosDir: project.scenariosDir)
        guard folders.allSatisfy({ !available.contains($0) }) else { return }  // 1つでも実在すれば続行
        let availableText = available.isEmpty ? "none" : available.joined(separator: ", ")
        throw ValidationError(
            "none of the --folder names exist in \(project.name) "
            + "(\(folders.joined(separator: ", "))); available: \(availableText)."
            + " Every entry of fleet \"\(fleetName)\" would have 0 scenarios; aborting before dispatch"
            + " (RR-13)")
    }

    // MARK: - subprocess

    /// 子プロセスの引数列。フリート("1エントリ = 1ホスト + 1プロファイル")と
    /// デバイス単位 host のサブ実行("同じプロファイルをホストごとに、担当デバイスだけで")の
    /// **両方がここを通る** —— run のフラグを足すときに片方だけ中継し忘れると、そのフラグは
    /// 黙って無視される(リモートはプロファイルの既定で走る)
    /// - fleetEntry: `--fleet` のエントリか(各エントリは別々の run = ロックを共有できない = 子に「呼んだら失敗」を立てさせる)。
    ///   **既定値を置かない** —— `DeviceMachineRunner` のマシン別サブ実行もこの関数を使うので、無条件に付けると
    ///   1つの run の子までロックを断る(デバイスでの陽性対照で実際に踏んだ)
    static func buildArgs(
        project: String, host: String, profile: String, fleetEntry: Bool,
        deviceNames: [String] = [], deviceMachine: String? = nil,
        scenarios: [String], folders: [String],
        setOverrides: [String: RunProfileSetValue] = [:], noLPT: Bool, lptHistoryRuns: Int?,
        performanceMode: Bool,
        forceLock: Bool, remoteDir: String?, remoteTimeout: Int?,
        quiet: Bool, junitPath: String?, broadcast: Bool = false, runGroup: String? = nil,
        deviceTraits: [String: DeviceTraits] = [:]
    ) -> [String] {
        var args = ["run", "--project", project, "--profile", profile]
        // "local" エントリも常に --runner を渡す(欠陥3)。子プロセスは自分自身が
        // MachineDispatch を再適用するため、--runner を省略すると「未指定」と区別が付かず、
        // entry.profile のデバイスが全部リモートにあると子がそこへ自動ディスパッチしてしまい、
        // {"host":"local"} と書いた意味が失われる(重複ホスト拒否も無意味になる)。"local" を明示すれば MachineDispatch.resolve がそこで止める
        // (RunProfile.swift 参照)。--force-lock は引き続きリモート子だけ —— "local" 子も
        // dispatch.lock を取るようになった(LocalDispatchLock)が、**親が先に取って印を渡す**
        // ので子は取りに行かない。親が取れなかったときだけ子が自分で取り、そこでは奪わない
        // (奪う判断は発行側の関心で、子に肩代わりさせない)。**`--wait-lock` は渡さない** ——
        // 待つのは親(DispatchPrelock)で、渡すと親が待ち切った上限を子がもう一度払う
        if host != "local" {
            args += ["--runner", host]
            if forceLock { args += ["--force-lock"] }
            if let remoteDir { args += ["--remote-dir", remoteDir] }
            if let remoteTimeout { args += ["--remote-timeout", String(remoteTimeout)] }
        } else {
            args += ["--runner", "local"]
        }
        // 親の観測を運ぶ(子は観測し直さない。空 = 宣言が無い・観測していない)。リモートの機械の子(中継役)も受け、
        // `RemoteRunArgs` が向こうの run へ中継する
        args += ChildDeviceTraits.args(deviceTraits)
        if !deviceNames.isEmpty { args += ["--device"] + deviceNames }
        // **ホストも渡す** —— 一意なのは (host, name) なので、名前だけだと子が別の機械の
        // 同名デバイスまで掴む(実走で確認。RunProfile.filteringDevices の宣言)
        if let deviceMachine { args += ["--device-machine", deviceMachine] }
        if !scenarios.isEmpty { args += ["--scenario"] + scenarios }
        if !folders.isEmpty { args += ["--folder"] + folders }
        // **中継しないと黙って無視される**(子はプロファイルの既定で走る)。値ごと渡すので、
        // 打ち消す/明示で有効にするのどちらも同じ形で届く
        for key in setOverrides.keys.sorted() { args += ["--set", "\(key)=\(setOverrides[key]!.token)"] }
        if noLPT { args += ["--no-lpt"] }
        if let lptHistoryRuns { args += ["--lpt-history-runs", String(lptHistoryRuns)] }
        if performanceMode { args += ["--performance"] }
        // DeviceMachineRunner のマシン別サブ実行だけが渡す(--fleet は --broadcast と併用不可)
        if broadcast { args += ["--broadcast"] }
        if quiet { args += ["--quiet"] }
        // リモートエントリでも同じ --junit 中継でよい: RemoteRunDispatcher.dispatch が
        // localJUnitPath(= このパス)へリモートの JUnit を回収して書く(RemoteRunDispatcher.swift)
        if let junitPath { args += ["--junit", junitPath] }
        // 機械ごとに分かれた run を束ねる鍵(FTCore.RunMetaRecord.runGroup)。**マシン別サブ実行
        // だけが渡す** —— --fleet(プロファイル別)は別々の実行なので束ねない
        if let runGroup { args += ["--run-group", runGroup] }
        if fleetEntry { args.append("--fleet-entry") }
        return args
    }

    // MARK: - --junit の集約(RR-8)

    /// エントリごとの一時 --junit 出力を集める作業ディレクトリ。junit が指定されていなければ nil
    /// (通常の --fleet の挙動を変えない)
    static func makeJUnitTempDir(requested junit: String?, always: Bool = false) throws -> URL? {
        guard junit != nil || always else { return nil }
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("fleetest-fleet-junit-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    /// エントリの index ごとに固定のファイル名にする(host は "user@host" 等ファイル名に
    /// 使えない文字を含みうるため、host 文字列は使わない)
    static func entryJUnitPath(tempDir: URL?, index: Int) -> String? {
        tempDir?.appendingPathComponent("entry-\(index).xml").path
    }

    /// entries に挙げたぶんだけを FTCore.JUnitMerge へ渡して結合する。**渡すのはディスパッチした
    /// (= --junit を付けて子プロセスを起動した)エントリだけにする** —— --split で0本割当のため
    /// 送らなかったエントリまで含めると「出力が無い」合成失敗にされ、走らせてもいない結果が
    /// 赤として報告される。書き込み失敗は run の成否を変えない(warn のみ。単発 --junit と同じ規律)
    /// - beforeRunFailures: beforeRun が失敗したプロジェクトと理由(RR-8.4)。子は1本も流さずに終わる(記録の無い JUnit)ので、
    ///   載せないと CI には失敗の理由の無い結果だけが届く。プロジェクトごとに段階の失敗を1件足す
    static func mergeAndWriteJUnit(
        junit: String, project: String, tempDir: URL, entries: [(host: String, index: Int)],
        beforeRunFailures: [(project: String, reason: String)]
    ) {
        let merged = entries.map { entry -> JUnitMerge.Entry in
            let path = tempDir.appendingPathComponent("entry-\(entry.index).xml").path
            let xml = try? String(contentsOfFile: path, encoding: .utf8)
            return JUnitMerge.Entry(host: entry.host, xml: (xml?.isEmpty == false) ? xml : nil)
        } + beforeRunFailures.map {
            JUnitMerge.Entry(host: "\($0.project) beforeRun",
                             xml: JUnitReportWriter.xml(project: $0.project, failedPhase: "beforeRun", reason: $0.reason))
        }
        do {
            let xml = JUnitMerge.merge(merged, project: project)
            let url = URL(fileURLWithPath: junit)
            try FileManager.default.createDirectory(
                at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try xml.write(to: url, atomically: true, encoding: .utf8)
            log("📄 JUnit report: \(junit) (\(entries.count) entr\(entries.count == 1 ? "y" : "ies") merged)")
        } catch {
            log("⚠️ Failed to write the merged JUnit report: \(junit) (\(error.localizedDescription))")
        }
    }

    /// 実行中の fleetest バイナリ自身の絶対パス(このプロセスを子として再起動する)
    static func selfBinaryPath() -> String {
        if let url = ExecutablePath.current {
            return url.path
        }
        return CommandLine.arguments[0]
    }

    /// 子の stdout+stderr を1本のパイプへ合流させ、行単位で `[<host>] ` を前置して中継する。
    /// 読み取りは PipeLinePump(専用スレッドでブロッキング読み取り、完了は AsyncStream で待つ)
    /// `ticket` は dispatch.lock の待機列の鍵。**親が1回だけ採ったものを受け取るだけ**で、
    /// ここで採り直さない(DispatchTicketIssuer の宣言)。`lockMarker` は親がこの機械の
    /// ロックを取れたときだけ非 nil(DispatchPrelock)。**既定値を置かない** ——
    /// 呼び忘れた経路の子だけが自分で取りに行き、親の握っているロックを待って詰む
    ///
    /// `stdin` / `lineInterceptor` は動的な割り振り(RR-8.1。DeviceMachineRunner だけが渡す)用で、nil なら
    /// 従来どおり stdin = /dev/null・全行を表示する。interceptor が true を返した行は表示しない
    static func runEntry(binary: String, args: [String], hostLabel: String,
                         ticket: DispatchTicket, lockMarker: String?,
                         healCollection: HealSourceWriteBack.Collection,
                         stdin: ChildStdinWriter? = nil,
                         lineInterceptor: (@Sendable (String) -> Bool)? = nil) async -> Int32 {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: binary)
        process.environment = DispatchTicketIssuer.childEnvironment(ticket: ticket,
                                                                     lockHeldTarget: lockMarker,
                                                                     healCollection: healCollection)
        process.arguments = args
        let stdinPipe: Pipe? = stdin == nil ? nil : Pipe()
        process.standardInput = stdinPipe ?? FileHandle.nullDevice
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        let exitStream = ProcessExitWait.prepare(process)
        // 起こす直前に中断を見る(親の最後の確認からこのタスクが走るまでの間の中断で、起こしてから止める形にしない)。
        // 起こした後の中断は下の relay(catchUp)が子へ伝える
        if InterruptRelay.hasReceivedInterrupt {
            log("[\(hostLabel)] interrupted — this sub-run was not started")
            return 130
        }
        do {
            try process.run()
        } catch {
            log("[\(hostLabel)] error: failed to launch subprocess: \(error.localizedDescription)")
            return 127
        }
        if let stdin, let stdinPipe {
            // 親側の読み端を閉じる(子が死んだら書き込みが EPIPE で返る)
            try? stdinPipe.fileHandleForReading.close()
            stdin.attach(stdinPipe.fileHandleForWriting)
        }
        defer { stdin?.close() }

        // 中断はホスト別の子(それぞれが自分の ssh を持つ)へ伝える。ここを飛ばすと、
        // 親だけ落ちて子とリモートが走り続ける。**時間で SIGKILL しない**(escalateAfter: nil)
        // —— 子は SIGTERM のあとに dispatch.lock の解放と終了スクリプトを走らせる
        // catchUp: 起動から登録までの間に来た中断もこの子へ1回だけ伝える(登録と同じ臨界区間で判定 = 二重に送らない)
        let relay = InterruptRelay.forwarding(to: process, escalateAfter: nil, catchUp: true)
        defer { relay.stop() }

        let pump = PipeLinePump(handle: pipe.fileHandleForReading) { line in
            if lineInterceptor?(line) == true { return }
            logLine(host: hostLabel, line: line)
        }
        pump.start()
        for await _ in exitStream {}
        if let remaining = await pump.drain(), lineInterceptor?(remaining) != true {
            logLine(host: hostLabel, line: remaining)
        }
        return process.terminationStatus
    }

    // MARK: - 出力(print を使わない。RemoteRunDispatcher.log と同じ規律 ——
    // stdout が端末でないと行バッファが効かず、分単位の無音が「止まった」と誤解される)

    /// 複数エントリが並行に書くので、1行分を1回の write にまとめて lock で直列化する
    /// (PIPE_BUF を超える長い行が他エントリの行と噛み合って文字化けするのを防ぐ)。
    /// **`FTCore.ConsoleOut` が1つに束ねるロック**を使う —— stdout/stderr が別ロックだと、
    /// 子プロセスの stdout+stderr 合流(runEntry の Pipe)で片方だけ直列化しても割り込みが止まらない
    static func logLine(host: String, line: String) {
        ConsoleOut.out("[\(host)] \(line)")
    }

    /// 子プロセスの中継行と混ざらないよう ConsoleOut 越しに書く(DeviceMachineRunner も同じ口を使う)
    static func log(_ message: String) {
        ConsoleOut.out(message)
    }

    private static func printSummary(fleetName: String, outcomes: [FleetEntryOutcome]) {
        let header = ["HOST", "PROFILE", "RESULT", "TIME"]
        var rows = [header]
        rows.append(contentsOf: outcomes.map { outcome in
            [outcome.host, outcome.profile,
             outcome.exitCode == 0 ? "✅ pass" : "❌ fail (exit \(outcome.exitCode))",
             String(format: "%.1fs", outcome.duration)]
        })
        let widths = (0..<header.count).map { col in rows.map { $0[col].count }.max() ?? 0 }
        var lines = ["==> fleet \"\(fleetName)\" summary"]
        for row in rows {
            lines.append(zip(row, widths)
                .map { text, width in text + String(repeating: " ", count: max(0, width - text.count)) }
                .joined(separator: "  "))
        }
        let failed = outcomes.filter { $0.exitCode != 0 }.count
        lines.append("\(outcomes.count) entr\(outcomes.count == 1 ? "y" : "ies"): "
            + "\(outcomes.count - failed) passed, \(failed) failed "
            + "(aggregate exit \(fleetExitCode(outcomes)))")
        log(lines.joined(separator: "\n"))
    }

    /// `--fleet` の終了コード。**中断を受けたら 130 を混ぜる**(マシンをまたぐほかの3経路の `DeviceMachineRunner.parentExitCode` と
    /// 同じ規則)—— 子の終了コードだけを集めると、中断で止められたシナリオの 1 などが残り、利用者向けの docs の「中断は 130」と食い違う
    static func fleetExitCode(_ outcomes: [FleetEntryOutcome]) -> Int32 {
        DeviceMachineRunner.parentExitCode(childCodes: outcomes.map(\.exitCode), neverHandedFailure: false,
                                           interruptedWithWorkLeft: InterruptRelay.hasReceivedInterrupt)
    }
}
