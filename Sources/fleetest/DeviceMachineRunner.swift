// DeviceMachineRunner.swift
// **1つの実行プロファイルのデバイスが複数の機械にまたがるとき**の実行(RR-13)。
// 実行プロファイルのデバイスは1台ずつ machine を持てるので、「ローカル10台 + M1Ultra 10台」のような
// 混在が書ける。run はマシンごとのサブ実行(この fleetest 自身の子プロセス)へ分け、シナリオを
// 台数で重み付けして配り、出力・JUnit・終了コードを1つに束ねる。
//
// **フリート(--fleet)との違い**: あちらは「エントリごとに別の実行プロファイル」、こちらは
// 「同じ実行プロファイルをホストごとに担当デバイスだけで」。子プロセスの起動・行の前置・
// JUnit 結合・集計は FleetRunner の同じヘルパを共有する(prefix や中継の実装を二重に持たない)。
//
// 子には `--device <名前…>` と `--runner <ホスト|local>` を渡す。--runner を必ず渡すのは、
// 子が自分でデバイスの machine を読んで再ディスパッチするのを止めるため(FleetRunner と同じ)。

import ArgumentParser
import FTCore
import FTRemote
import Foundation

enum DeviceMachineRunner {

    struct Group: Equatable {
        let machine: String?
        let deviceNames: [String]
        let platforms: Set<String>

        /// 子プロセスへ渡すホスト表記(ローカルは "local")
        var machineLabel: String { DeviceMachineGrouping.display(machine) }
    }

    /// デバイスが2つ以上の機械にまたがっていれば、その分け方を返す。1つ(= 全台が
    /// 同じ機械)なら nil を返し、呼び出し側は既存の単一ディスパッチ経路をそのまま通す。
    ///
    /// **`--runner` を明示したときは常に nil** —— 明示指定は「今回はこの機械で走らせる」の意味で、
    /// 分散より強い(MachineDispatch と同じ「明示が勝つ」規律)。「マシン有効」も明示には効かない。
    ///
    /// `disabledMachines`(`MachineEnablement.disabledMachines`)の機械のデバイスは配らない。**1台でも外したら
    /// 残りが1機械でも分割計画を返す** —— nil を返すと単一経路がプロファイルを丸ごと見て、
    /// 外した機械へ自動ディスパッチする/手元でリモートのデバイスを探す。全部外れたら断る
    static func plan(project: TestProject, profileName: String,
                     explicitHost: String?, deviceFilter: [String],
                     disabledMachines: Set<String>,
                     overrides: [String: RunProfileSetValue] = [:]) throws -> [Group]? {
        if explicitHost != nil { return nil }
        let (grouped, excluded) = try resolveGroups(
            project: project, profileName: profileName, deviceFilter: deviceFilter,
            disabledMachines: disabledMachines, overrides: overrides)
        // **`--device` で絞った結果がリモートの1機械だけでも計画を返す**(無効の機械を外した場合と同じ理由)。
        // nil だと単一経路がその行の machine を見ずに手元で起こそうとする(実機 iPhone 13 = M1Ultra を
        // `--device` だけで指すと、この Mac から Wi-Fi 越しにブリッジを起こして全シナリオがワーカー0台で赤になった)。
        // 手元だけに絞れた場合は従来どおり単一経路
        let narrowedToOneRemote = !deviceFilter.isEmpty && grouped.count == 1 && grouped[0].machine != nil
        guard grouped.count > 1 || excluded || narrowedToOneRemote else { return nil }
        return grouped
    }

    /// 無効の機械を外した機械ごとのグループ(1機械だけでも返す)。`plan` と複数対象の run(MultiTargetRunner)が共有する。
    /// 戻り値の excluded = 無効の機械を1台でも外したか
    static func resolveGroups(project: TestProject, profileName: String, deviceFilter: [String],
                              disabledMachines: Set<String>,
                              overrides: [String: RunProfileSetValue] = [:]) throws -> (groups: [Group], excluded: Bool) {
        var devices = ProfileResolver.runDeviceMachines(
            project: project, runProfileName: profileName, overrides: overrides)
        if !deviceFilter.isEmpty {
            let wanted = Set(deviceFilter)
            devices = devices.filter { wanted.contains($0.name) }
        }
        let (kept, excluded) = MachineEnablement.partition(devices, disabled: disabledMachines)
        if !excluded.isEmpty {
            guard !kept.isEmpty else {
                throw ValidationError(MachineEnablement.allDisabledMessage(
                    excluded, subject: "hosts run profile \"\(profileName)\"'s devices", environment: ProcessInfo.processInfo.environment))
            }
            // stderr へ(api run の stdout は NDJSON 専用)
            ConsoleOut.err(MachineEnablement.skippedNotice(excluded, environment: ProcessInfo.processInfo.environment))
        }
        // 計測の run は機械をまたいで1台(並行に測らない)。分割へ進む前のここで数える —— 入口の検査
        // (validateDevices)は分割の後にしか届かず、子はそれぞれ1台で通ってしまう(run / api run の両方がここを通る)
        if kept.count > 1,
           ProfileResolver.declaresResponseMeasurement(project: project, runName: profileName, overrides: overrides) {
            throw ProfileError.responseMeasurementDeviceCount(run: profileName, count: kept.count)
        }
        let grouped = DeviceMachineGrouping.groups(kept) { $0.machine }
        return (grouped.map { group in
            Group(machine: group.machine,
                  deviceNames: group.devices.map(\.name),
                  platforms: Set(group.devices.map(\.platform)))
        }, !excluded.isEmpty)
    }

