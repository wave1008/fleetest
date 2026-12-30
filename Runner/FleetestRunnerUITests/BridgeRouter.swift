// BridgeRouter.swift
// HTTPリクエストを XCUITest 操作に変換する。
// スナップショットの圧縮(フィルタ・set-of-mark参照番号付与)はここで行い、
// ホストへ生ツリーを送らない(4Kトークン対策)。

import Foundation
import UIKit
import XCTest

struct BridgeError: Error {
    let status: Int
    let message: String
    /// 機械可読な断りの理由(`ErrorResponse.reason`)。ホストはこれで分岐する
    let reason: String?

    init(_ status: Int, _ message: String, reason: String? = nil) {
        self.status = status
        self.message = message
        self.reason = reason
    }
}

final class BridgeRouter {

    /// attachOnly の /session が前面到達を待つ上限[秒]。起動済みのアプリへ繋ぐだけなので短い(launch 後の待ちより短い)
    private static let attachForegroundWaitSeconds: TimeInterval = 5
    /// launch/activate 後の /session が前面到達を待つ上限[秒]。尽きたら 500
    private static let launchForegroundWaitSeconds: TimeInterval = 10
    /// captureSettled の入口からの総経過上限[秒]。収束しない画面でも旧実装の固定 350ms より遅くならない
    private static let settleBudgetSeconds: TimeInterval = 0.35
    /// タッチダウンの最短接触/ドラッグ・ピンチ所要の床[秒]。0 にするとタッチダウンが載らず不発になる
    private static let gestureMinSeconds: TimeInterval = 0.05
    /// /pinch の durationSeconds 未指定時の所要[秒]
    private static let pinchDefaultSeconds: TimeInterval = 0.5

    // 現在のセッション状態。直近スナップショットの ref→frame 対応表を保持し、
    // tap/press は座標タップとして解決する(要素クエリ再構築より頑健)。
    private(set) var app: XCUIApplication?
    var sessionBundleID: String?
    private var refFrames: [Int: CGRect] = [:]
    /// `/hittable` が ref から XCUIElement を引き直すための手掛かり(直近の /snapshot 由来)。
    /// **タップ経路では使わない** —— タップは従来どおり座標で撃つ(クエリの往復を払わない)
    private var refIdentity: [Int: (identifier: String?, label: String?, type: String)] = [:]
    /// 直近スナップショットの ref→要素。handleType の読み返しが「対象の identifier」と
    /// 「入力前の値」をここから採る(ライブクエリを撃たずに済ませるため)
    var refElements: [Int: ElementInfo] = [:]
    /// 直近の GET /snapshot の ref → 節と親の鎖(`POST /renderer` が本当のクラス名を祖先まで引くために保持する)。refElements と同じ寿命
    var refNodeLinks: [Int: NodeLink] = [:]
    /// `POST /renderer` の非公開属性の問い合わせが直近で通ったか(/status の `elementClassQuery`。nil = まだ問い合わせていない)
    var elementClassQueryOutcome: Bool?
    /// 上端の帯の高さ(SpringBoard のステータスバーの枠の下端)を画面の大きさごとに控える(`SnapshotResponse.safeAreaTop`)。
    /// 照会は1回約 90ms(2026-11-25 実測)なので向き・大きさが変わったときだけ聞き直す
    var statusBarBottomByScreen: [String: SafeAreaTop] = [:]
    /// 直近の GET /snapshot で焦点を持っていた ref(キーボードが画面に出ていたときと、直前に /clear した欄だけ)。**次の POST の1回だけ使える**
    /// (`handle` が POST の入口で `focusedRefForThisRequest` へ移して捨てる = 撮った後に操作が挟まった焦点は信じない)。
    /// /type・/clear が「焦点が既にある欄を押し直さない」ために読む(押し直すと短い間隔の2回押しになり iOS の編集メニューが出て残る)
    var lastReadFocusedRef: Int?
    var focusedRefForThisRequest: Int?
    /// 直前の POST が /clear で、焦点を移して空にした欄。次の POST の入口で捨てる(`TypeReadback.carriesFocusToTheNextType`)
    var clearedFieldWithFocus: ElementInfo?
    /// 直前の /clear が「空にできない」で断ったときに欄が持っていた値。値が入力を映さない欄(固定の案内文)かもしれないので、
    /// 続く /type は値が動かなくても追送しない(届いていれば二重に入る)。捨てるのは次の /clear・実際に打った /type・launch()
    /// (Simulator の起動は simctl + attach なので捨てられない)
    /// (間に POST /session の activate・attach や、打つ前に断った /type が挟まるので、POST の入口では捨てない)。使うのは同じアプリで、
    /// 欄の id が両方読めて違うのでないときだけ
    var refusedClear: (value: String, field: String?, bundleID: String?)?
    /// 今の /type が前の中身を消せずに残したか(`OKResponse.leftoverNotCleared`)。handleType の入口で戻す
    var typeLeftLeftover = false
    /// `/systemui/snapshot` が振る ref。**アプリの refFrames と別に持つ**のが要点 ——
    /// 同じ表に書くと、システム UI を1枚撮っただけで直前のアプリの ref が全部無効になる
    /// (xcuitest モードはブリッジが1本しかなく、主ドライバと共有している)
    private var systemRefFrames: [Int: CGRect] = [:]
    // 直前の要求が画面を変えうる操作(tap/swipe/press/type/drag/session)だったか。
    // XCUITest の tap quiescence は非同期 push 遷移の完了前に返ることがあり、直後 snapshot が
    // 遷移前ツリーを掴む(実測 50% / bridge-8123)。操作直後の snapshot に限り整定確認する。
    // **取得そのものは高コストではない**: ホスト側から HTTP 越しの外形計測で 29〜118ms
    // (要素 5〜22 個・M2 Ultra アイドル・2026-07-30)。以前ここに「~0.45s と高コスト」と
    // 書いていたのは **350ms ガード込みの値を素のコストと取り違えた誤り**だった。
    private var settlePending = false

    /// 処理中のリクエストが `X-FT-Settle: 0` を持つか(handle の冒頭で毎回入れ直す。リクエストは main で直列)。
    /// true の間は操作後の整定待ち(settlePending の立て込み・XCTest の quiescence 待ち)を飛ばす。
    /// **GET /snapshot ではヘッダを見ない** —— settlePending を立てたのは前の操作(前のステップでありうる)なので、
    /// ここで captureSettled を省くと前の操作の整定を次のステップの settle: false が打ち消す
    /// (settle: false の操作は settlePending を立てないので、自分の分は元から待たない)
    private var skipSettle = false
    /// 処理中のリクエストの `X-FT-Stable-Before-Touch`(秒。handle の冒頭で毎回入れ直す)
    private var stableBeforeTouchSeconds = StableBeforeTouch.defaultSeconds
    /// 処理中のリクエストの `X-FT-Stable-Before-Touch-Fresh`(handle の冒頭で毎回入れ直す)
    private var stableBeforeTouchFresh = false
    /// 木の署名の履歴。captureOnce が撮るたびに更新する(読みは main で直列 = 排他は要らない)
    private var treeHistory = StableBeforeTouch.History()
    /// この要求が操作の後に木の止まりを見届けた(`appGestureQuiescence` の木の経路)。立っていれば要求の終わりで履歴を捨てない ——
    /// 捨てると次のスワイプの前に同じ止まりを閾値ぶん見直す(探索の1本ごとに約 0.65 秒)。要求の頭で下ろす
    private var treeSettledAfterAction = false
    /// 直前の `waitUntilStableBeforeTouch` が上限まで待ったときの注記(`touchNote` が読んで消す)
    private var stableWaitNote: String?
    /// 押す前の待ちが木を読んだ回の所要(`OKResponse.stableWaitMs`)
    private var stableWaitMs: Int?

    /// この snapshot 1回に適用する要素上限(`?max=`)。**要求ごとに handleSnapshot が入れ直す**
    /// ので持ち越しは起きない(接続は1本ずつ順に処理される = 別要求と混ざらない)
    var snapshotElementLimit = BridgeAPI.maxSnapshotElements
    /// 直近の collect で、木に中身を出した手前の窓(root.children の添字)。captureOnce が申告を絞るのに使う
    var lastContributingOverlayWindows = Set<Int>()
    /// 直近に読んだ SpringBoard / アプリの木の画面(`springBoardTapWouldMiss` の門が「縦で描かれたホーム画面」を見分けるのに使う)
    var lastTreeScreen: CGRect = .zero

    /// 横向きの SpringBoard の ref タップを断るか。向きだけで決めない: ホームボタン機のホーム画面は端末が横向きでも縦で描かれ、
    /// 木の画面も縦長(高さ > 幅)で枠と座標が揃うので撃てる(実測 se3)。断るのは木の画面が縦長でない形
    /// (横向きのアプリの上のアラート = 縦と横の窓の和)だけ
    func springBoardTapWouldMissNow(bundleID: String?) -> Bool {
        guard BridgeAPI.springBoardTapWouldMiss(bundleID: bundleID,
                                                isLandscape: XCUIDevice.shared.orientation.isLandscape) else { return false }
        return !(lastTreeScreen.height > lastTreeScreen.width)
    }
    /// 同じ窓ごとの、木に出した中身の外接矩形と入力欄の有無(`overlayFrame(for:)` が使う)
    var lastOverlayWindowContent: [Int: (union: CGRect, hasTextInput: Bool)] = [:]

    /// /status の idleSeconds 申告用(FleetestBridgeTests がサーバ生成後に配線する。
    /// サーバ⇔ルーターの生成順の都合でコンストラクタ注入にしない)
    var idleSecondsProvider: (() -> TimeInterval)?

    private let decoder = JSONDecoder()

    // 画面を変えうる操作。直後の snapshot だけ整定確認する(handleSnapshot の settlePending)。
    //
    // **/swipe と /drag は入れない**。スクロール慣性は budget 内で収束しないので
    // ここで待っても整定したツリーにはならず、待ち時間だけ捨てることになる(実測: 収束せず
    // budget 打ち切り)。スクロール探索は `for attempt in 0...maxSwipes` で毎周 snapshot を
    // 撮るため、その全てにこの待ちが乗っていた。
    // **スクロール後の静止はホスト側が担う**: 探索終端は StepExecutor.settleAfterScroll、
    // 明示的な swipe/scroll コマンドは同 settledSignature(どちらも「連続2回一致」で待つ)。
    // **/pinch と /doubletap も同じ理由で入れない**: ズーム・展開のアニメーションは budget 内に
    // 収まらないことがあり、ホストの performGesture が末尾で必ず整定を待つ(二重に待たない)。
    /// 画面を動かさない POST(木の履歴を捨てない)。ここに無い POST は処理の後で履歴を捨てる(`handle`)
    private static let historyKeepingPostPaths: Set<String> = [
        "/renderer", "/waitForSettle", "/appstate",
        "/responsePrepare", "/responseCollect", "/responseObservation", "/responseObservationStop",
    ]
    private static let mutatingPaths: Set<String> = ["/session", "/systemui/tap", "/tap", "/type", "/clear", "/pressEnter", "/hidekeyboard", "/press", "/appswitcher", "/home"]

    /// 所要内訳ログの on/off(既定 off)。ホストの FT_BRIDGE_TIMING=1 を BridgeLauncher が
    /// xctestrun の環境変数へ注入する(同期相手: Sources/FTBridgeClient/BridgeLauncher.swift)
    private static let timingEnabled =
        ProcessInfo.processInfo.environment["FT_BRIDGE_TIMING"] == "1"
    /// 陽性対照の注入(同期相手: ProcessEnvironmentKey.fakeNoIdle・BridgeLauncher.injectPort)。`appGestureQuiescence` と
    /// `inputQuiescence` が知らせを聞かずに XCTest の待ちを呼ばない経路を通る
    private static let fakeNoIdle =
        ProcessInfo.processInfo.environment["FT_FAKE_NO_IDLE"] == "1"
    /// ゲート off でも記録する閾値(ms)。実測の p90 は 439ms・最大 889ms なので、
    /// 通常運転では1行も出ない値にしてある(2026-08-02 実測)
    private static let timingAlwaysLogMs: Double = 1500

    func handle(_ request: BridgeHTTPServer.Request) -> BridgeHTTPServer.Response {
        InterruptionGuard.shared.reset()
        // NSException は defer を飛ばして抜ける(BridgeHTTPServer が捕まえて生き続ける)ので、前の要求が残した状態はここで戻す
        if ResponseMeasurement.requestDepth > 0 {
            QuiescenceWait.resetRequestState()
            ResponseMeasurement.requestDepth = 0
            treeHistory = StableBeforeTouch.History()
        }
        let notesIssues = request.method == "POST" && Self.issueNotedPaths.contains(request.path)
        if notesIssues { UnrecordedIssues.reset() }
        // `/home` の対象は要求ごとに消す(handleHome の defer で消すと、出た後にこの関数が組む 422 の名指しが読めない)
        homeTargetApp = nil
        skipSettle = request.skipSettle
        stableBeforeTouchSeconds = request.stableBeforeTouchSeconds
        stableBeforeTouchFresh = request.stableBeforeTouchFresh
        focusedRefForThisRequest = nil
        if request.method == "POST" {
            focusedRefForThisRequest = lastReadFocusedRef
            lastReadFocusedRef = nil
            clearedFieldWithFocus = nil
        }
        // 処理中は観測の読み(ResponseMeasurement のタイマー)を撃たせない: XCTest の待ちは main の RunLoop を入れ子で回すので、
        // タイマーが操作の途中に割り込みうる
        ResponseMeasurement.requestDepth += 1
        defer { ResponseMeasurement.requestDepth -= 1 }
        // **画面を動かしうる要求の後は木の履歴を捨てる**(失敗で抜けても): 操作の直後、アプリが木を更新する前に次のタップの読みが
        // 来ると、操作の前と同じ署名を「ずっと静止」と読んで遷移の途中に撃つ。読むだけの POST は捨てない(MCP の ref の照会が
        // 毎回捨てると、操作の間が空いても毎回閾値ぶん待つ)。表に無い POST は捨てる側 = 新しい経路を足しても安全側に倒れる
        let movesScreen = request.method == "POST" && !Self.historyKeepingPostPaths.contains(request.path)
        treeSettledAfterAction = false
        defer { if movesScreen, !treeSettledAfterAction { treeHistory = StableBeforeTouch.History() } }
        do {
            var response: BridgeHTTPServer.Response
            switch (request.method, request.path) {
            case ("GET", "/status"): response = handleStatus()
            case ("POST", "/session"): response = try handleLaunch(request.body)
            case ("GET", "/snapshot"): response = try handleSnapshot(request)
            case ("GET", "/hittable"): response = try handleHittable(request)
            case ("GET", "/systemalert"): response = handleSystemAlert()
            case ("GET", "/systemui/covering"): response = handleSystemUICovering()
            case ("GET", "/systemui/snapshot"): response = try handleSystemUISnapshot(request)
            case ("POST", "/systemui/tap"): response = try handleSystemUITap(request.body)
            case ("POST", "/systemui/drag"): response = try handleSystemUIDrag(request.body)
            case ("POST", "/systemui/swipe"): response = try handleSystemUISwipe(request.body)
            case ("POST", "/renderer"): response = try handleRenderer(request.body)
            case ("POST", "/tap"): response = try handleTap(request.body)
            case ("POST", "/type"): response = try handleType(request.body)
            case ("POST", "/clear"): response = try handleClear(request.body)
            case ("POST", "/pressEnter"): response = try handlePressEnter()
            case ("POST", "/hidekeyboard"): response = try handleHideKeyboard()
            case ("POST", "/swipe"): response = try handleSwipe(request.body)
            case ("POST", "/drag"): response = try handleDrag(request.body)
            case ("POST", "/doubletap"): response = try handleDoubleTap(request.body)
            case ("POST", "/pinch"): response = try handlePinch(request.body)
            // **mutatingPaths に入れない**(/pinch と同じ理由: 整定はホストの performGesture が末尾で待つ)
            case ("POST", "/pickerValue"): response = try handlePickerValue(request.body)
            case ("POST", "/sliderPosition"): response = try handleSliderPosition(request.body)
            case ("POST", "/gesture"): response = try handleGesture(request.body)
            case ("POST", "/rotate"): response = try handleRotate(request.body)
            case ("POST", "/device-orientation"): response = try handleDeviceOrientation(request.body)
            case ("POST", "/press"): response = try handlePress(request.body)
            // **mutatingPaths に入れない**: 直後の snapshot が整定を待つと、置いている間の木を読めない
            case ("POST", "/hold"): response = try handleHold(request.body)
            // **mutatingPaths に入れない**(操作ではない)。settlePending はハンドラが自分で立てる
            case ("POST", "/waitForSettle"): response = try handleWaitForSettle(request.body)
            // **mutatingPaths に入れない・整定も QuiescenceWait も掛けない**(待ちが計測を汚す)
            case ("POST", "/responsePrepare"): response = try handleResponsePrepare(request.body)
            case ("POST", "/responseCollect"): response = handleResponseCollect()
            case ("POST", "/responseObservation"): response = try handleResponseObservation(request.body)
            case ("POST", "/responseObservationStop"): response = handleResponseObservationStop()
            case ("GET", "/screenshot"): response = handleScreenshot(request)
            case ("POST", "/appswitcher"): response = try handleAppSwitcher()
            case ("POST", "/home"): response = try handleHome(request.body)
            case ("POST", "/hinge"): response = try handleHinge(request.body)
            case ("POST", "/terminate"): response = try handleTerminate()
            case ("POST", "/appstate"): response = try handleAppState(request.body)
            default:
                return .error("not found: \(request.method) \(request.path)", status: 404)
            }
            if request.method == "POST", Self.mutatingPaths.contains(request.path), !skipSettle {
                settlePending = true
            }
            if notesIssues, response.status == 200, let failure = UnrecordedIssues.first() {
                response = Self.notingIssue(failure, on: response)
            }
            // **アラートに遮られて XCTest が諦めた操作を 200 にしない**(issue は record で握りつぶされる)。
            // 422 = 「セッションはあるが今は無理」(409 は requireApp だけ = ホストが activate を撃つ)
            if let blocked = InterruptionGuard.shared.take() {
                let own = blockedByOwnAppAlert()
                response = .error(InterruptionGuard.message(blocked, ownAppAlert: own), status: 422,
                                  reason: InterruptionGuard.notDeliveredReason(path: request.path, ownAppAlert: own))
            }
            return response
        } catch let error as BridgeError {
            // 遮られて諦めた結果の二次的な失敗(要素が見つからない等)より、遮った事実を先に言う
            if let blocked = InterruptionGuard.shared.take() {
                let own = blockedByOwnAppAlert()
                return .error(InterruptionGuard.message(blocked, ownAppAlert: own), status: 422,
                              reason: InterruptionGuard.notDeliveredReason(path: request.path, ownAppAlert: own))
            }
            // 撃つ前の門(CoordinatePinch)の断りも、確定と言えるのは `/tap` だけ(2本指・連続の合成は途中の1本目が届いている)
            let reason = error.reason == BridgeAPI.systemAlertBlockedReason
                ? InterruptionGuard.notDeliveredReason(path: request.path, ownAppAlert: false) : error.reason
            return .error(error.message, status: error.status, reason: reason)
        } catch {
            if let blocked = InterruptionGuard.shared.take() {
                let own = blockedByOwnAppAlert()
                return .error(InterruptionGuard.message(blocked, ownAppAlert: own), status: 422,
                              reason: InterruptionGuard.notDeliveredReason(path: request.path, ownAppAlert: own))
            }
            return .error(Self.describingLostConnection(error, appState: app?.state, bundleID: sessionBundleID), status: 500)
        }
    }

    /// XCTest の操作は失敗しても例外を投げないので、200 の応答に失敗を注記する(打鍵は `requireSent` が 422 にする)
    private static let issueNotedPaths: Set<String> = ["/tap", "/press", "/doubletap", "/swipe", "/drag", "/pinch", "/gesture", "/hold"]

    private static func notingIssue(_ failure: String, on response: BridgeHTTPServer.Response) -> BridgeHTTPServer.Response {
        guard var ok = try? JSONDecoder().decode(OKResponse.self, from: response.body) else { return response }
        ok.note = [ok.note, "XCTest reported a failure while sending this gesture, so it may not have happened: \(failure)"]
            .compactMap { $0 }.joined(separator: "; ")
        return .json(ok)
    }

    /// 遮ったのが対象アプリ自身のアラートか。**両方が肯定的に読めたときだけ** true(セッションのアプリにアラートがあり、
    /// SpringBoard には無い)。どちらかが読めない・SpringBoard にもあるなら false = 従来のシステムアラートの文言(推測で名指さない)
    /// セッションが無い inapp-boost の DSL では `app` が nil なので、`/home` の要求が運ぶ対象の bundle ID の
    /// XCUIApplication(`homeTargetApp`)で読む
    private func blockedByOwnAppAlert() -> Bool {
        guard let probe = app ?? homeTargetApp, probe.alerts.firstMatch.exists else { return false }
        return SystemAlertProbe.front() == nil
    }

    /// XCTest の「Lost connection to the application」(ui-testing.error の 10009)で落ちた操作の文言。
    /// **アプリのプロセスが居ない(`state == .notRunning`)と確かめられたときだけ**、`requireLiveApp` の 503 と同じ事実を先頭に言う
    /// (生の XCTest の文言だけだと、アプリが居ないことが読み取れない)。居る・分からないときは元の文言のまま = 推測を足さない。
    /// ステータスは呼び手が 500 のまま(届いたか分からない操作なので、503 の「撃つ前に断った」とは意味が違う)
    static func describingLostConnection(_ error: Error, appState: XCUIApplication.State?, bundleID: String?) -> String {
        let ns = error as NSError
        guard ns.domain == "com.apple.dt.xctest.ui-testing.error", ns.code == 10009, appState == .notRunning else {
            return "\(error)"
        }
        return "the target app (\(bundleID ?? "?")) is not running (XCTest lost its connection to it: \(error))"
    }

    // MARK: - Handlers

