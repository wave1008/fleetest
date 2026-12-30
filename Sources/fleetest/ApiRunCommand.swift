// VSCode拡張等向け機械可読 CLI(fleetest api run)。シナリオを実行し NDJSON(1行1イベント)を
// stdout に流す: runStarted/(workersReady)/ScenarioEvent相当の各種イベント/runFinished 以外は
// 出さない(診断は stderr のみ)。
//
// --profile 指定時はプロファイルを解決してワーカー(iOSブリッジ供給+Android照合。実体は
// ProfileWorkerFactory)を構築する。--dry-run/--debug 以外は RunOrchestrator(FTCore)へ全
// ワーカーを渡し並列実行(fleetest run --profile の ProfileRunner と同じ並列度)。この経路では
// runStarted 直後に workersReady を1回 emit し、各イベントに worker フィールド
// ("<platform>:<デバイス論理名>"。api monitor の monitorDevices.id と同一規則)を付ける。
// --dry-run --profile / --debug は platform に合う最初のワーカー(単体 --dry-run はワーカー
// 無し)で逐次実行し worker フィールドは付けない。--dry-run はワーカー構築自体を省略する。

import ArgumentParser
import Foundation
import FTAndroid
import FTBridgeClient
import FTCore
import FTRemote

struct ApiRunCommand: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "run",
        abstract: "Run scenarios and stream NDJSON events (runStarted -> ScenarioEvent... -> "
            + "runFinished) on stdout. With --profile, runs workers in parallel except for "
            + "--dry-run/--debug. Diagnostics go to stderr only. With --debug, control "
            + "commands from stdin are passed straight through to the runner")

    @OptionGroup var common: RunCommonOptions
    /// 親が観測した台の性質を運ぶ内部フラグ(`RunScenarios` と同じ OptionGroup。ヘルプに出ない)
    @OptionGroup var childTraits: ChildDeviceTraitsOption
    /// 親が送ったビルド済みのシナリオ実行バイナリを受ける内部フラグ(同上。ヘルプに出ない)
    @OptionGroup var prebuilt: ChildPrebuiltScenariosOption

    /// 合成形へ直す: Foundation の `Process` は引数を分解形で子(ssh)へ渡すので、リモートの出力の名前がソースとバイト列で一致しなくなる
    @Option(name: .customLong("scenario"), parsing: .upToNextOption,
            help: "Scenario IDs to run (Class.method; a class name alone runs all of its scenarios). Repeatable, at least one required. @Deleted / @Draft scenarios run only on an exact match",
            transform: { $0.precomposedStringWithCanonicalMapping })
    var scenarios: [String] = []

    /// キーはプロファイル JSON のキーそのもの。`fleetest run` と共有する口(FTCore/RunProfile.swift の
    /// RunProfileSetOverride)。値の型はキーの宣言型に従う(Bool/Int/Double/String。パース失敗は
    /// 型を名指しでエラーにする)。**プロファイルの devices 一覧・供給工程に依存するキー**
    /// (RunProfileDocument.profileOnlyKeys: iosMode/updateWebView/wipeDataOnBloat/
    /// recoverCpuFallbackToGpu/app/slimSimulator/machine/locale/wipeDataThresholdGB)は `--profile` が無いと
    /// エラーにする(黙って無視しない。run() のプロファイル無し分岐)。`record` は devices に
    /// 依存しないのでここでは通すが、この経路(runDirect。RunOrchestrator の録画セッションを
    /// 持たない)では別途エラーにする(run() 参照)。**`--report-dir`/`--default-timeout`/
    /// `--scenario-timeout` と同じキー(reportDir/defaultTimeout/scenarioTimeout)を同時に
    /// 指定するとエラー**(黙ってどちらかを勝たせない。run() 参照)
    @Option(name: .customLong("set"),
            help: ArgumentHelp("Override one field of the run profile document for this run only "
                + "(repeatable): <key>=<value>, where <key> is exactly the run profile JSON key and "
                + "<value> matches that key's type (e.g. --set heal=true --set reportDir=/tmp/out "
                + "--set defaultTimeout=8). Keys that need a run profile's device list/supply pipeline "
                + "(iosMode, updateWebView, wipeDataOnBloat, recoverCpuFallbackToGpu, app, slimSimulator, "
                + "machine, locale, wipeDataThresholdGB, responseMeasurement, responseRepeat) need --profile. The run profile keys "
                + "\"app\"/\"machine\" (an app/machine *profile* name) are unrelated to this command's "
                + "own --app-id/--runner flags (a bundle ID / package name and a dispatch target). "
                + "Cannot combine reportDir/defaultTimeout/scenarioTimeout with the matching "
                + "--report-dir/--default-timeout/--scenario-timeout flag. devices/remoteControl are "
                + "lists/objects and cannot be set this way; edit the run profile JSON instead"))
    var setOverrides: [String] = []

    @Option(name: .customLong("report-dir"),
            help: "Directory to write reports to (defaults to TestProjects/<name>/reports; with --profile it overrides the profile reportDir; a relative --report-dir is relative to the current directory, while a relative reportDir (the profile's, or --set reportDir=, with or without --profile) is relative to the project root). Must not be empty. Cannot combine with --set reportDir=...")
    var reportDir: String?

    @Option(name: .customLong("default-timeout"),
            help: "Default timeout in seconds for assertions such as exist/textIs (decimals allowed, default 5; with --profile the profile defaultTimeout wins). Cannot combine with --set defaultTimeout=...")
    var defaultTimeout: Double?

    @Option(name: .customLong("scenario-timeout"),
            help: "Per-scenario wall-clock timeout in seconds (host-side watchdog; on overrun the child is killed and the scenario fails. Default 600; with --profile the profile scenarioTimeout wins; a scenario's @Test(scenarioTimeout:) wins over both). Cannot combine with --set scenarioTimeout=...")
    var scenarioTimeout: Int?

    @Flag(name: .customLong("dry-run"),
          help: "Record every command without touching a device (for listing and reviewing steps; with --profile it also skips worker construction)")
    var dryRun = false

    @Flag(help: "Accept pause/resume control commands (NDJSON) on stdin (only usable with exactly one --scenario)")
    var debug = false

    @Option(name: .customLong("breakpoint"),
            help: "Breakpoint (<file>:<line>). Only effective with --debug; repeatable")
    var breakpoints: [String] = []

    @Flag(name: .customLong("pause-on-start"),
          help: "Start paused before the first step (only effective with --debug)")
    var pauseOnStart = false

    @Option(name: .customLong("port"),
            help: "Bridge port number (iOS only; cannot be combined with --profile). Can only be given once here — this path has no --profile-less parallel run; use --profile for multiple devices")
    var ports: [UInt16] = []

    /// **用語**(ユーザー決定): machine = 登録簿の名前(このマシンだけのローカル
    /// エイリアス)、host = ホスト名 / IP。解決は RemoteHostRegistry.resolve がどちらの形も受ける
    @Option(name: .customLong("runner"), help: ArgumentHelp(
        "Dispatch this run to a remote runner: a registered machine name (fleetest remote machines) "
        + "or a raw user@host/host. Relays its NDJSON stream. Requires --profile"))
    var runner: String?

    /// `--set` を適用した「デバイスに依存しない実効設定」(FTCore.DeviceIndependentRunSettings)。
    /// **`run()` が先頭で `setOverrides` を検証済みという前提**(不正なトークンなら run() が
    /// 先に投げている)で `try?` にしている ——`--profile` の有無で分かれる複数の実行経路
    /// (runDirect / dispatchApi / dispatchToRemoteHost / runWithProfile 系)がそれぞれ必要とするため
    /// 計算をここへ1つにまとめる(消費側ごとに再実装しない)
    private var noProfileSettings: DeviceIndependentRunSettings {
        RunCommonOptions.noProfileSettings(setOverrides: setOverrides)
    }

    /// **拡張から待てるようにするための口**(RR-18.2 M2)。共有ランナーでは
    /// 「ロックが取れないので失敗しました」を人間が手で押し直す運用になり、そこが摩擦の実体だった。
    /// **奪う口(--force-lock)は足さない** —— 走っているかもしれない他人の run を GUI から
    /// 殺せる導線を作らない
    @Option(name: .customLong("wait-lock"),
            help: ArgumentHelp("Instead of failing fast, poll until the dispatch.lock (this Mac's or a remote host's) is released, "
              + "up to this many seconds (RR-5)"))
    var waitLock: Int?

    @Flag(name: .customLong("performance"),
          help: "Performance-testing mode (requires --profile): if a dead lane cannot be revived before the run starts, fail instead of dropping it and continuing on the remaining lanes. iOS lanes are built before the run starts (no late join) so a missing one is reported before the run, not in the middle of it")
    var performanceMode = false

    /// 引数だけで決まる検査は全部ここに置く(プロジェクト解決やファイル I/O が要るものは run() に残す)。
    /// ArgumentParser は parse 時にこれを呼ぶので、swift build の前・NDJSON を1行も出す前に落ちる
    func validate() throws {
        try RunCommonOptions.rejectZeroPorts(ports)
        try RunCommonOptions.rejectBlankReportDir(reportDir)
        try RunCommonOptions.rejectUnwritableReportDir(reportDir)
        try RunCommonOptions.rejectNegativeWaitLock(waitLock)
        guard !scenarios.isEmpty else {
            throw ValidationError("specify at least one --scenario")
        }
        if debug && scenarios.count != 1 {
            throw ValidationError("--debug can only be used with exactly one --scenario")
        }
        // help は "Only effective with --debug"。黙って流すと指定したブレークポイントが効かない run になる
        if !debug {
            if !breakpoints.isEmpty { throw ValidationError("--breakpoint requires --debug") }
            if pauseOnStart { throw ValidationError("--pause-on-start requires --debug") }
        }
        for location in breakpoints where ScenarioDebugControl.parseLocation(location) == nil {
            throw ValidationError("--breakpoint \(location) is not <file>:<line> (line is a positive integer)")
        }
        try common.validateTargeting(ports: ports)
        // 複数対象の1回実行(RR-8.2)は fleetest run だけ。拡張は1プロファイルずつ起こす
        if common.profiles.count > 1 {
            throw ValidationError("--profile can only be given once here"
                + " (api run starts one profile per run; use `fleetest run --profile … --profile …` for several)")
        }
        // このコマンドの --profile 無し経路(runDirect)は単一接続を逐次に流すだけで、
        // `fleetest run` の runParallel に相当する多重ポート経路を持たない
        if ports.count > 1 {
            throw ValidationError("--port can only be given once here"
                + " (api run has no --profile parallel path; use --profile for multiple devices)")
        }
        try common.validatePerformance(performanceMode: performanceMode, hasFleet: false, acceptsFleet: false)
        // scenarioTimeout はホスト watchdog の秒数(ScenarioHost.watchdogDuration)。
        // 0以下は「即タイムアウト」で意味が無く、`--set scenarioTimeout=` 側の同じ検査
        // (RunProfileSetOverride.parse)と合わせる
        if let scenarioTimeout, scenarioTimeout < 1 {
            throw ValidationError("--scenario-timeout must be a positive number of seconds")
        }
        // defaultTimeout は DSL の検証待ち秒。0 は正当(初回スナップショットだけ = `timeout: 0` と同じ)。
        // 負値・NaN(`Double("nan")` はパース成功する)・無限大は断る(`--set defaultTimeout=` と同じ検査)
        if let defaultTimeout, !(defaultTimeout >= 0 && defaultTimeout.isFinite) {
            throw ValidationError("--default-timeout must be a non-negative, finite number of seconds"
                + " (0 = the first snapshot only, no waiting)")
        }
        // `--wait-lock` に前提条件は無い —— 手元の run も dispatch.lock を取るので待つ相手が居る
        // (理由と経緯は FTRemote.RemoteDispatchFlagPolicy の `--wait-lock` の節。`run` と同じ =
        // 検査を片方だけに置かない)

        try common.validateRunnerAndMachines(runner: runner, hasFleet: false)
        try common.validateToolSync(runner: runner, hasFleet: false)
        try common.validateWorkQueue(broadcast: false, hasFleet: false)
        try common.validateVariants(hasFleet: false)
        // `--set` の検査(型・専用フラグとの衝突・--profile 無し時の profile-only キーと record)は run と共有。
        // この経路(runDirect)は RunOrchestrator を経由せず各シナリオを直接の接続で流すため録画セッションが無い
        // (FTCore.RunProfileDocument.recordNeedsRejecting 参照)
        try common.validateSet(
            setOverrides: setOverrides,
            flagCollisions: [("--report-dir", "reportDir", reportDir != nil),
                             ("--default-timeout", "defaultTimeout", defaultTimeout != nil),
                             ("--scenario-timeout", "scenarioTimeout", scenarioTimeout != nil)],
            hasFleet: false, dryRun: dryRun, hasRecordingSession: false,
            recordRejection: "--set record=true needs --profile"
                + " (without --profile this runs each scenario as an independent connection;"
                + " there is no recording session for --set record to attach to)")
    }

    /// **--profile の読むだけの検証**(`ProfileResolver.resolve` と `--device`/`--device-machine`
    /// の照合)を dispatch lock を取るより前に呼ぶための切り出し —— 打ち間違いを、他人の run の
    /// ロックが空くまで待たせてから言わない(読むだけの判定なのでロックの外で完結する)。
    /// **書き込み**(WorkspaceScaffold.ensure・WorkspaceAppStaging・run フック・供給)はここに
    /// 含めず、ロック取得後に呼び出し側が続きを行う(戻り値の `resolvedAll`/`full` をそのまま
    /// 使い回すので、二重に resolve しない)。
    /// プロファイルのファイルがロック待ちの間に書き換わる可能性は無視する(次の run で気づく程度の
    /// 実害しかなく、待たせてから同じ検証をもう一度払う理由が無い)
    private func resolveProfileDevicesBeforeLock(
        testProject: TestProject, profile: String, profileOverrides: [String: RunProfileSetValue]
    ) throws -> (resolvedAll: ResolvedProfile, full: ResolvedProfile) {
        // --device / --device-machine は ApiRunMachineFanout の子(マシン別サブ実行)が自分のぶんだけを
        // 回すのに使う(ホストで絞らないと別の機械の同名デバイスまで掴む。filteringDevices の宣言)
        let resolution = try common.resolveProfileDevicesBeforeLock(
            project: testProject, profile: profile, overrides: profileOverrides, runner: runner,
            beforeFiltering: { _ in })
        return (resolution.resolvedAll, resolution.full)
    }

    func run() async throws {
        // 子プロセスを1本も起こす前に(供給の adb なども stdin を受け継ぐ)
        if common.linkedToParent { ParentLink.enable() }
        try common.rejectWorkQueueMeasurement(setOverrides: setOverrides)
        // --debug の制御の行を供給の子(adb 等)に読ませない
        if debug { _ = WorkQueueStdin.claim() }
        if common.fleetEntry { RunLockHost.markFleetEntry() }
        if let path = common.lockSocket { RunLockHost.markIssuerSocket(path) }
        InterruptRelay.onFirstInterrupt { RunStoppingMark.write() }
        try await RunExitGuard.run(log: { logStderr($0) }, jobRun: jobRunTarget) { try await runBody(runExit: $0) }
    }

    /// ジョブの行を受け持つ対象(`JobMembership`)。dry-run は受け持たない
    private func jobRunTarget() -> (project: String, profile: String)? {
        dryRun ? nil : (try? ScenarioHost.project(named: common.project).name).map { ($0, common.profile ?? "") }
    }

    private func runBody(runExit: RunExitGuard) async throws {
        // pause等のイベントが既定の全バッファに滞留すると読み手(VSCode拡張)と相互待ちになる
        // (ScenarioRunnerMain.swift の --debug 実装と同じ理由)。--debug 以外も常に行バッファにする
        setvbuf(stdout, nil, _IOLBF, 0)

        // validate() が既に検査済み(--scenario 必須・--debug の単一性・--profile と
        // --platform/--port/--serial/--app-id/--performance の関係・--wait-lock/--runner・
        // `--set` の型・専用フラグとの衝突・--profile 無し時の profile-only キーと record の可否)
        let profileOverrides = try RunProfileSetOverride.parse(setOverrides)
        // **デバイスに依存しない設定は `--profile` の有無に関わらず1つの経路で決まる**
        // (self.noProfileSettings。--profile 経路は `ProfileResolver.resolve(overrides:)` が
        // 同じ上書きをもう一度当てる)
        RunEnvironment.apply(noProfileSettings)

        let testProject = try ScenarioHost.project(named: common.project)
        try common.rejectIfRunnerClone(project: { testProject }, runner: runner, dryRun: dryRun)
        // 親が送ったビルド済みのシナリオ実行バイナリ(あれば)。ビルド・一覧・実行のどれより前に登録する(stdout は NDJSON 専用)
        prebuilt.install(project: testProject, log: { logStderr($0) })

        // NDJSON はここより後でしか出さない(emitLine(ApiRunStartedEvent) 以降)。--runner/全台が
        // リモートのプロファイルはローカルでは何も実行せずリモートの出力を中継するだけなので、
        // 必ずそれより前に分岐する。--runner 明示 + --dry-run は dispatchToRemoteHost が明示的に
        // 拒否する(既存どおり)ため常に解決へ進める一方、自動側(--runner 未指定)は dry-run のとき
        // デバイスの machine を見ない(requireProfileMachine: !dryRun)= ローカルで dry-run が走る
        // **--device の名前が2つ以上の機械に当たるのに、どの機械かを指定していなければ断る**
        // (RunDeviceMachineAmbiguity。`run` と共有する同じ判定 —— 両方に置く規律)。
        // マシン別サブ実行の子は常に --runner/--device-machine を伴うのでここでは断られない
        if !dryRun, let profile = common.profile,
           let message = RunDeviceMachineAmbiguity.rejectionMessage(
               deviceNames: common.devices, runner: runner, deviceMachine: common.deviceMachine,
               allMachines: common.allMachines,
               devices: ProfileResolver.runDeviceMachines(
                   project: testProject, runProfileName: profile, overrides: profileOverrides)) {
            throw ValidationError(message)
        }
        // デバイスが複数の機械にまたがる実行プロファイルは、ホストごとの子プロセス(`fleetest api
        // run --runner <label>`)へ分け、NDJSON を ApiRunMachineFanout が1本へ多重化する
        // (RR-13)。--runner 明示や全台が同じ機械なら nil が返り通常経路のまま。
        // --debug は子プロセスの stdin へ橋渡しする経路が無いため、ここでだけ明示的に拒否する
        // (単一ホストの --runner + --debug は dispatchToRemoteHost が同様に拒否している)
        if !dryRun, let profile = common.profile,
           let groups = try DeviceMachineRunner.plan(
               project: testProject, profileName: profile, explicitHost: runner,
               deviceFilter: common.devices,
               disabledMachines: try MachineEnablement.disabledMachines(config: LocalConfig.load(), environment: ProcessInfo.processInfo.environment),
               overrides: profileOverrides) {
            try common.rejectToolSyncOutsideSingleRemote()
            if debug {
                throw ValidationError(
                    "--debug is not supported with a profile that spans multiple machines"
                    + " (\(groups.map(\.machineLabel).joined(separator: ", ")))")
            }
            let exitCode = try await ApiRunMachineFanout.run(
                project: testProject, profileName: profile, groups: groups, scenarios: scenarios,
                options: ApiRunMachineFanout.Options(
                    setOverrides: profileOverrides, variantNames: common.variantNames, defaultTimeout: defaultTimeout,
                    scenarioTimeout: scenarioTimeout,
                    noLPT: common.noLPT, lptHistoryRuns: common.lptHistoryRuns, performanceMode: performanceMode,
                    remoteDir: common.remoteDir, remoteTimeout: common.remoteTimeout,
                    waitLock: waitLock, reportDir: reportDir))
            if exitCode != 0 { throw ExitCode(exitCode) }
            return
        }
        // **dry-run は送らない**(RemoteDispatchGate の宣言・`fleetest run` と同じ扱い = 注記して
        // ローカルで検証する)。2実装で同じ打鍵の可否を揃える
        if dryRun { try common.rejectToolSyncOutsideSingleRemote() }
        if dryRun, runner != nil {
            ConsoleOut.err("ℹ️ --dry-run touches no device, so --runner is not used"
                  + " (the scenarios are validated locally, from the same source the remote would run)")
            if let runner, let warning = dryRunRunnerWarning(
                runner: runner, entries: LocalConfig.load().remoteHosts ?? []) {
                ConsoleOut.err(warning)
            }
        } else if let dispatch = try resolveEffectiveDispatchTarget(
        explicitTarget: runner, profile: common.profile, project: common.project,
            requireProfileMachine: !dryRun, overrides: profileOverrides) {
            // 中継役をコピーから動かす(手元でビルドしても殺されない。DispatchSelfCopy の規律)
            if !common.linkedToParent { DispatchSelfCopy.reexecIfNeeded(log: { ConsoleOut.err($0) }) }
            try await dispatchToRemoteHost(dispatch, project: testProject)
            return
        }
        // ここから先は手元の run = 揃える・照合する宛先が無い
        try common.rejectToolSyncOutsideSingleRemote()
        // 親とつながった子は、ビルドと供給より前に起動を知らせる(親が開始を決める材料。開始を待つのは流し始める直前)
        ParentLink.announce()

        // バリアントの展開の計画(宣言・`--variant`・`--scenario ID@variant` の検査もロックの前)
        let variantPlan = try RunCommonOptions.variantPlan(
            project: testProject, profile: common.profile, overrides: profileOverrides,
            variantNames: common.variantNames, selectors: scenarios)
        if !dryRun {
            try ScenarioPreflight.rejectUnknownScenarios(
                project: testProject, scenarios: ScenarioSelection.idsStrippingVariants(scenarios), requireSingle: debug)
        }
        // **--profile の読むだけの検証はロックを取るより前**(理由は
        // resolveProfileDevicesBeforeLock の宣言参照)。書き込みはまだ何もしていない
        let preResolvedProfile = try common.profile.map {
            try resolveProfileDevicesBeforeLock(
                testProject: testProject, profile: $0, profileOverrides: profileOverrides)
        }
        // プロファイル無しはアプリの指定(--app-id)が要る。鍵の前に1回だけ断る
        try common.rejectProfilelessRunWithoutApp(hasFleet: false, dryRun: dryRun)

        // **中断(SIGINT/SIGTERM/SIGHUP)の登録は、この Mac のロックを取るより前**(1プロセス1組。
        // .claude/rules/process-lifecycle.md「割り込みの登録(`InterruptRelay.observing`)は手元の dispatch.lock を取る直前」)。recorder はまだ無い
        // (`RunRecorder.begin` はビルド後にしか作れない)ので nil で構築し、後で確定したら
        // `attachRecorder` で繋ぐ(既に中断済みならその場で markInterrupted)。runDirect/
        // runWithProfile/runWithProfileParallel はパラメータで受け取るだけで自分では登録しない
        // (runWithProfileParallel は orchestrator 構築後に attachLateSubscriber で合流する)
        let interruptState = RunInterruptState(recorder: nil)
        let interruptRelay = InterruptRelay.observing { interruptState.requestStop() }
        runExit.stopInterruptRelay = { interruptRelay.stop() }

        // **この Mac のロックを、デバイスにもビルドにも触る前に取る**(`fleetest run` と同じ位置・
        // 同じ理由。ユーザー決定「1つのマシンで同時に複数の run は走らせない」)。
        // ここはワークスペースのステージング・run フック・供給の**すべてより前**で、NDJSON を
        // 1行も出していない地点でもある(取れなければ runStarted 無しで stderr + 非0 = 単機の
        // 事前検証の失敗と同じ形)。`--dry-run` はデバイスに触らないので取らない。
        // **run-lease(デバイスごと)との上下**は `fleetest run` の同じ箇所のコメント参照
        var dispatchLock: LocalDispatchLock.Holder?
        if !dryRun {
            // **待っていることは NDJSON にも出す**(`emitWaiting`。`fleetest run` は渡さない) ——
            // 進行ログは stderr なので、これが無いと「テストを実行」を押した人には実行ログビューが
            // 無言のまま止まって見える(`dispatchWaiting` を入れて潰したかった状態そのもの)。
            // **待機中の中断は上で登録済みの interruptState をそのまま使う**(acquire() が自前で
            // 2つ目の InterruptRelay を立てない)
            dispatchLock = try LocalDispatchLock(
                runGroup: common.runGroup, waitLock: waitLock,
                log: { ConsoleOut.err($0) },
                emitWaiting: LocalDispatchLock.apiRunWaitingEmitter()
            ).acquire(interruptCheck: { interruptState.isStopped })
        }
        runExit.dispatchLock = dispatchLock

        // --debug: stdin を専用スレッドで読み行をそのままランナーへ渡す。ScenarioHost.run が
        // 起動直後に onControl で渡す ScenarioRunControl を待つ必要があるため、繋がるまでの行は DebugStdinRelay が貯める
        var debugOptions: ScenarioDebugOptions?
        if debug {
            let relay = DebugStdinRelay()
            // 親とつながる run では移した fd は親の返事の読み手(ParentLink)のもの = fd 0(/dev/null。即 EOF)を読む
            let lines = FDLineReader(fd: common.linkedToParent ? STDIN_FILENO : WorkQueueStdin.claim())
            let reader = Thread {
                while let line = lines.next() {
                    relay.receive(line)
                }
                // EOF = もう再開を送れる相手がいない。停止中のまま永久に待たせない
                relay.inputClosed()
            }
            reader.name = "fleetest-api-run-control"
            reader.start()
            debugOptions = ScenarioDebugOptions(
                breakpoints: breakpoints, pauseOnStart: pauseOnStart) { control in
                relay.attach(control)
            }
        }

        // --profile の resolve/照合(タイポ等の検証)は上の preResolvedProfile で
        // ロックより前に済んでいる。ここから下は runStarted 送出前の**書き込み**
        // (ワークスペースの雛形・供給の絞り込み)だけを行う
        var resolvedProfile: ResolvedProfile?
        // 台の条件(DR-237): 供給を一覧の後に回すか・その絞り込みの材料(一覧の前に解決した全台・本数の見積り)
        var waitsForListing = false
        var preListing: (full: ResolvedProfile, estimate: Int?, leaseDir: URL?)?
        let injectedDeviceTraits = try childTraits.decoded()
        // dry-run の照合に使うデバイス。**本数で絞る前**(`full`)から取る —— 絞った後だと、明示 ID の指定で
        // 本数ぶんに削られた外のデバイスが照合されず、同じ打鍵で `fleetest run --dry-run` だけが警告した
        var commandCheckDevices: [CommandTargetCheck.Device] = []
        if let (resolvedAll, full) = preResolvedProfile {
            // リモートディスパッチはミラー前のローカル側で別の実装が行う(RemoteRunDispatcher.prepareWorkspace)
            if !dryRun { try ProfileRunner.prepareWorkspace(resolvedAll) { logStderr($0) } }
            // **回す本数を超える台数を用意しない**(ResolvedProfile.limitingDevices)。
            // ここではシナリオ一覧がまだ無い(ビルドと並行に解決するため。下の先行構築のコメント参照)
            // ので、**確定している情報だけ**で絞る —— 明示 ID(`Class.method`)だけの指定なら
            // 1つの ID は高々1本なので本数が決まる。クラス名指定・全件は絞らない
            // (そこは並列度が要る場面で、絞ると遅くなる)。platform はまだ分からないので両方に同じ数を使う
            // (0 = 本数も分からない → nil = 絞らない)
            // **`fleetest run` の `scenarioCounts(_:)`(`@RunOnSingleDevice` / `@RunInOrder` のクラスを1本と数える)をここでは使えない**:
            // `api run` は一覧(`ScenarioInfo`)を得る前にここで供給を始める(`run` も、ビルドが要るときの先行構築は同じ
            // `ApiRun.exactScenarioCount`。一覧が先に取れる `run` の通常経路だけが `scenarioCounts` を通す)。
            // 結果として明示 ID が1台に寄せるクラスを含むときは、必要より多めに台数を用意しうる(余った台は使われずに残る)
            let exactCount = ApiRun.exactScenarioCount(scenarios, variantCount: max(1, variantPlan.variants.count))
            let estimate: Int? = exactCount > 0 ? exactCount : nil
            // dry-run はデバイスに触らないので MCP のデバイスを避ける理由が無い(印を読むと simctl/adb を引き、
            // 「奪う」と嘘の警告を出す)
            let leaseDir = dryRun ? nil : (try? RepoRoot.find())?.appendingPathComponent(".fleetest")
            // 台の条件(DR-237): ソースに宣言があり、一覧の前に台を外すなら、供給は一覧の後(`fleetest run` と同じ入口の関数)。
            // この時点の絞り込みは、前段の確認(lease・開始スクリプトの台の一覧)のための仮の結果で、供給の台は一覧の後に決める
            waitsForListing = !dryRun && debugOptions == nil && ProfileRunner.preListingSupplyStart(
                project: testProject, full: full, iosScenarios: estimate, androidScenarios: estimate,
                broadcast: false, leaseStateDir: leaseDir) == .waitForListing
            preListing = (full: full, estimate: estimate, leaseDir: leaseDir)
            let (resolved, mcpWarnings) = ProfileRunner.limitingDevicesAvoidingMCP(
                full, iosScenarios: estimate, androidScenarios: estimate,
                requirements: [], traits: [:], trim: true, leaseStateDir: leaseDir)
            if waitsForListing {
                logStderr("→ Waiting for the scenario list before preparing the devices (device conditions are declared)")
            } else {
                if resolved.devices.count < full.devices.count {
                    logStderr("→ Using \(resolved.devices.count) of \(full.devices.count) device(s)"
                        + " for \(scenarios.count) scenario(s)")
                }
                for warning in resolved.warnings + mcpWarnings { logStderr("⚠️ \(warning)") }
            }
            RunEnvironment.apply(resolved)
            resolvedProfile = resolved
            commandCheckDevices = full.devices.map(CommandTargetCheck.Device.init)
        }

        // 供給の段階の箱。**サーバーの起動と供給のタスクより前に作る**(段階は入口の writeProgress より前に起きうる。
        // 台帳へ載せるのは writeProgress が書き手を繋いでから)。dry-run/debug では誰も書かない
        let supplyProgress = RunSupplyProgress()

        // run 進捗の記帳(DS-18.1)。**ビルドより前に1本書く** —— 実測でシナリオの
        // swift build から供給の記帳が出るまで ~15秒あり、書かないとその間ボードに1本も出ない。
        // **サーバーの起動(ServicesSession.up)と開始スクリプトより前に書く**(後ろだとその間 run がボードに出ず、
        // マシンが「空き」に見える。DS-18.10)。総本数・レーンはまだ未確定(total: 0・lanes: [])。
        // `runWithProfileParallel` が同じ pid ファイルを上書きする。
        // 条件は androidWorkersTask/iosWorkersTask を起こす条件(下)と同じ = runWithProfileParallel
        // が実際に呼ばれる経路だけに書く。**後始末**: そこへ到達できずに関数を抜けたら控えを消す
        let progressPid = ProcessInfo.processInfo.processIdentifier
        // 書き直しても**入口の時刻のまま**(経過が巻き戻らない)
        let progressStartedAt = ISO8601DateFormatter().string(from: Date())
        let entryProgress = PreparingProgressWriter(
            pid: progressPid, runID: nil, runGroup: nil, issuer: LocalConfig.resolveIssuerId(),
            project: testProject.name, profile: resolvedProfile?.runName, startedAt: progressStartedAt,
            supply: supplyProgress)
        /// **段階は実際にやっていることだけを言う**(ユーザー決定)—— 入口ではまだ
        /// ビルドしていない(`--skip-build` = 機械分担のローカル子なら最後までしない)ので
        /// "preparing" で始め、"building" は `ScenarioHost.build` を挟む間だけ立てて直後に戻す。
        func writeProgress(phase: String) {
            guard resolvedProfile != nil, !dryRun, debugOptions == nil else { return }
            entryProgress.write(phase: phase)
        }
        if resolvedProfile != nil, !dryRun, debugOptions == nil {
            RunProgressLedger.sweep(directory: RunProgressLedger.directory(), startTime: ProcessLiveness.startTime)
            entryProgress.attach()
            writeProgress(phase: "preparing")
        }
        runExit.removeProgress = {
            if resolvedProfile != nil, !dryRun, debugOptions == nil {
                entryProgress.close()
                RunProgressLedger.remove(pid: progressPid, directory: RunProgressLedger.directory())
            }
        }

        // 開始/終了スクリプト(RR-17。ProfileRunner.run と同じ規律 ——
        // デバイスに触る前に撃ち、終了スクリプトは RunExitGuard の片付けで必ず撃つ)。**resolvedAll ではなく
        // 絞り込み後の resolved を渡す**(スクリプトが受け取るデバイス一覧は、この run が実際に
        // 使うデバイスと一致していないと `adb reverse` の宛先がずれる)。
        // **dry-run では撃たない**(`fleetest run` の dry-run 分岐と同じ)—— dry-run は dispatch.lock を取らないので、
        // 走行中の run の依存サービスを run-teardown.sh が落としうる
        // 片付けの順序は `fleetest run` と同じ `SupplyCleanup` の1箇所(走るのは本体の外の RunExitGuard)
        let cleanup = ProfileRunner.SupplyCleanup { logStderr($0) }
        runExit.close = { cleanup.run() }
        // iOS 実機の計測だけ録る xctrace(開始は供給の後・配布の前、止めて結果へ入れるのは run の後。ProfileRunner.run と同じ)
        var responseTrace: ResponseTraceSession?
        defer { responseTrace?.cleanup() }
        if let resolved = resolvedProfile, !dryRun {
            let hookStateDir = (try? RepoRoot.find())?.appendingPathComponent(".fleetest")
            try ProfileRunner.prepareEnvironment(
                resolved: resolved, stateDir: hookStateDir, cleanup: cleanup,
                failureLogDir: reportDir.map { URL(fileURLWithPath: $0) } ?? resolved.reportDir,
                supplyProgress: supplyProgress, interruptState: interruptState) { logStderr($0) }
        }
        // **run-setup.sh の後で中断を見る**(既存の早期失敗と同じ出口 —— 片付けとロックの解放は RunExitGuard)。ここではまだ供給タスクが1つも起きていない
        if interruptState.isStopped {
            throw RunInterruptedBeforeStartError(phase: "the run setup script")
        }

        // **死活確認は開始スクリプトの後**(ProfileRunner.run と同じ順序)。
        // 依存サービスを run-setup.sh が起動する構成では、先に撃つと毎回必ず「到達できない」と
        // 警告することになり、**本当に落ちているときの警告が埋もれる**(受け手からの報告)
        if let resolved = resolvedProfile, !dryRun {
            await BackendHealthCheck.warnIfUnreachable(resolved: resolved) { logStderr($0) }
            // 供給の前に、PosterBoard が落ち続けている Simulator を止める(DS-12.4.5。ProfileRunner.prepareSupply の同じ位置と対)
            await PosterBoardCrashLoopGuard.enforce(log: { logStderr($0) })
        }

        // ワーカー並列実行経路のときだけビルドと並行してワーカー(iOSブリッジ起動/Android照合+
        // インストール)を先行構築する。build/list/selected の解決が途中で throw しても、この Task が
        // 終わってから片付ける(走っている供給の横で終了スクリプト・サービスの停止を撃たない = RunExitGuard)
        // Android(serial 照合+インストール確認=数秒)と iOS(ブリッジ供給=壊れたブリッジの
        // 置き換えで数十秒かかりうる)を分離する。Android は先行ワーカーとして即時実行を開始し、
        // iOS は RunOrchestrator の lateWorkers として供給完了後に合流する(実測: 供給待ちで
        // 全ワーカーの開始が 10s→81s に悪化した対策)。
        // **供給タスクを起こす前にも中断を見る**(まだ何も起こしていないので、androidWorkersTask/
        // iosWorkersTask 自体を作らずに抜けられる)
        if interruptState.isStopped {
            throw RunInterruptedBeforeStartError(phase: "device supply")
        }
        let triageBox = BlankTriageBox()
        // 供給フェーズ(install・凍結triage)の間も run-lease を保つ。RunOrchestrator の lease は
        // シナリオ実行中しか書かれず、その手前に start-device が割り込む穴が空くため
        let supplyLease = ProfileRunner.supplyLeaseHolder(repoRoot: try? RepoRoot.find())
        cleanup.supplyLease = supplyLease
        var startedAndroidTask: Task<[RunWorker], Error>?
        var startedIOSTask: Task<[RunWorker], Never>?
        // 供給を起こしたときの台の性質(参加しなかった台の結論の入力。宣言が無い run は空)
        var plannedTraits: [String: DeviceTraits] = [:]
        // 供給のタスクを起こす(一覧の前 = 今までどおり並行・一覧の後 = 台の条件つきで絞った後)。起こした後の片付けの待ちもここで登録する
        func startSupply(_ resolved: ResolvedProfile, deviceTraits: [String: DeviceTraits]) {
            plannedTraits = deviceTraits
            let shouldStop = runExit.supplyAbandon.shouldStop(interruptState)
            let android = Task {
                for line in ProfileRunner.supplyHeaderLines(profileName: resolved.runName, resolved: resolved) { logSupply(line) }
                // 手順は ProfileSupplyLanes.android の1箇所(fleetest run と同じ関数)。凍結 triage で全台が
                // 除外されたら投げる = run を止める(ユーザー決定: 全滅は異常)
                let workers = try await ProfileSupplyLanes.android(
                    resolved: resolved, deviceTraits: deviceTraits, supplyLease: supplyLease,
                    supplyStage: supplyProgress.reporter,
                    triage: triageBox, isStopped: shouldStop,
                    wipeStatus: { self.emitLine(ApiWipeStatusEvent(device: $0, phase: $1)) }) { logSupply($0) }
                // "🚀 Starting with…" は iOS の合流有無が分かってから1回だけ出す(下の
                // RunStartLine.text 呼び出し。ここで固定文言を出すと iOS 0 台のプロファイルでも
                // 「iOS joins…」と言ってしまう。RunStartLine の宣言参照)
                return workers
            }
            startedAndroidTask = android
            if !resolved.iosDevices.isEmpty {
                startedIOSTask = Task {
                    // 手順は ProfileSupplyLanes.ios の1箇所。失敗は空で返り、全滅の扱いは RunOrchestrator の
                    // 遅延参加(1台も合流しなければ配布を止める)か、performanceMode の LaneGate が決める
                    await ProfileSupplyLanes.ios(
                        resolved: resolved, deviceTraits: deviceTraits, supplyLease: supplyLease,
                        supplyStage: supplyProgress.reporter,
                        triage: triageBox, isStopped: shouldStop) { logSupply($0) }
                }
            }
            let supplyTasks = (android: startedAndroidTask, ios: startedIOSTask)
            runExit.settle = { await ProfileRunner.settleSupplyTasks(android: supplyTasks.android, ios: supplyTasks.ios) }
        }
        if let resolvedProfile, !dryRun, debugOptions == nil, !waitsForListing {
            // 一覧の前は宣言が分からないので、ソースに宣言の文字列があるときだけ観測する(無ければ [:] = 観測しない)
            let traits = DeviceRequirementEntry.traitsForRun(
                injected: injectedDeviceTraits, resolved: resolvedProfile,
                declared: DeviceRequirementEntry.sourcesDeclare(project: testProject))
            startSupply(resolvedProfile, deviceTraits: traits)
        }

        // **ビルドの前にも中断を見る**(走っている供給は isStopped で段の境目に止まる。Task.cancel は撃たない =
        // レーンは cancel を見ず、`try? await Task.sleep` の待ちだけが消えて空回りする)
        if interruptState.isStopped {
            throw RunInterruptedBeforeStartError(phase: "before the scenario build")
        }
        // ビルドはホスト側で 1 回だけ(サブプロセスは自らビルドしない)
        if !common.skipBuild {
            do {
                try ScenarioHost.build(project: testProject, log: { logStderr($0) }, willBuild: {
                    writeProgress(phase: "building")
                    logStderr("→ Building scenarios (\(testProject.name))...")
                })
            } catch {
                throw RunInterruptedBeforeStartError.mappingBuildError(error)
            }
            writeProgress(phase: "preparing")
        } else {
            // 食い違っていても止めない(警告のみ)
            ScenarioHost.warnIfSkipBuildStale(project: testProject) { logStderr($0) }
        }
        // **ビルドの後にも中断を見る**(ビルドの子は `BuildAbort` で止まる。止まる前に終わった回の中断を拾う)
        if interruptState.isStopped {
            throw RunInterruptedBeforeStartError(phase: "after the scenario build")
        }

        // 一覧 → FM の常駐プロセス → 名指しの照合(`fleetest run` と共有)。注記は stderr(stdout は NDJSON 専用)
        let prepared = try await RunPreparation.listAndSelect(
            project: testProject, scenarios: scenarios, dryRun: dryRun,
            fm: resolvedProfile?.fm ?? noProfileSettings.fm,
            ocrTextVisibilityCheck: resolvedProfile?.ocrTextVisibilityCheck ?? noProfileSettings.ocrTextVisibilityCheck,
            log: { logStderr($0) },
            onListFailure: { _ in },
            afterListing: { runHooksClass in
                // プロファイル無しの run とデバッグ実行は beforeRun / afterRun を走らせない(`fleetest run` と同じ。宣言があることだけ言う)
                if runHooksClass != nil, !ParentLink.isLinked {
                    if debugOptions != nil {
                        logStderr(RunWideHookPlan.unsupportedModeLine(mode: "a debug run"))
                    } else if resolvedProfile == nil {
                        logStderr(RunWideHookPlan.unsupportedModeLine(mode: "a run without --profile"))
                    }
                }
            })
        let all = prepared.all
        let runHooksClass = prepared.runHooksClass
        var selected = prepared.selected
        guard !selected.isEmpty else {
            throw ValidationError("nothing to run (every scenario is marked @Deleted or @Draft)")
        }
        // 台の条件(DR-237): 一覧で分かった宣言に合う台を残して絞る。待っていた回はここで供給を始める。
        // 待たなかった回は、一覧の前に外した台が宣言に要らなかったかを確かめる(grep の漏れ・古い --skip-build のバイナリ)
        let requirementSets = selected.compactMap(\.deviceRequirements).filter { !$0.isEmpty }
        if let preListing, !dryRun, debugOptions == nil, let provisional = resolvedProfile {
            if waitsForListing {
                let traits = DeviceRequirementEntry.traitsForRun(
                    injected: injectedDeviceTraits, resolved: preListing.full, declared: !requirementSets.isEmpty)
                let (resolved, mcpWarnings) = ProfileRunner.limitingDevicesAvoidingMCP(
                    preListing.full, iosScenarios: preListing.estimate, androidScenarios: preListing.estimate,
                    requirements: preListing.full.deviceRequirements(of: selected), traits: traits, trim: true, leaseStateDir: preListing.leaseDir)
                if resolved.devices.count < preListing.full.devices.count {
                    logStderr("→ Using \(resolved.devices.count) of \(preListing.full.devices.count) device(s)"
                        + " for \(scenarios.count) scenario(s)")
                }
                for warning in resolved.warnings + mcpWarnings { logStderr("⚠️ \(warning)") }
                RunEnvironment.apply(resolved)
                resolvedProfile = resolved
                startSupply(resolved, deviceTraits: traits)
            } else {
                // 一覧の前に外した台が条件に要ったか・観測していなければここで観測する(`fleetest run` と同じ入口の関数)
                plannedTraits = try ProfileRunner.traitsAfterListing(
                    requirements: requirementSets, full: preListing.full, kept: provisional,
                    observedBeforeListing: plannedTraits, injected: injectedDeviceTraits)
            }
        }
        let androidWorkersTask = startedAndroidTask
        let iosWorkersTask = startedIOSTask
        // クラスの寄せ方(RR-8.3)の選び方の検査(`fleetest run` と同じ関数)。dry-run は掛けない
        // (--debug は掛ける = 拡張の木からのデバッグ実行も途中の1本を断る。RR-8.3)。dry-run は選び方の検査だけ掛ける
        if dryRun {
            try RunPlacementPreflight.checkSelection(selected: selected, all: all)
        } else {
            try RunPlacementPreflight.check(
                selected: selected, all: all, measuresResponse: resolvedProfile?.responseMeasurement ?? false,
                broadcast: false, log: { logStderr($0) })
        }
        // validate() の「ちょうど1本」は引数の個数だけ見る。クラス名・フォルダは解決後に複数本へ展開されるので、ここで本数を見る
        if debug, selected.count != 1 {
            throw ValidationError(ScenarioPreflight.debugNeedsOneScenarioMessage(resolvedCount: selected.count))
        }

        // dry-run/debug は実測にならない(dry-run はデバイス未接続、debug は人間介入前提)ため記録しない。
        // **interruptState はロック取得の直後(setup/供給/ビルドより前)に登録済み** —— ここでは
        // 作った recorder を繋ぐだけ(`attachRecorder`。既に中断済みならその場で markInterrupted)
        let recorder: RunRecorder? = (!dryRun && debugOptions == nil)
            ? RunRecorder.begin(project: testProject, profile: common.profile, trigger: "api",
                                runGroup: common.runGroup,
                                lastResultsDir: LastResultsStore.stateDir(project: testProject,
                                                                          profile: common.profile),
                                declaredVariants: variantPlan.declaredNames,
                                reportDirOverride: reportDir.map { URL(fileURLWithPath: $0) })
            : nil
        if let recorder { interruptState.attachRecorder(recorder) }
        // 計測 run の識別は finish を待たず run.json に書く(殺された run にも残す。ProfileRunner.run と同じ)
        recorder?.recordResponseMeasurement(resolvedProfile.flatMap(ResponseMeasurementPolicy.runInfo(resolved:)))

        // OS 対象外(`@TestClass(platform:)` / `@Test(platform:)`)をキュー投入前に外す。
        // **dry-run では外さない** —— デバイスに触らないので全件を構文検査したい。
        // --platform/--port/--serial 直指定(resolvedProfile == nil)も対象外 ——
        // その経路は「この run が回す OS の集合」を宣言していないので、判定材料が無い
        var declaredNotApplicableCount = 0
        if let resolvedProfile, !dryRun {
            let runPlatforms = Set(resolvedProfile.devices.map(\.platform))
            let applicability = PlatformApplicability.partition(selected,
                                                                runPlatforms: runPlatforms) {
                $0.platform
            }
            for info in applicability.notApplicable {
                let declared = info.platform ?? ""
                let reason = PlatformApplicability.reason(declared: declared,
                                                          runPlatforms: runPlatforms)
                logStderr("→ \(info.id): \(reason)")
                // 単位ごとに記録する(バリアントの無い run は1単位)
                for unit in variantPlan.units(of: [info]) {
                    recorder?.recordSkipped(unit: unit, title: info.title,
                                            platform: declared, worker: nil, reason: reason,
                                            kind: .notApplicable)
                }
            }
            declaredNotApplicableCount = variantPlan.units(of: applicability.notApplicable).count
            selected = applicability.runnable
        }

        // 実行の単位(シナリオ × バリアント)の数。dry-run / debug の逐次実行はバリアントに依らず1本ずつ
        let unitCount = (dryRun || debugOptions != nil) ? selected.count : variantPlan.units(of: selected).count
        // 計測モードは各シナリオを responseRepeat 回回すので、total は展開後の本数(完了イベントの数と揃える)
        let measuredCopies = resolvedProfile.flatMap { $0.responseMeasurement ? $0.responseRepeat : nil } ?? 1
        emitLine(ApiRunStartedEvent(total: unitCount * measuredCopies))
        // 供給フェーズは runStarted より前に走り始めるので、貯めた進行行をここで流す
        Self.supplyRelay.start { Self.writeLineLocked($0) }

        // `--set` の上書きは resolvedProfile(ProfileResolver.resolve)/noProfileSettings
        // (DeviceIndependentRunSettings)のどちらもここへ来る前に当て済みなので、
        // ここで CLI 由来の override を二重に適用しない(run.json には実効値がそのまま乗る)。
        // 供給段の abort 記録(下の catch)にも要るためここで先に計算する(元は outcome 確定後だった)
        // プロファイル無しは runDirect と同じ設定(DeviceIndependentRunSettings)
        let effectiveSettings = ProfileRunner.effectiveSettingsRecord(resolved: resolvedProfile,
                                                                      otherwise: noProfileSettings)

        var outcome: RunOutcome
        do {
            if let resolvedProfile {
                // --dry-run/--debug は単純な逐次実行のまま(worker フィールド無し)。それ以外は
                // RunOrchestrator による並列実行
                if dryRun || debugOptions != nil {
                    outcome = try await runWithProfile(
                        resolved: resolvedProfile, project: testProject, selected: selected,
                        commandCheckDevices: commandCheckDevices,
                        debugOptions: debugOptions, recorder: recorder, interruptState: interruptState)
                } else {
                    let androidWorkers = try await androidWorkersTask!.value
                    // performanceMode では iOS の late join をやめて開始前に起動する。**理由は計測の
                    // 歪みではなくゲートの可視性**(ProfileRunner の同じ箇所のコメント参照)。
                    // iosWorkersTask は既に走っているので新しい実装は要らず、待つタイミングを
                    // 早めるだけ(2つ目の実装を書かない)
                    var eagerIOSWorkers: [RunWorker] = []
                    var effectiveIosWorkersTask = iosWorkersTask
                    if performanceMode, let task = iosWorkersTask {
                        eagerIOSWorkers = await task.value
                        effectiveIosWorkersTask = nil
                    }
                    // performanceMode: 復活できなかったレーンがあれば run を開始せずに失敗する
                    // (既定 false ではここへ来ない=切り離して完走を優先する通常の挙動)
                    if performanceMode {
                        // 中断で用意が空に戻った分をデバイスの不調として残さない
                        if interruptState.isStopped {
                            throw RunInterruptedBeforeStartError(phase: "device supply")
                        }
                        let missingAndroid = LaneGate.missing(
                            expected: resolvedProfile.androidDevices.map(\.name),
                            actual: androidWorkers.compactMap(\.logicalName))
                        let missingIOS = resolvedProfile.iosDevices.isEmpty ? [] : LaneGate.missing(
                            expected: resolvedProfile.iosDevices.map(\.name),
                            actual: eagerIOSWorkers.compactMap(\.logicalName))
                        let missing = missingAndroid + missingIOS
                        if !missing.isEmpty {
                            throw ProfileWorkerFactory.InstallError(
                                message: "performance mode: \(missing.count) device(s) could not be "
                                    + "started (\(missing.joined(separator: ", "))). Fix the devices, "
                                    + "or turn performanceMode off to run on the remaining lanes.")
                        }
                    }
                    // ProfileRunner.run と同じ関数(RunStartLine)で組み立てる。iOS が居ない
                    // プロファイルで「iOS joins…」と言ったり、Android 0 台で Android の行を
                    // 出したりしない(CLAUDE.md「`fleetest run` と `fleetest api run` は2実装」対策)
                    let hasLateIOS = !resolvedProfile.iosDevices.isEmpty && !performanceMode
                    logSupply(RunStartLine.text(
                        androidWorkers: androidWorkers.count, eagerIOSWorkers: eagerIOSWorkers.count,
                        hasLateIOS: hasLateIOS))
                    responseTrace = await ResponseTraceSession.startIfNeeded(resolved: resolvedProfile) { logStderr($0) }
                    outcome = try await runWithProfileParallel(
                        resolved: resolvedProfile, project: testProject, selected: selected, runHooksClass: runHooksClass,
                        variantPlan: variantPlan,
                        workers: androidWorkers + eagerIOSWorkers, iosWorkersTask: effectiveIosWorkersTask,
                        recorder: recorder, supplyLease: supplyLease, supplyProgress: supplyProgress,
                        interruptState: interruptState, plannedTraits: plannedTraits)
                }
            } else {
                outcome = try await runDirect(
                    project: testProject, selected: selected, debugOptions: debugOptions,
                    recorder: recorder, interruptState: interruptState)
            }
        } catch let thrown {
            let error = RunInterruptedBeforeStartError.mappingSupplyError(thrown, interrupted: interruptState.isStopped) { logStderr($0) }
            // 供給段(ワーカー構築・performanceMode のレーン不足等)の例外は run.json を
            // 完了させずに投げていた(finishedAt 無し = results insights が「クラッシュ/強制終了」
            // に誤分類し、割り当て分の記録も0件になっていた)。
            // ここへ来るのは常にシナリオ実行が1本も始まる前(供給・レーン検査の throw だけ)なので、
            // total 分すべて未実行という分かっている事実だけを記録してから rethrow する
            // run-setup.sh やサービスの起動の失敗 = サービスのログも証跡に残す(run の記録があるときだけ)
            if let runDir = recorder?.runDir { cleanup.servicesSession?.saveLogs(to: runDir) { logStderr($0) } }
            recorder?.finish(total: unitCount, passed: 0, failed: unitCount,
                             performanceMode: performanceMode, effectiveSettings: effectiveSettings,
                             setOverrides: profileOverrides.mapValues(\.token),
                             servicesWarnings: cleanup.servicesSession?.warnings ?? [],
                             responseMeasurement: resolvedProfile.flatMap(ResponseMeasurementPolicy.runInfo(resolved:)),
                             interrupted: error is RunInterruptedBeforeStartError,
                             abortReason: error.localizedDescription)
            // `--failed` が拾えるよう、始まらなかった分を直近失敗として残す(`run` の供給段は
            // ProfileRunner.run の defer が同じ記録を書く。**対象外は selected に既に居ない**)
            recorder?.recordLastResultsFailed(variantPlan.units(of: selected))
            throw error
        }

        await responseTrace?.finish(runDir: recorder?.runDir) { logStderr($0) }

        // 並列経路の triage は box 経由(sequential 経路は outcome に設定済みのため二重加算しない)
        let boxTriage = triageBox.get()
        if outcome.blankRepairs.isEmpty { outcome.blankRepairs = boxTriage.repaired }
        if outcome.blankExclusions.isEmpty { outcome.blankExclusions = boxTriage.excluded }
        // workerAnomalies は sequential(直接 outcome へ)と並列(box 経由)が排他的に埋めるので、
        // 加算しても二重にならない(box は sequential 経路では常に空)
        outcome.workerAnomalies += triageBox.getAnomalies()
        // performanceMode: レーン数が run 中に変わっていたら所要時間は計測に使えない
        // (MeasurementValidity の宣言参照。既定モードは判定しない=印を付けない)
        let validity = MeasurementValidity.verdict(
            performanceMode: performanceMode,
            degradedWorkers: outcome.degradedWorkers, blankExclusions: outcome.blankExclusions)
        // 赤の run はサービスのログの末尾も記録へ(ProfileRunner.run と同じ。片付けの前に読む)
        if outcome.failed > 0, let runDir = recorder?.runDir { cleanup.servicesSession?.saveLogs(to: runDir) { logStderr($0) } }
        // effectiveSettings は上(do/catch より前)で計算済み —— 供給段の abort 記録もここを使うため
        // beforeRun の失敗(自分の・親の取りやめ)で1本も流さなかった run は、母数を数えた分(開始前の失敗・対象外)だけにする
        // (流さなかった分を未実行の本数に数えない。0 固定にすると failed > total。RunOrchestrator の summaryTotal と同じ数え方)
        let nothingRan = outcome.beforeRunFailed || outcome.startCancelled != nil
        let slowWorkers = recorder?.finish(total: nothingRan ? outcome.failed + outcome.skipped : unitCount * measuredCopies + declaredNotApplicableCount, passed: outcome.passed, failed: outcome.failed,
                         degradedWorkers: outcome.degradedWorkers,
                         freezeRetries: outcome.freezeRetries,
                         blankRepairs: outcome.blankRepairs,
                         blankExclusions: outcome.blankExclusions,
                         measurementInvalid: validity.invalid,
                         measurementInvalidReasons: validity.reasons,
                         workerAnomalies: outcome.workerAnomalies,
                         performanceMode: performanceMode,
                         effectiveSettings: effectiveSettings,
                         setOverrides: profileOverrides.mapValues(\.token),
                         servicesWarnings: cleanup.servicesSession?.warnings ?? [],
                         responseMeasurement: resolvedProfile.flatMap(ResponseMeasurementPolicy.runInfo(resolved:)),
                         interrupted: outcome.interrupted,
                         abortReason: outcome.abortReason) ?? []
        if let abortReason = outcome.abortReason { logStderr("❌ Run stopped: \(abortReason)") }
        // どのデバイスがどのモードで走ったか(run と同じ文言 = WorkerModeSummary)
        for line in WorkerModeSummary.lines(recorder?.recordedWorkerModes ?? []) { logStderr(line) }
        for line in DegradedWorkerSummary.lines(outcome.degradedWorkers) { logStderr(line) }
        // デバイスそのものが遅いことの観測(SlowWorkerDetector)。自動では何もしない・除外もしない
        for finding in slowWorkers { logStderr(finding.consoleWarning) }
        for line in RetrySummaryLines.lines(requeued: outcome.requeuedRetries,
                                            retryLimitReached: outcome.retryLimitReached) { logStderr(line) }
        if validity.invalid {
            logStderr("⏱️❌ Measurement invalid: this run's timing cannot be used for performance"
                + " comparisons (\(validity.reasons.joined(separator: "; ")))")
        }
        // 書き戻しは finished の前(拡張は finished で通知を出し、利用者は直後に差分を開く)
        if let recorder {
            HealSourceWriteBack.run(records: RunResultsStore.records(runDir: recorder.runDir),
                                    project: testProject) { logStderr($0) }
        }
        emitLine(ApiRunFinishedEvent(passed: outcome.passed, failed: outcome.failed,
                                     skipped: outcome.skipped + (nothingRan ? 0 : declaredNotApplicableCount),
                                     testSeconds: outcome.testSeconds,
                                     scenarioTotalSeconds: outcome.scenarioTotalSeconds,
                                     runID: recorder?.runID))
        // 保持容量の掃除は**背景の別プロセスで**(テストの実行時間に含めない)。**失敗時の throw より
        // 前**(赤い run でも起こす)。記録しない run(dry-run / debug)では起こさない。
        // stdout は NDJSON 専用なので1行は stderr へ
        if let recorder {
            RunCompletionSweep.spawn(activeRunID: recorder.runID) { logStderr($0) }
        }

        // 親の取りやめ(beforeRun の失敗)で1本も流さなかった子は赤として終わる(失敗の数には数えない)
        if outcome.failed > 0 || nothingRan {
            throw ExitCode(1)
        }
    }

    // MARK: - --runner(拡張連携用 NDJSON 中継。RR-3・RR-12)

    /// リモート `fleetest api run` の NDJSON を stdout へそのまま中継する。stdin 制御系
    /// (--debug)・ローカル専用系(--dry-run 等)はリモートでは意味を持たない/中継されないため
    /// 併用不可にする。--profile は既存の platform/port/serial 排他チェックで担保済みなので
    /// ここでは個別に確認しない
    /// 親(機械分担)から受けた台の性質を、向こうの run へ中継する形(検査して素の JSON のまま。受けていなければ nil)
    private func deviceTraitsToRelay() throws -> String? {
        _ = try childTraits.decoded()
        return childTraits.raw
    }

    private func dispatchToRemoteHost(_ dispatch: EffectiveDispatchTarget, project: TestProject) async throws {
        guard let profile = common.profile else {
            throw ValidationError("--runner requires --profile")
        }
        // machineScopedDeviceFilter と dispatcher.dispatchApi の両方が同じ上書きを見る必要がある
        // (欠陥②。片方だけに通すと別マシンのデバイスを解決しつつ元マシンへ中継する)
        let dispatchOverrides = try RunProfileSetOverride.parse(setOverrides)
        if debug {
            throw ValidationError("--debug is not supported with --runner")
        }
        if !breakpoints.isEmpty {
            throw ValidationError("--breakpoint is not supported with --runner")
        }
        if pauseOnStart {
            throw ValidationError("--pause-on-start is not supported with --runner")
        }
        // 拒否 or 注記の分岐は FTRemote.RemoteDispatchFlagPolicy に委譲(欠陥1)。VSCode 拡張は
        // 設定 fleetest.buildBeforeRun: false のとき常に --skip-build を送るため、実行プロファイル
        // 由来の自動ディスパッチ(origin = .autoDispatch)にそのまま適用すると、利用者が打っていない
        // フラグを理由に必ず落ちる。自動側は注記のみで無視する(リモートは常に自前でビルドする)
        let origin = dispatch.origin
        if reportDir != nil {
            try applyFlagPolicy(RemoteDispatchFlagPolicy.rejected(flag: "--report-dir", origin: origin))
        }
        if common.skipBuild {
            try applyFlagPolicy(RemoteDispatchFlagPolicy.skipBuild(origin: origin))
        }

        // stdout は NDJSON 専用の契約なので、告知・揃えの進行は stderr へ出す
        let prepared = try common.prepareRemoteDispatch(dispatch, profile: profile, overrides: dispatchOverrides,
                                                        toStderr: true,
                                                        project: { project })
        var dispatcher = RemoteRunDispatcher(
            host: prepared.resolved.hostSpec, remoteDirRaw: prepared.resolved.remoteDirRaw,
            localRepoRoot: prepared.localRoot,
            mode: .apiRun, hostLabel: dispatch.rawTarget, toolRev: common.toolRev)
        dispatcher.waitLock = waitLock
        dispatcher.runLineObserver = RunLineCounts.observer
        let exitCode = try await dispatcher.dispatchApi(
            project: prepared.project, profile: profile, scenarios: scenarios,
            deviceNames: prepared.devices, deviceMachine: prepared.deviceMachine,
            setOverrides: dispatchOverrides,
            noLPT: common.noLPT, lptHistoryRuns: common.lptHistoryRuns,
            performanceMode: performanceMode,
            defaultTimeout: defaultTimeout, scenarioTimeout: scenarioTimeout.map(Double.init),
            workQueue: common.workQueue,
            runMemoLink: common.runMemoLink, fleetEntry: common.fleetEntry,
            lockSocket: common.lockSocket, lockControlSocket: common.lockControlSocket,
            remoteTimeoutSeconds: common.remoteTimeout, runGroup: common.runGroup,
            variantNames: common.variantNames, deviceTraitsJSON: try deviceTraitsToRelay())
        if exitCode != 0 {
            throw ExitCode(exitCode)
        }
    }

    // MARK: - --platform/--port/--serial 直接指定(--profile 未指定)

    private func runDirect(project: TestProject, selected: [ScenarioInfo],
                           debugOptions: ScenarioDebugOptions?,
                           recorder: RunRecorder?, interruptState: RunInterruptState) async throws -> RunOutcome {
        let effectivePlatform = FTCore.DeviceTargetConsistency.defaultPlatform(
            explicit: common.platform, gaveIOSTarget: !ports.isEmpty, gaveAndroidTarget: common.serial != nil)
        // Android の宛先は1回決める(serial 省略で複数台なら断る = 生の adb エラーにしない。`fleetest run` と同じ)。
        // dry-run はデバイスに触らないので決めない
        let serial = !dryRun && selected.contains(where: { ($0.platform ?? effectivePlatform) == "android" })
            ? try DirectAndroidSerial.resolve(explicit: common.serial, names: .cliRun) : common.serial
        let workspaceRoot = ProfileResolver.profilelessWorkspaceRoot(project: project)
        // count<=1 は validate() が既に保証済み(--port を2回以上渡すと弾く)
        let effectivePort = ports.first ?? BridgeAPI.defaultPort
        // `--report-dir`/`--default-timeout`/`--scenario-timeout` が優先(run() が両方指定を
        // 既にエラーにしている)。次点は `--set reportDir=`/`defaultTimeout=`/`scenarioTimeout=`
        // レポート先を明示しない dry-run は一時ディレクトリへ書かせて捨てる(`fleetest run --dry-run` と同じ。ApiRun.dryRunDiscardDir)
        let dryRunReportDir = ApiRun.dryRunDiscardDir(dryRun: dryRun, reportDirFlag: reportDir, setOverrides: setOverrides,
                                                      profileReportDir: nil)
        defer { dryRunReportDir.map { try? FileManager.default.removeItem(at: $0) } }
        let reportDirPath = dryRunReportDir?.path
            ?? reportDir ?? noProfileSettings.reportDir.map { ProfileResolver.reportDirectory($0, project: project).path }
            ?? project.reportsDir.path
        let effectiveDefaultTimeout = defaultTimeout ?? noProfileSettings.defaultTimeout
        let effectiveScenarioTimeout = scenarioTimeout ?? noProfileSettings.scenarioTimeout

        // homeOnStart は「run 開始時に1回」の予防措置(ProfileWorkerFactory.pressHomeOnStart)。
        // この経路には ProfileRunner のような常設ワーカー一覧が無いので、実際に使う platform 分の
        // 使い捨てワーカーをここで1回だけ組んで渡す(ループ側の実行用インスタンスとは別物)。
        // dry-run はデバイスに触らないので撃たない
        // `--port` 直指定の Simulator の udid(ブリッジの /status の申告)。`fleetest run` の resolveUdid と同じ目的 ——
        // 渡さないと子の connection に udid が無く、udid を鍵にする処理(simctl 経由の操作・デバイスの印)が効かない
        let iosUdid: String? = dryRun ? nil
            : (Set(selected.map { $0.platform ?? effectivePlatform }).contains("ios")
               ? await PortDirectIOSTarget(port: effectivePort).reportedSimulatorUDID() : nil)
        if !dryRun, debugOptions == nil {
            let platformsInUse = Set(selected.map { $0.platform ?? effectivePlatform })
            var primingWorkers: [RunWorker] = []
            if platformsInUse.contains("ios") {
                // 宛先・token・実機判定は記録から(PortDirectIOSTarget。`fleetest run` と同じ判定)
                primingWorkers.append(
                    PortDirectIOSTarget(port: effectivePort).makeWorker(label: "ios", simulatorUDID: iosUdid))
            }
            if platformsInUse.contains("android"), let driver = try? AndroidDriver(serial: serial) {
                primingWorkers.append(RunWorker(
                    label: "android", platform: "android", driver: driver,
                    connection: DriverConnection(platform: "android", serial: serial),
                    deviceKind: nil))
            }
            await ProfileWorkerFactory.prepareDevicesOnStart(
                primingWorkers, homeOnStart: noProfileSettings.homeOnStart) { logStderr($0) }
        }

        var settings = ApiRun.withDryRunFM(ScenarioExecutionSettings(noProfileSettings), dryRun: dryRun)
        if let effectiveDefaultTimeout { settings.tunables.defaultTimeout = effectiveDefaultTimeout }
        settings.scenarioTimeout = effectiveScenarioTimeout

        // SIGINT/SIGTERM を受けたら、次のシナリオへ進まず・今動いている子を SIGTERM してから
        // 普通に return する(呼び出し元 run() の通常の完了経路 = recorder.finish/RunCompletionSweep
        // をそのまま通す。新しい分岐を足さない)。**登録は呼び出し元(run())が supply の前に
        // 済ませている** —— ここでは新しく登録しない(interruptState を受け取るだけ)

        var passedCount = 0
        var failedCount = 0
        var skippedCount = 0
        var timing = ScenarioTimingTracker()
        // --port 直指定のデバイスは platform ごとに1台(ios = --port・android = --serial)
        let deviceSessions = RunDeviceSessionBook()
        // run 全体のロック(RR-8.5)。待ちの上限は対象の最長の実効 scenarioTimeout(@Test の値を含む)
        defer { deviceSessions.shared.locks.stop() }
        deviceSessions.shared.locks.configure(project: project, scenarioTimeouts: selected.map(\.scenarioTimeout),
                                              settingsTimeout: effectiveScenarioTimeout) { logStderr($0) }
        // クラスの寄せ方(RR-8.3): 並べ替えと @RunInOrder の失敗の後の扱い。dry-run / --debug には掛けない
        let orderedSelected = dryRun || debugOptions != nil ? selected : SequentialPlacementGate.ordered(selected)
        var placementGate = SequentialPlacementGate()
        for (index, info) in orderedSelected.enumerated() {
            if interruptState.isStopped {
                // 始まらなかった分を記録して失敗に数える(RunRecorder.recordInterruptedBeforeStart)
                let notStarted = Array(orderedSelected[index...])
                recorder?.recordInterruptedBeforeStart(notStarted.map { ($0, nil) }, defaultPlatform: effectivePlatform)
                failedCount += notStarted.count
                break
            }
            let scenarioPlatform = info.platform ?? effectivePlatform
            if !dryRun, debugOptions == nil, let reason = placementGate.skipReason(for: info, variant: nil) {
                recorder?.recordSkipped(unit: info.unitKey(variant: nil), title: info.title, platform: scenarioPlatform,
                                        worker: nil, reason: reason, kind: .earlierTestFailed)
                logStderr("❌ \(info.id): \(reason)")
                failedCount += 1
                continue
            }
            let connection = scenarioPlatform == "android"
                ? DriverConnection(platform: "android", serial: serial)
                // 宛先・実機判定は記録から引く(PortDirectIOSTarget。`fleetest run` と同じ判定)
                : PortDirectIOSTarget(port: effectivePort).connection(simulatorUDID: iosUdid)
            // 直指定の worker は `fleetest run` と同じ名前(Android = "android:<serial>"・iOS = "ios:<port>" = `RunScenarios.directIOSLabel`)。serial 無しの Android は nil
            let directWorker: String? = dryRun ? nil
                : (scenarioPlatform == "android" ? serial.map { "android:\($0)" } : RunScenarios.directIOSLabel(port: effectivePort))
            let recording = recorder.map {
                ScenarioRecording(recorder: $0, worker: directWorker, title: info.title,
                                  humanOperationsStateDir: HumanOperationStateDir.current)
            }

            // 台の条件(@RequiresDevice / @ExcludesDevice)。RunOrchestrator を通らないのでここで照合する。dry-run は外さない(全件を構文検査する)
            let gate: DirectRunDeviceGate.Verdict = dryRun ? .run
                : DirectRunDeviceGate.verdict(info.deviceRequirements, connection: connection,
                                              androidPhysical: DirectAndroidPhysical.of(connection, requirements: info.deviceRequirements),
                                              observed: DirectObservedTraits.of(connection, requirements: info.deviceRequirements),
                                              label: directWorker ?? scenarioPlatform)
            switch gate {
            case .run:
                break
            case .unchecked(let reason):
                var note = ScenarioEvent(kind: "log")
                note.scenario = info.id
                note.message = "⚠️ the device requirement could not be checked on this device (\(reason)); running it on the device given on the command line"
                writeLine(note.encodedLine())
            case .notApplicable(let reason):
                var started = ScenarioEvent(kind: "scenarioStarted")
                started.scenario = info.id
                started.title = info.title
                started.platform = scenarioPlatform
                // 理由は notApplicableReason だけで運ぶ(拡張が自分で行を出す。log でも出すと2回並ぶ = RunOrchestrator と同じ形)
                var finished = ScenarioEvent(kind: "scenarioFinished")
                finished.scenario = info.id
                finished.title = info.title
                finished.passed = true
                finished.notApplicableReason = reason
                writeLine(started.encodedLine())
                writeLine(finished.encodedLine())
                recorder?.recordSkipped(unit: info.unitKey(variant: nil), title: info.title, platform: scenarioPlatform,
                                        worker: directWorker, reason: reason, kind: .notApplicable)
                placementGate.record(info, variant: nil, passed: true)
                skippedCount += 1
                continue
            }

            let scenarioStart = Date()
            var declaredNotApplicable = false
            let passed = await ScenarioHost.run(
                project: project, scenarioID: info.id, variant: nil, connection: connection, workspaceRoot: workspaceRoot,
                deviceSession: deviceSessions.session(for: scenarioPlatform),
                classHasBeforeAll: info.beforeAll,
                scenarioTimeoutOverride: info.scenarioTimeout,
                settings: settings, reportDir: reportDirPath,
                dryRun: dryRun, debug: debugOptions, recording: recording,
                appBundleID: common.appID,
                registerChildProcess: { interruptState.registerChildProcess($0) },
                classCarry: ClassCarryRequest(info: info, variant: nil, holdsOrientation: false)) { event in
                // host 発の log イベント等、scenario 未設定のものは現在のシナリオ ID を補う
                var event = event
                if event.scenario == nil { event.scenario = info.id }
                if event.kind == "scenarioFinished", event.notApplicableReason != nil {
                    declaredNotApplicable = true
                }
                writeLine(ApiRun.withoutDiscardedReportPath(event, discarded: dryRunReportDir != nil).encodedLine())
            }
            let scenarioEnd = Date()
            timing.recordSequential(start: scenarioStart, finish: scenarioEnd)
            placementGate.record(info, variant: nil, passed: passed)
            if passed && declaredNotApplicable { skippedCount += 1 }
            else if passed { passedCount += 1 } else { failedCount += 1 }
        }
        // この経路は向きを持ち越さない(`holdsOrientation: false`)= 黙って向きの違う緑にしない
        if !dryRun, ClassCarryRequest.losesOrientationBetweenTests(
            selected.map { ($0, nil) }, orientationSet: ResolvedVariant?.none.childOrientation(fallback: settings.orientation) != nil) {
            logStderr("⚠️ a run without --profile does not keep the orientation between the tests of a @RunInOrder class:"
                + " a test that does not call launchApp() or restartApp() runs in the device's own orientation (a run with --profile keeps it)")
        }
        // @RunInOrder の持ち越し(ClassDisplayCarry.swift)は中断でも解く
        for scenarioPlatform in Set(selected.map { $0.platform ?? effectivePlatform }).sorted() {
            (ScenarioHost.releaseDisplayCarry(deviceSession: deviceSessions.session(for: scenarioPlatform),
                                              interrupted: interruptState.isStopped) ?? []).forEach(logStderr)
        }
        // デバイスの仕事が終わった後の tearDownDevice(結果は NDJSON の契約に載せず stderr へ)
        if !interruptState.isStopped {
            for scenarioPlatform in Set(selected.map { $0.platform ?? effectivePlatform }).sorted() {
                let connection = scenarioPlatform == "android"
                    ? DriverConnection(platform: "android", serial: serial)
                    : PortDirectIOSTarget(port: effectivePort).connection(simulatorUDID: iosUdid)
                for outcome in await ScenarioHost.runDeviceTearDowns(
                    project: project, connection: connection, workspaceRoot: workspaceRoot,
                    deviceSession: deviceSessions.session(for: scenarioPlatform),
                    settings: settings, reportDir: reportDirPath, dryRun: dryRun,
                    appPath: nil, appName: nil, appBundleID: common.appID,
                    registerChildProcess: { interruptState.registerChildProcess($0) }) {
                    logStderr(ScenarioHost.describe(outcome.droppingReportPath(dryRunReportDir != nil)))
                }
            }
            for outcome in await ScenarioHost.runAfterAlls(
                project: project, workspaceRoot: workspaceRoot, shared: deviceSessions.shared,
                target: { _, platforms in
                    let platform = platforms.sorted().first ?? effectivePlatform
                    return ScenarioHost.LifecycleTarget(
                        connection: platform == "android"
                            ? DriverConnection(platform: "android", serial: serial)
                            : PortDirectIOSTarget(port: effectivePort).connection(simulatorUDID: iosUdid),
                        appPath: nil, appName: nil, appBundleID: common.appID)
                },
                settings: settings, reportDir: reportDirPath, dryRun: dryRun,
                registerChildProcess: { interruptState.registerChildProcess($0) }) {
                logStderr(ScenarioHost.describe(outcome.droppingReportPath(dryRunReportDir != nil)))
            }
        }
        return RunOutcome(passed: passedCount, failed: failedCount, skipped: skippedCount,
                          testSeconds: timing.testSeconds,
                          scenarioTotalSeconds: timing.scenarioTotalSeconds,
                          interrupted: interruptState.isStopped)
    }

    // MARK: - --profile 指定

    /// resolved のワーカーを構築し、各シナリオを platform に合う最初のワーカーで逐次実行する
    /// (ProfileRunner と違い並列化しない)。--dry-run はワーカー構築自体を省略し、
    /// defaultTimeout/heal の反映だけ行って NullDriver で流す
    /// - commandCheckDevices: dry-run でコマンドと照合するデバイス(本数で絞る前のプロファイルの全台)
    private func runWithProfile(
        resolved: ResolvedProfile, project: TestProject,
        selected: [ScenarioInfo], commandCheckDevices: [CommandTargetCheck.Device],
        debugOptions: ScenarioDebugOptions?,
        recorder: RunRecorder?, interruptState: RunInterruptState
    ) async throws -> RunOutcome {
        let profileName = resolved.runName
        let workspaceRoot = resolved.effectiveWorkspaceRoot
        // `--set` の上書きは ProfileResolver.resolve が resolved.fm へ当て済み(二重適用しない)
        let fm = resolved.fm
        // dry-run は FM を使わないため警告(と実呼び出し ~1s)を抑止する
        var fmForWarning = fm
        if dryRun { fmForWarning.enabled = false }
        await ProfileRunner.warnIfFMDegraded(fm: fmForWarning) { logStderr($0) }
        let dryRunReportDir = ApiRun.dryRunDiscardDir(
            dryRun: dryRun, reportDirFlag: reportDir, setOverrides: setOverrides,
            profileReportDir: ApiRun.declaredProfileReportDir(resolved, project: project))
        defer { dryRunReportDir.map { try? FileManager.default.removeItem(at: $0) } }
        let reportDirPath = (dryRunReportDir ?? reportDir.map { URL(fileURLWithPath: $0) } ?? resolved.reportDir).path

        let triageBox = BlankTriageBox()
        var workers: [RunWorker] = []
        // 供給フェーズ(install・凍結triage)の間も run-lease を保つ(理由は並列経路の同処理を参照)
        let supplyLease = ProfileRunner.supplyLeaseHolder(repoRoot: try? RepoRoot.find())
        defer { supplyLease?.release() }
        if !dryRun {
            for line in ProfileRunner.supplyHeaderLines(profileName: profileName, resolved: resolved) { logSupply(line) }
            // 手順は並列経路と同じ ProfileSupplyLanes を順に呼ぶ(この経路は --debug の単発実行で、
            // 遅延参加が無いので iOS も開始前に待つ)。台帳へは記帳しないので supplyStage は渡さない
            // --debug の単発(逐次)実行は台の条件で配らない(RunOrchestrator を通らない)ので性質は運ばない
            workers = try await ProfileSupplyLanes.android(
                resolved: resolved, deviceTraits: [:], supplyLease: supplyLease, supplyStage: nil, triage: triageBox,
                isStopped: { interruptState.isStopped },
                wipeStatus: { self.emitLine(ApiWipeStatusEvent(device: $0, phase: $1)) }) { logSupply($0) }
            if !resolved.iosDevices.isEmpty {
                let ios = await ProfileSupplyLanes.ios(
                    resolved: resolved, deviceTraits: [:], supplyLease: supplyLease, supplyStage: nil, triage: triageBox,
                    isStopped: { interruptState.isStopped }) { logSupply($0) }
                // 全滅は異常として止める(並列経路の遅延参加と同じ文)
                if ios.isEmpty {
                    throw ProfileWorkerFactory.InstallError(message: RunOrchestrator.lateJoinAbortReason(platforms: ["ios"]))
                }
                workers += ios
            }
        }
        let blankTriage = triageBox.get()
        let preRunAnomalies = triageBox.getAnomalies()

        // シナリオが platform 未指定のときの既定 platform(台数の見積り・並列経路と同じ規則。
        // dry-run はワーカーを構築しないので、どちらもデバイス構成から決める)
        let defaultPlatform = resolved.undeclaredScenarioPlatform

        // 中断時は次のシナリオへ進まず、今動いている子を SIGTERM してから普通に return する
        // (呼び出し元 run() の通常の完了経路をそのまま通す。runDirect と同じ形)。
        // **登録は呼び出し元(run())が supply の前に済ませている**(このコメントより上の
        // buildWorkersWithFrontLoadedLease/triage/install がまさにその供給フェーズ)

        var passedCount = 0
        var failedCount = 0
        var skippedCount = 0
        var timing = ScenarioTimingTracker()
        // ワーカー(デバイス)ごとに1つ。dry-run はデバイスが無いので platform ごと
        let deviceSessions = RunDeviceSessionBook()
        // セッション鍵 → 片付けに使う接続と platform(ループの後の tearDownDevice 用)
        var sessionTargets: [String: (connection: DriverConnection, platform: String)] = [:]
        for (index, info) in selected.enumerated() {
            if interruptState.isStopped {
                // 始まらなかった分を記録して失敗に数える(RunRecorder.recordInterruptedBeforeStart)
                let notStarted = Array(selected[index...])
                recorder?.recordInterruptedBeforeStart(notStarted.map { ($0, nil) }, defaultPlatform: defaultPlatform)
                failedCount += notStarted.count
                break
            }
            let scenarioPlatform = info.platform ?? defaultPlatform

            let connection: DriverConnection
            let recordingWorker: String?
            let sessionKey: String
            if dryRun {
                connection = DriverConnection(platform: scenarioPlatform)
                recordingWorker = nil
                sessionKey = scenarioPlatform
            } else if let worker = workers.first(where: { $0.platform == scenarioPlatform }) {
                connection = worker.connection
                sessionKey = BroadcastPlan.laneKey(of: worker)
                // id 形式は workersReadyInfo/workerID(runWithProfileParallel)と同一規則
                recordingWorker = "\(worker.platform):\(worker.logicalName ?? worker.label)"
            } else {
                let workerList = workers.isEmpty
                    ? "none" : workers.map(\.label).joined(separator: ", ")
                let reason = "no worker matches platform \"\(scenarioPlatform)\""
                    + " (workers in profile \(profileName): \(workerList))"
                logStderr("⚠️ \(info.id): \(reason)")
                emitMissingWorkerFailure(info: info, reason: reason)
                recorder?.recordSkipped(unit: info.unitKey(variant: nil), title: info.title,
                                        platform: scenarioPlatform, worker: nil, reason: reason)
                failedCount += 1
                continue
            }
            let recording = recorder.map {
                ScenarioRecording(recorder: $0, worker: recordingWorker, title: info.title,
                                  humanOperationsStateDir: HumanOperationStateDir.current)
            }
            sessionTargets[sessionKey] = (connection, scenarioPlatform)

            let scenarioStart = Date()
            // この経路(--dry-run/--debug)は installHandler(RPC)を配線しない — dry-run はデバイスに
            // 触らず installApp() 自体を通過しない、debug は人間介入前提の単発実行のため。appPath だけ
            // フォールバックとして渡し、installApp() 引数省略時に子が直接インストールできるようにする
            var declaredNotApplicable = false
            var dryRunSteps: [CommandTargetCheck.Step] = []
            let passed = await ScenarioHost.run(
                project: project, scenarioID: info.id, variant: nil, connection: connection, workspaceRoot: workspaceRoot,
                deviceSession: deviceSessions.session(for: sessionKey),
                classHasBeforeAll: info.beforeAll,
                scenarioTimeoutOverride: info.scenarioTimeout,
                settings: ApiRun.withDryRunFM(ScenarioExecutionSettings(resolved), dryRun: dryRun),
                reportDir: reportDirPath,
                dryRun: dryRun,
                debug: debugOptions, recording: recording,
                appPath: dryRun ? nil : resolved.apps[scenarioPlatform]?
                    .packagePath(physical: connection.physical),
                appName: resolved.apps[scenarioPlatform]?.appName,
                appBundleID: resolved.apps[scenarioPlatform]?.bundleID,
                registerChildProcess: { interruptState.registerChildProcess($0) },
                classCarry: ClassCarryRequest(info: info, variant: nil, holdsOrientation: false)) { event in
                var event = event
                if event.scenario == nil { event.scenario = info.id }
                if event.kind == "scenarioFinished", event.notApplicableReason != nil {
                    declaredNotApplicable = true
                }
                if dryRun, let step = DryRunTargetWarnings.step(from: event) { dryRunSteps.append(step) }
                writeLine(ApiRun.withoutDiscardedReportPath(event, discarded: dryRunReportDir != nil).encodedLine())
            }
            if dryRun {
                // `fleetest run --dry-run --profile` と同じ照合・同じ文(NDJSON の契約には足さない)
                for line in DryRunTargetWarnings.lines(
                    scenarioID: info.id,
                    findings: CommandTargetCheck.findings(
                        steps: dryRunSteps, platform: scenarioPlatform,
                        devices: commandCheckDevices)) {
                    logStderr(line)
                }
            }
            let scenarioEnd = Date()
            timing.recordSequential(start: scenarioStart, finish: scenarioEnd)
            if passed && declaredNotApplicable { skippedCount += 1 }
            else if passed { passedCount += 1 } else { failedCount += 1 }
        }
        // この経路は向きを持ち越さない(`holdsOrientation: false`)= 黙って向きの違う緑にしない(MCP の ft_run_scenario と同じ)
        if !dryRun, ClassCarryRequest.losesOrientationBetweenTests(
            selected.map { ($0, nil) },
            orientationSet: ResolvedVariant?.none.childOrientation(fallback: ScenarioExecutionSettings(resolved).orientation) != nil) {
            logStderr("⚠️ --debug does not keep the orientation between the tests of a @RunInOrder class:"
                + " a test that does not call launchApp() or restartApp() runs in the device's own orientation (a run without --debug keeps it)")
        }
        // @RunInOrder の持ち越し(ClassDisplayCarry.swift)は中断でも解く
        for key in sessionTargets.keys.sorted() {
            (ScenarioHost.releaseDisplayCarry(deviceSession: deviceSessions.session(for: key),
                                              interrupted: interruptState.isStopped) ?? []).forEach(logStderr)
        }
        if !interruptState.isStopped {
            for key in sessionTargets.keys.sorted() {
                guard let target = sessionTargets[key] else { continue }
                for outcome in await ScenarioHost.runDeviceTearDowns(
                    project: project, connection: target.connection, workspaceRoot: workspaceRoot,
                    deviceSession: deviceSessions.session(for: key),
                    settings: ApiRun.withDryRunFM(ScenarioExecutionSettings(resolved), dryRun: dryRun),
                    reportDir: reportDirPath, dryRun: dryRun,
                    appPath: dryRun ? nil : resolved.apps[target.platform]?
                        .packagePath(physical: target.connection.physical),
                    appName: resolved.apps[target.platform]?.appName,
                    appBundleID: resolved.apps[target.platform]?.bundleID,
                    registerChildProcess: { interruptState.registerChildProcess($0) }) {
                    logStderr(ScenarioHost.describe(outcome.droppingReportPath(dryRunReportDir != nil)))
                }
            }
            for outcome in await ScenarioHost.runAfterAlls(
                project: project, workspaceRoot: workspaceRoot, shared: deviceSessions.shared,
                target: { _, platforms in
                    guard let key = sessionTargets.keys.sorted().first(where: {
                        platforms.isEmpty || platforms.contains(sessionTargets[$0]?.platform ?? "")
                    }), let target = sessionTargets[key] else { return nil }
                    return ScenarioHost.LifecycleTarget(
                        connection: target.connection,
                        appPath: dryRun ? nil : resolved.apps[target.platform]?
                            .packagePath(physical: target.connection.physical),
                        appName: resolved.apps[target.platform]?.appName,
                        appBundleID: resolved.apps[target.platform]?.bundleID)
                },
                settings: ApiRun.withDryRunFM(ScenarioExecutionSettings(resolved), dryRun: dryRun),
                reportDir: reportDirPath, dryRun: dryRun,
                registerChildProcess: { interruptState.registerChildProcess($0) }) {
                logStderr(ScenarioHost.describe(outcome.droppingReportPath(dryRunReportDir != nil)))
            }
        }
        return RunOutcome(passed: passedCount, failed: failedCount, skipped: skippedCount,
                          testSeconds: timing.testSeconds,
                          scenarioTotalSeconds: timing.scenarioTotalSeconds,
                          blankRepairs: blankTriage.repaired,
                          blankExclusions: blankTriage.excluded,
                          workerAnomalies: preRunAnomalies,
                          interrupted: interruptState.isStopped)
    }

    // MARK: - --profile 指定(ワーカー並列実行。--dry-run/--debug 以外)

    /// 全ワーカーを RunOrchestrator(FTCore)に渡し ProfileRunner と同じ並列度で実行する。
    /// 進捗は RunEvent(Codable ではない)で届くため ndjsonLines(for:itemByURL:workerID:) で
    /// ScenarioEvent 相当の NDJSON 行に変換する(失われる情報がある点に注意)。
    /// workers はビルドと並行して呼び出し側(run())が先行構築済みのもの
    private func runWithProfileParallel(
        resolved: ResolvedProfile, project: TestProject, selected: [ScenarioInfo], runHooksClass: String?,
        variantPlan: RunVariantPlan,
        workers: [RunWorker], iosWorkersTask: Task<[RunWorker], Never>?, recorder: RunRecorder?,
        supplyLease: SupplyLeaseHolder?, supplyProgress: RunSupplyProgress, interruptState: RunInterruptState,
        plannedTraits: [String: DeviceTraits]
    ) async throws -> RunOutcome {
        let repoRoot = try RepoRoot.find()
        // `--set` の上書きは ProfileResolver.resolve が resolved.fm へ当て済み(二重適用しない)
        let fm = resolved.fm
        await ProfileRunner.warnIfFMDegraded(fm: fm) { logStderr($0) }
        let reportDirURL = reportDir.map { URL(fileURLWithPath: $0) } ?? resolved.reportDir

        // workersReady はレーン構成の全置換(同一 id のログは維持。複数回出してよい ——
        // ApiRunMachineFanout は累積再送する)。単体実行は1回・全ワーカー分を宣言する。iOS はブリッジ
        // 供給前でも id("ios:論理名")が確定するので、供給待ちを表す detail 付きのプレースホルダで
        // 先に載せる(port は表示のみの情報)。
        var readyInfo = workersReadyInfo(workers)
        if iosWorkersTask != nil {
            readyInfo += resolved.iosDevices.map {
                ApiWorkerInfo(id: "ios:\($0.name)", name: $0.name, platform: "ios",
                              detail: "provisioning the bridge...", deviceKey: $0.spec.udid)
            }
        }
        emitLine(ApiWorkersReadyEvent(workers: readyInfo))

        // シナリオが platform 未指定のときの既定 platform(台数の見積り・`fleetest run` と同じ規則。
        // iOS は遅延参加なのでワーカーではなくデバイス構成から決める)
        let defaultPlatform = resolved.undeclaredScenarioPlatform

        // beforeRun(RR-8.4): どのレーンもシナリオを流し始める前に1回(供給は並行で進んでいる)。失敗なら1本も流さず専用の終わり方。
        // afterRun は失敗でも走る。親とつながった子・0本の run では走らせない(判断は RunWideHookPlan の1箇所)
        let runHooks = await SingleMachineRunHooks.begin(
            hooksClass: runHooksClass, scenarioCount: variantPlan.units(of: selected).count, dryRun: false, project: project,
            settings: ScenarioExecutionSettings(resolved), reportDir: reportDirURL.path,
            profileScenarioTimeout: resolved.scenarioTimeout, interruptState: interruptState,
            log: { logStderr($0) })
        if let abortReason = runHooks.abortReason {
            await runHooks.finish(runMemo: RunWideHookPlan.memoValues(afterOps: runHooks.seedOps),
                                  interruptState: interruptState, log: { logStderr($0) })
            return RunOutcome(passed: 0, failed: 0, skipped: 0, interrupted: interruptState.isStopped,
                              abortReason: abortReason, beforeRunFailed: true)
        }

        // 長いシナリオを先に流すと末尾の遊休が減る(LPTOrdering。--no-lpt で元の ID 順)
        // --work-queue の子は並べない(カタログの並びは配る順に効かない。RR-8.1)
        let lptHistory = LPTHistory(projectRoot: project.rootURL,
                                    runs: common.lptHistoryRuns ?? LPTOrdering.defaultHistoryRuns)
        let lptItems = LPTOrdering.apply(variantPlan.items(of: selected),
                                      history: lptHistory, defaultPlatform: defaultPlatform,
                                      enabled: !common.noLPT && !common.workQueue,
                                      log: { logStderr($0) })
        let items = resolved.responseMeasurement
            ? ResponseMeasurementRepeat.expand(lptItems, count: resolved.responseRepeat) : lptItems
        // RunEvent の flowURL(scenario:// URL)→ 元の ScenarioInfo の逆引き。
        // RunEvent は scenario ID・title を毎回運んでくれないため、変換時にここから補う
        let itemByURL = Dictionary(uniqueKeysWithValues: items.map { ($0.url, $0) })
        // RunEvent の worker(= RunWorker.label)→ workersReady と同じ id 文字列への変換表。
        // iOS ワーカーは遅延参加(lateWorkers)で後から merge されるためロック付きの箱にする
        let workerID = WorkerIDMap(workers)

        // run-lease(.fleetest/run-<key>.lease)。best-effort: リポジトリ外実行等で root が
        // 取れない場合は書かない(monitor 側の inRun 判定が false になるだけで安全)
        let leaseStateDir = (try? RepoRoot.find())?.appendingPathComponent(".fleetest")

        // record:true のときだけ VideoRecordingConfig を注入(runDir が無ければ録画自体しない)
        // SIGINT/SIGTERM を受けたら、新しいシナリオを配らず・今動いている子を SIGTERM する
        // (orchestrator.requestInterrupt() で配布停止・interruptState 経由で子の登録簿を撃つ)。
        // 立てた後は RunOrchestrator.run() の通常の完了経路(録画停止・lease 解放・drain・summary)を
        // そのまま通す —— ここでは新しい分岐を作らない。**interruptState は呼び出し元(run())が
        // 供給の前から持っている**(ここで新しく作ると供給中に届いた中断がこの新しいインスタンスに
        // 届かず取りこぼす)

        // **sweep はここでは呼ばない** —— この run の掃除は "building" を書く入口で済んでいる
        // (1 run で2回走らせない。DS-18.4「run 開始時に1回」)

        // 段階「準備中」の控え。handoff が立たないまま抜けるときは defer で消す(writePreparingProgress の doc)
        let progressWriter = ProfileRunOrchestrator.writePreparingProgress(
            recorder: recorder, project: project, profile: resolved.runName, supply: supplyProgress)
        var progressHandedToOrchestrator = false
        defer {
            if !progressHandedToOrchestrator {
                progressWriter.close()
                RunProgressLedger.remove(pid: ProcessInfo.processInfo.processIdentifier,
                                         directory: RunProgressLedger.directory())
            }
        }

        let orchestrator = ProfileRunOrchestrator.make(
            project: project, workers: workers, resolved: resolved, reportDir: reportDirURL,
            recorder: recorder, repoRoot: repoRoot, leaseStateDir: leaseStateDir, supplyLease: supplyLease,
            profile: resolved.runName,
            progressHistory: lptHistory,
            interruptState: interruptState,
            lateWorkers: iosWorkersTask.map { task in
                (platforms: Set(["ios"]), provider: { @Sendable in
                    let ws = await task.value
                    workerID.merge(ws)
                    return ws
                })
            },
            supply: supplyProgress,
            plannedTraits: plannedTraits,
            // revive でポートが変わると label も変わる。登録しないと以後の NDJSON の worker が
            // workersReady の id と食い違う(lateWorkers と同じ処理)
            onRevived: { workerID.merge([$0]) },
            log: { logStderr($0) })
        // 供給フェーズより前に立てた interruptState へ、いま組み上がったオーケストレータの
        // 中断口を合流させる(**新しい InterruptRelay は登録しない** —— 1プロセス1組。
        // 供給中に既に中断済みならここで即 orchestrator.requestInterrupt() が呼ばれる)
        interruptState.attachLateSubscriber { orchestrator.requestInterrupt() }
        orchestrator.seedRunMemo(runHooks.seedOps)
        // ここから先は RunOrchestrator.run() が必ず finish() まで進む(non-throwing)ので、
        // "preparing" の後始末は orchestrator 側の finish()/remove に委ねる
        progressHandedToOrchestrator = true
        let pullSource: StdioPullSource? = common.workQueue ? StdioPullSource() : nil
        defer { pullSource?.restoreTerminal() }
        async let summary = orchestrator.run(
            items: items, defaultPlatform: defaultPlatform,
            dispatch: pullSource.map { ScenarioDispatch.pulled(source: $0) } ?? .shared,
            startGate: ParentLink.startGate())

        var timing = ScenarioTimingTracker()
        for await event in orchestrator.events {
            timing.record(event)
            for line in Self.ndjsonLines(for: event, itemByURL: itemByURL, workerID: workerID) {
                writeLine(line)
            }
        }

        let result = await summary
        // afterRun(afterAll の後。中断された run では走らせず理由を1行言う = RunWideHookPlan。失敗は合否に数えない)
        await runHooks.finish(runMemo: orchestrator.runMemoSnapshot(), interruptState: interruptState,
                              log: { logStderr($0) })
        return RunOutcome(passed: result.passed, failed: result.failed, skipped: result.skipped,
                          testSeconds: timing.testSeconds,
                          scenarioTotalSeconds: timing.scenarioTotalSeconds,
                          degradedWorkers: result.degradedWorkers,
                          freezeRetries: result.freezeRetries,
                          requeuedRetries: result.requeuedRetries,
                          retryLimitReached: result.retryLimitReached,
                          workerAnomalies: result.workerAnomalies,
                          interrupted: result.interrupted,
                          abortReason: result.abortReason,
                          startCancelled: result.startCancelled)
    }

    /// workersReady の devices 配列を組み立てる(id 形式は ApiWorkersReadyEvent 参照)
    private func workersReadyInfo(_ workers: [RunWorker]) -> [ApiWorkerInfo] {
        workers.map { worker in
            let name = worker.logicalName ?? worker.label
            let detail: String
            switch worker.platform {
            case "ios":
                detail = worker.connection.port.map { "port \($0)" } ?? ""
            case "android":
                detail = worker.connection.serial.map { "serial \($0)" } ?? ""
            default:
                detail = ""
            }
            return ApiWorkerInfo(id: "\(worker.platform):\(name)", name: name,
                                 platform: worker.platform, detail: detail,
                                 deviceKey: worker.connection.serial ?? worker.connection.udid)
        }
    }

    /// RunEvent 1件 → NDJSON 行(0〜複数行)。逐次実行時の ScenarioEvent と同じ kind・
    /// フィールド名を保ち "worker" を追加する。RunEvent の scene/sceneTitle/section/status
    /// (passedViaFallback・healed含む)は StepResult の構造化フィールドのまま運ばれるため
    /// そのまま復元できる:
    /// - "sceneStarted"/"sceneFinished" は RunEvent の同名ケースから合成
    /// - "step" の scene/sceneTitle/section は StepResult の同名フィールドから写す
    /// - status "passedViaFallback"/"healed" は丸めず同名文字列のまま出し、detail に
    ///   FlowLocator.summary(サブプロセス発の raw テキスト)を入れる
    /// - fixSuggestion に伴う合成 step(StepResult.synthetic == true)は次の .fixSuggestion で
    ///   kind:"fixSuggestion" として別途出すためここでは除外する
    // 拡張との NDJSON 契約そのもの(vscode-fleetest/src/model.ts・runReducer.ts が対向)。
    // 純関数なので static。FleetestTests が RunEvent → 行の写像を全 kind ぶん固めている。
    static func ndjsonLines(
        for event: RunEvent, itemByURL: [URL: ScenarioRunItem], workerID: WorkerIDMap
    ) -> [String] {
        switch event {
        case .runStarted, .workerReady, .runFinished, .flowPaused, .flowStartedAt, .flowEndedAt:
            // runStarted/runFinished は呼び出し側で emit 済み。flowPaused はデバッグ専用でこの並列経路には来ない。
            // flowStartedAt / flowEndedAt はホストの所要の集計だけのイベント(外の契約に出さない = プロトコル版を変えない)
            return []

        case .sceneStarted(let worker, let flowURL, let scene, let sceneTitle):
            var started = ScenarioEvent(kind: "sceneStarted")
            started.worker = workerID.id(for: worker)
            started.scenario = itemByURL[flowURL]?.info.id
            started.variant = itemByURL[flowURL]?.variant
            started.scene = scene
            started.sceneTitle = sceneTitle
            return [started.encodedLine()]

        case .sceneFinished(let worker, let flowURL, let scene, let sceneTitle, let passed, let skipped):
            var finished = ScenarioEvent(kind: "sceneFinished")
            finished.worker = workerID.id(for: worker)
            finished.scenario = itemByURL[flowURL]?.info.id
            finished.variant = itemByURL[flowURL]?.variant
            finished.scene = scene
            finished.sceneTitle = sceneTitle
            finished.passed = passed
            finished.skipped = skipped
            return [finished.encodedLine()]

        case .workerFailed(let worker, let message):
            var log = ScenarioEvent(kind: "log")
            log.worker = workerID.id(for: worker)
            log.message = "❌ Worker \(log.worker ?? worker) \(message)"
            return [log.encodedLine()]

        case .workerLog(let worker, let message):
            // ワーカー復帰の進行メッセージ。既存の "log" kind で流す(レーン/Test Explorer 出力に表示)
            var log = ScenarioEvent(kind: "log")
            log.worker = workerID.id(for: worker)
            log.message = message
            return [log.encodedLine()]

        case .flowRequeued(let worker, let flowURL, let reason, let attempt, let limit):
            // 振り直し通知。Test Explorer は該当項目を「待機中」アイコンへ戻す
            // (契約: vscode-fleetest/src/model.ts ScenarioRequeuedEvent / runReducer の "requeued")
            guard let scenario = itemByURL[flowURL]?.info.id else { return [] }
            guard let data = try? JSONEncoder().encode(ApiScenarioRequeuedEvent(
                scenario: scenario, variant: itemByURL[flowURL]?.variant, worker: workerID.id(for: worker),
                reason: reason, attempt: attempt, limit: limit)),
                let text = String(data: data, encoding: .utf8) else { return [] }
            return [text]


        case .flowStarted(let worker, let flowURL, let flowName, _, let platform):
            var started = ScenarioEvent(kind: "scenarioStarted")
            started.worker = workerID.id(for: worker)
            started.platform = platform
            started.scenario = flowName
            started.variant = itemByURL[flowURL]?.variant
            started.title = itemByURL[flowURL]?.info.title
            return [started.encodedLine()]

        case .step(let worker, let flowURL, let result):
            // fixSuggestion に付随する合成 step(ScenarioRunner.runOne 参照)は次の
            // .fixSuggestion で kind:"fixSuggestion" として出すため重複emitを避けて捨てる
            if result.synthetic { return [] }

            let workerIDValue = workerID.id(for: worker)
            let scenario = itemByURL[flowURL]?.info.id
            // index 0 は log イベント由来の情報行の目印(ScenarioRunner.runOne の case "log" 参照)
            if result.index == 0 {
                var log = ScenarioEvent(kind: "log")
                log.worker = workerIDValue
                log.scenario = scenario
                log.variant = itemByURL[flowURL]?.variant
                log.message = result.description
                return [log.encodedLine()]
            }

            var step = ScenarioEvent(kind: "step")
            step.worker = workerIDValue
            step.scenario = scenario
            step.variant = itemByURL[flowURL]?.variant
            step.index = result.index
            step.scene = result.scene
            step.sceneTitle = result.sceneTitle
            step.section = result.section
            // "[section] " 等は section フィールド側にあるため description には埋め込まない
            step.description = result.description
            step.comment = result.comment
            step.continuesLine = result.continuesLine
            step.depth = result.depth
            step.note = result.note
            step.startsSection = result.startsSection
            switch result.status {
            case .passed:
                step.status = "passed"
            case .passedViaFallback(let locator):
                step.status = "passedViaFallback"
                step.detail = locator.summary
            case .healed(let locator):
                step.status = "healed"
                step.detail = locator.summary
            case .failed(let reason):
                step.status = "failed"
                step.detail = reason
            case .skipped(let reason):
                step.status = "skipped"
                step.detail = reason
            case .inconclusive(let reason):
                step.status = "inconclusive"
                step.detail = reason
            }
            // 時間内訳(RunOrchestrator.swift の ScenarioRunner.stepResult(from:) から復元済み)
            step.durationMs = result.timing?.durationMs
            step.snapshotMs = result.timing?.snapshotMs
            step.actionMs = result.timing?.actionMs
            step.waitMs = result.timing?.waitMs
            step.scheduleDelayMs = result.timing?.scheduleDelayMs
            step.cpuMs = result.timing?.cpuMs
            step.ioBlockedMs = result.timing?.ioBlockedMs
            step.stallMs = result.timing?.stallMs
            step.poolStallMs = result.timing?.poolStallMs
            step.guardMs = result.timing?.guardMs
            step.ocrMs = result.timing?.ocrMs
            step.pacingMs = result.timing?.pacingMs
            step.at = result.at
            step.command = result.command
            step.failureKind = result.failureKind
            step.notes = result.notes
            step.guarded = result.guarded
            step.response = result.response
            step.trace = result.trace
            return [step.encodedLine()]

        case .fixSuggestion(let worker, let flowURL, let scenarioID, let command, let file, let line,
                            let oldSelector, let newSelector, let message):
            var suggestion = ScenarioEvent(kind: "fixSuggestion")
            suggestion.worker = workerID.id(for: worker)
            suggestion.scenario = scenarioID
            suggestion.variant = itemByURL[flowURL]?.variant
            suggestion.description = command
            suggestion.file = file
            suggestion.line = line
            suggestion.oldSelector = oldSelector
            suggestion.newSelector = newSelector
            suggestion.detail = message
            return [suggestion.encodedLine()]

        case .flowFinished(let worker, let flowURL, let passed, let reportURL, let fm, let appCrash,
                           let notApplicableReason, let resultDiscardedReason, let stubUsage):
            var finished = ScenarioEvent(kind: "scenarioFinished")
            finished.worker = workerID.id(for: worker)
            finished.scenario = itemByURL[flowURL]?.info.id
            finished.variant = itemByURL[flowURL]?.variant
            finished.passed = passed
            finished.reportPath = reportURL?.path
            // 再構築なので明示的に写す(落とすとモニターの FM グラフが 0 のままになる。実害あり)
            finished.fm = fm
            finished.appCrash = appCrash
            finished.notApplicableReason = notApplicableReason
            finished.resultDiscardedReason = resultDiscardedReason
            finished.stubUsage = stubUsage
            return [finished.encodedLine()]

        case .flowSkipped(let worker, let flowURL, let reason):
            // 担当ワーカーが無い/全滅したシナリオ。emitMissingWorkerFailure と同形のイベント列を
            // 合成する(worker フィールドは台に配ったあとの未実行のときだけ付ける)
            let workerField = worker.map { workerID.id(for: $0) }
            let info = itemByURL[flowURL]?.info
            let variant = itemByURL[flowURL]?.variant
            var started = ScenarioEvent(kind: "scenarioStarted")
            started.worker = workerField
            started.scenario = info?.id
            started.variant = variant
            started.title = info?.title

            var step = ScenarioEvent(kind: "step")
            step.worker = workerField
            step.scenario = info?.id
            step.variant = variant
            step.description = Self.flowSkippedStepDescription(hasWorker: worker != nil, reason: reason)
            step.status = "failed"
            step.detail = reason

            var finished = ScenarioEvent(kind: "scenarioFinished")
            finished.worker = workerField
            finished.scenario = info?.id
            finished.variant = variant
            finished.passed = false

            return [started, step, finished].map { $0.encodedLine() }

        case .recordingFinalizing:
            // 同期相手: vscode-fleetest/src/model.ts の RecordingFinalizingEvent
            return [ScenarioEvent(kind: "recordingFinalizing").encodedLine()]
        }
    }

    /// flowSkipped の合成ステップの説明。worker がある回は台に配った後の未実行(@RunInOrder の後続など)で、worker が無いのとは別の事実
    static func flowSkippedStepDescription(hasWorker: Bool, reason: String) -> String {
        hasWorker ? "not run: \(reason)" : "worker not found"
    }

    /// 担当ワーカーが無いシナリオを scenarioFinished passed=false 相当のイベント列として
    /// stdout に流す(NDJSON 契約を保ったまま runFinished の failed に計上させるため)
    private func emitMissingWorkerFailure(info: ScenarioInfo, reason: String) {
        var started = ScenarioEvent(kind: "scenarioStarted")
        started.scenario = info.id
        started.title = info.title
        writeLine(started.encodedLine())

        var step = ScenarioEvent(kind: "step")
        step.scenario = info.id
        step.description = "worker not found"
        step.status = "failed"
        step.detail = reason
        writeLine(step.encodedLine())

        var finished = ScenarioEvent(kind: "scenarioFinished")
        finished.scenario = info.id
        finished.passed = false
        writeLine(finished.encodedLine())
    }

    private func emitLine<T: Encodable>(_ value: T) {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        guard let data = try? encoder.encode(value),
              let line = String(data: data, encoding: .utf8) else { return }
        writeLine(line)
    }

    /// stdout への 1 行書き込みをロックで直列化する(--profile 並列実行時は複数ワーカーの
    /// イベントが並行して届きうるため。行の途中で他の書き込みが割り込むと NDJSON が壊れる)。
    /// 逐次実行経路も同じ関数を通すが、単一スレッドからの呼び出しのみなので実害はない
    private func writeLine(_ line: String) { Self.writeLineLocked(line) }

    /// 供給フェーズの Task からも同じロックで書けるように static でも持つ(実体は writeLine と同じ)
    private static func writeLineLocked(_ line: String) {
        stdoutLock.lock()
        defer { stdoutLock.unlock() }
        ConsoleOut.out(line)
    }

    private static let stdoutLock = NSLock()

    /// 供給フェーズの進行を NDJSON へも流す中継(貯める理由は SupplyLogRelay の宣言)
    private static let supplyRelay = SupplyLogRelay()

    private func logStderr(_ message: String) {
        ConsoleOut.err(message)
    }

    /// 供給フェーズ(デバイス起動・インストール・凍結 triage)の進行。**stderr と NDJSON の両方**へ出す
    /// —— stderr は拡張の OUTPUT にしか出ないので、これが無いと「デバイスモニター」タブは供給の数分間
    /// 無音になる(デバイスが起動していないと実測 3分39秒)。runStarted 前の行の扱いは
    /// SupplyLogRelay の宣言。
    private func logSupply(_ message: String) {
        logStderr(message)
        var event = ScenarioEvent(kind: "log")
        event.message = message
        Self.supplyRelay.emit(event.encodedLine()) { Self.writeLineLocked($0) }
    }

    /// RemoteDispatchFlagPolicy.Decision の適用。stdout は NDJSON 専用の契約なので注記も stderr へ
    /// (dispatchToRemoteHost の announce と同じ規律)
    private func applyFlagPolicy(_ decision: RemoteDispatchFlagPolicy.Decision) throws {
        try decision.apply(note: { logStderr($0) })
    }
}
