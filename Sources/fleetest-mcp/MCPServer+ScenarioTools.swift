// MCPServer+ScenarioTools.swift
// シナリオ/プロジェクト系ツール(一覧・dry-run・実行・DSL索引)の実装。本体は MCPServer.swift

import Foundation
import FTFoundationModels
import FTAndroid
import FTBridgeClient
import FTCore

extension MCPServer {

    /// プロファイルのキーのうち FM と Vision を使うもの(`ft_start_run` が `--set <key>=false` で切る)。
    /// `withoutFMAndVision` と同じ4つ(片方だけ足さない。`MCPFMAndVisionOffTests` が両方を突き合わせる)
    static let fmAndVisionProfileKeys = ["fmTextVisibilityCheck", "screenLooksLike", "ocrTextVisibilityCheck",
                                         "preferCheckStateClassifier"]

    /// **MCP の run は既定で FM と Vision を使わない**(ユーザー決定)。子は OCR のコンパイルも起こさない
    /// (`ScenarioHost.ocrCompileNeeded`)。findImage の見本の暖機も切る。`findImage` そのものは切らない(シナリオが明示的に求める)
    static func withoutFMAndVision(_ settings: ScenarioExecutionSettings) -> ScenarioExecutionSettings {
        var out = settings
        out.fm.enabled = false
        out.fm.fmTextVisibilityCheck = false
        out.fm.screenLooksLike = false
        out.occlusionOCR = false
        out.preferCheckStateClassifier = false
        out.findImagePrewarm = false
        return out
    }

    /// 切った run の応答に必ず添える(黙ると、見えていない文字の緑を検証済みと読まれる)
    static let fmAndVisionOffNote = "ℹ️ ran without Foundation Models and Vision (MCP default): no text visual"
        + " verification, screenLooksLike steps are skipped, checkIsON reads the tree only. This does not turn off"
        + " the OCR a run uses to locate a tap(linkText:) target (notes say `located by ocr`). Pass"
        + " fmAndVision: true to use the Foundation Models and Vision checks"

    /// iOS で走らせた ft_run_scenario の応答に必ず添える。モードで割れる挙動(Compose の doubleTap・in-app に無い慣性)の結果を
    /// 別のモードの結果と読まれないよう、走ったモードと決まり方を言う(`mode` = 実際に走ったモード)
    /// `physical` = 実機(MCP は実機へ注入しない = プロファイルが inapp-boost でも xcuitest。`fleetest run` はプロファイルに従う)
    static func iosRunModeNote(mode: String, fromProfile: Bool, physical: Bool) -> String {
        let origin = !fromProfile
            ? "a run without profile always uses XCUITest; pass profile to run in the profile's iOS mode (inapp-boost by default)"
            : physical
            ? "MCP runs a physical device through XCUITest only, whatever the profile's iOS mode — fleetest run follows the profile"
            : "the run profile's iOS mode"
        return "ℹ️ ran in iOS \(mode) mode (\(origin)). A step whose result depends on the bridge (a Compose doubleTap,"
            + " scroll inertia) can differ in the other mode."
    }

    /// ft_run_scenario の台選びと供給が使う iOS のモード(profile のとき)。**プロファイルの台の mode**(`resolve()` が既定を埋める)・
    /// 実機は xcuitest 扱い(MCP は実機へ注入しない)。profile 無しは xcuitest(呼び手が直接 `IOSMode.xcuitest`)
    static func scenarioIOSMode(device: ResolvedDevice) -> String {
        device.spec.isPhysical ? IOSMode.xcuitest : (device.spec.mode ?? IOSMode.inappBoost)
    }
}

extension MCPServer {

    /// `skipBuild: true` でシナリオのソースが前回のビルドより新しいときの応答先頭の注記。古さの判定は CLI の `--skip-build` と共有
    /// (`ScenarioHost.skipBuildStaleWarning`)。回した後の編集に気づかないと、古い期待値の赤を原因の取り違えとして調べ直す
    static func skipBuildStaleNote(skipBuild: Bool, stale: Bool, firstChanged: String? = nil) -> String? {
        guard skipBuild, stale else { return nil }
        return "⚠️ skipBuild: the scenario source is newer than the last build, so this ran the OLD binary —"
            + " results may not reflect your latest edit. Run again without skipBuild"
            + (firstChanged.map { " (first changed: \($0))" } ?? "")
    }

    func skipBuildStaleNote(_ args: [String: Any], project: TestProject) -> String? {
        let skip = args["skipBuild"] as? Bool ?? false
        let staleness = skip ? ScenarioHost.skipBuildStaleness(project: project) : nil
        return Self.skipBuildStaleNote(skipBuild: skip, stale: staleness != nil, firstChanged: staleness?.firstChanged)
    }

    /// シナリオ一覧(自動ビルド込み。コンパイルエラーはそのまま返す=エージェントが直せる)
    func listScenarios(_ args: [String: Any]) throws -> [[String: Any]] {
        let project = try ScenarioHost.project(named: args["project"] as? String)
        if !(args["skipBuild"] as? Bool ?? false) {
            try ScenarioHost.build(project: project)
        }
        let scenarios = try ScenarioHost.list(project: project)
        let lines = scenarios.map { info in
            "\(info.id)"
                + (info.title.isEmpty ? "" : " — \(info.title)")
                + " (\(info.platform ?? "ios/android"))"
                + (info.deleted ? " [deleted @Deleted — excluded from bulk runs]"
                   : (info.draft ? " [draft @Draft — excluded from bulk runs]" : ""))
        }
        // 古いバイナリから読んだ一覧は、消したシナリオを「ある」と言う(dry-run / run と同じ注記を先頭に)
        let staleNote = skipBuildStaleNote(args, project: project).map { $0 + "\n" } ?? ""
        return text(staleNote + (lines.isEmpty
                    ? "No scenarios (add a @TestClass under TestProjects/\(project.name)/scenarios/)"
                    : "Project: \(project.name)\n" + lines.joined(separator: "\n")))
            + [Self.structuredMarker([
                "project": project.name,
                "scenarios": scenarios.map { info -> [String: Any] in
                    var row: [String: Any] = ["id": info.id, "title": info.title,
                                              "deleted": info.deleted, "draft": info.draft]
                    if let platform = info.platform { row["platform"] = platform }
                    return row
                },
            ])]
    }

    func listProjects() throws -> [[String: Any]] {
        guard let root = ScenarioHost.packageRoot() else {
            throw MCPError("Package.swift not found (run this inside the repository)")
        }
        let projects = ProjectStore.all(repoRoot: root)
        guard !projects.isEmpty else {
            return text("No projects (create one with: fleetest project create <name>)")
        }
        // 「この機械の登録名」は持たないので出さない(デバイスは実行プロファイルが持つ)
        var lines: [String] = []
        for project in projects {
            let runs = ProfileResolver.runProfileNames(project: project)
            lines.append("\(project.name)"
                + " — run profiles: \(runs.isEmpty ? "none" : runs.joined(separator: ", "))")
        }
        return text(lines.joined(separator: "\n"))
    }

