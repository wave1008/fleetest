// シミュレータのアプリに dylib 注入した in-app ブリッジを駆動する AppDriver 実装。
// launch/terminate は simctl 再起動+注入(自己再起動できないため)、他は HTTP で
// BridgeClient に委譲する。HTTP プロトコルは XCUITest ブリッジと同一なので委譲でよい。

import Foundation
import FTCore

public final class InAppDriver: AppDriver {
    private let client: BridgeClient
    private let launcher: InAppLauncher
    /// "booted" は nil(AppUIFrameworkQuery の simctl の宛先にしない)
    private let simulatorUDID: String?
    /// 実機の UDID(devicectl の生死照会の宛先)。Simulator なら nil
    private let physicalUDID: String?
    // terminate() は bundleID を取らないため、直近 launch のものを使う
    private var lastBundleID: String?
    private var lastLaunchTimingValue: LaunchTiming?
    /// このセッションが terminate を撃ってから launch していない間 true(接続断の帰属 = `AppFate.stoppedBySession`)
    private var stoppedBySession = false
    /// 生死の照会の差し替え口(テスト用。nil なら simctl)
    var appRunningProbe: (@Sendable (String) async -> Bool?)?
    /// テスト用: terminate を撃った後の状態にする
    func setLastBundleIDForTest(_ id: String) { lastBundleID = id }
    func markStoppedForTest(bundleID: String) { lastBundleID = bundleID; stoppedBySession = true }

    /// **simulatorUDID を渡し切る**: install/uninstall/clearAppData は simctl 経路で、宛先を
    /// 知らないと `/status` に聞きに行く。in-app ブリッジは対象アプリのプロセス内に住むので、
    /// 前のシナリオがアプリを終了した直後の `removeApp` は「接続拒否」で落ちる
    /// (受け手報告: シナリオ先頭の removeApp が同じデバイスで連続して driver-unreachable)。
    /// "booted" は UDID ではないので渡さない(デバイスが複数 booted だと simctl の宛先として曖昧)
    /// `ownBundleID`: このシナリオで dylib を注入するアプリ(シナリオ経路だけが渡す)。**これと違うアプリの launch は断る** ——
    /// 断らないと別アプリへ同じ `FT_PORT` で注入して起動し、ポートを取り合った旧ブリッジが答えて裏のアプリを操作した。
    /// 別アプリの手順は、そのアプリの実行プロファイルで回す別のシナリオに置く
    private let ownBundleID: String?
    /// 失敗の案内の構成(実機かどうか)。`withCrashContext` が付け替えに使う
    private let context: DriverErrorContext

    public init(repoRoot: URL, udid: String, port: UInt16, ownBundleID: String? = nil,
                physical: Bool = false, appBundle: String? = nil, wired: Bool? = nil) {
        self.ownBundleID = ownBundleID
        self.context = DriverErrorContext(bridge: .iosInApp, physicalDevice: physical)
        let simulatorUDID = udid == "booted" ? nil : udid
        self.simulatorUDID = simulatorUDID
        self.physicalUDID = physical && udid != "booted" ? udid : nil
        // 実機は iproxy のループバック + token(台帳から推測)で到達する。シミュレータは従来どおりループバック直結
        self.client = physical
            ? BridgeClient(port: port, physicalUDID: udid, simulatorUDID: nil)
            : BridgeClient(port: port, simulatorUDID: simulatorUDID)
        self.launcher = InAppLauncher(repoRoot: repoRoot, udid: udid, port: port,
                                      physical: physical, appBundle: appBundle, wired: wired)
    }

    // launch/terminate だけ simctl(注入起動)

    public func launch(bundleID: String) async throws {
        if let refusal = Self.foreignLaunchRefusal(bundleID: bundleID, own: ownBundleID) { throw refusal }
        lastBundleID = bundleID
        stoppedBySession = false
        lastLaunchTimingValue = nil   // 失敗時に前回成功分の内訳を出さないための明示リセット
        uiFrameworkCache = nil        // 再注入先が変わり得るため判定も採り直す
        lastLaunchTimingValue = try await launcher.relaunch(bundleID: bundleID)
    }

    public func terminate() async throws {
        // launchApp を経ずに terminateApp が来る経路がある(afterEach だけで終了する等)。
        // その場合は**注入先アプリ**を対象にする: in-app ブリッジは対象アプリのプロセス内に
        // 常駐しているので、/status.sessionBundleID が「今動いているアプリ」の唯一の情報源。
        // ブリッジ無応答 = 対象アプリが既に居ない → 何もせず成功にする
        // (未起動 terminate を成功として扱う XCUITest 側 handleTerminate と同じ冪等性)
        var target = lastBundleID
        if target == nil { target = try? await client.status(timeout: 3).sessionBundleID }
        guard let bundleID = target else { return }
        try launcher.terminate(bundleID: bundleID)
        stoppedBySession = true
    }