    /// マシンごとのサブ実行を並行に走らせ、1画面の集計を出す。戻り値 = 各サブ実行の非0の最大
    ///
    /// **`failed`/`reportDir` は Fleetest.swift の単機経路(`run()`)と同じ意味の
    /// `--failed`/`--report-dir` をこの分割経路にも適用するためのもの**(渡し忘れると、
    /// 複数機械にまたがるプロファイルでは黙って無視される)。
    /// **`--failed` は子へ転送しない** —— ここで `selected` を絞ってから機械へ配るので、
    /// 判定はこのマシンの `.fleetest/last-results/` の1回きりで済む(子へ `--failed` も渡すと、
    /// リモート子は**そのランナー自身の last-results**で再判定してしまい、機械ごとに結果がバラつく)。
    /// **`--report-dir` はローカル子だけへ転送する**(`childArgs` 参照。リモート子は
    /// `fleetest run --runner <host>` を経由し、そちらの `dispatchToRemoteHost` が
    /// `--report-dir` を明示的に拒否するため渡すと即 ValidationError で落ちる)
    static func run(
        project: TestProject, profileName: String, groups: [Group],
        scenarios: [String], folders: [String],
        setOverrides: [String: RunProfileSetValue] = [:], noLPT: Bool, lptHistoryRuns: Int?,
        performanceMode: Bool,
        forceLock: Bool, waitLock: Int?, remoteDir: String?, remoteTimeout: Int?,
        quiet: Bool, junit: String?, broadcast: Bool = false,
        failed: Bool = false, reportDir: String? = nil, variantNames: [String] = []
    ) async throws -> Int32 {
        let junitTempDir = try FleetRunner.makeJUnitTempDir(requested: junit)
        defer { if let junitTempDir { try? FileManager.default.removeItem(at: junitTempDir) } }

        let machineList = groups.map { "\($0.machineLabel)(\($0.deviceNames.count))" }
            .joined(separator: " + ")
        FleetRunner.log("==> profile \"\(profileName)\" spans \(groups.count) machines:"
            + " \(machineList) — building \(project.name) locally to split the scenarios")
        // 自己修復の書き戻しは全機械の子が終わってから親が1回だけ(HealSourceWriteBack.Collection)
        let healCollection = HealSourceWriteBack.Collection()
        // 前段(入口の印・チケット・手元のロックの先取り・ビルド・使用中の待ち・Prelock)は MachineFanoutFrontHalf の1箇所。
        // ここが持つのは差分 = シナリオ一覧の取得と配分だけ
        typealias Active = [(Int, Group, [ScenarioUnitKey])]
        // 動的な割り振りのときだけ入る(RR-8.1)
        typealias DynamicPlan = (scenarios: [DynamicSplit.Scenario], estimate: @Sendable (DynamicSplit.Scenario, Int) -> Double)
        // 一覧の段で得た `@RunHooks` のクラス名(beforeRun / afterRun。RR-8.4)
        let listedHooksClass = LockedValue<String?>(nil)
        // 配るシナリオの scenarioTimeout(@Test の指定。ロックの待ちの上限 = 最長の実効値を求める材料。RR-8.5)
        let listedScenarioTimeouts = LockedValue<[Int?]>([])
        // 台の条件(DR-237): 親が観測した機械ごとの性質(子へ運ぶ)と、単位ごとの候補エントリ。宣言が無い run は空 = 今までと同一
        let observedTraits = LockedValue<MachineDeviceTraits>([:])
        let candidacyBox = LockedValue<DeviceRequirementFanout.Candidacy>(.unconstrained)
        guard let (held, built) = try MachineFanoutFrontHalf.run(
            settings: .init(
                mode: .cliRun, remoteDir: remoteDir, forceLock: forceLock, waitLock: waitLock,
                setOverrides: setOverrides, log: { FleetRunner.log($0) }, emitLocalLockWaiting: nil, emitLocalDevicesWaiting: nil),
            build: { parentInterrupt -> (built: (Active, DynamicPlan?), plan: MachineFanoutFrontHalf.Plan)? in
                let listing = try parentInterrupt.stage("the scenario build", log: { FleetRunner.log($0) }) {
                    try ScenarioHost.build(project: project, log: { FleetRunner.log($0) })
                    return try ScenarioHost.listForRun(project: project, dryRun: false, compilesOCR: false)
                }
                listedHooksClass.value = listing.runHooksClass
                let all = listing.scenarios
                guard !all.isEmpty else {
                    throw ValidationError(
                        "no scenarios (add a @TestClass under TestProjects/\(project.name)/scenarios/)")
                }
                let resolution = try ScenarioSelection.resolveReportingCollapsed(
                    ScenarioSelection.idsStrippingVariants(scenarios), from: all)
                if let notice = ScenarioSelection.collapsedNotice(resolution.collapsed) { FleetRunner.log(notice) }
                var plan = try RunCommonOptions.variantPlan(
                    project: project, profile: profileName, overrides: setOverrides,
                    variantNames: variantNames, selectors: scenarios)
                var selected = resolution.selected
                if !folders.isEmpty {
                    selected = try RunScenarios.filterByFolders(selected, folders: folders,
                                                                scenariosDir: project.scenariosDir)
                }
                guard !selected.isEmpty else {
                    throw ValidationError("no scenarios to run after filtering")
                }
                if failed {
                    // Fleetest.swift の単機経路と同じ判定・同じ文言(LastResultsStore.failedIDs は
                    // (project, profile) 単位。この分割経路もここでしか failed を見ないので1回だけ絞る)
                    let recordedFailed = LastResultsStore.failedIDs(
                        project: project, profile: profileName, declaredVariants: plan.declaredNames)
                    let failedSet = ClassPlacementRules.expandingFailed(recordedFailed, all: all)
                    plan = plan.restrictingToFailed(failedSet)
                    selected = plan.infos(selected)
                    guard !selected.isEmpty else {
                        FleetRunner.log(LastResultsStore.nothingFailedMessage(
                            recordedCount: LastResultsStore.recordedCount(project: project, profile: profileName),
                            failedCount: failedSet.count))
                        return nil
                    }
                    FleetRunner.log(ClassPlacementRules.rerunMessage(
                        selectedIDs: selected.map(\.id), recordedFailed: recordedFailed))
                }

                listedScenarioTimeouts.value = selected.map(\.scenarioTimeout)
                try placementPreflight(
                    selected: selected, all: all, groups: groups, broadcast: broadcast,
                    measuresResponse: ProfileResolver.declaresResponseMeasurement(
                        project: project, runName: profileName, overrides: setOverrides),
                    log: { FleetRunner.log($0) })

                // 台の条件(DR-237): 宣言があるときだけ、機械ごとに台の性質を観測する(リモートは remote exec)。
                // --broadcast は分けない(各台が自分で判定する)ので候補の絞り込みはしないが、子へ性質は運ぶ
                if DeviceRequirementFanout.declares(selected) {
                    observedTraits.value = DeviceRequirementFanout.observe(
                        project: project, profileName: profileName, groups: groups, overrides: setOverrides)
                    if !broadcast {
                        candidacyBox.value = DeviceRequirementFanout.candidacy(
                            selected: selected, plan: plan, groups: groups, observed: observedTraits.value,
                            defaultPlatform: DynamicDispatcher.undeclaredPlatform(groups: groups))
                    }
                }
                let candidacy = candidacyBox.value
                let active: [(Int, Group, [ScenarioUnitKey])]
                // 動的な割り振りのときだけ入る(RR-8.1)
                var dynamicPlan: (scenarios: [DynamicSplit.Scenario], estimate: @Sendable (DynamicSplit.Scenario, Int) -> Double)?
                if broadcast {
                    // ブロードキャストは分割しない —— 各機械の各デバイスが全件を回す(分けると「全台で1回ずつ」が
                    // 機械ごとの部分集合に化ける)
                    let ids = plan.units(of: selected)
                    active = groups.indices.map { ($0, groups[$0], ids) }
                    for (_, group, ids) in active {
                        FleetRunner.log("    \(group.machineLabel): \(ids.count) scenario(s)"
                            + " on each of \(group.deviceNames.count) device(s) (--broadcast)")
                    }
                } else if dynamicSplitEnabled(
                    broadcast: broadcast,
                    measuresResponse: ProfileResolver.declaresResponseMeasurement(
                        project: project, runName: profileName, overrides: setOverrides)) {
                    let (platformRunnable, notApplicable) = splitApplicable(selected: selected, groups: groups, plan: plan)
                    for line in notApplicableLines(notApplicable, groups: groups) { FleetRunner.log(line) }
                    let (runnable, unmet) = candidacy.split(platformRunnable)
                    for line in DeviceRequirementFanout.unmetLines(unmet, facts: candidacy.unmetFacts) { FleetRunner.log(line) }
                    let resolved = DynamicDispatcher.resolve(
                        runnable, plan: plan, defaultPlatform: DynamicDispatcher.undeclaredPlatform(groups: groups))
                    active = groups.indices.compactMap { index -> (Int, Group, [ScenarioUnitKey])? in
                        let ids = DynamicDispatcher.candidateUnits(for: groups[index], in: resolved)
                            .filter { candidacy.isCandidate($0, entry: index) }
                        return ids.isEmpty ? nil : (index, groups[index], ids)
                    }
                    guard !active.isEmpty else {
                        FleetRunner.log("==> no machine was assigned a scenario; nothing to run")
                        return nil
                    }
                    let inputs = estimationInputs(project: project, groups: groups, lptHistoryRuns: lptHistoryRuns)
                    dynamicPlan = (resolved, dynamicEstimator(inputs: inputs, groups: groups))
                    FleetRunner.log("==> dynamic split: \(resolved.count) scenario(s) across \(active.count) machine(s)"
                        + " — each free device takes the next scenario")
                } else {
                    let (buckets, basis, notApplicable, unmet) = try assign(
                        project: project, groups: groups, selected: selected, plan: plan, lptHistoryRuns: lptHistoryRuns,
                        candidacy: candidacy)
                    for line in notApplicableLines(notApplicable, groups: groups) { FleetRunner.log(line) }
                    for line in DeviceRequirementFanout.unmetLines(unmet, facts: candidacy.unmetFacts) { FleetRunner.log(line) }
                    active = groups.indices.compactMap { index -> (Int, Group, [ScenarioUnitKey])? in
                        let ids = buckets[index].units
                        return ids.isEmpty ? nil : (index, groups[index], ids)
                    }
                    guard !active.isEmpty else {
                        // 全部が対象外なら単機と同じく 0 失敗で終える(正しく緑)
                        FleetRunner.log("==> no machine was assigned a scenario; nothing to run")
                        return nil
                    }
                    for (index, group, ids) in active {
                        // 推定に続けて**その推定が何に基づいたか**を出す(受け手要望)。
                        // 係数だけ出しても由来が分からないと、遅い機に偏った run を後から検証できない
                        FleetRunner.log("    \(group.machineLabel): \(ids.count) scenario(s)"
                            + " on \(group.deviceNames.count) device(s)"
                            + " [\(buckets[index].estimatedMs > 0 ? estimateText(buckets[index].estimatedMs, devices: group.deviceNames.count) : "no history")"
                            + "; \(basis[index].summary)]")
                    }
                }

                var leaseChecks: [MachineFanoutFrontHalf.LeaseCheck] = []
                if let local = active.first(where: { $0.1.machine == nil }) {
                    let ids = Set(local.2)
                    leaseChecks.append(.init(
                        project: project, profileName: profileName, localDeviceNames: local.1.deviceNames,
                        localScenarios: DeviceMachineRunner.infos(forUnits: ids, from: selected), broadcast: broadcast,
                        deviceTraits: DeviceRequirementCandidacy.childTraits(
                            observedTraits.value, machine: nil, deviceNames: local.1.deviceNames)))
                }
                return ((active, dynamicPlan), .init(
                    leaseChecks: leaseChecks, machines: active.map { $0.1.machineLabel }, prelockProject: project))
            }) else { return 0 }
        defer { held.close() }
        let (active, dynamicPlan) = built
        // ジョブの行へ全体の本数(子の total は「受け取った本数」で全体ではないので親の計画から)。
        // 動的は配る一覧の本数・静的は機械ごとの割り当ての合計。**broadcast は書かない** —— 明示 platform のシナリオは
        // その platform のレーンにだけ配られ(BroadcastPlan.make)、親はデバイスごとの platform を持たないので
        // 「本数 × 台数」は多すぎる。行は未確定のまま(拡張は「+」で出す)
        if !broadcast {
            JobMembership.noteScenarioTotal(dynamicPlan?.scenarios.count ?? active.reduce(0) { $0 + $1.2.count })
        }
        let runGroup = held.runGroup
        let ticket = held.ticket
        let prelock = held.prelock
        let parentInterrupt = held.parentInterrupt
        let binary = FleetRunner.selfBinaryPath()
        let lockMarkers = held.lockMarkers
        // サブ実行のクラッシュ検出(reportMissingResults)が「この run で書かれた記録」を
        // 走査の窓で絞るための開始時刻。子の起動より前に捕まえる(子の書き込みは必ずこの後)
        let dispatchStart = Date()
        // 子ごとの stdin 書き込み口(run メモの通り道 = どの形の子にも開ける。DR-208)と、動的な割り振りの配り手。
        // 中断は親が受けて全要求へ none を返す(返事待ちの子は中断フラグを見られない)
        let writers: [Int: ChildStdinWriter] = Dictionary(uniqueKeysWithValues: active.map { ($0.0, ChildStdinWriter()) })
        // beforeRun / afterRun(RR-8.4): 走らせるときは開始の行を beforeRun の結果が出るまで保留する
        let hookParent = RunWideHookPlan.hooksClassToRun(
            hooksClass: listedHooksClass.value, scenarioCount: active.reduce(0) { $0 + $1.2.count },
            dryRun: false, linkedToParent: ParentLink.isLinked
        ).map { className in
            RunHookParent(
                context: RunHookSetup.context(project: project, className: className, profiles: [profileName],
                                              setOverrides: setOverrides, reportDirOverride: reportDir,
                                              log: { FleetRunner.log($0) }),
                log: { FleetRunner.log($0) })
        }
        defer { hookParent?.close() }
        let memoRelay = RunMemoRelay(writers: writers, gateMode: hookParent == nil ? .startOnHello : .awaitDecision)
        // run 全体のロック(RR-8.5)のサーバー。ソースがロックを使うときだけ。子が全員終わるまで持ち、中断はここへも伝える
        let lockIssuer = RunLockIssuerSetup.start(
            project: project, profiles: [profileName], setOverrides: setOverrides,
            scenarioTimeouts: listedScenarioTimeouts.value, hub: memoRelay.hub,
            log: { FleetRunner.log($0) })
        defer { lockIssuer?.stop() }
        let lockInterruptRelay = lockIssuer.map { issuer in InterruptRelay.observing(catchUp: true) { issuer.interrupt() } }
        defer { lockInterruptRelay?.stop() }
        let dispatcher: DynamicDispatcher? = dynamicPlan.map { plan in
            DynamicDispatcher(scenarios: plan.scenarios, estimateMs: plan.estimate, lpt: !noLPT,
                              entryPlatforms: DynamicDispatcher.entryPlatforms(groups: groups),
                              entryCandidate: { candidacyBox.value.isCandidate($0, entry: $1) },
                              entryLabel: { groups[$0].machineLabel }, log: { FleetRunner.log($0) },
                              entryKinds: { DeviceKindResolver.entryKinds(
                                  platform: $0, project: project, profileName: profileName, groups: groups, overrides: setOverrides) },
                              send: { entry, reply in writers[entry]?.write(line: WorkQueueProtocol.encode(reply)) })
        }
        let interruptRelay = dispatcher.map { dispatcher in InterruptRelay.observing(catchUp: true) { dispatcher.interrupt() } }
        defer { interruptRelay?.stop() }
        // 購読の登録より前(ロックの取得から登録まで)の中断は、子を起こす前にここで抜ける(後の中断は購読と各子の relay が受ける)
        try held.exitIfInterruptedBeforeLaunch(log: { FleetRunner.log($0) })
        let beforeRun = hookParent?.start(hub: memoRelay.hub)
        let isInterrupted = parentInterrupt.isSet
        let interruptedAtLastExit = LockedValue(false)
        let outcomes = await withTaskGroup(of: (Int, FleetEntryOutcome).self) { taskGroup in
            for (index, group, ids) in active {
                taskGroup.addTask {
                    // このディスパッチ(子の起動1回)の待ち受け。子が終わったら閉じる(RR-8.5)
                    let lockSockets = lockIssuer?.openChildSockets(machineLabel: group.machineLabel)
                    let args = childArgs(
                        project: project.name, host: group.machineLabel, profile: profileName,
                        deviceNames: group.deviceNames, deviceMachine: group.machineLabel,
                        scenarios: ids.map(\.description), folders: [],
                        setOverrides: setOverrides, noLPT: noLPT, lptHistoryRuns: lptHistoryRuns,
                        performanceMode: performanceMode, forceLock: forceLock,
                        remoteDir: remoteDir, remoteTimeout: remoteTimeout,
                        quiet: quiet,
                        junitPath: FleetRunner.entryJUnitPath(tempDir: junitTempDir, index: index),
                        broadcast: broadcast, runGroup: runGroup, reportDir: reportDir,
                        workQueue: dispatcher != nil, runMemoLink: true,
                        lockSocket: lockSockets?.lockSocket, lockControlSocket: lockSockets?.control,
                        deviceTraits: DeviceRequirementCandidacy.childTraits(
                            observedTraits.value, machine: group.machine, deviceNames: group.deviceNames))
                    let start = Date()
                    let exitCode = await FleetRunner.runEntry(
                        binary: binary, args: args, hostLabel: group.machineLabel, ticket: ticket,
                        lockMarker: lockMarkers[group.machineLabel], healCollection: healCollection,
                        stdin: writers[index],
                        lineInterceptor: { line in memoRelay.intercept(line: line, entry: index, dispatcher: dispatcher) })
                    lockIssuer?.closeChildSockets(lockSockets)
                    memoRelay.childExited(entry: index)
                    dispatcher?.childExited(entry: index)
                    return (index, FleetEntryOutcome(
                        host: group.machineLabel, profile: profileName, exitCode: exitCode,
                        duration: Date().timeIntervalSince(start)))
                }
            }
            var collected: [Int: FleetEntryOutcome] = [:]
            for await (index, outcome) in taskGroup {
                // ロックの解放(ssh で秒単位)より前に取る = 最後の子が終わった時点の値(MultiTargetRunner と同じ時点)
                interruptedAtLastExit.withLock { $0 = isInterrupted() }
                collected[index] = outcome
                // afterRun を撃つ run は、**afterRun が走るこの機械(手元)のロックだけ**を afterRun の後まで持つ(解放は下の releaseAll)。
                // リモートは子が終わり次第外す(全部の子の終わりまで持つと、先に終えたランナー機が他の人の run を待たせる)
                if hookParent == nil || outcome.host != DeviceMachineGrouping.localDisplayName {
                    prelock.release(afterChildOf: outcome.host, exitCode: outcome.exitCode)
                }
            }
            return active.compactMap { collected[$0.0] }
        }
        // 子が全員終わった時点の値で仕分ける(後の走査の間に来た中断で、本物の欠落・配れなかった分を中断に読み替えない)。
        // 配り手の印を立てるのも中断の購読だけなので、静的・動的とも同じ値
        let interruptedWhileChildrenRan = interruptedAtLastExit.value
        // afterRun(届かなかった子(122)を除く全部の子が正常に終わったときだけ。条件は RunWideHookPlan)。**ロックを持ったまま**走らせる(1台の run と同じ。
        // 解放は下の releaseAll)。beforeRun が失敗した run は1本も流れていないので、配れなかった分・結果の無い分を
        // 失敗として数えない(専用の終わり方 = 中断とも混ぜない)。中断で止められた beforeRun は失敗ではない(下で 130 に寄せる)
        if let hookParent, let beforeRun {
            await hookParent.finish(hub: memoRelay.hub, beforeRun: beforeRun, childExitCodes: outcomes.map { $0.exitCode },
                                    interrupted: interruptedWhileChildrenRan)
        }
        let beforeRunFailed = hookParent?.beforeRunFailed ?? false
        // 各機械のロックは(afterRun を撃たない run では)**その子が終わった時点で**上の `release(afterChildOf:)` が外し済み
        // (正常終了(0/1)は無条件、それ以外は生死を確かめてから。RemoteRunDispatcher.releaseDispatchLockAsParent
        // の宣言参照)。afterRun を撃つ run は上の finish の後にここで外す。`defer { held.close() }` は残り(子を起こさなかった
        // 機械)の安全網で、空になった held には何もしない(二重解放は無害)
        prelock.releaseAll(exitCodes: Dictionary(
            outcomes.map { ($0.host, $0.exitCode) }, uniquingKeysWith: { first, _ in first }))

        // 動的なら「実際に配られた分」が各機械の担当(欠落の報告・集計の本数)
        let assignedActive: [(Int, Group, [ScenarioUnitKey])] = dispatcher == nil ? active
            : active.map { ($0.0, $0.1, dispatcher?.assignedUnits(entry: $0.0) ?? []) }
        let ranCounts: [String: Int]? = dispatcher == nil ? nil
            : Dictionary(assignedActive.map { ($0.1.machineLabel, $0.2.count) }, uniquingKeysWith: { first, _ in first })
        // 全部の子が終わっても誰にも渡せなかった分。中断なら失敗にしない(中断した事実が別に出る)
        var neverHandedFailure = false
        // 中断で止められた beforeRun(子は取りやめで終わった)は、既存の中断の終わり方 = 130
        var interruptedWithWorkLeft = hookParent?.beforeRunInterrupted ?? false
        if let dispatcher {
            let ids = dispatcher.unhandedUnits
            if !ids.isEmpty {
                let interrupted = interruptedWhileChildrenRan
                interruptedWithWorkLeft = interruptedWithWorkLeft || interrupted
                if !beforeRunFailed { FleetRunner.log(neverHandedLine(ids: ids, interrupted: interrupted)) }
                if let line = DynamicDispatcher.keptUnhandedLine(dispatcher.keptUnhanded), !beforeRunFailed { FleetRunner.log(line) }
                if !interrupted, !beforeRunFailed {
                    neverHandedFailure = true
                    for unit in ids {
                        LastResultsStore.record(project: project, unit: unit, passed: false, profile: profileName,
                                                runID: nil, declaredVariants: [])
                    }
                }
            }
        }

        printSummary(profileName: profileName, outcomes: outcomes, ran: ranCounts,
                     workLeftUnhanded: !(dispatcher?.unhandedUnits.isEmpty ?? true))
        healCollection.finish(project: project) { FleetRunner.log($0) }
        // **broadcast はここを呼ばない** —— 同じ ID を台数ぶん走らせるので、1台でも記録が
        // あれば「走った」であり「欠落」の意味が変わる(呼び手で分岐。実装を分けない)
        if !broadcast, !beforeRunFailed {
            let missing = reportMissingResults(project: project, profileName: profileName, runGroup: runGroup,
                                               since: dispatchStart, active: assignedActive, outcomes: outcomes)
            // 渡したのに結果が無い分(子が受け取る前の中断など)。中断なら 130・それ以外は 1
            if missing > 0 {
                if interruptedWhileChildrenRan { interruptedWithWorkLeft = true } else { neverHandedFailure = true }
            }
            // ジョブの行の「終えた本数」= 配った本数 − 記録が1件も無い本数(子の passed/failed は親に届かないので記録から数える。
            // 中断で記録された分は終えた側に入る)。broadcast は同じ ID を台数ぶん回すので書かない(nil = 不明)
            JobMembership.noteScenariosDone(max(0, assignedActive.reduce(0) { $0 + $1.2.count } - missing))
        }
        // ディスパッチした(= --junit を渡した)ぶんだけ結合する。0本で見送ったホストを混ぜると
        // 「出力が無い」合成失敗になり、走らせてもいないものが赤くなる(FleetRunner と同じ規律)
        if let junit, let junitTempDir {
            FleetRunner.mergeAndWriteJUnit(
                junit: junit, project: project.name, tempDir: junitTempDir,
                entries: active.map { (host: $0.1.machineLabel, index: $0.0) },
                beforeRunFailures: hookParent?.beforeRunFailureReason.map { [(project: project.name, reason: $0)] } ?? [])
        }
        return parentExitCode(childCodes: outcomes.map { $0.exitCode }, neverHandedFailure: neverHandedFailure,
                              interruptedWithWorkLeft: interruptedWithWorkLeft)
    }

