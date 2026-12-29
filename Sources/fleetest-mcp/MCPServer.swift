// fleetest の MCP サーバ(stdio / JSON-RPC 2.0、依存ゼロの自前実装)。
// Claude Code などの MCP クライアントに、シミュレータ/エミュレータの操作と
// フロー実行をツールとして公開する。
//
// 役割分担の思想:
// - エージェント(クライアント側)が「知能」: 探索・判断・テスト作成
// - このサーバと Flow DSL が「決定性」: 操作・再生・検証
// explore 相当はツールとして提供しない — スナップショットと操作プリミティブがあれば
// クライアントのエージェント自身が探索できるため。

import Foundation
import FTFoundationModels
import FTAndroid
import FTBridgeClient
import FTCore

@main
struct FleetestMCP {
    static func main() async {
        LedgerWriteRole.enableForProduction()
        ParentDeathWatch.armOnLaunchingParent()
        _ = MCPResultsRequest.packExecutableKey  // 起動時の実行ファイルで鍵を決める(宣言の doc)
        let server = MCPServer()
        await server.run()
    }
}

final class MCPServer {

    /// sessionKey ごとの記憶の唯一の保存先(欄の意味は DeviceSession.swift)。下の窓はここを見るだけ
    var sessions: [String: DeviceSession] = [:]
    var drivers: SessionMap<AppDriver> { SessionMap(server: self, path: \.driver) }
    var bridges: SessionMap<String> { SessionMap(server: self, path: \.bridge) }
    var lastSnapshots: SessionMap<SnapshotResponse> { SessionMap(server: self, path: \.lastSnapshot) }
    var refGenerations: SessionMap<[(base: Int, snapshot: SnapshotResponse, actionCount: Int, followsOwnAction: Bool, delivered: Bool)]> { SessionMap(server: self, path: \.refGenerations) }
    var sessionActionCounts: SessionMap<Int> { SessionMap(server: self, path: \.sessionActionCount) }
    var lastActionCallIDs: SessionMap<Int> { SessionMap(server: self, path: \.lastActionCallID) }
    var pendingTypeKeyboardChecks: SessionMap<PendingTypeKeyboardCheck> { SessionMap(server: self, path: \.pendingTypeKeyboardCheck) }
    /// いま処理中のツール呼び出しの番号(0 = 呼び出しの外)。TaskLocal なので、並行する呼び出しが互いの番号を見ない
    @TaskLocal static var currentCallID = 0
    /// いま処理中のツール名(空 = 呼び出しの外)。共有の文言がそのツールの引数だけを案内するのに使う(`toolDeclares`)
    @TaskLocal static var currentTool = ""
    var nextCallID = 1
    /// ft_results の完了 run の解読結果(サーバの寿命のあいだ持つ。RunRecordMemo.swift)
    let resultsMemo = RunRecordMemo()
    var lastTapTargets: SessionMap<ElementInfo> { SessionMap(server: self, path: \.lastTapTarget) }
    var focusedBeforeLastTaps: SessionMap<ElementInfo> { SessionMap(server: self, path: \.focusedBeforeLastTap) }
    var treesBeforeLastTap: SessionMap<[ElementInfo]> { SessionMap(server: self, path: \.treeBeforeLastTap) }
    var knownScreens: SessionMap<FTRect> { SessionMap(server: self, path: \.knownScreen) }
    var uiFrameworkHints: SessionMap<UIFrameworkHint> { SessionMap(server: self, path: \.uiFrameworkHint) }
    var profileExecutions: SessionMap<ProfileExecutionDefaults> { SessionMap(server: self, path: \.profileExecution) }
    /// profile で作ったセッションの設定を覚える。**以後の宛先を省いた呼び出しは、記憶した port / serial の直接の鍵で来る**
    /// (`foldInRememberedDevice` が profile を引数に足さずに port / serial を足す)ので、同じ設定をその鍵にも置く
    /// (置かないと、最初の1回だけ profile を渡す普通の使い方で2回目以降が既定値に戻る)
    func rememberProfileExecution(_ settings: ProfileExecutionDefaults, profileKey: String,
                                  iosPort: UInt16?, androidSerial: String?) {
        profileExecutions[profileKey] = settings
        if let iosPort {
            profileExecutions[Self.driverCacheKey(platform: "ios", port: Int(iosPort), serial: nil)] = settings
        }
        if let androidSerial {
            profileExecutions[Self.driverCacheKey(platform: "android", port: nil, serial: androidSerial)] = settings
        }
    }