    // 以下は in-app ブリッジへ HTTP 委譲(XCUITest と同一プロトコル)

    public func status() async throws -> StatusResponse { try await withCrashContext { try await client.status() } }
    @discardableResult
    public func install(packagePath: String) async throws -> String? {
        try await withCrashContext { try await client.install(packagePath: packagePath) }
    }
    public func uninstall(bundleID: String) async throws {
        try await withCrashContext { try await client.uninstall(bundleID: bundleID) }
        // 操作中のアプリを消すとプロセスごと消える = terminate と同じく「このセッションが止めた」(続く接続断をクラッシュと言わない)。
        // 別のアプリを消したときは操作中のアプリに影響しないので立てない
        noteUninstalled(bundleID: bundleID)
    }
    func noteUninstalled(bundleID: String) {
        if bundleID == lastBundleID { stoppedBySession = true }
    }
    /// in-app ブリッジは自分自身の active/bundleID しか知らないので、判定はブリッジ側の
    /// /appstate ハンドラに一本化してある(InAppBridge.handleAppState)。ここは HTTP 委譲のみ
    public func isAppForeground(bundleID: String) async throws -> Bool {
        try await withCrashContext { try await client.isAppForeground(bundleID: bundleID) }
    }
    // 観測4つは実装しない(既定の `.notAnswerable` = `DriverAnswers.iosInApp`): 自プロセスの外は見えず、
    // 自分の bundleID を「前面のアプリ」と名乗る根拠も無い(自分が active でない可能性がある)。判定は XCUITest 側が持つ
    /// **対象を先に採ってから自前で終了させる**: in-app ブリッジは対象アプリのプロセス内に
    /// 住むので、終了するとデバイス名を採れなくなる。また BridgeClient 側の終了は in-app では
    /// 501 で効かない(プロセス制御は launcher = simctl が唯一の経路)。
    /// 起動したまま消すとプロセスが持っている状態が書き戻るため、この順序が要る
    public func clearAppData(bundleID: String) async throws {
        let target = try await withCrashContext { try await client.simulatorTarget() }
        // 終了させるのは消す相手が操作中のアプリのときだけ(別のアプリ B を消すときに撃つと A を巻き添えにする。
        // 判定は BridgeClient と共有。B の確実な終了は clearAppDataOnSimulator の stopOnSimulator が持つ)
        // 失敗は飲む(XCUITest 側の BridgeClient.clearAppData と同じ): 止まったかは clearAppDataOnSimulator の stopOnSimulator が
        // 「Host is down」の撃ち直し込みで確かめ、止められなければ投げる。ここで投げるとその撃ち直しより前に赤になる
        let closesSession = BridgeClient.shouldCloseSessionBeforeClearing(sessionBundleID: lastBundleID, clearing: bundleID)
        if closesSession { try? await terminate() }
        try client.clearAppDataOnSimulator(bundleID: bundleID, target: target)
        // 消せた = stopOnSimulator が止まったと確かめた。terminate が投げた回もセッションのアプリは止まっている
        if closesSession { stoppedBySession = true }
    }
    /// URL(ディープリンク)を配送する。**`simctl openurl` は環境変数を渡せない**ため、
    /// アプリが死んでいる状態で撃つと dylib 未注入のまま起動しブリッジごと死ぬ(注入起動は
    /// launch()/InAppLauncher.relaunch が唯一の経路)。/status で生死を probe し、
    /// **接続拒否のときだけ** launch() 経由で注入起動してから配送する(生きていれば再起動せず warm 配送)。
    /// 対象は bundleID 引数 → 直近 launch した lastBundleID の順。どちらも無ければ、死んでいた場合に
    /// 何へ注入起動すればよいか分からないため明確なエラーで止める
    public func openURL(_ url: String, bundleID: String?) async throws {
        guard let target = bundleID ?? lastBundleID else {
            throw DriverError.badResponse(status: 400,
                body: "openURL needs a bundleID: none was given and no app has been launched yet on"
                    + " this in-app bridge, so there is nothing to relaunch into if the bridge is unreachable")
        }
        // **再起動するのは「接続を拒否された」= プロセスが居ないときだけ**。無応答(タイムアウト)は
        // **サスペンド中の生存プロセス**でも起きる —— 背面に回った in-app アプリは TCP を受理して
        // 何も返さない(docs/verification/)。そこを死と読むと、`home()` の後の openURL が
        // warm 配送のはずが毎回プロセス再起動になり、in-process の状態を黙って捨てる
        // (同じシナリオが xcuitest モードとだけ挙動が食い違う)。サスペンドなら
        // simctl openurl 自体が前面化して配送するので、こちらから起こす必要はない
        var relaunchedAfterRefusal = false
        do {
            _ = try await client.status(timeout: 3)
        } catch {
            if Self.relaunchesBeforeURL(probeError: error, stoppedBySession: stoppedBySession) {
                try await launch(bundleID: target)
                relaunchedAfterRefusal = lastLaunchTimingValue?.inAppBridgeRefusedBeforeLaunch == true
            }
            // それ以外(無応答等)はそのまま配送を試みる
        }
        // 同意の確かめは XCUITest 接続だけが行う(BridgeClient.deliverURL のコメント。WebViewDelegatingDriver.openURL が回す)
        let simTarget = try await withCrashContext { try await client.deliverURL(url) }
        let ownSchemes = simTarget.flatMap { BridgeClient.appURLSchemes(bundleID: target, target: $0) }
        if Self.mayOpenAnotherApp(url: url, ownSchemes: ownSchemes) {
            await awaitLeavingForeground()
        } else if relaunchedAfterRefusal {
            // 別のアプリが開きうる URL の回は言わない
            OpenURLRelaunchSink.current?.noteRelaunchAfterRefusal()
        }
    }