    /// マシンをまたぐ親の終了コード(run の機械分担・api run の機械分担・複数対象の3経路と `--fleet` が共有する)。
    /// - neverHandedFailure: 中断していないのに配れなかったシナリオがある = 1
    /// - interruptedWithWorkLeft: 中断で配らなかったシナリオ・始めなかった対象が残った = 130。**失敗としては記録しない**が、
    ///   終了コードを子だけで決めると子が全員 0 のとき 0 になり、未実行を含む回帰を検証済みにできた(regress.py は 0 で印を書く)
    static func parentExitCode(childCodes: [Int32], neverHandedFailure: Bool, interruptedWithWorkLeft: Bool) -> Int32 {
        FleetProfile.aggregateExitCode(childCodes + (neverHandedFailure ? [1] : []) + (interruptedWithWorkLeft ? [130] : []))
    }

    /// 子を1つも起こす前の中断(ロックの待ち・ビルド・一覧取得の間 = 全部が残った)の出口。3経路で共有する。
    /// `ValidationError` で投げると使い方の誤り(64)と help の案内になる。何が起きたかの1行は呼び手か DispatchPrelock が出す
    static var interruptedBeforeAnySubRun: ExitCode {
        ExitCode(parentExitCode(childCodes: [], neverHandedFailure: false, interruptedWithWorkLeft: true))
    }

