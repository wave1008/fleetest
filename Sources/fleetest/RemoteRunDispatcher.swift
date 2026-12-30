// RemoteRunDispatcher.swift
// `fleetest run --runner` のプロセス起動(ssh/rsync)を集約する。純粋ロジックは
// Sources/FTRemote/RemoteDispatch.swift 側(単体テスト対象)。同一ホストへの二重ディスパッチ防止
// (dispatch.lock の取得・解放。RR-5)もここで行う。純粋ロジックは
// Sources/FTRemote/RemoteDispatchLock.swift 側。

import FTAndroid
import FTBridgeClient
import FTCore
import FTRemote
import Foundation

/// cliRun = `fleetest run --runner`(人間向け進行・出力とも stdout)。apiRun = `fleetest api run
/// --runner`(NDJSON 中継のため進行メッセージは stderr へ逃がす。stdout は中継行専用)
enum RemoteDispatchMode {
    case cliRun
    case apiRun
}

/// `runInherited` の子(rsync・`ssh … mkdir -p`)の stdout をどちらへ流すか(純粋関数)。
/// apiRun の親の stdout は NDJSON 専用の契約なので、混入を防げない経路(ssh 越しの
/// シェル初期化ファイルの出力等)は stderr へ逃がす。cliRun は人間向けの対話出力のまま継承する
func runInheritedStdoutGoesToStderr(mode: RemoteDispatchMode) -> Bool {
    mode == .apiRun
}

/// このディスパッチが自分から中断された(SIGINT/SIGTERM を受けて `InterruptRelay` が
/// 実行中の ssh へ SIGTERM を回した)かどうかの印。**参照型が要る** —— `dispatch()`/
/// `dispatchApi()` は struct(`RemoteRunDispatcher`)の非 mutating メソッドで、
/// `InterruptRelay.observing` へ渡すクロージャからは struct 自身を書けない。
/// シグナルハンドラ用スレッドと読み出し側(collectReports 呼び出し)が別スレッドなので lock で守る
final class DispatchInterruptFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var _interrupted = false
    var interrupted: Bool {
        lock.lock(); defer { lock.unlock() }
        return _interrupted
    }
    func mark() {
        lock.lock(); defer { lock.unlock() }
        _interrupted = true
    }
}

/// ssh 自体が届かなかった(終了 255)。向こうのコマンドが非 0 で終わった失敗(`RemoteDispatchError.remoteSetupFailed`)と型で分ける
/// (適合チェックの「届かなかっただけ」の判定は文言でなくこの型で決める)
struct SSHTransportFailure: Error, LocalizedError {
    let detail: String
    var errorDescription: String? { RemoteDispatchError.remoteSetupFailed(detail).errorDescription }
}

struct RemoteRunDispatcher {
    /// `sshCapture` の timeout(秒)。ここを通るのは git/mkdir/xcodebuild -version 等の短い
    /// 照会だけで実測は数秒 —— timeout 無しだと向こうが刺さったとき手元の run が永久に待つ。
    /// 尽きたら `ShellError.timedOut` が上がって落ちる(待ち続けるより良い)
    static let sshCaptureTimeoutSeconds: Double = 120

    /// M7: ssh の断・kill(exit 255/137 等 —— 0/1/自分の中断のいずれでもない)のとき、回収へ入る前に
    /// 「ランナー上でこのディスパッチの run がもう終わったか」を待つ上限(秒)。実測
    /// (M1Max へのディスパッチの ssh を SIGKILL してネットワーク断を模した)では、
    /// リモートの後始末(run.json へ interrupted/finishedAt を書く)は 2 秒で終わっていた。
    /// 超えても実害は「手元の記録が途中版のまま回収される = 次のディスパッチの回収で埋まる」
    /// だけなので、待ちすぎない値に留める
    static let remoteRunEndWaitLimitSeconds: Double = 30
    /// 上のポーリング間隔(秒)。実測の後始末(2秒)より十分細かく、ssh を焼きすぎない値
    static let remoteRunEndPollIntervalSeconds: UInt32 = 1

    let host: RemoteHostSpec
    /// `--remote-dir` の生値(既定 "~/fleetest-runner"。チルダ展開前)。resolveLayout が
    /// リモートの $HOME を取得してから RemoteLayout.resolveBase で絶対パスへ解決する
    let remoteDirRaw: String
    let localRepoRoot: URL
    // var: default 付き let は memberwise init から除外され .apiRun を注入できない
    var mode: RemoteDispatchMode = .cliRun
    /// `--force-lock`: 既存の dispatch.lock を奪ってから取得する(RR-5)。
    /// 既定では奪わない(stuck なロックを機械的に stale 判定しない)
    var forceLock: Bool = false
    /// `--wait-lock <秒>`: 取得できない間、解放をポーリングして待つ(forceLock と併用不可 ——
    /// FTRemote.RemoteDispatchFlagPolicy.waitLockConflictsWithForceLock が入口で弾く)
    var waitLock: Int? = nil
    /// 向こうの NDJSON の各行(書き換え前)を見る口。`api run --runner`(単発のリモート)が runStarted / runFinished の本数を
    /// ジョブの行へ写すためだけに使う。機械分担の子の経路には付けない(子の本数は全体ではない)
    var runLineObserver: (@Sendable (String) -> Void)? = nil
    /// `--runner` の生値(登録簿名 or 生 ssh 宛先)。RemoteHostFactsStore の鍵として使う
    /// (FleetSplit の機械別見積りの供給源。RR-13)。nil のまま渡された
    /// 構築箇所(facts を書く必要のない経路)では facts の保存をスキップする
    var hostLabel: String? = nil
    /// `--tool-rev`: 照合の手元の値(要約・向きの基点)を作業ツリーでなくこのコミットから求める
    /// (`RemoteCompat.localTool` の1箇所)。シナリオ(TestProjects/)の転送は変わらず作業ツリーから
    var toolRev: String? = nil
    /// 取ったロックの控え(外すときに同じロックかを比べる)。親(`DispatchPrelock.live`)は全宛先で1つを渡して使い回す
    var lockLeftovers = DispatchLockLeftovers()

    /// **中断済みならまだ何も走っていない前提で無条件にロックを外して抜ける**。
    /// `performDispatch` から3回呼ぶ ―― ロック取得の直後・残った終了スクリプトの代行の直後・
    /// ssh でリモート run を起動する直前(runRemoteAndRelay の呼び出し前)。取得直後の
    /// チェックだけだと、その間の prepareWorkspace/transfer(rsync)の間に届いた中断は
    /// 誰も見ないまま起動まで進んでしまう。releaseDispatchLock 自身が「親が持っている
    /// ロックは外さない」を見て no-op に倒すので、この呼び出しは dispatch / dispatchApi のどちらでも安全
    private func bailIfAlreadyInterrupted(
        interruptFlag: DispatchInterruptFlag, layout: RemoteLayout, lockDisposition: inout LockDisposition
    ) throws {
        guard interruptFlag.interrupted else { return }
        releaseDispatchLock(layout: layout)
        lockDisposition = .releasedEarly
        throw RunInterruptedBeforeStartError(
            phase: "the preparation on \(host.sshTarget); no remote run was started")
    }

    /// `performDispatch` の終わりでディスパッチのロックをどうするか。**1つの Bool で「外した」と「残す」を
    /// 兼ねない** —— 兼ねると「残す」(false)が defer の無条件解放に落ち、後始末中の run に次の run が重なる
    enum LockDisposition: Equatable {
        /// 正常終了・取得後の例外。defer が外す
        case undecided
        /// 途中で外した(中断の bail・run の終わりを確かめて外した)
        case releasedEarly
        /// 向こうの run が生きているかもしれないので残す(次のディスパッチの自動回収に任せる)
        case kept
        /// 向こうの run の終わりは確かめたが、ロックは親(複数機械・複数対象の束ね役)のもの = 親が外す
        case endedUnderParentLock

        var releasesAtExit: Bool { self == .undecided }
    }

