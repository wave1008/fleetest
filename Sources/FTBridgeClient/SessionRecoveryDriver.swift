// XCUITest ブリッジ(BridgeRouter.swift requireApp())は POST /session でしかセッションを持たず、
// ランナー再起動でセッションが失われると全操作が 409 で落ちる。409 を投げるのはこの1箇所だけなので、
// この経路の 409 は「セッション消失」と断定してよい。
//
// **この「1箇所だけ」は不変条件であって観察ではない**: 一度 handleClear が 409 を足して破れており
// (修正済み)、その間 clearInput の正当な失敗が「ランナーが再起動した可能性」と誤報告され、
// 無用な activate まで撃っていた。以後 `BridgeRouterStatusContractTests` が本数を数えて守る。
// **in-app ブリッジには適用しない** — あちらは 409 を一時的競合(キーウィンドウ不在・フォーカス
// 無し)に広く使っており意味が違う(ScenarioRunnerMain の driver 組み立て参照)。
//
// 回復は activate(launch ではない)で行う: セッション確立(handleLaunch)は refFrames をクリアするため、
// 直前 snapshot の ref はセッション再確立後すべて無効になる。launch はアプリを再起動しナビ状態を
// 飛ばすため、ref を使う操作は再試行せず 409 をそのまま呼び出し元へ返す(次段の snapshot からの
// 復帰に委ねる)。ref を使わない操作(座標指定 tap/press・snapshot・screenshot 等)は
// activate 後に1回だけ再試行する。

import Foundation
import FTCore

public final class SessionRecoveryDriver: AppDriver, AppProcessAnswering {
    private let base: AppDriver
    private var lastBundleID: String?
    /// このセッションが terminate を撃ってから launch / activate / attach していない間 true
    private var stoppedBySession = false
    /// false = 409 をセッション消失と読まない(回復も文言の差し替えもしない)。**包む相手が in-app ブリッジ
    /// 自身のとき**に使う(探索用の組み立ての縮退 = XCUITest ブリッジを用意できず in-app のポートが残った)——
    /// in-app の 409 は「キーウィンドウ無し・フォーカス無し」の一時的な競合で、読み違えると正当な失敗が
    /// 「ランナーのセッションが失われた」になり無用な activate を撃つ。スナップショットの正規化は残す
    private let readsConflictAsSessionLoss: Bool

    /// 回復の activate を撃つ前に「アプリのプロセスが居るか」を聞く口(true = 居る / false = 居ない / nil = 判定できない)。
    /// 居ないなら activate は**冷間起動**になり、画面は最初に戻る(呼び手は元の画面のつもりで次を撃つ = 別の画面を押して成功と言う)。
    /// だから居ないと確かめられたら activate を撃たず、起動していないことを返す。nil は従来どおり activate する
    /// (判定できないことで正当な回復を赤にしない)。無指定(nil)= 判定しない(run 側は従来どおり)
    private let appIsRunning: (@Sendable (String) async -> Bool?)?

    /// アプリのプロセスが居るか(iOS。nil = 判定できない)。前面に居ないときに「死んだ」と「別アプリが前面」を分ける
    public func appProcessRunning(bundleID: String) async -> Bool? { await appIsRunning?(bundleID) }


    /// openURL が起こしたアプリへ張れなかった(撃った直後はまだ前面に居ない)とき、次の 409 で前面に来るのを待つ上限(秒)。
    /// nil = 待たずにその時点で1回だけ聞く。**既定を置かない**(シナリオ実行は RunTunables.defaultTimeout = 書かれた待ちの既定。
    /// 実測: 実機の冷間起動で openURL の 321ms 後の照会は false、`wait(3.0)` を挟むと前面)
    private let openURLAttachWaitSeconds: Double?
    /// 張れなかった openURL の宛先(次の 409 で前面に来たら張る)。launch / activate / attach / terminate で消える
    private var openURLPendingBundleID: String?
    /// 前面に来るのを待つ間の照会の間隔。/appstate はセッション不要の軽い読み
    static let openURLAttachPollInterval: Duration = .milliseconds(250)