    /// マシンをまたぐ親(3経路)の入口で立てる中断の印。**チケットの発行・手元のロックの先取りより前に登録し、関数の終わりまで持つ** ——
    /// 先取りの `acquire()` は自前の購読を外すと既定動作へ戻すので、無いとビルド・一覧取得の間の SIGTERM(拡張の取り消し)で
    /// 親が後始末なしに死に、手元のロックが死んだ pid のまま残り build が孤児になる。印を立てるだけ(子へ送るのは各経路の relay)
    /// 印はプロセスの受けた中断そのもの(`InterruptRelay.hasReceivedInterrupt`)を読む —— 自前の印にすると、`forwardToAll` が
    /// 購読を呼ぶ順で、すでに受けた中断を catchUp の購読は知っているのにこちらは知らない隙間ができる
    /// **親には2回目の中断で即座に終わる逃げ道を置かない**(子を起こす前の段の話。起こした後の2回目は各経路の relay が子へ送り、
    /// 子は自分の規則で動く)—— 後始末を飛ばすので、手元のロックが死んだ pid のまま残り(回収できるのは同じ利用者の次の run だけ)、
    /// ビルドも孤児になる = 拡張の強制終了(SIGKILL)と同じ結果で、足しても得るものが無い
    final class ParentInterrupt {
        let isSet: @Sendable () -> Bool
        private let relay: InterruptRelay?