    /// 戻り値 = リモート `fleetest run` の exit code
    func dispatch(project: TestProject, profile: String,
                  scenarios: [String], folders: [String],
                  deviceNames: [String] = [], deviceMachine: String? = nil,
                  setOverrides: [String: RunProfileSetValue] = [:],
                  noLPT: Bool, lptHistoryRuns: Int?,
                  performanceMode: Bool,
                  broadcast: Bool = false,
                  workQueue: Bool = false,
                  runMemoLink: Bool = false,
                  fleetEntry: Bool = false,
                  lockSocket: String? = nil, lockControlSocket: String? = nil,
                  localJUnitPath: String?,
                  remoteTimeoutSeconds: Int?, runGroup: String? = nil,
                  variantNames: [String] = [], deviceTraitsJSON: String? = nil) async throws -> Int32 {
        try await Self.refusalAsExit { try await performDispatch(
            project: project, profile: profile,
            scenarioCount: Self.timeoutScenarioCount(project: project, profile: profile, overrides: setOverrides,
                                                     scenarios: scenarios, folders: folders,
                                                     variantNames: variantNames),
            runGroup: runGroup,
            linkedToParent: workQueue || runMemoLink, setOverrides: setOverrides,
            lockSocket: lockSocket, lockControlSocket: lockControlSocket,
            localJUnitPath: localJUnitPath, remoteTimeoutSeconds: remoteTimeoutSeconds
        ) { remoteReportDir, remoteWorkspace, remoteJUnitPath, lockRemotePath in
            RemoteRunArgs.build(
                project: project.name, profile: profile, scenarios: scenarios, folders: folders,
                deviceNames: deviceNames, deviceMachine: deviceMachine,
                setOverrides: setOverrides,
                noLPT: noLPT, lptHistoryRuns: lptHistoryRuns,
                performanceMode: performanceMode, broadcast: broadcast, workQueue: workQueue,
                runMemoLink: runMemoLink, fleetEntry: fleetEntry, lockSocket: lockRemotePath,
                remoteJUnitPath: remoteJUnitPath, reportDir: remoteReportDir, workspace: remoteWorkspace,
                runGroup: runGroup, variantNames: variantNames, deviceTraitsJSON: deviceTraitsJSON)
        } }
    }

    /// `fleetest api run --runner`: dispatch と同じ流れ(レイアウト解決→適合チェック→転送→実行→回収)
    /// だが JUnit は扱わない(拡張連携は NDJSON 中継のみで完結する)。戻り値 = リモート
    /// `fleetest api run` の exit code
    func dispatchApi(project: TestProject, profile: String, scenarios: [String],
                     deviceNames: [String] = [], deviceMachine: String? = nil,
                     setOverrides: [String: RunProfileSetValue] = [:], noLPT: Bool, lptHistoryRuns: Int?,
                     performanceMode: Bool,
                     defaultTimeout: Double?, scenarioTimeout: Double?,
                     workQueue: Bool = false,
                     runMemoLink: Bool = false,
                     fleetEntry: Bool = false,
                     lockSocket: String? = nil, lockControlSocket: String? = nil,
                     remoteTimeoutSeconds: Int?, runGroup: String? = nil,
                     variantNames: [String] = [], deviceTraitsJSON: String? = nil) async throws -> Int32 {
        try await Self.refusalAsExit { try await performDispatch(
            project: project, profile: profile,
            scenarioCount: Self.timeoutScenarioCount(project: project, profile: profile, overrides: setOverrides,
                                                     scenarios: scenarios, folders: [],
                                                     variantNames: variantNames),
            runGroup: runGroup,
            linkedToParent: workQueue || runMemoLink, setOverrides: setOverrides,
            lockSocket: lockSocket, lockControlSocket: lockControlSocket,
            localJUnitPath: nil, remoteTimeoutSeconds: remoteTimeoutSeconds
        ) { remoteReportDir, remoteWorkspace, _, lockRemotePath in
            RemoteRunArgs.buildApi(
                project: project.name, profile: profile, scenarios: scenarios,
                deviceNames: deviceNames, deviceMachine: deviceMachine,
                setOverrides: setOverrides, noLPT: noLPT, lptHistoryRuns: lptHistoryRuns,
                performanceMode: performanceMode,
                defaultTimeout: defaultTimeout, scenarioTimeout: scenarioTimeout, workQueue: workQueue,
                runMemoLink: runMemoLink, fleetEntry: fleetEntry, lockSocket: lockRemotePath,
                reportDir: remoteReportDir, workspace: remoteWorkspace, runGroup: runGroup,
                variantNames: variantNames, deviceTraitsJSON: deviceTraitsJSON)
        } }
    }

    /// 自動の打ち切り時間の見積りに使う実行本数。**確定しないときは 0**(`RemoteTimeout.seconds` は上限を掛けない):
    /// クラス名の指定は何本でも1語 / `--folder` 併用 / バリアントの宣言が読めない
    static func timeoutScenarioCount(project: TestProject, profile: String, overrides: [String: RunProfileSetValue],
                                     scenarios: [String], folders: [String], variantNames: [String]) -> Int {
        guard folders.isEmpty, let plan = try? RunCommonOptions.variantPlan(
            project: project, profile: profile, overrides: overrides,
            variantNames: variantNames, selectors: scenarios) else { return 0 }
        return ApiRun.exactScenarioCount(scenarios, variantCount: max(1, plan.variants.count))
    }

    /// 適合チェックの拒否(`.incompatible` = 125)と、確かめられなかった(`.unreachable` = 122)だけを専用の終了コードへ写す。他の失敗は投げ直す(= 従来どおり 1)。
    /// 文言は `Error: ` 付きで stderr へ出す(投げたときに ArgumentParser が出すものと同じ形)
    static func refusalAsExit(_ body: () async throws -> Int32) async throws -> Int32 {
        do { return try await body() } catch let error as RemoteDispatchError {
            switch error {
            case .incompatible:
                ConsoleOut.err("Error: \(error.localizedDescription)")
                return RemoteDispatchExit.incompatible
            case .unreachable:
                ConsoleOut.err("Error: \(error.localizedDescription)")
                return RemoteDispatchExit.unreachable
            default:
                throw error
            }
        }
    }

    /// 次の割り当てがこの機械へ送る固定費として見込む秒数。他の run を待った時間と、残った後始末の代行は
    /// その回だけのもの(含めると、一度待った機械が次の配分から外れる)
    static func dispatchOverheadSeconds(elapsed: TimeInterval, lockWait: TimeInterval,
                                        hooksReap: TimeInterval) -> TimeInterval {
        max(0, elapsed - lockWait - hooksReap)
    }