    /// openURL の前の生死の照会が落ちたとき、注入付きで起こし直すか。接続拒否 = プロセスが居ない。**このセッションが止めた
    /// アプリは、照会がどう落ちても居ない** —— 実機は iproxy 越しなので、止めたアプリへの照会は接続拒否でなく bridgeUnreachable
    /// (トンネルは開いているが端末の側が受けない)で落ちる(SE3 で測定)。起こし直さないと URL が注入無しでアプリを起こし、後続が
    /// 全部「this session stopped it」で撃たれない(33周目 phys・iPhone 13 4/4)。止めていない背面のアプリの無応答は起こし直さない
    /// (サスペンドで答えないだけのことがあり、起こし直すと状態を捨てる)
    static func relaunchesBeforeURL(probeError: Error, stoppedBySession: Bool) -> Bool {
        if case DriverError.bridgeConnectionRefused = probeError { return true }
        return stoppedBySession
    }

    /// **別のアプリを開く URL では、対象アプリが前面から外れるのを待ってから返す**。simctl openurl は開いた先が前に出る前に返り、
    /// 撃つ前の門(StepExecutor.backgroundedAppRefusal)は「まだ前面」と聞いて印を落とし、次の tap が設定の下の対象アプリへ
    /// 届いて緑・押されていた(19〜20周目 ilocal F1: `openURL("App-prefs:")` → tap が 0.17 秒で ✅・次の select が 423 = tap の
    /// 時点ではまだ前面だった)。外れた = background か無応答(停止)。inactive は外れていない(in-app は inactive でも撃てる)。
    /// 上限まで外れなければ黙って返す(開いた先の同意のアラートの間は inactive のまま = 同意の確かめが後で押す)
    private func awaitLeavingForeground() async {
        let deadline = Date().addingTimeInterval(AppAttachDriver.homeLeaveSeconds)
        while Date() < deadline {
            guard let state = try? await client.status(timeout: Self.leaveProbeTimeout).applicationState,
                  state != "background" else { return }
            try? await Task.sleep(for: .milliseconds(100))
        }
    }
    /// 1回の聞き取りの上限(秒)。前面の in-app は数 ms で答える(実測 1〜17ms)。停止したアプリは答えないので、ここで切れた = 外れた
    static let leaveProbeTimeout: TimeInterval = 0.5
    /// 表示条件の申告を読む /status の上限[秒]。尽きたら nil = 判定しない(黙って通る側なので leaveProbeTimeout より長く取る)
    static let displayReportTimeout: TimeInterval = 2
    /// 戻る身振りの事実を読む /backgesture の上限[秒]。メインスレッドでビューを1周するだけ(ms 単位)。尽きたら nil = unknown =
    /// 今までどおり撃つ側(黙って通る側)なので、back() の1歩に足す待ちとして短く取る
    static let backGestureProbeTimeout: TimeInterval = 1