        /// 最初の中断で1回だけ言う(無言だと効いていないと見て強制終了される。RunInterruptState.runNotice と同じ理由)
        static let notice = "⏹ Interrupt received — stopping (the current step, e.g. a scenario build, finishes first)"

        init() {
            isSet = { InterruptRelay.hasReceivedInterrupt }
            let noticed = LockedValue(false)
            relay = InterruptRelay.observing {
                guard !noticed.withLock({ value -> Bool in defer { value = true }; return value }) else { return }
                ConsoleOut.err(Self.notice)
            }
        }

        /// テスト用: 印を差し替える(シグナルを撃たずに段の振る舞いを確かめる。購読は立てない)
        init(isSetForTesting: @escaping @Sendable () -> Bool) {
            isSet = isSetForTesting
            relay = nil
        }

        func stop() { relay?.stop() }

        /// 手元のロックの先取り。**取りに行く前・待ちの中・取れた直後**のどこで中断に気づいても1行言って 130 で抜ける
        /// (取りに行く前に見ないと、中断済みでも列に並び、`--force-lock` なら生きた run のロックを奪ってから外す。
        /// 取れた直後に見ないと、待ちの最後の周の間に来た中断を見ずにビルドへ進む)。取れた後に抜けるときは外してから抜ける
        func acquireLocalLock(log: (String) -> Void,
                              _ acquire: () throws -> LocalDispatchLock.Holder?) throws -> LocalDispatchLock.Holder? {
            let stage = "the dispatch lock wait on this Mac"
            try exitIfSet(noticedAt: stage, log: log)
            let holder: LocalDispatchLock.Holder?
            do {
                holder = try acquire()
            } catch where isSet() {
                log("==> \(error.localizedDescription)")
                try Self.exit(noticedAt: stage, log: log)
            }
            if isSet() {
                holder?.release()
                try Self.exit(noticedAt: stage, log: log)
            }
            return holder
        }

        /// 段(ビルド・一覧取得)を走らせ、中断なら1行言って 130 で抜ける。中断で落ちた誤り(端末の Ctrl-C でビルドが落ちた)も中断として抜ける
        func stage<T>(_ name: String, log: (String) -> Void, _ body: () throws -> T) throws -> T {
            let value: T
            do {
                value = try body()
            } catch where isSet() {
                try Self.exit(noticedAt: name, log: log)
            }
            try exitIfSet(noticedAt: name, log: log)
            return value
        }

        /// 段の境目。中断済みなら1行言って 130 で抜ける
        func exitIfSet(noticedAt stage: String, log: (String) -> Void) throws {
            guard isSet() else { return }
            try Self.exit(noticedAt: stage, log: log)
        }

        /// 子を起こす前の中断の1行と出口(段の境目と、印を `() -> Bool` で受ける待ちの中の両方が通る = 書式と 130 を1か所に)。
        /// **言うのは「どの段で気づいたか」だけ** —— 中断が届いた段は分からない(前の段の間に届いて、ここで初めて見たのかもしれない)
        static func exit(noticedAt stage: String, log: (String) -> Void) throws -> Never {
            log("==> interrupt noticed at \(stage) — starting no sub-run")
            throw DeviceMachineRunner.interruptedBeforeAnySubRun
        }
    }

    /// 選び方の確定後・配る前の検査(RR-8.3。run と api run の機械分担で共有)。違反は ValidationError。
    /// broadcast は断らず、寄せる属性が効かない旨の1行を出す
    static func placementPreflight(
        selected: [ScenarioInfo], all: [ScenarioInfo], groups: [Group], broadcast: Bool,
        measuresResponse: Bool, log: (String) -> Void
    ) throws {
        try RunPlacementPreflight.check(selected: selected, all: all, measuresResponse: measuresResponse,
                                        broadcast: broadcast, log: log)
        if broadcast { return }
        // 対象外は ID 単位の判定(バリアントに依らない)
        let runnable = splitApplicable(selected: selected, groups: groups, plan: .none).runnable
        if let message = DynamicDispatcher.coverageError(selected: runnable, groups: groups) {
            throw ValidationError(message)
        }
    }

    /// 動的な割り振りを使うか。`FT_STATIC_SPLIT=1` は保守者の殺しスイッチ(静的な割り当てへ戻す・利用者向けの口ではない)
    /// measuresResponse: レスポンス計測の run は動的にしない —— 反復(responseRepeat)は子だけが展開し、親は同じ ID を1回しか
    /// 配らないので、指定の回数を回さずに成功する(`--device` でリモートの1台に絞ると1グループでもここへ来る)
    static func dynamicSplitEnabled(
        broadcast: Bool, measuresResponse: Bool, environment: [String: String] = ProcessInfo.processInfo.environment
    ) -> Bool {
        !broadcast && !measuresResponse && environment["FT_STATIC_SPLIT"] != "1"
    }

    /// 誰にも渡されなかったシナリオの1行(純粋関数。5件で切る = missingResultsLine と同じ)
    static func neverHandedLine(ids: [ScenarioUnitKey], interrupted: Bool) -> String {
        let maxListed = 5
        let listed = ids.prefix(maxListed).map(\.description).joined(separator: ", ")
        let suffix = ids.count > maxListed ? ", …" : ""
        return interrupted
            ? "⚠️ interrupted: \(ids.count) scenario(s) were not handed to any device: \(listed)\(suffix)"
            : "⚠️ \(ids.count) scenario(s) were never handed to a device: \(listed)\(suffix)"
    }