    private func handleStatus() -> BridgeHTTPServer.Response {
        let device = UIDevice.current
        return .json(StatusResponse(
            ready: true,
            device: device.name,
            osVersion: "\(device.systemName) \(device.systemVersion)",
            sessionBundleID: sessionBundleID,
            bridge: "xcuitest",
            protocolVersion: BridgeAPI.bridgeProtocolVersion,
            // 画面が進んでいるかの計器(DisplayHeartbeat 参照)。凍結を絵の一様さではなく直接測る
            displayIdleSeconds: DisplayHeartbeat.shared.idleSeconds,
            quiescenceControlAvailable: QuiescenceWait.available,
            // 起動元の自己申告(doctor の刈り取り判定が依存。BridgeDTO の各フィールド参照)
            ownerRepo: ProcessInfo.processInfo.environment["FT_OWNER_REPO"],
            ownerPid: Int(ProcessInfo.processInfo.processIdentifier),
            idleSeconds: idleSecondsProvider.map { $0() },
            // 載っているシミュレータの UDID(H)。ホストが port ではなく udid で宛先を
            // 指せるようにするための申告。実機には SIMULATOR_UDID が無いので nil
            udid: ProcessInfo.processInfo.environment["SIMULATOR_UDID"],
            orientation: XCUIDevice.shared.orientation.ftOrientation,
            // 画面が2枚以上なら /screenshot に display= が要る(DisplayRouting)。数えるのは bounds だけ = 撮らない
            multiDisplay: DisplayRouting.isMultiDisplay ? true : nil,
            elementClassQuery: elementClassQueryOutcome))
    }

    private func handleLaunch(_ body: Data) throws -> BridgeHTTPServer.Response {
        let req = try decode(LaunchRequest.self, body)
        let target = XCUIApplication(bundleIdentifier: req.bundleID)
        // 別のアプリはステータスバーの出し方も Web のページも違う
        if req.bundleID != sessionBundleID {
            statusBarBottomByScreen = [:]
            webSliderGrab = nil
        }
        // springboard は起動せず参照のみ(launch するとホームに飛びシステムアラートを消す。
        // ハイブリッドのフォールバックで、アプリ上に載ったシステム UI を非破壊で走査/操作するため)。
        if req.bundleID == "com.apple.springboard" {
            app = target
            sessionBundleID = req.bundleID
            refFrames = [:]
            refIdentity = [:]
            refElements = [:]
            refNodeLinks = [:]
            return .json(OKResponse())
        }
        if req.attachOnly == true {
            // simctl 等で起動済みのアプリへのプロキシ接続のみ(activate() の約1s を払わない。
            // 前面到達の確認だけ行う=未起動なら即エラーで呼び出し側が診断できる)
            guard target.state == .runningForeground
                || target.wait(for: .runningForeground, timeout: BridgeRouter.attachForegroundWaitSeconds) else {
                throw BridgeError(500, "the app to attach to is not in the foreground:"
                    + " \(req.bundleID) (check whether simctl launch succeeded)")
            }
        } else if req.activate == true {
            target.activate()
        } else {
            refusedClear = nil
            target.launch()
        }
        guard target.state == .runningForeground || target.wait(for: .runningForeground, timeout: BridgeRouter.launchForegroundWaitSeconds) else {
            // 観測した事実(前面に来なかった・その時の state)だけを言う。未インストールか起動直後に落ちたかは
            // ここでは分けられない(落ちた回はホストがクラッシュレポートを添える)
            throw BridgeError(500, "could not launch \(req.bundleID): it was not in the foreground"
                + " \(Int(BridgeRouter.launchForegroundWaitSeconds))s after launch (app state: \(target.state.ftName))")
        }
        app = target
        sessionBundleID = req.bundleID
        refFrames = [:]
        refIdentity = [:]
        refElements = [:]
        refNodeLinks = [:]
        return .json(OKResponse())
    }

    struct Captured {
        let elements: [ElementInfo]
        let frames: [Int: CGRect]
        /// `/hittable` が ref から要素を引き直すための手掛かり
        var identities: [Int: (identifier: String?, label: String?, type: String)] = [:]
        /// ref → 節の鎖(`POST /renderer`)。`refNodeLinks` へ移る
        var nodeLinks: [Int: NodeLink] = [:]
        let truncated: Int
        /// 捨てた候補の内訳(SnapshotResponse.truncatedTiers)。件数だけでは
        /// 「選べる物が消えたのか、飾りが消えただけか」をホストが区別できない
        var truncatedTiers: [String: Int] = [:]
        /// 要素上限の外で送った bulk の件数(SnapshotResponse.bulkExemptCount)
        var bulkExempt: Int = 0
        let screen: CGRect
        /// SnapshotResponse.keyboardShown/keyboardFrame 用。**Captured に載せる**: 整定ループは
        /// captureOnce を複数回まわして「返す1回」を選ぶので、インスタンス変数だと返却ツリーと
        /// 1回ズレる。nil = 非表示または不明(XCUITest は「非表示」を積極的に確認できない)
        let keyboardFrame: CGRect?
        /// captureSettled が **budget 切れで打ち切った**(= 収束していないツリー)。
        /// 黙って返すと「毎回 350ms 使い切っているのに誰も気付かない」状態が続くので note にする
        var settleCapped: Bool = false
        /// WebView 内の画面外ノード(スクロールヒント)。Android の SnapshotBuilder と同じ契約 =
        /// ref 0・elements に混ぜない(見えない要素へ exist/tap が当たる)・実座標。iOS は
        /// XCUITest が実座標のまま報告するので復元は不要(2026-08-04 実測)。
        /// 読み手は StepExecutor.offscreenJump / offscreenEdgeJump
        let offscreen: [ElementInfo]
        /// アプリ本体の窓より手前の別 UIWindow の枠(SnapshotResponse.overlayWindowFrames。`overlayWindows` の doc)
        var overlayWindowFrames: [FTRect] = []
        /// 枠の無い名前付きの文字(SnapshotResponse.framelessTexts)。主画面の木だけ(他の画面の木は申告しない)
        var framelessTexts: [FramelessText] = []
    }

    private func handleSnapshot(_ request: BridgeHTTPServer.Request) throws
        -> BridgeHTTPServer.Response {
        // `max=<n>` は呼び手が1回だけ上限を引き上げるためのもの(BridgeAPI.maxSnapshotElementsCeiling)。
        // 解釈は resolvedSnapshotElementLimit の1箇所 = ホスト・3ブリッジで同じ規則
        snapshotElementLimit = BridgeAPI.resolvedSnapshotElementLimit(
            request.queryValue("max").flatMap { Int($0) })
        let app = try requireForegroundApp()
        // 操作直後のみ整定してから取得する(captureSettled)。XCUITest の tap quiescence は
        // 非同期 push 遷移の完了前に返るため、直後の素取得は遷移前ツリーを返す(実測 50%)。
        // 連続 snapshot(settlePending=false)は整定不要なので素取得のまま。
        let readStarted = ResponseMeasurement.nowMs()
        let cap = try settlePending ? captureSettled(app) : captureOnce(app)
        settlePending = false
        lastTreeScreen = cap.screen

        refFrames = cap.frames
        refIdentity = cap.identities
        refNodeLinks = cap.nodeLinks
        let flagged = withFocusedFlag(cap.elements, app: app)
        // ref → 要素(handleType の読み返しが identifier / 直前の値を使う)。frame と同じ寿命。**焦点の印を付けた側から作る** ——
        // /type の「直前に別の欄が焦点を持っていたか」の判定(`TypeReadback` の focused を読むもの)は印が無いと一度も働かない
        refElements = Dictionary(uniqueKeysWithValues: zip(flagged.map(\.ref), flagged))
        // 隠れたキーボードは画面の外の矩形で来る(KeyboardWait.onScreen と同じ判定)
        let keyboardOnScreen = cap.keyboardFrame.map { $0.minY < cap.screen.maxY } ?? false
        lastReadFocusedRef = flagged.first { $0.focused == true }.flatMap {
            TypeReadback.carriesFocusToTheNextType(focused: $0, keyboardOnScreen: keyboardOnScreen, cleared: clearedFieldWithFocus) ? $0.ref : nil
        }
        let response = snapshotResponse(cap, elements: flagged)
        // レスポンス計測の観測中なら、この木も読みとして残す(計測していなければ何もしない)
        ResponseMeasurement.recordHostRead(response, startMs: readStarted, endMs: ResponseMeasurement.nowMs())
        return .json(response)
    }

    /// GET /snapshot と /responseObservation の木が同じ形になるよう、応答の組み立てを共有する
    /// (後者は焦点の申告 `withFocusedFlag`(ライブクエリ)を省いた elements を渡す)
    func snapshotResponse(_ cap: Captured, elements: [ElementInfo]) -> SnapshotResponse {
        SnapshotResponse(
            sessionBundleID: sessionBundleID,
            screen: FTRect(x: cap.screen.origin.x, y: cap.screen.origin.y,
                           width: cap.screen.width, height: cap.screen.height),
            elements: elements,
            truncatedCount: cap.truncated,
            note: cap.settleCapped ? "snapshot taken before the screen settled (budget)" : nil,
            offscreen: cap.offscreen.isEmpty ? nil : cap.offscreen,
            // 木を読んで `.keyboard` が無かった = 非表示と確定(false)。nil は「測っていない」(KeyboardWait.shownState)で、
            // nil を返すと keyboardIsNotShown が必ず「cannot determine」で赤になる
            keyboardShown: cap.keyboardFrame != nil,
            keyboardFrame: cap.keyboardFrame.map {
                FTRect(x: $0.origin.x, y: $0.origin.y, width: $0.width, height: $0.height)
            },
            overlayWindowFrames: cap.overlayWindowFrames.isEmpty ? nil : cap.overlayWindowFrames,
            truncatedTiers: cap.truncatedTiers.isEmpty ? nil : cap.truncatedTiers,
            bulkExemptCount: cap.bulkExempt > 0 ? cap.bulkExempt : nil,
            safeAreaTop: statusBarBand(screen: cap.screen),
            framelessTexts: cap.framelessTexts.isEmpty ? nil : cap.framelessTexts)
    }

    /// アプリの safeAreaInsets は別プロセスのランナーから読めないので、**SpringBoard のステータスバーの枠の下端**を帯の高さとして申告する
    /// (ステータスバーの帯の中を撃つと、アプリでなくステータスバーに当たる = 戻るボタンが帯へ寄った形で何も押さずに ✅ だった)。
    /// ステータスバーが無い(隠れた・横向き)・読めないときは不明(推定の定数は置かない)
    private func statusBarBand(screen: CGRect) -> SafeAreaTop {
        let key = "\(Int(screen.width))x\(Int(screen.height))"
        if let known = statusBarBottomByScreen[key] { return known }
        var band = SafeAreaTop.unknown
        _ = FTCatchObjCException({
            let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
            // SpringBoard の木の画面が表示中の画面(アプリの画面)と違う大きさなら、その座標は使わない(内蔵画面が2枚の Simulator は
            // 閉じていても開いた大きさを返し、帯が画面の半分と申告された)。判定は `AppIconLocator.treeMatchesShownDisplay`(tapAppIcon の
            // 照合)と同じ: 向きは問わない・1pt 未満は丸め。Runner のビルドに AppIconLocator は入らないので式を写している(片方だけ変えない)
            let tree = springboard.frame
            func same(_ a: CGFloat, _ b: CGFloat) -> Bool { abs(a - b) < 1 }
            guard tree.width <= 0 || tree.height <= 0 || screen.width <= 0 || screen.height <= 0
                    || (same(tree.width, screen.width) && same(tree.height, screen.height))
                    || (same(tree.width, screen.height) && same(tree.height, screen.width)) else { return }
            let bar = springboard.statusBars.firstMatch
            // 下端が画面の高さに届く枠は帯ではない(横向きの SE3 の実機で 375 = 画面の高さ全部を申告し、全部の tap に帯の警告が付いた)。
            // **縦長の枠も上端の帯ではない**(閉じた iPhone Duo の Simulator はステータスバーを右端に縦に置き、枠の下端 317 を帯と申告して
            // 画面の上半分の tap に警告が付いた。実測)= 横に伸びた枠だけを帯と読む
            if bar.exists, bar.frame.height > 0, bar.frame.width > bar.frame.height,
               bar.frame.minY <= 1, bar.frame.maxY < screen.height {
                band = .measured(Double(bar.frame.maxY))
            }
        })
        // 読めなかった結果は控えない(次の読みで聞き直す)。横向きは帯が無いのが普通なので控える(毎回の照会を払わない)
        if band != .unknown || screen.width > screen.height { statusBarBottomByScreen[key] = band }
        return band
    }

    /// フォーカス中要素の申告(clearInput 事後検証用。ElementInfo.focused 参照)。
    /// captureOnce の snapshot ツリーは `hasKeyboardFocus` を持たない(値は KVC 専用の
    /// ライブクエリでしか読めない)ため、**要素ごとに追加クエリを撃つのではなく**
    /// フォーカス要素だけ1回引いて突き合わせる(規則は `FocusedElementMatch`)。
    /// 見つからなければ全要素 focused なしのまま返す。`snapshot()` 1回で identifier と frame を同時に読む
    /// (exists → frame の2回の問い合わせの間に焦点が消えると frame の読みが XCUI の失敗になる)。
    /// **先に `exists` を聞く**: 一致する要素が無いと `snapshot()` は約 2 秒待ってから失敗する
    /// (実測 Xcode 27・Simulator: 焦点の無い画面の /snapshot が毎回 2.05s → 0.02s)。exists の後に焦点が消えても
    /// `try?` の snapshot が nil になるだけ
    private func withFocusedFlag(_ elements: [ElementInfo], app: XCUIApplication) -> [ElementInfo] {
        let focused = app.descendants(matching: .any)
            .matching(NSPredicate(format: "hasKeyboardFocus == true")).firstMatch
        guard focused.exists, let snap = try? focused.snapshot() else { return elements }
        let focusedFrame = FTRect(x: snap.frame.origin.x, y: snap.frame.origin.y,
                                  width: snap.frame.width, height: snap.frame.height)
        guard let index = FocusedElementMatch.index(identifier: snap.identifier, frame: focusedFrame,
                                                    in: elements) else { return elements }
        var out = elements
        out[index].focused = true
        return out
    }

    /// 整定してから取得する(操作直後の 1 回だけ)。
    ///
    /// **固定 sleep にしない**(2026-07-30 実測): 必要量はマシン性能・並列負荷・アニメーション長に
    /// 依存するため 1 つの定数(一律 350ms を試した)では合わない。
    /// 外形計測では、タブ遷移は 350ms 待たずとも 1 回目から安定していた一方(= 過剰)、
    /// **スワイプ直後は 350ms 後もフレームが動き続けていた**(= 不足。y が 6 回連続で変化)。
    ///
    /// **成立の根拠**: 連続取得でツリーは毎回更新される(同条件で署名 6 回中 6 種)。
    /// XCUITest の snapshot キャッシュは取得をまたいで居座らないため、
    /// 「連続 2 回一致 = 静止」で判定できる。
    ///
    /// 早抜け防止に **minSettle** を置く: 遷移がまだ始まっていない時点で 2 回撮ると
    /// 「遷移前のツリーで一致」して stale を掴む。最初の 1 回はここを待ってから撮る。
    /// 収束しない画面(スピナー・常時アニメーション)のために **budget** で必ず打ち切る。
    ///
    /// **残存リスク**: minSettle だけは固定待ちなので環境依存が残る。遷移の開始が
    /// minSettle より遅い機械では、2 回とも遷移前のツリーを撮って「一致 = 静止」と
    /// 誤判定しうる。「操作前のツリーと違うこと」を条件に足せば消せるが、画面を変えない
    /// 操作(no-op なタップ等)で必ず budget を使い切るので採らない。
    /// アサーション経路は StepExecutor 側が PollBackoff で撮り直すため、この誤判定は
    /// 「1 周ぶん遅くなる」に吸収される。吸収されないのは snapshot の frame を
    /// タップ座標に使う経路(スクロール探索の終端)。
    private func captureSettled(_ app: XCUIApplication) throws -> Captured {
        // budget は**入口からの総経過**の上限。旧実装の固定 350ms と同等に置くことで
        // 「収束しない画面(スクロール慣性・スピナー)でも従来より遅くならない」を担保する。
        // 実測(2026-07-30): Flutter のスクロール慣性は 800ms でも収束しなかったので、
        // 待ち切る設計にはしない。スクロール後の静止は**ホスト側の settleAfterScroll**
        // (frame が連続 2 回同じ・最大 600ms)が担うので、ここで粘る必要はない。
        let minSettle: TimeInterval = 0.12   // 遷移の立ち上がりを待つ床(取得 1 回ぶん相当)
        let budget: TimeInterval = BridgeRouter.settleBudgetSeconds
        let deadline = Date().addingTimeInterval(budget)

        Thread.sleep(forTimeInterval: minSettle)
        var previous = try captureOnce(app)
        var previousSignature = Self.signature(previous)
        while Date() < deadline {
            let current = try captureOnce(app)
            let signature = Self.signature(current)
            if signature == previousSignature { return current }
            previous = current
            previousSignature = signature
        }
        // budget 切れ。previous は常に直近の取得(収束はしていない)。
        // **打ち切ったことを申告する**(handleSnapshot が note にする)
        previous.settleCapped = true
        return previous
    }

    /// 静止判定の署名。ラベル・型・矩形が全て同じなら「動いていない」とみなす
    /// (スクロール中は y が変わるので frame を必ず含める)。
    private static func signature(_ captured: Captured) -> String {
        var text = ""
        text.reserveCapacity(captured.elements.count * 24)
        for element in captured.elements {
            let frame = element.frame
            text += "\(element.label ?? "")|\(element.type)|"
            text += "\(Int(frame.x)),\(Int(frame.y)),\(Int(frame.width)),\(Int(frame.height));"
        }
        return text
    }

    /// **その ref を撃つと本当にそれに当たるか**を XCUITest 自身に聞く(`XCUIElement.isHittable`)。
    ///
    /// **なぜブリッジ側にしか置けないか**: `isHittable` は `XCUIElement`(生のクエリ)の API で、
    /// 木を作るのに使う `XCUIElementSnapshot` は持たない。ホストは木しか受け取らないので
    /// 原理的に計算できない。
    ///
    /// **なぜ全要素に付けないか**(2026-08-14 実測・iPhone 17 Pro / iOS 27・126ノード):
    /// 木の取得は 102ms なのに、`isHittable` は**要素ごとに往復**して中央 39ms かかる。
    /// 121 要素に付けると約 5.1 秒 = **snapshot の 50 倍**で、常時払える額ではない。
    /// 対象1件だけなら 72〜146ms(引き方による)なので、**呼び手が疑ったときだけ**聞く形にする。
    ///
    /// **タップ経路は変えない**: タップは従来どおり座標で撃つ(`resolvePoint`)。ここはあくまで
    /// 撃つ前の照会で、`isHittable` の評価そのものは何も操作しない。
    ///
    /// 引き当ては identifier → label の順で、**候補が1つに絞れて frame も一致するときだけ**
    /// 答える(`hittable` が nil = 「引き当てられなかった」で、呼び手は黙る)。
    /// 曖昧なまま別要素の可否を返すと、木の限界を別の嘘で置き換えるだけになる
    /// **システム UI(SpringBoard のアラート)が載っているかだけ**を返す軽い口。
    ///
    /// `GET /snapshot` は木を全部歩いて直列化するので約 185ms(実測 2026-08-21・ホーム画面)
    /// かかり、ステップごとに払える値ではない。ここは `alerts.firstMatch.exists` の1問だけで
    /// 済ませる。**ボタンの読み出しは載っているときだけ**行う(名指しが要るのは出たときだけ)。
    ///
    /// **セッションを変えない**のが要点: `POST /session springboard` は refFrames を消すので、
    /// 操作の途中で呼ぶと直前の snapshot の ref が無効になる。ここは springboard を
    /// **その場で参照するだけ**で、`app` / `sessionBundleID` / `refFrames` に一切触らない。
    private func handleSystemAlert() -> BridgeHTTPServer.Response {
        struct Out: Encodable {
            let present: Bool
            let title: String?
            let buttons: [String]
        }
        guard let alert = SystemAlertProbe.front() else {
            return .json(Out(present: false, title: nil, buttons: []))
        }
        return .json(Out(present: true, title: alert.title.isEmpty ? nil : alert.title, buttons: alert.buttons))
    }

    /// SpringBoard(別プロセス)の木を **セッションを触らずに** 撮る。
    ///
    /// `POST /session springboard` + `GET /snapshot` と結果は同じだが、あちらは `app` /
    /// `sessionBundleID` / `refFrames` を差し替える。**xcuitest モードはブリッジが1本しかなく
    /// 主ドライバと共有している**ため、それを撃つとアプリのセッションと ref が巻き添えになり、
    /// アラートを閉じた次のステップが SpringBoard の木を読んで
    /// `cannot resolve the locator` で落ちる(2026-08-25 に E2E-iOS で実測)。
    ///
    /// 撮る機構(`captureOnce`)は元からアプリを引数で受け取るので、参照した SpringBoard を
    /// 渡して ref を別表へ書くだけでよい。`/systemalert` と同じ「参照するだけ」の規律。
    ///
    /// **アラートの有無で撮る/撮らないを分けない**: この口はホーム画面の走査(tapAppIcon)にも
    /// 使う。SpringBoard は system shell なので背面に回らず、`requireForegroundApp` が
    /// 防いでいる「背面アプリの木を読むとランナーごと落ちる」形には当たらない
    /// **SpringBoard の面(コントロールセンター / 通知センター)がアプリを覆っているか**。
    ///
    /// 覆っていてもアプリ側は何も気付けない —— `/snapshot` は覆う前と同じ木を返し、
    /// `XCUIApplication.state` は `foreground: true`、`/hittable` も `true`(実機で実測)。
    /// **SpringBoard に聞く以外に知る手段が無い**ので専用の口を置く。
    ///
    /// **`/systemui/snapshot` では代用しない**: あちらは木を丸ごと撮る(CC 表示中は 56 要素)。
    /// ここは目印の存在を1問聞くだけ —— `/systemalert` と同じ形。
    /// 目印の集合は `BridgeAPI.systemUICoveringMarkers` が唯一の定義元(実測の根拠もそちら)。
    ///
    /// **述語で1回のクエリにまとめる**(目印ごとに `.exists` を撃つと往復が本数分になる)
    private func handleSystemUICovering() -> BridgeHTTPServer.Response {
        guard let covering = probeSystemUICovering() else {
            return .json(SystemUICoveringResponse(covering: false))
        }
        return .json(SystemUICoveringResponse(covering: true, marker: covering.marker))
    }

