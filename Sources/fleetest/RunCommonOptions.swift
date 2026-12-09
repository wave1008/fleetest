// `fleetest run`(RunScenarios)と `fleetest api run`(ApiRunCommand)が共有するオプション宣言と、
// 両者に重複していた validate() の規則。**片方だけに足す事故を防ぐ置き場** —— 共通の規則はここ、
// コマンド固有の規則(--scenario・--port の個数・timeouts・--fleet 等)は各 validate() に残す。
// 両者のフラグ集合の差は RunCommandFlagParityTests が固定する。
//
// **validate() の評価順序は2コマンドで違う**(run は --set の検査が platform/profile の検査より前・
// api run は後。api run は --port の個数と timeouts の検査が規則の間に挟まる)。1つの関数にまとめると
// 1打鍵で複数の規則に当たったときの最初のエラーが変わるので、規則の塊ごとの関数にして
// 各 validate() が従来の順序で呼ぶ。

import ArgumentParser
import FTCore
import FTRemote
import Foundation

struct RunCommonOptions: ParsableArguments {
    @Option(help: "Test project name (defaults to the only one in TestProjects/, or the default project)")
    var project: String?

    /// 繰り返せるのは `fleetest run` だけ(複数対象の1回実行 = RR-8.2)。`api run` は validate() で2つ以上を断る。
    /// **単一プロファイルの経路は全部 `profile`(先頭の1つ)を読む** —— 2つ以上のときは run() が先に
    /// MultiTargetRunner へ分岐するので、単一経路に複数値は届かない
    @Option(name: .customLong("profile"),
            help: "Run profile name (profiles/runs/<name>.json). Includes device provisioning and auto-install. Cannot be combined with --platform/--port/--serial/--app-id. `fleetest run` accepts it more than once to run several profiles of the project in one invocation (see --target)")
    var profiles: [String] = []

    var profile: String? { profiles.first }

    /// 実行プロファイルの `variants` の名前で絞る(繰り返し可)。知らない名前・`variants` の無いプロファイルは実行前にエラー。
    /// `--scenario ID@variant`・`--failed` と併用したら積集合(`RunVariantPlan`)
    @Option(name: .customLong("variant"),
            help: "Run only these variants of the run profile's \"variants\" (repeatable; default: every variant). Combined with --scenario ID@variant or --failed it keeps the units both select")
    var variantNames: [String] = []

    @Flag(name: .customLong("skip-build"), help: "Skip the swift build before running")
    var skipBuild = false

    @Flag(name: .customLong("no-lpt"),
          help: "Disable LPT ordering (longest past runtime first) and dispatch in scenario ID order")
    var noLPT = false

    @Option(name: .customLong("lpt-history-runs"),
            help: "Number of past runs to read for LPT ordering (newest first, default 5)")
    var lptHistoryRuns: Int?

    /// `platform` は non-Optional にしない —— 既定値を持たせると「指定された」と「既定のまま」が
    /// 区別できず、`--profile` との併用禁止のような検査ができなくなる(DriverOptions と同じ規律)。
    /// 省略時の推定は各コマンドの `resolvedPlatform`(`DeviceTargetConsistency.defaultPlatform`)
    @Option(help: "Target platform: ios / android (default ios; cannot be combined with --profile)")
    var platform: String?

    @Option(help: "Android device serial (adb -s; defaults to the only connected device. Cannot be combined with --profile)")
    var serial: String?

    /// 実行プロファイル無しで回すときのアプリの指定。--profile があればそちらのアプリプロファイルから
    /// 解決されるので併用不可。**2コマンドで揃える** —— 「app が解決できない」のエラーは --app-id を勧めるが、
    /// 拡張は api run を使うので、片方に無いと「言われたとおりにしたらオプションが無い」で行き止まりになる
    @Option(name: .customLong("app-id"),
            help: "Default app (bundle ID / package name) for runs without --profile. Cannot be combined with --profile (the app profile supplies the bundle ID)")
    var appID: String?

    @Option(name: .customLong("remote-dir"),
            help: "Runner-only base directory on the remote host (holds its own clone and workspace; default: the host registry's entry, or ~/fleetest-runner). Must NOT point at an existing local install of fleetest")
    var remoteDir: String?