    /// このセッションの executor に渡す設定(profile で作ったセッションはそのプロファイルの値・それ以外は既定)
    func executionDefaults(_ args: [String: Any]) -> ProfileExecutionDefaults {
        profileExecutions[Self.sessionKey(args)] ?? ProfileExecutionDefaults()
    }
    /// セレクタ解決・覆いの判定に渡す実効の容器推定(殺しスイッチの環境変数 AND プロファイル。
    /// StepExecutor の入口の合成と同じ = 同じ画面で MCP と DSL の判断を割らない)
    func containerInferenceEnabled(_ args: [String: Any]) -> Bool {
        ContainerGeometry.containerInferenceEnabled && executionDefaults(args).containerInference
    }
    /// `bundleID` のアプリについて覚えている判定(別のアプリの判定は返さない)
    func uiFrameworkHint(_ key: String, bundleID: String) -> AppUIFramework? {
        uiFrameworkHints[key].flatMap { $0.bundleID == bundleID ? $0.framework : nil }
    }
    /// Android のアプリの UI フレームワーク(パッケージ名・ft_install したパッケージのパス → 答え)。DSL(ScenarioRunnerMain)と同じ
    /// 静的な答え(Android のブリッジは申告しない)。差し替え口はテスト用
    var androidUIFrameworkLookup: (String, String?) -> AppUIFramework? = { bundleID, appPath in
        AppUIFrameworkQuery.staticAnswer(for: .init(platform: "android", bundleID: bundleID, appPath: appPath,
                                                    udid: nil, physical: false)).framework
    }
    var udids: SessionMap<String?> { SessionMap(server: self, path: \.udid) }
    var launchedBundleIDs: SessionMap<String> { SessionMap(server: self, path: \.launchedBundleID) }
    var launchTimestamps: SessionMap<Date> { SessionMap(server: self, path: \.launchTimestamp) }
    var toolStoppedBundleIDs: SessionMap<String> { SessionMap(server: self, path: \.toolStoppedBundleID) }
    var installedPackagePaths: SessionMap<String> { SessionMap(server: self, path: \.installedPackagePath) }
    var lastScreenshots: SessionMap<StaleFrameDetector.Record> { SessionMap(server: self, path: \.lastScreenshot) }
    var rememberedSnapshotFilters: SessionMap<[String: Bool]> { SessionMap(server: self, path: \.rememberedSnapshotFilters) }
    var announcedInheritedFilters: SessionMap<Set<String>> { SessionMap(server: self, path: \.announcedInheritedFilters) }
    var sheetRescueFutile: SessionMap<Set<String>> { SessionMap(server: self, path: \.sheetRescueFutile) }
    var pendingWarnings: SessionMap<[String]> { SessionMap(server: self, path: \.pendingWarnings) }
    var lastScreenProbe: SessionMap<(fingerprint: Int, warning: String)> { SessionMap(server: self, path: \.lastScreenProbe) }
    var semanticsOrderUnavailableApps: SessionMap<String> { SessionMap(server: self, path: \.semanticsOrderUnavailableApp) }
    var connections: SessionMap<String> { SessionMap(server: self, path: \.connection) }
    var connectedPorts: SessionMap<UInt16> { SessionMap(server: self, path: \.connectedPort) }
    var connectedAndroidSerials: SessionMap<String> { SessionMap(server: self, path: \.connectedAndroidSerial) }
    var versionSkew: SessionMap<String> { SessionMap(server: self, path: \.versionSkew) }
    var uiFrameworkUnknownPending: SessionFlags { SessionFlags(server: self, path: \.uiFrameworkUnknownPending) }
    var launchBaselineStale: SessionFlags { SessionFlags(server: self, path: \.launchBaselineStale) }
    var systemAlertProbePending: SessionFlags { SessionFlags(server: self, path: \.systemAlertProbePending) }
    var alertProbedAtActionCounts: SessionMap<Int> { SessionMap(server: self, path: \.alertProbedAtActionCount) }
    var backgroundedByNavigate: SessionFlags { SessionFlags(server: self, path: \.backgroundedByNavigate) }
    var switcherOpenedByNavigate: SessionFlags { SessionFlags(server: self, path: \.switcherOpenedByNavigate) }
    var webPageCeilingLatched: SessionFlags { SessionFlags(server: self, path: \.webPageCeilingLatched) }
    var preparedPhysicalAndroid: SessionFlags { SessionFlags(server: self, path: \.preparedPhysicalAndroid) }
    var bridgeRecoveryFailed: SessionFlags { SessionFlags(server: self, path: \.bridgeRecoveryFailed) }
    var installedAppFreshnessChecked: SessionFlags { SessionFlags(server: self, path: \.installedAppFreshnessChecked) }
    var loadingRefNoteShown: SessionFlags { SessionFlags(server: self, path: \.loadingRefNoteShown) }
    var lastRepeatedNotes: SessionMap<[String: String]> { SessionMap(server: self, path: \.lastRepeatedNotes) }

    /// ft_start_run が起こした run の台帳(MCPServer+RunJobs.swift)。stored property なのでここに置く
    let runJobs = MCPRunJobRegistry()
    /// 探索中の操作列(ft_draft_scenario の材料。InteractionLog 参照)
    var interactions = InteractionLog()
    /// ft_draft_scenario `source: "live"` の操作記録の置き場の差し替え(テスト用。nil = `<ScenarioHost.packageRoot()>/.fleetest/live-oplog`)
    var liveOperationLogDirectoryOverride: URL?
    /// 次の新しい世代に割り当てる base。**セッションに1つ**(sessionKey ごとではない)・**単調増加のみ**。
    ///
    /// **機ごとに持ってはいけない**(実機で踏んだ): sessionKey ごとに 0 から始めると
    /// **2台を触ったセッションで ref 番号が両機で衝突する**。実測(E2EAppCMP・iOS 2台)——
    /// 機A の ref 10 は `#row_30`、機B の ref 10 は `#btn_item_1` で、機A の木を見て採った
    /// `ft_tap ref: 10` を `port:` だけ機B にして撃つと、**警告も拒否も無く成功して**
    /// 機B の `#btn_item_1` を叩き、状態が `result=item3` → `result=item1` に変わった。
    /// どちらも button なので**もっともらしく成功する**のが最悪の形。
    /// セッション全体で単調増加にすれば、他機の ref は世代のどこにも無いので
    /// `RefGuard` が `.gone` で断る(番号が衝突しない = 黙って別物に当たれない)。
    /// **`forgetDeviceState` はこれを消さない** —— 捨てた番号を再配布しないため
    var nextRefBase = 0
    /// 保持する世代数の上限。**5**: 「1つ前の木」だけを見る設計より十分に厚いが、
    /// 無制限にするとセッションが長引くほど探索コストと保持量が線形に増える
    static let maxRefGenerations = 5
    /// デバイスの印(`MCPDeviceLease`)と run の lease を読む場所(run と同じ `RepoRoot/.fleetest`)。
    /// nil = 印を置かない。**差し替えドライバ(テスト)では既定 nil** —— 既定のままだと偽のデバイスの印を本物の
    /// `.fleetest/` へ書き散らす(実際に `mcp-emulator-5554.lease` が残った)。テストは一時フォルダを渡す
    var deviceLeaseStateDir: URL?
    /// ft_run_scenario が印を置いたデバイス。あの経路はセッションの記憶(udids 等)に何も残さないので、
    /// 宛先を省いた ft_release_device はここから鍵を引く
    var scenarioLeaseKeys: [String: ScenarioLease] = [:]
    struct ScenarioLease {
        let platform: String
        /// 台を選んだ実行プロファイル(直指定・自動解決なら nil)と、そのプロジェクト(同じ名前のプロファイルを見分ける)
        let profile: String?
        let project: String
    }
    /// **セッション(プロセス)を通じて1度だけ**満額で説明した注記の鍵。以後は短縮形にする
    /// (`once` 参照)。sessionKey を跨いで共有する — 説明の中身は接続先に依らず同じ文なので、
    /// 機ごとに割ると同じ長文が機の数だけ繰り返される
    var explainedNotes: Set<String> = []
    /// `once` 系の鍵の名前空間(= いま処理中の呼び出しの sessionKey。宛先を取らないツールは空)。**1つのサーバを複数の
    /// エージェントが別のデバイスで共有する**と、プロセス全体で1回の短縮形が「初出の注記を見よ」と言うのに、その読み手は
    /// 初出を見ていない(計測で2人とも指摘)。デバイスごとに数える
    /// 呼び出しごとに持つ(別のデバイスの呼び出しが同時に走る)。呼び出しの外では最後に決まった値
    var noteScope: String {
        get { noteScopes[Self.currentCallID] ?? lastNoteScope }
        set {
            if Self.currentCallID != 0 { noteScopes[Self.currentCallID] = newValue }
            lastNoteScope = newValue
        }
    }
    /// 呼び出しの番号 → `noteScope`(`call` の終わりに消す)
    var noteScopes: [Int: String] = [:]
    private var lastNoteScope = ""
    /// 応答の書き出し口。**stdout は JSON-RPC 専用**(診断を混ぜるとクライアントのパースが壊れる)
    let write: (Data) -> Void
    /// stdio のメインループ(`run`)の中だけ true = 要求と応答を `.fleetest/mcp-rpc.log` に残す(テストは本物の台帳へ書かない)
    var rpcTraceEnabled = false
    /// ドライバ生成の差し替え口。nil = 実デバイスを解決する(既定)
    let makeDriver: ((_ args: [String: Any]) async throws -> AppDriver)?
    /// ft_batch が SpringBoard を読むドライバ(`systemUIFallbackDriver`)のテスト用の差し替え。production は nil のまま
    var systemUIDriverForTesting: AppDriver?
    /// 接続断の診断が読む事実の差し替え口(テスト用)。nil = 実運用(`ConnectionFacts.live`)。
    /// 非 nil のときだけ、`makeDriver` があっても `connectionLostHint` が働く(`makeDriver` の意味は変えない)
    var connectionFacts: ConnectionFacts?
    /// スナップショットの `#id` を台帳へ落とす口。**テストは必ず差し替える**
    /// (既定は実プロジェクトの `.fleetest/` へ書くので、テストが利用者の資産を汚す)
    let recordSnapshot: (_ snapshot: SnapshotResponse, _ platform: String,
                                 _ args: [String: Any]) -> Void

