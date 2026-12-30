// fleetest-scenarios(scenarios/ ターゲット)の CLI 実装。
//   list [--json]                       … シナリオ一覧
//   run --scenario <クラス名.メソッド名>  … 1 シナリオを実行(1 プロセス = 1 シナリオ)
// --json 指定時は NDJSON イベント(FTCore/ScenarioEvent)を stdout に流す。
// ホスト(CLI/MCP)は ScenarioHost 経由でサブプロセスとして起動する。

import ArgumentParser
import Foundation
import FTFoundationModels
import FTAndroid
import FTBridgeClient
import FTCore
import FTDSL

public enum ScenarioRunnerMain {
    public static func main() async {
        // 読み手(親)が先に消えると出力の write が SIGPIPE でこのプロセスごと落ちる。
        // 理由・fd 単位で止める根拠は Sources/fleetest/Fleetest.swift の同じ手当てのコメント参照
        _ = fcntl(FileHandle.standardOutput.fileDescriptor, F_SETNOSIGPIPE, 1)
        _ = fcntl(FileHandle.standardError.fileDescriptor, F_SETNOSIGPIPE, 1)
        // ScenarioHost.run が `FT_PARENT_PID` を渡したときだけ武装(親 kill -9 で孤児化しない)
        ParentDeathWatch.armIfRequested()
        LedgerWriteRole.enableForProduction()
        await Root.main()
    }
}

struct Root: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "fleetest-scenarios",
        abstract: "List and run Swift DSL scenarios (the runner invoked by fleetest run)",
        subcommands: [ListScenarios.self, RunScenario.self, CompileOCR.self]
    )
}

// MARK: - list

/// Vision の認識器のコンパイルキャッシュを**このプロセス名で**コミットさせる(ホストが run の
/// 開始時に背景で起こす。理由と実測は `RegionText.commitCompileCache`)。結果は JSON 1 行
struct CompileOCR: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "compile-ocr",
        abstract: "Compile the on-device text recognizer model so later scenario processes start fast")

    func run() async throws {
        // 機械で同時に 1 本(OCRModelCompileLock の冒頭)。親が待つ上限まで順番を待つ(先客が終えていれば、取った後のコンパイルは一瞬)
        guard let lock = OCRModelCompileLock.acquire(processName: ProcessInfo.processInfo.processName,
                                                     waitingUpTo: RegionText.modelCompileWaitCap) else {
            ConsoleOut.out(#"{"compiles":[],"skipped":"another compile-ocr is running"}"#)
            return
        }
        defer { try? lock.close() }
        let results = await RegionText.commitCompileCache()
        let rows = results.map { r -> [String: Any] in
            ["languages": r.languages, "ms": r.ms, "lines": r.lines, "error": r.error ?? ""]
        }
        if let data = try? JSONSerialization.data(withJSONObject: ["compiles": rows]),
           let line = String(data: data, encoding: .utf8) {
            ConsoleOut.out(line)
        }
    }
}

struct ListScenarios: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "list", abstract: "List the scenarios")

    @Flag(help: "Print as JSON")
    var json = false

    func run() async throws {
        let classes = ScenarioDiscovery.allTestClasses()
        if json {
            let entries = classes.flatMap(\.scenarioInfos)
            struct ListResponse: Codable { let scenarios: [ScenarioInfo]; let runHooks: [String] }
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
            let data = try encoder.encode(ListResponse(scenarios: entries,
                                                       runHooks: ScenarioDiscovery.allRunHooks().map(\.className)))
            ConsoleOut.out(String(data: data, encoding: .utf8)!)
        } else {
            guard !classes.isEmpty else {
                ConsoleOut.out("No scenarios (add a @TestClass under the project scenarios/)")
                return
            }
            for testClass in classes {
                let platform = testClass.platform ?? "ios/android"
                ConsoleOut.out("\(testClass.className) [\(platform)]")
                for scenario in testClass.scenarios {
                    let title = scenario.title.isEmpty ? "" : " — \(scenario.title)"
                    // 両方付いていれば deleted の表示を優先する(@Deleted が勝つ)
                    let status = scenario.deleted ? " (deleted)" : (scenario.draft ? " (draft)" : "")
                    // クラスと違う platform を宣言しているメソッドだけ明示する
                    let only = scenario.platform.map { " [\($0) only]" } ?? ""
                    ConsoleOut.out("  ・ \(testClass.className).\(scenario.name)\(title)\(only)\(status)")
                }
            }
        }
    }
}

// MARK: - run