    public init(base: AppDriver, readsConflictAsSessionLoss: Bool = true,
                appIsRunning: (@Sendable (String) async -> Bool?)? = nil,
                openURLAttachWaitSeconds: Double?) {
        self.base = base
        self.readsConflictAsSessionLoss = readsConflictAsSessionLoss
        self.appIsRunning = appIsRunning
        self.openURLAttachWaitSeconds = openURLAttachWaitSeconds
    }

    /// openURL が起こしたのに張れなかったアプリが前面に来ていれば(来るまで上限まで待って)`attach` で張る(前面と観測しただけの
    /// 相手なので activate は撃たない = bridge-provision.md)。張れたら true。呼び手は `recover()` を重ねない。
    /// 409 = ランナーがその操作を撃つ前に断った(届いていない)ので、張った後の撃ち直しは二重実行にならない(DR-136 の確定の側)
    private func attachToOpenedApp() async -> Bool {
        guard lastBundleID == nil, let pending = openURLPendingBundleID else { return false }
        let clock = ContinuousClock()
        let deadline = clock.now + .milliseconds(Int(((openURLAttachWaitSeconds ?? 0) * 1000).rounded()))
        while true {
            if (try? await base.isAppForeground(bundleID: pending)) == true,
               (try? await base.attach(bundleID: pending)) != nil {
                lastBundleID = pending
                openURLPendingBundleID = nil
                openURLUnattached = nil
                return true
            }
            if clock.now >= deadline || Task.isCancelled { break }
            try? await Task.sleep(for: Self.openURLAttachPollInterval)
        }
        if let waited = openURLAttachWaitSeconds, waited > 0 {
            openURLUnattached = (openURLUnattached ?? "after openURL to \(pending), this session did not attach to it")
                + "; it was still not in the foreground after waiting \(StepTraceFormat.number(waited))s more"
            openURLPendingBundleID = nil
        }
        return false
    }

    /// アプリのプロセスが居ないと確かめられたときだけ非 nil(activate を撃たない理由)
    private func appNotRunningMessage() async -> String? {
        guard let appIsRunning, let lastBundleID, await appIsRunning(lastBundleID) == false else { return nil }
        return "the XCUITest runner has no session and the app \(lastBundleID) is not running"
            + " (it crashed or was terminated). Not relaunching it here: a relaunch starts from the first screen,"
            + " so this step would act on a screen you did not read. Start it with ft_launch / launchApp"
    }

    private func isSessionLost(_ error: Error) -> Bool {
        guard readsConflictAsSessionLoss else { return false }
        if case DriverError.badResponse(let status, _) = error, status == 409 { return true }
        return false
    }

    /// lastBundleID があれば activate でセッションだけ張り直す。失敗しても握りつぶす
    /// (回復の可否に関わらず、呼び出し元は元の 409 を処理するため)。
    private func recover() async {
        guard let lastBundleID else { return }
        _ = try? await base.activate(bundleID: lastBundleID)
    }

    /// XCTest の a11y サーバが一時的に落ちると、ツリー走査が
    /// 「Error getting main window kAXErrorAPIDisabled」(500)で失敗する。
    /// **同時刻に全レーンで一斉に出る**(ある回に6件・別の回にも7件の塊。
    /// 19件すべてクラスタ)ので**環境要因**で、数秒で復旧する。
    /// アプリ側の問題ではないため、失敗として返すと調査が明後日の方向へ行く
    public static func isAccessibilityTemporarilyDown(_ error: Error) -> Bool {
        guard case DriverError.badResponse(let status, let body) = error, status == 500 else {
            return false
        }
        return body.contains("kAXErrorAPIDisabled")
    }

    /// 復旧待ちの刻み(秒)。クラスタは実測で最長 5 秒なので、合計 6 秒まで粘る。
    /// **読み取りにしか使わない**(下記)ので、粘っても副作用は無い
    private static let accessibilityRetryDelays: [Double] = [1, 2, 3]