    /// 差し替えドライバの経路でも版ズレのゲートを通すか(テスト用。既定 off。
    /// 実運用の経路は常に通る。理由は driver(_:) のコメント)
    let checksVersionOnInjectedDriver: Bool

    /// snapshotAfter の settle-lite が挟む待ち(秒)。**テストは 0 にする**
    /// (snapshotAfterBody 参照。既定 0.4 は実測に基づく調整値ではなく、1回だけの短い猶予)
    var settleWaitSeconds: Double = 0.4

    /// waitForChange の「変わった後の落ち着きの確認」だけの猶予(秒)。nil = `settleWaitSeconds`(既定)。
    /// 起動時に `FT_MCP_CHANGE_SETTLE_GRACE` から読む(DR-339。速さと引き換えに途中の木を「安定」と返す回が増える =
    /// 0.4→0.2 で地図 iOS 5→13%。実測は DR-339 の割り切り)
    var changeSettleGraceSeconds: Double? = MCPServer.changeSettleGrace(
        fromEnvironment: ProcessInfo.processInfo.environment["FT_MCP_CHANGE_SETTLE_GRACE"]).value

    /// waitForChange の落ち着きの確認の待ち方(DR-341 の A/B 計測用の切り替え。起動時に `FT_MCP_CHANGE_SETTLE_MODE` から読む)。
    /// `.quiet` = Android ではブリッジの a11y 静穏待ち(`POST /quiet`)→ 即読み直し(既定)/ `.grace` = どこでも固定の猶予(従来)。iOS は常に固定の猶予
    enum ChangeSettleMode: Equatable { case quiet, grace }
    var changeSettleMode: ChangeSettleMode = MCPServer.changeSettleMode(
        fromEnvironment: ProcessInfo.processInfo.environment["FT_MCP_CHANGE_SETTLE_MODE"]).value

    /// 未設定・空 = quiet / `grace` = grace / それ以外は無視して名乗る(既定のまま)
    static func changeSettleMode(fromEnvironment raw: String?) -> (value: ChangeSettleMode, warning: String?) {
        guard let raw else { return (.quiet, nil) }
        let trimmed = raw.trimmingCharacters(in: .whitespaces)
        if trimmed.isEmpty { return (.quiet, nil) }
        if trimmed == "grace" { return (.grace, nil) }
        return (.quiet, "FT_MCP_CHANGE_SETTLE_MODE: ignored \"\(raw)\" — give \"grace\" or leave it unset;"
            + " waitForChange keeps the default mode")
    }

    /// 受け付けるのは 0〜0.4 秒(既定 0.4 より長くは縮める目的に合わない)。それ以外・読めない値は無視して名乗る
    static func changeSettleGrace(fromEnvironment raw: String?) -> (value: Double?, warning: String?) {
        guard let raw else { return (nil, nil) }
        let trimmed = raw.trimmingCharacters(in: .whitespaces)
        guard let seconds = Double(trimmed), seconds.isFinite, (0...0.4).contains(seconds) else {
            return (nil, "FT_MCP_CHANGE_SETTLE_GRACE: ignored \"\(raw)\" — give seconds from 0 to 0.4;"
                + " waitForChange keeps the default grace")
        }
        return (seconds, nil)
    }

    /// ft_rotate の整定ポーリングの締め切り(秒)。**テストは 0 にする** —— cap
    /// (rotationSettleDeadlineSeconds ÷ pollInterval)が0本になり、
    /// 一度も整定しないフェイクドライバでもすぐに「未整定」の注記へ落ちる。
    /// 既定は `FTCore.RotationSettle.deadlineSeconds`(ブリッジ側 POST /rotate の整定予算と同じ)——
    /// 変化待ちの `changeSettleRereads`(3)×`settleWaitSeconds`(0.4s)=1.2秒を流用すると、
    /// 実機 iPhone ではレイアウトが収まる前に予算が尽きる(別の文脈の定数を流用しない)
    var rotationSettleDeadlineSeconds: Double = RotationSettle.deadlineSeconds

    /// Android のアプリのプロセスが居るか(package, serial)。nil = 判定できない。executor の `appProcessRunning` の実体
    /// (`wireAppGoneGuard`)。同期の adb を撃つのでテストは差し替える
    var androidPackageRunning: @Sendable (_ package: String, _ serial: String?) -> Bool? = { package, serial in
        AndroidAppProcessEvidenceQuery.query(package: package, serial: serial)?.running
    }