    /// 覆っている面の判定(`/systemui/covering` と handleHome のスイッチャー検出が共有する唯一の実装)。
    /// `shrunkenCards` はスイッチャーのときだけ入る(縮んだカードの枠)
    private func probeSystemUICovering() -> (marker: String, shrunkenCards: [CGRect])? {
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        // **前方一致**で見る —— 窓の identifier には接尾辞が付く(実測 2026-09-22:
        // アプリスイッチャーは `SBSwitcherWindow:Main`)。完全一致だと取りこぼし、
        // 覆われているのに「覆われていない」と答える
        let predicate = NSCompoundPredicate(orPredicateWithSubpredicates:
            BridgeAPI.systemUICoveringMarkers.map { NSPredicate(format: "identifier BEGINSWITH %@", $0) })
        // **目印は1件ずつ見る**(`BridgeAPI.coveringCandidateOrder`)。`firstMatch` は木の順で最初の1件だけで、
        // 触れない `SBSwitcherWindow:Main` が CC より先に当たって nil を返していた
        let matches = Array(springboard.descendants(matching: .any).matching(predicate)
            .allElementsBoundByIndex.prefix(8))
        let ids = matches.map { $0.identifier }
        for index in BridgeAPI.coveringCandidateOrder(identifiers: ids) {
            let match = matches[index]
            // **exists だけでは足りない** —— 一度開いた面の窓は閉じてもツリーに残る(実測 2026-09-22:
            // アプリスイッチャーを閉じてホーム画面へ戻っても `SBSwitcherWindow:Main` の exists は
            // true のまま)。**今その面が触れる状態か**で切る
            guard match.exists, match.isHittable else { continue }
            let marker = ids[index]
            // **アプリスイッチャーは「触れる窓」だけでは足りない** —— ホームボタン機(実測 2026-09-24:
            // iPhone SE3 / iOS 26)は設定アプリが前面でも `SBSwitcherWindow:Main` を isHittable と答え、
            // 前面アプリのカードが窓いっぱいのまま 1 枚載っている(Face ID 機・シミュレータは窓が
            // hittable でなく、閉じるとカードも消える)。開いているスイッチャーのカードは縮んで並ぶので、
            // **窓より小さいカードがあるときだけ**覆い(BridgeAPI.appSwitcherCardIsShrunken)。
            // 誤って true にするとライブ操作の前面追従が止まり、前面のアプリの木が一度も読めない
            if marker.hasPrefix(BridgeAPI.appSwitcherMarkerPrefix) {
                let window = match.frame
                let cards = match.descendants(matching: .any)
                    .matching(NSPredicate(format: "identifier BEGINSWITH %@", BridgeAPI.appSwitcherCardPrefix))
                // 枚数は開いているアプリの数(数枚〜十数枚)。frame の照会は 1 枚ずつ往復するので上限を置く
                let shrunken = cards.allElementsBoundByIndex.prefix(16).map { $0.frame }.filter { f in
                    BridgeAPI.appSwitcherCardIsShrunken(cardWidth: f.width, cardHeight: f.height,
                                                        windowWidth: window.width, windowHeight: window.height)
                }
                guard !shrunken.isEmpty else { continue }
                return (marker, shrunken)
            }
            return (marker, [])
        }
        return nil
    }

    private func handleSystemUISnapshot(_ request: BridgeHTTPServer.Request) throws
        -> BridgeHTTPServer.Response {
        snapshotElementLimit = BridgeAPI.resolvedSnapshotElementLimit(
            request.queryValue("max").flatMap { Int($0) })
        let springboard = systemUIAnchor()
        // **`settlePending` は /snapshot と同じように消費する**。置き換え前の経路は
        // `POST /session springboard` が mutatingPaths に居たので、続く /snapshot が必ず
        // captureSettled を通っていた。素取得に落とすと、アラートを閉じた直後・アイコンを叩いた
        // 直後の1枚をアニメーション中に撮り、続く /systemui/tap が座標を外す。
        // **どちらの口が先に来ても1回だけ**待つ(消費するのは最初に撮った方)
        let cap = try settlePending ? captureSettled(springboard) : captureOnce(springboard)
        settlePending = false
        lastTreeScreen = cap.screen
        systemRefFrames = cap.frames
        // アラートの子孫(木の順で、アラートより深い続きの要素)だけ。押す点(枠の中心)をアラートの中へ収める
        var alert: ElementInfo?
        for element in cap.elements {
            if let open = alert, element.depth <= open.depth { alert = nil }
            if alert == nil, element.type == "alert" { alert = element; continue }
            guard let alert else { continue }
            let frame = BridgeAPI.pressableSystemFrame(element.frame, inAlert: alert.frame)
            systemRefFrames[element.ref] = CGRect(x: frame.x, y: frame.y, width: frame.width, height: frame.height)
        }
        return .json(SnapshotResponse(
            sessionBundleID: "com.apple.springboard",
            screen: FTRect(x: cap.screen.origin.x, y: cap.screen.origin.y,
                           width: cap.screen.width, height: cap.screen.height),
            elements: cap.elements,
            truncatedCount: cap.truncated,
            note: nil))
    }

    /// `/systemui/snapshot` が振った ref を叩く。**アプリの refFrames は読まない**
    /// (別の名前空間。取り違えると座標が1枚前のアプリの木のものになる)
    private func handleSystemUITap(_ body: Data) throws -> BridgeHTTPServer.Response {
        let req = try decode(TapRequest.self, body)
        guard let ref = req.ref else {
            throw BridgeError(400, "ref is required (GET /systemui/snapshot first)")
        }
        guard let frame = systemRefFrames[ref] else {
            throw BridgeError(404,
                "unknown system-UI reference number [\(ref)] — run GET /systemui/snapshot first")
        }
        if springBoardTapWouldMissNow(bundleID: "com.apple.springboard") {
            throw refuseLandscapeSpringBoardTap()
        }
        let point = CGPoint(x: frame.midX, y: frame.midY)
        if let display = DisplayRouting.target(for: systemUIAnchor()) {
            try CoordinatePinch.tap(at: point, display: display, touchSeconds: Self.doubleTapTouchDuration, systemUI: true)
            return .json(OKResponse())
        }
        gestureQuiescence {
            ResponseMeasurement.noteInjection()
            coordinate(systemUIAnchor(), point).tap()
        }
        return .json(OKResponse())
    }

    /// 横向きの SpringBoard は枠を縦の座標系のまま返し(画面は縦と横の和)、座標で撃つと done のまま空振りする。
    /// 要素で叩く(`XCUIElement.tap()`)も効かない: XCTest がその要素を「アラートに遮られている」と判定し、
    /// InterruptionGuard の下では操作を諦める(2026-10-04 実測。MN-66.6)。
    /// 当たらないと分かっている操作で done を返さず 422 で断る(422 = セッションはあるが今は無理)
    private func refuseLandscapeSpringBoardTap() -> BridgeError {
        BridgeError(422, "the device is in landscape: SpringBoard reports its elements in portrait coordinates,"
            + " so a tap on them would miss (XCTest also refuses to tap them by element in this state)."
            + " Rotate the device back to portrait, then tap the system UI again")
    }

    /// `/systemui/*` の座標ジェスチャが原点にするアプリ。
    ///
    /// **セッションのアプリを使わない**のが要点。この口の呼び手(tapAppIcon)は
    /// 直前に `home()` を撃っており、セッションのアプリは**背面**か、まだ**起動していない**。
    /// 前者を `/drag` に流すと背面アプリの座標解決で `Find the Application` を約45秒リトライして
    /// **ランナーごと落ち**、後者は `requireLiveApp` の 503 で弾かれる(旧経路は
    /// `POST /session springboard` がセッションごと差し替えていたので、どちらも起きなかった)。
    ///
    /// 座標は画面座標なので、原点が (0,0) の SpringBoard を基準にすれば
    /// **前面に何が居ても同じ点を叩く**(`/appswitcher` と `/home` が同じ理由で既にこうしている)。
    /// **`/tap` 側を勝手に SpringBoard へ寄せてはいけない** —— あちらの 503 は
    /// 「アプリが死んでいる」の申告で、ホストが復帰に使っている(requireLiveApp の doc)
    private func systemUIAnchor() -> XCUIApplication {
        XCUIApplication(bundleIdentifier: "com.apple.springboard")
    }

    /// `/drag` の SpringBoard 版(tapAppIcon のページ送り)
    private func handleSystemUIDrag(_ body: Data) throws -> BridgeHTTPServer.Response {
        let req = try decode(DragRequest.self, body)
        return try performDrag(req, in: systemUIAnchor(), systemUI: true)
    }

    /// `/swipe` の SpringBoard 版(tapAppIcon が座標を作れなかったときの退避先)。
    /// **path 付きは受けない** —— 呼び手はページ送りの座標を作れなかったから来ているので、
    /// 向き基準の全画面スワイプだけで足りる
    private func handleSystemUISwipe(_ body: Data) throws -> BridgeHTTPServer.Response {
        let req = try decode(SwipeRequest.self, body)
        let app = systemUIAnchor()
        if let display = DisplayRouting.target(for: app) {
            try swipeOnDisplay(req.direction, path: nil, velocity: nil, display: display, systemUI: true)
            return .json(OKResponse())
        }
        gestureQuiescence {
            ResponseMeasurement.noteInjection()
            switch req.direction {
            case .up: app.swipeUp()
            case .down: app.swipeDown()
            case .left: app.swipeLeft()
            case .right: app.swipeRight()
            }
        }
        return .json(OKResponse())
    }

    /// `/hittable` の3本目(型と枠)が枠を読み比べる候補の上限。根拠: 枠の読みは候補1件ごとに XCUITest への往復(数十 ms)で、
    /// 64 件なら最悪でも数秒に収まる。超えたら引かず unresolved(呼び手は何も言わない)
    static let typeFrameCandidateLimit = 64

    private func handleHittable(_ request: BridgeHTTPServer.Request) throws
        -> BridgeHTTPServer.Response {
        let app = try requireForegroundApp()
        // ref あり = 直前の snapshot の表から素性と枠を引く。ref なし = 呼び手(inapp-boost モードの DSL。木の番号が
        // in-app のものでここでは通じない)が素性と枠を直に送る(identifier・label は百分率符号化)
        let ref: Int
        let frame: CGRect
        let identity: (identifier: String?, label: String?, type: String)
        if let given = request.queryValue("ref").flatMap({ Int($0) }) {
            guard let known = refFrames[given], let knownIdentity = refIdentity[given] else {
                throw BridgeError(404, "unknown reference number [\(given)] — run GET /snapshot first")
            }
            ref = given
            frame = known
            identity = knownIdentity
        } else {
            func number(_ key: String) -> Double? { request.queryValue(key).flatMap { Double($0) } }
            guard let x = number("x"), let y = number("y"), let w = number("w"), let h = number("h") else {
                throw BridgeError(400, "ref, or x/y/w/h, is required")
            }
            ref = -1
            frame = CGRect(x: x, y: y, width: w, height: h)
            identity = (request.queryValue("identifier")?.removingPercentEncoding,
                        request.queryValue("label")?.removingPercentEncoding, "")
        }
        struct Point: Encodable { let x: Double; let y: Double }
        struct Out: Encodable {
            let ref: Int
            /// nil = 引き当てられなかった(呼び手は何も言わない)
            let hittable: Bool?
            let resolvedBy: String
            /// XCTest が要素を押すときに使う点(画面の pt)。押せる(hittable)と答えたときだけ。中心が切り取られた要素
            /// (キーボードで縮んだメニューの台の縁の項目)では見えている部分の点になる。読めなければ nil
            let hitPoint: Point?
        }
        func answer(_ hittable: Bool?, _ how: String, hitPoint: Point? = nil) -> BridgeHTTPServer.Response {
            .json(Out(ref: ref, hittable: hittable, resolvedBy: how, hitPoint: hitPoint))
        }
        // 非公開の `hitPointCoordinate`(XCUIAutomation に在る)。押せない要素で読むと XCTest が失敗を記録しうるので
        // isHittable が true のときだけ読む。セレクタが無い版・例外は nil
        func hitPoint(of element: XCUIElement) -> Point? {
            let key = "hitPointCoordinate"
            guard element.responds(to: NSSelectorFromString(key)) else { return nil }
            var coordinate: XCUICoordinate?
            _ = FTCatchObjCException({ coordinate = element.value(forKey: key) as? XCUICoordinate })
            guard let point = coordinate?.screenPoint, point.x.isFinite, point.y.isFinite else { return nil }
            return Point(x: Double(point.x), y: Double(point.y))
        }

        // **frame の一致まで確かめる**: 同じ id/label が複数あるとき、別の個体の可否を
        // 返してしまうのを防ぐ(1pt の丸めは許容)
        func matches(_ element: XCUIElement) -> Bool {
            let f = element.frame
            return abs(f.origin.x - frame.origin.x) <= 1 && abs(f.origin.y - frame.origin.y) <= 1
                && abs(f.width - frame.width) <= 1 && abs(f.height - frame.height) <= 1
        }
        func unique(_ query: XCUIElementQuery, _ how: String, candidateLimit: Int? = nil) -> BridgeHTTPServer.Response? {
            // 候補の数が上限を超えるなら列挙しない(枠の読みは候補1件ごとに XCUITest への往復。尽きたら nil = 呼び手は unresolved で何も言わない)
            if let candidateLimit, query.count > candidateLimit { return nil }
            let all = query.allElementsBoundByAccessibilityElement.filter(matches)
            guard all.count == 1, let element = all.first else { return nil }
            let hittable = element.isHittable
            return answer(hittable, how, hitPoint: hittable ? hitPoint(of: element) : nil)
        }

        if let id = identity.identifier, !id.isEmpty {
            // 同じ id の部品が並ぶ画面(一覧の行の部品)では、枠の読みが候補ごとの往復になる(Apple マップの出発時刻:
            // 同じ id 15 件・1往復 58ms)。ラベルもあれば先に id+ラベルで絞る(同じ画面で 1 件)。絞った問いで引けなければ
            // id だけの問いへ(従来どおり)。ref の問いのラベルは snapshot の `node.label` = この述語が見る値と同じ。ref の無い問いは
            // 呼び手が送ったラベル(inapp-boost モードの DSL は in-app の木のラベル)で、食い違うと絞った問いの解決1回ぶん遅れるだけ(答えは同じ)
            if let label = identity.label, !label.isEmpty,
               let hit = unique(app.descendants(matching: .any)
                                .matching(NSPredicate(format: "identifier == %@ AND label == %@", id, label)),
                                "identifier+label") {
                return hit
            }
            if let hit = unique(app.descendants(matching: .any).matching(identifier: id), "identifier") {
                return hit
            }
        }
        if let label = identity.label, !label.isEmpty,
           let hit = unique(app.descendants(matching: .any)
                                .matching(NSPredicate(format: "label == %@", label)), "label") {
            return hit
        }
        // 3本目: id もラベルも無い容器(CMP のシートの一覧等)は、保存済みの型と枠の一致で引く。
        // 枠の一致は上の `matches`(1pt)を共有し、同じ型・同じ枠が複数なら引かない(別の個体の可否を返さない)。
        // **identifier も label も無い要素だけ**(あれば上の2本で引けなかった = 別の個体と取り違えやすいので型と枠だけで引かない)。
        // 候補は `typeFrameCandidateLimit` 件まで(枠の読みが1件ごとに往復で、型だけの候補は画面の全要素になりうる)
        let hasName = !(identity.identifier ?? "").isEmpty || !(identity.label ?? "").isEmpty
        if !hasName, let type = Self.elementType(named: identity.type),
           let hit = unique(app.descendants(matching: type), "type-frame", candidateLimit: Self.typeFrameCandidateLimit) {
            return hit
        }
        return answer(nil, "unresolved")
    }

    /// セッションのアプリを撮るたびに署名を履歴へ入れる(/snapshot・整定・読み戻しの全部が履歴を育てる)。
    /// **他のアプリ(SpringBoard のアラートの照会など)の読みは入れない** —— 入れると交互の読みで毎回「変わった」になり、
    /// 静止した画面でも毎回閾値ぶん待つ。セッションを向け直す /session は処理の後で履歴を捨てる(`handle`)
    func captureOnce(_ app: XCUIApplication) throws -> Captured {
        let captured = try captureTree(app)
        if app === self.app { treeHistory.observe(Self.signature(captured), at: Date()) }
        return captured
    }

    private func captureTree(_ app: XCUIApplication) throws -> Captured {
        let root = try app.snapshot()
        // 別 UIWindow の上部バナー(高さ180)の本体に触れた直後、root.frame が**そのバナー窓の
        // frame** に縮む(402x180)。そのまま使うと下の shouldInclude の `frame.intersects(screen)`
        // がアプリ本体を丸ごと画面外扱いして木から消す(XCUITest 固有。in-app は可視な窓を自分で歩く)
        // 主画面以外の画面(DisplayRouting)では根が本来の向きの大きさ(縦長)で来て、木は表示の向き(横長)なので、
        // 画面は表示の向きの大きさにする(根のままだと横長の木の右側が画面外として落ち、ホストの座標換算も縦横が逆になる)
        let display = DisplayRouting.target(root: root, app: app)
        if let display, display.treeInNative {
            return captureOtherDisplay(root, display: display)
        }
        let screen = display.map { CGRect(origin: .zero, size: $0.interfaceSize) }
            ?? Self.screenBounds(root: root)
        var elements: [ElementInfo] = []
        var frames: [Int: CGRect] = [:]
        var identities: [Int: (identifier: String?, label: String?, type: String)] = [:]
        var nodeLinks: [Int: NodeLink] = [:]
        var truncated = 0
        var truncatedTiers: [String: Int] = [:]
        var bulkExempt = 0
        var keyboardFrame: CGRect?
        var offscreenHints: [ElementInfo] = []
        var framelessTexts: [FramelessText] = []
        // **SpringBoard のセッションでは手前の窓を申告しない**: 窓はすべてシステムの窓(ステータスバー等が全画面の枠で
        // 中身を出す)で、アプリの手前に浮く UIWindow と区別できず、ホーム画面の全アイコンが「窓の下」と警告された(実機 3/3)。見逃す側に倒す
        let overlays = sessionBundleID == "com.apple.springboard" ? [] : Self.overlayWindows(root: root)
        lastContributingOverlayWindows = []
        lastOverlayWindowContent = [:]
        collect(root, depth: 0, screen: screen,
                elements: &elements, frames: &frames, identities: &identities, nodeLinks: &nodeLinks,
                truncated: &truncated,
                truncatedTiers: &truncatedTiers, bulkExempt: &bulkExempt,
                keyboardFrame: &keyboardFrame, offscreenHints: &offscreenHints, framelessTexts: &framelessTexts,
                overlayWindowIndices: Set(overlays.map(\.index)))
        // **木に中身を1つも出さなかった窓は申告しない**: キーボードを閉じた後に残る窓は名前の無い入れ物だけで(実測 3 段・
        // 要素 0)、数えると以後の全要素が「手前の窓に覆われている」と警告された。アプリのバナー・モーダルは中身を出す
        // **キーボードを出さない inputAccessoryView だけの窓**(画面いっぱいの窓に入力バーだけが載る)は、窓の枠でなく
        // 中身の外接矩形を申告する。窓の枠のままだと画面のどの要素への tap も「手前の窓の下」と誤って警告された(実測 sim8)。
        // 画面いっぱいの窓でも入力欄を持たない窓(全面モーダル・暗幕)は窓の枠のまま
        let overlayFrames = overlays.filter { lastContributingOverlayWindows.contains($0.index) }.map { overlay -> FTRect in
            guard let content = lastOverlayWindowContent[overlay.index], content.hasTextInput,
                  abs(overlay.frame.width - screen.width) <= 1, abs(overlay.frame.height - screen.height) <= 1
            else { return overlay.frame }
            let r = content.union.intersection(screen)
            return r.isNull ? overlay.frame : FTRect(x: r.minX, y: r.minY, width: r.width, height: r.height)
        }
        keyboardFrame = Self.plausibleKeyboardFrame(keyboardFrame, screen: screen, root: root)
        return Captured(elements: elements, frames: frames, identities: identities, nodeLinks: nodeLinks,
                        truncated: truncated,
                        truncatedTiers: truncatedTiers, bulkExempt: bulkExempt, screen: screen,
                        keyboardFrame: keyboardFrame, offscreen: offscreenHints,
                        overlayWindowFrames: overlayFrames, framelessTexts: framelessTexts)
    }

    /// 主画面以外の画面に出ている SpringBoard の木(`DisplayRouting.Target.treeInNative`)。**その画面の窓だけ**を採る
    /// (SpringBoard は両方の画面に窓を持つ。混ぜると外側の並びの要素が内側の座標に載る)。窓の中の枠は本来の向きなので、
    /// 可視判定は本来の向きの画面で行い、返す前に表示の向きへ回す。手前の窓の申告(overlayWindows)はしない
    /// (窓の重なりの前提 = 奥から手前の並びを、画面ごとに分けた並びで確かめていない)
    private func captureOtherDisplay(_ root: XCUIElementSnapshot, display: DisplayRouting.Target) -> Captured {
        var elements: [ElementInfo] = []
        var frames: [Int: CGRect] = [:]
        var identities: [Int: (identifier: String?, label: String?, type: String)] = [:]
        var nodeLinks: [Int: NodeLink] = [:]
        var truncated = 0
        var truncatedTiers: [String: Int] = [:]
        var bulkExempt = 0
        var keyboardFrame: CGRect?
        var offscreenHints: [ElementInfo] = []
        var framelessTexts: [FramelessText] = []
        lastContributingOverlayWindows = []
        for window in root.children where DisplayRouting.displayID(ofSnapshot: window) == display.displayID {
            collect(window, depth: 1, screen: display.nativeBounds,
                    elements: &elements, frames: &frames, identities: &identities, nodeLinks: &nodeLinks,
                    truncated: &truncated,
                    truncatedTiers: &truncatedTiers, bulkExempt: &bulkExempt,
                    keyboardFrame: &keyboardFrame, offscreenHints: &offscreenHints, framelessTexts: &framelessTexts,
                    overlayWindowIndices: [])
        }
        func rotated(_ info: ElementInfo) -> ElementInfo {
            var copy = info
            let r = display.interfaceRect(CGRect(x: info.frame.x, y: info.frame.y,
                                                 width: info.frame.width, height: info.frame.height))
            copy.frame = FTRect(x: r.minX, y: r.minY, width: r.width, height: r.height)
            if let v = info.visibleFrame {  // 申告の可視域も枠と同じ座標系へ(回さないと別の点を撃つ)
                let rv = display.interfaceRect(CGRect(x: v.x, y: v.y, width: v.width, height: v.height))
                copy.visibleFrame = FTRect(x: rv.minX, y: rv.minY, width: rv.width, height: rv.height)
            }
            return copy
        }
        return Captured(elements: elements.map(rotated), frames: frames.mapValues(display.interfaceRect),
                        identities: identities, nodeLinks: nodeLinks, truncated: truncated,
                        truncatedTiers: truncatedTiers, bulkExempt: bulkExempt,
                        screen: CGRect(origin: .zero, size: display.interfaceSize),
                        keyboardFrame: keyboardFrame.map(display.interfaceRect), offscreen: offscreenHints.map(rotated),
                        overlayWindowFrames: [])
    }