    /// **読み取り(snapshot/screenshot)だけ**この待ちを入れる。書き込み(tap/type 等)は
    /// 「撃つ前に落ちた」と断定できないので再試行しない —— 二重実行を作らない方を選ぶ
    /// (DriverError.isDefiniteDeliveryFailure と同じ判断)
    private func withAccessibilityRetry<T>(_ operation: () async throws -> T) async throws -> T {
        for delay in Self.accessibilityRetryDelays {
            do {
                return try await operation()
            } catch {
                guard Self.isAccessibilityTemporarilyDown(error) else { throw error }
                pendingOutageNote = "the accessibility server was momentarily unavailable"
                    + " (kAXErrorAPIDisabled); retried the read"
                try? await Task.sleep(for: .seconds(delay))
            }
        }
        return try await operation()
    }

    /// ref を使わない操作向け: 409 なら1回だけ回復+再試行する。
    /// **張り直す相手が分からないとき(まだ launch していない)は、素の 409 を返さず
    /// 何をすべきかを返す** —— ブリッジ側の 409 本文は「ランナーが再起動したかもしれない」で、
    /// 実際には「まだアプリを起動していない」ときにも出る。MCP で最初に ft_snapshot を
    /// 撃つとこれを踏むので(iPhone 実機で確認)、原因の取り違えを防ぐ
    /// `isRead` = 読み(snapshot・照会)。読みは `beginOperation` を呼ばない(読みが控えた撃ち直しを次の操作へ渡す前に消さない)
    private func withRecovery<T>(isRead: Bool = false, _ operation: () async throws -> T) async throws -> T {
        if !isRead { beginOperation() }
        do {
            return try await operation()
        } catch {
            guard isSessionLost(error) else { throw error }
            if lastBundleID == nil {
                guard await attachToOpenedApp() else { throw noSessionError() }
                return try await operation()
            }
            if let dead = await appNotRunningMessage() { throw DriverError.badResponse(status: 409, body: dead) }
            await recover()
            return try await operation()
        }
    }

    /// a11y の一時停止で読みを撃ち直した事実の受け渡し。撃ち直すのは読み(snapshot・screenshot)だけで、読みはステップの解決に使われ
    /// 注記はその後の操作の直後に読まれる。だから読みは `pendingOutageNote` に控え、**次の操作の頭で `outageNote` へ移す**
    /// (その操作に付く)。その次の操作の頭で `outageNote` は消える = 後の注記の無い操作(pressEnter・座標 tap 等)へ持ち越さない
    private var pendingOutageNote: String?
    private var outageNote: String?
    /// throw する操作(読みの表を除く)はすべて、`withRecovery`(isRead なし)を通すかこれを頭で呼ぶ
    /// (AccessibilityOutageRetryTests.testEveryThrowingOperationBeginsAnOperation が走査で守る)
    private func beginOperation() {
        outageNote = pendingOutageNote
        pendingOutageNote = nil
    }