struct RunScenario: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "run", abstract: "Run a single scenario")

    @Option(help: "Scenario ID (Class.method)")
    var scenario: String

    @Option(help: "Target platform: ios / android")
    var platform: String = "ios"

    @Option(help: "Bridge port number (iOS only)")
    var port: UInt16 = BridgeAPI.defaultPort

    @Option(help: "Android device serial (adb -s; defaults to the only connected device)")
    var serial: String?

    @Option(help: "iOS mode: xcuitest (default) / inapp-boost (the XCUITest bridge plus the in-app bridge; pass the XCUITest bridge's port with --xcui-port)")
    var mode: String?

    @Option(help: "iOS: simulator UDID (used to relaunch in inapp-boost mode and for the xcuitest launch preflight)")
    var udid: String?

    @Option(name: .customLong("xcui-port"), help: "iOS: port of the XCUITest bridge that takes what the in-app bridge cannot do in inapp-boost mode")
    var xcuiPort: UInt16?

    @Option(name: .customLong("inapp-app"),
            help: "iOS: bundleID of the app the in-app bridge was injected into during provisioning (used to identify the target while suspended)")
    var inappApp: String?

    @Option(name: .customLong("device-name"),
            help: "Logical device name from the run profile (shown in the report header; passed in by the orchestrator)")
    var deviceName: String?

    @Option(name: .customLong("profile-name"), help: "Run profile name (shown in the report header; passed in by the orchestrator)")
    var profileName: String?

    @Option(name: .customLong("display-report-en"),
            help: "Display-settings line for the report header, in English (what the parent set before this scenario)")
    var displayReportEnglish: String?

    @Option(name: .customLong("display-report-ja"), help: "The same display-settings line in Japanese")
    var displayReportJapanese: String?

    @Flag(help: "The target is a physical device (disables the simctl-based fast launch and the not-installed preflight)")
    var physical = false

    @Option(name: .customLong("foldable-model"),
            help: "Whether the iOS Simulator's device type is foldable (true/false; read by the orchestrator, which is outside the sandbox)")
    var foldableModel: Bool?

    @Option(name: .customLong("still-frames-dir"),
            help: "Save a screenshot after each action step into this directory (still-frame recording; passed in by the orchestrator)")
    var stillFramesDir: String?

    @Option(name: .customLong("bridge-host"),
            help: "Host of the iOS bridge (default 127.0.0.1; for physical devices use the LAN IP or the iproxy loopback)")
    var bridgeHost: String?

    @Flag(help: "Allow locator self-healing by locator fingerprint (does not use FM)")
    var heal = false

    @Flag(name: .customLong("redact-account-values"),
          help: "Replace values returned by account() with *** in reports and logs (set by ScenarioHost from the machine config)")
    var redactAccountValues = false

    @Option(name: .customLong("host-load-pacing"),
            help: "JSON of HostLoadPacingPlan (set by ScenarioHost from the machine config; omitted = no pacing)")
    var hostLoadPacing: String?

    /// `launchApp` で起こしたアプリのフレームワーク(プロファイルのアプリは起動前に決めた `hint`)。
    /// 別のアプリは静的な答えだけ(分からなければ nil = 不明)。Android は ref なしの type / clear の欄叩きにも同じ答えを渡す
    static func uiFrameworkLookup(profileApp: AppUIFrameworkQuery.Subject, hint: AppUIFramework?,
                                  androidDriver: AndroidDriver?) -> (String) -> AppUIFramework? {
        { bundleID in
            var subject = profileApp
            subject.bundleID = bundleID
            let framework = bundleID == profileApp.bundleID ? hint : AppUIFrameworkQuery.staticAnswer(for: subject).framework
            androidDriver?.appUIFramework = framework
            return framework
        }
    }

    /// `--host-load-pacing` の復号。親が組み立てた JSON なので、**失敗は黙って減速なしへ倒さず止める**
    static func decodeHostLoadPacing(_ json: String?) throws -> HostLoadPacingPlan? {
        guard let json else { return nil }
        do {
            return try JSONDecoder().decode(HostLoadPacingPlan.self, from: Data(json.utf8))
        } catch {
            throw ValidationError("--host-load-pacing is not valid HostLoadPacingPlan JSON: \(error.localizedDescription)")
        }
    }

    @Flag(name: .customLong("no-fm"), help: "Do not use any FM feature (text visibility check / screenLooksLike)")
    var noFM = false

    @Flag(name: .customLong("no-fm-text-visibility-check"), help: "Disable the FM stage of text visibility check (the occlusion guard runs on OCR alone unless --no-ocr-text-visibility-check)")
    var noFMTextVisibilityCheck = false

    @Flag(name: .customLong("no-screen-looks-like"), help: "Disable screenLooksLike (screenMatches)")
    var noScreenLooksLike = false

    /// **FM とは無関係**の幾何ヒューリスティック。実行プロファイルの containerInference 由来で、
    /// シナリオ側は `tap(..., containerInference:)` で1コマンド単位に上書きできる
    @Flag(name: .customLong("no-container-inference"),
          help: "Disable corrections that infer the scroll container from the tree")
    var noContainerInference = false

    /// 実行プロファイルの fastSwipe 由来。false なら `tap(..., fastSwipe:)` の指定に関わらず常に無効
    @Flag(name: .customLong("no-fast-swipe"),
          help: "Disable the fast resting-drag shapes for slow drags")
    var noFastSwipe = false

    /// 実行プロファイルの fastReplace 由来。false なら `type(..., fastReplace:)` の指定に関わらず常に消す
    @Flag(name: .customLong("no-fast-replace"),
          help: "Always clear the field before typing (turns off skipping the clear for empty fields)")
    var noFastReplace = false

    @Flag(name: .customLong("response-measurement"),
          help: "Response measurement mode (set by ScenarioHost from the run profile's responseMeasurement)")
    var responseMeasurement = false

    @Option(name: .customLong("orientation"),
            help: "Rotate once right after the first launchApp/restartApp: portrait or landscape (set by ScenarioHost from the run profile's orientation; omitted = leave the orientation alone)")
    var orientation: String?

    @Flag(name: .customLong("keep-orientation"),
          help: "When the scenario passes, leave the device in the --orientation for the next test of the @RunInOrder class (set by ScenarioHost; the host restores it)")
    var keepOrientation = false

    @Option(name: .customLong("variant"),
            help: "The variant name this scenario runs as (set by ScenarioHost; omitted = a run without variants). Only names the report")
    var variant: String?

    @Option(name: .customLong("display-expected"),
            help: "Display settings the app must report right after launchApp/restartApp/setAppearance/setTextSize, e.g. appearance=light,textSize=default (set by ScenarioHost; omitted = not checked)")
    var displayExpected: String?

    @Flag(name: .customLong("no-ocr-text-visibility-check"), help: "Disable the Vision OCR stage of the occlusion guard (FM only; with --no-fm-text-visibility-check too, no guard)")
    var noOcclusionOCR = false

    @Flag(name: .customLong("no-prefer-check-state-classifier"),
          help: "Use CheckStateClassifier only for elements whose accessibility reports no check state")
    var noPreferCheckStateClassifier = false

    @Flag(name: .customLong("no-find-image-prewarm"),
          help: "Do not prepare the findImage templates at scenario start (they are prepared on first use)")
    var noFindImagePrewarm = false

    @Option(name: .customLong("report-dir"), help: "Directory to write reports to")
    var reportDir: String = "reports"

    /// `TestLog.directoryForLog` の run のフォルダ名(`TestLogSessionLabel`)。親が渡す。無ければこの子の開始時刻
    @Option(name: .customLong("run-started-at"), help: "Run start label (yyyy-MM-dd_HHmmss) for TestLog.directoryForLog")
    var runStartedAt: String?

    @Option(name: .customLong("project-dir"),
            help: "Root of the test project (where state such as locator fingerprints is stored; defaults to the current directory)")
    var projectDir: String?

    @Option(name: .customLong("tunables"),
            help: "JSON of RunTunables (set by ScenarioHost; omitted = defaults)")
    var tunables: String?

    /// `--tunables` の復号。**失敗は既定へ倒さず止める**(環境で正解が変わる値を黙って既定に戻さない)
    static func decodeTunables(_ json: String?) throws -> RunTunables {
        guard let json else { return RunTunables() }
        do {
            return try JSONDecoder().decode(RunTunables.self, from: Data(json.utf8))
        } catch {
            throw ValidationError("--tunables is not valid RunTunables JSON: \(error.localizedDescription)")
        }
    }

    @Flag(name: .customLong("host-install"),
          help: "Route installApp() through the orchestrator via a stdin/stdout RPC instead of installing directly (set by ScenarioHost when an install handler is configured)")
    var hostInstall = false

    @Option(name: .customLong("app-path"),
            help: "Resolved appPath from the run profile. Used by installApp() when the argument is omitted and --host-install is not set, and always as the app bundle for UI-framework detection")
    var appPath: String?

    @Option(name: .customLong("app-name"),
            help: "App display name from the run profile (appName), used by tapAppIcon() when the argument is omitted")
    var appName: String?

    @Option(name: .customLong("app"),
            help: "App (bundle ID / package name) resolved from the run profile. Passed by the host whenever it is known")
    var app: String?

    @Flag(help: "Emit NDJSON events (for the host)")
    var json = false

    @Flag(name: .customLong("dry-run"),
          help: "Record every command without touching a device (for listing and reviewing steps)")
    var dryRun = false

    @Flag(help: "Accept pause/resume control commands (NDJSON) on stdin (for debug runs)")
    var debug = false

    @Option(name: .customLong("breakpoint"),
            help: "Breakpoint (<file>:<line>). Only effective with --debug; repeatable")
    var breakpoint: [String] = []

    @Flag(name: .customLong("pause-on-start"),
          help: "Start paused before the first step (only effective with --debug)")
    var pauseOnStart = false

    @Flag(name: .customLong("device-session-stdin"),
          help: "Read the device session (shared run memo and the setUpDevice flag) from the first line of stdin (set by ScenarioHost)")
    var deviceSessionStdin = false

    @Flag(name: .customLong("device-teardown-only"),
          help: "Run only the tearDownDevice() of the test class named by --scenario (set by ScenarioHost after the device finished its scenarios)")
    var deviceTeardownOnly = false

    @Flag(name: .customLong("after-all-only"),
          help: "Run only the afterAll() of the test class named by --scenario (set by ScenarioHost after every device finished the run)")
    var afterAllOnly = false

    @Option(name: .customLong("run-hook"),
            help: "Run the beforeRun() / afterRun() of the @RunHooks class named by --scenario (before or after; no device is driven; set by ScenarioHost on the machine that schedules the run)")
    var runHook: String?

    func run() async throws {
        let runTunables = try Self.decodeTunables(tunables)
        let runHostLoadPacing = try Self.decodeHostLoadPacing(hostLoadPacing)
        // stdin は自分だけの fd へ移して読む(シナリオが起こす adb 等に行を読ませない)。先読みの分が残るので読み手は1つ
        let stdinLines = FDLineReader(fd: WorkQueueStdin.claim())
        // **stdin の1行目はデバイスセッション**(DeviceSessionHandoff.swift)。制御コマンドの読み手
        // スレッドや他の stdin 読みより先に、ここで読み切る
        var deviceSession: DeviceSessionHandoff?
        if deviceSessionStdin {
            guard let line = stdinLines.next(),
                  let handoff = DeviceSessionHandoff.decode(line: line) else {
                ConsoleOut.err("--device-session-stdin: the first stdin line is missing or is not a device session")
                throw ExitCode(64)
            }
            deviceSession = handoff
        }
        // stdout を常に行バッファにする(パイプ既定は全バッファでプロセス終了まで滞留)。2つの理由:
        //   - step 等イベントを実行中に逐次ホストへ届ける(ライブ操作パネルの操作記録の都度更新など)
        //   - --debug の paused イベントがパイプに滞留するとホストと相互待ちでデッドロックする
        // ホスト側 stdout も同様に常時行バッファ(ApiRunCommand.swift の setvbuf(_IOLBF))。
        setvbuf(stdout, nil, _IOLBF, 0)
        if let runHook {
            try await runRunHook(runHook, deviceSession: deviceSession, tunables: runTunables)
            return
        }
        let testClass: FTTestClassDescriptor
        let scenarioID: String
        let scenarioTitle: String
        let runPlatform: String
        let body: @Sendable () -> Void
        if afterAllOnly {
            // --scenario はクラス名。記録上の ID は "<Class>.afterAll"(tearDownDevice と同じ形)
            guard let found = ScenarioDiscovery.allTestClasses().first(where: { $0.className == scenario }),
                  let afterAll = found.afterAll else {
                ConsoleOut.err("--after-all-only: no test class named \(scenario) declares afterAll()")
                throw ExitCode(64)
            }
            testClass = found
            scenarioID = "\(found.className).afterAll"
            scenarioTitle = "afterAll"
            runPlatform = found.platform ?? platform
            body = afterAll
        } else if deviceTeardownOnly {
            // --scenario はクラス名。記録上の ID は "<Class>.tearDownDevice"(@Test と衝突しない = メソッド名は1つだけ)
            guard let found = ScenarioDiscovery.allTestClasses().first(where: { $0.className == scenario }),
                  let tearDownDevice = found.tearDownDevice else {
                ConsoleOut.err("--device-teardown-only: no test class named \(scenario) declares tearDownDevice()")
                throw ExitCode(64)
            }
            testClass = found
            scenarioID = "\(found.className).tearDownDevice"
            scenarioTitle = "tearDownDevice"
            runPlatform = found.platform ?? platform
            body = tearDownDevice
        } else {
            guard let (found, descriptor) = ScenarioDiscovery.find(id: scenario) else {
                let available = ScenarioDiscovery.allTestClasses()
                    .flatMap { c in c.scenarios.map { "\(c.className).\($0.name)" } }
                ConsoleOut.err("scenario not found: \(scenario)\navailable: \(available.joined(separator: ", "))")
                throw ExitCode(64)
            }
            testClass = found
            scenarioID = "\(found.className).\(descriptor.name)"
            scenarioTitle = descriptor.title
            runPlatform = descriptor.effectivePlatform(classPlatform: found.platform) ?? platform
            body = descriptor.run
        }

        // アプリ(bundle ID)。解決規則・未解決時の文言は FTCore.ScenarioAppResolution が
        // 唯一の定義元で、ここは転写するだけ(MCP・他経路と判断を割らないため)
        let appBundleID: String
        switch ScenarioAppResolution.resolve(fromProfile: app,
                                             scenarioID: scenarioID, dryRun: dryRun) {
        case .resolved(let bundleID):
            appBundleID = bundleID
        case .unresolved(let message):
            ConsoleOut.err(message)
            throw ExitCode(64)
        }

        // ドライバ構築(Fleetest.swift の DriverOptions と同じパターン)。
        // inapp-boost モード: primary=in-app ブリッジ、fallback=XCUITest ブリッジ(springboard 参照)を StepExecutor へ。
        let driver: AppDriver
        // 事前確認(下の F8b)で突き合わせるポート。inapp-boost モードの別アプリの分岐は XCUITest ブリッジ(xcuiPort)を駆る
        var preflightPort = port
        var fallbackDriver: AppDriver?
        // inapp-boost モードだけ true(主ドライバ = in-app の絵にキーボード・システムアラートが写らない)
        var primaryCaptureOmitsSystemUI = false
        // tapAppIcon 用(FTDriveCore.homeScreenDriver の①)。xcuitest 単独でだけ明示注入する
        // (inapp-boost モードは fallbackDriver が同役を担う。Android は主ドライバで足りる)
        var homeScreenDriver: AppDriver?
        // typeDriver は常に渡す(409 安全網)。preferTypeDriver は probe の uiFramework 検出時のみ
        // (probe 不達なら false のまま=安全網頼み)。
        var typeDriver: AppDriver?
        // inapp-boost の XCUITest 側のドライバ。core を作った後で「止めたアプリを起こさない」断りの口を渡す(AppAttachDriver.revivalRefusal)
        var revivalGatedAttach: AppAttachDriver?
        // 回復・付け直しの activate の前に聞くアプリの生死(Simulator だけ = launchctl はサンドボックスの許可表にある。
        // 実機の devicectl の照会は子から撃たない)。居ないと確かめられたら起こさない(冷間起動で別の画面に撃って成功しない)
        let simulatorAppProbe = SimulatorAppProcess.recoveryProbe(simulatorUDID: physical ? nil : udid)
        var preferTypeDriver = false
        // Compose は合成タッチで時間・移動を伴うジェスチャ(swipe/press)を駆動できない
        // (tap/type は通る。実験で確定済み)。probe の uiFramework=="compose" 検出時のみ true
        // (probe 不達なら false のまま=StepExecutor の事後 409 安全網に委ねる)
        var typeDriverGestures: Set<String> = []
        // StepExecutor へ渡す答え(空打ちゲート shouldEmptyDrag と、待つ間の読み直しの迂回
        // repollBypassesCache)。**AppUIFrameworkQuery だけで決める**(静的な材料 → in-app の自己申告 → 不明)。
        // **Android も決める** —— 空打ちには効かないが、Compose の a11y キャッシュの遅れを迂回するのに要る
        // (nil のままだと迂回が黙って効かない。実際にそうなっていた)
        var uiFrameworkHint: AppUIFramework?
        let uiFrameworkSubject = AppUIFrameworkQuery.Subject(
            platform: runPlatform, bundleID: appBundleID, appPath: appPath, udid: udid, physical: physical)
        if dryRun {
            driver = NullDriver()  // dry-run はデバイスに触れない
        } else {
            switch runPlatform {
            case "ios":
                if mode == IOSMode.inappBoost {
                    guard let xcuiPort else {
                        throw ValidationError("--mode inapp-boost needs --xcui-port (the XCUITest bridge that takes"
                            + " the operations the in-app bridge cannot do)")
                    }
                    // in-app は注入先アプリのプロセスしか駆動できない。シナリオの対象アプリが
                    // 注入先(/status の sessionBundleID)と異なる場合、別アプリを注入起動すると
                    // ポート衝突で旧ブリッジが偽成功応答し「裏のアプリを操作して失敗」する。
                    // そのシナリオは丸ごと XCUITest ブリッジで駆動する。
                    //
                    // suspend 対策: 直前が別アプリ(system-UI)のシナリオだと注入先アプリは
                    // バックグラウンドで iOS に suspend され、in-app ブリッジは TCP を受理するが
                    // 応答しない(既定 45s で「ドライバに接続できません: The request timed out」ハング)。
                    // 短いタイムアウトでプローブし、無応答時は provision 時の注入先(inappApp)を
                    // 注入先とみなす。これで対象アプリ==注入先なら InAppDriver(冒頭 launchApp が
                    // relaunch で bridge を張り直す)、別アプリ(Preferences 等)なら mismatch=XCUITest
                    // へ正しく分岐する。inappApp を使わず nil を「不明」扱いにすると、suspend 中の
                    // 別アプリシナリオを in-app 経路へ誤ルーティングして破綻する(実際に回帰した)。
                    // 締切は tunables.injectedAppProbeTimeout(**短くしない**。理由はその宣言)。
                    // **uiFramework をこの締切に預けない**のは下の問い合わせ参照(外れても判断は変わらない)
                    let probe = BridgeClient(port: port, timeoutSeconds: runTunables.injectedAppProbeTimeout,
                                             host: bridgeHost ?? BridgeEndpoint.loopbackHost,
                                             physicalUDID: physical ? udid : nil,
                                             simulatorUDID: physical ? nil : udid)
                    let probeStatus = try? await probe.status(timeout: runTunables.injectedAppProbeTimeout)
                    // 静的な材料を先に見る(デバイスの応答が要らない = プローブの締切に判断を預けない)。
                    // 自己申告は**対象アプリ自身の申告のときだけ**使う —— 注入先が別アプリなら
                    // bridgeReport(_:about:) が捨てるので、下の別アプリ分岐で判定し直す必要は無い
                    uiFrameworkHint = await AppUIFrameworkQuery.resolve(uiFrameworkSubject) {
                        AppUIFrameworkQuery.bridgeReport(probeStatus, about: appBundleID)
                    }.framework
                    let injected = probeStatus?.sessionBundleID ?? inappApp
                    if let injected, injected != appBundleID {
                        preflightPort = xcuiPort
                        let client = BridgeClient(port: xcuiPort, host: bridgeHost ?? BridgeEndpoint.loopbackHost,
                                                  physicalUDID: physical ? udid : nil,
                                                  simulatorUDID: physical ? nil : udid)
                        // **この分岐は XCUITest ランナーだけを駆る**(in-app は入らない)ので、xcuitest モードの
                        // 主ドライバと同じく SessionRecoveryDriver で包む(ランナーの起動し直しの 409 から戻る・
                        // a11y の一時停止の読み直し)。MCP の同じ経路(foreignApp)も包んでいる
                        driver = SessionRecoveryDriver(
                            base: LaunchPreflightDriver.wrapping(client, udid: udid, physical: physical),
                            appIsRunning: simulatorAppProbe, openURLAttachWaitSeconds: runTunables.defaultTimeout)
                    } else {
                        // in-app は launch=simctl 再起動+dylib 注入(自己再起動できないため)
                        let repoRoot = try RepoRoot.find()
                        // 実機 in-app は token(台帳)経由で到達し、起こし直しは devicectl。供給が署名・配置・トンネルを
                        // 済ませているので、ここ(サンドボックスの中)は appBundle/wired 不要(署名は親でだけ = InAppLauncher)
                        let inapp = InAppDriver(repoRoot: repoRoot, udid: udid ?? "booted", port: port,
                                                ownBundleID: appBundleID, physical: physical)
                        let xcuiHost = bridgeHost ?? BridgeEndpoint.loopbackHost
                        fallbackDriver = SystemUIDriver(port: xcuiPort, host: xcuiHost,
                                                        physicalUDID: physical ? udid : nil)
                        primaryCaptureOmitsSystemUI = true
                        let attach = AppAttachDriver(port: xcuiPort, host: xcuiHost,
                                                     bundleID: appBundleID,
                                                     physicalUDID: physical ? udid : nil)
                        revivalGatedAttach = attach
                        attach.appIsRunning.withLock { $0 = simulatorAppProbe }
                        typeDriver = attach
                        // WebView 画面だけドライバごと XCUITest へ委譲する(in-app は WKWebView の
                        // 中身を原理的に採れない)。attach は typeDriver と**同じインスタンス**を
                        // 使う: activate/attached 状態を1本にしないと余計な activate が挟まる
                        driver = WebViewDelegatingDriver(primary: inapp, delegated: attach)
                        // Compose も inapp で type 可能
                        // (IntermediateTextInputUIView への insertText。InAppInput.m 参照。
                        // 実測 266ms vs attach 1.0〜1.3s)。**attach は優先しない** ——
                        // 失敗時 409 → typeDriver フォールバック(StepExecutor)だけを安全網とする
                        preferTypeDriver = false
                        // 「どの操作が不可か」はブリッジの申告に従う(ホストに
                        // 「compose なら swipe 不可」という知識を持たせない)。
                        // 申告が無い(旧ブリッジ・probe 不達)なら false のまま
                        // = StepExecutor の事後 501 キャッチに委ねる
                        // 申告されたアクション**だけ**を typeDriver へ回す(一括 Bool にしない。
                        // uikit の press 申告で swipe まで XCUITest 化させない — StepExecutor の
                        // typeDriverGestures のコメント参照)
                        typeDriverGestures = Set(probeStatus?.unsupportedActions ?? [])
                            .intersection(["swipe", "press"])
                    }
                } else {
                    // **physicalUDID を渡す**: これが無いとドライバは /status のデバイス名から
                    // 宛先を引き直し、実機は名前が一致せず `.unknown` に落ちて **simctl 経路**へ行く
                    // (`simctl openurl` が "Invalid device: iPhone" で失敗する形。実機で実測)。
                    // ホスト側の RunWorker は渡しているので install だけ成功し、シナリオ中の
                    // 実機分岐(openURL 等)だけが黙って壊れる
                    let client = BridgeClient(port: port, host: bridgeHost ?? BridgeEndpoint.loopbackHost,
                                              physicalUDID: physical ? udid : nil,
                                              simulatorUDID: physical ? nil : udid)
                    // launch は既定で simctl 化(FastLaunchDriver。実測 -14〜19%)。
                    // FT_NO_FAST_LAUNCH=1 で素の XCUIApplication.launch() に戻せる。
                    // preflight(未インストール検査)は fast launch の外側に置く。
                    // **実機は両方とも simctl 依存なので必ず外す**(`LaunchPreflightDriver.wrapping`。xcuitest モードなら実機で動く、と
                    // 誤認しやすい罠。素の XCUIApplication.launch() 経路に落とす)
                    let inner = FastLaunchDriver.wrapping(client, simulatorUDID: physical ? nil : udid)
                    // SessionRecoveryDriver は最外側(回復時の activate に LaunchPreflightDriver の
                    // 未インストール検査を効かせるため)。inapp-boost モードの経路には入れない
                    // (InAppDriver は別プロトコルで 409 の意味が違う)。
                    let preflighted = LaunchPreflightDriver.wrapping(inner, udid: udid, physical: physical)
                    driver = SessionRecoveryDriver(base: preflighted, appIsRunning: simulatorAppProbe,
                                                   openURLAttachWaitSeconds: runTunables.defaultTimeout)
                    // 通常ドライバのセッションは対象アプリに縛られ、home() 後の snapshot が
                    // 背面アプリ照会でハングする(実機で確認)。springboard 参照専用を渡す
                    // 同じインスタンスをシステム UI のフォールバックにも使う。
                    // **主ドライバと同じブリッジを共有していても安全**なのは、SystemUIDriver が
                    // 版 79 の `/systemui/*`(セッションと ref を触らない)を使うため。
                    // これが無いと SpringBoard の権限アラートはアプリの木に載らないまま
                    // 「操作が効かない」だけが見える(E2E-iOS で踏んだ)
                    let systemUI = SystemUIDriver(port: port,
                                                  host: bridgeHost ?? BridgeEndpoint.loopbackHost,
                                                  physicalUDID: physical ? udid : nil)
                    homeScreenDriver = systemUI
                    fallbackDriver = systemUI
                    // xcuitest はブリッジの自己申告が無いので静的な材料だけ
                    uiFrameworkHint = AppUIFrameworkQuery.staticAnswer(for: uiFrameworkSubject).framework
                }
            case "android":
                // **Android は実機・エミュレータを問わずシナリオごとに画面の状態を見て、消灯・ロック中なら起こす**
                // (エミュレータも起こし直し後にロック画面のまま残る)(子プロセス = シナリオ
                // 1本なので、run・api run・run-file・MCP の ft_run_scenario がすべてここを通る)。
                // run 開始時の1回だけだと、途中で1回消えた後の全シナリオが launch 500 で落ちる
                // (AndroidPhysicalDevice.wakeIfAsleep の doc)
                if let serial {
                    await AndroidPhysicalDevice.wakeIfAsleep(serial: serial, log: { ConsoleOut.err($0) })
                }
                let androidDriver = try AndroidDriver(serial: serial)
                driver = androidDriver
                // Android のブリッジは申告しないので静的な材料(.apk の目印・台帳)だけ。
                // .apk は台帳がパス・更新時刻・サイズで控えるので、読むのは初回だけ
                uiFrameworkHint = AppUIFrameworkQuery.staticAnswer(for: uiFrameworkSubject).framework
                // ref なしの type / clear が焦点の欄を押すのは Flutter だけ(ブリッジへは要求の欄で渡る)
                androidDriver.appUIFramework = uiFrameworkHint
            default:
                throw ValidationError("platform must be ios or android: \(runPlatform)")
            }
            // InAppDriver は注入先アプリが suspend 中だと status がハングし(上記 suspend 対策参照)、
            // かつ冒頭 launchApp の relaunch で必ず bridge を張り直すため pre-flight の接続確認はしない。
            // XCUITest / Android の常駐ドライバのみ、接続不能を早期に分かりやすく失敗させる。
            // WebViewDelegatingDriver は status を in-app へ流すので同じ理由で外す(包んだ途端に
            // suspend ハングが復活する)
            if !(driver is InAppDriver) && !(driver is WebViewDelegatingDriver) {
                let preflightStatus = try await driver.status()
                // F8b: 接続不能だけでなく「別デバイスに繋がっていないか」も確かめる —— 供給が
                // このポートを別デバイスのブリッジへ差し替えても、そちらも /status には正しく
                // 応答するため疎通確認だけでは見逃す(ホスト側 RunOrchestrator.bridgeUnreachable も
                // 同じ理由で見逃す。BridgeIdentityCheck の doc 参照)。Android には bridge/udid の
                // 自己申告が無く判定材料が原理的に無いため iOS のみ
                // ここに来る iOS のドライバは XCUITest ブリッジだけ(in-app ブリッジは上の条件で外れる)。
                // mode を渡すと inapp-boost モードの別アプリの分岐で、udid を名乗らない実機が「別のブリッジ」と誤判定される
                if runPlatform == "ios" {
                    let expected = BridgeIdentityCheck.Expected(
                        port: preflightPort, udid: udid, physical: physical, bridge: "xcuitest",
                        deviceName: deviceName)
                    if let refusal = BridgeIdentityCheck.inAppBridgeOnXCUITestLane(
                        port: preflightPort, status: preflightStatus) {
                        throw DriverError.bridgeIdentityMismatch(refusal)
                    }
                    // 実機のランナーは udid を名乗らないので、台帳で補ってから判定する
                    let identityStatus = BridgeDiscovery.statusForIdentityCheck(
                        preflightStatus, port: preflightPort, repoRoot: try? RepoRoot.find())
                    if case .mismatch(let detail) = BridgeIdentityCheck.verdict(
                        expected: expected, status: identityStatus,
                        remedy: BridgeIdentityCheck.runLaneRemedy) {
                        throw DriverError.bridgeIdentityMismatch(detail)
                    }
                }
            }
            // **不明のまま進むことは黙らない**。自己申告もバンドルのマーカーも
            // 取れないのは実機で材料(.app / .ipa)も台帳(AppFrameworkLedger)も無いとき。そのとき空打ちは
            // 掴んだ要素のクラス名(第3段。AccessibilityClassHint)で決め、それも無い(旧ランナー)なら
            // 撃たない。**run に残す**。stderr は ScenarioHost が "⚠️ " 付きの log イベントへ変換する
            if runPlatform == "ios", uiFrameworkHint == nil {
                let unknownFramework = "could not determine the UI framework of \(appBundleID) (the bridge did not report it,"
                    + " no .app/.ipa was available, and nothing is remembered for this bundle id): the relief drag after a scroll"
                    + " search is decided per element from the accessibility tree (custom-drawn elements get it; with an older bridge"
                    + " that does not report element classes it is not sent). Point appPath / appPathPhysical at the app package once"
                    + " to settle it; the result is remembered. An app that ships with the OS has no package to point at — it then"
                    + " stays undetermined, which affects only that relief drag"
                ConsoleOut.err(unknownFramework)
            }
        }

        // noFM: delegate を nil にすると screenLooksLike/occlusion-guard は
        // ReplayDelegate 既定実装(nil)に落ち、揃って無効化される(LazyFMDelegate class doc 参照)
        let delegate: ReplayDelegate? = noFM ? nil : LazyFMDelegate()

        let emit: (ScenarioEvent) -> Void = json
            ? { ConsoleOut.out($0.encodedChildLine()) }
            : { event in
                for line in ScenarioLogFormatter.lines(for: event, showsComments: true) { ConsoleOut.out(line) }
            }

        var started = ScenarioEvent(kind: "scenarioStarted")
        started.scenario = scenarioID
        started.title = scenarioTitle
        started.platform = runPlatform
        emit(started)
        // レポートの先頭の開始時刻(終了・経過時間は書き出し時に決まる)
        let scenarioStartedAt = Date()
        // 親はこの申告があったクラスだけを、デバイスの仕事の後に片付ける(RunDeviceSession.takePendingTearDowns)
        if !deviceTeardownOnly, !afterAllOnly, testClass.tearDownDevice != nil {
            var declared = ScenarioEvent(kind: "deviceTearDown")
            declared.status = "declared"
            emit(declared)
        }
        // 親はこの申告があったクラスだけを、run の全デバイスの仕事の後に1回片付ける(RunSharedSession.takePendingAfterAlls)
        if !deviceTeardownOnly, !afterAllOnly, testClass.afterAll != nil {
            var declared = ScenarioEvent(kind: "afterAll")
            declared.status = "declared"
            emit(declared)
        }

        let fingerprintCacheURL = projectDir.map {
            URL(fileURLWithPath: $0).appendingPathComponent(".fleetest/locator-fingerprints.json")
        }
        // `#id` の実在照合に使う台帳(dry-run 専用。ft_snapshot が貯める。SelectorInventory)
        let selectorInventoryURL = projectDir.map {
            SelectorInventory.url(projectRoot: URL(fileURLWithPath: $0))
        }
        // 技術識別子: Android は adb serial、iOS はシミュレータ UDID(共に既存のドライバ構築引数の再利用)
        let deviceIdentifier = runPlatform == "android" ? serial : udid
        // 型判定(`driver is InAppDriver` 等)はここより前で終えている。以後に渡る AppDriver は全部この数え箱を共有する包みを通す
        let actionCounter = ActionCounter()
        let countedDriver: AppDriver = ActionCountingDriver(base: driver, counter: actionCounter, role: "main")
        let countedFallbackDriver = fallbackDriver.map { ActionCountingDriver(base: $0, counter: actionCounter, role: "fallback") as AppDriver }
        let countedTypeDriver = typeDriver.map { ActionCountingDriver(base: $0, counter: actionCounter, role: "type") as AppDriver }
        let countedHomeScreenDriver = homeScreenDriver.map { ActionCountingDriver(base: $0, counter: actionCounter, role: "home") as AppDriver }
        let profileOrientation: FTOrientation?
        if let orientation {
            guard let parsed = FTOrientation.parse(orientation) else {
                throw ValidationError("--orientation must be one of "
                    + "\(FTOrientation.allCases.map(\.rawValue).joined(separator: "/")): \(orientation)")
            }
            profileOrientation = parsed
        } else {
            profileOrientation = nil
        }
        let displayAppExpectation: DisplayAppExpectation?
        if let displayExpected {
            guard let parsed = DisplayAppExpectation.parse(displayExpected) else {
                throw ValidationError("--display-expected must look like appearance=light,textSize=default: \(displayExpected)")
            }
            displayAppExpectation = parsed
        } else {
            displayAppExpectation = nil
        }
        CurrentVariant.set(variant)
        let core = FTDriveCore(driver: countedDriver, platform: runPlatform, app: appBundleID,
                               scenarioID: scenarioID, scenarioTitle: scenarioTitle,
                               delegate: delegate, healingEnabled: heal,
                               tunables: runTunables,
                               fmTextVisibilityCheckEnabled: !noFMTextVisibilityCheck,
                               screenLooksLikeEnabled: !noScreenLooksLike,
                               containerInference: !noContainerInference,
                               fastSwipe: !noFastSwipe,
                               fastReplace: !noFastReplace,
                               responseMeasurement: responseMeasurement,
                               occlusionOCREnabled: !noOcclusionOCR,
                               visionClassifierProjectRoot: projectDir.map { URL(fileURLWithPath: $0) },
                               preferCheckStateClassifier: !noPreferCheckStateClassifier,
                               findImagePrewarm: !noFindImagePrewarm,
                               profileOrientation: profileOrientation,
                               displayExpected: displayAppExpectation,
                               dryRun: dryRun,
                               fingerprintCacheURL: fingerprintCacheURL,
                               selectorInventoryURL: selectorInventoryURL,
                               fallbackDriver: countedFallbackDriver,
                               primaryCaptureOmitsSystemUI: primaryCaptureOmitsSystemUI,
                               typeDriver: countedTypeDriver, preferTypeDriver: preferTypeDriver,
                               typeDriverGestures: typeDriverGestures,
                               homeScreenDriver: countedHomeScreenDriver,
                               deviceName: deviceName, deviceIdentifier: deviceIdentifier,
                               physical: physical,
                               foldableModel: foldableModel,
                               screenStateDirectory: (try? RepoRoot.find())?.appendingPathComponent(".fleetest"),
                               uiFramework: uiFrameworkHint,
                               uiFrameworkForApp: dryRun ? nil : Self.uiFrameworkLookup(
                                profileApp: uiFrameworkSubject, hint: uiFrameworkHint,
                                androidDriver: driver as? AndroidDriver),
                               emit: emit)
        if let revivalGatedAttach {
            // core は非 Sendable で、ドライバの鎖(core → driver → attach)を持つので弱く掴む(強く掴むと輪になる)。
            // 断りの口はドライバの呼び出し(FTSync の上)から読むだけで、判定は stateLock と注入済みの照会を通す
            final class WeakCore: @unchecked Sendable { weak var core: FTDriveCore?; init(_ c: FTDriveCore) { core = c } }
            let gate = WeakCore(core)
            revivalGatedAttach.revivalRefusal.withLock { $0 = { await gate.core?.revivalRefusal() } }
        }
        // **defer で構造的に保証する**(手続きの末尾で1回呼ぶ手書きの並びに頼らない): この後
        // `core` が生きている間のどの経路で `run()` を抜けても(シナリオ失敗の
        // `throw ExitCode(1)`・将来 core 生成後に足される try 呼び出し等)必ず1回実行される。
        // 「書き忘れた1経路」のせいで、その run で採れた指紋がまるごと消えて次回使えなくなる
        // (次回はその行が指紋なしで解決を試みるだけなので実害は軽いが、防げるなら防ぐ)
        defer { core.flushLocatorFingerprints() }
        // --host-install のときの appPath は**バンドルの在処**でしかない(インストールは親が行う)。
        // ここで採るとホストと子の二重インストールになる
        core.appPathOverride = hostInstall ? nil : appPath
        // 入れ直し(実機の clearAppData)専用。**host-install でも落とさない**理由は宣言の doc
        core.appPackagePath = appPath
        core.appDisplayName = appName
        if let deviceSession {
            core.runMemo = deviceSession.runMemo
            core.runSetUpDevice = deviceSession.runSetUpDevice
            core.stubs.configure(deviceSession.stubs)
            // 片付けだけの子はシナリオの外(残っているアプリの通信で片付けを打ち切らない)
            if !deviceTeardownOnly, !afterAllOnly, let reason = core.stubs.watchRefusedWrites() {
                ConsoleOut.err("⚠️ writes kept from the external server (forwardTo) cannot be reported in this scenario: \(reason)")
            }
            core.fakesEnabled = deviceSession.fakesEnabled
            core.runBeforeAll = deviceSession.runBeforeAll
            core.runLocks.configure(handoff: deviceSession, scenarioID: scenarioID,
                                    device: "\(runPlatform):\(serial ?? String(port))")
        }
        core.variantName = variant
        core.describeCommands = testClass.describeCommands
        core.sharedDescribeCommands = ScenarioDiscovery.allDescribeCommands()
        core.redactAccountValues = redactAccountValues
        core.hostLoadPacing = runHostLoadPacing
        core.actionCounter = actionCounter
        if runHostLoadPacing != nil {
            // 測れない(サンドボックス等で host_processor_info が失敗)ときは1回言って減速なしで続ける
            let hostCPU = InstantHostCPU(logFailure: { ConsoleOut.err("[fleetest] host load pacing is off: " + $0) })
            core.hostCPUNow = { hostCPU.read() }
        }
        core.stillFrameCapture = stillFramesDir.map { StillFrameCapture(dir: URL(fileURLWithPath: $0)) }
        // 利用者が書けるフォルダ(サンドボックスの中で書けるのはレポートの出力先の下と子の TMPDIR の下)
        core.directoryForLog = TestLogPaths.logDirectory(
            reportDir: URL(fileURLWithPath: reportDir).standardizedFileURL,
            runStartedAt: runStartedAt.flatMap { TestLogSessionLabel.day(ofLabel: $0) != nil ? $0 : nil }
                ?? TestLogSessionLabel.label(Date()),
            className: testClass.className)
        core.directoryForTemp = TestLogPaths.temporaryDirectory(base: TemporaryDirectory.url, scenarioID: scenarioID)
        // 一時フォルダはシナリオの終わりに消す(作っていなければ何もしない)。どの経路で抜けても1回
        defer { if let temp = core.directoryForTemp { try? FileManager.default.removeItem(at: temp) } }

        // 失敗時に「アプリより手前の別 window」を添える(Android のみ。adb を叩くのでここで注入する)
        // 緑で終わった回の「誰も見ていなかったクラッシュ」の警告の材料(iOS Simulator だけ)
        var simulatorCrashWatch: (bundle: String, udid: String, since: Date)?
        // 同じく Android(crash バッファを緑の終わりに1回だけ読む)
        var androidCrashWatch: (package: String, serial: String, since: Date)?
        if runPlatform == "android", let serial {
            core.screenReportedOff = { AndroidPhysicalDevice.reportedAwake(serial: serial) == false }
            let package = appBundleID
            core.foregroundOverlays = { lastLaunched in
                AndroidForegroundWindows.query(package: package, alsoAccepted: lastLaunched, serial: serial)
            }
            // 失敗時に「アプリの process がまだ在るか」も添える(pidof が空 = クラッシュの疑い。
            // 実機 Pixel 4a で実測: #btn_crash_confirm を落としても通常文言は
            // 「別 window が手前」としか言わなかった)
            // crash バッファは時間で絞らないと前の run・前のシナリオの同じアプリのクラッシュまで拾うので、
            // このシナリオの開始以降に絞る(1 プロセス = 1 シナリオなので、ここがシナリオの開始)
            let scenarioStartedAt = Date()
            androidCrashWatch = (package, serial, scenarioStartedAt)
            core.appProcessEvidence = { request in
                // 訊く相手は最後に起こしたアプリでありうる(プロファイルのアプリとは限らない)
                let package = request.bundleID
                guard let raw = AndroidAppProcessEvidenceQuery.query(package: package, serial: serial)
                else { return [] }
                if raw.running {
                    // 1回目だけ「居ない」だった回は失敗の記録に残らないので、ここで書く
                    if let note = raw.probeNote { ConsoleOut.err("[process check] \(package) is running (\(note))") }
                    return []
                }
                // 入っていないアプリは落ちたのではない(前のシナリオの removeApp() 等)= クラッシュの証拠にしない。
                // 生死の照会(appProcessRunning)は「居ない」のまま = 止めたアプリの断りの判定はこれを読む
                if AndroidAppProcessEvidenceQuery.confirmedNotInstalled(package: package, serial: serial) { return [] }
                let evidence = AndroidAppProcessEvidenceQuery.scoped(
                    raw, package: package, serial: serial, since: scenarioStartedAt)
                // crash バッファにこのシナリオ中のクラッシュが見つかった = 構造化した事実として記録
                // (ScenarioRunRecord.appCrash。先頭行だけを summary に持つ)
                if let firstLine = evidence.crashSummary.first, let kind = evidence.crashKind {
                    let crashEvidence: AppCrashEvidence = switch kind {
                    case .javaException: .fatalException
                    case .nativeSignal: .nativeSignal
                    }
                    LastAppCrash.shared.record(AppCrashRecord(evidence: crashEvidence, summary: firstLine))
                }
                return ["process not running" + (evidence.probeNote.map { " (\($0))" } ?? "")]
                    + evidence.crashSummary
            }
            // 起動していないシナリオ(起動前の失敗・afterAll の子)の居ないは当然 = 訊かない(iOS Simulator と同じ門)
            core.appProcessEvidenceRequiresLaunch = true
            core.appProcessRunning = { package in
                AndroidAppProcessEvidenceQuery.query(package: package, serial: serial)?.running
            }
        } else if runPlatform == "ios", !physical, let udid {
            // iOS Simulator も同じ形で添える(XCUITest モードでは、アプリが落ちても XCTest の
            // 「Lost connection to the application」しか出ず、.ips の事実が記録に残らなかった。
            // 実測: E2EY-iOS の選択モード S0020 が AXCoreUtilities の例外で落ちた)。.ips は Mac 側にしか無いので実機は除く
            let bundle = appBundleID
            let scenarioStartedAt = Date()
            simulatorCrashWatch = (bundle, udid, scenarioStartedAt)
            // .ips の無い死を記録するのは inapp-boost モードだけ(in-app ブリッジがアプリの中に居るので、アプリの死がブリッジ不達の
            // 振り直しで消える = 12周目 ilocal F17。xcuitest モードはランナーが別プロセスで、その振り直しの経路を変えていない)
            let recordsProcessGoneInMode = primaryCaptureOmitsSystemUI
            core.appProcessEvidence = { request in
                SimulatorAppProcess.failureEvidence(bundleID: request.bundleID, udid: udid, scenarioStartedAt: scenarioStartedAt,
                                                    recordsProcessGone: recordsProcessGoneInMode && request.mayRecordProcessGone)
            }
            // 起動していないシナリオ(起動前に落ちた・SpringBoard が相手)では、居ないのは当然なので訊かない
            // (生死の確認 最大 5 秒 + .ips の待ち 4 秒を払って「落ちたかも」と誤って言うことになる)
            core.appProcessEvidenceRequiresLaunch = true
            // 前面に無いアプリを「背面」と言う前に、落ちたアプリと分ける(StepExecutor.backgroundedAppRefusal)
            core.appAliveProbe = { bundleID in
                await Task.detached { SimulatorAppProcess.isRunning(udid: udid, bundleID: bundleID) }.value
            }
        }

        // afterAll・tearDownDevice の子はアプリを起こさずに走るので確かめない(inapp-boost かは executor が見る)
        if !afterAllOnly, !deviceTeardownOnly { core.checkForegroundBeforeFirstContact() }

        var debugControl: ScenarioDebugControl?
        if debug {
            let control = ScenarioDebugControl(breakpoints: breakpoint,
                                               pauseOnStart: pauseOnStart)
            core.debugControl = control
            debugControl = control
        }
        var installControl: ScenarioInstallControl?
        if hostInstall {
            let control = ScenarioInstallControl()
            core.installControl = control
            installControl = control
        }
        if debugControl != nil || installControl != nil {
            let (debugControl, installControl) = (debugControl, installControl)
            // stdin の制御コマンドは専用スレッドで読む(DSL スレッドは停止中・RPC 待ちでブロックする)。
            // EOF(ホスト終了)で読み終わり、プロセス終了とともに消える。debug と host-install の
            // 制御コマンドは同じ stdin を共有し、"cmd" の値で振り分ける
            // (installResult は installControl、それ以外は既存の debugControl.apply)
            let reader = Thread {
                while let line = stdinLines.next() {
                    if let installControl, let parsed = ScenarioInstallControl.parse(line: line) {
                        Task { await installControl.resolve(id: parsed.id, ok: parsed.ok, message: parsed.message) }
                    } else {
                        debugControl?.apply(line: line)
                    }
                }
            }
            reader.name = "fleetest-control"
            reader.start()
        }

        // シナリオ本体は専用スレッドで同期実行(協調スレッドプールを塞がない)
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            let thread = Thread {
                body()
                // afterEach の無いクラスの終わりの区切り(ある場合は ftRunAfterEach が先に確かめて義務は空)
                core.renderCollapseCheckpoint("at the end of the scenario")
                core.settleServerStandIns()  // 最後のステップの後に代役が応えた分
                continuation.resume()
            }
            thread.name = "fleetest-dsl"
            thread.stackSize = 4 << 20
            FTRuntime.bootstrap(core: core, dslThread: thread)
            thread.start()
        }
        FTRuntime.tearDown()
        await core.endResponseMeasurement()

        // Unconditional call, but cheap when unused: each leaf driver's rotate(to:) only captures
        // the original orientation on its first call in this scenario, so this is a true no-op
        // (no adb/HTTP round trip) for scenarios that never called rotateTo. Best-effort — a
        // failure here is cleanup, not a scenario assertion, so it doesn't fail the run.
        var orientationRestoreFailure: String?
        var orientationRestoreNotice: ReportNotice?
        let orientationRestoreFacts = LockedValue<[String]>([])
        do {
            if keepOrientation, core.finalRecord.passed, !core.stoppedByUser, core.notApplicableReason == nil {
                try await core.returnToProfileOrientation()
            } else {
                try await OrientationRestoreFacts.$current.withValue(orientationRestoreFacts) { try await core.restoreOrientationIfNeeded() }
            }
        } catch {
            let reason = OrientationRestoreRequests.reason(for: error)
            let message = OrientationRestoreRequests.scenarioEndFailureMessage(reason: reason)
            ConsoleOut.err("⚠️ \(message)")
            orientationRestoreFailure = message
            orientationRestoreNotice = ReportNotice(english: message,
                                                    japanese: ScenarioReportText.orientationRestoreFailed(reason: reason))
        }
        // 開閉も同じ(fold / unfold / hinge を呼んでいなければ往復なし)。戻さないと次のシナリオが開いた画面で始まる
        do {
            try await core.restoreFoldIfNeeded()
        } catch {
            ConsoleOut.err("⚠️ failed to restore the original fold state: \(ErrorText.user(error))")
        }

        // 「否定側でしか使われず一度も解決できなかった #id」「最後まで不成立の ifCanSelect」
        // 「アサーションが1本も無い」を修正提案として残す(いずれも緑のまま腐る経路。DS-10)
        // tearDownDevice の子は片付けなので「アサーションが無い」等の提案を出さない(@Test ではない)
        core.reportStubs()
        if !deviceTeardownOnly {
            core.warnAboutNeverResolvedIDs()
            core.warnAboutMissingAssertions()
            core.warnAboutUnknownIDs()
            core.warnAboutImageOnlyLabels()
        }
        // flushLocatorFingerprints() はここでは呼ばない —— 上の `defer` が関数を抜けるたび
        // (この直後の正常継続でも、どこかで throw しても)必ず1回だけ呼ぶ

        let record = core.finalRecord
        // デバッグの stop で中断した場合は成功扱いにしない(確認まで到達していない)
        let passed = record.passed && !core.stoppedByUser
        // **落ちたときだけ**、Android の画面が途中で消えて(ロックされて)いなかったかを1往復で見て名指しする(実機・エミュレータ共通)。
        // シナリオの前の確認(wakeIfAsleep)は実行中に消えた1本を救えず、その失敗文は
        // 「セレクタが解決できない」としか言わない(実機 Pixel 4a で実測)。緑の run では撃たない。
        // **レポート書き出しより前に判定する** —— stderr(→ errorLogs)には出るが、書き出しが
        // 先だとレポート(.md)には載らない
        var reportNotices: [ReportNotice] = []
        if let orientationRestoreNotice { reportNotices.append(orientationRestoreNotice) }
        if !passed, runPlatform == "android", let serial,
           AndroidPhysicalDevice.screenAwakeAndUnlocked(serial: serial) == false {
            let notice = "\(serial): the screen was off or locked when this scenario failed — steps after"
                + " it went off could not reach the app, and a step reported ok just before it went off may not have"
                + " reached it either (the next scenario wakes it; the tool does not keep the screen on)"
            ConsoleOut.err("⚠️ \(notice)")
            reportNotices.append(ReportNotice(english: notice, japanese: ScenarioReportText.screenOffAtFailure(serial: serial)))
        }
        // **落ちたときだけ**、Android 実機が deep idle(Doze)だったかを1往復で見て名指しする
        // (screenAwakeAndUnlocked と同じ形。deep idle は画面消灯を伴わずに起きることもある —
        // 端末側の判定が先に screen off へ倒れていない限り上と両方が付きうる)。緑の run では撃たない
        if !passed, runPlatform == "android", let serial, AndroidPhysicalness.resolve(serial: serial) != false,
           let idleState = AndroidPhysicalDevice.deepIdleState(serial: serial),
           AndroidPhysicalDevice.isDeepIdle(idleState) {
            let notice = "\(serial): the device was in deep idle (Doze, dumpsys deviceidle get deep ="
                + " \(idleState)) when this scenario failed"
            ConsoleOut.err("⚠️ \(notice)")
            reportNotices.append(ReportNotice(english: notice,
                                              japanese: ScenarioReportText.deepIdleAtFailure(serial: serial, state: idleState)))
        }

        // **このシナリオの間にアプリのクラッシュレポートが出ていたのに、見たステップが無い**(クラッシュの後にステップが
        // 無い・読みを「無い」で済ませる形・起き直したアプリの画面で別の理由の赤になる形)。appCrash は空のままなので、緑でも赤でも読む。
        // 赤にはしない(クラッシュを意図したシナリオがある)・警告だけ。.ips は落ちてから遅れて書かれるので待たない
        // 結果 JSON の `appLossNotices` へも運ぶ(合否は変えない)
        var appLossNotices: [String] = []
        if !deviceTeardownOnly, LastAppCrash.shared.snapshot() == nil, let watch = simulatorCrashWatch,
           let hit = SimulatorCrashReport.findRecent(bundleID: watch.bundle, udid: watch.udid,
                                                     within: Date().timeIntervalSince(watch.since)) {
            let notice = UnobservedAppProcessLoss.crashNotice(passed: passed, detail: hit.path + (hit.reason.map { " (\($0))" } ?? ""))
            ConsoleOut.err("⚠️ \(notice)")
            appLossNotices.append(notice)
            reportNotices.append(ReportNotice(english: notice,
                                              japanese: ScenarioReportText.unobservedAppCrash(passed: passed, path: hit.path, reason: hit.reason)))
        }
        // launchApp() が起こし直す前に居なかった(.ips の残らない終了・jetsam はここでしか見えない)。事実だけ・合否は変えない
        if !deviceTeardownOnly, let command = core.appAbsentBeforeCommand {
            let notice = UnobservedAppProcessLoss.absentBeforeLaunchNotice(bundleID: appBundleID, command: command)
            ConsoleOut.err("⚠️ \(notice)")
            appLossNotices.append(notice)
            reportNotices.append(ReportNotice(english: notice,
                                              japanese: ScenarioReportText.appAbsentBeforeLaunch(bundleID: appBundleID, command: command)))
        }
        // Android: crash バッファの FATAL / Fatal signal をシナリオの開始以降だけ読む(緑・赤とも1回。`AndroidLogcat.recent` は adb を3往復 = devices・date・logcat)。
        // 開始前のクラッシュ(前のシナリオ)を拾わないよう窓は経過秒の切り上げで余裕を足さない = 開始直後 1 秒以内の落ちは拾えないことがある
        if !deviceTeardownOnly, LastAppCrash.shared.snapshot() == nil, let watch = androidCrashWatch,
           let recent = try? AndroidLogcat.recent(
               serial: watch.serial, packageName: nil, crashOnly: true,
               sinceSeconds: max(1, Int(Date().timeIntervalSince(watch.since).rounded(.up))), maxLines: 5000),
           let block = AndroidAppProcessEvidenceQuery.crashBlock(fromCrashLog: recent.lines.joined(separator: "\n"), package: watch.package),
           !block.lines.isEmpty {
            // 要約は塊の全行(Java = FATAL EXCEPTION・Process・例外の行 / ネイティブ = シグナル・原因・pid)。先頭の行だけでは何が落ちたか読めない
            let summary = block.lines.joined(separator: " / ")
            let notice = UnobservedAppProcessLoss.crashNotice(passed: passed, detail: summary)
            ConsoleOut.err("⚠️ \(notice)")
            appLossNotices.append(notice)
            reportNotices.append(ReportNotice(english: notice, japanese: ScenarioReportText.unobservedAppCrash(passed: passed, summary: summary)))
        }
        // Android: 緑で終わった回の終わりに、起こした対象アプリのプロセスが居なければ警告(合否は変えない。pidof 1回・読めなければ黙る)
        if passed, !deviceTeardownOnly, let watch = androidCrashWatch, core.appUnderTestLife == .launched,
           let probe = core.appProcessRunning,
           UnobservedAppProcessLoss.shouldWarn(passed: passed, life: core.appUnderTestLife,
                                               processRunning: await probe(watch.package)) {
            let notice = UnobservedAppProcessLoss.notice(package: watch.package)
            ConsoleOut.err("⚠️ \(notice)")
            appLossNotices.append(notice)
            reportNotices.append(ReportNotice(english: notice,
                                              japanese: ScenarioReportText.unobservedAppProcessLoss(package: watch.package)))
        }
        // 緑・赤どちらでも、このシナリオの間にシミュレータの SpringBoard / InputUI が落ちていたら事実として添える
        // (起き直す間はアプリが背景・キーボードが無い = その間のステップの ✅ は欠けた画面を見ている)。
        // .ips は落ちてから遅れて書かれるので、終わりの直前の落ちは載らないことがある(待たない)
        if !deviceTeardownOnly, let watch = simulatorCrashWatch,
           case let crashes = SimulatorCrashReport.systemCrashes(udid: watch.udid, since: watch.since),
           let notice = SimulatorCrashReport.systemCrashNotice(crashes),
           let japanese = SimulatorCrashReport.systemCrashNoticeJapanese(crashes) {
            ConsoleOut.err("⚠️ \(notice)")
            reportNotices.append(ReportNotice(english: notice, japanese: japanese))
        }
        // アプリの終了・クラッシュを見る上の確かめより後(ここで止めたアプリを「居なくなっていた」と言わない)
        if runPlatform == "ios", !core.physical, let deviceIdentifier {  // 代役は実機では使えない
            core.stopAppByName = {
                try BridgeClient.stopOnSimulator(bundleID: $0, target: deviceIdentifier, purpose: "after a scenario that used stub / fake")
            }
        }
        await core.endServerStandIns(keepsApp: testClass.placement == .inOrder)
        let reportURL = try? ScenarioReportWriter.write(
            record: record, to: URL(fileURLWithPath: reportDir), notices: reportNotices,
            notApplicableReason: passed ? core.notApplicableReason : nil, variant: variant,
            startedAt: scenarioStartedAt,
            context: ReportRunContext(
                profile: profileName,
                // モードは iOS だけ(Android に選択肢は無い)。省略は xcuitest(--mode の既定)
                mode: runPlatform == "ios" ? (mode ?? IOSMode.xcuitest) : nil,
                displaySettings: displayReportEnglish.flatMap { english in
                    displayReportJapanese.map { ReportNotice(english: english, japanese: $0) }
                }),
            stubUsage: core.stubUsage)
        var finished = ScenarioEvent(kind: "scenarioFinished")
        finished.scenario = scenarioID
        finished.passed = passed
        // 失敗していない対象外の宣言だけ運ぶ(失敗したシナリオに「対象外」を重ねない)
        finished.notApplicableReason = passed ? core.notApplicableReason : nil
        finished.reportPath = reportURL?.path
        // FM 実測を親へ運ぶ(→ ScenarioRecordBuilder → 結果 JSON の fm)。run 全体で合算すると
        // 「FM 直列化による実行時間の下限」が出る。ANE 負荷率では測れない(FMHealth の doc 参照)
        finished.fm = FMHealth.usage()
        // このプロセス(1 シナリオ)で検出したアプリのクラッシュ証跡(LastAppCrash。iOS の
        // crashAnnotated 経路 / Android の appProcessEvidence 経路が見つけたときだけ非 nil)
        finished.appCrash = LastAppCrash.shared.snapshot()
        // 最後のステップの後の端数(afterEach・片付け・向きの復元など)
        let remainingActions = actionCounter.take()
        if remainingActions > 0 { finished.actions = remainingActions }
        finished.stubUsage = core.stubUsage
        finished.orientationRestoreFailure = orientationRestoreFailure
        if !orientationRestoreFacts.value.isEmpty { finished.orientationRestoreFacts = orientationRestoreFacts.value }
        if !appLossNotices.isEmpty { finished.appLossNotices = appLossNotices }
        // ロックの待ちで止まっていた時間(結果 JSON の `lockWaitMs`)。待たなかったシナリオは載せない
        if core.runLocks.totalWaitedMs > 0 { finished.lockWaitMs = core.runLocks.totalWaitedMs }
        emit(finished)

        // FM 失敗は各呼び出し箇所が nil を返して素通りさせる契約のため、結果からは見えない。
        // stdout は NDJSON 契約なので診断は stderr へ出す(api host-metrics と同じ方針)。
        // **失敗時だけ**にすること: 子の stderr は ScenarioHost が1行ずつ "⚠️ " 付きの log
        // イベントへ変換し、ScenarioRecordBuilder がそれを errorLogs(上限5件)へ入れる。
        // 情報行を出すと、インフラ失敗の原因を残すための errorLogs が押し出されて潰れる(実害あり)。
        // FM のコスト(回数・レイテンシ)は結果 JSON の fm とモニターの FM グラフで見る。
        if let warning = FMHealth.warningText() {
            ConsoleOut.err(warning)
        }

        if !passed {
            throw ExitCode(1)
        }
    }
}