    /// Android の画面が点いていてロックも外れているか(serial。nil = 読めない)。`lockedFact` が撃つ同期の adb(テストは差し替える)
    var androidScreenCheck: @Sendable (_ serial: String) -> Bool? = { AndroidPhysicalDevice.screenAwakeAndUnlocked(serial: $0) }

    /// Android の前面の窓の申告(package, alsoAccepted, serial)。一致なしの断りがアプリ自身のダイアログを名指す材料
    /// (`ownDialogMissMessage`)。同期の adb を撃つので呼び手は協調プールの外で呼ぶ・テストは差し替える
    var androidForegroundWindowLines: @Sendable (_ package: String, _ alsoAccepted: String?, _ serial: String) -> [String] = {
        AndroidForegroundWindows.query(package: $0, alsoAccepted: $1, serial: $2)
    }

    /// ft_terminate が宛先を「シミュレータ」と決める口と、シミュレータでアプリを止める口(テストで差し替える。
    /// ランナーの 409 の後に simctl で止める経路は実物では起こしにくく、ここを差し替えないと単体で通せない)。
    /// どちらも同期の simctl を撃つので、呼び手は協調スレッドプールの外で呼ぶ(mcp.md)
    var isSimulatorUDID: @Sendable (String) -> Bool = { udid in
        ((try? SimulatorCatalog.devices()) ?? []).contains(where: { $0.udid == udid && !$0.physical })
    }
    var stopAppOnSimulator: @Sendable (_ bundleID: String, _ udid: String) throws -> Void = { bundleID, udid in
        try BridgeClient.stopOnSimulator(bundleID: bundleID, target: udid, purpose: "on the simulator")
    }


    init(write: @escaping (Data) -> Void = { ConsoleOut.out($0) },
         makeDriver: ((_ args: [String: Any]) async throws -> AppDriver)? = nil,
         recordSnapshot: ((_ snapshot: SnapshotResponse, _ platform: String,
                           _ args: [String: Any]) -> Void)? = nil,
         checksVersionOnInjectedDriver: Bool = false) {
        self.write = write
        self.makeDriver = makeDriver
        self.recordSnapshot = recordSnapshot ?? MCPServer.recordSelectors
        self.checksVersionOnInjectedDriver = checksVersionOnInjectedDriver
        self.deviceLeaseStateDir = makeDriver == nil
            ? (try? RepoRoot.find())?.appendingPathComponent(".fleetest") : nil
    }

    // MARK: - メインループ(stdio: 改行区切り JSON-RPC)

    func run() async {
        // **黙らせた注記は起動時に名乗る**(A/B の陽性対照)。差が出なかったときに
        // 「変更が無効だった」と「実験が無効だった」を区別できないと、Scripts/mcp-bench.sh の
        // 結論は毎回どちらとも取れる。綴り違いの鍵は落ちていないので必ず名指しする
        if !NoteCatalog.disabled.isEmpty {
            Self.logStderr("FT_MCP_NOTES_OFF: silencing "
                + NoteCatalog.disabled.sorted().joined(separator: ", "))
        }
        let unknownNoteKeys = NoteCatalog.unknownDisabledKeys()
        if !unknownNoteKeys.isEmpty {
            Self.logStderr("FT_MCP_NOTES_OFF: NOT a note key (ignored): "
                + unknownNoteKeys.joined(separator: ", "))
        }
        // 落ち着きの確認の猶予を縮めた起動も名乗る(A/B の陽性対照。DR-339)
        let grace = Self.changeSettleGrace(fromEnvironment: ProcessInfo.processInfo.environment["FT_MCP_CHANGE_SETTLE_GRACE"])
        if let warning = grace.warning { Self.logStderr(warning) }
        if let seconds = grace.value {
            Self.logStderr("FT_MCP_CHANGE_SETTLE_GRACE: waitForChange re-reads after \(seconds)s"
                + " (default \(settleWaitSeconds)s) — a tree still moving is more often reported as settled")
        }
        // 落ち着きの確認を固定の猶予へ戻した起動も名乗る(A/B の陽性対照。DR-341)
        let settleMode = Self.changeSettleMode(fromEnvironment: ProcessInfo.processInfo.environment["FT_MCP_CHANGE_SETTLE_MODE"])
        if let warning = settleMode.warning { Self.logStderr(warning) }
        if settleMode.value == .grace {
            Self.logStderr("FT_MCP_CHANGE_SETTLE_MODE: waitForChange confirms the settle with the fixed grace on Android too")
        }
        // 明細だけ畳む指定も同じ規律で名乗る(A/B の陽性対照。NoteCatalog.brief の宣言参照)
        if !NoteCatalog.brief.isEmpty {
            Self.logStderr("FT_MCP_NOTES_BRIEF: folding the per-element detail of "
                + NoteCatalog.brief.sorted().joined(separator: ", "))
        }
        let unknownBriefKeys = NoteCatalog.unknownDisabledKeys(NoteCatalog.brief)
        if !unknownBriefKeys.isEmpty {
            Self.logStderr("FT_MCP_NOTES_BRIEF: NOT a note key (ignored): "
                + unknownBriefKeys.joined(separator: ", "))
        }
        let concurrent = Self.concurrentDevicesEnabled(
            fromEnvironment: ProcessInfo.processInfo.environment[Self.concurrentDevicesEnvironmentKey])
        if !concurrent {
            Self.logStderr("\(Self.concurrentDevicesEnvironmentKey)=0: calls to different devices are handled one at a time")
        }
        rpcTraceEnabled = true
        guard let requests = Self.detachRequestStream(fd: STDIN_FILENO) else {
            Self.logStderr("could not take over stdin for requests — exiting")
            return
        }
        await serve(requests, concurrent: concurrent)
        // stdin EOF = セッションの終わり。デバイスの印を残すと、使っていないデバイスを run が避け続ける
        if let deviceLeaseStateDir {
            MCPDeviceLease.removeAll(stateDir: deviceLeaseStateDir, pid: ProcessInfo.processInfo.processIdentifier)
        }
    }

    /// **要求の流れを fd 0 から引き剥がし、fd 0 には /dev/null を据える**(戻り値は要求を読む流れ)。
    /// 起動する子プロセス(`adb shell` 等)は既定で fd 0 を受け継ぐので、そのままだと**次の要求の行を子が読んで消す**
    /// (実測: iOS と Android の ft_launch が 66ms 差で届き、サーバは id=4 の次に id=6 を受け取った = id=5 が消え、
    /// その呼び出しは永久に返らなかった。子を起こす経路を1本ずつ塞ぐのでは漏れるので、受け継がれる側を断つ)
    static func detachRequestStream(fd: Int32) -> UnsafeMutablePointer<FILE>? {
        let requestFD = dup(fd)
        guard requestFD >= 0 else { return nil }
        let devNull = open("/dev/null", O_RDONLY)
        guard devNull >= 0, dup2(devNull, fd) >= 0 else { close(requestFD); return nil }
        close(devNull)
        return fdopen(requestFD, "r")
    }