    /// dispatch / dispatchApi の共通本体。`buildArgs` の引数は (リモートの reportDir, ミラー後の workspace,
    /// リモートの JUnit パス(localJUnitPath が nil なら nil), 転送するロックのリモート側パス)
    private func performDispatch(
        project: TestProject, profile: String, scenarioCount: Int, runGroup: String?,
        linkedToParent: Bool, setOverrides: [String: RunProfileSetValue],
        lockSocket: String?, lockControlSocket: String?,
        localJUnitPath: String?, remoteTimeoutSeconds: Int?,
        buildArgs: (String, String?, String?, String?) -> [String]
    ) async throws -> Int32 {
        let setupStart = Date()
        // 機械の準備の段階を台帳へ書く(複数対象の run のジョブの中だけ。ジョブの無い単発の `--runner` run は nil = 何も書かない)。
        // run ボードの機械の行が、対象と対象の間で「空き」に見えないように(DS-18)
        let preparing = JobPreparingReporter.fromEnvironment(machine: hostLabel, project: project.name, profile: profile)
        // どの出口(throw・中断・正常終了 = 回収の終わり)でも自分の段階を消す。**消す場所はここだけ**
        // (外側のジョブの run でも段階が残らないように。親の終端の掃除に頼らない)
        defer { preparing?.clear() }
        preparing?.enter(.checkingRunner)
        let (layout, session) = try resolveLayout()
        cacheHardwareUUID(project: project, session: session)
        var (developerDir, toolMatch) = try checkCompatibility(layout: layout)

        // **ロック取得の前から観測を張る**(中断があっても、これから登録する
        // `defer { releaseDispatchLock }` を必ず走らせるため)。ここから下は Shell.run 越しの
        // 短い ssh 照会・rsync 転送・回収コマンドが続くが、どれも InterruptRelay に登録された
        // Process ではないので、登録が1つも無いままだと SIGINT は既定動作(即終了)のままで
        // defer が飛ばされ、リモートの dispatch.lock が握られたまま残る。**何もしない observer で構わない** ——
        // 登録そのもの(signal(SIGINT, SIG_IGN))が defer の実行を保証する。実行中の ssh
        // セッションへの中断転送は runInherited/runInheritedWithLineRewrite 自身の Process
        // relay が別途行う(forwardToAll は登録された全ターゲットを呼ぶので共存しても害はない)。
        // **中断そのものは止めない** —— いま動いている ssh 照会/転送は自分の完了/タイムアウト
        // まで動き、そのあと通常どおり関数末尾まで進んで defer が走る(長く待ちうる孤児 hooks の代行だけは自分で中継し、直後に中断を見る)。
        // defer は宣言と逆順に走るので、この stop() より先に releaseDispatchLock を宣言する
        // (release の実行中もまだ観測が生きているように)。同じ observer で「自分から中断した」
        // 印も立てる(interruptFlag。collectReports の missingNote が「失敗」と断定しないため)
        let interruptFlag = DispatchInterruptFlag()
        let lockHeldRelay = InterruptRelay.observing(catchUp: true) { interruptFlag.mark() }
        defer { lockHeldRelay.stop() }
        // 他の run の待機列で待つ間は「確認中」と言わない(取得後は下の checkingRunner が置き換える。親が握っていれば取得は即座 = 一瞬で置き換わる)
        preparing?.enter(.waitingForRunner)
        let lockStart = Date()
        let waitedForLock = try acquireDispatchLock(layout: layout, runGroup: runGroup, interruptFlag: interruptFlag)
        let lockSeconds = Date().timeIntervalSince(lockStart)
        var lockDisposition = LockDisposition.undecided
        defer { if lockDisposition.releasesAtExit { releaseDispatchLock(layout: layout) } }
        // **待った後はランナーのツールを照合し直す**(照合はロックを取る前の1回だけ。待っている間に別の `remote align` が
        // ランナーのツールを差し替えうる = 照合していない版で走る)。不一致なら throw → 上の defer がロックを外す
        preparing?.enter(.checkingRunner)   // 取得後は待ちの段階を外す(以降の ssh 照会も含む)
        if waitedForLock { (developerDir, toolMatch) = try checkCompatibility(layout: layout) }
        // **取得の直後にもう一度見る**: 待機列で待っている間の中断はループ内(acquireDispatchLock)
        // で捕まえて外に出るが、待たずに一発で取れた場合や、待機列を抜けた直後に中断が来た場合は
        // ロックを持ったまま関数末尾まで来てしまう。**ここで拾っても安心しない** —— このあとの
        // prepareWorkspace/transfer の間に届く分は誰も見ないので、ssh 起動の直前でもう一度
        // 同じ判定を通す(bailIfAlreadyInterrupted の呼び出しは他にもある)
        try bailIfAlreadyInterrupted(
            interruptFlag: interruptFlag, layout: layout, lockDisposition: &lockDisposition)
        let reapStart = Date()
        reapOrphanedHooksAcrossIssuers(layout: layout)
        let reapSeconds = Date().timeIntervalSince(reapStart)
        try bailIfAlreadyInterrupted(
            interruptFlag: interruptFlag, layout: layout, lockDisposition: &lockDisposition)

        // ワークスペースの用意(ステージング)は project の rsync より先に行う。ワークスペースは
        // 既定でプロジェクトルート配下(prepareWorkspace 参照)なので、順序を逆にすると
        // 直前にステージングしたファイルが transfer() の対象から漏れる
        preparing?.enter(.transferringProject)
        let remoteWorkspace = try prepareWorkspace(project: project, profile: profile, setOverrides: setOverrides,
                                                   layout: layout)
        try transfer(project: project, layout: layout)

        let stamp = Self.makeStamp()
        // 手元のビルド済みシナリオ実行バイナリをランナーへ送る(送れなければ空 = 子が自分でビルドする)
        preparing?.enter(.sendingScenarios)
        let prebuiltArgs = sendPrebuiltScenarios(project: project, layout: layout, stamp: stamp, tool: toolMatch)
        let remoteReportDir = layout.dispatchReportDir(stamp: stamp)
        let remoteJUnitPath = localJUnitPath != nil
            ? "\(layout.workDir)/.fleetest/dispatch/\(stamp)/junit.xml" : nil
        // run 全体のロック(RR-8.5): 発行元がこの機械の待ち受けを渡したときだけ、ssh に転送を足して向こうの run へ転送元のパスを渡す
        let lockLink = RemoteLockLink.make(machineSocket: lockSocket, controlSocket: lockControlSocket)
        let fleetestArgs = buildArgs(remoteReportDir, remoteWorkspace, remoteJUnitPath, lockLink?.remotePath) + prebuiltArgs
        let timeoutSeconds = RemoteTimeout.seconds(
            explicit: remoteTimeoutSeconds, scenarioCount: scenarioCount)
        announceTimeout(timeoutSeconds)
        let overheadSeconds = Self.dispatchOverheadSeconds(
            elapsed: Date().timeIntervalSince(setupStart), lockWait: lockSeconds, hooksReap: reapSeconds)
        // ssh 起動の直前にもう一度見る(理由は取得直後のガードの宣言参照)
        try bailIfAlreadyInterrupted(
            interruptFlag: interruptFlag, layout: layout, lockDisposition: &lockDisposition)
        preparing?.enter(.startingRun)
        let exitCode: Int32
        do {
            exitCode = try runRemoteAndRelay(
                fleetestArgs: fleetestArgs, layout: layout, timeoutSeconds: timeoutSeconds,
                stamp: stamp, project: project.name, localRoot: Self.packageRoot(of: project).path,
                developerDir: developerDir, interruptFlag: interruptFlag,
                linkedToParent: linkedToParent, lockLink: lockLink, onRunStarted: { preparing?.clear() })
            finishLockLink(lockLink, reportDir: remoteReportDir, exitCode: exitCode, interruptFlag: interruptFlag)
        } catch {
            finishLockLink(lockLink, reportDir: remoteReportDir, exitCode: nil, interruptFlag: interruptFlag)
            // timeout (throws from runInheritedWithLineRewrite): the remote run may still be
            // alive — the ssh session was just signalled, but the runner's teardown is
            // asynchronous. Release only if it has actually ended (same M7 judgment as the
            // ssh-disconnect path below), never unconditionally
            if releaseLockIfRunEnded(layout: layout, reportDir: remoteReportDir) {
                lockDisposition = .releasedEarly
            } else {
                lockDisposition = .kept
                logKeptDispatchLock(afterCollecting: false)
            }
            // 打ち切りは例外のまま投げず専用の終了コードで返す(1 と取り違えると発行元が afterRun を撃つ)
            if case RemoteDispatchError.remoteRunTimedOut = error {
                log("error: \(describe(error))")
                return RemoteDispatchExit.runUnconfirmed
            }
            throw error
        }
        lockDisposition = awaitRemoteRunEnd(
            exitCode: exitCode, interrupted: interruptFlag.interrupted, layout: layout,
            reportDir: remoteReportDir)

        // 結果の回収も準備の一部(消すのは関数冒頭の defer)
        preparing?.enter(.collectingResults)
        let reports = collectReports(project: project, remoteReportDir: remoteReportDir,
                                                interrupted: interruptFlag.interrupted, exitCode: exitCode)
        relinkCollectedReportTexts(project: project, stamp: stamp, transferred: reports.files)
        if let localJUnitPath, let remoteJUnitPath {
            collectJUnit(remotePath: remoteJUnitPath, localPath: localJUnitPath, layout: layout,
                        stamp: stamp, project: project.name, localRoot: Self.packageRoot(of: project).path)
        }
        let (transferredScenarioPaths, transferredRunJSONPaths, transferredSupersededPaths, transferredEventLogPaths) =
            collectArtifacts(project: project, layout: layout, stamp: stamp)
        // 今回の回収で転送された scenario JSON だけを読む。**読んだ結果は1回だけ作り**、
        // saveHostFacts/relinkCollectedReports/writeLastResults の3箇所へ共有する
        // (同じ全件走査(過去2か月分)を毎ディスパッチ2回行うと重い)
        let texts = collectedScenarioTexts(
            project: project, transferredScenarioPaths: transferredScenarioPaths)
        // relink より先に撃つ(relink が reportPath を書き換える前の記録から machine を採る)
        saveHostFacts(project: project, overheadSeconds: overheadSeconds, session: session, texts: texts)
        relinkCollectedReports(
            project: project, stamp: stamp,
            texts: texts + collectedScenarioTexts(project: project, transferredScenarioPaths: transferredSupersededPaths),
            runJSONPaths: transferredRunJSONPaths, eventLogPaths: transferredEventLogPaths)
        // リモートで走った分の `--failed` 記録を手元へ書く。リモート側の
        // ScenarioHost.run() は手元の LastResultsStore を書けないので、回収した scenario JSON
        // (scenarioID/passed/profile)から直接書く
        writeLastResults(texts: texts, project: project)
        writeBackHealedSelectors(texts: texts, project: project)
        if Self.shouldRemoveDispatchDir(reportsComplete: reports.complete, lockDisposition: lockDisposition) {
            cleanupDispatchDir(layout: layout, stamp: stamp)
        } else {
            log("warning: leaving the dispatch directory on \(host.sshTarget) (\(remoteReportDir))"
                + " — `fleetest remote clean` removes it later")
        }

        log(Self.finishedLine(exitCode: exitCode, interrupted: interruptFlag.interrupted,
                              remoteEndUnconfirmed: lockDisposition == .kept
                                  && Self.shouldLogKeptDispatchLock(parentHoldsLock: parentHoldsThisLock)))
        return exitCode
    }

    // MARK: - 0. レイアウト解決