    @Option(name: .customLong("remote-timeout"),
            help: "Timeout in seconds for the whole remote dispatch (default: auto, sized from the scenario count; see docs/user-docs/fleet/remote_runners.md)")
    var remoteTimeout: Int?

    @Option(name: .customLong("device"), parsing: .upToNextOption,
            help: ArgumentHelp("Run on only these devices of the run profile (device names as written in "
                + "the run profile). Repeatable; defaults to every device the run profile lists. "
                + "Used by the per-host sub-runs when one run profile spans devices on several machines"))
    var devices: [String] = []

    /// **どの機械のデバイスを使うか**。`--device` は名前でしか絞れないが、一意なのは (host, name)
    /// なので、名前だけだと別の機械の同名デバイスまで掴む(RR-13)。
    /// マシン別サブ実行が自分で付ける値で、手で打つものではない
    @Option(name: .customLong("device-machine"),
            help: ArgumentHelp(
                "Only use the devices assigned to this machine (\"local\" or a registered host name). "
                + "Set by the per-host sub-runs; not for hand use",
                visibility: .hidden))
    var deviceMachine: String?

    /// `--device <name>` の名前が実行プロファイルの2つ以上の機械に当たるとき、黙って全機械で
    /// 回ってしまう既定を明示させる口(RunDeviceMachineAmbiguity。run と api run で共有)。
    /// 無指定・--runner/--device-machine 無指定でその状況になったら実行前に断る(各 run() 参照)
    @Flag(name: .customLong("all-machines"),
          help: ArgumentHelp("Run on every machine a --device name matches, instead of refusing "
            + "when it matches devices on more than one machine (the previous default behavior). "
            + "Cannot be combined with --runner/--device-machine (those already restrict the run "
            + "to one machine)"))
    var allMachines = false

    /// **単一のリモートへのディスパッチでだけ**効く(`validateToolSync` / `rejectToolSyncOutsideSingleRemote`)。
    /// 子プロセス(マシン別サブ実行・リモートの子)へは**渡さない**(`ToolSyncForwardingTests`)
    @Flag(name: .customLong("align"),
          help: ArgumentHelp("Before dispatching to a remote runner, bring the runner's tool clone to this machine's "
            + "working tree (or --tool-rev) and build it, the same as `fleetest remote align`. Does nothing when it already "
            + "matches; stops without touching the runner when this machine is behind or has diverged. Only for a dispatch "
            + "to one remote runner (--runner <machine>)"))
    var align = false

    @Option(name: .customLong("tool-rev"),
            help: ArgumentHelp("Compare the runner's tool version with this commit (any commit-ish of the local clone, "
                + "e.g. HEAD) instead of the working tree. Pair it with `fleetest remote align <runner> --tool-rev <same>` "
                + "(or --align) to run the version before a fix on one runner while another runner runs the working tree. "
                + "Scenarios (TestProjects/) are still sent from the working tree. Only for a dispatch to one remote runner"))
    var toolRev: String?

    /// 同じ実行から分かれた run を束ねる鍵(FTCore.RunMetaRecord.runGroup)。**発行は
    /// マシン別サブ実行の親だけ**で、子は受け取った値をそのまま run.json に書く(自分で作らない)。
    /// 手で打つものではない
    @Option(name: .customLong("run-group"),
            help: ArgumentHelp(
                "Group key shared by the per-machine sub-runs of one execution. "
                + "Set by the per-host sub-runs; not for hand use",
                visibility: .hidden))
    var runGroup: String?

    /// **手で打つものではない**。マシンをまたぐ run の親がシナリオを1本ずつ配る口(RR-8.1)。
    /// 子は全候補のシナリオを知った上で、空いたデバイスごとに stdout へ要求を1行出し、stdin の返事
    /// (`FTCore.WorkQueueProtocol`)で配られた分だけ回す。ssh 越しの子へは `RemoteRunArgs` が中継する
    @Flag(name: .customLong("work-queue"),
          help: ArgumentHelp(
            "Internal: take scenarios one at a time from the parent of a multi-machine run "
            + "(requests on stdout, replies on stdin). Set by the parent; not for hand use",
            visibility: .hidden))
    var workQueue = false