    /// 改行区切りの1行(改行は落とす)。EOF なら nil
    static func readRequestLine(_ stream: UnsafeMutablePointer<FILE>) -> String? {
        var buffer: UnsafeMutablePointer<CChar>?
        var capacity = 0
        defer { free(buffer) }
        guard getline(&buffer, &capacity, stream) >= 0, let buffer else { return nil }
        var line = String(cString: buffer)
        if line.hasSuffix("\n") { line.removeLast() }
        return line
    }

    /// 1行を JSON-RPC メッセージとして解釈する。空行・非 JSON・JSON オブジェクトでないものは nil
    static func parseMessage(_ line: String) -> [String: Any]? {
        guard !line.isEmpty, let data = line.data(using: .utf8) else { return nil }
        return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
    }

    /// `parseMessage` が読めなかった行への JSON-RPC のエラー。空行(空白だけを含む)は nil = 答えない。
    /// JSON として読めないなら -32700、読めるがオブジェクトでない(配列・数値)なら -32600
    static func unreadableLineError(_ line: String) -> [String: Any]? {
        guard !line.trimmingCharacters(in: .whitespaces).isEmpty else { return nil }
        if let data = line.data(using: .utf8),
           (try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed])) != nil {
            return ["code": -32600, "message": "invalid request: a message must be a JSON object"]
        }
        return ["code": -32700, "message": "parse error: the line is not valid JSON"]
    }

    func handle(_ message: [String: Any]) async {
        let method = message["method"] as? String ?? ""
        let id = message["id"]

        // id なしは notification(initialized 等)— 応答しない
        guard id != nil else { return }
        // **`"id": null` は notification ではなく無効要求**(JSON-RPC 2.0 / MCP は id に null を許さない)。
        // 実行してから null 宛てに result を返すと、どの要求の答えかクライアントが突き合わせられない
        if id is NSNull {
            reply(id: nil, error: ["code": -32600, "message": "invalid request: id must not be null"])
            return
        }

        switch method {
        case "initialize":
            let version = Self.negotiatedProtocolVersion(
                requested: (message["params"] as? [String: Any])?["protocolVersion"] as? String)
            negotiatedProtocolVersion = version
            reply(id: id, result: [
                "protocolVersion": version,
                "capabilities": ["tools": [String: Any]()],
                "serverInfo": ["name": "fleetest", "version": "0.1.0"],
                "instructions": Self.serverInstructions,
            ])
        case "ping":
            reply(id: id, result: [String: Any]())
        case "tools/list":
            reply(id: id, result: ["tools": Self.toolDefinitions])
        case "tools/call":
            let params = message["params"] as? [String: Any] ?? [:]
            let name = params["name"] as? String ?? ""
            // **オブジェクトでない arguments は `[:]` に畳まない**(必須の引数を持たないツールが、記憶している端末へ既定値で撃たれる)
            if let refusal = Self.nonObjectArgumentsRefusal(params["arguments"]) {
                reply(id: id, result: Self.toolCallResult(.failure(MCPError(refusal)), emitStructured: emitsStructuredContent))
                return
            }
            let args = params["arguments"] as? [String: Any] ?? [:]
            do {
                reply(id: id, result: Self.toolCallResult(.success(try await call(tool: name, args: args)),
                                                          emitStructured: emitsStructuredContent))
            } catch {
                reply(id: id, result: Self.toolCallResult(.failure(error), emitStructured: emitsStructuredContent))
            }
        default:
            reply(id: id, error: ["code": -32601, "message": "method not found: \(method)"])
        }
    }

    /// `arguments` が省略・null・オブジェクトのどれでもないときの断り文(それ以外は nil)。同じ id で isError の result を返す
    static func nonObjectArgumentsRefusal(_ raw: Any?) -> String? {
        guard let raw, !(raw is NSNull), !(raw is [String: Any]) else { return nil }
        return "arguments must be a JSON object (got \(describeArgumentValue(raw))) — nothing was run."
            + " Pass the tool's arguments as {\"name\": value, …}, or omit arguments for a tool that takes none."
    }

    /// tools/call の result。**失敗は RPC の error ではなく isError:true の result**(MCP 仕様)。
    /// `MCPToolFailure` は呼び手が組んだ中身(証跡の画像を含む)をそのまま返す。
    /// それ以外の失敗は文1本: FTCore 由来の文には CLI のフラグ(`--project`)が書いてあるので、
    /// MCP の読み手が渡せる同名の**引数**へここで一度だけ言い換える(MCPMessageText)
    static func toolCallResult(_ outcome: Result<[[String: Any]], Error>,
                               emitStructured: Bool = false) -> [String: Any] {
        var result: [String: Any]
        switch outcome {
        case .success(let content):
            result = ["content": content, "isError": false]
        case .failure(let failure as MCPToolFailure):
            result = ["content": failure.content, "isError": true]
        case .failure(let error):
            result = ["content": [["type": "text",
                                   "text": "Error: " + MCPMessageText.forMCP(error.localizedDescription)]],
                      "isError": true]
        }
        // 構造化データ(structuredMarker)は**必ず content から取り除く**(未知の content 型を
        // クライアントへ出さない)。載せるのは有効なときだけ
        let content = result["content"] as? [[String: Any]] ?? []
        let structured = content.first { $0["type"] as? String == structuredMarkerType }?["value"]
        result["content"] = content.filter { $0["type"] as? String != structuredMarkerType }
        if emitStructured, let structured { result["structuredContent"] = structured }
        return result
    }

    // MARK: - 構造化出力(structuredContent)
    //
    // **既定では出さない**。Claude Code は structuredContent があると content(文面と画像)を捨てて
    // 構造化データだけをモデルへ渡す(GitHub anthropics/claude-code #55677 / #15412。
    // ft_list_scenarios で実地確認: 有効にするとモデルが受け取るのは JSON だけで、文面は消えた)
    // ので、既定で出すと注記と失敗の証跡(スクショ)が届かなくなる。構造化データを読む
    // クライアントのための口で、両方が揃ったときだけ出す: 利用者が環境変数で有効にした +
    // 交渉した版が structuredContent を定義した 2025-06-18 以降

    static let structuredContentEnvironmentKey = "FT_MCP_STRUCTURED_CONTENT"
    static let structuredMarkerType = "_fleetest_structured"

    /// ツールが content に混ぜる構造化データの目印(toolCallResult が取り出す)
    static func structuredMarker(_ value: [String: Any]) -> [String: Any] {
        ["type": structuredMarkerType, "value": value]
    }

    var emitsStructuredContent: Bool {
        Self.emitsStructuredContent(
            environment: ProcessInfo.processInfo.environment[Self.structuredContentEnvironmentKey],
            negotiatedVersion: negotiatedProtocolVersion)
    }

    /// **純粋関数**。版は YYYY-MM-DD の文字列比較で足りる
    static func emitsStructuredContent(environment: String?, negotiatedVersion: String?) -> Bool {
        guard environment == "1", let negotiatedVersion else { return false }
        return negotiatedVersion >= "2025-06-18"
    }

    /// このサーバが実装している MCP の版。**2025-03-26 は入れない** —— その版は JSON-RPC バッチの
    /// 受信を必須にするが、parseMessage は配列を捨てる(バッチを送るクライアントが永久に待つ)。
    /// 2025-06-18 はバッチを廃止し、tools だけのサーバに追加の必須事項は無い
    static let supportedProtocolVersions = ["2024-11-05", "2025-06-18"]

    /// 版交渉: 対応している版の要求はその版、それ以外(未対応・未指定)は自分の最新を返す。
    /// 要求をそのまま echo しない(対応していない版の必須事項まで名乗ることになる)
    static func negotiatedProtocolVersion(requested: String?) -> String {
        if let requested, supportedProtocolVersions.contains(requested) { return requested }
        return supportedProtocolVersions.last!
    }

    /// JSON の `null` は JSONSerialization で NSNull になり、`args["x"] != nil` 型の判定を
    /// 「指定あり」に倒す(waitFor / scrollFrame / url / ref / duration の判定がそれ)。
    /// 省略欄に null を埋めるクライアントのために、**call() の入口で1回だけ**落とす ——
    /// 判定を1箇所ずつ値の型に直す形にすると、次に足した判定が同じ穴を再生産する。
    /// 見るのは最上位だけ(配列の中の null は各引数の `as? [Int]` が既に弾く)
    static func droppingNullArguments(_ args: [String: Any]) -> [String: Any] {
        args.filter { !($0.value is NSNull) }
    }

    private func reply(id: Any?, result: [String: Any]) {
        send(["jsonrpc": "2.0", "id": id ?? NSNull(), "result": result])
    }

    func reply(id: Any?, error: [String: Any]) {
        send(["jsonrpc": "2.0", "id": id ?? NSNull(), "error": error])
    }

    /// **JSON にできない応答を黙って捨てない**: 捨てるとクライアントは応答を永久に待ち、呼び出し自体は終わっているので
    /// 止まった呼び出しの記録(`SlowCallWatchdog`)も出ない(実測: ft_launch / ft_tap / ft_status が数分〜無期限に返らなかった)。
    /// 代わりに同じ id で JSON-RPC のエラーを返し、JSON にできない値の場所を名指しする
    private func send(_ object: [String: Any]) {
        var data: Data
        if JSONSerialization.isValidJSONObject(object),
           let encoded = try? JSONSerialization.data(withJSONObject: object) {
            data = encoded
        } else {
            let path = Self.firstNonJSONPath(object, at: "") ?? "(unknown)"
            Self.logStderr("reply dropped: not JSON-serializable at \(path)")
            let id = object["id"].flatMap { $0 is String || $0 is Int ? $0 : nil } ?? NSNull()
            let fallback: [String: Any] = ["jsonrpc": "2.0", "id": id, "error": [
                "code": -32603,
                "message": "internal error: the response held a value JSON cannot carry (at \(path)), so it was"
                    + " not sent. The operation itself may have run — take a fresh ft_snapshot before repeating it."]]
            guard let encoded = try? JSONSerialization.data(withJSONObject: fallback) else { return }
            data = encoded
        }
        data.append(0x0A)
        write(data)
        if rpcTraceEnabled {
            SlowCallWatchdog.traceRPC("send id=\(object["id"].map { "\($0)" } ?? "-") bytes=\(data.count)")
        }
    }

    /// JSON にできない最初の値の場所(`.result.content[0].text` の形)。NaN・無限大と、JSON の型でない値
    static func firstNonJSONPath(_ value: Any, at path: String) -> String? {
        switch value {
        case let dict as [String: Any]:
            for (key, child) in dict.sorted(by: { $0.key < $1.key }) {
                if let found = firstNonJSONPath(child, at: path + "." + key) { return found }
            }
            return nil
        case let array as [Any]:
            for (index, child) in array.enumerated() {
                if let found = firstNonJSONPath(child, at: path + "[\(index)]") { return found }
            }
            return nil
        case is String, is NSNull, is Bool:
            return nil
        case let number as NSNumber:
            return number.doubleValue.isFinite ? nil : path + " = \(number)"
        default:
            return path + " (\(type(of: value)))"
        }
    }




    /// このプロセスの寿命だけ生きる、最後に**明示**された iOS 宛先(port + udid)。
    /// **更新は udid/port のどちらかが引数にあった呼び出しの、解決成功後だけ**
    /// (自動解決の結果は混ぜない)。**使用は udid/port が両方とも無かった呼び出しだけ**
    /// (driver(_:) 参照。純粋な判定は iosExplicitWithMemory/iosMemoryAfterResolve)
    var lastExplicitIOSTarget: (port: UInt16, udid: String?)?
    /// Android 版の同じ記憶。同じ規律(androidExplicitWithMemory/androidMemoryAfterResolve)
    var lastExplicitAndroidSerial: String?
    /// 一瞬の切断(`adb reconnect` 等)で `forgetConnection` が捨てた起動の記録を、**同じ serial が戻ったときだけ**返すための1枠
    /// (捨てると ft_terminate が「nothing was launched here」と事実と違う帰属を言った)。物理端末だけが入る —— Emulator の serial は
    /// 別の AVD に再利用されうる(`launchRecordSurvivingDisconnect` の doc)。復元は `restoredLaunchRecord`
    var launchRecordAcrossAndroidDisconnect: (serial: String, bundleID: String)?
    /// このセッションで明示解決された iOS 宛先(port)の**延べ集合**。
    /// **lastExplicitIOSTarget との違い**: あちらは「省略呼び出しが実際にどこへ行くか」に使う
    /// 直近1件、こちらは「省略呼び出しが曖昧かどうか」の判定材料(2件以上あれば
    /// finishingFold が毎回注記する。1台しか触っていなければ初回だけ)。
    /// 更新は lastExplicitIOSTarget と同じ箇所・同じ条件(driver(_:) 参照)。
    /// forgetConnection が死んだポートを取り除く(消えた機は候補として名乗る意味が無い)
    var seenExplicitIOSPorts: Set<UInt16> = []
    /// `seenExplicitIOSPorts` の各 port が指す udid(分かるものだけ)。**同じ udid の port が動いただけ**(ブリッジの起動し直しで
    /// 8123→8137)なら古い port を集合から外し、1台を2台と数えない(宛先を省いた呼び出しが曖昧で断られ続ける)
    var seenExplicitIOSUDIDs: [UInt16: String] = [:]
    /// Android 版の同じ延べ集合(serial)
    var seenExplicitAndroidSerials: Set<String> = []
    /// **このセッションが一度でも宛先を名指ししたか**(一度立ったら降ろさない)。
    /// 上の2つの集合とは別に要る —— あちらは forgetConnection が死んだ機を取り除くので、
    /// 名指しした機が全部死ぬと空になり、**新しいセッションと見分けが付かなくなる**。
    /// その状態で省略呼び出しをブリッジ探索へ落とすと、名指ししていない機を操作する
    /// (lostTargetFold の doc に実測した事故)
    var everNamedIOSTarget = false
    /// Android 版の同じフラグ
    var everNamedAndroidTarget = false
    /// **udid/port/serial を全部省略した呼び出しがどちらの platform の記憶を見るか**
    ///。lastExplicitIOSTarget/lastExplicitAndroidSerial は platform ごとに
    /// 分かれているだけで「どちらが最後に明示されたか」を持たないため、Android を明示した
    /// 直後に platform も省略した呼び出しが(既定の "ios" に負けて)iOS の記憶へ迷い込んでいた。
    /// 更新は iOS/Android どちらかの記憶が実際に更新された(= 利用者が明示した)ときだけ
    /// (foldInRememberedDevice が platform 明示時はこれを読まない)
    var lastExplicitPlatform: String?
    /// initialize で交渉した MCP の版(structuredContent を出してよいかの判定に使う)
    var negotiatedProtocolVersion: String?
}