    /// remoteDirRaw を絶対パスへ解決する。到達性プローブ兼用の1往復
    /// (`echo $HOME; <RemoteProbe.consoleUserCommand>; id -un; sysctl -n machdep.cpu.brand_string 2>/dev/null;
    /// sysctl -n hw.ncpu 2>/dev/null; <RemoteProbe.hardwareUUIDCommand>`)に相乗りさせて、
    /// コンソールユーザー(RR-16.3)と CPU 情報(RemoteHostFacts の processorModel/coreCount。
    /// RR-8 の事前係数)とハードウェア UUID(同 hardwareUUID)を同時に取る —— 別の ssh を
    /// 足すと往復が増える。戻り値の session は 3行形(古い macOS 等・parseSessionInfo が判定不能で
    /// ログインチェックだけスキップした経路)では nil になり、saveHostFacts は既存値を保持する
    func resolveLayout() throws -> (layout: RemoteLayout, session: RemoteSessionInfo?) {
        log("==> checking compatibility with \(host.sshTarget)")
        // 期限なしだと刺さった ssh で永久に待つ(sshCapture と同じ 120 秒)
        let output = try Self.reachOutput(sshTarget: host.sshTarget) {
            try Shell.run(
                sshBase + [host.sshTarget, "echo $HOME; \(RemoteProbe.consoleUserCommand); id -un; "
                    + "sysctl -n machdep.cpu.brand_string 2>/dev/null; sysctl -n hw.ncpu 2>/dev/null; "
                    + RemoteProbe.hardwareUUIDCommand],
                timeout: Self.sshCaptureTimeoutSeconds)
        }
        guard let session = RemoteProbe.parseSessionInfo(output) else {
            // 想定外の出力(古い macOS 等): ログイン判定はスキップするが $HOME は必須のまま
            guard let home = RemoteProbe.homeLine(output) else {
                throw RemoteDispatchError.remoteSetupFailed(
                    "could not determine $HOME on \(host.sshTarget)")
            }
            log("warning: could not determine the remote console login state — skipping the login check")
            return (RemoteLayout(base: RemoteLayout.resolveBase(remoteDirRaw, home: home),
                                 issuer: try resolveLayoutIssuer(), home: home), nil)
        }
        guard session.isLoggedIn else {
            throw RemoteDispatchError.remoteSetupFailed(
                "\(host.sshTarget) is sitting at the login window (console user: \(session.consoleUser), "
                + "expected: \(session.sshUser)) — unlock and log in on the runner, then retry"
                + " (RR-5)")
        }
        return (RemoteLayout(base: RemoteLayout.resolveBase(remoteDirRaw, home: session.home),
                             issuer: try resolveLayoutIssuer(), home: session.home), session)
    }

    /// 最初の1往復の出力(終了 0 のときだけ返す)。**届かなかった(ssh の 255・打ち切り)ときだけ `.unreachable`(終了 122)で投げる** ——
    /// `remoteSetupFailed`(終了 1)にすると、複数対象の配り手がシナリオの失敗と読み、届かないマシンへ次々に配って対象を赤にする。
    /// 届いた上での非 0 は `remoteSetupFailed`
    static func reachOutput(sshTarget: String, _ probe: () throws -> Shell.Result) throws -> String {
        let result: Shell.Result
        do { result = try probe() } catch where isTransportFailure(error) {
            throw RemoteDispatchError.unreachable(["cannot reach \(sshTarget) over ssh (\(error.localizedDescription))"])
        }
        guard result.status != 0 else { return result.output }
        let detail = "cannot reach \(sshTarget) over ssh (status \(result.status))"
            + " — check the host name and keys; BatchMode disables password prompts\n\(result.tail)"
        if result.status == sshOwnFailureStatus { throw RemoteDispatchError.unreachable([detail]) }
        throw RemoteDispatchError.remoteSetupFailed(detail)
    }

    /// ディスパッチ単位の一意ディレクトリ名(reports/junit の隔離・回収後の削除に使う)
    private static func makeStamp() -> String {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        formatter.timeZone = TimeZone(identifier: "UTC")
        return "\(formatter.string(from: Date()))-\(ProcessInfo.processInfo.processIdentifier)"
    }

    // MARK: - 1. 適合チェック

    /// 戻り値 = このディスパッチで使う `DEVELOPER_DIR`(nil = ambient)。**このディスパッチの
    /// toolchain probe と、あとで撃つ run(runRemoteAndRelay → RemoteShell.remoteRunCommand)は
    /// 必ずこの1つの戻り値を使う** —— 別々に解決すると、ここで照合した Xcode と実際に走る Xcode が
    /// 食い違う(緑のまま別の Xcode で走る沈黙の退行)
    private func checkCompatibility(layout: RemoteLayout) throws -> (developerDir: String?, tool: RemoteToolMatch) {
        // 照合は作業ツリーの判定用の要約で行う(コミットの SHA ではない。DR-226)。取れなければ fail-closed で止める
        // (手元の git が壊れているのに緑で走らせない)
        // **互いに独立な照会は同時に撃つ**(直列だと ssh の往復 6 回 = LAN で約 2.9 秒。並べると最長の枝 = Xcode 選択 → toolchain の
        // 3 往復まで)。**評価は直列のときと同じ順**(ローカルの要約 → Xcode の refused → 照合 → ワークスペース)= 止まるときの文言と順は変わらない
        let me = UncheckedTransfer(self)   // 枝は読むだけ(ssh と ConsoleOut はスレッド安全)
        let localToolResult = LockedValue<Result<RemoteCompat.LocalTool, Error>?>(nil)
        let toolProbeResult = LockedValue<RemoteCompat.ProbeOutcome?>(nil)
        let xcodeResult = LockedValue<(XcodeSelection.Outcome, RemoteCompat.ProbeOutcome?)?>(nil)
        let workspaceResult = LockedValue<RemoteCompat.ProbeOutcome?>(nil)
        DispatchQueue.concurrentPerform(iterations: 4) { branch in
            let dispatcher = me.value
            switch branch {
            case 0:
                let value = Result { try RemoteCompat.localTool(repoRoot: dispatcher.localRepoRoot, toolRev: dispatcher.toolRev) }
                localToolResult.withLock { $0 = value }
            case 1:
                // 5行(HEAD / 全体の要約 / 判定用の要約 / 基点 / 発行者)。先頭の余計な出力(シェル初期化ファイルの echo 等)に
                // 読み位置をずらされないよう末尾の5行を採る
                let value = dispatcher.probeRemote("git revision") {
                    try dispatcher.sshCapture(AlignSnapshot.remoteProbeCommand(quotedToolRoot: RemoteShell.quote(layout.toolRoot)))
                }
                toolProbeResult.withLock { $0 = value }
            case 2:
                // Xcode の選択(RR-7)。**適合照合(toolchain probe)より前に解決する**
                // —— refused なら toolchain は照会しない、選べた場合はその DEVELOPER_DIR を toolchain probe に
                // 使わせる(ambient のまま照合すると、あとで run が選ぶ Xcode と食い違いうる)
                let xcodeOutcome: XcodeSelection.Outcome
                var toolchainProbe: RemoteCompat.ProbeOutcome?
                switch dispatcher.resolveXcodeSelection(layout: layout) {
                case .success(let outcome): xcodeOutcome = outcome
                case .failure(let unreached):
                    // 一覧が届かなかった: ambient の Xcode で照合すると「中身が違う」と言いうるので、照会の失敗として渡す
                    xcodeResult.withLock { $0 = (.ambient, .failed(detail: unreached.detail, transport: true)) }
                    return
                }
                if case .refused(let reason) = xcodeOutcome {
                    _ = reason   // 投げるのは下の直列の評価(順を変えない)
                } else {
                    let developerDir = xcodeOutcome.developerDir
                    toolchainProbe = dispatcher.probeRemote("toolchain") {
                        try dispatcher.remoteToolchainFingerprint(developerDir: developerDir)
                    }
                }
                xcodeResult.withLock { $0 = (xcodeOutcome, toolchainProbe) }
            default:
                let value = dispatcher.probeRemote("workspace") { try dispatcher.sshCapture(
                    "test -f \(RemoteShell.quote(layout.workDir))/Package.swift && echo yes || echo no") }
                workspaceResult.withLock { $0 = value }
            }
        }

        let localTool: RemoteCompat.LocalTool
        do {
            localTool = try localToolResult.withLock { $0! }.get()
        } catch {
            throw RemoteDispatchError.incompatible(
                ["git revision: could not compute the local tool digest: \(describe(error))"])
        }
        let toolProbe = toolProbeResult.withLock { $0! }
        let remoteTool: AlignSnapshot.RemoteToolState? = toolProbe.capturedValue.flatMap {
            AlignSnapshot.parseRemoteProbe(Array($0.components(separatedBy: "\n").suffix(AlignSnapshot.probeLineCount)))
        }
        let localToolchain = ToolchainFingerprint.current()

        let (xcodeOutcome, toolchainOutcome) = xcodeResult.withLock { $0! }
        if case .refused(let refusal) = xcodeOutcome {
            throw RemoteDispatchError.incompatible([refusal])
        }
        let developerDir = xcodeOutcome.developerDir
        guard let toolchainProbe = toolchainOutcome else { throw RemoteDispatchError.incompatible(["toolchain: not queried"]) }
        let verdict = RemoteCompat.verdict(
            local: localTool, remoteTool: remoteTool, remoteToolFailure: toolProbe.failureDetail,
            remoteToolFailureIsTransport: toolProbe.isTransportFailure,
            localToolchain: localToolchain, remoteToolchain: toolchainProbe)
        // advisory(toolchain のベータ seed 差)はディスパッチを止めない —— 1行ずつ警告して続行する
        for advisory in verdict.advisory { log("warning: \(advisory)") }
        var reasons = verdict.blocking
        // 向きの案内は不一致なら常に出す(push 済みかは見ない = align は作業ツリーを直送する)。
        // 基点が同じなら workingTreeDiffers(`revisionRelation` が先に判定する)
        if reasons.contains(where: { $0.hasPrefix("git revision") }), let remoteTool,
           !RemoteCompat.isUnbuiltOnly(local: localTool, remote: remoteTool) {
            let relation = revisionRelation(
                repoRoot: localRepoRoot, localRevision: localTool.head, remoteRevision: remoteTool.base)
            reasons.append(RemoteCompat.relationAdvice(
                relation, localIssuer: layout.issuer, remoteSnapshotIssuer: remoteTool.snapshotIssuer))
        }
        // 照会が届かなかっただけなら不一致と言わない(中身は何も確かめられていない)
        if verdict.unreachableOnly { throw RemoteDispatchError.unreachable(reasons) }
        guard reasons.isEmpty else { throw RemoteDispatchError.incompatible(reasons) }

        // ワークスペースの実在は転送より前に確かめる(RR-18.6)。remoteRunCommand の 91 ガードに
        // 任せると、その前の rsync が users/<issuer>/work/TestProjects/… を部分的に作ってしまい、
        // 後から remote setup してもプロジェクト作成がディレクトリ存在でスキップされて壊れる
        // (RR-12 の既知の罠と同型。実ディスパッチで確認)
        let workspaceOutcome = workspaceResult.withLock { $0! }
        guard let workspaceProbe = workspaceOutcome.capturedValue else {
            let detail = "workspace: \(workspaceOutcome.failureDetail ?? "")"
            throw workspaceOutcome.isTransportFailure
                ? RemoteDispatchError.unreachable([detail]) : RemoteDispatchError.remoteSetupFailed(detail)
        }
        guard workspaceProbe.trimmingCharacters(in: .whitespacesAndNewlines) == "yes" else {
            throw RemoteDispatchError.remoteSetupFailed(
                "no runner workspace at \(layout.workDir) on \(host.sshTarget)"
                + " — run `fleetest remote setup \(host.sshTarget)` once for this issuer"
                + " (RR-18)")
        }
        // ビルド済みバイナリを送る条件(`PrebuiltScenarios.decide`)の材料。**全体の要約**(align が揃える単位)と toolchain の完全一致を使う
        // (照合の通過条件は判定用の要約と toolchain の advisory 込みで緩い = ここでは使わない)
        let match = RemoteToolMatch(
            digestMatches: remoteTool?.digest.map { $0 == localTool.digest },
            toolchainIdentical: localToolchain.flatMap { local in toolchainProbe.capturedValue.map { $0 == local } })
        return (developerDir, match)
    }