    /// 別のアプリが開きうる URL なら true = 外れるのを待つ。自分のスキームなら false(自アプリのディープリンクで毎回上限を払わない)。
    /// **アプリのスキームが分からない(nil)ときは待つ**: 実機は Info.plist を読む口が無く(deliverURL が simctl の宛先を返さない)、
    /// 待たずに返すと `openURL("https://…")` の直後の tap が 0.3 秒で前面のアプリへ届いて ✅ だった(21周目 phys F1・iPhone 13 で 3/3)。
    /// 代わりに実機の自アプリのディープリンクは上限(2 秒)まで待つ。スキームが読めない URL は false(配送自体が失敗する)
    static func mayOpenAnotherApp(url: String, ownSchemes: Set<String>?) -> Bool {
        guard let scheme = URL(string: url)?.scheme?.lowercased() else { return false }
        guard let ownSchemes else { return true }
        return !ownSchemes.contains(scheme)
    }

    /// 写真ライブラリへの追加は simctl の役割でブリッジを経ない(BridgeClient が対象の Simulator を引く)
    public func addMedia(path: String) async throws {
        try await withCrashContext { try await client.addMedia(path: path) }
    }

    /// **この接続では試さない**(明示の no-op)。in-app ブリッジは自分の bundle 以外の /session を張れず SpringBoard を見られない。
    /// しかも開いた先が前面になると対象アプリが一時停止し、確かめの `/session` が 409 ではなく上限(45 秒)まで返らない
    /// (18周目 iultra F1: 最初の openURL が約 57 秒。手元で 8 台中 6 台)。確かめは XCUITest 接続(AppAttachDriver)が行う
    public func acknowledgeOpenURLConsentIfPresent(bundleID: String, url: String) async {}

    public func snapshot() async throws -> SnapshotResponse {
        try await normalizedSnapshot { try await self.client.snapshot() }
    }
    /// bypassingCache 版の素通し(既定実装に任せるとフラグが落ちて最内へ届かない。
    /// SnapshotCacheBypassForwardingTests がラッパー全体でこれを守る)
    public func snapshot(bypassingCache: Bool) async throws -> SnapshotResponse {
        try await normalizedSnapshot { try await self.client.snapshot(bypassingCache: bypassingCache) }
    }

    /// 初回 snapshot でだけ AppUIFrameworkQuery に問い合わせて確定し、以降は使い回す。
    /// **成功だけをキャッシュする**: 失敗を覚えると、コールドラウンチ直後の1回のタイムアウトで
    /// 正規化が run 全体で無効のまま固定される。/status の timeout を短く切るのは suspend 中の
    /// アプリが TCP を受けたまま応答しない既知の形(BridgeClient.status(timeout:) のコメント)で
    /// 45 秒待たないため。launch 済みなら bundle ID が分かるので、静的に決まる回は /status を打たない
    private var uiFrameworkCache: AppUIFramework?

    private func cachedUIFramework() async -> AppUIFramework? {
        if let cached = uiFrameworkCache { return cached }
        let status = lastBundleID == nil ? (try? await client.status(timeout: 4)) : nil
        let bundleID = lastBundleID ?? status?.sessionBundleID
        let subject = AppUIFrameworkQuery.Subject(platform: "ios", bundleID: bundleID, appPath: nil,
                                                  udid: simulatorUDID, physical: false)
        let framework = await AppUIFrameworkQuery.resolve(subject) { [client] in
            var reported = status
            if reported == nil { reported = try? await client.status(timeout: 4) }
            return AppUIFrameworkQuery.bridgeReport(reported, about: bundleID)
        }.framework
        uiFrameworkCache = framework
        return framework
    }