    /// dry-run(**デバイス不要**)。コンパイルの次・デバイス実行の前に挟む検証で、デバイスを
    /// 使わずにセレクタ構文エラーを落とし、アサーション0の expectation・台帳に無い `#id` を ⚠️ 行で言う。
    /// デバイスに触れないのでロケータが実在するかは分からない(それは ft_run_scenario の仕事)。
    /// クラス名なら CLI(`fleetest run`)と同じく非削除・非ドラフトの全シナリオを順に流す
    /// (`FTCore.ScenarioSelection.resolve` が唯一の定義元。`fleetest run` と共有する)
    func dryRun(_ args: [String: Any]) async throws -> [[String: Any]] {
        let id = try Self.requiredStringArgument(args, "id")
        let project = try ScenarioHost.project(named: args["project"] as? String)
        if !(args["skipBuild"] as? Bool ?? false) {
            try ScenarioHost.build(project: project)
        }
        let all = try ScenarioHost.list(project: project)
        let infos: [ScenarioInfo]
        do {
            infos = try ScenarioSelection.resolve([id], from: all, scenariosDir: project.scenariosDir)
        } catch {
            throw MCPError(error.localizedDescription)
        }
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("fleetest-mcp-dryrun-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        // `#id` 台帳の照合は platform 別なので、宣言の無いシナリオは呼び出し側の platform 引数で
        // 決める(既定 ios)。宣言があるシナリオは常にそちらを使う(クラス展開で platform の
        // 混在する束を渡された場合でも、個々の宣言を尊重する)
        // enum 外の値("Android" 等)は ios { } / android { } のどちらにも当たらず、分岐を1つも検証せずに緑になる
        // (CLI の `--platform` は `RunCommonOptions.validateTargeting` で同じ値を断る)
        if let given = args["platform"] as? String, !RunWorker.knownPlatforms.contains(given) {
            throw MCPError("platform must be one of "
                + "\(RunWorker.knownPlatforms.sorted().joined(separator: "/")): \(given)")
        }
        let fallbackPlatform = args["platform"] as? String ?? "ios"
        var lines: [String] = skipBuildStaleNote(args, project: project).map { [$0] } ?? []
        var passedCount = 0
        var failedCount = 0
        var outcomes: [(id: String, passed: Bool, reportPath: String?, skipped: Bool)] = []
        // 1回の呼び出し = 1デバイスセッション
        let deviceSession = RunDeviceSession()
        for info in infos {
            // dry-run は NullDriver 固定なので接続情報は使われない(platform だけが ios { } / android { } を分ける)
            let passed = await ScenarioHost.run(
                project: project, scenarioID: info.id,
                variant: nil,
                connection: DriverConnection(platform: info.platform ?? fallbackPlatform),
                workspaceRoot: project.rootURL,   // dry-run は中継に繋がない
                deviceSession: deviceSession,
                classHasBeforeAll: info.beforeAll,
                scenarioTimeoutOverride: info.scenarioTimeout,
                // **`enabled: false`(= 子へ --no-fm)**。dry-run にはデバイスも画面も無いので、
                // FM を引く経路をまとめて止める(個別に切ると残った経路が FM の直列化待ちを払う)
                settings: ScenarioExecutionSettings(fm: FMConfig(enabled: false)),
                reportDir: tempDir.path,
                dryRun: true) { event in
                    lines.append(contentsOf: ScenarioLogFormatter.lines(for: event, showsComments: false))
                }
            if passed { passedCount += 1 } else { failedCount += 1 }
            outcomes.append((info.id, passed, nil, false))  // レポートは消える一時ディレクトリなので載せない
        }
        for outcome in await ScenarioHost.runDeviceTearDowns(
            project: project, connection: DriverConnection(platform: fallbackPlatform), workspaceRoot: project.rootURL,
            deviceSession: deviceSession, settings: ScenarioExecutionSettings(fm: FMConfig(enabled: false)),
            reportDir: tempDir.path, dryRun: true,
            appPath: nil, appName: nil, appBundleID: nil, registerChildProcess: nil) {
            lines.append(ScenarioHost.describe(outcome.droppingReportPath(true)))
        }
        for outcome in await ScenarioHost.runAfterAlls(
            project: project, workspaceRoot: project.rootURL, shared: deviceSession.shared,
            target: { _, platforms in ScenarioHost.LifecycleTarget(
                connection: DriverConnection(platform: platforms.sorted().first ?? fallbackPlatform),
                appPath: nil, appName: nil, appBundleID: nil) },
            settings: ScenarioExecutionSettings(fm: FMConfig(enabled: false)),
            reportDir: tempDir.path, dryRun: true, registerChildProcess: nil) {
            lines.append(ScenarioHost.describe(outcome.droppingReportPath(true)))
        }
        // レポートは一時ディレクトリに書かれ、この関数を抜けると消える。
        // 案内すると開けないパスを渡すことになるので落とす(dry-run に証跡は要らない)
        lines.removeAll { $0.contains("→ report:") }
        if infos.count > 1 {
            lines.append("\(passedCount) passed / \(failedCount) failed")
        } else {
            lines.append(passedCount == 1
                ? "✅ dry-run passed (no device was touched — selectors were only syntax-checked)"
                : "❌ dry-run failed")
        }
        // 不合格は isError で返す(呼び手が本文を読まずに成否を分けられる。ft_run_scenario と同じ)
        let structured = [Self.structuredMarker(Self.scenarioRunSummary(outcomes))]
        guard failedCount == 0 else {
            throw MCPToolFailure(content: text(lines.joined(separator: "\n")) + structured)
        }
        return text(lines.joined(separator: "\n")) + structured
    }

    /// `profile` と port/serial/udid の併用を拒否する(profile がデバイスを決めるため)。**platform はプロファイルにその OS のデバイスが
    /// あれば受け、無ければ断る**(DR-212。プロファイルの枝では platform 引数を使わない = OS はシナリオの宣言とプロファイルで決まるので、
    /// 重ねて書いても意味は変わらない)。`profilePlatforms` = プロファイルの有効なデバイスの OS(読めなければ nil で、platform は断る)。
    /// **args だけを見る純粋関数**(runScenario の先頭で呼ぶ)。udid は入口の `foldingUDIDIntoPort` が port へ畳むが、
    /// 畳まれた後も元の "udid" キーは args に残っており、ここでも拾える
    static func profileConflict(_ args: [String: Any], profilePlatforms: Set<String>?) -> String? {
        guard let profile = args["profile"] as? String else { return nil }
        if args["port"] != nil || args["serial"] != nil || args["udid"] != nil {
            return "profile cannot be combined with port/serial/udid (the profile picks the device)"
        }
        guard let platform = args["platform"] as? String, !(profilePlatforms?.contains(platform) ?? false) else { return nil }
        if let profilePlatforms {
            return "platform \"\(platform)\" does not match profile \"\(profile)\", whose devices are "
                + "\(profilePlatforms.sorted().joined(separator: "/")) — drop platform (the profile picks the device)"
        }
        return "platform cannot be checked against profile \"\(profile)\" (its devices could not be read) — drop platform"
            + " (the profile picks the device)"
    }

    /// プロファイルの有効なデバイスの OS の集合(`profileConflict` の材料)。読めなければ nil
    static func profilePlatforms(profile: String, project projectName: String?) -> Set<String>? {
        guard let project = try? ScenarioHost.project(named: projectName) else { return nil }
        let platforms = Set(ProfileResolver.runDeviceMachines(project: project, runProfileName: profile).map(\.platform))
        return platforms.isEmpty ? nil : platforms
    }

    /// シナリオ実行(自動ビルド込み)。サブプロセス(fleetest-scenarios)に委譲する。
    /// クラス名なら CLI(`fleetest run`)と同じく非削除・非ドラフトの全シナリオを1本の接続で
    /// 順に流す(`ScenarioSelection.resolve`)。**この run が行わないこと**は末尾の説明文参照
    /// (ft_run_scenario のツール定義。ProfileRunner.run/ApiRunCommand と違い setup/teardown
    /// スクリプト・home()・results/ への記録は無い。アプリを入れるのは profile 付き iOS の
    /// ブリッジ準備(autoInstall)だけ = resolveProfileTarget)
    /// 選び方の検査(@RunInOrder のクラスはクラス全体か先頭からの連続だけ)と、寄せるクラスの並べ替え(RR-8.3。純粋関数)
    static func placementPlan(selected: [ScenarioInfo], all: [ScenarioInfo]) throws -> [ScenarioInfo] {
        if let message = ClassPlacementRules.selectionError(selected: selected, all: all) { throw MCPError(message) }
        return ClassPlacementRules.ordered(selected)
    }

    /// `ft_run_scenario` の `variant`。バリアントのあるプロファイルでだけ受け(省略は宣言の最初)、それ以外で指定されたら断る。
    /// **宣言の誤りでプロファイルが読めないときは空として扱う**(後段の resolve が自分の言葉で断る)
    static func variantChoice(profile: String?, requested: String?, declared: [ResolvedVariant]) throws
        -> (variant: ResolvedVariant?, note: String?) {
        guard !declared.isEmpty else {
            if let requested {
                throw MCPError(profile == nil
                    ? "variant \"\(requested)\" needs a profile that declares variants (pass profile)"
                    : "variant \"\(requested)\": profile \(profile!) declares no variants")
            }
            return (nil, nil)
        }
        if let requested {
            guard let found = declared.first(where: { $0.name == requested }) else {
                throw MCPError("unknown variant \"\(requested)\" (available: \(declared.map(\.name).joined(separator: ", ")))")
            }
            return (found, "ℹ️ ran the variant \"\(found.name)\" of profile \(profile ?? "")")
        }
        let first = declared[0]
        return (first, "ℹ️ profile \(profile ?? "") declares \(declared.count) variants; ran the first, \"\(first.name)\""
            + " (pass variant: <name> to choose: \(declared.map(\.name).joined(separator: ", ")))")
    }

    func runScenario(_ args: [String: Any]) async throws -> [[String: Any]] {
        let id = try Self.requiredStringArgument(args, "id")
        let profilePlatforms = (args["profile"] as? String).flatMap {
            Self.profilePlatforms(profile: $0, project: args["project"] as? String)
        }
        if let conflict = Self.profileConflict(args, profilePlatforms: profilePlatforms) { throw MCPError(conflict) }
        let project = try ScenarioHost.project(named: args["project"] as? String)
        var prologue: [String] = []
        // バリアントのあるプロファイルでは1つを選んで1回走らせる(省略 = 宣言の最初。応答に言う)
        let variantChoice = try Self.variantChoice(
            profile: args["profile"] as? String, requested: try Self.stringArgument(args, "variant"),
            declared: (args["profile"] as? String).map {
                (try? ProfileResolver.declaredVariants(project: project, runName: $0)) ?? []
            } ?? [])
        if let note = variantChoice.note { prologue.append(note) }
        if !(args["skipBuild"] as? Bool ?? false) {
            try ScenarioHost.build(project: project)
        }
        let listing = try ScenarioHost.listing(project: project)
        let all = listing.scenarios
        let resolved: [ScenarioInfo]
        do {
            resolved = try ScenarioSelection.resolve([id], from: all, scenariosDir: project.scenariosDir)
        } catch {
            throw MCPError(error.localizedDescription)
        }
        // クラスの寄せ方(RR-8.3): 選び方の検査と並べ替え。ft_dry_run には掛けない
        var infos = try Self.placementPlan(selected: resolved, all: all)
        let selectedCount = infos.count
        // 台の条件(DR-237)で対象外にしたテストと、条件で選んだプロファイルの台(宣言が無ければどちらも空 = 従来どおり)
        var selectionSkipped: [(id: String, reason: String)] = []
        var selectionDeferred: [(id: String, device: String)] = []
        var chosenDeviceName: String?
        var placementGate = InOrderGate()

        var exec = ScenarioExecutionSettings(heal: args["heal"] as? Bool ?? false)
        var reportDir = project.reportsDir.path
        var connection: DriverConnection
        let workspaceRoot: URL
        // アプリ解決(FTCore.ScenarioAppResolution)に必要な3つ。
        // installHandler は渡さない(MCP の run はホスト install の RPC を持たない —
        // ft_install か profile のブリッジ準備(autoInstall)で入れ済みという前提。appPath は installApp() の引数省略時のフォールバックにも
        // 使われるが、install を呼ばないこの経路では uiFrameworkHint の判定材料としてのみ働く)
        var appPath: String?
        var appName: String?
        var appBundleID: String?

        if let profileName = args["profile"] as? String {
            if ScenarioDeviceSelection.isDeclared(infos),
               let profileForSelection = try? ProfileResolver.resolve(project: project, runName: profileName) {
                let selectionPlatform = infos.first?.platform ?? profileForSelection.undeclaredScenarioPlatform
                let (localDevices, elsewhereDevices) = profileForSelection.splitByMachine()
                if let refusal = Self.noLocalDeviceRefusal(
                    profile: profileName, platform: selectionPlatform, local: localDevices, elsewhere: elsewhereDevices) {
                    throw MCPError("not run: " + refusal)
                }
                let devices = localDevices.filter { $0.platform == selectionPlatform }
                if let result = ScenarioDeviceSelection.select(
                    infos: infos, candidates: { ScenarioDeviceSelection.profileCandidates(devices: devices) }),
                   let early = try deviceSelectionOutcome(
                    result, names: devices.map(\.name), args: args, project: project, infos: &infos,
                    skipped: &selectionSkipped, deferred: &selectionDeferred, chosenName: &chosenDeviceName, prologue: &prologue) {
                    return early
                }
            }
            // 接続先はシナリオ(クラス展開時は先頭本)の platform に合う先頭デバイス(未宣言なら run と同じ規則)。
            // プロファイル自身の machine 指定が最優先。クラスが複数 platform に跨る束は
            // 想定していない(1回の ft_run_scenario 呼び出し = 1接続)
            let (platform, resolved, target) = try await resolveProfileTarget(
                project: project, profileName: profileName,
                platformArg: infos.first?.platform, fallback: .undeclaredScenario,
                deviceName: chosenDeviceName, mode: nil, prologue: &prologue)
            // **プロファイルの実行設定は丸ごと通す**(欄ごとに拾うと、足した欄が黙って落ちる)
            exec = ScenarioExecutionSettings(resolved)
            // heal 引数は override(未指定は resolved のまま)。FM を使わないので fm.enabled は見ない
            if let healArg = args["heal"] as? Bool {
                exec.heal = healArg
            }
            reportDir = resolved.reportDir.path
            workspaceRoot = resolved.effectiveWorkspaceRoot
            switch target {
            case .ios(let provisioned, let iosApp):
                connection = ProfileWorkerFactory.iosConnection(device: provisioned, iosApp: iosApp)
            case .android(let serial, let deviceName):
                connection = DriverConnection(platform: "android", serial: serial, deviceName: deviceName)
            }
            appBundleID = resolved.apps[platform]?.bundleID
            appName = resolved.apps[platform]?.appName
            appPath = resolved.apps[platform]?.packagePath(physical: connection.physical)
        } else {
            // CLI の profile 無し経路(`RunScenarios`/`ApiRunCommand`)と同じ基底
            // (`DeviceIndependentRunSettings.profileLessBase`)を環境へ適用する。resolveProfileTarget
            // 経由(profile あり)はそちらが `RunEnvironment.apply(resolved)` を呼ぶので、ここは
            // profile 無しのときだけ要る
            RunEnvironment.apply(DeviceIndependentRunSettings.resolve(DeviceIndependentRunSettings.profileLessBase))
            workspaceRoot = ProfileResolver.profilelessWorkspaceRoot(project: project)
            let platform = try Self.profileLessScenarioPlatform(declared: infos.first?.platform,
                                                                scenarioID: infos.first?.id ?? "", args: args)

            // 既定アプリを、このプロジェクトのアプリプロファイル
            // (profiles/apps/*.json)から解決する。profile 引数が無いこの経路だけが持つ穴
            // (resolveProfileTarget 側は resolved.apps[platform] からすでに埋めている)
            switch Self.defaultAppFromProjectApps(Self.loadAppProfiles(project: project), platform: platform) {
            case .resolved(let profileName, let bundleID, let name, let path):
                appBundleID = bundleID
                appName = name
                appPath = path
                prologue.append("ℹ️ using the app from profiles/apps/\(profileName).json (\(bundleID))")
            case .ambiguous(let profileNames):
                throw MCPError(Self.ambiguousDefaultAppRefusal(profileNames: profileNames))
            case .none:
                break
            }

            // **宛先の決め方は探索系(driver(_:))と同じにする**。片方だけ賢いと
            // 「ft_snapshot は繋がるのに ft_run_scenario だけ既定ポートで落ちる」になる。
            // **iOS の接続は CLI の `--port` 直指定と同じ PortDirectIOSTarget から作る** —— ポートだけ
            // 渡すと子プロセスは 127.0.0.1・physical=false で走り、LAN の実機は接続拒否、usb トンネルの
            // 実機は token 無しの 401 になる(物理 iPhone 13 で 3/3。「クラッシュ」と誤帰属)
            if platform == "ios" {
                let directTarget = PortDirectIOSTarget(
                    port: try await Self.resolveIOSPort(explicit: try Self.portArgument(args)))
                // **udid を省いた `port:` 指定の Simulator でも、デバイスの印の鍵を作る**(下の lease)。
                // ポートに結び付いた udid はブリッジの /status が申告する
                let explicitUDID = (args["udid"] as? String).flatMap { $0.isEmpty ? nil : $0 }
                let reportedUDID = explicitUDID == nil ? await directTarget.reportedSimulatorUDID() : nil
                let simulatorUDID = PortDirectIOSTarget.simulatorUDID(
                    explicit: explicitUDID, reported: reportedUDID)
                connection = directTarget.connection(simulatorUDID: simulatorUDID)
            } else {
                connection = DriverConnection(
                    platform: platform,
                    serial: try Self.resolveAndroidSerial(explicit: args["serial"] as? String))
            }
            // 直指定の台も観測して同じ判定にかける(宣言が無ければ観測しない)
            let directConnection = connection
            if let result = ScenarioDeviceSelection.select(
                infos: infos, candidates: { [ScenarioDeviceSelection.directCandidate(directConnection)] }),
               let early = try deviceSelectionOutcome(
                result, names: [directConnection.udid ?? directConnection.serial ?? "device"], args: args,
                project: project, infos: &infos, skipped: &selectionSkipped, deferred: &selectionDeferred, chosenName: &chosenDeviceName,
                prologue: &prologue, announceChoice: false) {
                return early
            }
        }

        // **実デバイスへ触る手前で MCP のデバイスの印を書く**(MCPServer+Dispatch.swift の
        // markDeviceInUse と同じ印・同じ鍵形式=生の UDID/serial だが、この経路は driver(args) を
        // 通らず udids[]/connectedAndroidSerials[] に何も記録しないため、resolveProfileTarget/
        // 直指定で得た `connection` から直接引く。dry-run(NullDriver・上の dryRun 関数)は
        // ここへ来ない = 実機を掴んでいないので書かない
        // 開始時に run が握っていたか(終わりに「途中で取られた」を言うかの基準)
        var runHolderAtStart: Int32?
        if let stateDir = deviceLeaseStateDir,
           let deviceKey = connection.udid ?? connection.serial, !deviceKey.isEmpty {
            let pid = ProcessInfo.processInfo.processIdentifier
            runHolderAtStart = RunLease.holderPID(stateDir: stateDir, key: deviceKey)
            let warning = MCPDeviceLease.writeAndWarnIfInUse(stateDir: stateDir, key: deviceKey, pid: pid)
            scenarioLeaseKeys[deviceKey] = ScenarioLease(platform: connection.udid != nil ? "ios" : "android",
                                                          profile: args["profile"] as? String, project: project.name)
            // **args が同じ udid/serial を直接名乗っている呼び出しだけ**は、call() の後処理
            // (`markDeviceInUse`)が同じ鍵を args から拾って同じ警告をもう一度応答の先頭へ足す
            // (driver(args) を経由しないこのツールだけが持つ重複経路)。二重に見せないため
            // そちらに譲る —— profile 経由・省略呼び出し(自動解決)は args に鍵が無いので、
            // このガードは働かず下で警告する(そここそが今回埋める穴)
            let sameKeyAlreadySurfacedByCallLayer = (args["udid"] as? String) == deviceKey
                || (args["serial"] as? String) == deviceKey
            if let warning, !sameKeyAlreadySurfacedByCallLayer {
                prologue.append(warning)
            }
        }

        if args["fmAndVision"] as? Bool != true {
            exec = Self.withoutFMAndVision(exec)
            prologue.append(Self.fmAndVisionOffNote)
        }
        // run の入口(`RunPreparation`)と同じく、シナリオの子を起こす前に FM の常駐プロセスを用意する
        // (子の環境とサンドボックスの許可がソケットのパスを読む。無いと FM の段が毎回 skip)
        if FMServeHost.needed(fmTextVisibilityCheck: exec.fm.fmTextVisibilityCheck,
                              screenLooksLike: exec.fm.screenLooksLike) {
            await FMServeHost.ensureRunning { ConsoleOut.err($0) }
        }
        ScenarioHost.prepareOCRModelForScenarioRun(project: project, compilesOCR: ScenarioHost.ocrCompileNeeded(
            fmTextVisibilityCheck: exec.fm.fmTextVisibilityCheck, ocrTextVisibilityCheck: exec.occlusionOCR))
        if connection.platform == "ios" {
            prologue.append(Self.iosRunModeNote(mode: connection.recordedMode ?? IOSMode.xcuitest, fromProfile: args["profile"] != nil,
                                                  physical: connection.physical))
        }
        if let note = skipBuildStaleNote(args, project: project) { prologue.insert(note, at: 0) }
        var lines: [String] = prologue
        var passedCount = 0
        var failedCount = 0
        var skippedCount = 0
        // 最初に落ちたシナリオのレポート(証跡の読み先)。scenarioFinished が運ぶ
        var firstFailedReport: String?
        var outcomes: [(id: String, passed: Bool, reportPath: String?, skipped: Bool)] = []
        lines.append(contentsOf: ScenarioDeviceSelection.skippedLines(selectionSkipped))
        outcomes.append(contentsOf: selectionSkipped.map { ($0.id, true, nil, true) })
        skippedCount += selectionSkipped.count
        // 別の台なら走らせられるテストは未実行の赤(緑の対象外にしない)
        lines.append(contentsOf: ScenarioDeviceSelection.deferredLines(selectionDeferred))
        outcomes.append(contentsOf: selectionDeferred.map { ($0.id, false, nil, false) })
        failedCount += selectionDeferred.count
        // 1回の呼び出し = 1デバイス(connection は1つ)= 1セッション。ロックは**MCP サーバーのプロセスで1つのホスト**を共有する
        // (別々の呼び出しが別のデバイスで同時に走りうるので、その場で渡さない)。設定は呼び出しごとに足し込む
        RunLockHost.mcpShared(project: project.name).configure(project: project, scenarioTimeouts: infos.map(\.scenarioTimeout),
                                        settingsTimeout: exec.scenarioTimeout, merge: true) { ConsoleOut.err($0) }
        let deviceSession = RunDeviceSession(shared: RunSharedSession(lockHost: .mcpShared(project: project.name)))
        // beforeRun(RR-8.4。ft_run_scenario も run なので1本流すたびに走る。判断・上限は CLI の run と同じ `RunWideHookPlan`)。
        // 失敗なら1本も流さず afterRun だけ走らせて失敗で返す
        let hookContext = RunWideHookPlan.hooksClassToRun(
            hooksClass: listing.runHooksClass, scenarioCount: infos.count, dryRun: false, linkedToParent: false
        ).map { className in
            RunHookContext(project: project, className: className, settings: exec, reportDir: reportDir,
                           timeoutSeconds: RunWideHookPlan.timeoutSeconds(profileScenarioTimeouts: [exec.scenarioTimeout]))
        }
        if let hookContext {
            // MCP の呼び出しに中断の購読は無い(interrupted は常に false = 失敗は失敗として返す)
            let before = (await RunHookFlow.runBefore(hookContext, registerChildProcess: nil, interrupted: { false }) {
                lines.append($0)
            }).outcome
            deviceSession.shared.seedRunMemo(before.runMemoOps)
            if !before.passed {
                await RunHookFlow.finish(hookContext, runMemo: deviceSession.shared.runMemoSnapshot(), childExitCodes: [],
                                         interrupted: false, registerChildProcess: nil) { lines.append($0) }
                throw MCPToolFailure(content: text(MCPMessageText.forMCP(lines.joined(separator: "\n")))
                    + [Self.structuredMarker(Self.scenarioRunSummary([]))])
            }
        }
        // 自己修復の修正提案(この経路は run を通らないので、書き戻しもここで行う。`HealSourceWriteBack`)
        var healSuggestions: [HealWriteBack.Suggestion] = []
        for info in infos {
            if let reason = placementGate.skipReason(for: info, variant: variantChoice.variant?.name, lane: "") {
                lines.append("❌ \(info.id): \(reason)")
                outcomes.append((info.id, false, nil, false))
                failedCount += 1
                continue
            }
            var declaredNotApplicable = false
            let passed = await ScenarioHost.run(project: project, scenarioID: info.id,
                                       variant: variantChoice.variant,
                                       connection: connection,
                                       workspaceRoot: workspaceRoot,
                                       deviceSession: deviceSession,
                                       classHasBeforeAll: info.beforeAll,
                                       scenarioTimeoutOverride: info.scenarioTimeout,
                                       settings: exec, reportDir: reportDir,
                                       appPath: appPath, appName: appName,
                                       appBundleID: appBundleID,
                                       classCarry: ClassCarryRequest(info: info, variant: variantChoice.variant?.name,
                                                                     holdsOrientation: false)) { event in
                lines.append(contentsOf: ScenarioLogFormatter.lines(for: event, showsComments: false))
                if let suggestion = HealWriteBack.suggestion(from: event, fallbackScenarioID: info.id) {
                    healSuggestions.append(suggestion)
                }
                if event.kind == "scenarioFinished", event.passed != true, firstFailedReport == nil {
                    firstFailedReport = event.reportPath
                }
                if event.kind == "scenarioFinished" {
                    let skipped = event.passed == true && event.notApplicableReason != nil
                    if skipped { declaredNotApplicable = true }
                    outcomes.append((event.scenario ?? info.id, event.passed == true, event.reportPath, skipped))
                }
            }
            placementGate.record(info, variant: variantChoice.variant?.name, lane: "", passed: passed)
            if passed && declaredNotApplicable { skippedCount += 1 }
            else if passed { passedCount += 1 } else { failedCount += 1 }
        }
        // @RunInOrder の持ち越し(ClassDisplayCarry.swift)
        lines.append(contentsOf: ScenarioHost.releaseDisplayCarry(deviceSession: deviceSession) ?? [])
        // この経路は向きを持ち越さない(戻しを消化する口が無い)= 黙って向きの違う緑にしない
        if ClassCarryRequest.losesOrientationBetweenTests(
            infos.map { ($0, variantChoice.variant?.name) },
            orientationSet: variantChoice.variant.childOrientation(fallback: exec.orientation) != nil) {
            lines.append("⚠️ ft_run_scenario does not keep the orientation between the tests of a @RunInOrder class:"
                + " a test that does not call launchApp() or restartApp() runs in the device's own orientation (a profile run keeps it)")
        }
        for outcome in await ScenarioHost.runDeviceTearDowns(
            project: project, connection: connection, workspaceRoot: workspaceRoot, deviceSession: deviceSession,
            settings: exec, reportDir: reportDir, dryRun: false,
            appPath: appPath, appName: appName, appBundleID: appBundleID, registerChildProcess: nil) {
            lines.append(ScenarioHost.describe(outcome))
        }
        // 1回の呼び出し = 1デバイスなので、afterAll もこのデバイスで走らせる
        for outcome in await ScenarioHost.runAfterAlls(
            project: project, workspaceRoot: workspaceRoot, shared: deviceSession.shared,
            target: { _, _ in ScenarioHost.LifecycleTarget(connection: connection, appPath: appPath,
                                                       appName: appName, appBundleID: appBundleID) },
            settings: exec, reportDir: reportDir, dryRun: false, registerChildProcess: nil) {
            lines.append(ScenarioHost.describe(outcome))
        }
        // afterRun(afterAll の後。失敗は合否に数えない)
        if let hookContext {
            await RunHookFlow.finish(hookContext, runMemo: deviceSession.shared.runMemoSnapshot(), childExitCodes: [],
                                     interrupted: false, registerChildProcess: nil) { lines.append($0) }
        }
        HealSourceWriteBack.run(suggestions: healSuggestions, project: project) { lines.append($0) }
        // 使用中の確認は開始時の1回だけなので、呼び出しの途中で run が台を取ると黙ったまま 503/422 の赤になった。
        // 終わりにも確かめ、開始時に居なかった run が今握っていれば言う(取った時刻は分からないので「この呼び出しの間に」と言う)
        if let stateDir = deviceLeaseStateDir, let deviceKey = connection.udid ?? connection.serial, !deviceKey.isEmpty,
           let holder = RunLease.holderPID(stateDir: stateDir, key: deviceKey), holder != runHolderAtStart {
            lines.append(Self.runTookDeviceDuringCallNote(holderPID: holder))
        }
        if selectedCount > 1 {
            lines.append("\(passedCount) passed / \(failedCount) failed"
                + (skippedCount > 0 ? " / \(skippedCount) skipped" : ""))
        }
        // **成功応答に載る警告・prologue も CLI → MCP の言い換えを通す**(forMCP は今まで
        // 投げた Error にしか掛かっておらず、ここに載る FTCore/ScenarioAppResolution 由来の
        // 文言(`--profile` 等)がそのまま出ていた)。掛ける場所はここ1箇所に集約する
        let body = text(MCPMessageText.forMCP(lines.joined(separator: "\n")))
            + [Self.structuredMarker(Self.scenarioRunSummary(outcomes))]
        guard failedCount == 0 else {
            let evidence = firstFailedReport.map { path -> [[String: Any]] in
                let report = URL(fileURLWithPath: path)
                return Self.failureEvidenceContent(
                    evidence: FailureEvidence.read(forReport: report),
                    loadImage: { name in try? Data(contentsOf: report.deletingLastPathComponent()
                        .appendingPathComponent(name)) })
            } ?? []
            throw MCPToolFailure(content: body + evidence)
        }
        return body
    }

    /// 台の条件の判定(`ScenarioDeviceSelection.select`)の結果を呼び出しへ反映する。nil = そのまま走らせる
    /// (走らせるテストを絞り、プロファイルなら台を決める)。返す値があれば走らせずにそれを返す(全部対象外 = 非エラー)。
    /// 台の性質が読めなければ投げる(エラー。読めなかった台を「合わない」に丸めない)
    func deviceSelectionOutcome(
        _ result: ScenarioDeviceSelection.Result, names: [String], args: [String: Any], project: TestProject,
        infos: inout [ScenarioInfo], skipped: inout [(id: String, reason: String)],
        deferred: inout [(id: String, device: String)], chosenName: inout String?,
        prologue: inout [String], announceChoice: Bool = true) throws -> [[String: Any]]? {
        switch result {
        case .unreadable(let message):
            throw MCPError("not run: " + message)
        case .nothingApplicable(let skippedAll):
            var lines = prologue
            if let note = skipBuildStaleNote(args, project: project) { lines.insert(note, at: 0) }
            lines += ScenarioDeviceSelection.skippedLines(skippedAll)
            lines.append("not applicable: no test of this call can run on the device(s) considered — nothing was run")
            let outcomes = skippedAll.map { (id: $0.id, passed: true, reportPath: String?.none, skipped: true) }
            return text(MCPMessageText.forMCP(lines.joined(separator: "\n")))
                + [Self.structuredMarker(Self.scenarioRunSummary(outcomes))]
        case .run(let chosen, let runnable, let skippedSome, let deferredSome):
            infos = runnable
            skipped = skippedSome
            deferred = deferredSome
            if announceChoice {
                chosenName = names[chosen]
                // 条件で選んだと言うのは、走るテストに条件の宣言があるときだけ(宣言したテストが全部対象外なら条件で選んだのではない)
                if runnable.contains(where: { !($0.deviceRequirements?.isEmpty ?? true) }) {
                    prologue.append("ℹ️ chose device \(names[chosen]) by the declared device conditions")
                }
            }
            return nil
        }
    }

    /// 呼び出しの間に別の `fleetest run` がこのデバイスを使い始めた。run はアプリを入れ直して起動し直すので、
    /// 途中の赤(アプリが動いていない・前面に居ない)はシナリオではなく run の操作から来ている可能性がある
    static func runTookDeviceDuringCallNote(holderPID: Int32) -> String {
        "⚠️ a fleetest run (pid \(holderPID)) started using this device during this call — it reinstalls and relaunches"
            + " the app, so a failure above such as \"the target app is not running\" or \"not in the foreground\" may come"
            + " from the run rather than from the scenario. Wait for the run to finish, or use another device, and run it again."
    }

    /// ft_run_scenario / ft_dry_run の構造化データ(structuredContent。既定では出さない = toolCallResult)
    /// skipped = 子が対象外を宣言したシナリオ(緑でも赤でもない)。passed / failed のどちらにも数えず、
    /// 行の `passed` は false・`skipped` は true にする(passed == true を緑と読む呼び手に緑と見せない)
    static func scenarioRunSummary(
        _ outcomes: [(id: String, passed: Bool, reportPath: String?, skipped: Bool)]) -> [String: Any] {
        [
            "passed": outcomes.filter { $0.passed && !$0.skipped }.count,
            "failed": outcomes.filter { !$0.passed }.count,
            "skipped": outcomes.filter(\.skipped).count,
            "scenarios": outcomes.map { outcome -> [String: Any] in
                var row: [String: Any] = ["id": outcome.id, "passed": outcome.passed && !outcome.skipped]
                if outcome.skipped { row["skipped"] = true }
                if let reportPath = outcome.reportPath { row["reportPath"] = reportPath }
                return row
            },
        ]
    }

    /// 不合格の応答に添える証跡(失敗時点の要素一覧 → スクリーンショットの順)。
    /// **載せるのは最初に落ちた1本だけ**: 失敗はシナリオを中断するので1本につき証跡は1組だが、
    /// クラス指定で全部落ちると画像と木が本数ぶん積まれる。直すのは1本ずつで、残りはレポートにある。
    /// 要素一覧を先に置く(モデルは画像から `#id` を読めない = 直すための一次情報は木)。
    /// **純粋関数**(読み込みは引数で受ける)
    static func failureEvidenceContent(
        evidence: FailureEvidence?, loadImage: (String) -> Data?
    ) -> [[String: Any]] {
        guard let evidence else { return [] }
        var content: [[String: Any]] = []
        for scene in evidence.scenes {
            let title = scene.title.isEmpty ? "" : " (\"\(scene.title)\")"
            var notes: [String] = []
            if !scene.appProcess.isEmpty {
                notes.append("⚠️ the app process was not running (it may have crashed): "
                    + scene.appProcess.joined(separator: " / "))
            }
            if !scene.foregroundWindows.isEmpty {
                notes.append("⚠️ another window was in front of the app: "
                    + scene.foregroundWindows.joined(separator: ", ")
                    + " — input may have been swallowed by it (it never appears in the element list)")
            }
            if let elements = scene.elements {
                content.append(["type": "text", "text":
                    (["Element list at the moment of failure — scene \(scene.number)\(title):"] + notes
                        + [elements]).joined(separator: "\n")])
            } else if !notes.isEmpty {
                content.append(["type": "text", "text": notes.joined(separator: "\n")])
            }
            if scene.screenshotFile == nil, let reason = scene.screenshotMissing {
                content.append(["type": "text", "text":
                    "Screenshot at failure — scene \(scene.number): none was saved (\(reason))"])
            }
            guard let file = scene.screenshotFile, let png = loadImage(file) else { continue }
            if scene.screenshotBlank {
                content.append(["type": "text", "text":
                    "Screenshot at failure — scene \(scene.number): omitted, it was a blank frame"
                    + " (not valid evidence; trust the element list)"])
                continue
            }
            content.append(["type": "text", "text": "Screenshot at failure — scene \(scene.number):"])
            // ft_screenshot の既定と同じ縮小。縮小できなければ原寸(絵を返さないよりまし)
            if let scaled = ImageDownscale.jpeg(png: png, maxWidth: screenshotMaxWidth,
                                                quality: screenshotQuality) {
                content.append(["type": "image", "data": scaled.data.base64EncodedString(),
                                "mimeType": "image/jpeg"])
            } else {
                content.append(["type": "image", "data": png.base64EncodedString(),
                                "mimeType": "image/png"])
            }
        }
        return content
    }

    /// profile 無し呼び出しの既定アプリ解決(profile あり経路は resolveProfileTarget が別に持つ)。
    /// **判定だけを切り出した純粋関数** —— ディスク走査(loadAppProfiles)と分けてテストで固定する
    enum DefaultAppFromProjectApps: Equatable {
        /// ちょうど1つのアプリプロファイルが対象 platform の欄(bundleID)を持っていた
        case resolved(profileName: String, bundleID: String, appName: String?, appPath: String?)
        /// アプリプロファイルが2つ以上ある = platform だけでは黙って選べない
        case ambiguous(profileNames: [String])
        /// 0個、または唯一のプロファイルに対象 platform の欄が無い
        case none
    }

    /// 既定アプリが曖昧(アプリプロファイルが2つ以上)なときに断る文
    static func ambiguousDefaultAppRefusal(profileNames: [String]) -> String {
        "this project has \(profileNames.count) app profiles"
            + " (\(profileNames.joined(separator: ", ")))"
            + " — the app cannot be chosen from the platform alone. Run it with profile: <run profile name>"
            + " (then drop udid/port/serial)"
    }

    /// profile 無しの ft_run_scenario の platform。**シナリオの宣言が呼び手の宛先を黙って上書きしない** ——
    /// 宣言と、呼び手が名指しした宛先(platform / udid / port / serial。記憶から差し込まれた宛先も含む)の
    /// OS が食い違えば断る。上書きすると、名指しした Emulator ではなく走査で見つかった iOS のブリッジのデバイスで
    /// シナリオ(clearAppData を含みうる)が走る。宣言が無ければ呼び手の宛先から決める
    /// (`serial` だけなら android = `DeviceTargetConsistency.defaultPlatform`。`?? "ios"` に倒すと同じ取り違えになる)。
    /// **記憶から差し込まれた宛先(`injectedFromMemory`)では断らず宣言を採る** —— 記憶は platform も差し込むので
    /// 呼び手が名指ししたかを区別できず、断ると別 OS のシナリオが明示しない限り回せなくなる。差し込まれた
    /// 別 OS の宛先は読まれない(iOS の枝は port だけ・Android の枝は serial だけを読む)
    static func profileLessScenarioPlatform(declared: String?, scenarioID: String,
                                            args: [String: Any]) throws -> String {
        let explicit = (args["platform"] as? String).flatMap { $0.isEmpty ? nil : $0 }
        let gaveIOS = argsGaveIOSTarget(args)
        let gaveAndroid = argsGaveAndroidTarget(args)
        let requested = DeviceTargetConsistency.defaultPlatform(
            explicit: explicit, gaveIOSTarget: gaveIOS, gaveAndroidTarget: gaveAndroid)
        guard let declared else { return requested }
        guard !injectedFromMemory(args), explicit != nil || gaveIOS || gaveAndroid,
              requested != declared else { return declared }
        let named = explicit.map { "platform \"\($0)\"" }
            ?? (gaveAndroid ? "serial (an Android device)" : "udid/port (an iOS device)")
        throw MCPError("\(scenarioID) is declared for \(declared), but this call names \(named)"
            + " — refusing to run it on a device that was not named. Pass the \(declared) device's"
            + " target (\(declared == "ios" ? "udid or port" : "serial")), or drop platform/udid/port/serial"
            + " to use the \(declared) device this server finds")
    }

    static func defaultAppFromProjectApps(
        _ apps: [(name: String, profile: AppProfile)], platform: String
    ) -> DefaultAppFromProjectApps {
        guard apps.count == 1 else {
            return apps.isEmpty ? .none : .ambiguous(profileNames: apps.map(\.name))
        }
        let (name, profile) = apps[0]
        let section = profile.section(for: platform)
        guard let bundleID = section.app, !bundleID.isEmpty else { return .none }
        return .resolved(profileName: name, bundleID: bundleID,
                         appName: section.appName, appPath: section.appPath)
    }

    /// profiles/apps/*.json を読めた分だけ返す(読めない/デコードできないファイルは黙って除く —
    /// ProfileResolver.declaredAppPaths 等の既存の読み方と同じ規律)
    static func loadAppProfiles(project: TestProject) -> [(name: String, profile: AppProfile)] {
        ProfileResolver.appProfileNames(project: project).compactMap { name in
            guard let data = try? Data(
                    contentsOf: project.appsDir.appendingPathComponent("\(name).json")),
                  let profile = try? JSONDecoder().decode(AppProfile.self, from: data) else { return nil }
            return (name, profile)
        }
    }

    /// DSL コマンド索引(`fleetest api dsl-commands` と同じ出典 = Sources/FTCore/CommandIndex.swift)。
    /// **既定は名前と署名だけ**にする: 全 136 件の要約まで返すと 15KB 級になり、
    /// 「どのコマンドがあるか」を知りたいだけの呼び出しでコンテキストを食う。
    /// 要約が要るときは name / category で絞る。
    ///
    /// `project:` を渡す(または省略時に単一/既定プロジェクトへ解決できる)と、そのプロジェクトの
    /// scenarios/ を `ProjectCommandIndex` で走査し、`@FTCommand` 付きヘルパーも索引へ足す
    /// (`[project: file:line]` で出典を示す)。**明示的に project を渡して解決できなかったときだけ
    /// throw する** —— 省略時に複数プロジェクトで曖昧・プロジェクト未作成のときは、このツールの
    /// 主目的(組み込みコマンドの索引)が壊れないよう黙って組み込みだけを返す
    func dslCommands(_ args: [String: Any]) throws -> [[String: Any]] {
        let category = args["category"] as? String
        let name = args["name"] as? String
        var commands = DSLCommandIndex.all
        if let category { commands = commands.filter { $0.category == category } }
        if let name { commands = commands.filter { $0.name == name } }
        // 要素のプロパティは絞ったときだけ行として出す(既定の一覧ではヘッダに名前だけ添える)
        var properties = DSLCommandIndex.elementProperties
        if let category { properties = properties.filter { $0.category == category } }
        if let name { properties = properties.filter { $0.name == name } }
        if category == nil, name == nil { properties = [] }
        commands += properties

        let requestedProject = args["project"] as? String
        var projectCommands: [ProjectCommandEntry] = []
        var projectWarnings: [String] = []
        var projectScanned = false
        do {
            let project = try ScenarioHost.project(named: requestedProject)
            let scan = ProjectCommandIndex.scan(project: project)
            projectCommands = scan.commands
            projectWarnings = scan.warnings
            projectScanned = true
        } catch {
            if requestedProject != nil { throw error }
        }
        if let category, category != "project" { projectCommands = [] }
        if let name { projectCommands = projectCommands.filter { $0.name == name } }

        guard !commands.isEmpty || !projectCommands.isEmpty else {
            // 分類 project で絞って0件 = そのプロジェクトに @FTCommand の関数が無い(分類の一覧に project を出すと矛盾して読める)。
            // プロジェクトを決められなかった・宣言を無視した警告があるときは言い切らない(宣言しているのに「無い」と読ませない)
            if category == "project", name == nil, projectScanned, projectWarnings.isEmpty {
                return text("no project command: the project's scenarios/ declare no @FTCommand function, so only the built-in"
                    + " commands exist (call ft_dsl_commands without category to list them)")
            }
            var categories = Set(DSLCommandIndex.all.map(\.category))
            categories.insert(DSLCommandIndex.propertyCategory)
            if requestedProject != nil { categories.insert("project") }
            // 無視した @FTCommand の理由はここでも添える(宣言したのに「該当なし」とだけ読ませない)
            return text("no command matched. Categories: \(categories.sorted().joined(separator: ", "))."
                + " A name that is not in this index does not exist (it will not compile)"
                + (projectWarnings.isEmpty ? "" : "\n\nWarnings:\n" + projectWarnings.joined(separator: "\n")))
        }
        let detailed = name != nil || category != nil
        // 注意事項は名指しの1コマンドにだけ全行を添える(同じページの注意事項はそのページの全コマンドに付くので、一覧・カテゴリで
        // 添えると同じ行が何度も並ぶ)。それ以外は件数と一覧の場所だけ。docs が読めなければ黙って添えない
        let toolRoot = try? RepoRoot.find()
        let caveats = toolRoot.flatMap { CommandCaveats.load(toolRoot: $0) }
        let caveatIndex = toolRoot.map { $0.appendingPathComponent(CommandCaveats.indexPath).path }
            ?? CommandCaveats.indexPath
        var lines = commands.map { command in
            guard detailed else { return command.signature }
            let unsupported = command.unsupportedOn.sorted().map(\.rawValue)
            var line = "\(command.signature) — \(command.summary)"
                + (unsupported.isEmpty ? "" : " [cannot run on: \(unsupported.joined(separator: ", "))]")
            let notes = caveats?.byCommand[command.name] ?? []
            if name != nil, !notes.isEmpty {
                line += "\nCaveats (\(notes.count); details in the linked Notes of the command page):\n"
                    + notes.map { "  - \($0)" }.joined(separator: "\n")
            } else if !notes.isEmpty {
                line += " [\(notes.count) caveat(s): pass name: \"\(command.name)\"]"
            }
            return line
        }
        lines += projectCommands.map { entry in
            // receiver == "FTElement" は select(...).name(...) の形で呼べる —— シグネチャ自体には
            // 埋め込まず(JSON 側は receiver を別欄で持つ)、テキスト表示のときだけここで組み立てる
            let call = entry.receiver == "FTElement" ? "select(...).\(entry.signature)" : entry.signature
            let displayed = detailed ? "\(call) — \(entry.summary)" : call
            return "\(displayed) [project: \(entry.file):\(entry.line)]"
        }
        var header = detailed
            ? "\(commands.count + projectCommands.count) command(s)"
            : "\(commands.count + projectCommands.count) commands (pass category: or name: for summaries)."
                + " Chain-only: \(DSLCommandIndex.chainOnlyNames.sorted().joined(separator: ", "))."
                + " Values of a grabbed element (pass category: \"\(DSLCommandIndex.propertyCategory)\" for details): "
                + DSLCommandIndex.elementProperties.map(\.signature).joined(separator: ", ")
        // 署名の記法: 素の名前はラベル無しで渡す。凡例が無いと `hinge(degrees)` を `hinge(degrees: 90)` と書いてコンパイルエラーになった
        header += ". In signatures a name with a colon (waitSeconds:) is a labelled argument and a bare name"
            + " (selector, degrees) is passed without a label, e.g. hinge(130)"
        if !projectCommands.isEmpty {
            header += ". \(projectCommands.count) from the project (marked [project: file:line]) —"
                + " these are real, written by the project itself; ft_batch cannot run them"
                + " (write them into the scenario instead)"
        }
        if caveats != nil {
            header += ". Before writing a scenario, read the known caveats (\(caveatIndex)): one line per caveat,"
                + " including operations that stay green while doing the wrong thing"
        }
        var body = ([header] + lines).joined(separator: "\n")
        if !projectWarnings.isEmpty {
            body += "\n\nWarnings:\n" + projectWarnings.joined(separator: "\n")
        }
        return text(body)
    }
}