    /// **アプリ本体の窓より手前の別 UIWindow**(キーウィンドウにしないアプリ内メッセージ・上部バナー等)。中身は木に載るが
    /// 窓の枠は載らないので、窓の背景がタップを受け止める帯を木から言えない(実測: 上部バナー 0,0 402x180 の下の
    /// `#btn_back` を ref で撃つと done のまま画面が戻らなかった)。Android の `overlayWindowFrames` と同じ契約で申告する。
    /// 実測(iPhone 17 Pro / iOS 27.0・XCUITest): `root.children` は窓で、**奥 → 手前の順**(本体 = 0 番、バナー・全面モーダルは
    /// 1 番)。**キーボードの窓が1枚でもあるときは何も申告しない**(見逃す側に倒す): キーボードが出ると画面いっぱいの窓が
    /// 2枚増え、その形は状態で変わる —— WebView の入力中・ソフトキーボードが画面外へ引っ込んだ状態では、目印
    /// (`BridgeAPI.keyboardWindowMarkers`)を持たない窓が残って画面いっぱいの手前の窓と数え、ref の tap が整定を待たずに
    /// 古い座標を撃った(E2E-iOS の WebView で 4/4)。申告しない回は辿り方も申告前と同じ(collect の分岐)
    static func overlayWindows(root: XCUIElementSnapshot) -> [(index: Int, frame: FTRect)] {
        guard !root.children.dropFirst().contains(where: { containsKeyboard($0, depth: 0) }) else { return [] }
        var out: [(index: Int, frame: FTRect)] = []
        for (index, window) in root.children.enumerated() where index > 0 && window.elementType == .window {
            let f = window.frame
            guard f.width > 0, f.height > 0 else { continue }
            out.append((index, FTRect(x: f.origin.x, y: f.origin.y, width: f.width, height: f.height)))
        }
        return out
    }

    /// `.keyboard` 要素の枠が画面に収まらないとき(横向きで XCUITest が 667x667 や縦の座標系のままの枠を返す。実機 SE3 / iOS 26 で
    /// 再現)は、同じ窓の `inputView` の枠に置き換える。収まる枠・隠れたキーボード(画面の下の外)はそのまま。
    /// 置き換え先も無ければ元の枠を返す(nil にすると「キーボードが出ていない」と読まれる)
    static func plausibleKeyboardFrame(_ frame: CGRect?, screen: CGRect, root: XCUIElementSnapshot) -> CGRect? {
        guard let frame, !screen.isEmpty, !isPlausibleKeyboard(frame, screen: screen) else { return frame }
        func findInputView(_ node: XCUIElementSnapshot, depth: Int) -> CGRect? {
            if node.identifier == "inputView", isPlausibleKeyboard(node.frame, screen: screen) { return node.frame }
            guard depth < 12 else { return nil }
            for child in node.children { if let hit = findInputView(child, depth: depth + 1) { return hit } }
            return nil
        }
        for window in root.children.dropFirst() {
            if let hit = findInputView(window, depth: 0) { return hit }
        }
        return frame
    }

    /// 幅が画面を超えず・左右が画面の外へはみ出さず・高さが画面より低い。縦の位置は見ない(隠れたキーボードは画面の下の外)
    private static func isPlausibleKeyboard(_ f: CGRect, screen: CGRect) -> Bool {
        f.width > 0 && f.height > 0 && f.width <= screen.width + 1 && f.minX >= screen.minX - 1
            && f.maxX <= screen.maxX + 1 && f.height < screen.height
    }

    /// 窓がキーボード(とその付属)を載せているか。深さの上限は木の暴走よけ(キーボードの窓は浅い = 実測で 6 段以内)
    private static func containsKeyboard(_ node: XCUIElementSnapshot, depth: Int) -> Bool {
        if node.elementType == .keyboard || BridgeAPI.keyboardWindowMarkers.contains(node.identifier) { return true }
        guard depth < 12 else { return false }
        return node.children.contains { containsKeyboard($0, depth: depth + 1) }
    }

    /// 「画面」の外接矩形 = root.frame に、**ディスプレイに収まる**子(各 UIWindow)の frame を union
    /// したもの。root.frame は手前の別 UIWindow の frame に縮むことがあるが、アプリ本体の窓の frame は
    /// 歪まない。**収まらない子は足さない** —— SpringBoard の木には画面外の窓が居て、素朴に union すると
    /// 画面が 1206x2622(ディスプレイの3倍)に膨らみ、画面外の要素が木に載る(`/systemui/snapshot` も同じ)。
    /// ディスプレイの寸法が取れないときは root.frame のまま
    private static func screenBounds(root: XCUIElementSnapshot) -> CGRect {
        guard let display = displaySides else { return root.frame }
        return root.children.reduce(root.frame) { acc, child in
            fits(child.frame.size, within: display) ? acc.union(child.frame) : acc
        }
    }

    /// ディスプレイの長辺・短辺(pt)。回転で縦横が入れ替わるので辺の長さだけを持つ。
    /// 採るのはプロセスで最初の1回(`static let` の初期化はスレッド安全)。XCUIScreen の
    /// スクショはアプリに触れない(`/screenshot` と同じ)。`UIImage.size` は pt
    /// **表示していない画面を撮らない**(開いた Duo の主画面 = DisplayRouting のファイル冒頭)ので測り方は DisplayRouting が持つ
    /// CoordinatePinch.nativePoint も使う(撮影を2回しない)
    static let displaySides: (long: CGFloat, short: CGFloat)? = DisplayRouting.mainScreenSides()

    /// frame は 1/scale pt 刻みの端数を持つので、ディスプレイちょうどの窓を落とさないよう 1pt 見逃す
    private static func fits(_ size: CGSize, within display: (long: CGFloat, short: CGFloat)) -> Bool {
        max(size.width, size.height) <= display.long + 1 && min(size.width, size.height) <= display.short + 1
    }

    /// タップ・ダブルタップ・長押しの直前の待ち(`settle: false` なら待たない)。理由・実測・上限の根拠は `StableBeforeTouch`。
    /// ①XCTest の待ちを上限 `stableBeforeTouchSeconds` で呼び、上限より前に知らせが来たら押す
    /// ②来なければ(知らせを出さないアプリ)、木が `stableBeforeTouchSeconds` 秒変わっていない状態まで待つ。
    /// 木の読みの失敗は「変わった」と数える(撃つのを止めない)。上限まで待ったら `stableWaitNote` に注記を残す
    /// 木を読んで整定した回だけ、その整定した木を返す(撃つ前に ref の相手が動いていないかを見る木に使い回す = `refuseIfMovedBeforeFire`)
    @discardableResult
    private func waitUntilStableBeforeTouch(_ app: XCUIApplication, skip: Bool) -> Captured? {
        stableWaitNote = nil
        stableWaitMs = nil
        guard !skip else { return nil }
        if stableBeforeTouchFresh { treeHistory = StableBeforeTouch.History() }
        let threshold = stableBeforeTouchSeconds
        let entered = Date()
        if QuiescenceWait.waitPreEventReportingIdle(app, capSeconds: threshold) { return nil }
        // 測る口: 知らせが来ずに木へ回った回だけ1行(まれ。回った後の所要は次の行が無ければ閾値+読み)
        NSLog("[fleetest] stable-before-touch: no idle notification within %.2fs — checking the tree", threshold)
        var lastCapture: Captured?
        defer { stableWaitMs = Int(Date().timeIntervalSince(entered) * 1000) }
        if !waitForStableTree(app, threshold: threshold, since: entered, label: "stable-before-touch",
                              onCapture: { lastCapture = $0 }) {
            stableWaitNote = StableBeforeTouch.capNote
            return nil
        }
        return lastCapture
    }

    /// 押す点は控えた枠から決めている(`resolvePoint`)。撃つ直前の木で相手が動いていたら撃たずに断る(届けていない = ホストが
    /// 木を撮り直して引き直す)。木は待ちが木を読んで整定した回はその木(読み直さない)、それ以外は1回読む(30〜120ms)。
    /// `settle: false`(skipSettle)では待ちと一緒に省く(利用者が待たないと決めた手 = コマンドごとの無効スイッチ)。判定は `StaleRefGuard.movedSinceSnapshot`
    private func refuseIfMovedBeforeFire(_ app: XCUIApplication, ref: Int?, settled: Captured?) throws {
        // 待ちの間に前面から外れたら、木を読まず送らずに断る(背面のアプリの読みはランナーごと落ち、座標は前面の別の画面に当たる)
        _ = try requireForegroundAppForGesture()
        guard let ref, !skipSettle, let stored = refElements[ref] else { return }
        let fresh = settled ?? (try? captureOnce(app))
        guard StaleRefGuard.movedSinceSnapshot(stored, snapshot: Array(refElements.values), in: fresh?.elements) else { return }
        NSLog("[fleetest] touch: ref [%d] is no longer where the last snapshot saw it — refused", ref)
        throw refuseStaleRef(ref, StaleRefGuard.refusalWhy(stored, in: fresh?.elements,
                                                           otherwise: "it moved after the last snapshot, before the touch was sent"))
    }

    /// 木が `threshold` 秒変わっていない状態まで 0.1 秒ごとに読む(`entered` から `StableBeforeTouch.waitCapSeconds` で打ち切る)。
    /// 打ち切ったら false。木の読みの失敗は「変わった」と数える(撃つのを止めない)。
    /// 読む前に前面かを見て、外れたら読まずに false(ホームのジェスチャーになるドラッグ・別のアプリを開く・落ちる。
    /// 前面に居ないアプリの木を読むと XCTest が Tear Down してランナーごと落ちる)。間は `Thread.sleep` でなく run loop を回す ——
    /// 寝ている間は `app.state` が更新されない(`handleHome` と同じ)
    private func waitForStableTree(_ app: XCUIApplication, threshold: Double, since entered: Date, label: String,
                                   onCapture: ((Captured) -> Void)? = nil) -> Bool {
        while true {
            if app.state != .runningForeground {
                NSLog("[fleetest] %@: the app left the foreground — stopped reading the tree", label)
                return false
            }
            if let captured = try? captureOnce(app) { onCapture?(captured) } else { treeHistory = StableBeforeTouch.History() }
            let now = Date()
            if StableBeforeTouch.isStable(treeHistory, now: now, threshold: threshold) { return true }
            if !StableBeforeTouch.shouldKeepWaiting(treeHistory, now: now, threshold: threshold,
                                                    elapsed: now.timeIntervalSince(entered)) {
                NSLog("[fleetest] %@: tree kept changing for %.0fs — went ahead", label,
                      StableBeforeTouch.waitCapSeconds)
                return false
            }
            RunLoop.current.run(until: Date(timeIntervalSinceNow: StableBeforeTouch.pollSeconds))
        }
    }

    /// `/drag` はアプリへ・`/systemui/drag` はシステム UI へ(後者は従来どおり `gestureQuiescence`。原点の SpringBoard は知らせを返す)
    private func dragQuiescence<T>(_ app: XCUIApplication, systemUI: Bool, _ body: () throws -> T) throws -> T {
        systemUI ? try gestureQuiescence(body) : try appGestureQuiescence(app, body)
    }

    /// アプリへのスワイプ・ドラッグの XCTest の待ち(DR-343)。**知らせを返すアプリは従来どおり**(`gestureQuiescence` =
    /// 前後とも XCTest の待ち・上限 `quiescenceCapSeconds`)—— 送った後の待ちが慣性を吸う前提で探索直後のタップが組まれている
    /// (待ちを飛ばすと S0080/S0060・RN の横スクロール S0090 が落ちた。PT-8)。
    /// **押す前に `stableBeforeTouchSeconds` までに知らせが来なかったときだけ**(判定はジェスチャーごと = 知らせを返すアプリでも、
    /// 前の動きが閾値を超えて続いていればその1回は木の経路になる。アニメーションを止めないアプリ。Apple マップで
    /// 前後とも毎回 6 秒の上限まで待ち、1本 約 12 秒かかっていた)、XCTest の待ちを呼ばずに木で止まりを見る:
    /// 送る前は木が閾値だけ変わらないまで、送った後は履歴を捨てて同じく閾値だけ変わらないまで(各 `waitCapSeconds` で打ち切り)。
    /// 打ち切るのは押す前の XCTest の待ちだけ(閾値で。安全なことは DR-340 の陽性対照が担う)で、送った後の XCTest の待ちは呼ばない
    /// = 上限を縮めた打ち切りの後に止まる型(上限 0.3 秒の陽性対照で約 50 秒)を踏まない。
    /// 送る前の待ちの間に前面から外れたら送らずに断る(前面に居ないアプリへ送るとランナーごと落ちる。未送信なので断ってよい)
    private func appGestureQuiescence<T>(_ app: XCUIApplication, _ body: () throws -> T) throws -> T {
        guard !skipSettle, QuiescenceWait.canReportIdle else { return try gestureQuiescence(body) }
        if stableBeforeTouchFresh { treeHistory = StableBeforeTouch.History() }
        let threshold = stableBeforeTouchSeconds
        let entered = Date()
        // nil = 聞けなかった(private API の連鎖が引けない)→ 従来の待ち。「来なかった」と読むと知らせを返すアプリでも毎回木の経路を通る
        if !Self.fakeNoIdle {
            switch QuiescenceWait.preEventIdle(app, capSeconds: threshold) {
            case nil, true?: return try gestureQuiescence(body)
            case false?: break
            }
        }
        NSLog("[fleetest] gesture: no idle notification within %.2fs — settling on the tree%@", threshold,
              Self.fakeNoIdle ? " (injected)" : "")
        if !waitForStableTree(app, threshold: threshold, since: entered, label: "gesture (before)"),
           app.state != .runningForeground {
            _ = try requireForegroundAppForGesture()
        }
        let sent = Date()
        let result = try QuiescenceWait.around(skip: false, skipByDefault: true, body)
        treeHistory = StableBeforeTouch.History()
        let afterStart = Date()
        treeSettledAfterAction = waitForStableTree(app, threshold: threshold, since: afterStart, label: "gesture (after)")
        // 測る口(この経路だけ・まれ): 前の木の待ち・操作・後の木の待ちの内訳
        NSLog("[fleetest] gesture tree path: before=%.2fs action=%.2fs after=%.2fs", sent.timeIntervalSince(entered),
              afterStart.timeIntervalSince(sent), Date().timeIntervalSince(afterStart))
        return result
    }

    /// 入力系(/type・/clear・Enter)の XCTest の待ち(DR-344)。押す前に `stableBeforeTouchSeconds` までに知らせが来なければ
    /// 前後の待ちを飛ばす(打鍵とクリアは値の読み返しが・Enter の結果はホストの整定が見る。XCTest の待ちが担っていた焦点の移動と
    /// 消去の反映は、飛ばす経路でだけ `awaitFocusOnTappedField`・`requireKeyboardFocus`・`clearFocusedInput` が見る)。知らせが来た・聞けない・前面に居ないときは
    /// 従来どおり上限だけ縮める(`capping`)。知らせを返さないアプリで入力 1 回に前 6 秒、クリア・Enter に前後 12 秒かかっていた
    func inputQuiescence<T>(skipPostEvent: Bool, _ body: () throws -> T) throws -> T {
        guard QuiescenceWait.canReportIdle, let app, app.state == .runningForeground else {
            return try QuiescenceWait.capping(skipPostEvent: skipPostEvent, body)
        }
        let threshold = stableBeforeTouchSeconds
        if !Self.fakeNoIdle {
            switch QuiescenceWait.preEventIdle(app, capSeconds: threshold) {
            case nil, true?: return try QuiescenceWait.capping(skipPostEvent: skipPostEvent, body)
            case false?: break
            }
        }
        NSLog("[fleetest] input: no idle notification within %.2fs — skipping XCTest's waits%@", threshold,
              Self.fakeNoIdle ? " (injected)" : "")
        let start = Date()
        let result = try QuiescenceWait.around(skip: false, skipByDefault: true, body)
        NSLog("[fleetest] input skip path: action=%.2fs", Date().timeIntervalSince(start))
        return result
    }

    /// タップ系の応答へ載せる注記(XCTest の待ちの上限と、木の安定待ちの上限)
    private func touchNote() -> String? {
        let notes = [QuiescenceWait.takeCapNote(), stableWaitNote].compactMap { $0 }
        stableWaitNote = nil
        return notes.isEmpty ? nil : notes.joined(separator: "; ")
    }

    /// タップ・ダブルタップ・長押しの応答(注記と、押す前の待ちの所要)
    private func touchResponse(hitAreaMiss: TapHitAreaMiss? = nil) -> BridgeHTTPServer.Response {
        .json(OKResponse(note: touchNote(), hitAreaMiss: hitAreaMiss, stableWaitMs: stableWaitMs))
    }

    private func handleTap(_ body: Data) throws -> BridgeHTTPServer.Response {
        let req = try decode(TapRequest.self, body)
        let app = try requireForegroundAppForGesture()
        if req.ref != nil, springBoardTapWouldMissNow(bundleID: sessionBundleID) {
            throw refuseLandscapeSpringBoardTap()
        }
        let point = try resolvePoint(ref: req.ref, x: req.x, y: req.y, expect: req.expect)
        _ = QuiescenceWait.takeCapNote()  // 前の操作の数え残しを捨てる(応答の注記はこの操作の分だけ)
        try refuseIfMovedBeforeFire(app, ref: req.ref, settled: waitUntilStableBeforeTouch(app, skip: skipSettle))
        // 測定用(probeStaleRef のときだけ): 整定の待ちの後 = 撃つ直前に確かめ、結果に関わらず撃つ
        let moved = req.probeStaleRef == true ? movedBeforeFire(app, ref: req.ref, point: point) : nil
        // アプリが主画面以外の画面(Duo の内側)に出ているときは XCUICoordinate が届かない(DisplayRouting)
        if let display = DisplayRouting.target(for: app) {
            try CoordinatePinch.tap(at: point, display: display, touchSeconds: Self.doubleTapTouchDuration,
                                    systemUI: sessionBundleID == "com.apple.springboard")
            return touchResponse(hitAreaMiss: moved)
        }
        // 非公開 API が無い Xcode では下の XCUICoordinate へ縮退する。
        // **セッションが SpringBoard のタップは直接合成に乗せない** —— 相手がシステム UI そのもの(inapp-boost モードの
        // SystemUIDriver が `/session springboard` で撃つアラートのボタン = iosAlertHandler・tap("許可しない"))なので、
        // 送る口の門(アラートが前面なら一律 422)に断られて押せない。下の `coordinate.tap()` は押せる
        if CoordinatePinch.isAvailable, sessionBundleID != "com.apple.springboard" {
            let orientation = synthesisOrientation()
            // 測る口: 座標で撃つ回だけ1行(合成へ渡す点・向き・本来の向きへ回した点・画面の辺・アプリの枠・相手)。
            // 座標タップが効かない回の切り分けに使う(iPad の activate 直後のタッチの飲み込みは、この行が当たった回と同じ値だったことで分かった)
            if req.ref == nil {
                let sides = BridgeRouter.displaySides.map { "\(Int($0.short))x\(Int($0.long))" } ?? "nil"
                NSLog("[fleetest] coordTap point=(%.1f,%.1f) orientation=%d native=%@ sides=%@ appFrame=%@ device=%d session=%@",
                      point.x, point.y, orientation.rawValue,
                      NSCoder.string(for: CoordinatePinch.nativePoint(point, interface: orientation)),
                      sides, NSCoder.string(for: app.frame), XCUIDevice.shared.orientation.rawValue,
                      sessionBundleID ?? "nil")
            }
            try CoordinatePinch.tapOnMainScreen(
                at: point, touchSeconds: Self.tapTouchDuration,
                orientation: orientation)
            return touchResponse(hitAreaMiss: moved)
        }
        // 縮退経路の計測: `tap()` は「イベント合成」と「暗黙の quiescence 待ち」の両方を含む1呼び出しで、
        // ホスト側の actionMs からは分解できない。quiescence 側だけ swizzle 経由で数え、
        // 残り(synth)を引き算で出す(QuiescenceWait.quiescenceMs の但し書きも読むこと)
        QuiescenceWait.resetTiming()
        let start = DispatchTime.now()
        try QuiescenceWait.around(skip: skipSettle, skipByDefault: true) {
            ResponseMeasurement.noteInjection()
            coordinate(app, point).tap()
        }
        let totalMs = Double(DispatchTime.now().uptimeNanoseconds - start.uptimeNanoseconds) / 1e6
        // 閾値超えは**ゲートに関係なく**残す。FT_BRIDGE_TIMING はランナー起動時にしか効かず
        // (稼働中ランナーを再利用すると届かない)、そのとき 0 行を「待ちが無かった」と
        // 誤読する事故が起きる。異常に遅い tap だけは必ず記録が残るようにしておく
        if Self.timingEnabled || totalMs >= Self.timingAlwaysLogMs {
            NSLog("[fleetest] tapTiming total=%.0f quiesce=%.0f synth=%.0f", totalMs,
                  QuiescenceWait.quiescenceMs, totalMs - QuiescenceWait.quiescenceMs)
        }
        return touchResponse(hitAreaMiss: moved)
    }

    /// typeText("\n") は XCUITest 内部で Return キー相当に落ちる(ソフトキーボードの改行/送信
    /// アクションを駆動する唯一の経路。fleetest はキーボード要素を snapshot から除外しているため
    /// 実ソフトキー tap はできない)。
    ///
    /// inapp-boost モード(ios-inapp-boost)では in-app 側が合成タッチでタップ・入力してフォーカスを立てているため、
    /// 焦点の有無を確かめてから **app 全体へ** typeText する(/type の末尾改行と同じ形)。
    /// 焦点の要素へ向けた typeText は、確かめた後に焦点が動く・背面化すると要素スコープの XCUI 呼び出しが
    /// 失敗してランナーを落とし得る(確かめてから撃つまでの窓)。キーボードの入力先は最前のレスポンダなので app で届く。
    /// **焦点が無ければ 422 で断る**(/type・/clear の `requireKeyboardFocus` と同じ)—— 焦点が無いまま
    /// `app.typeText` を撃つと XCTest が "Neither element nor any descendant has keyboard focus" で失敗し、
    /// ランナーごと落ちるか(Tear Down)、continueAfterFailure で 200 = 何も起きていないのに成功を返す。
    /// in-app は 409・Android は no-input-focus で同じ状況を断る(409 は requireApp() 専用なので 422)
    private func handlePressEnter() throws -> BridgeHTTPServer.Response {
        let app = try requireForegroundAppForInput()
        let focused = app.descendants(matching: .any)
            .matching(NSPredicate(format: "hasKeyboardFocus == true")).firstMatch
        guard focused.exists else {
            throw BridgeError(422, "nothing has keyboard focus, so Enter has nowhere to go."
                + " Tap the input field first (or type into it), then press Enter")
        }
        _ = QuiescenceWait.takeCapNote()
        try inputQuiescence(skipPostEvent: false) {   // 上限は handleType と同じ理由
            ResponseMeasurement.noteInjection()
            try Self.requireSent("Enter") { app.typeText("\n") }
        }
        return .json(OKResponse(note: QuiescenceWait.takeCapNote()))
    }