    /// RN 等 UIKit の in-app ツリーはラッパー分離(testID 付き容器 + 別ノードの実スクロール要素)と
    /// テキスト2重化(id 付き + 同枠同ラベルの匿名ノード)を起こす(実測)。
    /// ビューを持つ系(uikit / swiftUI / reactNative)と判ったときだけ両方を畳む。compose/flutter は scrollable を申告できず
    /// wrapperScrollMerge が実質発火しないとしても、既存 SUT の序数を動かさないため明示的に触らない
    private func normalizedSnapshot(_ fetch: () async throws -> SnapshotResponse) async throws -> SnapshotResponse {
        var response = try await withCrashContext(fetch)
        guard let framework = await cachedUIFramework(), !framework.isSelfRendered else { return response }
        response.elements = SnapshotDedupe.droppingRedundantTwins(SnapshotDedupe.wrapperScrollMerge(response.elements))
        return response
    }
    /// **転送必須**(既定実装に任せると最内のブリッジ接続へ届かず、上げたつもりで 120 のまま)
    public func raiseElementLimitOnNextSnapshot(_ max: Int?) {
        client.raiseElementLimitOnNextSnapshot(max)
    }
    public var supportsCacheBypass: Bool { client.supportsCacheBypass }
    /// in-app はアプリ自身の view の幾何を読むので遅れない(包む BridgeClient の true を転送しない)
    public var treeLagsBehindMotion: Bool { false }
    public var pointScale: Double { client.pointScale }
    /// **client.verifiesTypedText を転送しない**: client(BridgeClient)は XCUITest ランナー向けの
    /// 既定 true を持つが、ここでは同じ HTTP プロトコルで in-app ブリッジ(読み返し無し)を話している。
    /// 固定 false で StepExecutor 側の読み返しを常に働かせる
    public var verifiesTypedText: Bool { false }
    public var retapsFocusedFieldWithoutPriorTap: Bool { true }
    public var clearsEmptyFieldWhileTyping: Bool { false }
    /// **client.tapsWithSystemTouch を転送しない**(in-app は合成タッチを窓へ直接送る = システムの経路を通らない)
    public var tapsWithSystemTouch: Bool { false }
    public func tap(ref: Int) async throws {
        try await withCrashContext { try await client.tap(ref: ref) }
        InAppTouchClock.noteTap()
    }
    /// **撃つ前に木を1回読む**: in-app ブリッジの座標の tap は、その点を含む最小の要素を**直近の /snapshot の表**から選んで
    /// activate する(SwiftUI は合成タッチを受けない)。画面が遷移した後に読まずに撃つと前の画面の表から選び、当たらず合成タッチへ
    /// 落ちて ✅ のまま何も押さない(E2EY-iOS の隠れるバーの FAB で 2/2・読んでから撃てば押せた)
    public func tap(x: Double, y: Double) async throws {
        try await withCrashContext {
            let tree = try await client.snapshot()
            try await client.tap(x: x, y: y)
            client.appendActionNote(tree.note)   // tap の beginAction が消した、読んだ木の取りこぼしの申告を戻す
        }
        InAppTouchClock.noteTap()
    }
    public func type(ref: Int?, text: String) async throws {
        try await withCrashContext { try await client.type(ref: ref, text: text) }
    }
    public func pressEnter() async throws {
        try await withCrashContext { try await client.pressEnter() }
    }
    public func clearInput(ref: Int?) async throws {
        try await withCrashContext { try await client.clearInput(ref: ref) }
    }
    public func hideKeyboard() async throws {
        try await withCrashContext { try await client.hideKeyboard() }
    }
    public func swipe(_ direction: FTSwipeDirection) async throws {
        try await withCrashContext { try await client.swipe(direction) }
    }
    public func swipe(_ direction: FTSwipeDirection, intent: FTSwipeIntent,
                      path: FTSwipePath?) async throws {
        try await withCrashContext { try await client.swipe(direction, intent: intent, path: path) }
    }
    public func press(ref: Int, duration: Double) async throws {
        try await withCrashContext { try await client.press(ref: ref, duration: duration) }
    }
    /// **ダブルタップは in-app の方が正確**(合成タッチはタップだけは受理される): 離してから
    /// 次に押すまでの間隔をこちらで決められるので、XCTest の doubleTap では単タップに落ちる
    /// Compose(iOS)でも成立する。ピンチは合成タッチの move 次第なのでフレームワーク依存
    /// (受理しない実装では黙って無反応 = 呼び出し側の検証で気付く)
    public func doubleTap(x: Double, y: Double) async throws {
        try await withCrashContext { try await client.doubleTap(x: x, y: y) }
        InAppTouchClock.noteTap()
    }
    /// in-app には「対象アプリ全体」を掴む要素ピンチの縮退先が無い(XCUITest の
    /// `XCUIElement.pinch` はプロセス外の合成ジェスチャで、in-app の合成タッチは自プロセス内の
    /// 座標にしか撃てない)ので、**`frame` が無ければ 501 で断る**(指の置き方
    /// `FTCore.PinchGesture.ios` は領域が要る)。inapp-boost モードでは StepExecutor が XCUITest ブリッジへ回す
    public func pinch(frame: FTRect?, identifier: String?, scale: Double,
                      durationSeconds: Double) async throws {
        guard let frame else {
            throw DriverError.badResponse(status: 501,
                body: "pinch needs a target area on the in-app bridge (no whole-app element pinch to"
                    + " fall back to, and no XCUITest bridge is attached to hand it to). Scope the pinch"
                    + " to an element, or drive this device through its XCUITest bridge")
        }
        try await withCrashContext {
            try await client.pinch(request: PinchRequest(
                scale: scale, durationSeconds: durationSeconds, frame: frame, identifier: identifier,
                fingers: try PinchGesture.ios(frame: frame, scale: scale,
                                              durationSeconds: durationSeconds)))
        }
    }
    /// in-app は accessibilityIncrement / Decrement で1段ずつ(/sliderStep)。調整できない要素は 501 で inapp-boost モードが
    /// XCUITest ブリッジへ回す(BridgeClient.setSliderValue)
    public func setSliderValue(ref: Int?, frame: FTRect, area: FTRect, identifier: String?, currentValue: String?,
                               value: Double) async throws -> SliderValueOutcome {
        try await withCrashContext {
            try await client.setSliderValue(ref: ref, frame: frame, area: area, identifier: identifier,
                                            currentValue: currentValue, value: value)
        }
    }
    public func rotate(to orientation: FTOrientation) async throws -> FTOrientation {
        try await withCrashContext { try await client.rotate(to: orientation) }
    }
    public func restoreOrientationIfNeeded() async throws {
        try await withCrashContext { try await client.restoreOrientationIfNeeded() }
    }
    public func settleAfterRotation(to orientation: FTOrientation) async throws {
        try await withCrashContext { try await client.requestRotationSettle(to: orientation) }
    }
    public func consumeRotationUnconfirmed() -> String? { client.consumeRotationUnconfirmed() }
    // in-app では原理的に実行できない操作(自プロセス外・座標ジェスチャ)。inapp-boost モードでは StepExecutor /
    // FTDriveCore が XCUITest ブリッジへ回すのでここへは来ない。XCUITest ブリッジが無いとき(ライブ操作・MCP の縮退)
    // だけがここに到達するため、既定実装の汎用メッセージではなく直し方を示す(501 = このブリッジでは未対応)
    public func home() async throws { throw Self.inappOnly("home") }
    public func setHingeAngle(degrees: Double) async throws { throw Self.inappOnly("fold / unfold / hinge") }
    public func back() async throws { throw Self.inappOnly("back") }
    public func openAppSwitcher() async throws { throw Self.inappOnly("appSwitcher") }
    public func drag(fromX: Double, fromY: Double, toX: Double, toY: Double,
                     pressSeconds: Double, durationSeconds: Double) async throws {
        // 自前描画だけ in-app が受ける(それ以外は 501 → inapp-boost モードは XCUITest ブリッジへ)
        try await withCrashContext {
            try await client.drag(fromX: fromX, fromY: fromY, toX: toX, toY: toY,
                                  pressSeconds: pressSeconds, durationSeconds: durationSeconds)
        }
    }
    public func press(x: Double, y: Double, duration: Double) async throws {
        throw Self.inappOnly("press by coordinates")
    }
    public func hold(x: Double, y: Double, duration: Double) async throws {
        throw Self.inappOnly("hold")
    }
    /// **client へ転送しない**: in-app はアプリ自身の描画しか撮れず(キーボード・システムアラートが映らない)、
    /// プロセス内の撮影はメインスレッドを塞ぐ。501 = ホストが XCUITest 側へ回す合図
    public func waitForSettle(_ request: WaitForSettleRequest, timeoutSeconds: Double) async throws -> WaitForSettleResponse {
        throw DriverError.badResponse(status: 501,
            body: "waitForSettle cannot run on the in-app bridge (it only sees the app's own drawing:"
                + " no keyboard, no system alerts), and no XCUITest bridge is attached to hand it to."
                + " Drive this device through its XCUITest bridge")
    }