    /// 適合チェックが見た「送ったバイナリがランナーで動く」ことの材料(送る条件に使う)
    struct RemoteToolMatch: Equatable {
        let digestMatches: Bool?
        let toolchainIdentical: Bool?
    }

    /// `gzip -1 <file> | ssh <host> <remoteCommand>` を2つのプロセスとパイプでつなぐ(sh で包まない = 中断を両方へ直接届ける)。
    /// 戻り値は ssh の終了コード(gzip が途中で死ねば向こうの gunzip が途切れた入力で非ゼロにする)。stdout の扱いは runInherited と同じ
    private func sendCompressed(_ file: URL, remoteCommand: String) throws -> Int32 {
        let pipe = Pipe()
        let gzip = Process()
        gzip.executableURL = URL(fileURLWithPath: "/usr/bin/gzip")
        gzip.arguments = ["-1", "-c", file.path]
        gzip.standardInput = FileHandle.nullDevice
        gzip.standardOutput = pipe
        gzip.standardError = FileHandle.standardError
        let ssh = Process()
        ssh.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        ssh.arguments = sshBase + [host.sshTarget, remoteCommand]
        ssh.standardInput = pipe
        ssh.standardOutput = runInheritedStdoutGoesToStderr(mode: mode)
            ? FileHandle.standardError : FileHandle.standardOutput
        ssh.standardError = FileHandle.standardError
        let waitForGzip = ProcessExitWait.prepareBlocking(gzip)
        let waitForSsh = ProcessExitWait.prepareBlocking(ssh)
        try ssh.run()
        do { try gzip.run() } catch { ssh.terminate(); waitForSsh(); throw error }
        // 親の持つパイプの端を閉じる(残すと gzip の終了後も ssh の stdin に EOF が届かない)
        try? pipe.fileHandleForReading.close()
        try? pipe.fileHandleForWriting.close()
        let relayGzip = InterruptRelay.forwarding(to: gzip)
        let relaySsh = InterruptRelay.forwarding(to: ssh)
        defer { relayGzip.stop(); relaySsh.stop() }
        waitForGzip()
        waitForSsh()
        return gzip.terminationStatus == 0 ? ssh.terminationStatus : gzip.terminationStatus
    }

    /// 手元の製品が新しく、ランナーのツールと toolchain が完全に一致するときだけ、シナリオ実行バイナリを送って
    /// 子へ渡す引数を返す(`PrebuiltScenarios.decide`)。送らない・送れないときは空 = 子が今までどおり自分でビルドする。
    /// 置き場はディスパッチ単位ディレクトリの下(回収後の `cleanupDispatchDir` で一緒に消える)。`gzip -1` で流す
    /// (約 105 MB → 約 32 MB。LAN の M1Max で rsync -a 3.7 秒 → 1.5 秒。rsync -z は 3.4 秒で効かず、差分転送はプロジェクト間で 25% しか一致しない)
    private func sendPrebuiltScenarios(project: TestProject, layout: RemoteLayout, stamp: String,
                                       tool: RemoteToolMatch) -> [String] {
        let binary = ScenarioHost.freshBuiltBinary(project: project)
        let decision = PrebuiltScenarios.decide(.init(
            localBinaryFresh: binary != nil, digestMatches: tool.digestMatches,
            toolchainIdentical: tool.toolchainIdentical, toolFromWorkingTree: toolRev == nil))
        if case .skip(let reason) = decision {
            log("→ Not sending prebuilt scenarios (\(reason)) — \(host.sshTarget) builds them itself")
            return []
        }
        guard let binary else { return [] }
        let remotePath = PrebuiltScenarios.stagedPath(workDir: layout.workDir, stamp: stamp, productName: project.productName)
        let megabytes = ((try? FileManager.default.attributesOfItem(atPath: binary.path)[.size] as? NSNumber)?.intValue ?? 0) / 1_000_000
        log("==> sending the prebuilt scenarios (\(megabytes) MB) to \(host.sshTarget)")
        do {
            let status = try sendCompressed(
                binary, remoteCommand: PrebuiltSend.receiveCommand(
                    stagingDir: PrebuiltScenarios.stagingDir(workDir: layout.workDir, stamp: stamp), remotePath: remotePath))
            guard status == 0 else {
                log("⚠️ could not send the prebuilt scenarios (the transfer exited with \(status)) — \(host.sshTarget) builds them itself")
                return []
            }
        } catch {
            log("⚠️ could not send the prebuilt scenarios (\(describe(error))) — \(host.sshTarget) builds them itself")
            return []
        }
        return PrebuiltScenarios.args(remotePath: remotePath, originRoot: Self.packageRoot(of: project).path)
    }

    /// **届いた上での失敗は「列挙できなかった」と同じ扱いで ambient に倒す**(空の候補一覧なら XcodeSelection.resolve が
    /// .ambient を返す)—— 見えないだけで運用を止めない(候補が実在するのに一致しないケースだけを refused にする)。
    /// 失敗を返すのは、pin が無く、届かなかったときだけ(pin があれば一覧は要らない)
    private func resolveXcodeSelection(layout: RemoteLayout) -> Result<XcodeSelection.Outcome, SSHTransportFailure> {
        let pin = registeredEntry?.developerDir
        let probe = probeRemote("Xcode list") { try sshCapture(XcodeSelection.listCommand) }
        if probe.isTransportFailure, pin == nil { return .failure(SSHTransportFailure(detail: probe.failureDetail ?? "")) }
        let installed = XcodeSelection.parse(probe.capturedValue ?? "")
        return .success(XcodeSelection.resolve(
            localFingerprint: ToolchainFingerprint.current(), installed: installed, pin: pin))
    }

