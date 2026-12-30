// launch(bundleID:) 前にインストール済みか検査する AppDriver ラッパー(CoreSimulator 直叩き優先・
// 利用不能なら simctl get_app_container)。未インストールのまま launch すると XCUITest ランナーの
// main queue がハングする(~45s → ランナー死亡)ため、その場合は launch を呼ばず即座にエラーで中断する。

import Foundation
import FTCore

public enum LaunchPreflightError: Error, LocalizedError {
    case appNotInstalled(bundleID: String, udid: String)
    /// simctl を実行できなかった(xcrun 不在・spawn 失敗等)。未インストールとは区別する
    /// (「インストールされていません」と誤診断してユーザーを誤誘導しないため)
    case checkFailed(bundleID: String, detail: String)

    public var errorDescription: String? {
        switch self {
        case .appNotInstalled(let bundleID, let udid):
            return "app \(bundleID) is not installed on the simulator (\(udid))"
                + " (launching while uninstalled hangs the XCUITest runner, so the preflight aborts). "
                + "Check the install via the run profile (appPath + autoInstall in apps/<name>.json). "
        case .checkFailed(let bundleID, let detail):
            return "could not run the install preflight (simctl get_app_container) for app \(bundleID)"
                + " (whether it is installed is unknown). Check the Xcode command-line tools: \(detail)"
        }
    }
}

extension LaunchPreflightError: StepFailureKindProviding {
    /// checkFailed は**入っているか分からない**ので名乗らない(nil = 言えない)
    public var stepFailureKind: StepFailureKind? {
        switch self {
        case .appNotInstalled: return .appNotInstalled
        case .checkFailed: return nil
        }
    }
}

public final class LaunchPreflightDriver: AppDriver {
    private let base: AppDriver
    private let udid: String
    private var confirmedInstalled: Set<String> = []

    public init(base: AppDriver, udid: String) {
        self.base = base
        self.udid = udid
    }

    /// preflight は simctl 依存。**実機・udid 不明では包まない**(包むと launch / activate が必ず
    /// 「not installed on the simulator」で失敗する)。XCUITest ランナーを駆る経路は全部これを通す
    public static func wrapping(_ base: AppDriver, udid: String?, physical: Bool) -> AppDriver {
        guard !physical, let udid else { return base }
        return LaunchPreflightDriver(base: base, udid: udid)
    }