    /// 注入先と違うアプリの launch / activate を断る文(422 = ブリッジにできないではない = XCUITest へ黙って回さない)。
    /// `.argumentRejected` = 何も起動せずに断った印(DSL の失敗の証跡はこのアプリの生死を訊かない)
    static func foreignLaunchRefusal(bundleID: String, own: String?) -> DriverError? {
        guard let own, bundleID != own else { return nil }
        return .argumentRejected(
            detail: "launching \(bundleID) is not supported in this scenario: the in-app bridge is injected into"
                + " \(own) and cannot drive another app. Put the steps on \(bundleID) in a separate scenario"
                + " run with a run profile for that app")
    }

    private static func inappOnly(_ action: String) -> DriverError {
        .badResponse(status: 501,
                     body: "\(action) cannot run on the in-app bridge"
                         + " (other apps and system UI cannot be driven from inside the app process),"
                         + " and no XCUITest bridge is attached to hand it to. "
                         + "Drive this device through its XCUITest bridge")
    }

    public func screenshot() async throws -> Data { try await withCrashContext { try await client.screenshot() } }
    public var lastActionNote: String? { client.lastActionNote }
    /// 端の申告は素通し(捨てると端送りが毎回ホストの署名判定まで回る)
    public var lastBackCrossedTappables: Bool { client.lastBackCrossedTappables }
    public var reachedEdgeOnLastSwipe: Bool? { client.reachedEdgeOnLastSwipe }
    public var lastTapHitAreaMiss: TapHitAreaMiss? { client.lastTapHitAreaMiss }
    public var lastTapDelivery: TapDelivery? { client.lastTapDelivery }
    public func tapProbe(x: Double, y: Double) async -> TapProbeResponse? { await client.tapProbe(x: x, y: y) }
    public func touchLands(x: Double, y: Double, refs: [Int]) async -> TouchLandsResponse? {
        await client.touchLands(x: x, y: y, refs: refs)
    }
    public func pageFocus(_ request: PageFocusRequest) async -> PageFocusAnswer? { await client.pageFocus(request) }
    public func webPageEdge(toward finger: FTSwipeDirection, motionSeconds: Double) async -> WebPageEdgeReply? { await client.webPageEdge(toward: finger, motionSeconds: motionSeconds) }
    public func inAppApplicationState() async -> String? {
        try? await client.status(timeout: Self.leaveProbeTimeout).applicationState
    }
    public func inAppBackGesture() async -> BackGestureFactsResponse? {
        try? await client.backGestureFacts(timeout: Self.backGestureProbeTimeout)
    }
    public func inAppDisplayReport() async -> InAppDisplayReport? {
        guard let status = try? await client.status(timeout: Self.displayReportTimeout) else { return nil }
        let report = InAppDisplayReport(screenAppearance: status.screenAppearance,
                                        contentSizeCategory: status.contentSizeCategory)
        return DisplayAppInjection.apply(to: report, environment: ProcessInfo.processInfo.environment)
    }
    public var lastLaunchTiming: LaunchTiming? { lastLaunchTimingValue }
    public func backGestureEdgeWidths() async -> (left: Double, right: Double, bottom: Double)? {
        await client.backGestureEdgeWidths()
    }