    /// **手で打つものではない**。マシンをまたぐ run の親(発行元)と stdin / stdout の行でつながる子であることの印。
    /// run メモ(DR-208)を発行元の通し番号の順に全マシンへそろえる通り道で、`--work-queue`(動的な割り振り)の子は
    /// これも含む。`--broadcast`・レスポンス計測の run・静的な割り振りの子は、これだけでつながる。ssh 越しの子へは `RemoteRunArgs` が中継する
    @Flag(name: .customLong("run-memo-link"),
          help: ArgumentHelp(
            "Internal: share run memo values with the parent of a multi-machine run "
            + "(lines on stdout and stdin). Set by the parent; not for hand use",
            visibility: .hidden))
    var runMemoLink = false

    /// **手で打つものではない**。`--fleet` のエントリの印。別々の run どうしでロック(withRunLock)を共有できないので、
    /// ロックを呼ぶと英語の失敗になる(黙って割れない)。ssh 越しの子へは `RemoteRunArgs` が中継する
    @Flag(name: .customLong("fleet-entry"),
          help: ArgumentHelp(
            "Internal: this run is one entry of a --fleet run, so run-wide locks are refused. "
            + "Set by --fleet; not for hand use",
            visibility: .hidden))
    var fleetEntry = false

    /// **手で打つものではない**。マシンをまたぐ run の発行元が子へ渡す、ロックのサーバー(unix ソケット)のパス。親とつながった子はこれを
    /// 受けたときだけ run 全体のロックを使える(受けていない子は「呼んだら失敗」)。値の意味は子の種類で違う:
    /// 手元の子(`--runner local`)= 発行元の手元の待ち受け(その子が直接つなぐ)・リモートの機械向けの子(中継役。`--lock-control-socket` と組)=
    /// **そのディスパッチの待ち受け**(ssh の `-R` の転送先と識別子)。中継役は向こうの run へ転送元のパスを `RemoteRunArgs` で渡し直す
    @Option(name: .customLong("lock-socket"),
            help: ArgumentHelp(
            "Internal: path of the run lock server socket the parent of a multi-machine run hands to this child "
            + "(for a relay to a remote machine, the socket of that dispatch, which the relay forwards over ssh). "
            + "Set by the parent; not for hand use",
            visibility: .hidden))
    var lockSocket: String?

    /// **手で打つものではない**。発行元が**リモートの機械向けの子(中継役 = `run --runner <機>`)にだけ**渡す、発行元の手元の待ち受けのパス
    /// (`--lock-socket` はその機械の待ち受け)。中継役は ssh が終わったとき・向こうの run の終わりを確かめたとき、ここへ知らせる
    @Option(name: .customLong("lock-control-socket"),
            help: ArgumentHelp(
            "Internal: path of the parent's local run lock socket, used by the relay of a remote machine "
            + "to report the end of ssh and of the remote run. Set by the parent; not for hand use",
            visibility: .hidden))
    var lockControlSocket: String?

    /// 親とつながる子か(`--work-queue` は含む)。run の入口で stdin を移す条件
    var linkedToParent: Bool { workQueue || runMemoLink }

    /// **手で打つものではない**。RemoteRunDispatcher がミラー後の絶対パスを渡す
    /// (Sources/FTRemote/RemoteDispatch.swift の RemoteRunArgs.build)。プロファイルの
    /// `remoteControl.workspace` を上書きし、appPath のインストール先(ステージ先。原本の解決基準は
    /// 常にリポジトリルートで不変)をそちらへ切り替える(ProfileResolver.resolve の
    /// workspaceOverride / WorkspaceAppStaging 参照)
    @Option(help: ArgumentHelp(
        "Override this run profile's remoteControl.workspace (where the staged appPath package is "
        + "installed from). Set by the remote dispatcher on the far side; not for hand use",
        visibility: .hidden))
    var workspace: String?
}

// MARK: - 共通の検査(文言は RunRejectionParityTests が両コマンドの一致を固定する)

extension RunCommonOptions {
    /// 判定は DriverOptions の1箇所。両 validate() の先頭
    static func rejectZeroPorts(_ ports: [UInt16]) throws {
        try ports.forEach { try DriverOptions.rejectZeroPort($0) }
    }