extension MCPServer {
    /// `port` 引数を UInt16 に畳む。無指定は nil。**範囲外・非整数は MCPError** ——
    /// `UInt16.init` は 65535 超・負数で trap し、エージェントの typo 1 回でサーバごと落ちる。
    /// 値域は `ArgumentBounds.numeric["port"]` を引く(1〜65535 を2箇所に持たない)
    static func portArgument(_ args: [String: Any]) throws -> UInt16? {
        guard let value = try intArgument(args, "port") else { return nil }
        let bound = ArgumentBounds.numeric["port"] ?? .unbounded
        let low = Int(bound.min ?? 1), high = Int(bound.max ?? 65535)
        guard let port = UInt16(exactly: value), value >= low, value <= high else {
            throw MCPError("port must be an integer between \(low) and \(high) (got \(value))")
        }
        return port
    }

    /// **数値引数の唯一の取り出し口**(Int/Double 共通)。全ての `args["…"] as? Int` /
    /// `as? Double` はここを通す(`NumericArgumentSourceScanTests` が直読みの再混入を検出)。
    /// 無指定は nil。**型が違えば断る**(寛容化しない) —— MCP クライアントは
    /// JSON Schema が integer/number でも実際に文字列で送ることがあり(実測)、黙って
    /// `as?` を失敗させると呼び手は「値が無い」と区別できないまま、tap の ref なら x/y
    /// 座標フォールバックのような**より危険な**経路へ落ちる。"8" と "8.5" のような境界を
    /// 解釈で割ることもしない(文字列から数値への変換規則を1つ選ぶこと自体が寛容化)。
    /// **型が合っていても値域(`ArgumentBounds`)を外れれば同じく断る** —— この検査が無いと
    /// 0/負・上限超えがここを黙って通り抜ける(実地: `maxElements:0`・`maxSwipes:-3` 等)
    static func intArgument(_ args: [String: Any], _ key: String) throws -> Int? {
        guard let raw = args[key] else { return nil }
        guard let value = raw as? Int else {
            throw MCPError(numericArgumentTypeError(key: key, raw: raw, expected: "an integer"))
        }
        if let violation = ArgumentBounds.violation(key, Double(value)) { throw MCPError(violation) }
        return value
    }