    public func status() async throws -> StatusResponse { try await base.status() }
    @discardableResult
    public func install(packagePath: String) async throws -> String? { try await base.install(packagePath: packagePath) }
    public func uninstall(bundleID: String) async throws { try await base.uninstall(bundleID: bundleID) }
    public func clearAppData(bundleID: String) async throws { try await base.clearAppData(bundleID: bundleID) }
    public func openURL(_ url: String, bundleID: String?) async throws {
        try await base.openURL(url, bundleID: bundleID)
    }
    public func addMedia(path: String) async throws { try await base.addMedia(path: path) }
    public func acknowledgeOpenURLConsentIfPresent(bundleID: String, url: String) async {
        await base.acknowledgeOpenURLConsentIfPresent(bundleID: bundleID, url: url)
    }
    public func isAppForeground(bundleID: String) async throws -> Bool {
        try await base.isAppForeground(bundleID: bundleID)
    }
    public func foregroundAppID() async -> Probe<String> { await base.foregroundAppID() }
    public func systemAlert() async -> Probe<SystemAlertProbeResponse> { await base.systemAlert() }
    public func systemUITree() async -> Probe<SnapshotResponse> { await base.systemUITree() }
    public func systemUICovering() async -> Probe<SystemUICoveringResponse> { await base.systemUICovering() }
    public var lastActionNote: String? { base.lastActionNote }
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
        try ensureInstalled(bundleID: bundleID)
        try await base.launch(bundleID: bundleID)
    }

    // activate も launch と同じ /session を叩くため、未インストール時のランナーハングは同経路
    public func activate(bundleID: String) async throws {
        try ensureInstalled(bundleID: bundleID)
        try await base.activate(bundleID: bundleID)
    }

    /// **門を通さない** —— attach は前面確認だけで launch を撃たないので、この型が防いでいる
    /// 「未インストールの launch でランナーが 60 秒ハング」は起きない
    public func attach(bundleID: String) async throws { try await base.attach(bundleID: bundleID) }

    private func ensureInstalled(bundleID: String) throws {
        if confirmedInstalled.contains(bundleID) { return }
        // 判定は `InstalledAppCheck.simulatorInstallVerdict(udid:)` の1箇所(MCP の ft_launch の門と共有)。
        // 順序は CoreSimulator 直叩き → devicectl → simctl(サンドボックスの子は直叩きできない = FT_SIMULATOR_CONTROL=simctl)
        switch InstalledAppCheck.simulatorInstallVerdict(udid: udid, bundleID: bundleID) {
        case .installed:
            confirmedInstalled.insert(bundleID)
        case .notInstalled:
            throw LaunchPreflightError.appNotInstalled(bundleID: bundleID, udid: udid)
        case .unknown(let detail):
            throw LaunchPreflightError.checkFailed(bundleID: bundleID, detail: detail)
        }
    }
    public func openAppSwitcher() async throws { try await base.openAppSwitcher() }
    public func home() async throws { try await base.home() }
    public func snapshot() async throws -> SnapshotResponse { try await base.snapshot() }
    /// bypassingCache 版の素通し(既定実装に任せるとフラグが落ちて最内へ届かない。
    /// SnapshotCacheBypassForwardingTests がラッパー全体でこれを守る)
    /// **転送必須**(既定実装 nil に落ちると、ラッパー越しでは常に「答えられない」になる。
    /// AppDriver.hittable の doc と AppDriverDefaultDispatchTests 参照)
    public func hitTest(ref: Int) async throws -> HitTestAnswer {
        try await base.hitTest(ref: ref)
    }
    public func hitTestWithPoint(ref: Int) async throws -> HitTestDetail {
        try await base.hitTestWithPoint(ref: ref)
    }

    /// **転送必須**(同上)
    public func elementRenderer(ref: Int) async -> String? { await base.elementRenderer(ref: ref) }

    /// **転送必須**(同上)
    public func hitTest(query: HitTestQuery) async -> HitTestAnswer {
        await base.hitTest(query: query)
    }
    public func hitTestWithPoint(query: HitTestQuery) async -> HitTestDetail {
        await base.hitTestWithPoint(query: query)
    }

    public func observationSnapshot() async throws -> SnapshotResponse { try await base.observationSnapshot() }
    public func snapshot(bypassingCache: Bool) async throws -> SnapshotResponse {
        try await base.snapshot(bypassingCache: bypassingCache)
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
    public func tap(ref: Int) async throws { try await base.tap(ref: ref) }
    public func tap(x: Double, y: Double) async throws { try await base.tap(x: x, y: y) }
    public func type(ref: Int?, text: String) async throws { try await base.type(ref: ref, text: text) }
    public func pressEnter() async throws { try await base.pressEnter() }
    public func clearInput(ref: Int?) async throws { try await base.clearInput(ref: ref) }
    public func hideKeyboard() async throws { try await base.hideKeyboard() }
    public func hideKeyboardIfShown() async throws -> Bool { try await base.hideKeyboardIfShown() }
    public func back() async throws { try await base.back() }
    public func swipe(_ direction: FTSwipeDirection) async throws { try await base.swipe(direction) }
    /// 用途つき版の素通し(FastLaunchDriver の注記と同じ理由)
    public func swipe(_ direction: FTSwipeDirection, intent: FTSwipeIntent,
                      path: FTSwipePath?) async throws {
        try await base.swipe(direction, intent: intent, path: path)
    }

    public func drag(fromX: Double, fromY: Double, toX: Double, toY: Double,
                     pressSeconds: Double, durationSeconds: Double) async throws {
        try await base.drag(fromX: fromX, fromY: fromY, toX: toX, toY: toY,
                            pressSeconds: pressSeconds, durationSeconds: durationSeconds)
    }

    public func doubleTap(x: Double, y: Double) async throws {
        try await base.doubleTap(x: x, y: y)
    }

    public func pinch(frame: FTRect?, identifier: String?, scale: Double,
                      durationSeconds: Double) async throws {
        try await base.pinch(frame: frame, identifier: identifier, scale: scale,
                             durationSeconds: durationSeconds)
    }

    public func setPickerValue(ref: Int, frame: FTRect, identifier: String?, currentValue: String?,
                               value: String) async throws -> PickerValueOutcome {
        try await base.setPickerValue(ref: ref, frame: frame, identifier: identifier,
                                      currentValue: currentValue, value: value)
    }

    public func setSliderValue(ref: Int?, frame: FTRect, area: FTRect, identifier: String?, currentValue: String?,
                               value: Double) async throws -> SliderValueOutcome {
        try await base.setSliderValue(ref: ref, frame: frame, area: area, identifier: identifier,
                                      currentValue: currentValue, value: value)
    }

    public func gesture(_ request: GestureRequest) async throws { try await base.gesture(request) }

    public func waitForSettle(_ request: WaitForSettleRequest,
                              timeoutSeconds: Double) async throws -> WaitForSettleResponse {
        try await base.waitForSettle(request, timeoutSeconds: timeoutSeconds)
    }

    public func fetchResponseObservation(firstDownTimeMs: Int) async throws -> ResponseObservation {
        try await base.fetchResponseObservation(firstDownTimeMs: firstDownTimeMs)
    }

    public func stopResponseObservation() async throws {
        try await base.stopResponseObservation()
    }

    public func prepareResponseMeasurement(quietMs: Int, timeoutMs: Int, observeMs: Int) async throws -> ResponsePrepareResult {
        try await base.prepareResponseMeasurement(quietMs: quietMs, timeoutMs: timeoutMs, observeMs: observeMs)
    }

    public func collectResponseMeasurement() async throws -> ResponseCollectResult {
        try await base.collectResponseMeasurement()
    }

    public func rotate(to orientation: FTOrientation) async throws -> FTOrientation {
        try await base.rotate(to: orientation)
    }

    public func restoreOrientationIfNeeded() async throws { try await base.restoreOrientationIfNeeded() }
    public func settleAfterRotation(to orientation: FTOrientation) async throws { try await base.settleAfterRotation(to: orientation) }
    public func consumeRotationUnconfirmed() -> String? { base.consumeRotationUnconfirmed() }
    public func setHingeAngle(degrees: Double) async throws { try await base.setHingeAngle(degrees: degrees) }
    public func foldObservation() async -> FoldObservation? { await base.foldObservation() }
    public func continueAfterFold() async { await base.continueAfterFold() }

    public func press(ref: Int, duration: Double) async throws {
        try await base.press(ref: ref, duration: duration)
    }

    public func press(x: Double, y: Double, duration: Double) async throws {
        try await base.press(x: x, y: y, duration: duration)
    }

    public func hold(x: Double, y: Double, duration: Double) async throws {
        try await base.hold(x: x, y: y, duration: duration)
    }

    public func screenshot() async throws -> Data { try await base.screenshot() }
    public func terminate() async throws { try await base.terminate() }
}