    public func status() async throws -> StatusResponse { try await base.status() }
    @discardableResult
    public func install(packagePath: String) async throws -> String? {
        beginOperation(); return try await base.install(packagePath: packagePath)
    }
    public func uninstall(bundleID: String) async throws { beginOperation(); try await base.uninstall(bundleID: bundleID) }
    // install と同じくセッション不要の host 側操作なので回復なしで素通し
    public func clearAppData(bundleID: String) async throws { beginOperation(); try await base.clearAppData(bundleID: bundleID) }
    // simctl/devicectl 経由で /session を経ないため 409(セッション消失)を踏まない。install と同じ扱い
    // 宛先のアプリが**前面に居ると観測できたら**張り直す相手として覚える(terminate の後の openURL は OS がアプリを起こすが、ランナーの
    // セッションは無いまま = 覚えないと次の照会が「launch せよ」で赤になり、従うと着地した画面を捨てる)。宛先を無条件に覚えない ——
    // 実機の run はプロセスの有無を答えられず(appIsRunning = nil)、URL が別のアプリへ開いたとき回復の activate がアプリを冷間起動する
    public func openURL(_ url: String, bundleID: String?) async throws {
        // openURL はアプリを起こしうる(撃った後の前面照会は起動途中で false になりうる)ので、撃った時点で「止めたまま」の断言を下ろす。
        // 失敗で投げても届いたか分からない。止めた事実を言えるのは、止めた後に起こしうる操作が無かったときだけ
        beginOperation()
        defer { stoppedBySession = false }
        let clock = ContinuousClock()
        let start = clock.now
        try await base.openURL(url, bundleID: bundleID)
        guard let bundleID, lastBundleID == nil else { return }
        let answer: String
        do {
            let foreground = try await base.isAppForeground(bundleID: bundleID)
            if foreground { lastBundleID = bundleID }
            answer = foreground ? "true" : "false"
        } catch {
            answer = "an error"
        }
        // 覚えなかった回の事実(次の「launch せよ」の文に載せる)。覚えた回は張り直せるので残さない
        let ms = Int((clock.now - start) / .milliseconds(1))
        openURLPendingBundleID = lastBundleID == nil ? bundleID : nil
        openURLUnattached = lastBundleID == nil
            ? "after openURL to \(bundleID), the check whether it was in the foreground (\(ms)ms after the URL was sent) answered \(answer),"
                + " so this session did not attach to it"
            : nil
    }
    /// openURL の後に前面と確かめられず張らなかった事実(`noSessionError` の文に添える)。launch / activate / attach で消える
    private var openURLUnattached: String?
    public func addMedia(path: String) async throws { beginOperation(); try await base.addMedia(path: path) }
    public func acknowledgeOpenURLConsentIfPresent(bundleID: String, url: String) async {
        await base.acknowledgeOpenURLConsentIfPresent(bundleID: bundleID, url: url)
    }
    // /appstate はセッション不要の読み取りなので withRecovery を挟まず素通し(install と同じ扱い)
    public func isAppForeground(bundleID: String) async throws -> Bool {
        return try await base.isAppForeground(bundleID: bundleID)
    }
    public func foregroundAppID() async -> Probe<String> { await base.foregroundAppID() }
    public func systemAlert() async -> Probe<SystemAlertProbeResponse> { await base.systemAlert() }
    public func systemUITree() async -> Probe<SnapshotResponse> { await base.systemUITree() }
    public func systemUICovering() async -> Probe<SystemUICoveringResponse> { await base.systemUICovering() }
    /// a11y の一時停止で撃ち直したことは**必ず見せる**(黙って遅くなるだけだと、
    /// 8 秒級の遅れの理由が読めない)。base の注記と**両方載せる**(片方を選ぶと他方の事実が消える)
    public var lastActionNote: String? {
        // 控え(pendingOutageNote)は載せない: 読みの後のステップと次の操作の2箇所に同じ撃ち直しが出る。読みの撃ち直しは次の操作で1回だけ言う
        let notes = [base.lastActionNote, outageNote].compactMap { $0 }
        return notes.isEmpty ? nil : notes.joined(separator: " / ")
    }
    public var lastBackCrossedTappables: Bool { base.lastBackCrossedTappables }
    public var reachedEdgeOnLastSwipe: Bool? { base.reachedEdgeOnLastSwipe }
    public var lastTapHitAreaMiss: TapHitAreaMiss? { base.lastTapHitAreaMiss }
    public var lastTapDelivery: TapDelivery? { base.lastTapDelivery }
    public func tapProbe(x: Double, y: Double) async -> TapProbeResponse? { await base.tapProbe(x: x, y: y) }
    public func touchLands(x: Double, y: Double, refs: [Int]) async -> TouchLandsResponse? {
        await base.touchLands(x: x, y: y, refs: refs)
    }
    public func pageFocus(_ request: PageFocusRequest) async -> PageFocusAnswer? { await base.pageFocus(request) }
    public func webPageEdge(toward finger: FTSwipeDirection, motionSeconds: Double) async -> WebPageEdgeReply? { await base.webPageEdge(toward: finger, motionSeconds: motionSeconds) }
    public func semanticsOrder() async -> SemanticsOrderResponse? { await base.semanticsOrder() }
    public func inAppApplicationState() async -> String? { await base.inAppApplicationState() }
    public func inAppBackGesture() async -> BackGestureFactsResponse? { await base.inAppBackGesture() }
    public func inAppDisplayReport() async -> InAppDisplayReport? { await base.inAppDisplayReport() }
    public var lastLaunchTiming: LaunchTiming? { base.lastLaunchTiming }