    /// 直接合成(CoordinatePinch)へ渡す**インターフェースの**向き。座標はアプリの木の座標なので、record の向きは
    /// アプリの UI の向きと一致させる。**デバイスの向きとは左右が逆**(`UIDeviceOrientation.landscapeLeft` =
    /// `UIInterfaceOrientation.landscapeRight`)—— /rotate はデバイスを `.landscapeLeft` に回すので、
    /// 横向きで `.landscapeLeft` を渡すと全 SUT で tap が外れた(実測)。XCUIApplication の非公開
    /// `interfaceOrientation`(WebDriverAgent と同じ)を読み、読めなければ窓の縦横とデバイスの向きから決める
    private func synthesisOrientation() -> UIInterfaceOrientation {
        // 前面に居ないアプリの非公開の値を読まない(appOrientation と同じ理由 = 落ちたアプリへの問い合わせは XCTest を Tear Down させる)
        if let app, app.state == .runningForeground, (app as NSObject).responds(to: Selector(("interfaceOrientation"))),
           let raw = (app as NSObject).value(forKey: "interfaceOrientation") as? Int,
           let orientation = UIInterfaceOrientation(rawValue: raw), orientation != .unknown {
            return orientation
        }
        guard appOrientation() == .landscape else { return .portrait }
        // 読み(== 比較)で、回転の書き込みではない。走査(RunnerQuiescenceCapCoverageTests)の
        // `orientation *=` に当てないよう局所変数に受ける
        let deviceOrientation = XCUIDevice.shared.orientation
        return deviceOrientation == .landscapeRight ? .landscapeLeft : .landscapeRight
    }

    /// アプリの窓の縦横から読む向き(デバイスの向きではない。handleRotate のコメント参照)。
    /// **`snapshot()` ではなく `frame` を読む** —— 回転中の snapshot は高コストで失敗もし、
    /// nil が返り続けると「回っていない」と誤判定して 3 秒待ち切る(2026-08-10 実測)。
    /// セッションが無いときは窓で判定できないのでデバイスの向きに落ちる
    /// (その場合だけは縦専用アプリを見抜けないが、/rotate をセッション無しで撃つ経路は無い)
    /// **前面に居ないアプリの窓は読まない**(落ちた・背面のアプリの `frame` は XCTest を Tear Down させ、
    /// ランナーごとブリッジが消える。待ちの途中でアプリが消える形もここで止める)
    private func appOrientation() -> FTOrientation? {
        guard let app else { return XCUIDevice.shared.orientation.ftOrientation }
        guard app.state == .runningForeground else { return nil }
        let frame = app.frame
        guard frame.width > 0, frame.height > 0 else { return nil }
        return frame.width > frame.height ? .landscape : .portrait
    }

    /// **iOS ではキーボードを閉じられない**(docs/design/ に不採用の記録)。Esc は不発で、
    /// app.keyboards は別プロセス扱いでタイムアウトする(handleType のコメント参照)。
    /// **嘘の成功を返さない**ため 501 を返す
    private func handleHideKeyboard() throws -> BridgeHTTPServer.Response {
        .error("hideKeyboard is Android-only; on iOS use pressEnter to dismiss the keyboard",
               status: 501)
    }

    /// ジェスチャの XCTest の待ち: `X-FT-Settle: 0` なら飛ばし、それ以外は上限を `quiescenceCapSeconds` に縮める(/swipe と同じ)。
    /// **素の body() を呼ばない** —— 縮めないと知らせを返さないアプリ(Apple マップ)で XCTest 既定の 60s 止まり、
    /// ホストは応答なしとしてランナーを起動し直した(実測: シートを広げる /drag の後の "Wait for … to idle" が 60s)
    func gestureQuiescence<T>(_ body: () throws -> T) rethrows -> T {
        try QuiescenceWait.around(skip: skipSettle, body)
    }

    private func handleSwipe(_ body: Data) throws -> BridgeHTTPServer.Response {
        let req = try decode(SwipeRequest.self, body)
        let app = try requireForegroundAppForGesture()
        // 所要が長くなりうるのは velocity 指定時だけ(未指定は XCTest の既定速度)。距離は path の
        // 2点間、無ければ画面の長辺(既定の swipe は画面の外へ出ない = 上から見積もる)。
        // **`app.frame` を使わない** —— XCUI の問い合わせになり、scrollToEdge の毎回に往復が1回増える
        if let rawVelocity = req.velocity {
            guard rawVelocity.isFinite, rawVelocity > 0 else {
                throw BridgeError(400, "velocity must be positive and finite (got \(rawVelocity))")
            }
            let distance: Double
            if let path = req.path {
                distance = hypot(path.toX - path.fromX, path.toY - path.fromY)
            } else {
                let screen = UIScreen.main.bounds.size
                distance = Double(max(screen.width, screen.height))
            }
            if let violation = BridgeAPI.gestureDurationViolation("swipe",
                                                                   seconds: BridgeRouter.gestureMinSeconds + distance / rawVelocity,
                                                                   cap: BridgeAPI.gestureSecondsCeiling) {
                throw BridgeError(400, violation)
            }
        }
        // velocity(points/sec)はホストが用途に応じて送る(scrollToEdge だけ。契約は
        // FTCore/BridgeDTO の FTSwipeIntent)。**`?? .default` で4分岐に畳まないこと**:
        // XCUIGestureVelocityDefault の実体は -10 というセンチネル値で、実速度は XCTest 内部が
        // 解決する。`swipeUp(velocity: .default)` が `swipeUp()` と同一である保証は公開されておらず、
        // 未指定側(search / DSL の swipe = スイート内の大半)の挙動を確認なしに変えることになる
        let velocity = req.velocity.map { XCUIGestureVelocity($0) }
        // 主画面以外の画面(DisplayRouting)は XCUICoordinate が届かないので合成で送る
        if let display = DisplayRouting.target(for: app) {
            try swipeOnDisplay(req.direction, path: req.path, velocity: req.velocity, display: display, systemUI: false)
            return .json(OKResponse())
        }
        // **スクロール領域を指定された場合は座標ドラッグ**(swipeUp() 系は始点を選べない)。
        // 同じ velocity なら両者の物理は一致する(2026-08-02 実測: 984.3pt 対 985.3pt)。
        // 速度未指定のときは既定速度を模倣せず**素の press-drag** にする —— 指定領域を
        // 動かすことが目的で、未指定側(全画面)の挙動を変えるものではない
        if let path = req.path {
            try pressDrag(app, from: CGPoint(x: path.fromX, y: path.fromY),
                      to: CGPoint(x: path.toX, y: path.toY), velocity: velocity)
            return .json(OKResponse())
        }
        // 横向きだけ `swipeUp()` 系が不発(2026-08-31・実機 iPhone 13 landscape 844x390 実測:
        // 8方向 switch のどれも画面を動かさない。縦向きは同じ switch のままでよい)。
        // path 指定と同じ press-drag へ落とし、始点・終点は landscapeDefaultSwipe が決める
        if let (from, to) = Self.landscapeDefaultSwipe(req.direction, frame: app.frame) {
            try pressDrag(app, from: from, to: to, velocity: velocity)
            return .json(OKResponse())
        }
        try appGestureQuiescence(app) {
            ResponseMeasurement.noteInjection()
            switch (req.direction, velocity) {
            case (.up, nil): app.swipeUp()
            case (.down, nil): app.swipeDown()
            case (.left, nil): app.swipeLeft()
            case (.right, nil): app.swipeRight()
            case (.up, let v?): app.swipeUp(velocity: v)
            case (.down, let v?): app.swipeDown(velocity: v)
            case (.left, let v?): app.swipeLeft(velocity: v)
            case (.right, let v?): app.swipeRight(velocity: v)
            }
        }
        return .json(OKResponse())
    }

    /// path 指定 swipe と横向き既定 swipe が共有する press-drag(velocity nil = 素の
    /// `press(forDuration:thenDragTo:)`。既定速度を模倣しない理由は handleSwipe のコメント)
    private func pressDrag(_ app: XCUIApplication, from: CGPoint, to: CGPoint,
                           velocity: XCUIGestureVelocity?) throws {
        let fromCoordinate = coordinate(app, from)
        let toCoordinate = coordinate(app, to)
        try appGestureQuiescence(app) {
            ResponseMeasurement.noteInjection()
            if let velocity {
                fromCoordinate.press(forDuration: BridgeRouter.gestureMinSeconds, thenDragTo: toCoordinate,
                                      withVelocity: velocity, thenHoldForDuration: 0)
            } else {
                fromCoordinate.press(forDuration: BridgeRouter.gestureMinSeconds, thenDragTo: toCoordinate)
            }
        }
    }

    /// 横向き(landscape)専用の既定 swipe の始点・終点。**frame ローカル座標**を返す
    /// (`coordinate(_:_:)` が app frame 原点からのオフセットとして加算するため minX/minY は足さない)。
    /// 縦向きは対象外で nil を返し `swipeUp()` 系のまま —— 全画面を暗黙に座標化する案は
    /// 2度撤回済み(PT-3.19)。
    /// マージンは `BridgeAPI.defaultSwipeMarginRatio`(0.25)だが、**下端からは
    /// `BridgeAPI.bottomChromeClearance` を必ず空ける** —— 比だけだと窓の低い横向きで
    /// 始点がタブバーの内側に落ち、1pt も動かない(定数の doc に実測)。
    /// ランナーは木を持たないので保証できるのは標準的なバーを外すところまでで、
    /// **それより高いバーに乗れば動かない**——そのときは host 側の
    /// 「何も動いていない」判定がそのまま報告する
    private static func landscapeDefaultSwipe(_ direction: FTSwipeDirection, frame: CGRect)
        -> (CGPoint, CGPoint)? {
        guard frame.width > frame.height else { return nil }
        return defaultSwipePoints(direction, size: frame.size)
    }

    private static func defaultSwipePoints(_ direction: FTSwipeDirection, size frame: CGSize) -> (CGPoint, CGPoint) {
        let margin = BridgeAPI.defaultSwipeMarginRatio
        let midX = frame.width / 2
        let midY = frame.height / 2
        switch direction {
        case .up:
            // 床が終点より上へ来る(窓がクリアランス+スパンより低い)ときは比のまま ——
            // 始点と終点が入れ替わって逆向きに振るほうが害が大きい
            let end = frame.height * margin
            let ratioStart = frame.height * (1 - margin)
            let cleared = frame.height - BridgeAPI.bottomChromeClearance
            return (CGPoint(x: midX, y: cleared > end ? min(ratioStart, cleared) : ratioStart),
                    CGPoint(x: midX, y: end))
        case .down:
            return (CGPoint(x: midX, y: frame.height * margin),
                    CGPoint(x: midX, y: frame.height * (1 - margin)))
        case .left:
            return (CGPoint(x: frame.width * (1 - margin), y: midY),
                    CGPoint(x: frame.width * margin, y: midY))
        case .right:
            return (CGPoint(x: frame.width * margin, y: midY),
                    CGPoint(x: frame.width * (1 - margin), y: midY))
        }
    }

    private func swipeOnDisplay(_ direction: FTSwipeDirection, path: FTSwipePath?, velocity: Double?,
                                display: DisplayRouting.Target, systemUI: Bool) throws {
        let (from, to) = path.map { (CGPoint(x: $0.fromX, y: $0.fromY), CGPoint(x: $0.toX, y: $0.toY)) }
            ?? Self.defaultSwipePoints(direction, size: display.interfaceSize)
        let move = velocity.map { Double(hypot(to.x - from.x, to.y - from.y)) / $0 } ?? BridgeRouter.gestureMinSeconds
        try strokeOnDisplay(from: from, to: to, move: max(move, BridgeRouter.gestureMinSeconds), hold: 0,
                            name: "fleetest swipe", display: display, systemUI: systemUI)
    }

    /// 主画面以外の画面への1本指の引き(押す → `move` 秒で動かす → `hold` 秒留めて離す)
    private func strokeOnDisplay(from: CGPoint, to: CGPoint, move: TimeInterval, hold: TimeInterval, name: String,
                                 display: DisplayRouting.Target, systemUI: Bool) throws {
        let press = BridgeRouter.gestureMinSeconds
        var finger: [(point: CGPoint, offset: TimeInterval)] = [(from, 0), (from, press), (to, press + move)]
        if hold > 0 { finger.append((to, press + move + hold)) }
        try CoordinatePinch.synthesize(fingers: [finger], name: name, orientation: .portrait,
                                       display: display, systemUI: systemUI)
    }

    /// 2点間ドラッグ(座標は tap と同じポイント座標)。press=静止時間で長押し→ドラッグを再現し、
    /// velocity=距離÷移動時間で「ゆっくりドラッグ(慣性なし)〜フリック」を再現する
    private func handleDrag(_ body: Data) throws -> BridgeHTTPServer.Response {
        let req = try decode(DragRequest.self, body)
        return try performDrag(req, in: try requireForegroundAppForGesture(), systemUI: false)
    }

    /// ドラッグの実体。**`/systemui/drag` と共有する**(原点にするアプリだけが違う)
    private func performDrag(_ req: DragRequest, in app: XCUIApplication, systemUI: Bool) throws
        -> BridgeHTTPServer.Response {
        guard req.fromX.isFinite, req.fromY.isFinite, req.toX.isFinite, req.toY.isFinite else {
            throw BridgeError(400, "drag coordinates must be finite (got fromX=\(req.fromX)"
                + " fromY=\(req.fromY) toX=\(req.toX) toY=\(req.toY))")
        }
        let from = coordinate(app, CGPoint(x: req.fromX, y: req.fromY))
        let to = coordinate(app, CGPoint(x: req.toX, y: req.toY))
        let press = max(req.press ?? BridgeRouter.gestureMinSeconds, BridgeRouter.gestureMinSeconds)
        if let violation = BridgeAPI.gestureDurationViolation("drag", seconds: press,
                                                               cap: BridgeAPI.gestureSecondsCeiling) {
            throw BridgeError(400, violation)
        }
        // **経路があれば点と時刻のとおりに合成する**(慣性を残さずに終える形 = `RestingDrag`。XCUICoordinate の
        // press(…thenDragTo:withVelocity:) は一定の速さしか撃てない)。合成の API が無ければ下の一定の速さへ縮退する。
        // **合成は XCTest の前後の待ちを呼ばない**(XCUICoordinate の操作の中で呼ばれる待ち)ので、`dragQuiescence` の中で
        // `QuiescenceWait.waitPreEvent` を前後に明示的に呼ぶ(探索の直後のタップが送った後の待ちを前提にしている = PT-8)。
        // 木で見る経路・settle: false では `around` が skipping を立てるので、XCUICoordinate と同じく待たない。
        // 注入の記録は `CoordinatePinch.send` が数える(ここで数えると二重)
        if let path = req.path, CoordinatePinch.isAvailable {
            if let violation = DragRequest.pathViolation(path, press: press) { throw BridgeError(400, violation) }
            let start = CGPoint(x: req.fromX, y: req.fromY)
            let finger = [(point: start, offset: TimeInterval(0))]
                + path.map { (point: CGPoint(x: $0.x, y: $0.y), offset: press + $0.t) }
            // 主画面以外の画面は下の一定の速さの合成と同じく待たずに送る(向きは DisplayRouting が回す)
            if let display = DisplayRouting.target(for: app) {
                try CoordinatePinch.synthesize(fingers: [finger], name: "fleetest drag", orientation: .portrait,
                                               display: display, systemUI: systemUI)
                return .json(OKResponse())
            }
            // ホーム画面(systemUI)は縦だけ。アプリの向きはセッションのアプリから読む(前面に居なければ読まない = synthesisOrientation)
            let orientation = systemUI ? UIInterfaceOrientation.portrait : synthesisOrientation()
            try dragQuiescence(app, systemUI: systemUI) {
                QuiescenceWait.waitPreEvent(app)
                try CoordinatePinch.synthesize(fingers: [finger], name: "fleetest drag", orientation: orientation,
                                               display: nil, systemUI: systemUI)
                QuiescenceWait.waitPreEvent(app)
            }
            return .json(OKResponse())
        }
        // 主画面以外の画面(DisplayRouting)は合成イベントで送る。移動の所要は指定どおり(無ければ床)
        if let display = DisplayRouting.target(for: app) {
            let move = max(req.duration ?? BridgeRouter.gestureMinSeconds, BridgeRouter.gestureMinSeconds)
            if let violation = BridgeAPI.gestureDurationViolation("drag", seconds: press + move,
                                                                   cap: BridgeAPI.gestureSecondsCeiling) {
                throw BridgeError(400, violation)
            }
            let start = CGPoint(x: req.fromX, y: req.fromY), end = CGPoint(x: req.toX, y: req.toY)
            try CoordinatePinch.synthesize(
                fingers: [[(point: start, offset: 0), (point: start, offset: press), (point: end, offset: press + move)]],
                name: "fleetest drag", orientation: .portrait, display: display, systemUI: systemUI)
            return .json(OKResponse())
        }
        guard let requestedDuration = req.duration else {
            try dragQuiescence(app, systemUI: systemUI) {
                ResponseMeasurement.noteInjection()
                from.press(forDuration: press, thenDragTo: to)
            }
            return .json(OKResponse())
        }
        let distance = hypot(req.toX - req.fromX, req.toY - req.fromY)
        let duration = max(requestedDuration, BridgeRouter.gestureMinSeconds)
        // velocity の単位は pt/秒。極端値はクランプ(0除算・非現実的な速度の防止)
        let velocity = max(10.0, min(distance / duration, 5000.0))
        // クランプ後の velocity で実際の所要を見積もる(requestedDuration は上限クランプが無いため、
        // これを検査しないと distance が大きいときに velocity 5000 クランプ越しでも長時間になる)
        if let violation = BridgeAPI.gestureDurationViolation("drag", seconds: press + distance / velocity,
                                                               cap: BridgeAPI.gestureSecondsCeiling) {
            throw BridgeError(400, violation)
        }
        // **thenHoldForDuration に正の値を渡しても慣性は消えない**(2026-08-02 実測。
        // 指を保持するだけでイベントが出ず velocity 計算が更新されない)。0 のままにすること
        try dragQuiescence(app, systemUI: systemUI) {
            ResponseMeasurement.noteInjection()
            from.press(forDuration: press, thenDragTo: to,
                       withVelocity: XCUIGestureVelocity(velocity), thenHoldForDuration: 0)
        }
        return .json(OKResponse())
    }

    /// ダブルタップ(座標は tap と同じポイント座標)。**2回の /tap に分けない** ——
    /// ホストとの往復が入ると OS のダブルタップ判定時間を超えて単タップ2回になる。
    ///
    /// **`XCUICoordinate.doubleTap()` は React Native では拾われない**(実測 2026-09-24: XCTest は
    /// 1つのタッチに tapCount=2 を付けて送るだけで、RN の PanResponder はこれを**単タップ**としか
    /// 数えない)。座標ジェスチャの非公開 API があるときは**2本の独立したタッチ**として送る
    /// (`doubleTapTouchDuration` / `doubleTapSecondTouchDelay`。RN・Flutter はこの形を拾う。
    /// **Compose Multiplatform(iOS)はどちらの形も拾わない** —— XCTest 合成タッチはダブルタップとして
    /// 一度も登録されない)。**API が無いときは** `XCUICoordinate.doubleTap()` へ縮退する
    private func handleDoubleTap(_ body: Data) throws -> BridgeHTTPServer.Response {
        let req = try decode(TapRequest.self, body)
        let app = try requireForegroundAppForGesture()
        let point = try resolvePoint(ref: req.ref, x: req.x, y: req.y, expect: req.expect)
        _ = QuiescenceWait.takeCapNote()  // 前の操作の数え残しを捨てる(応答の注記はこの操作の分だけ)
        try refuseIfMovedBeforeFire(app, ref: req.ref, settled: waitUntilStableBeforeTouch(app, skip: skipSettle))
        // 主画面以外の画面(DisplayRouting)は API が無ければ縮退先も無い(XCUICoordinate は届かない)ので、
        // synthesize の 422 をそのまま返す
        let display = DisplayRouting.target(for: app)
        if CoordinatePinch.isAvailable || display != nil {
            CoordinatePinch.waitForSeparateTapRun()
            if display == nil, isOnWebPage(CGRect(origin: point, size: .zero), app: app) {
                // WebKit は 2ms に詰まった2本を click 1回にする(二度の click を数えるページが動かない)。休みを保って送る
                let touch = Self.tapTouchDuration, second = touch + Self.webDoubleTapGap
                try CoordinatePinch.synthesizeKeepingIdleGaps(
                    fingers: [[(point: point, offset: 0), (point: point, offset: touch)],
                              [(point: point, offset: second), (point: point, offset: second + touch)]],
                    name: "fleetest doubletap", orientation: synthesisOrientation(), display: nil)
                return touchResponse()
            }
            try CoordinatePinch.synthesize(
                fingers: [
                    [(point: point, offset: 0), (point: point, offset: Self.doubleTapTouchDuration)],
                    [(point: point, offset: Self.doubleTapSecondTouchDelay),
                     (point: point, offset: Self.doubleTapSecondTouchDelay + Self.doubleTapTouchDuration)],
                ],
                name: "fleetest doubletap",
                orientation: synthesisOrientation(), display: display, systemUI: false)
            return touchResponse()
        }
        try QuiescenceWait.around(skip: skipSettle, skipByDefault: true) {
            ResponseMeasurement.noteInjection()
            coordinate(app, point).doubleTap()
        }
        return touchResponse()
    }

    /// 各タッチの接触時間[秒]。実測 2026-09-24 でこの長さのときだけ RN の PanResponder が拾った
    private static let doubleTapTouchDuration: TimeInterval = 0.08