    /// 空(空白のみ含む)の `--report-dir` を断る。空文字は基準ディレクトリそのものに解かれ、レポートが
    /// カレントディレクトリ(リポジトリ直下)へ散らばる。判定は `RunProfileDocument.isBlankReportDir` の1箇所
    /// (`--set reportDir=`・プロファイルの reportDir も同じ判定)。両 validate() が呼ぶ
    static func rejectBlankReportDir(_ reportDir: String?) throws {
        if let reportDir, RunProfileDocument.isBlankReportDir(reportDir) {
            throw ValidationError("--report-dir must not be empty (omit it to use reports/)")
        }
    }

    /// 書けない `--report-dir` を断る。レポートは run の後に書くので、書けない先は始める前に言う
    /// (`--junit` と同じ。判定は `JUnitOutputPath.unwritableDirectoryReason` の1箇所)。両 validate() が呼ぶ
    static func rejectUnwritableReportDir(_ reportDir: String?) throws {
        guard let reportDir, !RunProfileDocument.isBlankReportDir(reportDir) else { return }
        if let reason = JUnitOutputPath.unwritableDirectoryReason(path: reportDir) {
            throw ValidationError("--report-dir \(reportDir) cannot be written: \(reason)")
        }
    }

    /// 負の `--wait-lock`(0 = 待たない)を断る。両 validate() が呼ぶ
    static func rejectNegativeWaitLock(_ waitLock: Int?) throws {
        if let waitLock, waitLock < 0 {
            throw ValidationError("--wait-lock must be zero or a positive number of seconds (got \(waitLock))")
        }
    }

    /// 同じ `--port` の重複を断る(同じブリッジ = 同じ Simulator に iOS ワーカーが2つ並び、同じデバイスで
    /// 2本のシナリオが同時に走る)。`fleetest run` の validate() が呼ぶ(`api run` は --port 2つ以上を別の文言で断る)
    static func rejectDuplicatePorts(_ ports: [UInt16]) throws {
        var seen: Set<UInt16> = []
        for port in ports where !seen.insert(port).inserted {
            throw ValidationError("--port \(port) was given more than once (each port is one device; pass distinct ports)")
        }
    }

    /// `--platform` の値の検査と、`--profile` との併用禁止(platform/port/serial/app-id)。
    /// `--platform` は dry-run でも検証する(`ios{}`/`android{}` の選択に直結するので、
    /// 大文字違い等が黙って両方を実行してしまう)。ports はコマンド固有の宣言なので引数で受ける
    func validateTargeting(ports: [UInt16]) throws {
        if let platform, !RunWorker.knownPlatforms.contains(platform) {
            throw ValidationError("--platform must be one of "
                + "\(RunWorker.knownPlatforms.sorted().joined(separator: "/")): \(platform)")
        }
        if profile != nil && (platform != nil || !ports.isEmpty || serial != nil) {
            throw ValidationError("--profile cannot be combined with --platform/--port/--serial")
        }
        // 明示した --platform と反対の OS の宛先(android に --port・ios に --serial)は、その OS では使われず黙って無視される。
        // platform 省略で両方の宛先を渡す形は断らない(シナリオごとの platform で両 OS を回す経路がある)。
        // 判定は MCP と共有の DeviceTargetConsistency・文言は DriverOptions
        if platform != nil,
           let mismatch = DeviceTargetConsistency.mismatch(
               platform: platform, gaveIOSTarget: !ports.isEmpty, gaveAndroidTarget: serial != nil) {
            throw ValidationError(DriverOptions.deviceTargetMismatchMessage(mismatch))
        }
        if profile != nil && appID != nil {
            throw ValidationError("--app-id cannot be combined with --profile (the app profile supplies the bundle ID)")
        }
    }

    /// プロファイルのバリアントの宣言と `--variant` / `--scenario ID@variant` の検査(未知の名前・`variants` の無いプロファイル)から展開の計画を作る。
    /// `fleetest run` / `api run` / 機械分担 / 複数対象が共有する入口(ID だけの選択は `ScenarioSelection.idsStrippingVariants`)
    static func variantPlan(project: TestProject, profile: String?, overrides: [String: RunProfileSetValue],
                            variantNames: [String], selectors: [String]) throws -> RunVariantPlan {
        let declared = try profile.map {
            try ProfileResolver.declaredVariants(project: project, runName: $0, overrides: overrides)
        } ?? []
        do {
            return try RunVariantPlan.make(declared: declared, variantNames: variantNames, selectors: selectors, profile: profile)
        } catch let error as RunVariantPlanError {
            throw ValidationError(error.localizedDescription)
        }
    }