    public func launch(bundleID: String) async throws {
        beginOperation()
        try await base.launch(bundleID: bundleID)
        lastBundleID = bundleID
        stoppedBySession = false
        openURLUnattached = nil
        openURLPendingBundleID = nil
    }

    public func activate(bundleID: String) async throws {
        beginOperation()
        try await base.activate(bundleID: bundleID)
        lastBundleID = bundleID
        stoppedBySession = false
        openURLUnattached = nil
        openURLPendingBundleID = nil
    }

    public func attach(bundleID: String) async throws {
        beginOperation()
        try await base.attach(bundleID: bundleID)
        lastBundleID = bundleID
        stoppedBySession = false
        openURLUnattached = nil
        openURLPendingBundleID = nil
    }

    public func openAppSwitcher() async throws { try await withRecovery { try await base.openAppSwitcher() } }
    public func home() async throws { try await withRecovery { try await base.home() } }
    public func back() async throws { try await withRecovery { try await base.back() } }
    public func snapshot() async throws -> SnapshotResponse {
        normalizedWrapperScroll(
            try await withAccessibilityRetry { try await self.withRecovery(isRead: true) { try await self.base.snapshot() } })
    }
    /// bypassingCache 版の素通し(既定実装に任せるとフラグが落ちて最内へ届かない。
    /// SnapshotCacheBypassForwardingTests がラッパー全体でこれを守る)
    /// **転送必須**(既定実装 nil に落ちると、ラッパー越しでは常に「答えられない」になる。
    /// AppDriver.hittable の doc と AppDriverDefaultDispatchTests 参照)
    public func hitTest(ref: Int) async throws -> HitTestAnswer {
        try await withRecovery(isRead: true) { try await self.base.hitTest(ref: ref) }
    }
    public func hitTestWithPoint(ref: Int) async throws -> HitTestDetail {
        try await withRecovery(isRead: true) { try await self.base.hitTestWithPoint(ref: ref) }
    }

    /// **転送必須**。throw しない照会なので回復は掛けない(失敗は nil = 答えられない)
    public func elementRenderer(ref: Int) async -> String? { await base.elementRenderer(ref: ref) }

    /// **転送必須**(同上)。照会の失敗は `.unavailable` で返るので回復(withRecovery)は掛けない
    public func hitTest(query: HitTestQuery) async -> HitTestAnswer {
        await base.hitTest(query: query)
    }
    public func hitTestWithPoint(query: HitTestQuery) async -> HitTestDetail {
        await base.hitTestWithPoint(query: query)
    }

    public func observationSnapshot() async throws -> SnapshotResponse {
        try await withRecovery(isRead: true) { try await self.base.observationSnapshot() }
    }

    public func snapshot(bypassingCache: Bool) async throws -> SnapshotResponse {
        normalizedWrapperScroll(try await withAccessibilityRetry {
            try await self.withRecovery(isRead: true) { try await self.base.snapshot(bypassingCache: bypassingCache) }
        })
    }