    /// 単純タップの接触時間[秒]。**0.01s に縮めない** —— ボタンの押下と遷移は4 SUT とも拾うが、実機の SwiftUI の
    /// Toggle(UISwitch)を反転させない回がある(E2E-iOS の画像で要素を探す.S0010 を各6回: 0.01s で SE3 4/6・iPhone 13 5/6 が赤、
    /// 0.05s で両機 6/6 緑)。合成だけの往復は SE3 で 0.05s→295ms・0.01s→244ms(縮退先の `XCUICoordinate.tap()` は 415ms)
    private static let tapTouchDuration: TimeInterval = 0.05
    /// 1本目が触れてから2本目が触れるまでの間隔[秒](= OS のダブルタップ判定窓の内側。
    /// 1本目は `doubleTapTouchDuration` で離れる。ただし指が1本も触れていない休みは再生で詰められ、
    /// アプリには2本目が1本目の離れた直後に届く = iOS 27.3 で観測。
    /// `handleGesture` は休みごとに分けて送る)
    private static let doubleTapSecondTouchDelay: TimeInterval = 0.25
    /// Web の上の二度押しで、1本目を離してから2本目が触れるまでの休み[秒]。送信の往復のぶん延びるので短く置く
    /// (iOS 27.3 で休み 0.01〜0.25 のどれも click 2回 = 二度押しになった)
    private static let webDoubleTapGap: TimeInterval = 0.05

    /// gesture / pinch が共有する指の検査(本数・点数・時刻の単調性・全体の秒数)。上限は
    /// `BridgeAPI.gestureMaxFingers` / `.gestureMaxPointsPerFinger`(BridgeDTO.swift はこのターゲットの
    /// 入力集合。ホストと MCP の門(`FTCore.TouchGesture.validate`)と同じ値で、ここは古いホスト・
    /// 直叩きから testmanagerd を守る**最後の砦**)
    private func validateFingers(_ fingers: [GestureFinger], what: String) throws {
        guard !fingers.isEmpty, fingers.count <= BridgeAPI.gestureMaxFingers else {
            throw BridgeError(400, "a gesture needs 1 to \(BridgeAPI.gestureMaxFingers) fingers"
                + " (got \(fingers.count))")
        }
        for (index, finger) in fingers.enumerated() {
            guard finger.points.count >= 2, finger.points.count <= BridgeAPI.gestureMaxPointsPerFinger else {
                throw BridgeError(400, "finger \(index + 1) needs 2 to \(BridgeAPI.gestureMaxPointsPerFinger)"
                    + " points (got \(finger.points.count))")
            }
            var previousTime = -Double.infinity
            for point in finger.points {
                guard point.x.isFinite, point.y.isFinite, point.t.isFinite,
                      point.t >= 0, point.t >= previousTime else {
                    throw BridgeError(400, "finger \(index + 1) has a point with non-finite"
                        + " coordinates, or a time that goes backwards")
                }
                previousTime = point.t
            }
        }
        let total = fingers.compactMap { $0.points.last?.t }.max() ?? 0
        if let violation = BridgeAPI.gestureDurationViolation(what, seconds: total,
                                                               cap: BridgeAPI.gestureSecondsCeiling) {
            throw BridgeError(400, violation)
        }
    }

    /// 2本指のピンチ。**指の置き方はホストが決める**(`FTCore.PinchGesture`。1つの規則を OS ごとに
    /// 持つのは `BridgeDTO.PinchRequest.fingers` のドキュメント参照)—— ここは指を組まず、座標ジェスチャの
    /// 非公開 API(`CoordinatePinch`)があればそれをそのまま再生するだけ。**API が無いときだけ**
    /// `XCUIElement.pinch(withScale:velocity:)` へ縮退する(XCUICoordinate は単点のみで座標指定の
    /// 多点ジェスチャを持たないため要素単位になる)。identifier で対象を引き、見つからなければ
    /// アプリ全体をピンチして注記を返す。
    ///
    /// velocity(scale/秒)は**符号が scale と食い違うと XCTest が例外を投げる**ので、要素ピンチの
    /// 経路だけ scale と所要時間から導出する。
    private func handlePinch(_ body: Data) throws -> BridgeHTTPServer.Response {
        let req = try decode(PinchRequest.self, body)
        let app = try requireForegroundAppForGesture()
        guard req.scale > 0, req.scale != 1, req.scale.isFinite else {
            throw BridgeError(400, "scale must be positive, finite and not 1 (got \(req.scale))")
        }
        let duration = max(req.durationSeconds ?? BridgeRouter.pinchDefaultSeconds, BridgeRouter.gestureMinSeconds)
        // requestedDuration 自体は下限クランプしか無い(座標ジェスチャへそのまま渡る)ので、
        // ここで先に断る
        if let violation = BridgeAPI.gestureDurationViolation("pinch", seconds: duration,
                                                               cap: BridgeAPI.gestureSecondsCeiling) {
            throw BridgeError(400, violation)
        }
        // **ホストが組んだ指の経路があり、座標ジェスチャの API が使えるならそちらを再生する**。
        // identifier は要素ピンチ(下)だけが読む——ここでは対象を選ばない
        if let fingers = req.fingers, CoordinatePinch.isAvailable {
            try validateFingers(fingers, what: "pinch")
            try CoordinatePinch.synthesize(
                fingers: fingers.map { finger in
                    finger.points.map { (point: CGPoint(x: $0.x, y: $0.y), offset: $0.t) }
                },
                name: "fleetest pinch",
                orientation: synthesisOrientation(),
                display: DisplayRouting.target(for: app), systemUI: false)
            return .json(OKResponse())
        }
        var target: XCUIElement = app
        var note: String?
        if let identifier = req.identifier {
            let matched = app.descendants(matching: .any)
                .matching(NSPredicate(format: "identifier == %@", identifier)).firstMatch
            if matched.exists {
                target = matched
            } else {
                note = "identifier [\(identifier)] not found; pinched the whole app instead"
            }
        }
        if req.fingers != nil {
            // **縮退したことは必ず言う**(黙ると「縮小したのにパンした」の理由が読めない)
            note = [note, "no coordinate pinch in this Xcode (XCPointerEventPath is gone), so the"
                + " fingers came from the element's frame — a zoom out can be taken by whatever"
                + " sits on its edge"].compactMap { $0 }.joined(separator: " / ")
        }
        // 拡大は正・縮小は負の velocity。極端値は避ける(0.1〜10 scale/秒)
        let magnitude = min(max(abs(req.scale - 1) / duration, 0.1), 10)
        // `magnitude` の下限クランプ(0.1)が実際の所要を `duration` から引き離す(scale が
        // 大きいほど `abs(scale-1)/magnitude` が伸びる)ので、渡す velocity から逆算した
        // 見積もりで検査する
        if let violation = BridgeAPI.gestureDurationViolation("pinch", seconds: abs(req.scale - 1) / magnitude,
                                                               cap: BridgeAPI.gestureSecondsCeiling) {
            throw BridgeError(400, violation)
        }
        gestureQuiescence {
            ResponseMeasurement.noteInjection()
            target.pinch(withScale: CGFloat(req.scale),
                         velocity: req.scale > 1 ? magnitude : -magnitude)
        }
        return .json(OKResponse(note: note))
    }

    /// 指ごとの時刻つき経路をまとめて1本のタッチ列として再生する(DSL `gesture` / MCP `ft_gesture`)。
    /// 座標は他の座標系コマンドと同じ画面座標(pt。snapshot の screen と同じ系)。
    ///
    /// **ホストは `FTCore.TouchGesture.validate` を通した形だけを送る**が、ここでも同じ規則で
    /// 検査する(`validateFingers`。/pinch の座標ピンチ経路と共有)。**フォールバック無し** ——
    /// `/pinch` は要素ピンチへ縮退できるが、多点の時刻つき経路には公開 API の代替が無いので、
    /// 座標ピンチが無い Xcode では 422 を返すだけ
    private func handleGesture(_ body: Data) throws -> BridgeHTTPServer.Response {
        let req = try decode(GestureRequest.self, body)
        // 前面確認と送り先の画面の判定だけ(座標は CoordinatePinch が直接送る。/pinch の
        // 座標ピンチ経路と同じ —— coordinate(app, point) を経由しない)
        let app = try requireForegroundAppForGesture()
        try validateFingers(req.fingers, what: "gesture")
        // **501 にしない** —— ホストは 501 を「このブリッジでは無理」と読んで typeDriver へ回すが、
        // XCUITest ランナー自身が回送先なので自分に戻る(501 は hideKeyboard の1箇所だけ)
        guard CoordinatePinch.isAvailable else {
            throw BridgeError(422, "this Xcode has no coordinate gesture support (XCPointerEventPath /"
                + " XCSynthesizedEventRecord are gone), so a multi-finger timed gesture cannot be sent."
                + " There is no fallback for this route on the XCUITest runner")
        }
        try CoordinatePinch.synthesizeKeepingIdleGaps(
            fingers: req.fingers.map { finger in
                finger.points.map { (point: CGPoint(x: $0.x, y: $0.y), offset: $0.t) }
            },
            name: "fleetest gesture",
            orientation: synthesisOrientation(),
            display: DisplayRouting.target(for: app))
        return .json(OKResponse())
    }

    /// POST /rotate. See InAppBridge.handleRotate for why this polls (XCUIDevice's readback is
    /// immediate per PoC, but the shared budget/behavior stays symmetric across both iOS bridges).
    /// **No requireApp()**: rotation is device-level, not app-session-scoped (same as handleAppState).
    /// **セッションのアプリが前面にいないときは窓を読まず、端末の向きだけを変えて `unconfirmed` を返す**
    /// (判定はアプリの窓を読むので、落ちた・背面のアプリで読むとランナーごと消える
    /// = 2026-09-19 負荷テスト: クラッシュ後の ft_rotate でブリッジが消え、以後 881 回「no running bridge」)
    /// 折りたたみ機のヒンジ角を送る(セッション不要・端末の状態)。送れたことだけを返す ——
    /// 画面が切り替わったかはホストの FoldControl が devicectl で確かめる(ランナーは表示中の画面を知らない)
    private func handleHinge(_ body: Data) throws -> BridgeHTTPServer.Response {
        let req = try decode(HingeRequest.self, body)
        guard HingeRequest.degreesRange.contains(req.degrees) else {
            throw BridgeError(400, "degrees must be between 0 (folded) and 180 (unfolded), got \(req.degrees)")
        }
        try VirtualHID.sendHinge(degrees: req.degrees)
        // 開閉で表示中の画面が替わる(ホストの次の報告まで、ホーム画面の判定はアイコンに戻る = DisplayRouting)
        DisplayRouting.forgetReportedDisplay()
        return .json(OKResponse())
    }

    /// POST /device-orientation: アプリが前面に無い台(home / terminate の後)の向きを戻す口。
    /// アプリのセッションも前面も見ない・アプリの UI の向きは約束しない(`/rotate` と違う)。整定は XCUIDevice の読み返し。
    private func handleDeviceOrientation(_ body: Data) throws -> BridgeHTTPServer.Response {
        let req = try decode(RotateRequest.self, body)
        return try settleDeviceOrientation(req, unconfirmed: nil)
    }

    /// 端末の向きだけを変えて XCUIDevice の読み返しで整定を待つ(アプリの窓は読まない)。`unconfirmed` は応答へそのまま載せる
    private func settleDeviceOrientation(_ req: RotateRequest, unconfirmed: String?) throws -> BridgeHTTPServer.Response {
        let target: UIDeviceOrientation
        switch req.orientation {
        case .portrait: target = .portrait
        case .landscape: target = .landscapeLeft
        }
        gestureQuiescence { XCUIDevice.shared.orientation = target }
        func settled() -> Bool {
            let current = XCUIDevice.shared.orientation
            switch req.orientation {
            case .portrait: return current == .portrait
            case .landscape: return current.isLandscape
            }
        }
        let deadline = Date().addingTimeInterval(RotationSettle.deadlineSeconds)
        while Date() < deadline {
            if settled() { return .json(RotateResponse(orientation: req.orientation, unconfirmed: unconfirmed)) }
            Thread.sleep(forTimeInterval: RotationSettle.pollIntervalSeconds)
        }
        throw BridgeError(422, "device orientation did not settle to \(req.orientation.rawValue) within "
            + "\(RotationSettle.deadlineSeconds)s (XCUIDevice reads \(XCUIDevice.shared.orientation.rawValue))")
    }

    private func handleRotate(_ body: Data) throws -> BridgeHTTPServer.Response {
        let req = try decode(RotateRequest.self, body)
        // **アプリが無い・前面にいないときは断らず、端末の向きだけを変える**(人はアプリが止まっていても裏にあっても端末を回せる。OI-545)。
        // 窓は読めない(落ちた・背面のアプリの `frame` はランナーごと消す)ので、アプリの UI が従ったかは確かめていないと応答に載せる
        // セッションが無い・SpringBoard を指している(inapp-boost でホストが付け直さなかったとき)も同じ: ホーム画面は横へ回らないので、
        // 窓で待つと「app stayed portrait」の 422 になる
        let sessionIsTheHomeScreen = sessionBundleID == "com.apple.springboard"
        if app == nil || sessionIsTheHomeScreen || app?.state != .runningForeground {
            return try settleDeviceOrientation(req, unconfirmed: RotateResponse.appNotInForegroundReason)
        }
        // 契約は「アプリの UI が横になること」で物理方向は約束しない(FTOrientation の宣言を参照)
        // ので、`UIDeviceOrientation` と `UIInterfaceOrientation` の左右が逆であることは問題に
        // ならない —— どちらの landscape でも成功とする(読み側も左右をまとめている)
        let target: UIDeviceOrientation
        switch req.orientation {
        case .portrait: target = .portrait
        case .landscape: target = .landscapeLeft
        }
        gestureQuiescence { XCUIDevice.shared.orientation = target }
        // **アプリの窓で判定する**(デバイスの向きではない)。契約は「アプリの UI がその向きに
        // なること」で、**縦向き専用のアプリはデバイスを回しても縦のまま** —— XCUIDevice の
        // 向きだけを見ると、そういうアプリで**成功を返してしまう**
        // (2026-08-10 実測: 縦専用の React Native SUT が xcuitest では成功・in-app では 422 と
        // 食い違った)。Android の判定(スナップショットの画面サイズ)と同じ基準に揃える
        let deadline = Date().addingTimeInterval(RotationSettle.deadlineSeconds)
        while Date() < deadline {
            if appOrientation() == req.orientation {
                return .json(RotateResponse(orientation: req.orientation))
            }
            Thread.sleep(forTimeInterval: RotationSettle.pollIntervalSeconds)
        }
        if let app, app.state != .runningForeground {
            throw BridgeError(422, "the session's app (\(sessionBundleID ?? "?")) left the foreground or stopped"
                + " while waiting for the rotation to \(req.orientation.rawValue), so it could not be confirmed."
                + " Bring it back first (DSL: launchApp / MCP: ft_launch \(sessionBundleID ?? "<bundleId>") / CLI: fleetest launch \(sessionBundleID ?? "<bundleId>"))")
        }
        // 理由は言い切らない: 宣言の無いアプリも、手前に描かれた物(アプリスイッチャー等)に覆われたアプリも同じ形になる(37周目 ilocal F1)
        throw BridgeError(422, "orientation did not settle to \(req.orientation.rawValue) within "
            + "\(RotationSettle.deadlineSeconds)s (the app stayed "
            + "\(appOrientation()?.rawValue ?? "unknown"): either the app does not declare that orientation in"
            + " UISupportedInterfaceOrientations, a screen the app presented on top (such as a modal) does not allow that orientation (close it first), or"
            + " something drawn over it (such as the app switcher) kept it from rotating. The device orientation was set to \(req.orientation.rawValue) and stays so until it is rotated back)")
    }

    /// 0 本だった断りに載せる、その時点の pickerWheel の枠(回転の途中の値かを読み手が見分ける材料)。無ければ「none」
    static func describePickerWheelFrames(_ frames: [CGRect]) -> String {
        guard !frames.isEmpty else { return "none" }
        return frames.map { "(\(Int($0.origin.x)), \(Int($0.origin.y)), \(Int($0.width))x\(Int($0.height)))" }.joined(separator: " ")
    }

    /// pickerWheel を `adjust(toPickerWheelValue:)` で合わせる(契約は BridgeDTO.PickerValueRequest)。
    /// **ref でなく frame で引く**(inapp-boost モードのホストの ref は in-app の名前空間でここでは通じない)。
    /// 候補を順に渡し、値が動いた(または候補と一致した)ところで止める。**合ったかの判定はホスト**(最後に読めた値を返すだけ)。
    /// adjust は行が無いとテストの失敗を記録するが、`FleetestBridgeTests.record` が握りつぶすのでここへは例外にならない
    /// = 値が変わらないことで分かる。ObjC 例外が出た回は文言を `note` に載せて次の候補へ進む
    private func handlePickerValue(_ body: Data) throws -> BridgeHTTPServer.Response {
        let req = try decode(PickerValueRequest.self, body)
        guard !req.candidates.isEmpty else { throw BridgeError(400, "candidates must not be empty") }
        let app = try requireForegroundAppForGesture()
        let want = CGRect(x: req.frame.x, y: req.frame.y, width: req.frame.width, height: req.frame.height)
        let wheels = app.pickerWheels.allElementsBoundByIndex.filter {
            let f = $0.frame
            return abs(f.origin.x - want.origin.x) <= 1 && abs(f.origin.y - want.origin.y) <= 1
                && abs(f.width - want.width) <= 1 && abs(f.height - want.height) <= 1
        }
        guard wheels.count == 1, let wheel = wheels.first else {
            // 0 本 = 回すより前の照合で断った(何も撃っていない)ので理由を付け、ホストが木を撮り直して1回引き直せるようにする。
            // 複数本は撃っていないが枠の取り違えで直らないので理由を付けない
            if wheels.isEmpty {
                throw BridgeError(422, "no pickerWheel is at frame (\(Int(want.origin.x)), \(Int(want.origin.y)), \(Int(want.width))x\(Int(want.height)))"
                    + " now — the screen may have changed; nothing was sent. pickerWheels at this moment: "
                    + Self.describePickerWheelFrames(app.pickerWheels.allElementsBoundByIndex.map { $0.frame }),
                    reason: BridgeAPI.staleRefReason)
            }
            throw BridgeError(422, "\(wheels.count) pickerWheels share that frame, so which one to turn is ambiguous")
        }
        let before = wheel.value as? String
        var last = before
        var matched: String?
        var tried: [String] = []
        var note: String?
        for candidate in req.candidates {
            tried.append(candidate)
            ResponseMeasurement.noteInjection()
            // **XCTest の待ちは前後とも飛ばす**(合ったかはホストが値の読み返しで確かめる)。包まないと落ち着いた知らせを返さない
            // アプリ(Apple マップ)で既定の 60s まで待ってホストが打ち切り、上限 6s に縮めても前の待ちが毎回尽きて1本 約7s だった(実測)
            if let exception = QuiescenceWait.around(skip: true, {
                FTCatchObjCException({ wheel.adjust(toPickerWheelValue: candidate) })
            }) {
                note = exception
                continue
            }
            last = wheel.value as? String
            if last != before || last == candidate {
                matched = candidate
                break
            }
        }
        return .json(PickerValueResponse(matched: matched, value: last, tried: tried, note: note))
    }

    /// POST /sliderPosition(同期相手: Sources/FTCore/BridgeDTO.swift SliderPositionRequest・FTCore.SliderValueLoop.byPosition)。
    /// frame が1pt 以内で一致する slider 型の要素を adjust(toNormalizedSliderPosition:) で動かし(`position` nil = 読むだけ)、
    /// 動かした後の位置と値を返す。**slider 型しか動かせない**(XCTest の adjust は slider 型の要素だけが受ける。iOS の Compose・
    /// React Native・Flutter のスライダーは XCUITest の木で other)。無ければ何も撃たずに 501(下)。合ったかの判定はホスト
    private func handleSliderPosition(_ body: Data) throws -> BridgeHTTPServer.Response {
        let req = try decode(SliderPositionRequest.self, body)
        if let position = req.position, !(0...1).contains(position) {
            throw BridgeError(400, "position must be between 0 and 1")
        }
        let app = try requireForegroundAppForGesture()
        let want = CGRect(x: req.frame.x, y: req.frame.y, width: req.frame.width, height: req.frame.height)
        let shown = app.sliders.allElementsBoundByIndex.map { (slider: $0, frame: $0.frame) }
        var sliders = shown.filter {
            let f = $0.frame
            return abs(f.origin.x - want.origin.x) <= 1 && abs(f.origin.y - want.origin.y) <= 1
                && abs(f.width - want.width) <= 1 && abs(f.height - want.height) <= 1
        }.map(\.slider)
        // Web の枠は DOM から来て XCUITest の枠と 1〜2pt ずれる。つまみだけが見えている部品(role="slider" の丸)は帯の枠と合わない。
        // どちらも、帯の中に中心があるものがちょうど1つならそれ(ネイティブの帯は 501 = ホストが帯の上を押して合わせる)。帯の半分より狭ければつまみ = その真ん中を掴む
        var webThumb: CGRect?
        if sliders.isEmpty, isOnWebPage(want, app: app) {
            let inside = shown.filter { !$0.frame.isEmpty && want.contains(CGPoint(x: $0.frame.midX, y: $0.frame.midY)) }
            if inside.count == 1 {
                sliders = [inside[0].slider]
                if inside[0].frame.width < want.width / 2 { webThumb = inside[0].frame }
            }
        }
        // 見つからないのは 501(XCTest では動かせない = ホストの実行器・MCP が帯の上のタップで合わせる。BridgeRouterStatusContractTests の
        // 例外の2つ目)。2つ以上は 422(どれか決まらない)
        if sliders.isEmpty {
            throw BridgeError(501, "no slider-type element is at frame (\(Int(want.origin.x)), \(Int(want.origin.y)),"
                + " \(Int(want.width))x\(Int(want.height))); nothing was sent. XCUITest can move only elements it sees as a"
                + " slider (Compose, React Native and Flutter sliders on iOS appear as other)")
        }
        guard sliders.count == 1, let slider = sliders.first else {
            throw BridgeError(422, "\(sliders.count) sliders share that frame, so which one to move is ambiguous; nothing was sent")
        }
        if let position = req.position {
            ResponseMeasurement.noteInjection()
            let before = slider.value as? String
            let grabbed = webThumb?.midX ?? webSliderGrab.flatMap { $0.track == want && $0.value == before ? $0.x : nil }
            if grabbed == nil {
                // 動かした後の値を読むので、アプリが落ち着くまで待つ(上限つきの既定の待ち)
                if let exception = QuiescenceWait.around(skip: skipSettle, {
                    FTCatchObjCException({ slider.adjust(toNormalizedSliderPosition: CGFloat(position)) })
                }) {
                    throw BridgeError(422, "adjust(toNormalizedSliderPosition:) failed: \(exception)")
                }
            }
            if grabbed != nil || ((slider.value as? String) == before && isOnWebPage(want, app: app)) {
                try dragWebSlider(app, slider: slider, track: want, grabbed: grabbed, seen: webThumb != nil, to: CGFloat(position))
            }
        }
        return .json(SliderPositionResponse(position: Double(slider.normalizedSliderPosition), value: slider.value as? String))
    }

