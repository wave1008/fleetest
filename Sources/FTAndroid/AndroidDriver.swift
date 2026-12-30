// AppDriver の Android 実装。
// snapshot/tap/type/swipe/press/screenshot/launch/status はデバイス常駐ブリッジ
// (AndroidRunner/、iOS ブリッジとプロトコル互換)を自動起動して HTTP で行う(AndroidBridge.swift)。
// ブリッジに接続できない場合は DriverError.bridgeUnreachable を投げる(フォールバックなし)。
// 操作後の整定待ちはブリッジ側の a11y 静穏検知に委譲する。
// terminate のみ adb 直(currentPackage 管理の意味論を維持)。
// FTFoundationModels(探索・修復・トリアージ)と FTCore(再生器)はドライバ実装に依存しない。

import CryptoKit
import Foundation
import FTBridgeClient
import FTCore
import FTEmulatorGrpc

public final class AndroidDriver: AppDriver {

    public let adbPath: String
    public let serial: String?
    /// true = デバイスに入っているブリッジが期待より新しくても、入れ替えず(降格インストールは Android が拒否する)そのまま使う。
    /// 許可するのは呼び手(MCP の allowVersionSkew)だけ。既定 false = DSL・CLI は拒否のまま
    public let acceptsNewerInstalledBridge: Bool
    /// 拒否の文へ足す呼び手固有の逃げ道(MCP は allowVersionSkew を名指しする)。nil = 足さない
    public let newerBridgeRefusalAddendum: String?

    // 直近スナップショットの ref → 中心座標(iOS ランナーと同じ方式)。iOS と違い CLI プロセス内に
    // 住むため、呼び出しをまたぐ手動駆動用に一時ファイルへも永続化する(run は単一プロセスで不要だが無害)
    var refCenters: [Int: (x: Double, y: Double)] = [:]
    /// 最後の snapshot(重複の除去・DOM の差し込みの後 = ステップ実行器が見る木)の ref ごとの目印。永続化しない
    /// (別プロセスで復元した表には無い = 照合しない)。`RefExpectationScope` の照合相手
    var refExpectationTable: [Int: RefExpectation] = [:]
    /// 最後の snapshot のスライダー(木の順)。値を置いた後の読み直しが、隣のつまみと取り違えないための控え
    var lastSliders: [ElementInfo] = []
    /// DOM 由来の要素の ref → ブリッジが知っている a11y の ref(自作アプリの WebView のときだけ埋まる)。
    /// **注入(type / clear)でだけ差し替える**。ブリッジは自分の snapshot の ref しか受け付けない
    /// (未知の ref は 404)ので、これが無いと WebView 内の入力だけが落ちる
    /// (規則と根拠は `WebViewDOM.bridgeRefMap`)
    var domBridgeRefs: [Int: Int] = [:]
    /// 直近の木に差し込んだブラウザのページ(`AndroidPageInput`)
    var browserPage: AndroidBrowserPage?
    var screen: FTRect = FTRect(x: 0, y: 0, width: 0, height: 0)
    var currentPackage: String?
    /// 対象アプリの UI フレームワーク(呼び手が AppUIFrameworkQuery で決めて渡す。nil = 不明)。
    /// ブリッジは接続拒否のたびに作り直されレジストリで共有されるので、`withBridge` が操作の直前に毎回載せ直す
    /// (ref なしの type / clear の `focusTapWhenImeHidden` の元。BridgeClient.setAppUIFramework)
    public var appUIFramework: AppUIFramework?

    /// captureKeyboardStateOnNextSnapshot() が立てるフラグ。dumpsys window windows は固定費が
    /// 大きいため毎 snapshot では叩かず、StepExecutor が keyboardShown/keyboardNotShown アサートの
    /// 直前に立てたときだけ払う(snapshot() 側で読み捨てる)
    private var captureKeyboardOnNextSnapshot = false
    /// CDP の端送りが使えなかったアプリ(ネイティブ画面で毎回ソケットを探さないための記憶)
    private var webViewEdgeJumpUnavailableFor: String?
    /// 直近の木に `webView` ノードがあったか(端送りの CDP の門。木を見ずに撃つと、WebView を保持したまま
    /// 別の画面に居るとき裏のページを動かしてネイティブのリストが送られない)。snapshot 前は false
    private(set) var lastTreeHasWebView = false
    /// 直近の木(webView のある画面だけ)と、ページを送った後にまだ位置を確かめていないか・食い違いを最初に見た時刻(AndroidPagePositionCheck)
    private(set) var lastPageElements: [ElementInfo] = []
    func forgetPageElements() { lastPageElements = [] }
    /// 直近のブリッジの木の、web の数値の欄の ref(ブリッジの番号)と、値でなく名前だと分かった文字(AndroidWebNumberField)
    var webNumberRefs: Set<Int> = []
    var webNumberNames: Set<AndroidWebNumberField.Name> = []
    var pagePositionUnconfirmed = false
    var pagePositionDisputedSince: ContinuousClock.Instant?
    private var lastTreeWebViewFrame: FTRect?
    /// 直近の木のアドレス欄の値(端送りの CDP が表のタブを先に試すため)
    private(set) var lastURLBarValue: String?
    /// 直近の木の前面パッケージ(`sessionBundleID ?? currentPackage`。帳簿が nil の MCP でも撃てるように)
    var lastTreeForegroundPackage: String?
    /// 木の前面が別のパッケージへ移ったとき、離れた側(離れた先の木を読んでも残る = 焦点なしの文が名指す「撃った相手」)。
    /// 戻ってきた・launch / activate / openURL で nil。back() / home() は前面確認で離れた先の木を読むので、
    /// これが無いと lastTreeForegroundPackage が前面と一致して前面の文が出ない。離れた先へ tap を届けたら nil(そこで続けている)
    var departedTreePackage: String?
    /// 焦点なしの文が「直近の木のアプリ」として名指す相手(離れていれば離れた側)
    var noFocusTreePackage: String? { departedTreePackage ?? lastTreeForegroundPackage ?? currentPackage }

    /// 木の前面の控えの更新(純関数)。前面が移ったら移る前を departed に残し、戻ったら消す。
    /// `appUnderTest` へ来たときも消す: アイコンを tap して戻ると departed は先に nil になっていて、ランチャーを「離れたアプリ」と読んだ
    static func treeForegroundUpdate(previous: String?, departed: String?, new: String?, appUnderTest: String?) -> (last: String?, departed: String?) {
        if let new, new == departed || new == appUnderTest { return (new, nil) }
        if let previous, let new, previous != new { return (new, previous) }
        return (new, departed)
    }
    private var warnedMultipleWebViews = false
    /// 最後の tap の後に、この driver 経由で type が通ったか(tap で偽・type 成功で真)。ref 無しの type が「フォーカス不在」で落ちたとき、
    /// 「叩いた容器の話」でなく「焦点を持っていた欄が木から消えた話」と言い分ける材料(`typeNoFocusAdvice`)
    var typedSinceLastTap = false
    /// ブリッジが type の応答に載せた注記(OKResponse.note。押した要素が入力欄でなく焦点の接続へ打った = OI-163 ⑭)。
    /// **読んだら消える**: 読み手(StepExecutor・MCP)は操作の直後に1回読むだけで、残すと後の別の操作に古い注記が付く
    var pendingTypeNote: String?
    public var lastActionNote: String? {
        defer { pendingTypeNote = nil }
        return pendingTypeNote
    }
    /// 画面を触る操作の始まり: 読まれずに残った前の操作の注記(失敗で読み手が読まなかった回)を消す。
    /// 触る操作を足したらここを通す(`ActionNoteResetScanTests` が走査する)
    func beginAction() { pendingTypeNote = nil }
    /// Android の操作は当たり判定の外れ・届け方を申告しない(既定と同じ nil。注記を運ぶ型は両方を宣言する = TapHitAreaMissForwardingTests)
    public var lastTapHitAreaMiss: TapHitAreaMiss? { nil }
    public var lastTapDelivery: TapDelivery? { nil }

    /// raiseElementLimitOnNextSnapshot() が立てる1回限りの要素上限(nil = 既定)
    private var pendingElementLimit: Int?

    /// `pointScale` の1度きりの実測値(端末ごとに固定)
    private var cachedPointScale: Double?

    /// `backGestureEdgeWidths()` の読めた値(端末ごとに固定)。読めなかった回は控えない
    private var cachedBackGestureEdgeWidths: (left: Double, right: Double, bottom: Double)?
    private var lastBackGestureBandReadFailure: String?

    private struct PersistedState: Codable {
        var centers: [Int: [Double]]
        var screen: FTRect
        var package: String?
        var domBridgeRefs: [Int: Int]
    }

    private var stateFileURL: URL {
        // WiFi 接続の実機 serial は "192.168.1.23:5555" 形式で ":" を含む。ファイル名に使うと
        // Finder 上で "/" に化けるため、パス区切りになりうる文字は "_" に潰す
        let safeSerial = (serial ?? "default").map { $0 == ":" || $0 == "/" ? "_" : $0 }
        return TemporaryDirectory.url
            .appendingPathComponent("fleetest-android-\(String(safeSerial)).json")
    }

    func persistState() {
        let state = PersistedState(
            centers: refCenters.mapValues { [$0.x, $0.y] },
            screen: screen, package: currentPackage, domBridgeRefs: domBridgeRefs)
        if let data = try? JSONEncoder().encode(state) {
            try? data.write(to: stateFileURL)
        }
    }

    func restoreStateIfNeeded() {
        guard refCenters.isEmpty,
              let data = try? Data(contentsOf: stateFileURL),
              let state = try? JSONDecoder().decode(PersistedState.self, from: data) else { return }
        refCenters = state.centers.compactMapValues { $0.count == 2 ? (x: $0[0], y: $0[1]) : nil }
        domBridgeRefs = state.domBridgeRefs
        screen = state.screen
        if currentPackage == nil { currentPackage = state.package }
    }