    /// 接続系エラーに、直近クラッシュレポートの有無に応じた切り分け情報を detail 末尾に付与して
    /// **同じ case のまま**再 throw する(呼び出し側の catch は変えなくてよい)。
    /// lastBundleID が nil(launch 未実施)なら素の detail のまま re-throw。
    ///
    /// refused だけでなく unreachable も見るのが要点: **操作自体がクラッシュを引き起こした場合**は
    /// リクエスト配送中に切断されるため URLSession は networkConnectionLost を返し、
    /// `isDefiniteDeliveryFailure` が false → bridgeUnreachable に分類される。refused だけを
    /// 見ていると「最も普通のクラッシュ」でレポート添付を取り逃す(実測)。
    /// 分類自体は変えない(unreachable は「届いたか不明」= リトライ可否の意味論を持つため)。
    private func withCrashContext<T>(_ op: () async throws -> T) async throws -> T {
        do {
            return try await op()
        } catch let DriverError.bridgeConnectionRefused(_, detail) {
            let (text, fate) = await crashAnnotated(detail)
            throw DriverError.bridgeConnectionRefused(context: context.with(appFate: fate), detail: text)
        } catch let DriverError.bridgeUnreachable(_, detail) {
            let (text, fate) = await crashAnnotated(detail)
            throw DriverError.bridgeUnreachable(context: context.with(appFate: fate), detail: text)
        }
    }

    // **client(BridgeClient)は xcuitest 向けの context を既定に持つので、必ず `withCrashContext` で in-app の
    // context(init で実機かどうかを入れたもの)へ付け替える**(DriverErrorContext の doc 参照。付け替えないと
    // Android と同じ理由で誤った構成の案内が付く)