    func isOnWebPage(_ frame: CGRect, app: XCUIApplication) -> Bool {
        app.webViews.allElementsBoundByIndex.contains { $0.frame.contains(CGPoint(x: frame.midX, y: frame.midY)) }
    }

    /// Web の range は adjust で動かない: WebKit は位置の割合を答えず(常に 0)、adjust は左端から引く = つまみを掴んでいない。
    /// つまみを引く。居場所が分からない回は、値から見当を付けた所 → 帯を刻んだ所の順に、反対の端へ引いて値が変わった所で掴めたとみなす。
    /// `seen` = 木に見えているつまみから引く回。値が変わらなくても掴めている(同じ刻みの中の位置)ので探さない(探すと端まで振る)。
    /// 掴んでいない所からの引きはページの値を変えない。どこも掴めなければ何も変わらず、呼び手が「動かない」と言う
    private func dragWebSlider(_ app: XCUIApplication, slider: XCUIElement, track: CGRect, grabbed: CGFloat?, seen: Bool, to position: CGFloat) throws {
        func x(_ p: CGFloat) -> CGFloat { min(max(track.minX + p * track.width, track.minX + 1), track.maxX - 1) }
        let display = DisplayRouting.target(for: app)
        func drag(from: CGFloat, to: CGFloat) throws {
            // 終点で短く留める = 最後の位置がページに届いてから離す
            if let display {
                try strokeOnDisplay(from: CGPoint(x: from, y: track.midY), to: CGPoint(x: to, y: track.midY),
                                    move: BridgeRouter.gestureMinSeconds, hold: 0.1, name: "fleetest slider",
                                    display: display, systemUI: false)
                return
            }
            QuiescenceWait.around(skip: skipSettle) {
                coordinate(app, CGPoint(x: from, y: track.midY)).press(
                    forDuration: 0.05, thenDragTo: coordinate(app, CGPoint(x: to, y: track.midY)),
                    withVelocity: .default, thenHoldForDuration: 0.1)
            }
            CoordinatePinch.noteTouchEnded()
        }
        let before = slider.value as? String
        let target = x(position)
        if let held = grabbed {
            if held == target { return }
            try drag(from: held, to: target)
            if seen || (slider.value as? String) != before {
                webSliderGrab = (track, slider.value as? String, target)
                return
            }
        }
        // ここへ来る控えは空振りした = 捨てて探し直す(残すと同じ所を引き続ける)
        webSliderGrab = nil
        var thumb: CGFloat?
        var starts = stride(from: track.minX + Self.webThumbStep / 2, to: track.maxX, by: Self.webThumbStep).map { $0 }
        if let number = before.flatMap(Double.init), (0...100).contains(number) { starts.insert(x(CGFloat(number) / 100), at: 0) }
        for start in starts {
            let end = start < track.midX ? x(1) : x(0)
            try drag(from: start, to: end)
            if (slider.value as? String) != before { thumb = end; break }
        }
        guard let thumb else { return }
        if thumb != target { try drag(from: thumb, to: target) }
        webSliderGrab = (track, slider.value as? String, target)
    }

    /// つまみを探す刻み(pt)。Apple の指で押せる最小の大きさ 44pt より細かい = 刻みの間につまみが落ちない
    private static let webThumbStep: CGFloat = 40
    /// 直前に引いた Web のつまみの居場所。帯の枠と値が変わらない間だけ使う
    private var webSliderGrab: (track: CGRect, value: String?, x: CGFloat)?

    private func handlePress(_ body: Data) throws -> BridgeHTTPServer.Response {
        let req = try decode(PressRequest.self, body)
        if let violation = BridgeAPI.gestureDurationViolation("press", seconds: req.duration,
                                                               cap: BridgeAPI.gestureSecondsCeiling) {
            throw BridgeError(400, violation)
        }
        let app = try requireForegroundAppForGesture()
        let point = try resolvePoint(ref: req.ref, x: req.x, y: req.y, expect: req.expect)
        _ = QuiescenceWait.takeCapNote()  // 前の操作の数え残しを捨てる(応答の注記はこの操作の分だけ)
        try refuseIfMovedBeforeFire(app, ref: req.ref, settled: waitUntilStableBeforeTouch(app, skip: skipSettle))
        if let display = DisplayRouting.target(for: app) {
            try CoordinatePinch.synthesize(fingers: [[(point: point, offset: 0), (point: point, offset: req.duration)]],
                                           name: "fleetest press", orientation: .portrait, display: display, systemUI: false)
            return touchResponse()
        }
        try QuiescenceWait.around(skip: skipSettle, skipByDefault: true) {
            ResponseMeasurement.noteInjection()
            coordinate(app, point).press(forDuration: req.duration)
        }
        CoordinatePinch.noteTouchEnded()
        return touchResponse()
    }

    /// 指を置いたら応答を返し、duration 秒後に離れる(契約は BridgeDTO.HoldRequest)。/press は離すまで
    /// 応答せず、その間このランナーは木もスクショも返せない(ハンドラは main で1本ずつ走る)。
    /// 公開 API に「置いたまま戻る」口は無いので座標ジェスチャの非公開 API で送る。無い Xcode では 422
    /// (501 にしない理由は .claude/rules/gesture.md)
    private func handleHold(_ body: Data) throws -> BridgeHTTPServer.Response {
        let req = try decode(HoldRequest.self, body)
        if let violation = BridgeAPI.gestureDurationViolation("hold", seconds: req.duration,
                                                               cap: BridgeAPI.gestureSecondsCeiling) {
            throw BridgeError(400, violation)
        }
        let app = try requireForegroundAppForGesture()
        guard CoordinatePinch.isAvailable else {
            throw BridgeError(422, "this Xcode has no coordinate gesture support (XCPointerEventPath /"
                + " XCSynthesizedEventRecord are gone), so a finger cannot be left down")
        }
        try CoordinatePinch.holdWithoutWaiting(at: CGPoint(x: req.x, y: req.y), seconds: req.duration,
                                               orientation: synthesisOrientation(),
                                               display: DisplayRouting.target(for: app))
        return .json(OKResponse())
    }

    /// 画面が2枚以上の端末(Duo)は**ホストが確かめた表示中の画面**(`display=` = devicectl の displayId)だけを撮る。
    /// 指定が無ければ断る —— XCUIScreen.main で撮ると開いている間は外側(表示していない画面)の絵を返す(DisplayRouting)。
    /// 同期相手: FTBridgeClient の BridgeClient.screenshot(画面が2枚以上なら display= を付ける)
    private func handleScreenshot(_ request: BridgeHTTPServer.Request) -> BridgeHTTPServer.Response {
        guard DisplayRouting.isMultiDisplay else { return .png(XCUIScreen.main.screenshot().pngRepresentation) }
        guard let raw = request.queryValue("display"), let id = UInt(raw),
              let screen = DisplayRouting.screen(displayID: id) else {
            return .error("this simulator has more than one built-in display: pass display=<displayId> of the"
                + " display that is showing (devicectl device info displays). Without it the screenshot would be"
                + " of the main display, which is not the one showing while the device is unfolded", status: 422)
        }
        // ホーム画面がどちらに出ているかの判定にも使う(DisplayRouting.homeScreenTarget)
        DisplayRouting.noteReportedDisplay(id)
        return .png(screen.screenshot().pngRepresentation)
    }

    // MARK: - waitForSettle

    /// 1 枚ぶんの比較用の画素。layout が nil = 画素が読めず PNG のバイト列で比べた(外接矩形は求められない)
    struct SettleFrame {
        let bytes: Data
        let layout: SettleLayout?
    }

    /// 切り出した画素列の幾何(px)。bytes は行ごとに詰めてあり `width * bytesPerPixel * height` バイト
    struct SettleLayout: Equatable {
        let width: Int
        let height: Int
        let bytesPerPixel: Int
        /// 撮影画像の中での切り出しの原点
        let originX: Int
        let originY: Int
        /// px / pt(`UIImage.scale`)
        let scale: Double
        /// 保存の画素と表示の向きの対応(originX/Y・width・height は保存の画素)
        let rotation: ScreenshotRotation
    }

    private static func clamped(_ value: Int, to range: ClosedRange<Int>) -> Int {
        min(max(value, range.lowerBound), range.upperBound)
    }

    /// POST /waitForSettle(契約は BridgeDTO.WaitForSettleRequest)。画面の画素だけを見るのでセッションは要らず、
    /// 操作でもないので mutatingPaths に入れない。
    /// - 撮影は間を置かず連続で回す: 撮影自体が間隔(Simulator 約 90〜110ms・iPhone SE3 30〜40ms)
    /// - 静止 = 「直前の絵と違った最後の撮影」から quietMs 経過。最初の撮影の時刻が最初の「変わった時刻」なので、
    ///   何も動かない画面は窓 1 回分で返る。上限(timeoutMs)も最初の撮影から数える
    /// - 比べるのは `BridgeAPI.waitForSettleCompareRect` で各辺を削った内側(縁のインジケータのフェードを拾わない)
    /// - 外接矩形のために持つ画素は「最後に変わった2枚」だけ(1枚 数MB。増やさない)
    /// - 返したら settlePending を立てる: 直後にホストが木を読むので、XCTest のキャッシュでなく取り直した木を渡す
    /// - 1 周ごとに画像を作るので autoreleasepool で区切る
    private func handleWaitForSettle(_ body: Data) throws -> BridgeHTTPServer.Response {
        let req = try decode(WaitForSettleRequest.self, body)
        if let r = req.region,
           !(r.x.isFinite && r.y.isFinite && r.width.isFinite && r.height.isFinite && r.width > 0 && r.height > 0) {
            throw BridgeError(400, "region must have a finite origin and a positive width and height")
        }
        let quietSeconds = Double(Self.clamped(req.quietMs, to: BridgeAPI.waitForSettleQuietRangeMs)) / 1000
        let timeoutSeconds = Double(Self.clamped(req.timeoutMs, to: BridgeAPI.waitForSettleTimeoutRangeMs)) / 1000

        // どちらの画面が表示中かランナーには言えない(`settleFrame`)。撮れたふりをせず、窓の間の静止はホストの木に任せる
        if DisplayRouting.isMultiDisplay {
            return .json(WaitForSettleResponse(settled: true, elapsedMs: 0, frames: 0, comparedPixels: false))
        }
        // 向きの申告が落ちた絵を弾く材料。読めない(セッション無し・前面にいない)なら nil。要求ごとに1回だけ・XCTest の待ちは掛けない
        let windowIsLandscape = app == nil ? nil
            : QuiescenceWait.around(skip: true) { appOrientation() }.map { $0 == .landscape }

        var latest: SettleFrame?
        var beforeLastChange: SettleFrame?
        var firstAt: TimeInterval = 0
        var lastChangeAt: TimeInterval = 0
        var now: TimeInterval = 0
        var frames = 0
        var settled = false
        while true {
            let frame = autoreleasepool { settleFrame(region: req.region, windowIsLandscape: windowIsLandscape) }
            now = ProcessInfo.processInfo.systemUptime
            frames += 1
            if let last = latest {
                // 一致した絵は捨てる(latest は「最後に変わった絵」のまま = 外接矩形の相手)
                if last.bytes != frame.bytes {
                    beforeLastChange = last
                    latest = frame
                    lastChangeAt = now
                }
            } else {
                latest = frame
                firstAt = now
                lastChangeAt = now
            }
            if now - lastChangeAt >= quietSeconds { settled = true; break }
            if now - firstAt >= timeoutSeconds { break }
        }
        var changedRegion: FTRect?
        if !settled, let before = beforeLastChange, let after = latest {
            changedRegion = Self.differingRect(before, after)
        }
        settlePending = true
        return .json(WaitForSettleResponse(settled: settled, elapsedMs: Int(((now - firstAt) * 1000).rounded()),
                                           frames: frames, lastChangeRegion: changedRegion))
    }

    /// 1 枚撮って、比べる範囲だけを詰めた画素列にする。範囲が画面に掛からないときは画面全体(の内側)を比べる
    /// (見ていない所の「静止」を黙って返さない側)。画素が読めないときだけ PNG のバイト列にする
    func settleFrame(region: FTRect?, windowIsLandscape: Bool?) -> SettleFrame {
        // **画面が2枚以上の端末では撮らない**(どちらが表示中かランナーには言えず、主画面は外側を撮る = DisplayRouting)。空の画素列を返す
        // = 比べると常に同じ = 画素では待たずに「静止」と答える(整定は木の比較だけになる)
        if DisplayRouting.isMultiDisplay { return SettleFrame(bytes: Data(), layout: nil) }
        let shot = XCUIScreen.main.screenshot()
        let image = shot.image
        guard let cg = image.cgImage else { return SettleFrame(bytes: shot.pngRepresentation, layout: nil) }
        let whole = FTRect(x: 0, y: 0, width: Double(image.size.width), height: Double(image.size.height))
        // 画素は横向きでも縦のまま = 申告の向きで回して切る。回せるか言えない回は別の場所を切らず、下の PNG 全体の比較にする
        let declared = Self.declaredRotation(image.imageOrientation)
        guard let rotation = ScreenshotRotation(
            declared: declared, storedWidth: cg.width, storedHeight: cg.height,
            displayWidth: whole.width * Double(image.scale), displayHeight: whole.height * Double(image.scale),
            windowIsLandscape: windowIsLandscape) else {
            NSLog("[fleetest] settleFrame cannot orient the screenshot: orientation=%d size=%@ pixels=%dx%d",
                  image.imageOrientation.rawValue, NSCoder.string(for: image.size), cg.width, cg.height)
            return SettleFrame(bytes: shot.pngRepresentation, layout: nil)
        }
        for frame in (region.map { [$0, whole] } ?? [whole]) {
            if let packed = Self.packedPixels(of: cg, scale: image.scale, rotation: rotation, frame: frame) { return packed }
        }
        return SettleFrame(bytes: shot.pngRepresentation, layout: nil)
    }

    /// 鏡像は撮影では出ないので回し方を持たない(nil = 比べる範囲を切らない)
    private static func declaredRotation(_ orientation: UIImage.Orientation) -> ScreenshotRotation.Declared? {
        switch orientation {
        case .up: return .up
        case .down: return .down
        case .left: return .left
        case .right: return .right
        default: return nil
        }
    }

    /// frame(pt・表示の向き)の内側を `image.scale` で px に直し、保存の画素の向きへ写して crop し、画素を行ごとに詰め直す。
    /// **行の stride にはパディングが入りうる**(そのまま比べると画素が同じでも不一致になる)。
    /// 切り出せない(枠が画面外・画素が読めない)ときは nil
    private static func packedPixels(of cg: CGImage, scale: CGFloat, rotation: ScreenshotRotation,
                                     frame: FTRect) -> SettleFrame? {
        let inner = BridgeAPI.waitForSettleCompareRect(frame)
        let stored = rotation.storedRect(fromDisplay: FTRect(x: inner.x * scale, y: inner.y * scale,
                                                             width: inner.width * scale, height: inner.height * scale))
        let rect = CGRect(x: stored.x, y: stored.y, width: stored.width, height: stored.height)
            .integral.intersection(CGRect(x: 0, y: 0, width: cg.width, height: cg.height))
        guard !rect.isNull, rect.width >= 1, rect.height >= 1, let crop = cg.cropping(to: rect),
              let data = crop.dataProvider?.data as Data? else { return nil }
        let bytesPerPixel = crop.bitsPerPixel / 8
        let rowBytes = crop.width * bytesPerPixel
        guard bytesPerPixel > 0, crop.bytesPerRow >= rowBytes,
              data.count >= crop.bytesPerRow * (crop.height - 1) + rowBytes else { return nil }
        let layout = SettleLayout(width: crop.width, height: crop.height, bytesPerPixel: bytesPerPixel,
                                  originX: Int(rect.minX), originY: Int(rect.minY), scale: Double(scale),
                                  rotation: rotation)
        if crop.bytesPerRow == rowBytes {
            return SettleFrame(bytes: data.prefix(rowBytes * crop.height), layout: layout)
        }
        var packed = Data(capacity: rowBytes * crop.height)
        for row in 0..<crop.height {
            let start = data.startIndex + row * crop.bytesPerRow
            packed.append(data[start..<start + rowBytes])
        }
        return SettleFrame(bytes: packed, layout: layout)
    }

    /// 同じ幾何の2枚の差の外接矩形(snapshot の座標系 = pt)。幾何が違う・画素列でないときは nil
    private static func differingRect(_ a: SettleFrame, _ b: SettleFrame) -> FTRect? {
        guard let layout = a.layout, layout == b.layout else { return nil }
        let bpp = layout.bytesPerPixel
        let rowBytes = layout.width * bpp
        guard rowBytes > 0, layout.height > 0,
              a.bytes.count == rowBytes * layout.height, b.bytes.count == a.bytes.count else { return nil }
        var minX = layout.width, maxX = -1, minY = layout.height, maxY = -1
        a.bytes.withUnsafeBytes { pa in
            b.bytes.withUnsafeBytes { pb in
                guard let baseA = pa.baseAddress, let baseB = pb.baseAddress else { return }
                for y in 0..<layout.height {
                    let rowA = baseA + y * rowBytes
                    let rowB = baseB + y * rowBytes
                    if memcmp(rowA, rowB, rowBytes) == 0 { continue }
                    minY = min(minY, y)
                    maxY = max(maxY, y)
                    for x in 0..<layout.width where memcmp(rowA + x * bpp, rowB + x * bpp, bpp) != 0 {
                        minX = min(minX, x)
                        maxX = max(maxX, x)
                    }
                }
            }
        }
        guard maxX >= minX, maxY >= minY else { return nil }
        let changed = layout.rotation.displayRect(fromStored: FTRect(
            x: Double(layout.originX + minX), y: Double(layout.originY + minY),
            width: Double(maxX - minX + 1), height: Double(maxY - minY + 1)))
        return FTRect(x: changed.x / layout.scale, y: changed.y / layout.scale,
                      width: changed.width / layout.scale, height: changed.height / layout.scale)
    }

    /// **ホームボタン機かどうか**(iPhone に限る)。ホームボタン機では画面下端から上へのスワイプは
    /// **仕様上コントロールセンター**で、アプリスイッチャーはホームボタンの2度押しなので、
    /// Face ID 機のジェスチャをそのまま撃つと**黙って別の面が開く**(2026-08-28・実機
    /// iPhone SE 第3世代で実測。`ft_navigate appSwitcher` がコントロールセンターを開いていた)。
    ///
    /// 判定そのものは **`BridgeAPI.isHomeButtonPhoneScreen` の1箇所**(閾値・実測値・iPad の
    /// 扱いはそちらの doc)。ここは画面寸法を渡すだけ —— 2つ目の閾値を作らない
    private func isHomeButtonPhone(_ sb: XCUIApplication) -> Bool {
        let f = sb.frame
        return BridgeAPI.isHomeButtonPhoneScreen(width: Double(f.width), height: Double(f.height))
    }