    /// Double 版(同じ規律。値域も同じく効く)
    static func doubleArgument(_ args: [String: Any], _ key: String) throws -> Double? {
        guard let raw = args[key] else { return nil }
        guard let value = raw as? Double else {
            throw MCPError(numericArgumentTypeError(key: key, raw: raw, expected: "a number"))
        }
        if let violation = ArgumentBounds.violation(key, value) { throw MCPError(violation) }
        return value
    }

    /// **文字列引数の唯一の取り出し口(省略可)**。型が違えば断る(intArgument と同じ規律)。
    /// `ArgumentBounds.mustNotBeEmpty` に載っている鍵は、明示された空文字・空白のみも断る ——
    /// 省略(キー自体が無い)はここを通らない(呼び手ごとの既定に委ねる)。
    /// `emptyHint` は空文字を断るときだけ末尾に付け足す呼び手向けの補足
    /// (例: 「省略すればこのセッションが繋がっているアプリを使う」)
    static func stringArgument(_ args: [String: Any], _ key: String,
                               emptyHint: String? = nil) throws -> String? {
        guard let raw = args[key] else { return nil }
        guard let value = raw as? String else {
            throw MCPError(stringArgumentTypeError(key: key, raw: raw))
        }
        if let violation = ArgumentBounds.emptyViolation(key, value) {
            throw MCPError(emptyHint.map { "\(violation) — \($0)" } ?? violation)
        }
        return value
    }

    /// 必須版: 欠落は `"\(key) is required"`。型違い・空文字は `stringArgument` と同じ文言
    static func requiredStringArgument(_ args: [String: Any], _ key: String) throws -> String {
        guard let raw = args[key] else { throw MCPError("\(key) is required") }
        guard let value = raw as? String else {
            throw MCPError(stringArgumentTypeError(key: key, raw: raw))
        }
        if let violation = ArgumentBounds.emptyViolation(key, value) { throw MCPError(violation) }
        return value
    }