    /// クラッシュ検知時の注記。**.ips は落ちてから遅れて書かれる**(実測: ブリッジ切断の
    /// 約 2 秒後。TestProjects/E2E-iOS の 91_クラッシュ検知 で確認)。切断直後に1回だけ探すと
    /// ファイルがまだ無く「見つかりませんでした」になるため、短くポーリングして待つ。
    /// この経路は既に失敗が確定しているので、待ち時間が正常系を遅らせることはない。
    /// 戻り値の `AppFate` は測れたときだけ(.ips の発見・自分の terminate・生きているのに答えない)。他は nil で従来の文言
    private func crashAnnotated(_ detail: String) async -> (String, AppFate?) {
        // 自分で止めたアプリへの接続断は、クラッシュ報告を探さず事実(自分で止めた)を言う
        // 止めた後にプロセスが居るなら、別の経路(アイコン・activate)で注入無しに起こし直された = 「止めたまま」ではない。
        // 印を落とし、事実(動いている・in-app ブリッジは居ない)を言う。照会は失敗の経路だけ・止めた後だけ
        if stoppedBySession {
            guard let bundleID = lastBundleID, await appIsStillRunning(bundleID: bundleID) == true else {
                return (detail, .stoppedBySession)
            }
            stoppedBySession = false
            return (detail + " / the app is running again but was started without the in-app bridge (not by launchApp(),"
                + " e.g. from its home-screen icon or an activate) — launchApp() restarts it with the bridge", nil)
        }
        guard let bundleID = lastBundleID else { return (detail, nil) }
        // .ips はこの Mac の Simulator でしか引けない。実機は生死だけを devicectl で照会する(読めなければ nil = 従来の文)
        guard !context.physicalDevice else { return await physicalAnnotated(detail, bundleID: bundleID) }
        for attempt in 0..<SimulatorAppProcess.crashReportPollAttempts {
            // within を既定(120s)のままにすると、**前の実行が残した .ips** が先に窓へ入って
            // 古いパスと終了理由を報告してしまう(実測: 94 秒前のレポートを拾った)。
            // 今しがた切断したのだから、対象は数秒以内のものだけでよい。
            if let hit = SimulatorCrashReport.findRecent(bundleID: bundleID, udid: simulatorUDID, within: 10) {
                let suffix = hit.reason.map { " (\($0))" } ?? ""
                LastAppCrash.shared.record(AppCrashRecord(evidence: .crashReport, path: hit.path, summary: hit.reason))
                return (detail + " / the app crashed: \(hit.path)\(suffix)", .crashed)
            }
            if attempt < SimulatorAppProcess.crashReportPollAttempts - 1 {
                try? await Task.sleep(for: .milliseconds(Int(SimulatorAppProcess.crashReportPollMilliseconds)))
            }
        }
        // .ips が無い = 殺されたとは限らない(実測: SIGSTOP で 60 秒止めたアプリは
        // プロセスとして生きたまま無応答だった)。生死を確かめてから事実どおりの文言に分ける
        switch await appIsStillRunning(bundleID: bundleID) {
        case true:
            return (detail + " / no recent crash report found, and the app process is still running"
                + " — it is not answering (a hang, or it is suspended because another app is in front)", .aliveButNotAnswering)
        case let running:
            if let simulatorUDID,
               let rewritten = SimulatorAppProcess.rewrittenReportCrash(bundleID: bundleID, udid: simulatorUDID, within: 10) {
                LastAppCrash.shared.record(rewritten)
                return (detail + " / " + (rewritten.summary ?? ""), nil)
            }
            // プロセスが居ないと確かめた(false)ときだけ運命を言う。生死が分からない(nil)ときは従来の文
            // 報告は待ちより後に書かれることがある。死因は測っていないので推測を書かない
            return (detail + " / " + SimulatorAppProcess.noCrashReportYet(withinSeconds: SimulatorAppProcess.crashReportPollSeconds),
                    running == false ? .processGone : nil)
        }
    }

    /// 実機の接続断の帰属。居ない = `.processGone`・居るのに答えない = `.aliveButNotAnswering`(背面の判定は呼び手の
    /// `StepExecutor.attributingBackgroundedApp` が前面照会と合わせて行う)・照会できない = 従来の文
    private func physicalAnnotated(_ detail: String, bundleID: String) async -> (String, AppFate?) {
        switch await appIsStillRunning(bundleID: bundleID) {
        case true:
            // 実機は Mac との経路(USB トンネル)だけが切れた形もある = 「固まり・一時停止」と推さず、照会の事実だけを言う
            return (detail + " / the app process is still running on the device (devicectl)", .aliveButNotAnswering)
        case false:
            return (detail, .processGone)
        default:
            return (detail, nil)
        }
    }

    /// .ips が見つからなかったときの生死確認。simulatorUDID が nil("booted" 起動で宛先が
    /// 曖昧)や simctl 自体の失敗では判定できない(nil)ので、呼び出し側は
    /// 報告が無かった事実だけを言う(判定できない=生きていない、にはしない)
    /// **協調スレッドプールで待たない**(Shell.run は同期で最大 timeout 秒ブロックする)
    private func appIsStillRunning(bundleID: String) async -> Bool? {
        if let appRunningProbe { return await appRunningProbe(bundleID) }
        if let physicalUDID {
            return await Task.detached { IOSPhysicalRunningApps.isRunning(udid: physicalUDID, bundleID: bundleID) }.value
        }
        guard let udid = simulatorUDID else { return nil }
        return await Task.detached { SimulatorAppProcess.isRunning(udid: udid, bundleID: bundleID) }.value
    }
}