    public init(serial: String? = nil, acceptsNewerInstalledBridge: Bool = false,
                newerBridgeRefusalAddendum: String? = nil) throws {
        self.adbPath = try Self.findADB()
        self.serial = serial
        self.acceptsNewerInstalledBridge = acceptsNewerInstalledBridge
        self.newerBridgeRefusalAddendum = newerBridgeRefusalAddendum
    }

    /// テスト用(偽の adb を差し込む)
    init(serial: String?, adbPath: String) {
        self.adbPath = adbPath
        self.serial = serial
        self.acceptsNewerInstalledBridge = false
        self.newerBridgeRefusalAddendum = nil
    }

    public static func findADB() throws -> String {
        // 探し方は FTCore の1箇所(サンドボックスの broker も同じ adb を使う)
        if let path = AdbLocator.adbPath() { return path }
        // static(serial 選定より前)。android の文言は physicalDevice で分岐しないのでここでは無害
        throw DriverError.bridgeUnreachable(
            context: DriverErrorContext(bridge: .android, physicalDevice: false),
            detail: "adb not found (set ANDROID_HOME or ANDROID_SDK_ROOT)")
    }

    // MARK: - adb helpers

    /// 論理 px → 物理 px の倍率(DOM の CSS px を画面座標へ写すのに要る)
    /// 読めなかった(失敗・期限切れ・解析不能)ときは nil。**呼び手が 1 を控えない**ための nil(`pointScale`)
    func displayDensity() -> Double? {
        guard let out = try? adbProbe(["shell", "wm", "density"], timeout: Self.deviceAnswerTimeoutSeconds).outputIfSucceeded,
              let density = Self.parseDisplayDensity(out) else { return nil }
        return density
    }

    /// **ScaleGestureDetector が拡大縮小を認める最小の指の間隔**(px)。Android の
    /// `ViewConfiguration.getScaledMinimumScalingSpan()` = **27 mm** を density から px に換算する
    /// (440 dpi の Pixel 3a で 468 px)。これを下回る間隔の 2 本指は、どれだけ開いても
    /// ズームにならない(実測: 既定半径 238 px = 最大間隔 428 px で `zoom=-`、450 px で `zoom=in`)。
    /// 読めなければ nil(呼び手は既定のまま)
    public func minimumScalingSpanPx() -> Double? {
        guard let out = try? adbProbe(["shell", "wm", "density"], timeout: Self.deviceAnswerTimeoutSeconds).outputIfSucceeded,
              let density = Self.parseDisplayDensity(out) else { return nil }
        return Self.minimumScalingSpanPx(densityPxPerDp: density)
    }

    /// 27 mm(`ViewConfiguration.MINIMUM_SCALING_SPAN`)× dpi / 25.4。dpi = density × 160
    static let minimumScalingSpanMillimetres = 27.0
    static func minimumScalingSpanPx(densityPxPerDp: Double) -> Double {
        minimumScalingSpanMillimetres * (densityPxPerDp * 160) / 25.4
    }

    /// `adb shell wm density` の出力 → **dp あたりの px**。
    /// **最後の density 行**を採る(`Override density` があればそれが実効値)。
    /// 160 は dp の定義そのもの(1dp = 1/160 inch)なので調整値ではない。
    /// 読めなければ nil = 呼び手は 1(換算しない)へ落ちる
    static func parseDisplayDensity(_ output: String) -> Double? {
        guard let line = output.split(separator: "\n").last(where: { $0.contains("density") }),
              let dpi = line.split(separator: ":").last
                .flatMap({ Double($0.trimmingCharacters(in: .whitespaces)) }),
              dpi > 0
        else { return nil }
        return dpi / 160.0
    }

    /// **install 系は必ず Play Protect の門を通る**(AdbInstallVerifier の冒頭。引数で判定するので
    /// 呼び手が門を呼び忘れることは無い)
    func adb(_ args: [String]) throws -> Shell.Result {
        guard AdbInstallVerifier.isInstallCommand(args) else { return try rawAdb(args) }
        return try AdbInstallVerifier.withVerificationOff(adb: rawAdb) { try rawAdb(args) }
    }

    /// 診断(doctor / bridge status)用の期限つき adb。凍結した端末の adbd は `adb shell` を返さないので、
    /// 期限を付けないと1台の凍結が診断全体を握る(超過は `ShellError.timedOut`)。install 系は撃たない
    /// (Play Protect の門を通らない)
    func adbProbe(_ args: [String], timeout: Double) throws -> Shell.Result {
        var full = [adbPath]
        if let serial { full += ["-s", serial] }
        let start = Date()
        let result = try Shell.run(full + args, timeout: timeout)
        // サンドボックスの中の時間切れは、投げずに代行の終了コードで返る。端末のシェルの 127(コマンドが無い)は即座に返るので、かかった時間で分ける
        if Self.brokerCutItOff(status: result.status, elapsed: Date().timeIntervalSince(start), timeout: timeout) {
            throw ShellError.timedOut(args: full + args, seconds: timeout)
        }
        return result
    }

    static func brokerCutItOff(status: Int32, elapsed: Double, timeout: Double) -> Bool {
        status == SandboxBroker.didNotCompleteStatus && elapsed >= timeout
    }

    /// WebView DOM / CDP 用の期限つき adb(出力だけ返す)。**forward は終了コード 0 でなければ投げる**
    /// (`Shell.run` は非ゼロで投げないので、そのまま `.output` を返すと失敗した forward を成功と読む)。
    /// 期限切れは `adbAnswering` が投げる(呼び手は `try?` で nil = a11y のまま)
    func adbForDOM(_ args: [String]) throws -> String {
        let result = try adbAnswering(args)
        return try AndroidWebViewDOM.outputRequiringSuccess(args: args, status: result.status, output: result.output)
    }

    /// 短く返るはずの端末側の命令(keyevent・force-stop・dumpsys window・settings)を期限つきで撃つ。
    /// 尽きたら「端末が adb shell に答えない」で断る(凍結した端末の adbd は返らず、期限が無いと
    /// 呼び手全体 = MCP なら他の端末への呼び出しまでを握る)。**長さが読めない命令(長押しの input swipe・
    /// pm clear・install)には使わない** —— そちらは `requireDeviceAnswers()` を入口で1回撃つ
    func adbAnswering(_ args: [String]) throws -> Shell.Result {
        do {
            return try adbProbe(args, timeout: Self.deviceAnswerTimeoutSeconds)
        } catch ShellError.timedOut {
            // 命令そのものが期限で切られた = 端末側で効いたかどうかは分からない
            throw noAnswerError(consequence: "the command was cut off, so whether it took effect is unknown")
        }
    }

    /// 端末が `adb shell` に答えるかを期限つきで1回確かめる。adb 自体の失敗(オフライン等)はここでは
    /// 断らず、続く本番の呼び出しにその理由を言わせる
    func requireDeviceAnswers() throws {
        do {
            _ = try adbProbe(["shell", "true"], timeout: Self.deviceAnswerTimeoutSeconds)
        } catch ShellError.timedOut {
            // 送る前の門で断った = 何も送っていないと確定(notDelivered)
            throw DriverError.notDelivered(context: androidContext(),
                detail: AndroidGuestReadiness.noAnswerMessage(
                    serial: serial ?? "?", seconds: Self.deviceAnswerTimeoutSeconds,
                    consequence: "nothing was sent to it"))
        }
    }