    /// **プロファイル無しの run は `--app-id` が要る**(アプリの供給元は実行プロファイルか `--app-id` だけ = `ScenarioAppResolution`)。
    /// 無いまま始めると、鍵を待った後にシナリオごとの子が「No app could be resolved」で落ちる。引数だけで確定するので鍵の前に1回だけ断る。
    /// dry-run は構文検査だけなので通す(ステップ説明は代替表記になる)が、本番では断られる旨を1行言う。`--fleet` は各エントリが自分の
    /// プロファイルを持つので対象外。run と api run の両 validate() が呼ぶ(`hasFleet`: api run は false)
    func rejectProfilelessRunWithoutApp(hasFleet: Bool, dryRun: Bool) throws {
        guard profile == nil, !hasFleet,
              (appID?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "").isEmpty else { return }
        if dryRun {
            ConsoleOut.err("note: without --profile or --app-id this dry-run checks syntax only (the app is shown as"
                + " \(ScenarioAppResolution.dryRunPlaceholder)); a real run would be refused")
            return
        }
        throw ValidationError("No app could be resolved: a run without --profile needs --app-id <bundleID>"
            + " (or use --profile <name>, whose app profile supplies the app)")
    }

    /// `--performance` は --profile が要る。`hasFleet`: `--fleet` を持つのは run だけ(各エントリが
    /// 自分の --profile を持つので run は --fleet でもよい)。api run は false を渡す。
    /// 文言は `acceptsFleet` で決まる(run: "--profile or --fleet" / api run: "--profile")
    func validatePerformance(performanceMode: Bool, hasFleet: Bool, acceptsFleet: Bool) throws {
        if performanceMode, profile == nil, !hasFleet {
            throw ValidationError(acceptsFleet
                ? "--performance requires --profile or --fleet"
                : "--performance requires --profile")
        }
    }

    /// ランナーのクローンの中で、発行側視点のプロファイルからデバイスを選ばせない(DR-244)。dry-run はデバイスに触れないので通す。
    /// run と api run が同じ判定・同じ門で呼ぶ(片方だけ変えない)
    func rejectIfRunnerClone(project: () throws -> TestProject, runner: String?, dryRun: Bool) throws {
        guard !dryRun else { return }
        try RunnerCloneProjectCheck.rejectIfRunnerClone(project: try project(), deviceMachine: deviceMachine,
                                                        explicitLocalRunner: MachineDispatch.isExplicitLocal(runner))
    }

    /// 明示 `--runner`("local" を除く)は --profile が無いと dispatchToRemoteHost の冒頭で必ず落ちる。
    /// デバイスの machine による自動ディスパッチは --profile がある側でしか見ないので、ここは引数だけから
    /// 決まる(ファイル I/O が要らない = validate() に置ける)。`hasFleet`: run だけ(各エントリが自分の
    /// --profile を持つので「プロファイル無し」判定は誤り)。続けて `--all-machines` の併用検査
    func validateRunnerAndMachines(runner: String?, hasFleet: Bool) throws {
        if profile == nil, !hasFleet, let target = runner, !MachineDispatch.isExplicitLocal(target) {
            throw ValidationError("--runner requires --profile")
        }
        // `--device` / `--device-machine` は実行プロファイルのデバイスを絞る口。プロファイル無しでは絞る相手が無く、
        // 黙って無視するとユーザーの指したデバイスと別のデバイスで回る(`--fleet` の各エントリは自分の --profile を持つ)
        if profile == nil, !hasFleet, !devices.isEmpty || deviceMachine != nil {
            throw ValidationError("\(deviceScopeDescription()) requires --profile")
        }
        // `--remote-dir` は遠隔ディスパッチ先の置き場。--profile(デバイスの machine による自動ディスパッチ)も
        // --runner も無い run は遠隔へ行かないので、黙って無視せず断る(--runner 単独は上で --profile を要求済み。
        // `--fleet` の各エントリは自分の --profile を持つ)
        if profile == nil, !hasFleet, remoteDir != nil {
            throw ValidationError("--remote-dir requires --profile (it names the runner-side directory of a remote dispatch)")
        }
        // `--remote-timeout` は遠隔ディスパッチ全体の上限。0 以下は `RemoteTimeout.seconds` が黙って最小値(1800 秒)へ丸めるので
        // 「0 = 無制限」と読んだ利用者の指定が別の値で効く。--remote-dir と同じく遠隔へ行かない run では効く相手が無い
        if let remoteTimeout {
            if remoteTimeout < 1 {
                throw ValidationError("--remote-timeout must be a positive number of seconds (got \(remoteTimeout); omit it to size the timeout from the scenario count)")
            }
            if profile == nil, !hasFleet {
                throw ValidationError("--remote-timeout requires --profile (it caps a remote dispatch)")
            }
        }
        // `--all-machines` は「--device の名前が2つ以上の機械に当たる」ときの解決口。--device が無ければ効く相手が無い
        if !hasFleet, allMachines, devices.isEmpty {
            throw ValidationError("--all-machines requires --device (it only applies when a --device name matches devices on more than one machine)")
        }
        if let message = RunDeviceMachineAmbiguity.allMachinesConflictMessage(
            allMachines: allMachines, runner: runner, deviceMachine: deviceMachine) {
            throw ValidationError(message)
        }
    }