    /// RN の ScrollView/FlatList ラッパー分離を畳む(SnapshotDedupe.wrapperScrollMerge 参照)。
    /// **自前描画(compose / flutter)と判っているアプリには掛けない**(InAppDriver と同じ扱い)。
    /// 判らなければ掛ける(パターンが狭く、ビューを持つ系以外では実質 no-op)。問い合わせは静的な控え
    /// (同じプロセスで run / MCP が先に解いた答え・台帳)だけ —— udid を渡さないので simctl は撃たない
    private func normalizedWrapperScroll(_ response: SnapshotResponse) -> SnapshotResponse {
        if let bundleID = response.sessionBundleID,
           AppUIFrameworkQuery.staticAnswer(for: .init(platform: "ios", bundleID: bundleID, appPath: nil,
                                                       udid: nil, physical: false)).framework?.isSelfRendered == true {
            return response
        }
        var response = response
        response.elements = SnapshotDedupe.wrapperScrollMerge(response.elements)
        return response
    }
    /// **転送必須**(既定実装に任せると最内のブリッジ接続へ届かず、上げたつもりで 120 のまま)
    public func raiseElementLimitOnNextSnapshot(_ max: Int?) {
        base.raiseElementLimitOnNextSnapshot(max)
    }
    public var supportsCacheBypass: Bool { base.supportsCacheBypass }
    public var treeLagsBehindMotion: Bool { base.treeLagsBehindMotion }
    public var pointScale: Double { base.pointScale }
    public var verifiesTypedText: Bool { base.verifiesTypedText }
    public var retapsFocusedFieldWithoutPriorTap: Bool { base.retapsFocusedFieldWithoutPriorTap }
    public var clearsEmptyFieldWhileTyping: Bool { base.clearsEmptyFieldWhileTyping }
    public var tapsWithSystemTouch: Bool { base.tapsWithSystemTouch }
    public func backGestureEdgeWidths() async -> (left: Double, right: Double, bottom: Double)? {
        await base.backGestureEdgeWidths()
    }
    public func backGestureBandReadFailure() -> String? { base.backGestureBandReadFailure() }
    public func tap(x: Double, y: Double) async throws { try await withRecovery { try await base.tap(x: x, y: y) } }
    public func swipe(_ direction: FTSwipeDirection) async throws {
        try await withRecovery { try await base.swipe(direction) }
    }
    /// 用途つき版の素通し(FastLaunchDriver の注記と同じ理由)
    public func swipe(_ direction: FTSwipeDirection, intent: FTSwipeIntent,
                      path: FTSwipePath?) async throws {
        try await withRecovery { try await base.swipe(direction, intent: intent, path: path) }
    }

    public func drag(fromX: Double, fromY: Double, toX: Double, toY: Double,
                     pressSeconds: Double, durationSeconds: Double) async throws {
        try await withRecovery {
            try await base.drag(fromX: fromX, fromY: fromY, toX: toX, toY: toY,
                                pressSeconds: pressSeconds, durationSeconds: durationSeconds)
        }
    }

    public func press(x: Double, y: Double, duration: Double) async throws {
        try await withRecovery { try await base.press(x: x, y: y, duration: duration) }
    }

    public func hold(x: Double, y: Double, duration: Double) async throws {
        try await withRecovery { try await base.hold(x: x, y: y, duration: duration) }
    }

    public func doubleTap(x: Double, y: Double) async throws {
        try await withRecovery { try await base.doubleTap(x: x, y: y) }
    }

    public func pinch(frame: FTRect?, identifier: String?, scale: Double,
                      durationSeconds: Double) async throws {
        try await withRecovery {
            try await base.pinch(frame: frame, identifier: identifier, scale: scale,
                                 durationSeconds: durationSeconds)
        }
    }

    public func setPickerValue(ref: Int, frame: FTRect, identifier: String?, currentValue: String?,
                               value: String) async throws -> PickerValueOutcome {
        try await withRecovery {
            try await base.setPickerValue(ref: ref, frame: frame, identifier: identifier,
                                          currentValue: currentValue, value: value)
        }
    }

    public func setSliderValue(ref: Int?, frame: FTRect, area: FTRect, identifier: String?, currentValue: String?,
                               value: Double) async throws -> SliderValueOutcome {
        try await withRecovery {
            try await base.setSliderValue(ref: ref, frame: frame, area: area, identifier: identifier,
                                          currentValue: currentValue, value: value)
        }
    }

    public func gesture(_ request: GestureRequest) async throws {
        try await withRecovery { try await base.gesture(request) }
    }

    /// 回復を挟まず素通し: 全画面の撮影はセッション不要(409 を出さない)で、
    /// 回復の activate は待っている画面(キーボード・アラート)を動かしうる
    public func waitForSettle(_ request: WaitForSettleRequest,
                              timeoutSeconds: Double) async throws -> WaitForSettleResponse {
        return try await base.waitForSettle(request, timeoutSeconds: timeoutSeconds)
    }

    public func fetchResponseObservation(firstDownTimeMs: Int) async throws -> ResponseObservation {
        return try await base.fetchResponseObservation(firstDownTimeMs: firstDownTimeMs)
    }

    public func stopResponseObservation() async throws {
        try await base.stopResponseObservation()
    }