    /// 協調スレッドプールの外で同期の仕事(adb)を走らせる。座標ジェスチャの adb は期限の読めない同期呼び出しで、
    /// プール上で待つと凍結した端末1台が他の端末の呼び出しまで塞ぐ(探索 b F2)
    static func offCooperativePool<T: Sendable>(_ work: @escaping @Sendable () throws -> T) async throws -> T {
        try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                continuation.resume(with: Result { try work() })
            }
        }
    }

    /// 座標ジェスチャの入口の門。gRPC を撃つ前に1回だけ撃つ(凍結した端末は gRPC の `getStatus` も adb も返らない)。
    /// 断りは notDelivered(何も送っていない)
    func requireDeviceAnswersOffPool() async throws {
        let driver = UncheckedTransfer(self)  // 呼び手は完了まで await で止まる = self の利用は常に1本
        try await Self.offCooperativePool { try driver.value.requireDeviceAnswers() }
    }

    /// `adb shell input swipe` が **adb 自身の失敗(終了コード 255 = 送った後に接続が切れた)** で終わったときの「届いたか分からない」。
    /// 端末側の `input` は adb が切れた後も走り続けるので、長押し・ドラッグは完走して届いていることがある
    /// (「failed」と断定して撃ち直すと二重に効く)。終了コードで決める(文言の一致では決めない)。
    /// 255 以外(端末側のコマンドの失敗・撃つ前の `device not found` = 1)は従来どおり失敗
    static func shellInputCutOff(_ result: Shell.Result, verb: String, context: DriverErrorContext) -> DriverError? {
        guard result.status == 255 else { return nil }
        return .bridgeUnreachable(context: context,
            detail: "\(verb) was cut off: adb lost the connection after the command was sent (exit 255), so whether it"
                + " was performed is unknown\(result.tail.isEmpty ? "" : " (\(result.tail))")")
    }

    /// gRPC のジェスチャが済んだか。false = 送っていないので adb で撃ってよい。途中の失敗は「届いたか分からない」で投げ、撃ち直さない
    static func gestureFinished(_ delivery: EmulatorControl.GestureDelivery, verb: String,
                                context: DriverErrorContext) throws -> Bool {
        switch delivery {
        case .performed: return true
        case .notSent: return false
        case .deliveryUnknown(let detail):
            // ブリッジは経由していない(エミュレータの gRPC)ので、ブリッジの生死は言わない = deliveryUnknown
            throw DriverError.deliveryUnknown(context: context,
                detail: "\(verb) was cut off: the emulator gRPC call failed after sending may have started, so whether"
                    + " it was performed is unknown (\(detail))")
        }
    }

    /// `adb shell input keyevent` の送出。**終了コードが 0 以外は「届いたか分からない」**: 接続が切れた後も端末側の `input` は
    /// キーを撃ち終えることがあり、`error: closed` は終了コード 1 でも届いていた回がある(実測: back 2/2 が届いていた)。
    /// 255 だけを見る長押し・ドラッグ(`shellInputCutOff`)と違い、終了コードだけでは送る前の失敗(1)と送った後の切断(1 か 255)を
    /// 分けられないので、文言の一致で仕分けず、すべて撃ち直さない側へ倒す。失敗は `bridgeUnreachable`(= 配達不明)で投げる
    /// **例外は、送るコマンドが返らず打ち切られ、その後も端末が adb に答えて対象アプリが前面だと確かめられた回**: 端末には届いていて
    /// ブリッジはこの経路に居ないので `deliveryUnknown`(run は振り直さない)。`input keyevent` はアプリがキーを処理し終えるまで返らず、応答しない
    /// アプリの上では打ち切りまで待つ。打ち切りは外では `ShellError.timedOut`、サンドボックスの中では仲介の `didNotCompleteStatus`
    func sendKeyevent(_ key: String, what: String) async throws {
        let sent: Shell.Result?
        do {
            sent = try adbProbe(["shell", "input", "keyevent", key], timeout: Self.deviceAnswerTimeoutSeconds)
        } catch ShellError.timedOut {
            sent = nil
        }
        // **キーの後の次の1枚はキャッシュを迂回する**(届いたか分からない失敗の回も = 画面が替わったかもしれない)。Compose の画面は
        // 画面が替わった後も a11y のキャッシュが前の画面の木を返し続ける(back の後・整定が返った直後の素取得 5/5 が前の画面、
        // tap で進んだ後の素取得は 3/5 が6秒経っても前の画面・キャッシュを捨てる読みはどちらも 5/5 が新しい画面。View は素取得でも
        // 新しい画面)。キーの操作(back・Enter・ホーム・スイッチャー・キーボードを閉じる)は StepExecutor の「画面を動かした
        // 操作の後の迂回」を通らない経路(DSL の back() 等)からも撃たれるので、ドライバで立てる
        nextSnapshotBypassesCache = true
        if sent?.status == 0 { return }
        if sent == nil || sent?.status == SandboxBroker.didNotCompleteStatus, let package = currentPackage,
           await ForegroundState.confirmedInFront(self, bundleID: package) {
            throw DriverError.deliveryUnknown(context: androidContext(),
                detail: "\(what) did not complete: adb shell input keyevent did not return and was cut off. The device still answers"
                    + " adb, and \(package) is in front — look at the screen before sending it again"
                    + FailureTextLayout.remedyLine("If it repeats, the app may have stopped responding: relaunch it"
                        + " (DSL: launchApp() or restartApp() / MCP: ft_launch)"))
        }
        guard let result = sent else {
            throw noAnswerError(consequence: "the command was cut off, so whether it took effect is unknown")
        }
        throw DriverError.bridgeUnreachable(context: androidContext(),
            detail: "\(what) failed (adb exit \(result.status)): whether the key reached the device is unknown"
                + " — look at the screen before sending it again\(result.tail.isEmpty ? "" : " (\(result.tail))")")
    }

    func noAnswerError(consequence: String) -> DriverError {
        .bridgeUnreachable(context: androidContext(),
                           detail: AndroidGuestReadiness.noAnswerMessage(
                               serial: serial ?? "?", seconds: Self.deviceAnswerTimeoutSeconds,
                               consequence: consequence))
    }

    /// 門を通さない素の adb。`adb(_:)` と `installSplitBundle` の門の内側からだけ呼ぶ
    func rawAdb(_ args: [String]) throws -> Shell.Result {
        var full = [adbPath]
        if let serial { full += ["-s", serial] }
        return try Shell.run(full + args, timeout: Self.adbHangCeilingSeconds)
    }

    /// 長さの読めない adb(install・pm clear・am start -W)と bundletool の導入の上限(秒)。所要はファイルの大きさと混雑で伸び、
    /// 実測で決められないので、詰まりを終わらせるためだけの値(iOS の `SimctlTimeout.copy` と同じ 600 秒)。
    /// 尽きると `ShellError.timedOut`(コマンド名と秒数入り)。短い命令は `adbAnswering` の短い期限を使う
    static let adbHangCeilingSeconds: Double = 600

    // MARK: - AppDriver

    /// 直近の launch でブリッジが止めた「前面に居座っていたアプリ」(止めていなければ nil)。ft_launch が応答の文に添える
    public internal(set) var lastLaunchStoppedForeground: String?

    public var supportsCacheBypass: Bool { true }
    /// 鮮度はキャッシュ迂回の読み直しで担う(整定の周期は従来どおり。XCUITest だけの性質)
    public var treeLagsBehindMotion: Bool { false }

    /// 木は px で来るので、**pt/dp で決めた床を px へ換算する倍率**(= 表示密度)。
    /// 端末ごとに固定なので1度だけ引く(`wm density` の adb 往復をタップのたび払わない)。
    /// 引けなければ 1 = 換算しない側(嘘の倍率を作らない)
    public var pointScale: Double { readDensityIfKnown() ?? 1 }

    /// 読めた密度(px/dp)。読めなければ nil。**読めた回だけ控える**(adb の一時的な失敗の 1 を控えると、以後ずっと dp の床が
    /// px として使われる)。「読めたか」と値を1回の読みで返す(`pointScale` の 1 からは mdpi と読めなかった回を区別できない)
    func readDensityIfKnown() -> Double? {
        if let cachedPointScale { return cachedPointScale }
        guard let value = displayDensity() else { return nil }
        cachedPointScale = value
        return value
    }

    /// InputInjector が ACTION_SET_TEXT のたび自前で読み返す(DS-4.5「Android のテキスト注入の規律」)
    public var verifiesTypedText: Bool { true }

    /// 読めた値(3ボタン navigation の (0,0,0) を含む)は縦向きのときだけ端末ごとに1度控える。**読めなかった回は
    /// 控えない** —— adb の一時的な失敗を控えると、その端末では以後ずっと帯を避けなくなる。
    /// 失敗は投げず除外なし側へ倒す(`AndroidBackGestureEdges.parse` 参照)
    public func backGestureEdgeWidths() async -> (left: Double, right: Double, bottom: Double)? {
        // **帯の実幅は向きで変わる**(横向きは切り欠き側の inset が乗り、回転方向で左右も入れ替わる)ので、控えるのは縦向きだけ。
        // 向きは直近の木の画面の縦横で見る(未取得 = 幅 0 は縦向き扱いにせず控えない)
        let portrait = screen.width > 0 && screen.width <= screen.height
        lastBackGestureBandReadFailure = nil
        if portrait, let cachedBackGestureEdgeWidths { return cachedBackGestureEdgeWidths }
        let outcome: AndroidBackGestureEdges.ReadOutcome
        do {
            let result = try adbProbe(["shell", "dumpsys", "activity", "service",
                                       "com.android.systemui/.SystemUIService"], timeout: Self.deviceAnswerTimeoutSeconds)
            outcome = .exited(status: result.status, output: result.output)
        } catch ShellError.timedOut {
            outcome = .timedOut(seconds: Self.deviceAnswerTimeoutSeconds)
        } catch {
            outcome = .threw(String(describing: error))
        }
        // 下端の帯はダンプに高さが出ない版がある。フォールバックは AOSP の 3ボタンバー高(48dp)=
        // ジェスチャナビの帯(それ以下)の上限。実測した値ではない(尽きたら dump の値を読む側を足す)。
        // **密度が読めなかった回だけ**最大の段で見積もる(`unknownDensityScale`。1 のまま 48px に細めると帯の中を素通しする)。
        // 読めた密度(mdpi の 1.0 を含む)はその値 = 本当の mdpi の帯を 4 倍に広げて払いを断らない
        let readDensity = readDensityIfKnown()
        var output: String?
        if case .exited(let status, let text) = outcome, status == 0 { output = text }
        let read = Self.readBottomBand(dumpsys: output, readDensity: readDensity)
        if read.value == nil {
            lastBackGestureBandReadFailure = AndroidBackGestureEdges.unreadReason(
                outcome, bottomFallback: Self.bottomBandFallbackPx(readDensity: readDensity))
        }
        if portrait, read.cacheable, let value = read.value { cachedBackGestureEdgeWidths = value }
        return read.value
    }

    /// ダンプから帯を読む(I/O 抜き)。`cacheable` = 控えてよいか: 密度が読めなかった回の見積もりのフォールバックを使った値だけは
    /// 控えない(密度が読めた後まで持ち越さない)。ダンプが高さを申告した値・フォールバックを使わなかった値は密度に依らず控える
    static func readBottomBand(dumpsys: String?, readDensity: Double?)
        -> (value: (left: Double, right: Double, bottom: Double)?, cacheable: Bool) {
        guard let dumpsys else { return (nil, false) }
        let value = AndroidBackGestureEdges.parse(dumpsys, bottomFallback: bottomBandFallbackPx(readDensity: readDensity))
        let reportedOnly = AndroidBackGestureEdges.parse(dumpsys, bottomFallback: 0)
        let usedFallback = (value?.bottom ?? 0) > 0 && reportedOnly?.bottom == 0
        return (value, value != nil && (readDensity != nil || !usedFallback))
    }

    public func backGestureBandReadFailure() -> String? { lastBackGestureBandReadFailure }

    /// ダンプに帯の高さが無いときの下端の帯の高さ(px)。`readDensity` は読めた px/dp(読めなかった = nil = 最大の段の見積もり)
    static func bottomBandFallbackPx(readDensity: Double?) -> Double {
        BottomGestureBandTap.maxBandHeightDp * (readDensity ?? BottomGestureBandTap.unknownDensityScale)
    }

    public func snapshot() async throws -> SnapshotResponse {
        try await snapshot(bypassingCache: false)
    }

    /// bypassingCache=true はブリッジに全ノード `refresh()` を要求する(既定は WebView 内だけ)。
    /// 約 +65ms 掛かるので、検証が期限切れで失敗と決まる直前の1回にだけ使う(AppDriver の宣言参照)
    public func snapshot(bypassingCache: Bool) async throws -> SnapshotResponse {
        restoreStateIfNeeded()  // 別プロセス実行時に refCenters 等を引き継ぐ(persistState で消さないため)
        // **上限の指定はここで消費する**(クライアントに持たせない): withBridge が返す
        // BridgeClient は接続拒否のたびに作り直されるので、あちら側に立てた1回限りのフラグは
        // 再接続で黙って消える
        let limit = pendingElementLimit
        pendingElementLimit = nil
        let bypass = bypassingCache || nextSnapshotBypassesCache
        nextSnapshotBypassesCache = false
        var snapshot = try await withBridge(readOnly: true) {
            $0.raiseElementLimitOnNextSnapshot(limit)
            return try await $0.snapshot(bypassingCache: bypass)
        }
        // **読み直しの後の素取得は、古いキャッシュの木かもしれない**(A11yCacheStalenessGuard の doc)。
        // 比べるのは正規化(双子の畳み込み・DOM の差し込み)の前の、ブリッジが返したままの木
        let signature = A11yCacheStalenessGuard.signature(snapshot.elements)
        if bypass {
            cacheStalenessGuard.noteRefreshed(signature)
        } else if cacheStalenessGuard.plainReadNeedsConfirmation(signature) {
            let refreshed = try await withBridge(readOnly: true) {
                $0.raiseElementLimitOnNextSnapshot(limit)
                return try await $0.snapshot(bypassingCache: true)
            }
            if cacheStalenessGuard.confirm(plain: signature,
                                           refreshed: A11yCacheStalenessGuard.signature(refreshed.elements)) {
                snapshot = refreshed
            }
        }
        // RN の button 内側 Text 双子を畳む(SnapshotDedupe の宣言コメント参照)。
        // syncLocalState より前 = 下流(DSL/MCP)は正規化後の木だけを見る
        snapshot.elements = SnapshotDedupe.dropLabelTwinsInsideButtons(snapshot.elements)
        // 対応表は snapshot ごとに作り直す(前の画面のものを持ち越すと別の欄へ注入する)
        domBridgeRefs = [:]
        browserPage = nil
        webNumberRefs = Set(snapshot.elements.filter { $0.webNumber == true }.map(\.ref))
        // ブラウザの DOM を差し込めた回(`webView` ノードを出さない Chrome でも、Web の頁が前面にある)
        var readBrowserDOM = false
        // **web コンテンツを DOM で置き換える**。対象はブラウザ本体と
        // **テスト対象アプリ自身の WebView**(a11y が版で属性を入れ替えるため)。
        // **どちらの門も `AndroidWebViewDOM.route` の1箇所**(ここに2つ目の判定を書かない)。
        //
        // **前面の判定はスナップショット自身の `sessionBundleID`(= ブリッジがデバイス上で見た値)を
        // 先に見る**。`currentPackage` は launch/openURL/activate が更新するホスト側の帳簿でしかなく、
        // **MCP のようにアプリを起こさず既にブラウザが前面の端末へ繋ぐ経路では nil のまま**になる
        // (実測: 新しいプロセスから Chrome を撮ったら帳簿が nil で経路が丸ごと不発だった)。
        // ブリッジは前面のパッケージを取れない回に `sessionBundleID` を返さない(SnapshotBuilder.java の
        // `if (pkg != null)`)ので、そのときは帳簿へ落ちる
        if let package = snapshot.sessionBundleID ?? currentPackage {
            // **`webView` ノードが無くても差し込む(ブラウザだけ)**(監査で直した)。
            // Chrome は本文を1要素も公開しない画面でノードごと出さないことがあり、
            // そこが**まさに DOM が要る場面**なのに門で弾いていた。無いときは
            // 上下の chrome から内容領域を割り出す(`browserContentFrame`)。
            // 自作アプリ側は `route` が `webView` ノードの存在を門にしているので必ず frame がある
            let webView = WebViewDOM.webViewElement(in: snapshot.elements)
            let frame = webView?.frame ?? (WebViewDOM.chromeShowsThePage(in: snapshot.elements)
                ? WebViewDOM.browserContentFrame(in: snapshot.elements, screen: snapshot.screen) : nil)
            var route = AndroidWebViewDOM.route(
                packageID: package, hasWebViewNode: webView != nil,
                a11yLooksSufficient: WebViewDOM.browserA11yLooksSufficient(elements: snapshot.elements),
                browserDOMEnabled: AndroidWebViewDOM.isBrowserDOMEnabled,
                appWebViewDOMEnabled: AndroidWebViewDOM.isAppWebViewDOMEnabled)
            // **WebView が複数ある画面は自作アプリ経路で置き換えない**(最初に応答したページを最大面積の
            // ノードへ写すので、別の WebView の矩形へ写りうる)。a11y のまま進む
            if route == .appWebView, WebViewDOM.hasMultipleWebViews(in: snapshot.elements) {
                warnMultipleWebViewsOnce(package: package)
                route = .a11y
            }
            if route != .a11y, var frame {
                if let payload = await AndroidWebViewDOM.read(
                    serial: serial ?? "", packageID: package, route: route, webViewLabel: webView?.label,
                    urlBarValue: AndroidWebViewDOM.urlBarValue(in: snapshot.elements),
                    adb: { try self.adbForDOM($0) }),
                   WebViewDOM.isUsable(payload) {
                    readBrowserDOM = route != .appWebView
                    if webView == nil, let page = payload.viewport, case .measured(let safeAreaTop) = snapshot.safeAreaTop {
                        frame = WebViewDOM.alignedContentFrame(
                            frame, contentHeight: page.height * page.scale * pointScale,
                            safeAreaTop: safeAreaTop, in: snapshot.elements, screen: snapshot.screen, density: pointScale)
                    }
                    // nextRef は差し込み前の全要素から採る(落とす内側の要素も含めて衝突を避ける)
                    let nextRef = (snapshot.elements.map(\.ref).max() ?? 0) + 1
                    let isBrowser = route != .appWebView
                    let added = WebViewDOM.elements(payload: payload, webViewFrame: frame,
                                                    density: pointScale, startingRef: nextRef + 1)
                    var kept = snapshot.elements
                    if let webView {
                        // 注入用の ref 対応表(理由は bridgeRefMap。ブリッジは自分の ref しか受けないので、無いと type/clearInput が 404)
                        domBridgeRefs = WebViewDOM.bridgeRefMap(
                            dom: added, droppedA11y: LocatorResolver.descendants(of: webView, in: snapshot.elements))
                        kept = WebViewDOM.droppingWebViewSubtree(snapshot.elements, webView: webView)
                    }
                    if let viewport = payload.viewport {
                        browserPage = AndroidBrowserPage(
                            packageID: package, route: route, urlBarValue: AndroidWebViewDOM.urlBarValue(in: snapshot.elements),
                            fields: Set(added.filter {
                                isBrowser ? SnapshotRenderer.textInputTypes.contains($0.type) && domBridgeRefs[$0.ref] == nil : $0.type == "textView"
                            }.map(\.ref)),
                            inAccessibilityTree: webView != nil, frame: frame, density: pointScale, viewport: viewport)
                    }
                    let declared = WebViewDOM.pageElement(payload: payload, existing: webView, frame: frame, ref: nextRef)
                    if let at = kept.firstIndex(where: { $0.ref == declared.ref }) { kept[at] = declared } else { kept.append(declared) }
                    snapshot.elements = WebViewDOM.insertingDOM(added, after: declared, into: kept)
                    if isBrowser {
                        snapshot.elements = WebViewDOM.placingBelowMessageBanner(snapshot.elements, web: Set(added.map(\.ref)))
                    }
                    (snapshot.note, snapshot.truncatedCount) = WebViewDOM.disclosing(
                        payload, note: snapshot.note, truncatedCount: snapshot.truncatedCount)
                } else if route == .appWebView {
                    // DOM が読めず a11y のまま進む(挙動は変えない)。**黙らせない** ——
                    // 理由の名指しは warnWebViewDOMFallbackOnce。ブラウザ経路は対象外
                    // (今回観測したのはアプリ内 WebView の release/debuggable の組み合わせだけ)
                    warnWebViewDOMFallbackOnce(package: package)
                    // **stderr の警告は1回でも、木には毎回申告する**(iOS の in-app と同じ
                    // `dom-unread` + note。DSL は注記 webview-unread と失敗文言、MCP は
                    // webViewUnreadNote で引用する = F25)。過渡(未診断)では申告しない
                    if let reason = WebViewDOMFallback.recordedReason(serial: serial ?? "default",
                                                                      package: package) {
                        snapshot.webViewPath = WebViewPath.domUnread
                        snapshot.note = WebViewDOMFallback.snapshotNote(packageID: package, reason: reason)
                    }
                }
            }
        }
        (lastTreeForegroundPackage, departedTreePackage) = Self.treeForegroundUpdate(
            previous: lastTreeForegroundPackage, departed: departedTreePackage, new: snapshot.sessionBundleID ?? currentPackage,
            appUnderTest: currentPackage)
        lastTreeHasWebView = readBrowserDOM || WebViewDOM.webViewElement(in: snapshot.elements) != nil
        lastTreeWebViewFrame = WebViewDOM.webViewFrame(in: snapshot.elements)
        lastURLBarValue = AndroidWebViewDOM.urlBarValue(in: snapshot.elements)
        if !webNumberRefs.isEmpty, let package = snapshot.sessionBundleID ?? currentPackage,
           AndroidWebViewDOM.browserSocketName(packageID: package) != nil {
            snapshot.elements = snapshot.elements.map { AndroidWebNumberField.withoutNameAsValue($0, known: webNumberNames) }
        }
        lastPageElements = lastTreeHasWebView ? snapshot.elements : []
        syncLocalState(from: snapshot)
        // IME は別プロセスの window でアプリの a11y ツリーに出ないため、オンデバイスのブリッジでは
        // 判定できずホスト側で dumpsys を引いて補う(AndroidForegroundWindows.keyboardVisible)。
        // dumpsys は固定費が大きいため毎 snapshot では叩かず、captureKeyboardStateOnNextSnapshot() で
        // 立てたときだけ払う(採らなかった snapshot は keyboardShown == nil = 不明のまま)
        if captureKeyboardOnNextSnapshot {
            captureKeyboardOnNextSnapshot = false
            // 失敗(非 0)の出力を解析すると「出ていない」と確定してしまう = 不明(nil)のまま残す
            if let dumpsys = try? adbAnswering(["shell", "dumpsys", "window", "windows"]), dumpsys.status == 0 {
                snapshot.keyboardShown = AndroidForegroundWindows.keyboardVisible(dumpsys: dumpsys.output)
            }
        }
        return snapshot
    }

    public func captureKeyboardStateOnNextSnapshot() {
        captureKeyboardOnNextSnapshot = true
    }

    public func raiseElementLimitOnNextSnapshot(_ max: Int?) {
        pendingElementLimit = max
    }

    /// システムロケールの永続変更(ブリッジ /locale。ブート完了後に呼ぶこと)。
    /// 既に一致していれば changed=false の no-op(フレームワーク再起動なし)
    public func setDeviceLocale(_ locale: String) async throws -> BridgeClient.DeviceLocaleResponse {
        try await withBridge { try await $0.setDeviceLocale(locale) }
    }

    public func tap(ref: Int) async throws {
        beginAction()
        restoreStateIfNeeded()
        guard let center = refCenters[ref] else {
            throw DriverError.staleRef(detail: "unknown reference number [\(ref)]; nothing was sent — take a snapshot first")
        }
        try refuseIfStepExpectationContradicts(ref)
        try await refuseIfThePageMovedTheTarget(lastPageElements.first { $0.ref == ref }, x: center.x, y: center.y)
        typedSinceLastTap = false
        try await guardedTouch { try await $0.tap(x: center.0, y: center.1, guardRef: ref) }
        departedTreePackage = nil
    }

    /// ref の手は guardRef を添えて撃つ = ブリッジが注入の直前に要素を読み直し、点に居なければ撃たずに断る。
    /// 断られた回は次の読みをキャッシュ迂回にする(a11y の知らせが来ていないと、引き直しが同じ古い枠を読み続ける)
    private func guardedTouch(_ touch: (BridgeClient) async throws -> Void) async throws {
        do {
            try await withBridge { try await touch($0) }
        } catch let error as DriverError {
            if case .staleRef = error { nextSnapshotBypassesCache = true }
            throw error
        }
    }

    /// ステップ実行器の期待(`RefExpectationScope`)を**自分の表**と照らし、食い違えば撃たずに断る。
    /// 内側の BridgeClient へは期待を外して渡す(呼び手が `withoutStepExpectation` で包む)—— あちらの表は DOM の差し込み前で、
    /// DOM の ref は `bridgeRef` で別の番号へ写るので、照らすと誤って断る
    func refuseIfStepExpectationContradicts(_ ref: Int?) throws {
        guard let ref, let expected = RefExpectationScope.expected, let latest = refExpectationTable[ref],
              RefExpectationScope.contradicts(expected, latest: latest) else { return }
        throw DriverError.staleRef(detail: RefExpectationScope.refusalDetail(ref: ref, expected: expected, latest: latest))
    }

    func withoutStepExpectation<T>(_ body: () async throws -> T) async rethrows -> T {
        try await RefExpectationScope.$expected.withValue(nil) { try await body() }
    }

    public func tap(x: Double, y: Double) async throws {
        beginAction()
        try await refuseIfThePageMovedTheTarget(AndroidPagePositionCheck.element(at: x, y, in: lastPageElements), x: x, y: y)
        typedSinceLastTap = false
        try await withBridge { try await $0.tap(x: x, y: y) }
        // 離れた先で操作を届けた = 利用者がそのアプリで続けている(リンクで開いたブラウザ・ランチャーから別のアプリ)。
        // 残すと、そこで焦点なしに落ちた文が「離れた側が前面に居ない・落ちたかも」と事実と逆を言う
        departedTreePackage = nil
    }

    public func swipe(_ direction: FTSwipeDirection) async throws {
        beginAction()
        notePageMayMove()
        try await withBridge { try await $0.swipe(direction) }
    }

    /// 用途つき版。**Android は用途でジェスチャが変わる**(edge は強いフリング)ので、
    /// 既定実装に落として用途を捨ててはいけない。
    ///
    /// **端送り(edge)で中身が WebView なら、スワイプを1本も撃たずに CDP で飛ばす**
    /// (`AndroidWebViewDOM.scrollToEdge`。実測 28ms)。Android のスワイプは1本 ≒ 6 行しか
    /// 進まないので、長文では往復回数がそのまま所要になる(受け手の実文書で 19.2s)。
    /// iOS の in-app が `contentOffset` で同じことをしているのと揃える。
    /// **飛ばせなければ通常のジェスチャへ落ちる**(判定は1インスタンスにつき1回だけ試す)
    public func swipe(_ direction: FTSwipeDirection, intent: FTSwipeIntent,
                      path: FTSwipePath?) async throws {
        beginAction()
        notePageMayMove()
        atEdgeOnLastSwipe = nil
        if intent == .edge, await webViewJumpToEdge(direction, path: path) { return }
        // **ドラッグより先に a11y のスクロール操作で送る**: ドラッグは端を越えた余りが入れ子の親
        // (SwipeRefreshLayout 等)へ渡り、上端へ戻す最後の1本が引っ張って更新になる。
        // 「もう端」は atEdge で受ける(撃つとその1本が更新を引く)。**動かしたことは申告しない**
        // (AX の受理は端でも起きる = reachedEdgeOnLastSwipe は nil のまま。ホストの署名で判定する)
        if intent == .edge, let stroke = edgeStroke(direction, path: path) {
            let answer = try await withBridge {
                // 始点 = 指を置く容器の内側(path なしは画面中央 = ホストの scrollContainerElement と同じ点)
                try await $0.scrollAction(finger: direction, x: stroke.fromX, y: stroke.fromY)
            }
            // a11y の操作の直後はキャッシュのノードが送れる向きを古いまま持つことがある。次の端の判定
            // (ScrollActionAvailability)が古い申告で「もう端」と誤らないよう、次の1枚だけ迂回する
            if answer.atEdge == true || answer.performed { nextSnapshotBypassesCache = true }
            // 入れ子の容器へ代わりに送った事実(ブリッジの note)。lastActionNote の合流先(type の注記と同じ控え)へ
            if let note = answer.note { pendingTypeNote = note }
            if answer.atEdge == true {
                atEdgeOnLastSwipe = true
                return
            }
            if answer.performed { return }
        }
        if intent == .edge, let stroke = edgeStroke(direction, path: path) {
            let note = pendingTypeNote   // drag は操作の始まりで注記を消すので、この送りの注記を持ち越す
            try await drag(fromX: stroke.fromX, fromY: stroke.fromY,
                           toX: stroke.toX, toY: stroke.toY,
                           pressSeconds: 0, durationSeconds: Self.edgeStrokeSeconds)
            pendingTypeNote = note
            return
        }
        try await withBridge { try await $0.swipe(direction, intent: intent, path: path) }
    }

    /// 端送りのストローク。**ブリッジの `/swipe` ではなく drag(注入器直結)で撃つ**理由は2つ:
    ///
    /// - **1本で進む距離が違う**(実測・40 行リスト): `/swipe`(画面比 0.4 + fling)は
    ///   1本 **約 6 行**しか進まないのに、中央→端のストローク(0.25s)は **14 行**進む。
    ///   端送りは往復回数がそのまま所要になるので、ここが倍違うと所要も倍違う
    /// - **`/swipe` はブリッジ内で静穏を待ってから返す**(中央値 233ms)。ホストも同じ整定を
    ///   待つので二重になる。drag 経路はブリッジを通らないため、待ちはホストの1回だけになる
    ///
    /// **探索(search)には使わない** —— 1回の移動量がビューポートを超えると要素を飛び越す。
    /// 端送りは行き過ぎても端で止まるので安全(PT-3.16 と同じ線引き)
    private func edgeStroke(_ direction: FTSwipeDirection,
                            path: FTSwipePath?) -> FTSwipePath? {
        Self.edgeStroke(direction, path: path, screen: screen)
    }

    /// 上のストロークの決め方(I/O 抜き・単体テスト対象)
    static func edgeStroke(_ direction: FTSwipeDirection, path: FTSwipePath?,
                           screen: FTRect) -> FTSwipePath? {
        if let path { return path }   // 領域指定はホストが計算済み(ScrollGeometry)
        // 画面の大きさが分からないとき(snapshot 前)は ScrollGeometry が nil を返し、
        // 呼び手は通常の /swipe へ落ちる。**ここで別途ガードしない**(同じ判定を2箇所に置くと、
        // 変異テストで「殺せない条件」として残るだけで何も守らない)
        // ホストが始点の下を確かめる軌跡(`StepExecutor.avoidingPickerWheelStart`)と同じ定義を使う
        return ScrollStartCover.androidDefaultSwipePath(finger: direction, intent: .edge, screen: screen)
    }

    /// 端送りストロークの所要(秒)。**flick の既定と同じ値**にしてある ——
    /// この値で「1本 14 行」を実測した(短くすると距離が伸びる可能性はあるが、
    /// PT-3.16 の較正をやり直す話になるので別立て)
    private static let edgeStrokeSeconds: Double = FlowStep.defaultFlickDurationSeconds

    /// CDP でページを端まで飛ばせたか。**使えないと分かったら以後は試さない**
    /// (ネイティブ画面で毎回 adb のソケット探索を払わないため。アプリが変わればやり直す)
    private func webViewJumpToEdge(_ direction: FTSwipeDirection, path: FTSwipePath?) async -> Bool {
        guard let package = lastTreeForegroundPackage ?? currentPackage,
              let route = AndroidWebViewDOM.edgeJumpRoute(package: package, path: path, webViewFrame: lastTreeWebViewFrame,
                                                          browserDOMEnabled: AndroidWebViewDOM.isBrowserDOMEnabled,
                                                          appWebViewDOMEnabled: AndroidWebViewDOM.isAppWebViewDOMEnabled),
              AndroidWebViewDOM.shouldJumpToEdge(treeHasWebView: lastTreeHasWebView,
                                                 unavailableFor: webViewEdgeJumpUnavailableFor,
                                                 package: package) else { return false }
        let outcome = await AndroidWebViewDOM.scrollToEdge(
            serial: serial ?? "", packageID: package, route: route,
            finger: direction, urlBarValue: lastURLBarValue, adb: { try self.adbForDOM($0) })
        switch outcome {
        case .unavailable:
            webViewEdgeJumpUnavailableFor = package
            return false
        case .noRoom:
            // スクロール余地が無いページ。使えないわけではないので無効化せず、この回だけ通常のスワイプへ
            return false
        case .jumped(let moved):
            // **動かなかった = もう端**。ホストはこれを受けて署名の2回不変を待たずに切り上げる
            atEdgeOnLastSwipe = !moved
            return true
        }
    }

    /// 前面のブラウザのページに、払って動く物があるか(`AppDriver.webPageEdge`)。自作アプリの WebView は申告を DOM から作り直すので聞かない
    public func webPageEdge(toward finger: FTSwipeDirection, motionSeconds: Double) async -> WebPageEdgeReply? {
        guard lastTreeHasWebView, let package = lastTreeForegroundPackage ?? currentPackage,
              let route = AndroidWebViewDOM.edgeJumpRoute(package: package, path: nil, webViewFrame: lastTreeWebViewFrame,
                                                          browserDOMEnabled: AndroidWebViewDOM.isBrowserDOMEnabled,
                                                          appWebViewDOMEnabled: false) else { return nil }
        return await AndroidWebViewDOM.pageEdge(serial: serial ?? "", packageID: package, route: route, finger: finger, motionSeconds: motionSeconds,
                                                urlBarValue: lastURLBarValue, adb: { try self.adbForDOM($0) })
    }

    private func warnMultipleWebViewsOnce(package: String) {
        guard !warnedMultipleWebViews else { return }
        warnedMultipleWebViews = true
        ConsoleOut.err("\(package) shows more than one WebView; the DOM read cannot tell which page belongs to which, so the accessibility tree is used as is")
    }

    /// 直前の端送りで「もう端」と分かったか(`AppDriver.reachedEdgeOnLastSwipe`)
    public private(set) var atEdgeOnLastSwipe: Bool?
    /// 次の snapshot を1回だけキャッシュ迂回にする(a11y のスクロール操作の直後 = swipe の端送り参照・キーの操作の直後 = sendKeyevent 参照)
    var nextSnapshotBypassesCache = false
    /// 読み直しの後の素取得を確かめる控え(A11yCacheStalenessGuard)
    private var cacheStalenessGuard = A11yCacheStalenessGuard()
    public var reachedEdgeOnLastSwipe: Bool? { atEdgeOnLastSwipe }

    /// ダブルタップ・ピンチは**ブリッジ apk 経由だけ**(gRPC の道は作らない)。
    /// gRPC は `EmulatorController` = エミュレータ専用で実機に無く、一方 apk の
    /// `UiAutomation.injectInputEvent` は両方で動く。1操作の中で時間制約(ダブルタップ判定)や
    /// 多点の同期が要るので、実装を2本持つと差が出るところでもある
    public func doubleTap(x: Double, y: Double) async throws {
        beginAction()
        try await refuseIfThePageMovedTheTarget(AndroidPagePositionCheck.element(at: x, y, in: lastPageElements), x: x, y: y)
        guard let ref = DoubleTapTargetScope.ref, let center = refCenters[ref],
              abs(center.x - x) <= 1, abs(center.y - y) <= 1 else {
            return try await withBridge { try await $0.doubleTap(x: x, y: y) }
        }
        try await guardedTouch { try await $0.doubleTap(x: x, y: y, guardRef: ref) }
    }

    /// 指の置き方は `FTCore.PinchGesture.android` が決める(ブリッジは経路を再生するだけ)。`frame == nil`(対象未指定)は画面全体を対象にする —— Android は identifier を
    /// 読まないので iOS の「アプリ全体の要素ピンチ」に相当する縮退先を持たず、常に座標が要る。
    /// **画面サイズは直近 snapshot のキャッシュを使う**(`screen`)——ゼロ(未取得)のときだけ
    /// 1回 snapshot して埋める(呼ぶたびに撮ると snapshot 分のコストを毎回払う)
    public func pinch(frame: FTRect?, identifier: String?, scale: Double,
                      durationSeconds: Double) async throws {
        beginAction()
        var target = frame ?? screen
        if target.width <= 0 || target.height <= 0 {
            target = try await snapshot().screen
        }
        let fingers = try PinchGesture.android(frame: target, scale: scale,
                                               durationSeconds: durationSeconds)
        try await withBridge {
            try await $0.pinch(request: PinchRequest(
                scale: scale, durationSeconds: durationSeconds, frame: target, identifier: identifier,
                fingers: fingers))
        }
    }

    /// NumberPicker を値で合わせる。ブリッジは1段送って値を読み直すだけで、止める判断は `PickerValueLoop`(観測できる事象だけ)。
    /// 失敗は止まった値を言う 422。`frame` / `identifier` は iOS 用で読まない
    public func setPickerValue(ref: Int, frame: FTRect, identifier: String?, currentValue: String?,
                               value: String) async throws -> PickerValueOutcome {
        beginAction()
        // まず入力欄へ打ち、合わなければ1段ずつ送る(`PickerValueLoop.typingFirst`)
        do {
            return try await PickerValueLoop.typingFirst(start: currentValue, wanted: value, type: { wanted in
                let res = try await self.withBridge { try await $0.pickerType(ref: ref, value: wanted) }
                return (res.typed, res.value)
            }, step: { direction in
                try await self.withBridge { try await $0.pickerStep(ref: ref, direction: direction) }
            })
        } catch let failure as PickerValueLoop.Failure {
            throw DriverError.badResponse(status: 422, body: failure.description)
        }
    }

    /// スライダーを値で合わせる。まず ACTION_SET_PROGRESS で直接置き(View の SeekBar・Material・Compose・RN が持つ)、
    /// 持たない(Flutter は送りだけ)か置いても合わなかったら1段ずつ送って合わせる(`SliderValueLoop`)。`frame` / `identifier` は iOS 用
    public func setSliderValue(ref: Int?, frame: FTRect, area: FTRect, identifier: String?, currentValue: String?,
                               value: Double) async throws -> SliderValueOutcome {
        beginAction()
        // 既に合っていれば撃たない(同じ値への SET_PROGRESS は値が変わらず、ブリッジが読み直しの上限まで待つ)
        if let now = currentValue, SliderValueMatch.matches(current: now, wanted: value) {
            return SliderValueOutcome(value: now, steps: 0)
        }
        // Android のブリッジは ref で撃つ。別の木の番号しか無い呼び出しは Android には来ない(inapp-boost は iOS だけ)が、来たら撃たない
        guard let ref else {
            throw DriverError.badResponse(status: 501, body: "setting a slider on Android needs the tree's ref; nothing was sent")
        }
        let before = lastSliders
        let set = try await withBridge { try await $0.sliderSet(ref: ref, value: value, area: area) }
        if set.supported, set.performed, let read = set.value, SliderValueMatch.matches(current: read, wanted: value) {
            let direct = SliderValueOutcome(value: read, steps: 1)
            try await requireSliderHeld(direct, frame: frame, area: area, identifier: identifier, wanted: value, before: before)
            return direct
        }
        // 置けたが合わなかった(範囲の外・刻みに丸められた)回は、その値から送りで合わせ直す
        let start = set.supported && set.performed ? set.value : currentValue
        var sent = set.supported && set.performed
        var reached = start
        do {
            var outcome = try await SliderValueLoop.byStepping(start: start, wanted: value) { direction in
                do {
                    let result = try await self.withBridge { try await $0.sliderStep(ref: ref, direction: direction, area: area) }
                    if result.performed {
                        sent = true
                        reached = result.value
                    }
                    return result
                } catch let refusal as DriverError where sent {
                    guard let detail = Self.sliderStepRefusal(refusal) else { throw refusal }
                    throw DriverError.badResponse(status: 422, body: SliderValueLoop.refusedAfterMoving(
                        before: currentValue, now: reached, refusal: detail))
                }
            }
            if set.supported { outcome.steps += 1 }
            try await requireSliderHeld(outcome, frame: frame, area: area, identifier: identifier, wanted: value, before: before)
            return outcome
        } catch let failure as SliderValueLoop.Failure {
            // 値を置く操作も送る操作も持たない(タッチだけで値を決める自前の View = 実測)= このブリッジでは動かせない。
            // 501 で返すと呼び手(実行器・MCP)が帯の上のタップで合わせる(SliderTapPosition)
            if case .notPerformed = failure, !set.supported {
                throw DriverError.badResponse(status: 501, body: failure.description)
            }
            let moved = set.supported && set.performed
                ? SliderValueLoop.movedBySetNote(before: currentValue, after: set.value) ?? "" : ""
            throw DriverError.badResponse(status: 422, body: failure.description + moved)
        }
    }

    /// 置いた直後の値が落ち着いた後も保たれているか(帯のタップの経路と同じ `SliderTapPosition.heldFailure`)。保たれていなければ 422
    private func requireSliderHeld(_ outcome: SliderValueOutcome, frame: FTRect, area: FTRect, identifier: String?,
                                   wanted: Double, before: [ElementInfo]) async throws {
        if let failure = try await SliderTapPosition.rereadHeldFailure(driver: self, reported: outcome, frame: frame, area: area,
                                                                       identifier: identifier, wanted: wanted, before: before) {
            throw DriverError.badResponse(status: 422, body: failure)
        }
    }

    /// ブリッジが何も撃たずに断った段か(422)。それ以外(通信の失敗など)は元のエラーのまま出す
    static func sliderStepRefusal(_ error: DriverError) -> String? {
        switch error {
        case .staleRef(let detail): return detail
        case .badResponse(status: 422, body: let body): return body
        default: return nil
        }
    }

    /// gesture も apk 経由だけ(doubleTap/pinch と同じ理由。多点の同期が要る)
    public func gesture(_ request: GestureRequest) async throws {
        beginAction()
        notePageMayMove()
        try await withBridge { try await $0.gesture(request) }
    }

    /// apk の中で撮影して判定する(画像はホストへ出さない)。HTTP の待ちは呼び手の `timeoutSeconds`
    public func prepareResponseMeasurement(quietMs: Int, timeoutMs: Int, observeMs: Int) async throws -> ResponsePrepareResult {
        try await withBridge { try await $0.responsePrepare(quietMs: quietMs, timeoutMs: timeoutMs, observeMs: observeMs) }
    }

    public func fetchResponseObservation(firstDownTimeMs: Int) async throws -> ResponseObservation {
        try await withBridge { try await $0.responseObservation(firstDownTimeMs: firstDownTimeMs) }
    }

    public func stopResponseObservation() async throws {
        try await withBridge { try await $0.responseObservationStop() }
    }

    public func collectResponseMeasurement() async throws -> ResponseCollectResult {
        try await withBridge { try await $0.responseCollect() }
    }

    public func waitForSettle(_ request: WaitForSettleRequest,
                              timeoutSeconds: Double) async throws -> WaitForSettleResponse {
        try await withBridge(readOnly: true) { try await $0.waitForSettle(request, timeoutSeconds: timeoutSeconds) }
    }

    /// Waits inside the bridge until the app's accessibility events have been quiet (up to `capSeconds`). Read-only.
    public func waitForQuiet(capSeconds: Double) async throws -> QuietResponse {
        try await withBridge(readOnly: true) { try await $0.waitForQuiet(capSeconds: capSeconds) }
    }

    // MARK: - Rotation (host-side adb; no bridge route — adb already does this without one)

    /// Captured only on this driver instance's first `rotate(to:)` call (nil = not used yet, or
    /// already restored). Auto-rotate must be off for `user_rotation` to stick, so both settings
    /// are captured/restored together, user_rotation before accelerometer_rotation (writing
    /// accelerometer back to auto=1 first would let physical/simulated tilt override the angle).
    var originalRotationSettings: (userRotation: Int, accelerometerRotation: Int)?

    /// 2点間ドラッグ。**ブリッジの `/gesture`(1本指)で、端末の中で撃つ**(DR-186。DR-73 の gRPC を座標ドラッグについて狭めた)。
    /// ブリッジは出来事に予定の時刻(開始 + t)を付けるので、送るのが遅れても Android が見積もる離す直前の速さは予定どおり。
    /// gRPC はホストから実時間で送るので、ホストの負荷で払いが伸びて速さが落ち、速さで決める部品(払って消す等)が戻った
    /// (E2EX-Android の行を払って消すシナリオ: 0.3 秒の払いが 0.51 秒に伸びた回だけ赤。同じ負荷で gRPC 80 回中 3 回赤・ブリッジ 0 回、所要は中央値 0.95 秒対 0.86 秒)。
    /// 座標は表示の座標のまま(ブリッジが表示の座標で撃つ = 回転の読み取りが要らない)。実機も同じ道。
    /// pressSeconds は対応がなく未使用。durationSeconds を duration(ms)へ変換し
    /// 50〜60000ms(= `BridgeAPI.gestureSecondsCeiling`)にクランプ。**方針の判定
    /// (既定10秒・maxGestureSeconds での上書き)はホスト側の StepExecutor / ArgumentBounds が持つ**
    /// ので、ここは絶対上限の最後の砦(丸め先が絶対上限より低いと、上書きした長押しがここで
    /// 短く切られて誤った成功になる → MN-49.1)。
    public func drag(fromX: Double, fromY: Double, toX: Double, toY: Double,
                     pressSeconds: Double, durationSeconds: Double) async throws {
        beginAction()
        notePageMayMove()
        let durationMs = min(max(Int((durationSeconds * 1000).rounded()), 50),
                             Int(BridgeAPI.gestureSecondsCeiling * 1000))
        let fromXi = try Self.checkedInt32(fromX, field: "fromX")
        let fromYi = try Self.checkedInt32(fromY, field: "fromY")
        let toXi = try Self.checkedInt32(toX, field: "toX")
        let toYi = try Self.checkedInt32(toY, field: "toY")
        try await requireDeviceAnswersOffPool()
        let request = Self.dragGestureRequest(fromX: Double(fromXi), fromY: Double(fromYi), toX: Double(toXi), toY: Double(toYi),
                                              durationMs: durationMs, densityPxPerDp: pointScale,
                                              comesToRest: RestingDrag.requested)
        try await withBridge { try await $0.gesture(request) }
    }

    /// 1本指のドラッグの経路(純粋)。短くて遅いドラッグが長押しと読まれないよう、slop を越えるのが長押しのしきい値に近いときは
    /// 最初の区間を速める点を足す(`EmulatorGrpcSession.leadInPlan` と同じ計画 = OI-168 ⑥。ブリッジは点の間を時刻どおりに補間する)
    /// `comesToRest` = 慣性を残さずに終える形を頼まれた(`RestingDrag.requested`)。一定の遅さより短く撃てるなら減速の形
    /// (`RestingDrag.points`)で撃ち、短くならなければ下の一定の速さのまま
    static func dragGestureRequest(fromX: Double, fromY: Double, toX: Double, toY: Double,
                                   durationMs: Int, densityPxPerDp: Double, comesToRest: Bool) -> GestureRequest {
        if comesToRest, let rested = RestingDrag.points(fromX: fromX, fromY: fromY, toX: toX, toY: toY, linearDurationMs: durationMs) {
            return GestureRequest(fingers: [GestureFinger(points: rested)])
        }
        let distance = ((toX - fromX) * (toX - fromX) + (toY - fromY) * (toY - fromY)).squareRoot()
        var points = [GesturePoint(x: fromX, y: fromY, t: 0)]
        if let lead = EmulatorGrpcSession.leadInPlan(distancePx: distance, durationMs: durationMs, densityPxPerDp: densityPxPerDp) {
            let f = lead.px / distance
            points.append(GesturePoint(x: fromX + (toX - fromX) * f, y: fromY + (toY - fromY) * f, t: Double(lead.ms) / 1000))
        }
        points.append(GesturePoint(x: toX, y: toY, t: Double(durationMs) / 1000))
        return GestureRequest(fingers: [GestureFinger(points: points)])
    }

    /// 表示の座標 → gRPC タッチの座標(`AndroidTouchRotation`)。回転は撃つ直前の `dumpsys window displays` から引く
    /// (アプリ・OS が回すので控えない。約 0.13 秒)。読めない・範囲外なら nil = gRPC を撃たず adb で撃つ
    func nativeTouchPoint(x: Int32, y: Int32) async -> (x: Int32, y: Int32)? {
        let driver = UncheckedTransfer(self)
        let dump = try? await Self.offCooperativePool {
            try driver.value.adbAnswering(["shell", "dumpsys", "window", "displays"]).outputIfSucceeded
        }
        guard let dump else { return nil }
        let state = AndroidDisplayRotation.parse(dump)
        guard let rotation = state.rotation, let natural = state.naturalSize else { return nil }
        return AndroidTouchRotation.nativePoint(x: x, y: y, rotation: rotation, natural: natural)
    }

    /// 座標は `ArgumentBounds` で `.unbounded` なので桁外れの値(`1e308`)が DSL/MCP/ライブ操作から
    /// 届きうる。`Int32(x.rounded())` はそこで **trap してプロセスごと落ちる** —— 整数へ畳む最後の砦
    /// なので投げる側に倒す(呼び手の `isPointOnScreen` は先に断れる分の入口でしかない)
    static func checkedInt32(_ value: Double, field: String) throws -> Int32 {
        let rounded = value.rounded()
        guard rounded.isFinite, let converted = Int32(exactly: rounded) else {
            throw DriverError.badResponse(status: 422,
                body: "\(field) is out of range for this device: \(value)")
        }
        return converted
    }

    public func press(ref: Int, duration: Double) async throws {
        beginAction()
        restoreStateIfNeeded()
        guard let center = refCenters[ref] else {
            throw DriverError.staleRef(detail: "unknown reference number [\(ref)]; nothing was sent — take a snapshot first")
        }
        try refuseIfStepExpectationContradicts(ref)
        // tap(ref:) と同じくホスト側で座標解決してブリッジへは x/y で送る(ブリッジ再起動で
        // ブリッジ側 ref 表だけが消えてもずれない。注入経路は InputInjector.press のまま)。
        // ブリッジ v8 以降が前提(v7 は /press が ref 必須。probe の版照合で自動更新される)
        try await refuseIfThePageMovedTheTarget(lastPageElements.first { $0.ref == ref }, x: center.x, y: center.y)
        try await guardedTouch { try await $0.press(x: center.x, y: center.y, duration: duration, guardRef: ref) }
    }

    /// 座標ロングプレス。gRPC タッチ(down→保持→up)優先・同一点 input swipe フォールバック。
    /// クランプは `drag` と同じ 60000ms(絶対上限)が最後の砦
    public func press(x: Double, y: Double, duration: Double) async throws {
        beginAction()
        try await refuseIfThePageMovedTheTarget(AndroidPagePositionCheck.element(at: x, y, in: lastPageElements), x: x, y: y)
        let durationMs = min(max(Int((duration * 1000).rounded()), 300),
                             Int(BridgeAPI.gestureSecondsCeiling * 1000))
        let xi = try Self.checkedInt32(x, field: "x")
        let yi = try Self.checkedInt32(y, field: "y")
        try await requireDeviceAnswersOffPool()
        if let serial, let native = await nativeTouchPoint(x: xi, y: yi),
           try await Self.gestureFinished(
            EmulatorControl.longPress(serial: serial, x: native.x, y: native.y, durationMs: durationMs),
            verb: "long-press", context: androidContext()) {
            return
        }
        let px = String(xi)
        let py = String(yi)
        let pressArgs = ["shell", "input", "swipe", px, py, px, py, String(durationMs)]
        let driver = UncheckedTransfer(self)
        let result = try await Self.offCooperativePool { try driver.value.adb(pressArgs) }
        guard result.status == 0 else {
            if let cut = Self.shellInputCutOff(result, verb: "long-press", context: androidContext()) { throw cut }
            throw DriverError.badResponse(status: Int(result.status),
                body: "long-press failed: \(result.tail)")
        }
    }

    /// 座標指定の hold。**必ずブリッジの /hold を使う** —— 上の `press(x:y:duration:)` の
    /// gRPC/adb 経路は指を離すのがこのメソッドの呼び出し元(ホスト)なので、押している間だけ出る
    /// 部品を検証する余地が無い。ブリッジが `duration` 秒後に自分で離す(AndroidRunner の
    /// BridgeRouter.handleHold)。座標は JSON で Double のまま渡す(Int32 への畳み込みは
    /// この経路には無い ——判定はブリッジ側)
    public func hold(x: Double, y: Double, duration: Double) async throws {
        beginAction()
        try await withBridge { try await $0.hold(x: x, y: y, duration: duration) }
    }

    public func screenshot() async throws -> Data {
        let device = try await withBridge(readOnly: true) { try await $0.screenshot() }
        return await webViewComposited(device) ?? device
    }

    /// **端末のキャプチャが WebView の層を取り逃したときだけ**、CDP から撮ったページ画像を
    /// その領域へ貼って返す(何が起きているかと実測は WebViewShotComposite の冒頭)。
    /// 貼れない・貼る必要が無いときは nil = 端末の画像をそのまま使う。
    ///
    /// 順序は**安い順**: ①画像に全幅の大きな1色の帯があるか(数ミリ秒。通常の画面はここで終わる)
    /// → ②木を読んで `webView` の矩形を採る → ③CDP でページを撮る → ④貼れる形なら貼る。
    ///
    /// **貼る位置は木の `webView` ノードを優先し、無ければ帯**(受け手報告で修正)。
    /// 帯だけで決めると、**アプリの chrome ごと写らずに画面全体が1色になる端末**では
    /// 帯 = 画面全体になり、ページ画像と縦横比が合わず**1枚も貼れない**。
    /// ノードがあれば「どこからどこまでが WebView か」が分かるので、その矩形へ貼る。
    /// ノードが出ないことも実際にある(同じ画面で「木に居る/居ない」の両方を実測)ので、
    /// その場合だけ帯へ落ち、**縦横比がほぼ一致するときに限って**貼る
    private func webViewComposited(_ devicePNG: Data) async -> Data? {
        guard AndroidWebViewDOM.isAppWebViewDOMEnabled,
              let base = WebViewShotComposite.cgImage(fromPNG: devicePNG),
              let band = WebViewShotComposite.largestUniformBand(base) else { return nil }
        let snapshot = try? await snapshot()
        guard let package = snapshot?.sessionBundleID ?? currentPackage,
              WebViewShotComposite.canFillFromApp(packageID: package) else { return nil }
        // 木の webView ノード(あれば正確な矩形)。無ければ帯で代用する
        let node = snapshot.flatMap { WebViewDOM.webViewElement(in: $0.elements) }
        let nodeRect = snapshot.flatMap { tree -> CGRect? in
            guard let node else { return nil }
            return WebViewShotComposite.imageRect(
                frame: (node.frame.x, node.frame.y, node.frame.width, node.frame.height),
                screen: (tree.screen.width, tree.screen.height),
                imageWidth: base.width, imageHeight: base.height)
        }
        // 写っている WebView には貼らない(帯は別の場所の余白のこともある)
        if let nodeRect, !WebViewShotComposite.looksUncaptured(base, rect: nodeRect) { return nil }
        guard let pagePNG = await AndroidWebViewDOM.capturePagePNG(
                serial: serial ?? "", packageID: package, route: .appWebView,
                webViewLabel: node?.label, urlBarValue: nil, adb: { try self.adbForDOM($0) }),
              let overlay = WebViewShotComposite.cgImage(fromPNG: pagePNG),
              let rect = WebViewShotComposite.pasteRect(
                in: nodeRect ?? band, pageWidth: overlay.width, pageHeight: overlay.height,
                known: nodeRect != nil) else {
            warnBlankCaptureOnce(package: package, hasWebViewNode: nodeRect != nil)
            return nil
        }
        return WebViewShotComposite.composite(base: base, overlay: overlay, rect: rect)
    }

    /// 補えなかったことを serial ごとにプロセスで1回だけ知らせる(毎枚出すと騒がしい)。
    /// **木に webView ノードが無く devtools ソケットも無いときは案内しない**
    /// (`WebViewShotComposite.warrantsBlankCaptureWarning`) —— WebView が居る証拠がどこにも
    /// 無い形は遷移中の一様フレームか素の画面で、案内しても読み手は選べない。**このとき印は
    /// 付けない**(`markBlankCaptureWarned` を呼ばない)ので、後で本物の WebView 画面が
    /// 同じ serial で失敗すればそちらは案内できる。
    /// 文言と切り分け方は WebViewShotComposite.blankCaptureWarning、
    /// once の置き場が static である理由は hasWarnedBlankCapture
    private func warnBlankCaptureOnce(package: String, hasWebViewNode: Bool) {
        let serial = serial ?? "default"
        guard !WebViewShotComposite.hasWarnedBlankCapture(serial: serial) else { return }
        // 理由の引き直しは once の内側 = serial ごとに adb 1往復だけ
        let reason: WebViewShotComposite.BlankCaptureReason
        switch AndroidWebViewDOM.appSocketResolution(packageID: package, adb: { try self.adbForDOM($0) }) {
        case .socket: reason = .captureFailed
        case .noWebView: reason = .noDevtoolsSocket
        case .appNotRunning: reason = .appNotRunning
        case .ambiguous(let names): reason = .undetermined("several candidate sockets: \(names.joined(separator: ", "))")
        case .unavailable: reason = .undetermined("adb could not list the sockets")
        }
        guard WebViewShotComposite.warrantsBlankCaptureWarning(
                hasWebViewNode: hasWebViewNode, reason: reason) else { return }
        WebViewShotComposite.markBlankCaptureWarned(serial: serial)
        let text = WebViewShotComposite.blankCaptureWarning(
            serial: serial, hasWebViewNode: hasWebViewNode, reason: reason)
        ConsoleOut.err(text)
    }

    /// DOM 読みが取れず a11y へ黙って落ちていたのを、**端末の事実で決まる理由に限って**
    /// (serial, package) ごとにプロセスで高々1回知らせる。過渡(WebView 未生成・タブ未選択)では
    /// 黙る。判定・文言・メモは WebViewDOMFallback。メモが static である理由は
    /// WebViewShotComposite.hasWarnedBlankCapture と同じ
    private func warnWebViewDOMFallbackOnce(package: String) {
        let serial = serial ?? "default"
        guard WebViewDOMFallback.needsDiagnosis(serial: serial, package: package) else { return }
        // 診断は結論が出るまで miss ごとに adb 1往復(結論が出たらメモして以後払わない)
        let resolution = AndroidWebViewDOM.appSocketResolution(
            packageID: package, adb: { try self.adbForDOM($0) })
        guard WebViewDOMFallback.isConclusive(resolution) else { return }
        WebViewDOMFallback.markDiagnosed(serial: serial, package: package)
        // debuggable の事実はソケットが無いときだけ要る(ここだけ、もう1往復)
        var system: Bool? = nil
        var app: Bool? = nil
        if case .noWebView = resolution,
           let command = WebViewDOMFallback.probeCommand(packageID: package),
           let output = try? adbForDOM(command) {
            (system, app) = WebViewDOMFallback.parseProbe(output)
        }
        guard let reason = WebViewDOMFallback.reason(
            resolution: resolution, systemDebuggable: system, appDebuggable: app) else { return }
        WebViewDOMFallback.rememberReason(reason, serial: serial, package: package)
        let text = WebViewDOMFallback.warning(serial: serial, packageID: package, reason: reason)
        ConsoleOut.err(text)
    }

    /// 引数なしの `terminate()` が止める相手(nil = 何も送らずに戻る)
    public var recordedPackage: String? {
        restoreStateIfNeeded()
        return currentPackage
    }

    public func terminate() async throws {
        restoreStateIfNeeded()
        if let package = currentPackage {
            // currentPackage は永続化した状態ファイルからも戻るので、launch で検めた後でも埋める前に見る
            try AndroidPackageName.require(package)
            // 動いていないアプリの force-stop も 0 を返すので、非 0 は adb 自体の失敗(デバイスが居ない等)
            let result = try adbAnswering(["shell", "am", "force-stop", package])
            guard result.status == 0 else {
                throw DriverError.badResponse(status: Int(result.status),
                    body: "failed to stop \(package): \(result.tail)")
            }
            currentPackage = nil
            persistState()  // 消さないと別プロセスの再 terminate が古い package を force-stop する
        }
    }

    /// **指定したパッケージを force-stop する**(`terminate()` は状態ファイルに残った前回の起動先を止めるので、
    /// このセッションで起動していないアプリを名指しした ft_terminate が別のアプリを止めていた)。
    /// セッションのアプリを止めたときは控えも消す
    public func terminate(bundleID package: String) async throws {
        try AndroidPackageName.require(package)
        let result = try adbAnswering(["shell", "am", "force-stop", package])
        guard result.status == 0 else {
            throw DriverError.badResponse(status: Int(result.status),
                body: "failed to stop \(package): \(result.tail)")
        }
        restoreStateIfNeeded()
        if currentPackage == package {
            currentPackage = nil
            persistState()
        }
    }

}