// MARK: - FM 遅延初期化デリゲート

/// FoundationModels のロードはシナリオ実行より重いことがあるため、
/// screenLooksLike / occlusion-guard が実際に必要になった初回にのみ FMReplayDelegate を作る
final class LazyFMDelegate: ReplayDelegate {
    var acceptsImages: Bool { FMVisionSupport.isSupported }
    private var underlying: ReplayDelegate?
    private var checked = false

    private func resolve() -> ReplayDelegate? {
        if !checked {
            checked = true
            if FMDoctor.check().available {
                underlying = FMReplayDelegate()
            }
        }
        return underlying
    }

    func verifyScreen(expected: String, screenshotPNG: Data) async -> (pass: Bool, reason: String)? {
        await resolve()?.verifyScreen(expected: expected, screenshotPNG: screenshotPNG)
    }

    // occlusion-guard(exist の既定)の FM 照合。転送しないと ReplayDelegate 既定実装(nil)に落ち、
    // 実行時にガードが黙って素通りする(=機能が無効化される)ため必須。
    func verifyElementVisible(expectedText: String, frame: FTRect, screen: FTRect,
                              screenshotPNG: Data) async
        -> (visible: Bool, state: String, reason: String, observedText: String)? {
        await resolve()?.verifyElementVisible(expectedText: expectedText, frame: frame,
                                              screen: screen, screenshotPNG: screenshotPNG)
    }
}