    public func prepareResponseMeasurement(quietMs: Int, timeoutMs: Int, observeMs: Int) async throws -> ResponsePrepareResult {
        return try await base.prepareResponseMeasurement(quietMs: quietMs, timeoutMs: timeoutMs, observeMs: observeMs)
    }

    public func collectResponseMeasurement() async throws -> ResponseCollectResult {
        return try await base.collectResponseMeasurement()
    }

    public func rotate(to orientation: FTOrientation) async throws -> FTOrientation {
        try await withRecovery { try await base.rotate(to: orientation) }
    }

    public func restoreOrientationIfNeeded() async throws {
        try await withRecovery { try await base.restoreOrientationIfNeeded() }
    }
    public func settleAfterRotation(to orientation: FTOrientation) async throws { beginOperation(); try await base.settleAfterRotation(to: orientation) }
    public func consumeRotationUnconfirmed() -> String? { base.consumeRotationUnconfirmed() }
    /// セッション不要(端末の状態)なので回復を挟まない(home と同じ)
    public func setHingeAngle(degrees: Double) async throws { beginOperation(); try await base.setHingeAngle(degrees: degrees) }
    public func foldObservation() async -> FoldObservation? { await base.foldObservation() }
    public func continueAfterFold() async { await base.continueAfterFold() }

    public func screenshot() async throws -> Data {
        try await withAccessibilityRetry { try await self.withRecovery(isRead: true) { try await self.base.screenshot() } }
    }
    // ref を使わない(フォーカス中要素へ作用する)ので tap(x:y:) と同じ扱い: 1回だけ回復+再試行する
    public func pressEnter() async throws { try await withRecovery { try await base.pressEnter() } }
    // ref を取らず古びる状態も無いので withRecovery でよい(clearInput 側の recoverAndRethrow は不要)
    public func hideKeyboard() async throws { try await withRecovery { try await base.hideKeyboard() } }
    public func hideKeyboardIfShown() async throws -> Bool { try await withRecovery { try await base.hideKeyboardIfShown() } }
    /// terminate 後は回復対象にしない。ブリッジ側 handleTerminate も app=nil にするため以降は 409 に
    /// なるが、これは「意図してセッションを終わらせた」状態であって復旧すべき障害ではない。
    /// ここで lastBundleID を残すと、次の snapshot が activate で**アプリを勝手に起動し直し**、
    /// 明示的な terminateApp を黙って打ち消してしまう。
    /// **409(アプリが既に落ちてセッションが無い)で失敗しても控えを消す** —— 残すと次の読みの回復が、止めようとしたアプリを
    /// activate で起こし直す。届いたか分からない失敗(時間切れ・接続断)では消さない(アプリが生きていれば回復が要る)
    ///
    /// **このセッションが terminate を撃って以後 launch / activate / attach していないなら、続く terminate の 409 は no-op の成功**
    /// (止めたアプリをもう一度止める = 何も起きない。ランナーはセッションを失っているので 409 を返すが、止める相手が
    /// 既に居ないのは自分の記録で確定している)。それ以外の 409(起動中のアプリへ撃った・launch の記録が無い)は従来どおり呼び手へ返す
    public func terminate() async throws {
        beginOperation()
        let alreadyStoppedBySession = stoppedBySession
        do {
            try await base.terminate()
        } catch {
            if case DriverError.badResponse(409, _) = error {
                lastBundleID = nil
                if alreadyStoppedBySession { return }
            }
            throw error
        }
        lastBundleID = nil
        stoppedBySession = true
        openURLUnattached = nil
        openURLPendingBundleID = nil
    }

    // ref を使う操作は再試行禁止(冒頭コメント参照)。409 はセッションだけ張り直した上で
    // 文言を差し替えて再スローする。次のステップの snapshot から ref が振り直され復帰できる。
    public func tap(ref: Int) async throws {
        beginOperation()
        do {
            try await base.tap(ref: ref)
        } catch {
            try await recoverAndRethrow(error)
        }
    }