    /// マシン別サブ実行1本分の引数(純粋関数。単体テスト対象)。`FleetRunner.buildArgs`
    /// (--fleet と共有するヘルパー。--fleet は `--report-dir`/`--skip-build` と併用不可なので
    /// これらをそちらへは足さない)に、この分割経路だけが必要とする2つを追加する:
    /// **`--skip-build`(ローカル子だけ)** —— `run()` が呼び出し元で1回だけローカルビルド済み
    /// (`ScenarioHost.build`)なので、ローカル子に省略させないと同じビルドを2回払う。リモート子は
    /// 別マシンなので自分でビルドさせる(常に省略しない)。
    /// **`--report-dir`(ローカル子だけ)** —— リモート子は `dispatchToRemoteHost` を経由し、
    /// そちらは `--report-dir` を明示的に拒否する(Fleetest.swift の RemoteDispatchFlagPolicy)。
    /// 渡すとリモート枠のサブ実行が ValidationError で即落ちるので、ローカル子にしか渡さない
    static func childArgs(
        project: String, host: String, profile: String,
        deviceNames: [String] = [], deviceMachine: String? = nil,
        scenarios: [String], folders: [String],
        setOverrides: [String: RunProfileSetValue] = [:], noLPT: Bool, lptHistoryRuns: Int?,
        performanceMode: Bool,
        forceLock: Bool, remoteDir: String?, remoteTimeout: Int?,
        quiet: Bool, junitPath: String?, broadcast: Bool = false, runGroup: String? = nil,
        reportDir: String? = nil, workQueue: Bool = false, runMemoLink: Bool = false,
        lockSocket: String? = nil, lockControlSocket: String? = nil,
        deviceTraits: [String: DeviceTraits] = [:]
    ) -> [String] {
        var args = FleetRunner.buildArgs(
            project: project, host: host, profile: profile, fleetEntry: false,
            deviceNames: deviceNames, deviceMachine: deviceMachine,
            scenarios: scenarios, folders: folders,
            setOverrides: setOverrides, noLPT: noLPT, lptHistoryRuns: lptHistoryRuns,
            performanceMode: performanceMode, forceLock: forceLock,
            remoteDir: remoteDir, remoteTimeout: remoteTimeout,
            quiet: quiet, junitPath: junitPath, broadcast: broadcast, runGroup: runGroup,
            deviceTraits: deviceTraits)
        if host == "local" {
            args += ["--skip-build"]
            if let reportDir { args += ["--report-dir", reportDir] }
            // 発行元のロックのサーバー(RR-8.5): 手元の子はその待ち受けへ直接つなぐ
            if let lockSocket { args += ["--lock-socket", lockSocket] }
        } else if let lockSocket, let lockControlSocket {
            // リモートの機械(ssh 越し): 子 = 中継役へ、**その機械の待ち受け**(ssh の `-R` の転送先)と手元の待ち受け(終わりの知らせ用)を渡す。
            // 中継役が向こうの run へは転送先のパスを `--lock-socket` として中継する
            args += ["--lock-socket", lockSocket, "--lock-control-socket", lockControlSocket]
        }
        // 動的な割り振り(RR-8.1)の子だけ。--scenario は全候補で、回すのは親が1本ずつ渡した分
        if workQueue { args += ["--work-queue"] }
        // run メモ(DR-208)を発行元の通し番号の順に全マシンへそろえる通り道。動的でない形(--broadcast・計測・静的)の子もつなぐ
        if runMemoLink { args += ["--run-memo-link"] }
        return args
    }

    // MARK: - 割り当て

    /// 実績(results)からの見積りで LPT 分割する。**重みは台数**(同時に回せる本数)——
    /// 総量で均すと台数の少ないホストが最後まで残る。実績が1件も無ければ全員同じ重みになり、
    /// 台数比での本数割りに退化する(FleetRunner.unknownDurationUnitWeight と同じ考え方)。
    /// internal: ApiRunMachineFanout も同じ割り当てを使う(二重実装しない)。
    /// **宣言 platform のデバイスがどの機械にも無いシナリオは対象外**(notApplicable)として割り当てから
    /// 外して返す(単機の ProfileRunner と同じ規律。FleetSplit.applicability の宣言)。呼び手は
    /// 単機と同じ文言でスキップを出す。子 run には渡さない —— api 経路の MachineFanoutMultiplexer は
    /// 子に渡した ID のうちイベントが来なかったものを failed に合成するため、渡すと赤になる
    /// **台の条件(DR-237)で配れないシナリオ(`unmet`)も同じく割り当てから外して返す**(対象外 = 緑。子へ渡さない理由は同じ)。
    /// 条件のあるシナリオは候補のエントリにだけ割り当てる(`candidacy`。既定値なし = 渡し忘れをコンパイルで止める)
    static func assign(project: TestProject, groups: [Group],
                       selected: [ScenarioInfo], plan: RunVariantPlan, lptHistoryRuns: Int?,
                       candidacy: DeviceRequirementFanout.Candidacy)
        throws -> (buckets: [FleetSplit.Bucket], basis: [FleetSplit.EstimateBasis],
                   notApplicable: [ScenarioInfo], unmet: [ScenarioInfo]) {
        let (platformRunnable, notApplicable) = splitApplicable(selected: selected, groups: groups, plan: plan)
        let (runnable, unmet) = candidacy.split(platformRunnable)
        let inputs = estimationInputs(project: project, groups: groups, lptHistoryRuns: lptHistoryRuns)
        do {
            let plan = try FleetSplit.plan(
                scenarios: unitTuples(runnable, plan: plan),
                durations: inputs.durations,
                entryPlatforms: groups.map(\.platforms),
                unknownDurationMs: inputs.unknownDurationMs,
                entryCapacities: groups.map { Double($0.deviceNames.count) },
                machineContext: inputs.machineContext,
                groups: DynamicDispatcher.groups(of: runnable, plan: plan),
                candidates: candidacy.entries)
            return (plan.buckets, plan.basis, notApplicable, unmet)
        } catch let error as FleetSplit.FleetSplitError {
            throw ValidationError("profile \"\(project.name)\": \(error.localizedDescription)")
        }
    }

    /// 宣言 platform のデバイスがどのグループにも無いシナリオ(対象外)を外す。静的・動的の両方が通る
    static func splitApplicable(selected: [ScenarioInfo], groups: [Group], plan: RunVariantPlan)
        -> (runnable: [ScenarioInfo], notApplicable: [ScenarioInfo]) {
        let split = FleetSplit.applicability(
            scenarios: unitTuples(selected, plan: plan),
            entryPlatforms: groups.map(\.platforms))
        // 対象外は OS の宣言で決まる = シナリオ(ID)単位。バリアントには依らない
        let runnable = Set(split.runnable.map(\.id))
        return (selected.filter { runnable.contains($0.id) }, selected.filter { !runnable.contains($0.id) })
    }