    /// `--align` / `--tool-rev` は**単一のリモートへのディスパッチでだけ**有効。手元の run・複数機械の run
    /// (機械分担・`--fleet`・`--target`)では揃える相手も照合する相手も1つに決まらないので、撃つ前に断る。
    /// 引数だけで決まる分(プロファイル無し・`--fleet`・明示 `--runner local`)は validate() で、
    /// 実行プロファイルを読まないと分からない分(機械分担・全台が手元)は run() の分岐で
    /// `rejectToolSyncOutsideSingleRemote` を呼ぶ。**文言は1つ**(両コマンドで同じ)
    var toolSyncFlagsGiven: String? {
        let given = [align ? "--align" : nil, toolRev != nil ? "--tool-rev" : nil].compactMap { $0 }
        return given.isEmpty ? nil : given.joined(separator: " / ")
    }

    func rejectToolSyncOutsideSingleRemote() throws {
        guard let given = toolSyncFlagsGiven else { return }
        throw ValidationError("\(given) applies only to a dispatch to one remote runner"
            + " (--runner <machine>, or a run profile whose devices are all on one remote machine);"
            + " it cannot be used with a local run, --fleet, --target, or a run spread over several machines")
    }

    func validateToolSync(runner: String?, hasFleet: Bool) throws {
        guard toolSyncFlagsGiven != nil else { return }
        if let toolRev, toolRev.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            throw ValidationError("--tool-rev must name a commit (e.g. HEAD)")
        }
        if profile == nil || hasFleet || MachineDispatch.isExplicitLocal(runner) {
            try rejectToolSyncOutsideSingleRemote()
        }
    }

    /// `--tool-rev` が手元のクローンで解けるかを、ロックを取る・ssh を撃つより前に確かめる
    func rejectUnresolvableToolRev(repoRoot: URL) throws {
        guard let toolRev else { return }
        do { _ = try AlignSnapshot.revisionTree(repoRoot: repoRoot, rev: toolRev) }
        catch { throw ValidationError(error.localizedDescription) }
    }

    /// `--device` / `--device-machine` の指定を、エラー文言に出す形へ整える
    func deviceScopeDescription() -> String { Self.deviceScopeDescription(devices: devices, deviceMachine: deviceMachine) }

    static func deviceScopeDescription(devices: [String], deviceMachine: String?) -> String {
        [devices.isEmpty ? nil : "--device \(devices.joined(separator: ", "))",
         deviceMachine.map { "--device-machine \($0)" }]
            .compactMap { $0 }.joined(separator: " ")
    }

    /// 絞り込みを指定したのに合致が0台のときの断り(`run` の dry-run・本実行前の検査と `api run` が共有する)。
    /// 指定していないのに0台なのはプロファイル自体の誤りで、resolve が自分の言葉で報告する
    /// **`devices` / `deviceMachine` は実際に絞った値**(`--runner local` が機械の枠へ絞った実効の値 = フラグそのままではない。
    /// フラグで組むと、ツールが絞った回の文面の頭が空になる)
    func rejectDeviceFilterMatchingNothing(profile: String, resolvedAll: ResolvedProfile, filtered: ResolvedProfile,
                                           devices: [String], deviceMachine: String?) throws {
        guard filtered.devices.isEmpty, !devices.isEmpty || deviceMachine != nil else { return }
        throw ValidationError(
            "\(Self.deviceScopeDescription(devices: devices, deviceMachine: deviceMachine)) matched no device in run profile \(profile)"
            + " (available: \(resolvedAll.devices.map(\.name).joined(separator: ", ")))")
    }

    /// ロックの前に済ませる `--profile` の読むだけの検証(`run` の `validateProfileDevicesBeforeLock` と
    /// `api run` の `resolveProfileDevicesBeforeLock` が共有する。書き込みは含めない)。
    /// resolve → `beforeFiltering`(run の `--broadcast` との併用検査のように、絞る前に断るもの)→
    /// 明示 `--runner local` なら手元の機械の枠へ絞る → 絞り込みの合致0 → 計測の台数、の順で断る。
    /// **明示 `--runner local` は `--device` があっても絞る** —— 名前だけでは同名のデバイスが別の機械のエントリに
    /// 解決し、向こうの UDID を手元で探して "no simulator with that UDID" で止まる(判定は `--runner <リモート>` と
    /// 同じ `machineScopedDeviceFilter`)。`--device-machine` を持つマシン別サブ実行はこの分岐に入らない
    func resolveProfileDevicesBeforeLock(
        project: TestProject, profile: String, overrides: [String: RunProfileSetValue], runner: String?,
        beforeFiltering: (ResolvedProfile) throws -> Void
    ) throws -> PreLockProfileResolution {
        let resolvedAll = try ProfileResolver.resolve(
            project: project, runName: profile, workspaceOverride: workspace, overrides: overrides)
        try beforeFiltering(resolvedAll)
        var effectiveDevices = devices
        var effectiveDeviceMachine = deviceMachine
        if deviceMachine == nil, MachineDispatch.isExplicitLocal(runner) {
            (effectiveDevices, effectiveDeviceMachine) = try machineScopedDeviceFilter(
                project: project, profile: profile,
                targetMachine: DeviceMachineGrouping.localDisplayName, requestedDevices: devices,
                overrides: overrides)
        }
        let full = resolvedAll.filteringDevices(names: effectiveDevices, deviceMachine: effectiveDeviceMachine)
        try rejectDeviceFilterMatchingNothing(
            profile: profile, resolvedAll: resolvedAll, filtered: full,
            devices: effectiveDevices, deviceMachine: effectiveDeviceMachine)
        // 計測は絞った後の台数で1台(機械をまたいで数える = 配る前。ResponseMeasurementPolicy の冒頭)
        if full.responseMeasurement {
            try ResponseMeasurementPolicy.validateDevices(full.devices, run: full.runName)
        }
        return PreLockProfileResolution(resolvedAll: resolvedAll, full: full,
                                        deviceFilter: effectiveDevices, deviceMachine: effectiveDeviceMachine)
    }

    /// `resolveProfileDevicesBeforeLock` の結果。`deviceFilter` / `deviceMachine` は実際に絞った値
    /// (`--runner local` が機械の枠へ絞った実効の値 = フラグそのままではない)
    struct PreLockProfileResolution {
        let resolvedAll: ResolvedProfile
        let full: ResolvedProfile
        let deviceFilter: [String]
        let deviceMachine: String?
    }

    /// `--variant` は実行プロファイルの `variants` の名前。プロファイルが無ければ絞る相手が無い(黙って無視しない)。
    /// `--fleet` の各エントリは自分のプロファイルを持ち、親は単位へ展開しないので併用しない。
    /// 名前の実在はプロファイルを読む `variantPlan` が断る
    func validateVariants(hasFleet: Bool) throws {
        guard !variantNames.isEmpty else { return }
        if hasFleet { throw ValidationError("--variant cannot be combined with --fleet (variants belong to each entry's run profile)") }
        if profile == nil { throw ValidationError("--variant requires --profile (variants come from the run profile's \"variants\")") }
    }

    /// `--work-queue` は実行プロファイルの経路(ProfileRunner / api run のワーカー構築)でだけ効く。
    /// `broadcast` / `hasFleet` は run だけが持つフラグ(api run は false を渡す)
    func validateWorkQueue(broadcast: Bool, hasFleet: Bool) throws {
        guard workQueue else { return }
        if profile == nil { throw ValidationError("--work-queue requires --profile") }
        if broadcast { throw ValidationError("--work-queue cannot be combined with --broadcast") }
        if hasFleet { throw ValidationError("--work-queue cannot be combined with --fleet") }
    }

    /// `--set` のパース → 専用フラグとの衝突 → `--profile` 無し(かつ dry-run でも fleet 経由でもない)ときの
    /// profile-only キーと record の拒否、をこの順で行う。
    /// - `flagCollisions`: 同じキーを持つ専用フラグの組(run は `--report-dir` だけ・api run は
    ///   `--report-dir`/`--default-timeout`/`--scenario-timeout`)。黙ってどちらかを勝たせない
    /// - `hasFleet`: run だけ(`--fleet` のときは各エントリが自分の --profile を持つので除く)
    /// - `hasRecordingSession` / `recordRejection`: 録画セッションを持つ経路かと、持たないときの文言
    ///   (run は `--port` が2つ以上なら RunOrchestrator 経由で録画できる・api run の runDirect は常に持たない)
    /// - dry-run はデバイスにも録画にも触れないので `--set` はそもそも使われない(profile-only キーを
    ///   dry-run で試すだけの打鍵を止めない)
    /// `--work-queue` の子はレスポンス計測のプロファイルを断る(run / api run の入口で stdin を移した直後に1回)。
    /// 配り手から1本ずつもらう子は反復(responseRepeat)を回せない = 親は同じ ID を1回しか配らないので、指定の回数を回さずに成功する。
    /// **供給より前**(run は先行供給がビルドより前に始まる)
    func rejectWorkQueueMeasurement(setOverrides: [String]) throws {
        guard workQueue, let profile else { return }
        let project = try ScenarioHost.project(named: project)
        if ProfileResolver.declaresResponseMeasurement(
            project: project, runName: profile, overrides: try RunProfileSetOverride.parse(setOverrides)) {
            throw ValidationError("--work-queue cannot run a response-measurement profile (repeats would be skipped)")
        }
    }

    @discardableResult
    func validateSet(setOverrides: [String],
                     flagCollisions: [(flag: String, key: String, isSet: Bool)],
                     hasFleet: Bool, dryRun: Bool,
                     hasRecordingSession: Bool, recordRejection: String) throws -> [String: RunProfileSetValue] {
        let parsed: [String: RunProfileSetValue]
        do { parsed = try RunProfileSetOverride.parse(setOverrides) }
        catch { throw ValidationError(error.localizedDescription) }
        for (flag, key, isSet) in flagCollisions {
            if let message = RunProfileDocument.flagOverrideCollision(
                flag: flag, key: key, flagIsSet: isSet, overrides: parsed) {
                throw ValidationError(message)
            }
        }
        if profile == nil, !hasFleet, !dryRun {
            let unsupported = Set(parsed.keys).intersection(RunProfileDocument.profileOnlyKeys).sorted()
            guard unsupported.isEmpty else {
                throw ValidationError("--set \(unsupported.joined(separator: ", ")) needs --profile"
                    + " (there are no devices from a run profile to apply"
                    + " \(unsupported.count == 1 ? "it" : "them") to)")
            }
            if RunProfileDocument.recordNeedsRejecting(
                record: Self.noProfileSettings(overrides: parsed).record,
                hasRecordingSession: hasRecordingSession) {
                throw ValidationError(recordRejection)
            }
        }
        return parsed
    }

    /// `--set` を適用した「デバイスに依存しない実効設定」(FTCore.DeviceIndependentRunSettings)。
    /// 呼び手は `--set` を検証済み(不正なトークンは validate() が先に落とす)という前提で `try?` にしている
    static func noProfileSettings(setOverrides: [String]) -> DeviceIndependentRunSettings {
        noProfileSettings(overrides: (try? RunProfileSetOverride.parse(setOverrides)) ?? [:])
    }

    static func noProfileSettings(overrides: [String: RunProfileSetValue]) -> DeviceIndependentRunSettings {
        DeviceIndependentRunSettings.resolve(
            DeviceIndependentRunSettings.profileLessBase.applyingOverrides(overrides))
    }
}