    /// **`private` ではない** —— `checkDeclaredArgumentTypes`(MCPServer+Dispatch.swift)が
    /// スキーマ駆動の型検査で同じ文言を使う(2つの文言を作らない)
    static func stringArgumentTypeError(key: String, raw: Any) -> String {
        "\(key) must be a string (got \(describeArgumentValue(raw))) — \(ArgumentBounds.typeMismatchRemedy(value: raw, expectsNumber: false))"
    }

    /// boolean 版(numericArgumentTypeError/stringArgumentTypeError と同じ書式)
    static func booleanArgumentTypeError(key: String, raw: Any) -> String {
        "\(key) must be a boolean (got \(describeArgumentValue(raw))) — pass true or false, not a quoted string or number"
    }

    /// **セレクタ構文検査の唯一の入口**。呼び手が渡すセレクタ文字列(selector/scrollFrame/waitFor/to)は
    /// すべてここを通す —— DSL は `FTSelector.preflightError` を実行前に通すが(Sources/FTDSL/
    /// Commands.swift)、MCP は FlowStep を組んで StepExecutor へ直接渡すので同じ経路を通らない。
    /// 通さないと `selector: "#"` のような構文誤りが「id が空の要素」として素通りし、見つからないまま
    /// 探索を最後まで振り切る(実測46秒)。判定は `FTSelector.validationError` の1箇所を共有する
    static func parseSelectorArgument(_ text: String, argument: String) throws -> FTSelector {
        if let error = FTSelector.validationError(text) { throw MCPError("\(argument): \(error)") }
        return FTSelector.parse(text)
    }

    /// ft_terminate/ft_logs の bundleId のように「省略すればこのセッションが繋がっている
    /// アプリを使う」引数が空文字を断るときの補足文言(1箇所に集約 — 3箇所で複製しない)
    static let attachedAppEmptyHint = "omit it to use the app this session is attached to"

    /// **`private` ではない**(同上)
    static func numericArgumentTypeError(key: String, raw: Any, expected: String) -> String {
        "\(key) must be \(expected) (got \(describeArgumentValue(raw))) — \(ArgumentBounds.typeMismatchRemedy(value: raw, expectsNumber: true))"
    }

    /// エラー文に渡された値の**型が分かる形**で埋め込む。素の `\(raw)` は文字列 "8130" を
    /// 数値の 8130 と見分けが付かない形で出す(この不具合の実物)
    /// 整数の**配列**を取る引数(`drop` / `scenes` = 1 始まりのステップ番号)。
    /// **要素が1つでも整数でなければ断る** —— `compactMap { $0 as? Int }` で落とすと、
    /// 指定した番号が黙って効かない(刈り込みや切れ目が入らないのに成功したように見える)
    static func intArrayArgument(_ args: [String: Any], _ key: String) throws -> [Int]? {
        guard let raw = args[key] else { return nil }
        guard let items = raw as? [Any] else {
            throw MCPError("\(key) must be an array of integers (got \(describeArgumentValue(raw)))"
                + " — pass JSON numbers, not quoted strings")
        }
        return try items.enumerated().map { index, item in
            guard let value = item as? Int else {
                throw MCPError("\(key)[\(index)] must be an integer"
                    + " (got \(describeArgumentValue(item))) — pass JSON numbers,"
                    + " not quoted strings")
            }
            return value
        }
    }

    /// **`private` ではない** —— MCPServer+Snapshot.swift の `scrollTo` が selector の型エラー文に
    /// 同じ書式を使う(既存の必須+空文字の文言はそちらに残したまま、型検査だけ揃える)
    static func describeArgumentValue(_ raw: Any) -> String {
        switch raw {
        case let value as String: return "the string \"\(value)\""
        // `as Bool` は NSNumber の 0/1 にも当たる(JSON の数値を boolean と言ってしまう)
        case let value as Bool where isJSONBoolean(raw): return "the boolean \(value)"
        case is [Any]: return "an array"
        case is [String: Any]: return "an object"
        case is NSNull: return "null"
        default: return "\(raw)"
        }
    }
}

struct MCPError: Error, LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

/// ref の断り(要素が今の木に無い・別のアプリの木)で、今の画面をまだ添えていないもの(`MCPServer.attachingScreen` が添えて MCPError にする)。
/// 文は「画面を下に示す」と言い切っているので、このまま応答へ出さない
struct RefRefusalWithScreen: Error, LocalizedError {
    var message: String
    let fresh: SnapshotResponse
    var errorDescription: String? { message }
}

/// **版ガード(`enforceVersion`)が撃つ前に断った失敗**。デバイスは駆動していないので、使用中の印(lease)を書かない
/// (書くと、断った MCP が端末を握って `bridge down --port` を止める)。種類で見分ける(文言の一致では決めない)
struct MCPVersionGuardRefusal: Error, LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

/// **元のエラーを抱えたまま文を足す失敗**。MCPError で包み直すと DriverError の種類が消え、dispatcher の案内
/// (接続断・システムアラート・a11y 停止など。`MCPServer.call` の catch)が出なくなる。案内は `underlying` から決める
struct MCPAnnotatedError: Error, LocalizedError {
    let underlying: Error
    let suffix: String
    /// 元の文の前に置く文(撮れなかった理由を、先に起きた失敗の報告の後ろへ続けるとき)
    var prefix: String = ""
    /// 非 nil なら文面はこれだけ(`underlying` の文を含めない)。`underlying` は案内(接続断・配達の注記)を決めるためだけに抱える。
    /// ft_scroll_to のように、呼び手がすでに失敗の文を組み終えている(元の文がその中に入っている)ときに使う
    var fullMessage: String? = nil
    var errorDescription: String? { fullMessage ?? (prefix + underlying.localizedDescription + suffix) }
}

/// **中身(文・画像)を持ったまま `isError: true` で返す失敗**。MCPError は文字列1本に畳まれるので、
/// 失敗の報告に証跡(画像)を載せたい呼び手はこちらを投げる(ft_run_scenario の不合格)。
/// 中身は JSON へ直列化するだけで共有しない(`[String: Any]` は Sendable でない)
struct MCPToolFailure: Error, LocalizedError, @unchecked Sendable {
    let content: [[String: Any]]
    var errorDescription: String? {
        content.compactMap { $0["text"] as? String }.joined(separator: "\n")
    }
}