    /// 画面下端からのスワイプ上げ+ホールドでアプリスイッチャーを開く(Face ID 機にはホームボタン
    /// APIが無いためジェスチャで行う)。座標は springboard 参照(セッション不要・HID合成なので
    /// 前面アプリに関係なく効く)。velocity/hold はシミュレータ実機で調整済みの値。
    ///
    /// **ホームボタン機では開けないので断る**(2026-08-28・実機 iPhone SE3 で2案とも実測):
    /// ⑴ このジェスチャは**コントロールセンターが開くだけ**(下端スワイプの意味が機種で違う)
    /// ⑵ `XCUIDevice.press(.home)` の2連打も**ホームに戻るだけ**でスイッチャーにならない
    /// (XCUITest の press は同期実行で、ダブルプレスとして解釈される間隔に入らない)。
    /// どちらも **ok を返しながら別の画面になる**ので、呼び手は永久に気付けない。
    /// スイッチャーはハードウェアボタンの2度押しで、送る手段が無い —— **黙って別のことを
    /// するより断る**。**501 にしない**(501 は「このブリッジでは不可 = 他ブリッジへ
    /// フォールバックせよ」の意味で、実機には代わりのブリッジが無い。BridgeRouterStatusContractTests)
    private func handleAppSwitcher() throws -> BridgeHTTPServer.Response {
        let sb = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        if isHomeButtonPhone(sb) {
            throw BridgeError(422, "the app switcher cannot be opened on a home-button iPhone:"
                + " the bottom-edge swipe up is Control Center by design, and the switcher is a"
                + " hardware double-press XCUITest cannot send. Switch apps with a launch instead"
                + " (DSL: launchApp / MCP: ft_launch <bundleId> / CLI: fleetest launch <bundleId>).")
        }
        let start = sb.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.999))
        let end = sb.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.48))
        gestureQuiescence {
            start.press(forDuration: 0.1, thenDragTo: end,
                        withVelocity: XCUIGestureVelocity(500), thenHoldForDuration: 1.0)
        }
        return .json(OKResponse())
    }

    /// ホーム画面に戻る(セッション不要)。
    /// **実機では `XCUIDevice.press(.home)` が黙って効かない**(2026-08-05 実測:
    /// iPhone 15 Pro / iOS 26.5.2 で ok を返すのにアプリが前面のまま。同じ端末で
    /// スワイプ系[appswitcher]は効くので、ジェスチャではなく API 側の問題)。
    /// そこで実機だけ springboard の下端スワイプで代替する —— ホールドしなければ
    /// アプリスイッチャーではなくホームに戻る(handleAppSwitcher と同じ座標系)。
    /// シミュレータは press(.home) が確実に効くので変えない(ジェスチャに一本化すると
    /// 既存の全シナリオの前提を実測せずに動かすことになる)
    /// ホームへ戻す。**押しただけで信じない**: セッションのアプリが前面から外れたことを `app.state` で確かめ、
    /// 外れなければ押し直す(最大 `homeAttempts` 回)。物理 iPhone SE3 で `press(.home)` が ok を返しながら
    /// アプリが前面のままの回が 12 回中 8 回あった(2026-09-12。同日の再計測では 12/12 効いた = 間欠)。
    /// `app.state` は物理 iPhone(SE3 / 13)とも押して 1 秒以内に background を返す(12/12 実測)ので、
    /// 待ちの上限 `homeSettleSeconds` はその倍。セッションが無い・SpringBoard 自身のときは確かめようが
    /// 無いので1回だけ送る
    private static let homeAttempts = 3
    private static let homeSettleSeconds = 2.0
    /// 今の `/home` 要求の対象アプリ(`HomeRequest.bundleID`)。要求の応答を組み終えるまで持つ(main スレッドでしか触らない)
    private var homeTargetApp: XCUIApplication?
    private func handleHome(_ body: Data) throws -> BridgeHTTPServer.Response {
        let target = try decode(HomeRequest.self, body)
        // 消すのは次の要求の入口(handle)。422 の文はこの関数を出た後に handle が組む
        homeTargetApp = target.bundleID.map { XCUIApplication(bundleIdentifier: $0) }
        let sb = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        #if !targetEnvironment(simulator)
        // **スイッチャーが開いていると下端フリックはホームへ戻らず、`app.state` も前面のまま**(iPhone 13 実機で
        // appSwitcher → home が 3/3 失敗)。開いていればカードの外の空きを叩いて閉じ、閉じたかはスイッチャーの
        // 検出で確かめる(app.state では分からない)。空きが導けなければ従来のジェスチャへ倒す
        if !isHomeButtonPhone(sb), let cover = probeSystemUICovering(),
           cover.marker.hasPrefix(BridgeAPI.appSwitcherMarkerPrefix),
           let point = BridgeAPI.appSwitcherEmptyTapPoint(
               cardFrames: cover.shrunkenCards.map {
                   FTRect(x: Double($0.minX), y: Double($0.minY), width: Double($0.width), height: Double($0.height))
               },
               screenWidth: Double(sb.frame.width), screenHeight: Double(sb.frame.height)) {
            gestureQuiescence {
                sb.coordinate(withNormalizedOffset: CGVector(dx: point.x / Double(sb.frame.width),
                                                             dy: point.y / Double(sb.frame.height))).tap()
            }
            let deadline = Date().addingTimeInterval(Self.homeSettleSeconds)
            while Date() < deadline {
                if probeSystemUICovering() == nil { return .json(OKResponse()) }
                RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.1))
            }
            throw BridgeError(422, "the app switcher is still open after tapping its empty area"
                + " (\(Int(point.x)),\(Int(point.y))). Retry, or close it by hand")
        }
        #endif
        // **確かめる相手は要求の対象(ホストが渡す bundleID)を先に使う**: セッションが SpringBoard のままでも対象のアプリは
        // 確かめられる。セッションだけで決めると確かめられずに1回で抜け、2回目の仮想 HID へ一度も届かない
        // (閉じた iPhone Duo の Simulator は press(.home) の宛先が無い = backboardd の destinations:<none>。19/19 赤だった)
        let verifyTarget: XCUIApplication? = target.bundleID.flatMap { $0 == "com.apple.springboard" ? nil : homeTargetApp }
            ?? (sessionBundleID == "com.apple.springboard" ? nil : app)
        let verifiable = verifyTarget.map { $0.state == .runningForeground } ?? false
        for attempt in 1...Self.homeAttempts {
            sendHome(sb, attempt: attempt)
            // XCTest が割り込み(アラート)で諦めた控えが残っていれば押し直さない(1回の送信で約 6.6 秒かかり、押し直しは
            // 3 回 × 約 9 秒 = 27 秒になった。押し直してもアラートは消えない)。控えは要求の終わりで 422 になる
            if InterruptionGuard.shared.hasBlocked { break }
            guard verifiable, let app = verifyTarget else { break }
            let deadline = Date().addingTimeInterval(Self.homeSettleSeconds)
            var left = false
            while Date() < deadline {
                if app.state != .runningForeground { left = true; break }
                // **Thread.sleep にしない**: XCTest は状態の更新を run loop で受けるので、寝ている間は
                // `app.state` が前面のまま止まり、期限まで待ち切ってから押し直す形になる(実測 3.3 秒)
                RunLoop.current.run(until: Date(timeIntervalSinceNow: 0.1))
            }
            if left { break }
            // アラートが前面のままだと押し直しても外れない(ホームボタン機で連打するのも避ける)。原因を言って打ち切る
            if let blocked = SystemAlertProbe.front() {
                let buttons = blocked.buttons.isEmpty ? "" : ", buttons: " + blocked.buttons.joined(separator: " / ")
                throw BridgeError(422, "a system alert is in front of the app (title: \(blocked.title)\(buttons)), so the home"
                    + " gesture did not take the app out of the foreground — the alert was left as it is. Close it first"
                    + " by tapping one of its buttons")
            }
            if attempt == Self.homeAttempts {
                throw BridgeError(422, "the home gesture was sent \(attempt) times but \(target.bundleID ?? sessionBundleID ?? "the app")"
                    + " is still in the foreground (XCUIDevice.press(.home) can be swallowed on physical devices)."
                    + " Retry, or bring the home screen up by hand")
            }
        }
        return .json(OKResponse())
    }

    private func sendHome(_ sb: XCUIApplication, attempt: Int = 1) {
        gestureQuiescence { sendHomeGesture(sb, attempt: attempt) }
    }

    private func sendHomeGesture(_ sb: XCUIApplication, attempt: Int = 1) {
        #if targetEnvironment(simulator)
        // **1回目で前面のままだったときだけ**仮想 HID のホームボタンへ替える(iPhone Duo の Simulator は
        // XCUIDevice.press(.home) が効かない。VirtualHID の冒頭)。効く機種の経路は変えない。押せなければ従来の口へ戻す
        if attempt > 1, (try? VirtualHID.pressHomeButton()) != nil { return }
        XCUIDevice.shared.press(.home)
        #else
        // **速い短フリック**でないとアプリスイッチャーが開く(実測: 下端から画面の 1/4 強を
        // 0.08 秒で駆け上がるとホーム・ゆっくり長く引くとスイッチャー)。
        // 数値は iPhone 15 Pro / iOS 26.5.2 で確認した値
        // **ホームボタン機は下端スワイプがコントロールセンター**なので、ここでもジェスチャを
        // 使わずハードウェアボタンを押す(2026-08-28・iPhone SE3 で appswitcher 側の実害を確認)
        if isHomeButtonPhone(sb) {
            XCUIDevice.shared.press(.home)
            return
        }
        let start = sb.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.995))
        let end = sb.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.73))
        // press は 0 にしない(タッチダウンが載らず不発になる。handleDrag の下限 0.05 と同じ)
        start.press(forDuration: BridgeRouter.gestureMinSeconds, thenDragTo: end, withVelocity: XCUIGestureVelocity(2850),
                    thenHoldForDuration: 0.0)
        #endif
    }

    private func handleTerminate() throws -> BridgeHTTPServer.Response {
        let app = try requireApp()
        // 未起動での terminate() は NSException(Code=10001「is not running」)を投げ、
        // BridgeHTTPServer の例外シムで 500 化する。state で回避し、
        // チェック〜呼び出し間のレースで投げられた「is not running」だけは握り潰して冪等にする。
        if app.state != .notRunning && app.state != .unknown {
            if let ex = FTCatchObjCException({ app.terminate() }), !ex.contains("is not running") {
                throw BridgeError(500, "could not terminate the app: \(ex)")
            }
        }
        self.app = nil
        sessionBundleID = nil
        webSliderGrab = nil
        refFrames = [:]
        refIdentity = [:]
        refElements = [:]
        refNodeLinks = [:]
        return .json(OKResponse())
    }

    /// フォアグラウンドのアプリが bundleID と一致するか(DSL の appIs)。**requireApp() を使わない**
    /// — このルートはセッション対象アプリに依存しない読み取りで、任意の bundleID を照会できる
    private func handleAppState(_ body: Data) throws -> BridgeHTTPServer.Response {
        let req = try decode(AppStateRequest.self, body)
        // **セッションのアプリなら、保持しているインスタンスに聞く**。同じアプリでも
        // その場で作った proxy の `.state` は実機で `.runningForeground` を返さないことがある
        // (2026-09-05 実測・iPhone SE3 / iOS 26.6: 画面には出ているのに 15/15 で false。
        // 同時刻に `requireForegroundApp()` の `app.state` は通っていた = 保持側が正しい)。
        // 嘘の側を配ると `ft_snapshot` が毎回「前面に居ない・木は古い」と警告し、
        // **正しい ref を信じるなと言い続ける**(DSL の `appIs` も同じ嘘を受け取る)。
        // セッション外の bundleID は従来どおり新規 proxy —— この口の「任意のアプリを
        // 照会できる」性質(requireApp() を使わない理由)を壊さない
        let target = (req.bundleID == sessionBundleID ? app : nil)
            ?? XCUIApplication(bundleIdentifier: req.bundleID)
        // **SpringBoard の state は他のアプリが前面でも常に runningForeground**(ホーム画面を描くプロセスとして走り続ける)。
        // 前面と言うのはホーム画面のアイコンが木にあるときだけ(実測 iOS 27.2: 自アプリが前面 = icons 0・ホーム画面 = 36)
        if req.bundleID == "com.apple.springboard" {
            return .json(AppStateResponse(foreground: target.state == .runningForeground && target.icons.firstMatch.exists))
        }
        return .json(AppStateResponse(foreground: target.state == .runningForeground))
    }

    // MARK: - Helpers

    /// **操作系(tap/type/pressEnter/swipe/drag/press)専用**の生存確認。
    ///
    /// XCUI の操作が失敗すると `_XCUIFailWithError` が issue を記録するが、ハンドラは
    /// **main queue 上 = テストメソッドのスタックの外**で動く(BridgeHTTPServer.dispatchToMain)。
    /// XCUITest は「現在のテスト」を特定できず `XCTFallbackIssueHandler` へ回し、そこから
    /// Xcode 27 beta の XCTest↔swift-testing 相互運用が**無限再帰してランナーごと落ちる**
    /// (2026-07-28 実測: 950 段超のスタックオーバーフローで SIGSEGV。`Failed to application
    /// ... is not running` が起点)。**`continueAfterFailure` も FTCatchObjCException も効かない**
    /// (issue がテストケースに届かない / ObjC 例外ではない)。
    /// ランナーが死ぬとブリッジが消えて run 全体のワーカーが離脱するため、**XCUI に触れる前**に
    /// 弾いて HTTP エラーで返す。
    ///
    /// - snapshot/screenshot には入れない: `state` は IPC で毎回コストがかかるうえ、
    ///   これらは失敗しても issue を出さない(取得系)
    /// - **503 であることに意味がある**: 409 はセッション消失専用(`SessionRecoveryDriver` が
    ///   activate で復帰を試み、in-app では dylib 無しでアプリが起動してブリッジが戻らなくなる)、
    ///   501/404 は「このブリッジでは不可」= XCUITest へのフォールバック判定に使われている
    private func requireLiveApp() throws -> XCUIApplication {
        let app = try requireApp()
        let state = app.state
        guard state != .notRunning, state != .unknown else {
            throw BridgeError(503, "the target app (\(sessionBundleID ?? "?")) is not running, so"
                + " it cannot be driven (it may have exited or crashed in an earlier step)."
                + " Launch it again (DSL: launchApp / MCP: ft_launch / CLI: fleetest launch <bundle-id>)",
                reason: state == .notRunning ? BridgeAPI.appNotRunningReason : nil)
        }
        return app
    }

    /// **取得系(snapshot/hittable)専用**の前面確認。
    ///
    /// セッションのアプリが**前面から外れている**間に木を撮ると、XCUI が対象を引けず
    /// `Find the Application '<bundle>'` を約45秒リトライした末に**ランナーごと落ちる**
    /// (2026-08-15 実測 6/6。ログの最終行は必ずこのリトライで、続いて "Restarting after
    /// unexpected exit, crash, or test timeout" → 起動し直されたランナーは 0 tests で
    /// スイート終了 = **ブリッジが永久に消える**)。`requireLiveApp` は `.notRunning`/`.unknown`
    /// しか弾かないので、**背面(`.runningBackground`)は掛けても素通りする**。
    ///
    /// - `/screenshot` 自体は `XCUIScreen` なのでアプリに触れないが、MCP の `ft_screenshot` が
    ///   鮮度判定のため直後に snapshot を撃ち、その失敗を `try?` で握り潰す ——
    ///   **画像を返したままブリッジだけ死ぬ**ので、ここを塞げば両方が塞がる
    /// - **springboard は他アプリが前面でも `.runningForeground` を名乗る**(2026-08-15 実測)。
    ///   システム UI を読む `ft_launch com.apple.springboard` の経路は塞がらない
    /// - **409 でも 503 でもなく 422**: 409 はセッション消失専用、503 は `AppAttachDriver` が
    ///   activate で復帰を試みる = **呼び手に黙ってアプリを前面へ引き戻す**。ここは
    ///   「セッションはあるが今のこの画面では実行できない」なので 422(handleClear と同じ理由)
    /// - `state` の実測コストは 1.5ms 未満(`/appstate` の HTTP 往復込み)。45 秒とブリッジ喪失に
    ///   対して十分安い。**取得系を外していた元の判断はこのコストだけを見ていた**
    /// **入力系(/type /clear /pressEnter)専用**の前面確認。ref 無し・入力欄でない ref の経路は
    /// 焦点のライブクエリ(`focusMark` / `hasKeyboardFocus`)を撃つが、セッションのアプリが背面だと
    /// そのクエリが刺さって XCTest が Tear Down し**ランナーごと落ちる**(2026-09-11 物理 iPhone 13:
    /// `ft_navigate home` → `ft_type` で 8151 が消えた)。`requireLiveApp`(死活だけ)では足りない。
    /// **422** = セッションはあるが今は無理(409 は requireApp 専用。BridgeRouterStatusContractTests)
    func requireForegroundAppForInput() throws -> XCUIApplication {
        let app = try requireLiveApp()
        guard app.state == .runningForeground else {
            throw BridgeError(422, "the session's app (\(sessionBundleID ?? "?")) is not in the foreground,"
                + " so nothing can be typed into it (querying its keyboard focus in this state takes the"
                + " runner down). Bring it back first (DSL: launchApp / MCP: ft_launch \(sessionBundleID ?? "<bundleId>") / CLI: fleetest launch \(sessionBundleID ?? "<bundleId>")"
                + " — resume: true keeps its state)")
        }
        return app
    }

    /// **ジェスチャ系(/tap /swipe /drag /doubleTap /pinch /press)専用**の前面確認(
    /// 2026-09-14 物理 SE3: `ft_navigate home` → 座標 `ft_tap` でランナーが落ちた)。座標ジェスチャは
    /// `app.coordinate(...)` が **Find the Application** を撃ち、ref 形は要素のライブクエリを撃つ ——
    /// どちらもセッションのアプリが背面だと刺さって XCTest が Tear Down し**ランナーごと落ちる**。
    /// 入力系(`requireForegroundAppForInput`)と同じ 422(セッションはあるが今は無理)。
    /// **`/systemui/drag` は通らない**(SpringBoard を原点にする = 常に前面)
    private func requireForegroundAppForGesture() throws -> XCUIApplication {
        let app = try requireLiveApp()
        guard app.state == .runningForeground else {
            throw BridgeError(422, "the session's app (\(sessionBundleID ?? "?")) is not in the foreground,"
                + " so the gesture cannot be sent to it (locating its window in this state takes the"
                + " runner down). Bring it back first (DSL: launchApp / MCP: ft_launch \(sessionBundleID ?? "<bundleId>") / CLI: fleetest launch \(sessionBundleID ?? "<bundleId>")"
                + " — resume: true keeps its state), or point the session at what IS in front"
                + " (MCP: ft_launch com.apple.springboard for the home screen)")
        }
        return app
    }

    /// 落ちたアプリは 422(別のアプリが前面)でなく requireLiveApp の 503(起動していない)で名指しする
    private func requireForegroundApp() throws -> XCUIApplication {
        let app = try requireLiveApp()
        guard app.state == .runningForeground else {
            throw BridgeError(422, "the session's app (\(sessionBundleID ?? "?")) is not in the"
                + " foreground — another app is. Reading the tree in this state hangs XCUITest and"
                + " takes this runner (and the bridge) down with it, so it is refused. Bring it back"
                + " (DSL: launchApp / MCP: ft_launch \(sessionBundleID ?? "<bundleId>") / CLI: fleetest launch \(sessionBundleID ?? "<bundleId>")), or point"
                + " the session at whatever IS in front (MCP: ft_launch with that bundle id;"
                + " com.apple.springboard reads the home screen or a system dialog)")
        }
        return app
    }

    private func requireApp() throws -> XCUIApplication {
        guard let app else {
            // status は 409 のまま変えないこと(ホスト側 SessionRecoveryDriver がこの1箇所の
            // 409 だけを「セッション消失」と断定して判定に使う)
            throw BridgeError(409, "the XCUITest runner has no session: no app has been launched through it since the"
                + " runner started, or the app was terminated. Launch the app to create a session"
                + " (DSL: launchApp / MCP: ft_launch / CLI: fleetest launch <bundle-id>)")
        }
        return app
    }

    /// 古い ref を撃たずに断る(422 + `BridgeAPI.staleRefReason`)。**何も撃っていない**ことを保証する断りなので、
    /// ホストは木を撮り直して引き直してよい。409 は `requireApp()` 専用なので使わない
    func refuseStaleRef(_ ref: Int, _ why: String) -> BridgeError {
        BridgeError(422, "reference [\(ref)] no longer points at the element the last snapshot saw (\(why));"
            + " nothing was sent — take a new snapshot and resolve the target again",
            reason: BridgeAPI.staleRefReason)
    }

    /// B: ホストが添えた期待(identifier・型)が、ブリッジの控えと矛盾するなら撃たずに断る。期待が無ければ何もしない
    func requireExpectedRef(_ ref: Int, expect: RefExpectation?) throws {
        guard let stored = refElements[ref], StaleRefGuard.contradicts(expect, stored: stored) else { return }
        throw refuseStaleRef(ref, "the host expected \(expect?.identifier ?? "-") (\(expect?.type ?? "-")) but the bridge"
            + " holds \(stored.identifier ?? "-") (\(stored.type))")
    }

    /// A: 撃つ直前に木を1回撮り直し、控えた要素がまだ同じ枠に居なければ撃たずに断る。**ライブクエリは撃たない**
    /// (`app.snapshot()` 1回 = 30〜120ms)。撮り直した木で ref の表を置き換えない(番号がずれる)
    /// **撮り直しが失敗したら断らずに通す**(確かめられないことを理由に、従来は打てていた操作を失敗させない)
    /// 撮り直した木を返す(type / clear が焦点のタップの前にキーボードの枠を見るのに使う。撮り直しを2回払わない)
    @discardableResult
    func requireRefStillOnScreen(_ app: XCUIApplication, ref: Int) throws -> Captured? {
        guard let stored = refElements[ref], let fresh = try? captureOnce(app) else { return nil }
        if !StaleRefGuard.isStillPresent(stored, snapshot: Array(refElements.values), in: fresh.elements) {
            throw refuseStaleRef(ref, StaleRefGuard.refusalWhy(stored, in: fresh.elements,
                                                               otherwise: "it is no longer on the screen at the same place"))
        }
        return fresh
    }

    /// type / clear が焦点を当てるタップの点(`FocusLanding.focusTapPoint` = in-app と同じ規則)。中心が撮り直した木のキーボードの
    /// 下なら見えている帯へ寄せ、欄が丸ごと下なら撃たずに断る。中心のまま撃つとキーを押し、焦点のある別の欄へ打鍵が入る
    /// (CMP: Enter で焦点が次の欄へ移った直後の clearInput が「か」を押して名の欄を書き換えた。ホストの木ではまだ覆われていなかった
    /// = 古い木なので staleRef。ホストは撮り直して容器を送ってから撃つ)。
    /// XCTest の枠は焦点が移る間に画面の外で来ることがある(素通りする)ので、inapp-boost モードではホストが in-app の枠で見て
    /// 中心が覆われていればこちらへ回さない(`TapTargetGeometry.focusTapCentreUnderKeyboard`)
    func focusTapPointOffKeyboard(ref: Int, centre: CGPoint, fresh: Captured?) throws -> CGPoint {
        guard let field = refFrames[ref] else { return centre }
        let keyboard = fresh?.keyboardFrame
        if let point = FocusLanding.focusTapPoint(centre: centre, field: field, keyboard: keyboard) { return point }
        throw refuseStaleRef(ref, "it is now entirely under the software keyboard (field \(NSCoder.string(for: field)),"
            + " keyboard \(keyboard.map { NSCoder.string(for: $0) } ?? "-")), so the tap would press a key")
    }

    /// 測定用(`TapRequest.probeStaleRef`): 木を1回撮り直し、控えた要素がもう同じ枠に居なければ `.movedBeforeFire`。
    /// **断らない**(requireRefStillOnScreen と違い挙動を変えない)。撮り直せない・ref が無いときは nil(言えないことは言わない)
    func movedBeforeFire(_ app: XCUIApplication, ref: Int?, point: CGPoint) -> TapHitAreaMiss? {
        guard let ref, let stored = refElements[ref], let fresh = try? captureOnce(app),
              !StaleRefGuard.isStillPresent(stored, snapshot: Array(refElements.values), in: fresh.elements) else { return nil }
        return TapHitAreaMiss(x: Double(point.x), y: Double(point.y), kind: .movedBeforeFire)
    }

    func resolvePoint(ref: Int?, x: Double?, y: Double?, expect: RefExpectation? = nil) throws -> CGPoint {
        if let ref {
            guard let frame = refFrames[ref] else {
                throw BridgeError(404, "unknown reference number [\(ref)] — run GET /snapshot first")
            }
            try requireExpectedRef(ref, expect: expect)
            return CGPoint(x: frame.midX, y: frame.midY)
        }
        if let x, let y {
            return CGPoint(x: x, y: y)
        }
        throw BridgeError(400, "either ref or x/y is required")
    }

    func coordinate(_ app: XCUIApplication, _ point: CGPoint) -> XCUICoordinate {
        app.coordinate(withNormalizedOffset: CGVector(dx: 0, dy: 0))
            .withOffset(CGVector(dx: point.x, dy: point.y))
    }

    func decode<T: Decodable>(_ type: T.Type, _ body: Data) throws -> T {
        do {
            return try decoder.decode(type, from: body)
        } catch {
            throw BridgeError(400, "malformed JSON in the request body: \(error)")
        }
    }
}

private extension XCUIApplication.State {
    var ftName: String {
        switch self {
        case .notRunning: return "not running"
        case .runningBackgroundSuspended: return "suspended in the background"
        case .runningBackground: return "running in the background"
        case .runningForeground: return "running in the foreground"
        default: return "unknown"
        }
    }
}

private extension UIDeviceOrientation {
    var ftOrientation: FTOrientation? {
        switch self {
        case .portrait: return .portrait
        // 左右どちらも landscape として読む(要求と同じ側かは問わない = 契約どおり)
        case .landscapeLeft, .landscapeRight: return .landscape
        default: return nil   // upsideDown/faceUp/faceDown/unknown — not part of FTOrientation
        }
    }
}