// MARK: - dry-run と run フックの子のドライバ(呼ばれない前提。万一呼ばれたら明示エラー)

/// `unavailableMessage` は呼ばれたときの失敗の文言。run フックの子は「<フック>() cannot use the device」を渡す
/// (コマンドの入口の断り = `refuseDeviceCommandInRunHook` を通らない経路の砦。dry-run の文言が出ると利用者が原因を誤る)
struct NullDriver: AppDriver {
    var unavailableMessage = "the driver is unavailable during a dry-run"

    struct Unavailable: Error, LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }
    private var unavailable: Unavailable { Unavailable(message: unavailableMessage) }

    func status() async throws -> StatusResponse {
        StatusResponse(ready: true, device: "dry-run", osVersion: "-", sessionBundleID: nil)
    }
    func install(packagePath: String) async throws -> String? { throw unavailable }
    func uninstall(bundleID: String) async throws { throw unavailable }
    func launch(bundleID: String) async throws { throw unavailable }
    func snapshot() async throws -> SnapshotResponse { throw unavailable }
    func tap(ref: Int) async throws { throw unavailable }
    func tap(x: Double, y: Double) async throws { throw unavailable }
    func type(ref: Int?, text: String) async throws { throw unavailable }
    func swipe(_ direction: FTSwipeDirection) async throws { throw unavailable }
    func press(ref: Int, duration: Double) async throws { throw unavailable }
    func screenshot() async throws -> Data { throw unavailable }
    func terminate() async throws { throw unavailable }
    func isAppForeground(bundleID: String) async throws -> Bool { throw unavailable }
    func foregroundAppID() async -> Probe<String> { .failed(unavailableMessage) }
}

// (人間向けログ整形は FTCore.ScenarioLogFormatter を使用 — MCP 応答と共通)