    /// 単位ごとに1つのシナリオ(台数の見積り・使用中の検査は単位の数で数える)
    static func infos(forUnits units: some Collection<ScenarioUnitKey>, from infos: [ScenarioInfo]) -> [ScenarioInfo] {
        let byID = Dictionary(infos.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return units.compactMap { byID[$0.id] }
    }

    /// 割り当て・対象外の仕分けへ渡す単位(シナリオ × バリアント)
    static func unitTuples(_ infos: [ScenarioInfo], plan: RunVariantPlan) -> [(id: String, variant: String?, platform: String?)] {
        let byID = Dictionary(infos.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return plan.units(of: infos).map { (id: $0.id, variant: $0.variant, platform: byID[$0.id]?.platform) }
    }

    /// 見積りの入力(静的な割り当てと動的な割り振りが共有する。同じ材料でなければ両者の見込みが食い違う)。
    /// `machineContext` は実績ゼロのとき固定費だけ 0 化済み(FleetSplit.machineContext(_:ifHistoryExists:))
    struct EstimationInputs {
        let durations: [LPTScheduler.Duration]
        let unknownDurationMs: Double
        let machineContext: FleetSplit.MachineContext
    }

    static func estimationInputs(project: TestProject, groups: [Group],
                                 lptHistoryRuns: Int?) -> EstimationInputs {
        estimationInputs(project: project, groups: groups, history: LPTHistory(
            projectRoot: project.rootURL, runs: lptHistoryRuns ?? LPTOrdering.defaultHistoryRuns))
    }

    /// 同じプロジェクトの対象を何度も見積もる呼び手(MultiTargetRunner)は `history` を共有して走査を1回にする
    static func estimationInputs(project: TestProject, groups: [Group], history: LPTHistory) -> EstimationInputs {
        let durations = LPTScheduler.durations(from: history.records())
        let unknown = durations.isEmpty ? FleetRunner.unknownDurationUnitWeight
            : (durations.map(\.medianMs).sorted()[durations.count / 2])
        // facts はディスパッチのたびに RemoteRunDispatcher が書く。初回(キャッシュ無し)は
        // machine=nil・offset=0 で MachineContext が単純な混合見積りへ退化する(FleetRunner と同じ)。
        // entryFallbackFactors(実績が無い機械の事前係数)の考え方は FleetRunner.buildMachineContext
        // のコメント参照(二重に書かない)
        let factsDir = RemoteHostFactsStore.dir(project: project)
        // **鍵はホスト(ssh 宛先)**。ローカルエイリアスは変わりうるので使わない(RemoteHostFacts)
        let registry = LocalConfig.load().remoteHosts ?? []
        let localHost = RunRecorder.currentMachine()
        let groupFacts: [RemoteHostFacts?] = groups.map { group in
            guard group.machine != nil else { return nil }
            return RemoteHostFactsStore.load(
                dir: factsDir,
                host: RemoteHostFactsStore.hostKey(machine: group.machine, entries: registry,
                                                   localHost: localHost))
        }
        let entryMachines: [String?] = zip(groups, groupFacts).map { group, facts in
            group.machine == nil ? localHost : facts?.host
        }
        let entryFixedOffsetsMs = groupFacts.map { ($0?.dispatchOverheadSeconds ?? 0) * 1000 }
        let localHardware = MachineHardware.current()
        let entryFallbackFactors: [Double] = zip(groups, groupFacts).map { group, facts in
            guard group.machine != nil else { return 1.0 }
            guard let coreCount = facts?.coreCount, coreCount > 0 else { return 1.0 }
            return Double(localHardware.coreCount) / Double(coreCount)
        }
        saveLocalHostFacts(project: project, hardware: localHardware, groups: groups)
        let machineContext = FleetSplit.MachineContext(
            entryMachines: entryMachines, entryFixedOffsetsMs: entryFixedOffsetsMs,
            machineDurations: LPTScheduler.machineDurations(from: history.records()),
            entryFallbackFactors: entryFallbackFactors)
        // 実績ゼロ = unknown が単位重みのときは固定費を落とす(FleetRunner と同じ理由)
        return EstimationInputs(
            durations: durations, unknownDurationMs: unknown,
            machineContext: FleetSplit.machineContext(machineContext, ifHistoryExists: durations))
    }

    /// 動的な割り振りの見込み[ms]。静的な割り当てと同じ `FleetSplit.Estimator`(同じ入力)。
    /// エントリ番号は `groups` の添字。固定費(entryFixedOffsetsMs)は足さない(送りの固定費は run の開始で払い済み)
    static func dynamicEstimator(inputs: EstimationInputs, groups: [Group])
        -> @Sendable (DynamicSplit.Scenario, Int) -> Double {
        let estimator = FleetSplit.Estimator(
            durations: inputs.durations, entryPlatforms: groups.map(\.platforms),
            unknownDurationMs: inputs.unknownDurationMs, machineContext: inputs.machineContext)
        return { scenario, entry in
            estimator.estimateMs(id: scenario.id, variant: scenario.variant, platform: scenario.platform, entry: entry)
        }
    }

    /// 単機の ProfileRunner が出すスキップ行と同じ内容(1行の集計 + 1本ずつの理由)
    static func notApplicableLines(_ notApplicable: [ScenarioInfo], groups: [Group]) -> [String] {
        guard !notApplicable.isEmpty else { return [] }
        let runPlatforms = FleetSplit.runPlatforms(entryPlatforms: groups.map(\.platforms))
        var lines = ["→ Skipped \(notApplicable.count) scenario(s) declared for another platform"
            + " (this profile covers \(runPlatforms.sorted().joined(separator: ", ")))"]
        for info in notApplicable {
            lines.append("    \(info.id): "
                + PlatformApplicability.reason(declared: info.platform ?? "", runPlatforms: runPlatforms))
        }
        return lines
    }

    /// こちらは local グループの台数が分かるので concurrentDevices も埋める(規律は RemoteHostFactsStore.saveLocal)
    private static func saveLocalHostFacts(project: TestProject, hardware: MachineHardware, groups: [Group]) {
        RemoteHostFactsStore.saveLocal(
            dir: RemoteHostFactsStore.dir(project: project), host: RunRecorder.currentMachine(),
            hardware: hardware,
            concurrentDevices: groups.first(where: { $0.machine == nil })?.deviceNames.count)
    }

    // MARK: - 結果の無いシナリオ(サブ実行のクラッシュ)

    /// サブ実行がクラッシュ/強制終了すると、担当していたシナリオの一部が結果を1件も残さないまま
    /// 終わることがある(実測: `run --runner local` を SIGKILL → 11 本中 9 本が run.json に
    /// finishedAt 無し・scenarios は 2 件だけ)。**`--failed` の記録は回収できたシナリオ JSON
    /// からしか書かれない**(`RemoteRunDispatcher.writeLastResults` と同じ口)ので、結果の無い分は
    /// 前回(緑)の記録のまま残り、黙って再実行の対象から外れる。ここで欠落を1行で知らせた上で
    /// `LastResultsStore` へ失敗として記録し、次回の `--failed` が拾えるようにする
    /// 戻り値 = 結果の無いシナリオの数(親の終了コードに載せる。子が 0 で終わっても 0 にしない)
    @discardableResult
    private static func reportMissingResults(
        project: TestProject, profileName: String, runGroup: String, since: Date,
        active: [(Int, Group, [ScenarioUnitKey])], outcomes: [FleetEntryOutcome]
    ) -> Int {
        var missingTotal = 0
        let recorded = scanRecordedScenarios(project: project, runGroup: runGroup, since: since,
                                             expected: active.flatMap { $0.2 })
        // **順序ではなく machineLabel で引く**: outcomes は今は active と同じ順序で作られているが、
        // その保証は run() の集計の実装詳細なので、崩れたときに「別の機械の exit code」を
        // 名指しする形にしない(引けなければ exit code 不明として 0 以外を意味する -1)
        let exitCodes = Dictionary(outcomes.map { ($0.host, $0.exitCode) }, uniquingKeysWith: { first, _ in first })
        for (_, group, ids) in active {
            let exitCode = exitCodes[group.machineLabel] ?? -1
            let missing = unrecordedUnits(assigned: ids, recorded: recorded.all)
            missingTotal += missing.count
            if !missing.isEmpty {
                FleetRunner.log(missingResultsLine(
                    machineLabel: group.machineLabel, exitCode: exitCode, ids: missing))
                for unit in missing {
                    LastResultsStore.record(project: project, unit: unit, passed: false, profile: profileName,
                                                runID: nil, declaredVariants: [])
                }
            }
            // M7b: 中断された記録は「記録あり」に数えられて missing に出ない(missing は「1件も
            // 記録が無い」だけを見る)ので、別枠で知らせる。**exit code 0(正常終了)では出さない**
            // (中断済みの記録が残るのは異常終了経路(ssh の断・kill 等)だけの想定。実測:
            // リモート機は中断を受け取って scenarios/*.json に interrupted: true で書いたが、
            // 手元は「記録あり」としか見ておらず、その1本は画面にも exit=137 のログにも一度も出なかった)
            guard exitCode != 0 else { continue }
            let interrupted = ids.filter { recorded.interrupted.contains($0) }
            guard !interrupted.isEmpty else { continue }
            FleetRunner.log(interruptedResultsLine(
                machineLabel: group.machineLabel, exitCode: exitCode, ids: interrupted))
        }
        return missingTotal
    }

    /// scanRuns の `since` はその run の `startedAt`(その機械自身の時計)と直接比較される。
    /// リモート機の時計がこの機械よりわずかに遅れていると、実際にはこの run の子が書いた
    /// run.json が `since` 未満に見えて丸ごと除外され、その機械の全シナリオが「欠落」と
    /// 誤判定されかねない。**判定の実体は runGroup の一致**(ほぼ確実に一意な発番)なので、
    /// `since` は走査量を絞るための粗い窓でよく、NTP 未同期でも通常収まる範囲としてマージンを取る
    /// (これを超えるズレは、欠落が出たときの窓なしの照合し直し = scanRecordedScenarios の expected が拾う)
    private static let clockSkewMargin: TimeInterval = 5 * 60

    /// この run(runGroup)に属する run ディレクトリの `scenarios/*.json` から集計した記録。
    /// `all` = 記録があった scenarioID 全部、`interrupted` = そのうち `record.interrupted == true`
    /// だったもの(サブ実行が ssh の断・kill 等で終わり、リモート側が「中断」として書いた途中版が
    /// 回収されたケース。M7b)
    struct RecordedScenarios {
        var all: Set<ScenarioUnitKey> = []
        var interrupted: Set<ScenarioUnitKey> = []
    }

    /// **ファイル名でなく JSON の中身で照合する**(日本語ファイル名は NFD 保存で glob・文字列一致が
    /// 静かに外れる実害あり)。呼び手を増やしても scanRuns の走査を2回払わないよう、
    /// all/interrupted は1回の走査でまとめて集計する
    /// - profile: 渡せばその実行プロファイルの記録だけ(複数対象の run = 同じプロジェクトの別プロファイルが同じ ID を書く)
    /// - expected: 渡した ID。**時刻の窓で欠落が出たら窓なしで照合し直す** —— 窓は走査量を絞るだけで、欠落は終了コードを
    ///   左右する(1 / 130)ので、ランナー機の時計が clockSkewMargin より遅れて startedAt が窓の外に出ても正常な結果を欠落と読まない
    static func scanRecordedScenarios(project: TestProject, runGroup: String, since: Date,
                                      profile: String? = nil, expected: [ScenarioUnitKey] = []) -> RecordedScenarios {
        let resultsDir = RunResultsStore.resultsDir(projectRoot: project.rootURL)
        func scan(since window: Date?) -> RecordedScenarios {
            let metas = (window == nil ? windowlessMetas(resultsDir: resultsDir, runGroup: runGroup)
                         : RunResultsStore.scanRuns(resultsDir: resultsDir, since: window, prunesByRunID: true)
                            .filter { $0.runGroup == runGroup })
                .filter { profile == nil || $0.profile == profile }
            var result = RecordedScenarios()
            for meta in metas {
                let runDir = RunResultsStore.runDir(resultsDir: resultsDir, runID: meta.runID)
                for record in RunResultsStore.records(runDir: runDir) {
                    result.all.insert(record.unitKey)
                    if record.interrupted == true { result.interrupted.insert(record.unitKey) }
                }
            }
            return result
        }
        let windowed = scan(since: since.addingTimeInterval(-clockSkewMargin))
        guard expected.contains(where: { !windowed.all.contains($0) }) else { return windowed }
        return scan(since: nil)
    }

    /// 窓なしの走査(results の全月の run.json を読む = 数千件で数秒)は、1つのプロセスの中で (結果フォルダ, runGroup) ごとに1回だけ。
    /// 複数対象の run は同じプロジェクトの対象ごとに照合し直すので、まとめないと中断の後始末が対象の数だけ伸びる。
    /// 呼ばれるのは全部の子が終わった後だけ(その runGroup の記録はもう増えない)
    private static let windowlessMetaCache = LockedValue<[String: [RunMetaRecord]]>([:])

    private static func windowlessMetas(resultsDir: URL, runGroup: String) -> [RunMetaRecord] {
        let key = resultsDir.path + "\u{1}" + runGroup
        if let cached = windowlessMetaCache.withLock({ $0[key] }) { return cached }
        let metas = RunResultsStore.scanRuns(resultsDir: resultsDir, since: nil).filter { $0.runGroup == runGroup }
        windowlessMetaCache.withLock { $0[key] = metas }
        return metas
    }

    /// `all` だけでよい呼び手向け(unrecordedUnits の入力)
    static func recordedUnits(project: TestProject, runGroup: String, since: Date) -> Set<ScenarioUnitKey> {
        scanRecordedScenarios(project: project, runGroup: runGroup, since: since).all
    }

    /// `assigned` のうち `recorded` に無い単位(順序は assigned のまま)。純粋関数(単体テスト対象)
    static func unrecordedUnits(assigned: [ScenarioUnitKey], recorded: Set<ScenarioUnitKey>) -> [ScenarioUnitKey] {
        assigned.filter { !recorded.contains($0) }
    }

    /// 「結果が1件も無かった」ことを知らせる1行(純粋関数。単体テスト対象)。
    /// 5件を超えたら先頭5件 + "…" に切る(負荷テストの実測で1機に11本の割り当ては普通に起きる。
    /// 全件出すとログが埋まる。件数自体は先頭の "N scenario(s)" に必ず出る)
    static func missingResultsLine(machineLabel: String, exitCode: Int32, ids: [ScenarioUnitKey]) -> String {
        let maxListed = 5
        let listed = ids.prefix(maxListed).map(\.description).joined(separator: ", ")
        let suffix = ids.count > maxListed ? ", …" : ""
        return "⚠️ \(machineLabel): \(ids.count) scenario(s) produced no result"
            + " (sub-run exited \(exitCode)): \(listed)\(suffix)"
    }

    /// 「記録はあるが中断されたまま残った」ことを知らせる1行(純粋関数。単体テスト対象)。
    /// missingResultsLine と同じ5件で切る規則。**呼び出し側が exit code 0 では呼ばないこと**
    /// (正常終了で中断記録が残ることは無い想定)
    static func interruptedResultsLine(machineLabel: String, exitCode: Int32, ids: [ScenarioUnitKey]) -> String {
        let maxListed = 5
        let listed = ids.prefix(maxListed).map(\.description).joined(separator: ", ")
        let suffix = ids.count > maxListed ? ", …" : ""
        return "⚠️ \(machineLabel): \(ids.count) scenario(s) were interrupted"
            + " (sub-run exited \(exitCode)): \(listed)\(suffix)"
    }

    private static func estimateText(_ estimatedMs: Double, devices: Int) -> String {
        let perDevice = estimatedMs / Double(max(devices, 1)) / 1000
        return String(format: "est. %.0fs", perDevice)
    }

    private static func printSummary(profileName: String, outcomes: [FleetEntryOutcome], ran: [String: Int]? = nil,
                                     workLeftUnhanded: Bool = false) {
        FleetRunner.log("")
        FleetRunner.log("=== profile \"\(profileName)\" across machines ===")
        // 静的割り当ての偏り(ストラグラー)を再配分機構を作る前に実測で貯める
        let maxDuration = outcomes.map(\.duration).max() ?? 0
        for outcome in outcomes {
            FleetRunner.log(summaryLine(outcome: outcome, ran: ran?[outcome.host], maxDuration: maxDuration,
                                        workLeftUnhanded: workLeftUnhanded))
        }
    }

    /// 機械ごとの1行。**1本も回らなかった機械は exit=0 でも ✅ にしない** —— 供給の失敗(in-app の dylib のビルド失敗等)で
    /// 子が正常終了のまま何も回さない形があった。ただし他の機械が全部消化した結果 0 本だった機械(= 渡せなかった分が残っていない)は
    /// 健全なので ✅ のまま。`ran` = nil は静的割り当て(本数を数えない)
    static func summaryLine(outcome: FleetEntryOutcome, ran: Int?, maxDuration: Double, workLeftUnhanded: Bool) -> String {
        let nothingReached = ran == 0 && workLeftUnhanded
        let mark = outcome.exitCode == 0 && !nothingReached ? "✅" : "❌"
        let count = ran.map { "  ran=\($0)" } ?? ""
        let note = nothingReached ? " (no scenario reached a device)" : ""
        return String(format: "%@ %-20@ exit=%d  %.1fs idle=%.1fs", mark,
                      outcome.host as NSString, outcome.exitCode, outcome.duration,
                      maxDuration - outcome.duration) + count + note
    }
}