    public func type(ref: Int?, text: String) async throws {
        beginOperation()
        do {
            try await base.type(ref: ref, text: text)
        } catch {
            // 500(XCTest の失敗)の後でアプリのプロセスが居ないと確かめられたら、その事実を添える。
            // 打鍵のどこまで届いたかは分からないので、撃ち直しは勧めない
            if case DriverError.badResponse(500, let body) = error, let dead = await appDiedFact() {
                throw DriverError.badResponse(status: 500, body: body + " — " + dead)
            }
            try await recoverAndRethrow(error)
        }
    }

    /// アプリのプロセスが居ないと確かめられたときだけ非 nil(判定できない・居るは nil)
    func appDiedFact() async -> String? {
        guard let appIsRunning, let lastBundleID, await appIsRunning(lastBundleID) == false else { return nil }
        return "the app \(lastBundleID) is no longer running; it ended during or before this type,"
            + " so some of the text may have been typed. Read the screen before typing again"
    }

    public func clearInput(ref: Int?) async throws {
        beginOperation()
        do {
            try await base.clearInput(ref: ref)
        } catch {
            try await recoverAndRethrow(error)
        }
    }

    public func press(ref: Int, duration: Double) async throws {
        beginOperation()
        do {
            try await base.press(ref: ref, duration: duration)
        } catch {
            try await recoverAndRethrow(error)
        }
    }

    /// launch 前・terminate 後の「セッションが無い」(`withRecovery` と `recoverAndRethrow` の共通文)
    static let noSessionMessage = "the XCUITest runner has no session: the app has not been launched from this"
        + " session yet (or it was terminated). Launch it first"
        + " (DSL: launchApp / MCP: ft_launch / CLI: fleetest launch <bundle-id>)"

    /// セッションが無いときの投げ物。**このセッションが terminate で止めた後**は、まだ launch していない形(409 = driver-error)ではなく
    /// 「止めた」事実を case で言う(`StoppedAppRefusal` = failureKind app-stopped-by-session。文言の一致で決めない = DR-1)。
    /// Android の止めた後と同じ扱いにそろえる(select は呼び手が空要素に畳み、次の検証がこの失敗で赤になる)
    private func noSessionError() -> Error {
        if stoppedBySession {
            return StoppedAppRefusal(message: Self.stoppedBySessionMessage)
        }
        return DriverError.badResponse(status: 409, body: Self.noSessionMessage + (openURLUnattached.map { " (\($0))" } ?? ""))
    }

    static let stoppedBySessionMessage = "the app under test is not running — this session stopped it with terminate, so this step did not read or"
        + " touch it. Launch it again first (DSL: launchApp / MCP: ft_launch / CLI: fleetest launch <bundle-id>)"

    private func recoverAndRethrow(_ error: Error) async throws -> Never {
        guard isSessionLost(error) else { throw error }
        // launch 前(lastBundleID なし)は張り直す相手が分からない。実際に張り直したときだけ
        // 「復帰します」と言う(していないのに言うと切り分けを誤らせる)。
        if let dead = await appNotRunningMessage() { throw DriverError.badResponse(status: 409, body: dead) }
        // launch 前・terminate 後は「ランナーが再起動した」と言う根拠が無い(ブリッジの PID は変わっていない)。
        // 他の操作(withRecovery)と同じ事実を言う
        if lastBundleID == nil {
            guard let opened = openURLPendingBundleID, await attachToOpenedApp() else { throw noSessionError() }
            // 張り直したのではなく初めて張った(ランナーの再起動を言う根拠は無い)
            throw DriverError.badResponse(status: 409, body:
                "this session had not attached yet to \(opened), which the earlier openURL opened (it was not in the foreground"
                + " when the URL was sent); it is attached now. This step is not retried: whatever it targeted was read"
                + " before the session was attached")
        }
        await recover()
        throw DriverError.badResponse(status: 409, body:
            "the XCUITest runner session was lost (the runner may have restarted). "
            + "The session was re-established; the next step recovers. "
            // DSL と MCP の両方がこの層を通る(呼び方は両方を併記する)。ref 無しの操作
            // (フォーカス中の欄への type / clearInput)もここへ来るので「its ref」と言い切らない
            + "This step is not retried: whatever it targeted was read from the lost session's tree")
    }
}