    private func remoteToolchainFingerprint(developerDir: String?) throws -> String {
        let prefix = developerDir.map { "export DEVELOPER_DIR=\(RemoteShell.quote($0)) && " } ?? ""
        // 1往復にまとめる(区切りの行の前後に分ける)。**前段が失敗したら後段を撃たない**(`&&`)= 直列の2回と同じく失敗で投げる
        let separator = "__fleetest_toolchain_separator__"
        let output = try sshCapture("\(prefix)xcodebuild -version && echo \(separator) && \(prefix)xcrun --sdk iphonesimulator --show-sdk-build-version")
        guard let range = output.range(of: "\n\(separator)\n") else {
            throw RemoteDispatchError.remoteSetupFailed("unexpected toolchain query output on \(host.sshTarget): \(output.suffix(200))")
        }
        return ToolchainFingerprint.compose(
            xcodeVersionOutput: String(output[..<range.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines),
            sdkBuild: String(output[range.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines))
    }

    // MARK: - 3. 転送

    private func transfer(project: TestProject, layout: RemoteLayout) throws {
        log("==> transferring \(project.name) to \(host.sshTarget)")
        let localProjectsDir = project.rootURL.deletingLastPathComponent().path
        let ignore = try RemoteTransferPlan.projectIgnore(project: project.name, localProjectsDir: localProjectsDir)
        logTransferIgnore(ignore)
        let args = ["rsync"] + RemoteTransferPlan.rsyncArgs(
            project: project.name, localProjectsDir: localProjectsDir,
            layout: layout, sshTarget: host.sshTarget, ignore: ignore)
        let status = try runInherited(args)
        guard status == 0 else {
            throw RemoteDispatchError.remoteSetupFailed("rsync exited with status \(status)")
        }
        // **ローカルエイリアスをランナーへ残さない**(FTCore.RunnerProfileView)。転送した
        // profiles/ を「そのランナーから見た姿」へ差し替える —— 向こうのデバイスは "local" になり、
        // 他機のデバイスは消える。子へ渡す --device-machine も local になる(RemoteRunArgs)
        // hostLabel が無い構築箇所(旧経路)では畳めない —— 畳む鍵はプロファイルが書く
        // エイリアスそのものなので、生の ssh 宛先しか無いときは差し替えずそのまま送る
        if let hostLabel, let failure = RunnerProfileTransfer.localizeAndUpload(
            localProjectDir: project.rootURL, project: project.name, alias: hostLabel,
            layout: layout, sshTarget: host.sshTarget) {
            throw RemoteDispatchError.remoteSetupFailed(failure)
        }
        transferWebViewCache()
    }

    /// WebView レベリング(AndroidWebViewUpdate)の供給元キャッシュをランナーへ届ける。
    /// 実機の無い機械は機内にドナーが居らず永遠に古いまま(M1Max が 124 で取り残され
    /// WebView シナリオがリモートレーンでだけ落ちた)。**失敗しても run は止めない**
    /// (レベリング自体が best-effort。版差は run を落とすより軽い)。android を含まない構成でも
    /// 一度だけ払う(この層では platform を解決しない。rsync は同版なら no-op)
    private func transferWebViewCache() {
        let localDir = AndroidWebViewUpdate.cacheDirectory()
        guard let names = try? FileManager.default.contentsOfDirectory(atPath: localDir.path),
              names.contains(where: { $0.hasSuffix(".apk") }) else { return }
        let remoteDir = "Library/Caches/fleetest/webview"
        // グロブ無しの固定コマンド(ssh 越しのグロブ禁止。RR-18.7)。
        // sshBase を通す(BatchMode/ConnectTimeout 無しだとパスワード入力で止まる・75 秒固まる)
        guard (try? runInherited(sshBase + [host.sshTarget, "mkdir -p \(remoteDir)"])) == 0 else {
            log("⚠️ could not prepare the WebView cache directory on \(host.sshTarget)"
                + " (continuing; WebView levelling on that runner keeps its local donors only)")
            return
        }
        let args = ["rsync"] + RemoteTransferPlan.webViewCacheRsyncArgs(
            localCacheDir: localDir.path, sshTarget: host.sshTarget, remoteCacheDir: remoteDir)
        if (try? runInherited(args)) != 0 {
            log("⚠️ could not transfer the WebView cache to \(host.sshTarget)"
                + " (continuing; WebView levelling on that runner keeps its local donors only)")
        }
    }

    /// ワークスペース(既定 `<project.rootURL>/workspace`。常に有効 = RR-17)を
    /// 用意し、リモートの子へ渡す `--workspace` の絶対パスを返す。**呼び出しは
    /// transfer() より先であること**(プロジェクトルート配下のときはここでのステージングだけを
    /// 行い、専用の rsync は行わない —— project の rsync(transfer)がそのまま運ぶので、
    /// 順序が逆だと直前にステージングしたファイルが漏れる)。
    ///
    /// 配下かどうかの判定は `WorkspaceRemoteDispatch.placement`(パス計算だけの純粋関数。
    /// Tests/FTCoreTests/RemoteDispatchTests.swift が固定する)。配下でない(明示指定で
    /// プロジェクト外を指した)ときだけ専用ミラー rsync を行う ―― ワークスペースを
    /// リポジトリ外(TestProjects/ の隣・上位等)に置く場合はプロジェクト転送の対象に
    /// 含まれないため
    private func prepareWorkspace(
        project: TestProject, profile: String, setOverrides: [String: RunProfileSetValue], layout: RemoteLayout
    ) throws -> String {
        let localWorkspaceURL = ProfileResolver.effectiveWorkspaceRoot(project: project, runName: profile)
        let created = (try? WorkspaceScaffold.ensure(root: localWorkspaceURL)) ?? []
        for name in created {
            log("==> created workspace/\(name)/ (missing scaffold directory)")
        }
        // マシン/デバイス解決を経由しない軽量読み(declaredWorkspace と同じ理由)。
        // インストール先の規則は WorkspaceAppStaging.installPath 1箇所と共有する
        // (ProfileResolver.resolve が ResolvedAppTarget.appPath を計算するのと同じ規則)。
        // installPath には entry.declared(宣言の生文字列)を渡す —— entry.source(絶対パス)は
        // このホストの repoRoot を含むため、リモートの子が自分自身で resolve() し直したときと
        // 名前空間がずれてしまう(WorkspaceAppStaging.installPath の doc)
        // `--set` は向こうの子へ中継するものと同じ上書きを当てる(`--set app=` は運ぶ原本を変える)
        for (key, entry) in ProfileResolver.declaredAppPaths(project: project, runName: profile, overrides: setOverrides)
            .sorted(by: { ($0.key.platform, $0.key.physical ? 1 : 0)
                          < ($1.key.platform, $1.key.physical ? 1 : 0) }) {
            let dest = WorkspaceAppStaging.installPath(declared: entry.declared,
                                                       workspaceRoot: localWorkspaceURL,
                                                       physical: key.physical)
            if try WorkspaceAppStaging.stageApp(source: entry.source, dest: dest) {
                log("==> staged \(key.platform)\(key.physical ? " physical-device" : "")"
                    + " app package into the workspace")
            }
            // 実機の in-app はアプリと同じ証明書で dylib に署名する。その鍵はこの Mac にしか無いことがあるので
            // ここで署名して隣に置く(ランナー機は自分で署名できないときだけ使う)。失敗しても run は止めない
            // = ランナー機では XCUITest へ縮退し、その理由を1行言う。**`key.physical` で絞らない** —— 実機用の
            // ビルドを `appPath` に書くプロファイルもある(Simulator 用ビルドは開発証明書を持たないので何もしない)
            if key.platform == "ios" {
                do {
                    if let line = try PresignedInAppDylib.prepare(appBundle: dest, repoRoot: localRepoRoot) {
                        log("==> \(line)")
                    }
                } catch {
                    log("==> warning: could not sign the in-app bridge for the physical-device app on this Mac"
                        + " (\(error.localizedDescription)); the runner falls back to XCUITest unless it holds the key")
                }
            }
        }

        switch WorkspaceRemoteDispatch.placement(
            workspaceRoot: localWorkspaceURL.path, projectRoot: project.rootURL.path,
            layout: layout, project: project.name
        ) {
        case .withinProject(let remotePath):
            return remotePath
        case .outsideProject:
            log("==> mirroring the workspace to \(host.sshTarget)")
            let ignore = try RemoteTransferPlan.workspaceIgnore(localWorkspaceDir: localWorkspaceURL.path)
            logTransferIgnore(ignore)
            let args = ["rsync"] + RemoteTransferPlan.workspaceRsyncArgs(
                localWorkspaceDir: localWorkspaceURL.path, project: project.name,
                layout: layout, sshTarget: host.sshTarget, ignore: ignore)
            let status = try runInherited(args)
            guard status == 0 else {
                throw RemoteDispatchError.remoteSetupFailed("workspace rsync exited with status \(status)")
            }
            return layout.workspaceDir(project.name)
        }
    }

    /// 除外が効いているかを受け手が転送ログで確かめられるようにする(宣言があるときだけ1行。
    /// 黙って効くと「ランナーの台帳がまだ上書きされる」ときに宣言が読まれたのか分からない)
    private func logTransferIgnore(_ ignore: TransferIgnore.Scan) {
        guard !ignore.files.isEmpty else { return }
        log("==> \(TransferIgnore.fileName): \(ignore.excludePatterns.count) exclude pattern(s)"
            + " from \(ignore.files.joined(separator: ", ")) (kept out of the transfer and of --delete)")
    }

    // MARK: - 4. 実行(行単位で中継)

    /// timeoutSeconds が nil(見積り不能。RemoteTimeout.seconds 参照)のときだけ知らせる ——
    /// 30分の下限で気づかず打ち切られていた欠陥2の裏返しで、今度は「本当に無期限で待つ」ことを
    /// 黙らせない(欠陥1の skipBuild ignoredWithNote と同じ規律)
    private func announceTimeout(_ timeoutSeconds: Int?) {
        guard timeoutSeconds == nil else { return }
        log("note: no automatic timeout (the scenario count is not known ahead of the run) —"
            + " waiting indefinitely; pass --remote-timeout to cap it")
    }

    /// ssh の stdout を StreamLineSplitter で行に割り、リモート絶対パスをローカルパスへ
    /// 書き換えて即 stdout へ中継する(cliRun/apiRun 共通。apiRun は中継行=NDJSON そのものなので
    /// 常に本物の stdout へ出す。進行メッセージは log() 経由で別に stderr へ逃がす)
    /// 登録簿の `fmConcurrency` を **ssh 宛先で**引く。マシン名ではなく host で引くのは、
    /// ここまで来た時点でエイリアスは解決済みで、手元にあるのが ssh 実体だから。
    /// 未登録・未設定なら nil = ランナー側の既定に任せる
    /// 登録簿のこの機械の行。**鍵は host(ssh 実体)** —— エイリアス(machine)は頻繁に変わりうるので
    /// 引く鍵にしない(RR-0)
    private var registeredEntry: RemoteHostEntry? {
        LocalConfig.load().remoteHosts?.first { $0.host == host.sshTarget }
    }

    private var registeredFMConcurrency: Int? { registeredEntry?.fmConcurrency }

    private func runRemoteAndRelay(fleetestArgs: [String], layout: RemoteLayout,
                                   timeoutSeconds: Int?, stamp: String, project: String, localRoot: String,
                                   developerDir: String?,
                                   interruptFlag: DispatchInterruptFlag, linkedToParent: Bool,
                                   lockLink: RemoteLockLink? = nil,
                                   onRunStarted: @escaping @Sendable () -> Void = {}) throws -> Int32 {
        log("==> running on \(host.sshTarget): fleetest \(fleetestArgs.joined(separator: " "))")
        let command = RemoteShell.remoteRunCommand(layout: layout, fleetestArgs: fleetestArgs,
                                                   issuer: LocalConfig.resolveIssuerId(),
                                                   fmConcurrency: registeredFMConcurrency,
                                                   occlusionDumpDir: layout.dispatchReportDir(stamp: stamp) + "/occlusion",
                                                   runMarker: layout.dispatchRunMarker(stamp: stamp),
                                                   developerDir: developerDir)
        // ssh を「このプロセスが死んだら止まる」包みに入れる(孤児の ssh がリモートの run を出力の write で
        // 止めたままにする。理由は ParentBoundCommand の冒頭)
        // ロックの待ちの時間だけ期限を延ばす(発行元のサーバーが数える)。延長の合計の上限は元の期限
        let extender: RemoteLockWaitExtender? = lockLink.flatMap { link in
            timeoutSeconds.map { total in
                RemoteLockWaitExtender(listener: link.machineSocket, capMs: total * 1000,
                                       connect: { try? RunLockControl.connect(path: link.controlSocket) })
            }
        }
        let status = try runInheritedWithLineRewrite(
            ParentBoundCommand.wrap(sshRunBase + (lockLink?.sshArgs ?? []) + [host.sshTarget, command],
                                    parentPID: ProcessInfo.processInfo.processIdentifier),
            layout: layout, timeoutSeconds: timeoutSeconds, stamp: stamp, project: project, localRoot: localRoot,
            interruptFlag: interruptFlag, linkedToParent: linkedToParent, lockWaitExtender: extender,
            onRunStarted: onRunStarted)
        if status == 90 {
            log("==> the remote fleetest binary is missing — build it on the remote first"
                + " (swift build --product fleetest)")
        } else if status == 91 {
            log("==> this issuer has no runner workspace on \(host.sshTarget) yet"
                + " — run `fleetest remote setup \(host.sshTarget)` once for this issuer (RR-18)")
        }
        return status
    }

    /// リモートの workDir に対応する手元の場所 = 受け手のパッケージ(`TestProjects/<proj>` の2つ上)。
    /// `localRepoRoot` はツールのクローンで、外部構成ではパッケージと別の場所(置換先にすると手元に無いパスを表示した)
    static func packageRoot(of project: TestProject) -> URL {
        project.rootURL.deletingLastPathComponent().deletingLastPathComponent()
    }

    /// 進行メッセージの出し分け(cliRun=stdout / apiRun=stderr)。apiRun の stdout は
    /// runRemoteAndRelay が中継する NDJSON 専用のため、人間向け行を混ぜると拡張側の
    /// 行パースが壊れる
    func log(_ message: String) {
        switch mode {
        case .cliRun:
            // **stdout が端末でないときは行バッファが効かず、進行が最後まで出ない**。
            // ディスパッチは分単位で無音になり得るので(リモートのビルド)、CI やエージェントが
            // ログへリダイレクトすると「止まったのか進んでいるのか」を判断できない。
            // ConsoleOut は libc のバッファを通さないのでそのまま届く(かつ他の書き手と
            // ロックを共有するので割り込まれない)
            ConsoleOut.out(message)
        case .apiRun:
            ConsoleOut.err(message)
        }
    }

    // MARK: - process helpers

    /// 全 ssh 共通の基底引数。
    /// キープアライブ(`SSHOptions.keepAliveArgs`)は接続**後**に黙って死んだ回線を切るためのもので
    /// ConnectTimeout(接続そのものの上限)とは効く場面が別 — 両方要る
    var sshBase: [String] {
        ["ssh"] + SSHOptions.batchConnectArgs + SSHOptions.keepAliveArgs
    }

    /// リモート実行専用(RR-16.1): `-tt` で疑似 TTY を強制割り当てると、ローカル ssh が
    /// SIGTERM/SIGKILL で落ちたとき SIGHUP がリモートのプロセスグループへ伝わり、キャンセルが
    /// 伝播する。照会系(sshBase)には付けない — TTY 化で stdout に CR が混ざり
    /// git rev-parse 等のキャプチャ結果を汚す
    private var sshRunBase: [String] { sshBase + ["-tt"] }

    /// 適合チェックの照会。**失敗を「値が無い」に潰さず理由を持ち帰る**(RemoteCompat.ProbeOutcome)。
    /// 判定は緩めない —— 2回とも失敗すれば非互換のまま落ちる。
    ///
    /// **1回だけ引き直す**: ssh の単発失敗はレーンごと(= シナリオ数本)を捨てるのに対し、
    /// 引き直しの費用は ssh 1往復。**待ち時間は置かない** —— 何秒待てば直るかを言える根拠が
    /// 無い定数はここに要らない(CLAUDE.md「根拠のない定数は排除」)
    private func probeRemote(_ label: String,
                             _ body: () throws -> String) -> RemoteCompat.ProbeOutcome {
        do {
            return .value(try body())
        } catch {
            log("warning: could not query the remote \(label) (\(describe(error))) — retrying once")
            do {
                return .value(try body())
            } catch {
                return .failed(detail: describe(error), transport: Self.isTransportFailure(error))
            }
        }
    }

    /// LocalizedError は errorDescription、それ以外は説明を採る(ShellError は
    /// CustomStringConvertible なので "\(error)" が期限切れの文面になる)
    func describe(_ error: Error) -> String {
        (error as? LocalizedError)?.errorDescription ?? "\(error)"
    }

    /// ssh が自分の失敗で返す終了コード(ssh(1) の EXIT STATUS)
    static let sshOwnFailureStatus: Int32 = 255

    /// 照会の失敗が「届かなかった」か(ssh 自身の失敗・打ち切り)。型で決める(文言を見ない)
    /// ssh の 255 は接続の失敗のほか、認証・ホスト鍵の検証の失敗と、向こうのコマンド自身の 255 も含む(ssh からは区別できない)。
    /// それらも「届かなかった」として試し直しに回る。接続・認証・ホスト鍵の失敗なら取り直しは毎回断られるだけでロックは握らない。
    /// 向こうのコマンド自身の 255 は接続できるので取り直しが通り、その機械へ次の子を起こして同じ 122 で抜ける(対象ごとに1回ずつ)(DR-256)
    static func isTransportFailure(_ error: Error) -> Bool {
        if error is SSHTransportFailure { return true }
        if case ShellError.timedOut = error { return true }
        return false
    }

    func sshCapture(_ command: String) throws -> String {
        let result = try Shell.run(sshBase + [host.sshTarget, command],
                                    timeout: Self.sshCaptureTimeoutSeconds)
        guard result.status == 0 else {
            let detail = "ssh command failed (status \(result.status)): \(command)\n\(result.tail)"
            // 255 = ssh 自身の失敗(接続できない・切れた)。それ以外の非 0 は向こうのコマンドの終了コード
            if result.status == Self.sshOwnFailureStatus { throw SSHTransportFailure(detail: detail) }
            throw RemoteDispatchError.remoteSetupFailed(detail)
        }
        return result.output.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// stdout/stderr を継承して起動する(バッファせずそのまま端末へ流す。rsync/ssh 転送は
    /// 進行を人間が見る対話用途)。**apiRun では stdout を親の stderr へ逃がす**
    /// (`runInheritedStdoutGoesToStderr`)—— 既定の rsyncArgs(-az --delete のみ)は成功時 stdout に
    /// 何も出さないが、この関数は `ssh … mkdir -p` にも使われ、ランナー機のシェル初期化ファイル
    /// (.zshenv の echo 等)が出したものは止められない。apiRun の stdout は NDJSON 専用の契約
    /// (RemoteDispatchMode の doc)なので、混入を防げない経路はそちらへ寄せる
    @discardableResult
    private func runInherited(_ argv: [String]) throws -> Int32 {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        process.arguments = argv
        process.standardOutput = runInheritedStdoutGoesToStderr(mode: mode)
            ? FileHandle.standardError : FileHandle.standardOutput
        process.standardError = FileHandle.standardError
        let waitForExit = ProcessExitWait.prepareBlocking(process)
        try process.run()
        // 中断はこの ssh へ伝える(親を殺しただけでは子は死なず、リモートが走り続ける。
        // InterruptRelay の宣言)
        let relay = InterruptRelay.forwarding(to: process)
        defer { relay.stop() }
        waitForExit()
        return process.terminationStatus
    }

    /// ssh の stdout を Pipe で受け行単位に組み立て直し、各行を RemotePathRewrite にかけて
    /// ConsoleOut.out(stdout) する。stderr は継承のまま。パイプ 64KB 飽和で子がブロックする罠を避けるため
    /// 読み取りは別スレッドで行う。期限超過時は SIGTERM→2秒猶予→SIGKILL(Shell.runRaw の
    /// timeout 経路と同じ規律)。stdin は /dev/null(`-tt` は TTY として stdin を要求するが、ディスパッチは
    /// 対話しない)。**親とつながる子(`--work-queue` / `--run-memo-link`)だけは親の返事を渡す**(下の standardInput)。**timeoutSeconds nil = 無期限**
    /// (`.distantFuture` を渡す。欠陥2: RemoteTimeout.seconds がシナリオ数不明を表す nil)。
    /// **`interruptFlag` に既定値を置かない** —— 呼び出し元(runRemoteAndRelay)は
    /// ssh 起動の直前で一度確かめてから呼ぶが、コマンド組み立てや `process.run()` 自体の間にも
    /// 中断は届きうる。forwarding を登録した直後にもう一度確かめ、既に立っていれば forwarding が
    /// 撃つのと同じ操作(SIGTERM)を自分で撃つ
    private func runInheritedWithLineRewrite(_ argv: [String], layout: RemoteLayout,
                                             timeoutSeconds: Int?, stamp: String,
                                             project: String, localRoot: String,
                                             interruptFlag: DispatchInterruptFlag,
                                             linkedToParent: Bool,
                                             lockWaitExtender: RemoteLockWaitExtender? = nil,
                                             onRunStarted: @escaping @Sendable () -> Void = {}) throws -> Int32 {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        process.arguments = argv
        // 親とつながる子(--work-queue / --run-memo-link)のときだけ親の返事を ssh へ渡す。`-tt` は変えない(中断の SIGHUP の役)。
        // **fd 0 ではなく移した fd**(WorkQueueStdin.claim)を渡す —— run の入口で fd 0 は /dev/null に差し替え済み
        // (渡すとリモートへ返事が1本も届かない)。差し替えは、結果の回収などで起こす別の ssh が stdin を読んで返事を横取りしないため
        process.standardInput = linkedToParent
            ? FileHandle(fileDescriptor: WorkQueueStdin.claim(), closeOnDealloc: false) : FileHandle.nullDevice
        let stdoutPipe = Pipe()
        process.standardOutput = stdoutPipe
        process.standardError = FileHandle.standardError
        let waitExit = ProcessExitWait.prepareTimed(process)  // 契約: run() より前に設定
        let readHandle = stdoutPipe.fileHandleForReading
        let readDone = DispatchSemaphore(value: 0)
        let splitter = StreamLineSplitter()
        // **写す先は workDir**(base ではない。collectJUnit と同じ理由)
        let remoteRoot = layout.workDir
        let mode = self.mode
        // 向こうの run の開始行(`RemoteRelay.isRunStartLine`)を最初に中継した時点で onRunStarted(準備中の表示を外す)
        let runStarted = LockedValue(false)
        let lineObserver = mode == .apiRun ? runLineObserver : nil
        @Sendable func relayLine(_ line: String) {
            lineObserver?(line)
            if RemoteRelay.isRunStartLine(line),
               runStarted.withLock({ started -> Bool in defer { started = true }; return !started }) { onRunStarted() }
            // 親子の配りの行(WorkQueueProtocol)は書き換えず、そのまま stdout へ(api run の機械可読行でもある)
            if WorkQueueProtocol.isWorkLine(line) {
                ConsoleOut.out(line)
                return
            }
            // ディスパッチ単位の隔離先 → 回収先(reports/)を**先に**当てる(collectJUnit と
            // 同じ順序 — 理由は RemoteReportLink.rewriteDispatchReportPaths の宣言)
            let reportsRedirected = RemoteReportLink.rewriteDispatchReportPaths(
                line, stamp: stamp, project: project)
            let rewritten = RemotePathRewrite.rewrite(
                reportsRedirected, remoteRoot: remoteRoot, localRoot: localRoot)
            // `-tt`(擬似 TTY)はリモートの stderr を stdout に合流させる。apiRun の stdout は
            // NDJSON 専用の契約なので、機械可読行だけを stdout へ流し、リモートの人間向け診断は
            // stderr へ振り分け直す(localhost E2E で混入を実測)
            if mode == .apiRun, !RemoteRelay.isMachineReadableLine(rewritten) {
                ConsoleOut.err(rewritten)
                return
            }
            ConsoleOut.out(mode == .apiRun ? RemoteRelay.strippingWorkerDeviceKeys(rewritten) : rewritten)
        }
        try process.run()
        DedicatedThread.start(name: "fleetest.remote.relay") {
            while true {
                // availableData = 届いた分だけ返す(readData(ofLength:) は length か EOF まで
                // 貯めるので、NDJSON 中継が ssh の終了時の一括になる。実測)。
                // **1回ごとに解放の区切り**(autoreleasepool)—— 自動解放の NSData が抜けないループで溜まる
                let eof: Bool = autoreleasepool {
                    let chunk = readHandle.availableData
                    if chunk.isEmpty { return true }   // 子の終了/kill による書込端クローズで EOF
                    for line in splitter.feed(chunk) { relayLine(line) }
                    return false
                }
                if eof { break }
            }
            readDone.signal()
        }
        // 中断をこの ssh へ伝える(runInherited と同じ理由。これが無いと fleetest を kill しても
        // ssh が生き残り、-tt による SIGHUP がリモートへ届かない)
        let relay = InterruptRelay.forwarding(to: process)
        defer { relay.stop() }
        // **登録の直前までに届いていた中断を閉じる**(宣言は関数冒頭参照)
        if interruptFlag.interrupted { process.terminate() }
        // 期限に達したら、ロックの待ちで止まっていた時間(発行元のサーバーが数えた累計)のぶんだけ延ばす(RR-8.5。繰り返しの規則は
        // `RemoteDeadlineWait`)。接続が無ければ延ばさない。**延ばせるのは多マシンの run の中継役(`lockWaitExtender` を持つ子)だけ**
        let deadlineResult = RemoteDeadlineWait.run(
            initialDeadline: timeoutSeconds.map { DispatchTime.now() + .seconds($0) } ?? .distantFuture,
            waitExit: waitExit, capMs: (timeoutSeconds ?? 0) * 1000,
            extension: lockWaitExtender.map { extender in { extender.additionalMs() } }, log: { log($0) })
        let timedOut = deadlineResult.timedOut
        if timedOut {
            process.terminate()                        // SIGTERM; -tt が SIGHUP をリモートへ伝える(RR-16.1)
            if waitExit(.now() + 2.0) == .timedOut {   // 猶予後も生存していれば強制終了
                kill(process.processIdentifier, SIGKILL)
                _ = waitExit(.distantFuture)            // reap(terminationHandler 発火)を待つ
            }
            readDone.wait()
            if let remaining = splitter.flush() { relayLine(remaining) }
            let baseSeconds = timeoutSeconds ?? 0
            let extendedSeconds = deadlineResult.extendedMs / 1000
            let timeoutDescription: String = extendedSeconds > 0
                ? "after \(baseSeconds + extendedSeconds)s (\(baseSeconds)s + \(extendedSeconds)s extended for run-wide lock waits)"
                : "after \(baseSeconds)s"
            throw RemoteDispatchError.remoteRunTimedOut(
                timeoutDescription + " (the remote process was signalled;"
                + " run `fleetest remote clean <host>` if devices remain busy)")
        }
        readDone.wait()
        if let remaining = splitter.flush() { relayLine(remaining) }
        return process.terminationStatus
    }
}
