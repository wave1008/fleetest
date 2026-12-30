import XCTest
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers
@testable import FTCore

// StepExecutorTests 用の共有テストダブル(CallLog / FakeAppDriver / 各種 ReplayDelegate)


/// primary/fallback 2 台の FakeAppDriver 間で呼び出し順序を検証するための共有ログ
/// (StepExecutor は 1 タスク内で順に await するだけなので単純な配列で十分)
final class CallLog {
    var entries: [String] = []
}

/// snapshot() はスクリプト可能(呼び出し回数ごとの要素列。列を使い切ったら最後の要素を繰り返す)。
/// tap/type/press 等その他のメソッドは記録するだけで何もしない
final class FakeAppDriver: AppDriver {
    let name: String
    let log: CallLog
    var snapshotElements: [[ElementInfo]]
    /// snapshotElements と同じ「呼び出し回数ぶんの列(尽きたら最後を繰り返す)」規約で
    /// SnapshotResponse.keyboardShown を差し替える(keyboardShown/keyboardNotShown の
    /// poll-until-state-change 検証用)。nil のままなら常に nil(非表示扱い)
    var keyboardShownFrames: [Bool]?
    /// 同じ規約(尽きたら最後を繰り返す)で screenshot() の戻り値を差し替える。
    /// nil のままなら空 Data(= BlankFrameDetector はデコードできず「白ではない」を返す)
    var screenshots: [Data]?
    private(set) var snapshotCallCount = 0
    /// 前面のアプリ名の答え(既定 = 答えない。Android の経路を試すときだけ値を入れる = `DriverAnswers.android`)
    var foregroundAppIDAnswer: Probe<String> = .notAnswerable
    func foregroundAppID() async -> Probe<String> {
        log.entries.append("\(name).foregroundAppID")
        return foregroundAppIDAnswer
    }
    /// シェードが入力フォーカスを持つかの答え(既定 = 答えない)
    var systemUIHoldsInputFocusAnswer: Probe<Bool> = .notAnswerable
    func systemUIHoldsInputFocus() async -> Probe<Bool> { systemUIHoldsInputFocusAnswer }
    /// このドライバでキャッシュ迂回が意味を持つか(既定は AppDriver の既定実装と同じ false)。
    /// bypassesCache の真理値表の検証で切り替える
    var bypassSupported = false
    /// `backGestureBandReadFailure()` の答え(既定 nil = 理由を言えない)
    var backGestureBandReadFailureAnswer: String?
    func backGestureBandReadFailure() -> String? { backGestureBandReadFailureAnswer }
    /// 迂回付きで撮られた回数(素取得と区別する)
    private(set) var bypassedSnapshotCount = 0
    /// 非 nil なら type(ref:text:) がこのエラーを throw する(409 リアクティブ切替の検証用)
    var typeError: Error?
    /// 先頭から順に、その回の type だけが throw する
    var typeErrors: [Error] = []
    /// 非 nil なら swipe/press がこのエラーを throw する(501 ジェスチャ切替の検証用)
    var swipeError: Error?
    var pressError: Error?
    /// 非 nil なら rotate がこのエラーを throw する(iPad の in-app 501 → XCUITest の検証用)
    var rotateError: Error?
    /// rotate が受け取った向きのうち、先頭からこの回数ぶんは画面に反映しない(回ったと答えて木は旧向きのまま = 実害の形)
    var rotatesIgnored = 0
    private(set) var rotateCallCount = 0
    /// 画面(snapshot.screen)の向き。rotate が反映したときだけ変わる
    var screenOrientation: FTOrientation = .portrait
    /// 指定すると画面の寸法をこれに固定する(画像の照合など、絵と寸法を合わせる回用)
    var screenOverride: FTRect?
    /// SnapshotResponse.truncatedCount(全 snapshot() に一律)と、上限を上げるよう頼まれた値
    var truncatedCount = 0
    private(set) var raisedElementLimits: [Int] = []
    func raiseElementLimitOnNextSnapshot(_ limit: Int?) { if let limit { raisedElementLimits.append(limit) } }
    /// SnapshotResponse.keyboardFrame(全 snapshot() 呼び出しに一律で乗せる。
    /// キーボード遮蔽の配線テスト専用。既定 nil = 従来どおりキーボード非表示扱い)。
    /// **keyboardFrames(呼び出し回数ぶんの列)が設定されていればそちらを優先する**
    var keyboardFrame: FTRect?
    /// snapshotElements と同じ「呼び出し回数ぶんの列(尽きたら最後を繰り返す)」規約で
    /// keyboardFrame を呼び出しごとに変える(type 前後で押し上げる/動く形の検証用)。
    /// nil のままなら keyboardFrame(単一値)を使う
    var keyboardFrames: [FTRect?]?
    /// SnapshotResponse.overlayWindowFrames(木に出ないオーバーレイ・ウィンドウの申告。
    /// keyboardFrame と同じく全 snapshot() 呼び出しに一律で乗せる)
    var overlayWindowFrames: [FTRect]?
    /// SnapshotResponse.modalScope(in-app のモーダルの申告。全 snapshot() 呼び出しに一律で乗せる)
    var modalScope: ModalScopeCover?
    /// 指定すると modalScope の代わりに、snapshot() の呼び出し回数ぶんの列(尽きたら最後を繰り返す)で申告を差し替える
    var modalScopeSequence: [ModalScopeCover?]?
    /// 指定すると modalScope を、送った本数(払い + ドラッグ)の添字で差し替える(尽きたら最後)。呼び出し回数に依らない(整定の読みの回数が読めない回用)
    var modalScopeBySends: [ModalScopeCover?]?
    /// テスト専用: snapshot() を返す前にこの分だけ待つ(SlowSnapshotBudget の配線を実際の
    /// StepExecutor ループで検証するため。nil = 待たない)
    var snapshotDelay: Duration?
    /// snapshotElements と同じ添字(`advancesOnSends` なら送った回数)で SnapshotResponse.activeWindowFrame(Android の前面の窓の申告)を差し替える。nil = 常に nil
    var activeWindowFrames: [FTRect?]?
    /// snapshotElements と同じ「呼び出し回数ぶんの列(尽きたら最後を繰り返す)」規約で SnapshotResponse.sessionBundleID を差し替える。nil = 常に nil
    var sessionBundleIDs: [String?]?

    init(name: String, log: CallLog, snapshotElements: [[ElementInfo]] = [],
         screenshots: [Data]? = nil) {
        self.name = name
        self.log = log
        self.snapshotElements = snapshotElements
        self.screenshots = screenshots
    }

    /// `GET /systemalert` の擬似。nil = 申告なし(既定 = ゲートは何もしない)。
    /// 「呼び出し回数ぶんの列(尽きたら最後を繰り返す)」規約は snapshotElements と同じ
    var systemAlertFrames: [SystemAlertProbeResponse]?
    private(set) var systemAlertCallCount = 0

    /// 非 nil なら `GET /systemalert` が落ちる(USB の token 無し・待ち受け断の擬似)
    var systemAlertError: Error?
    /// この回数だけ答えた後の `GET /systemalert` が落ちる
    var systemAlertFailsAfter: Int?
    /// 落とす回(1始まり)
    var systemAlertFailingCalls: Set<Int> = []

    func systemAlert() async -> Probe<SystemAlertProbeResponse> {
        systemAlertCallCount += 1
        log.entries.append("\(name).systemAlert")
        if let systemAlertError { return .failed(systemAlertError.localizedDescription) }
        if systemAlertFailingCalls.contains(systemAlertCallCount) || systemAlertCallCount > systemAlertFailsAfter ?? .max { return .failed("the connection was lost") }
        guard let frames = systemAlertFrames, !frames.isEmpty else { return .notAnswerable }
        return .value(frames[min(systemAlertCallCount - 1, frames.count - 1)])
    }

    /// /status が申告する向き(nil = 申告しないブリッジ)
    var statusOrientation: FTOrientation?

    func status() async throws -> StatusResponse {
        StatusResponse(ready: true, device: name, osVersion: "-", sessionBundleID: nil, orientation: statusOrientation)
    }

    func install(packagePath: String) async throws -> String? { nil }
    func uninstall(bundleID: String) async throws {}
    /// isAppForeground の答え(既定 false = 従来どおり)
    var appForeground = false
    func isAppForeground(bundleID: String) async throws -> Bool { appForeground }
    /// `hitTest(ref:)` の答え(既定 = 答えられない = AppDriver の既定実装と同じ)
    var hitTestAnswer: HitTestAnswer = .unavailable
    func hitTest(ref: Int) async throws -> HitTestAnswer { hitTestAnswer }
    /// `hitTest(query:)` の答え(ref 版とは別。既定 = 答えられない = AppDriver の既定実装と同じ)と、聞かれた回数
    var hitTestQueryAnswer: HitTestAnswer = .unavailable
    /// 要素の id ごとの答え(無ければ `hitTestQueryAnswer`)
    var hitTestQueryByID: [String: HitTestAnswer] = [:]
    /// snapshot() が先頭から順に投げるエラー(尽きたら普通に答える)
    var snapshotErrors: [Error] = []
    private(set) var hitTestQueryCount = 0
    /// 聞かれた後に呼ぶ(答えを返した後の画面を差し替える)
    var afterHitTestQuery: (() -> Void)?
    func hitTest(query: HitTestQuery) async -> HitTestAnswer {
        hitTestQueryCount += 1
        defer { afterHitTestQuery?() }
        return query.identifier.flatMap { hitTestQueryByID[$0] } ?? hitTestQueryAnswer
    }
    /// `hitTestWithPoint(query:)` が答えに添える押す点(nil = 点なし = AppDriver の既定実装と同じ)
    var hitTestPoint: (x: Double, y: Double)?
    func hitTestWithPoint(query: HitTestQuery) async -> HitTestDetail {
        HitTestDetail(answer: await hitTest(query: query), pointX: hitTestPoint?.x, pointY: hitTestPoint?.y)
    }
    /// SnapshotResponse.coveredByFrontWindow(手前の別ウィンドウに覆われて落とした要素の申告。全 snapshot() に一律)
    var coveredByFrontWindow: FrontWindowCover?
    /// `touchLands` の答え(既定 = 答えられない = AppDriver の既定実装と同じ)と、聞かれた点と ref
    var touchLandsAnswer: TouchLandsResponse?
    private(set) var touchLandsAsked: [(x: Double, y: Double, refs: [Int])] = []
    func touchLands(x: Double, y: Double, refs: [Int]) async -> TouchLandsResponse? {
        touchLandsAsked.append((x, y, refs)); return touchLandsAnswer
    }
    /// `elementRenderer(ref:)` の答え(既定 nil = 答えられない = AppDriver の既定実装と同じ)と、聞かれた回数
    var elementRendererAnswer: String?
    private(set) var elementRendererCallCount = 0
    func elementRenderer(ref: Int) async -> String? {
        elementRendererCallCount += 1
        return elementRendererAnswer
    }

    func launch(bundleID: String) async throws {
        log.entries.append("\(name).launch")
    }

    func snapshot() async throws -> SnapshotResponse {
        // **打ち切りを効かせる**: 無限ループを時間で縛るテスト
        // (testItGivesUpWithinTheBudget…)は、どこかに協調的な打ち切り点が無いと
        // Task.cancel() が届かず**ハングして「生き残り」に見える**
        try Task.checkCancellation()
        if let snapshotDelay { try? await Task.sleep(for: snapshotDelay) }
        snapshotCallCount += 1
        log.entries.append("\(name).snapshot")
        if !snapshotErrors.isEmpty { throw snapshotErrors.removeFirst() }
        let elements: [ElementInfo]
        let sequenceIndex = advancesOnSends ? swipeDirections.count + dragCalls.count : snapshotCallCount - 1
        if let later = elementsAfter, Date() >= later.at {
            elements = later.elements
        } else if snapshotElements.isEmpty {
            elements = []
        } else {
            let index = min(advancesOnSends ? swipeDirections.count + dragCalls.count : snapshotCallCount - 1, snapshotElements.count - 1)
            elements = snapshotElements[index]
        }
        let keyboardShown: Bool?
        if let frames = keyboardShownFrames, !frames.isEmpty {
            keyboardShown = frames[min(snapshotCallCount - 1, frames.count - 1)]
        } else {
            keyboardShown = nil
        }
        let effectiveKeyboardFrame: FTRect?
        if let frames = keyboardFrames, !frames.isEmpty {
            effectiveKeyboardFrame = frames[min(snapshotCallCount - 1, frames.count - 1)]
        } else {
            effectiveKeyboardFrame = keyboardFrame
        }
        let owner: String? = sessionBundleIDs.flatMap { $0.isEmpty ? nil : $0[min(snapshotCallCount - 1, $0.count - 1)] } ?? nil
        var response = SnapshotResponse(sessionBundleID: owner,
                                screen: screenOverride ?? (screenOrientation == .portrait
                                    ? FTRect(x: 0, y: 0, width: 400, height: 800)
                                    : FTRect(x: 0, y: 0, width: 800, height: 400)),
                                elements: elements, truncatedCount: truncatedCount, keyboardShown: keyboardShown,
                                keyboardFrame: effectiveKeyboardFrame,
                                overlayWindowFrames: overlayWindowFrames)
        response.coveredByFrontWindow = coveredByFrontWindow
        if let windows = activeWindowFrames, !windows.isEmpty { response.activeWindowFrame = windows[min(sequenceIndex, windows.count - 1)] }
        if let bySends = modalScopeBySends, !bySends.isEmpty {
            response.modalScope = bySends[min(swipeDirections.count + dragCalls.count, bySends.count - 1)]
            return response
        }
        response.modalScope = modalScopeSequence.flatMap { $0.isEmpty ? nil : .some($0[min(snapshotCallCount - 1, $0.count - 1)]) } ?? modalScope
        return response
    }

    var supportsCacheBypass: Bool { bypassSupported }

    /// 木が動きに遅れるドライバ(XCUITest)を装う(整定の周期の配線テスト用)
    var treeLags = false
    var treeLagsBehindMotion: Bool { treeLags }

    /// 既定実装はフラグを捨てて snapshot() を呼ぶので、記録するには実装が要る
    func snapshot(bypassingCache: Bool) async throws -> SnapshotResponse {
        if bypassingCache { bypassedSnapshotCount += 1 }
        return try await snapshot()
    }

    /// **既定 true**(AppDriver の既定 false とは逆)。type 読み返しテスト以外の全既存テストは
    /// 読み返しの発動を意図していないので、明示的に false へ落とすテストだけが対象になる
    var verifiesTypedText = true
    /// 消去を打鍵の要求で引き受けるドライバ(XCUITest)を装う
    var clearsEmptyFieldWhileTyping = false
    /// type ごとの「消してから打つ」の指定(`TypeClearFirstScope`)
    private(set) var typedClearFirst: [Bool] = []
    /// in-app ブリッジの真似(焦点の欄でも直前の tap が無ければ叩き直す)
    var retapsFocusedFieldWithoutPriorTap = false
    /// tap が本物の指と同じ経路を通るドライバ(XCUITest)を装う(既定 false = AppDriver の既定と同じ)
    var systemTouch = false
    /// この時刻を過ぎた snapshot() はこの木を返す(待った後に読み直したかを、待つ前の読みと区別する検証用)
    var elementsAfter: (at: Date, elements: [ElementInfo])?
    var tapsWithSystemTouch: Bool { systemTouch }
    /// type(ref:text:)/clearInput(ref:) が呼ばれるたびに実行するフック。読み返し検証の
    /// resend/deleteExcess 経路で「訂正が実際に効いた」ことを、次の snapshot() 呼び出し以降に
    /// snapshotElements へ追記して表現するために使う(呼び出し時点までの列は変えず追記するだけなので、
    /// まだ訂正前の周回が読む値には影響しない)
    var onMutatingCall: (() -> Void)?
    /// tap(ref:) が呼ばれた後に実行するフック。**アラートのボタンを押した結果として
    /// アプリの状態が変わる**因果を模す(このフックが無いと fake は snapshot ごとに
    /// フレームを進めるので、覆いの下でも値が勝手に更新され Fix B を検証できない)
    var afterTap: (() -> Void)?
    /// `lastActionNote` が返す値(ブリッジが操作の応答に載せた注記の擬似。既定 nil = 注記なし)
    var actionNote: String?
    var lastActionNote: String? { actionNote }

    /// 応答時間計測の擬似(prepare / collect の呼び出しを log に積み、引数を控える)
    var prepareResult: Result<ResponsePrepareResult, Error> = .success(ResponsePrepareResult(quiet: true, waitedMs: 12))
    var collectResult: Result<ResponseCollectResult, Error> =
        .success(ResponseCollectResult(downTimeMs: 1000, firstFrameDelayMs: 34))
    private(set) var prepareArguments: [(quietMs: Int, timeoutMs: Int, observeMs: Int)] = []
    private(set) var collectCallCount = 0
    /// 観測の取得の擬似。呼ばれるたびに先頭から消費し、尽きたら最後の値を返す。`fetchedFirstDownTimes` は引数の控え
    var observationResults: [Result<ResponseObservation, Error>] = []
    private(set) var fetchedFirstDownTimes: [Int] = []
    private(set) var stopObservationCallCount = 0
    /// 次の collect の結果を呼び出しごとに差し替える(空なら `collectResult`)
    var collectResults: [Result<ResponseCollectResult, Error>] = []

    func prepareResponseMeasurement(quietMs: Int, timeoutMs: Int, observeMs: Int) async throws -> ResponsePrepareResult {
        log.entries.append("\(name).responsePrepare")
        prepareArguments.append((quietMs, timeoutMs, observeMs))
        return try prepareResult.get()
    }

    func fetchResponseObservation(firstDownTimeMs: Int) async throws -> ResponseObservation {
        log.entries.append("\(name).responseObservation")
        fetchedFirstDownTimes.append(firstDownTimeMs)
        guard !observationResults.isEmpty else { return ResponseObservation(found: false) }
        let next = fetchedFirstDownTimes.count - 1
        return try observationResults[min(next, observationResults.count - 1)].get()
    }

    func stopResponseObservation() async throws {
        log.entries.append("\(name).responseObservationStop")
        stopObservationCallCount += 1
    }

    func collectResponseMeasurement() async throws -> ResponseCollectResult {
        log.entries.append("\(name).responseCollect")
        collectCallCount += 1
        if !collectResults.isEmpty { return try collectResults.removeFirst().get() }
        return try collectResult.get()
    }

    /// ref タップが先頭から順に投げるエラー(使い切ったら成功する)。ブリッジの断りの擬似
    var tapErrors: [Error] = []

    /// ref タップが返る(投げる)までの時間。応答の時間切れの擬似
    var tapDelay: Duration?
    /// ref タップが成否を返す直前に呼ぶ(失敗する回も。`afterTap` は成功した回だけ)
    var beforeTapReturns: (() -> Void)?

    func tap(ref: Int) async throws {
        log.entries.append("\(name).tap(ref:\(ref))")
        if let tapDelay { try? await Task.sleep(for: tapDelay) }
        beforeTapReturns?()
        if !tapErrors.isEmpty { throw tapErrors.removeFirst() }
        afterTap?()
    }

    /// 座標タップの記録(log には載せない = 既存のテストのログの完全一致を崩さない)
    var coordinateTaps: [(x: Double, y: Double)] = []
    /// `tap(ref:)` の後に答える撃ち方(`AppDriver.lastTapDelivery`)。nil = 言えない
    var tapDeliveryAnswer: TapDelivery?
    var lastTapDelivery: TapDelivery? { tapDeliveryAnswer }
    /// `tap(ref:)` の後に答える当たり判定の申告(`AppDriver.lastTapHitAreaMiss`)。nil = 言えない
    var hitAreaMissAnswer: TapHitAreaMiss?
    var lastTapHitAreaMiss: TapHitAreaMiss? { hitAreaMissAnswer }
    /// tapProbe の答え(nil = 答えられない = 既定のドライバと同じ)
    var tapProbeAnswer: TapProbeResponse?
    func tapProbe(x: Double, y: Double) async -> TapProbeResponse? { tapProbeAnswer }
    /// semanticsOrder の答え(nil = 答えられない = 既定のドライバと同じ)と、聞かれた回数
    var semanticsOrderAnswer: SemanticsOrderResponse?
    private(set) var semanticsOrderCalls = 0
    /// 聞かれるたびに前から使う答え(尽きたら `semanticsOrderAnswer`)
    var semanticsOrderQueue: [SemanticsOrderResponse?] = []
    func semanticsOrder() async -> SemanticsOrderResponse? {
        semanticsOrderCalls += 1
        return semanticsOrderQueue.isEmpty ? semanticsOrderAnswer : semanticsOrderQueue.removeFirst()
    }
    /// 座標タップが先頭から順に投げるエラー(使い切ったら成功する)
    var coordinateTapErrors: [Error] = []
    /// 座標タップの後に呼ぶ(キーボードが閉じる形を表すのに使う)
    var afterCoordinateTap: (() -> Void)?
    func tap(x: Double, y: Double) async throws {
        coordinateTaps.append((x, y))
        if !coordinateTapErrors.isEmpty { throw coordinateTapErrors.removeFirst() }
        afterCoordinateTap?()
    }

    /// まとめた type(clearFirst)を1回だけ「何も送っていない」で断る
    var refusesClearFirst = false
    /// その断りの後の画面(nil = 変わらない)
    var elementsAfterRefusal: [ElementInfo]?

    /// clearFirst の type が「前の中身を消せずに残した」と答える
    var leavesLeftover = false

    func type(ref: Int?, text: String) async throws {
        if let typeError {
            log.entries.append("\(name).type(throws)")
            throw typeError
        }
        if !typeErrors.isEmpty {
            log.entries.append("\(name).type(throws)")
            onMutatingCall?()
            throw typeErrors.removeFirst()
        }
        log.entries.append("\(name).type(ref:\(ref.map(String.init) ?? "nil"))")
        typedClearFirst.append(TypeClearFirstScope.isOn)
        if refusesClearFirst, TypeClearFirstScope.isOn {
            if let elementsAfterRefusal { snapshotElements = [elementsAfterRefusal] }
            throw ClearFirstRefused()
        }
        if leavesLeftover, TypeClearFirstScope.isOn { TypeClearFirstScope.leftoverSeen?.value = true }
        onMutatingCall?()
    }

    /// 払った向きの記録(log には載せない = 既存のテストのログの完全一致を崩さない)
    private(set) var swipeDirections: [FTSwipeDirection] = []

    func swipe(_ direction: FTSwipeDirection) async throws {
        swipeDirections.append(direction)
        if let swipeError {
            log.entries.append("\(name).swipe(throws)")
            throw swipeError
        }
        log.entries.append("\(name).swipe")
    }

    /// 払いに渡った始点の道筋(nil = 枠なし)。既定実装と同じく `swipe(direction)` へ委ねる
    /// true = `snapshotElements` を読んだ回数でなく送った本数(払い + ドラッグ)で進める(探索の前の読みの回数に依らない)
    var advancesOnSends = false
    private(set) var swipePaths: [FTSwipePath?] = []
    /// 払いが届いた直後に呼ぶ(払いの置き場で次の木を変えるテスト用)
    var onSwipe: ((FTSwipePath?) -> Void)?
    func swipe(_ direction: FTSwipeDirection, intent: FTSwipeIntent, path: FTSwipePath?) async throws {
        swipePaths.append(path)
        try await swipe(direction)
        onSwipe?(path)
    }

    /// 回さない整定(`settleAfterRotation`)の失敗の注入
    var settleAfterRotationError: Error?
    func settleAfterRotation(to orientation: FTOrientation) async throws {
        log.entries.append("\(name).settleAfterRotation(\(orientation.rawValue))")
        if let settleAfterRotationError { throw settleAfterRotationError }
    }

    /// `consumeRotationUnconfirmed` の答え(読んだら捨てる)。既定 nil = アプリの窓で確かめた
    var rotationUnconfirmed: String?
    func consumeRotationUnconfirmed() -> String? {
        defer { rotationUnconfirmed = nil }
        return rotationUnconfirmed
    }

    func rotate(to orientation: FTOrientation) async throws -> FTOrientation {
        if let rotateError {
            log.entries.append("\(name).rotate(throws)")
            throw rotateError
        }
        log.entries.append("\(name).rotate(\(orientation.rawValue))")
        rotateCallCount += 1
        if rotateCallCount > rotatesIgnored { screenOrientation = orientation }
        return orientation
    }

    /// 直近の press に渡った長押し秒数(FlowStep.duration の配線確認用。ログ文言は変えない)
    private(set) var lastPressDuration: Double?

    func press(ref: Int, duration: Double) async throws {
        lastPressDuration = duration
        if let pressError {
            log.entries.append("\(name).press(throws)")
            throw pressError
        }
        log.entries.append("\(name).press(ref:\(ref))")
    }

    /// true なら座標の長押しを受ける(既定は AppDriver の既定実装と同じ 501 = in-app の形を崩さない)
    var acceptsCoordinatePress = false
    /// 座標の長押しの記録(log には載せない = 既存のテストのログの完全一致を崩さない)
    private(set) var lastCoordinatePress: (x: Double, y: Double, duration: Double)?
    func press(x: Double, y: Double, duration: Double) async throws {
        guard acceptsCoordinatePress else {
            throw DriverError.badResponse(status: 501, body: "This driver does not support long-press by coordinates")
        }
        lastCoordinatePress = (x, y, duration)
    }

    /// 非 nil なら hold(x:y:duration:) がこのエラーを throw する(501 切替・既定未対応の検証用)
    var holdError: Error?
    /// 直近の hold 呼び出しに渡った座標・秒数(holdStart の配線確認用)
    private(set) var lastHold: (x: Double, y: Double, duration: Double)?
    private(set) var holdCallCount = 0

    func hold(x: Double, y: Double, duration: Double) async throws {
        holdCallCount += 1
        lastHold = (x, y, duration)
        if let holdError {
            log.entries.append("\(name).hold(throws)")
            throw holdError
        }
        log.entries.append("\(name).hold")
    }

    /// 非 nil なら drag がこのエラーを throw する(空打ちドラッグの XCUITest 切替の検証用)。
    /// **実装しないと AppDriver 既定の 501 になる**ので、フォールバック先の検証には実装が要る
    var dragError: Error?
    /// 直近の drag 呼び出しに渡った引数(swipeElementToElement/swipePointToPoint の座標配線確認用)
    private(set) var lastDragArgs: (fromX: Double, fromY: Double, toX: Double, toY: Double,
                                    pressSeconds: Double, durationSeconds: Double)?
    /// 全 drag 呼び出し(空打ちが撃たれたかの検証用。lastDragArgs は最後の1件しか残らない)
    private(set) var dragCalls: [(fromX: Double, fromY: Double, toX: Double, toY: Double)] = []
    /// `backGestureEdgeWidths()` の擬似(Android のジェスチャナビゲーション端末を模す)。
    /// 既定 nil = 除外なし(AppDriver の既定と同じ)
    var backGestureEdgeWidthsValue: (left: Double, right: Double, bottom: Double)?

    /// 帯を問い合わせた回数(下端から遠い要素では問い合わせない、の確認用)
    private(set) var backGestureEdgeWidthsCalls = 0
    func backGestureEdgeWidths() async -> (left: Double, right: Double, bottom: Double)? {
        backGestureEdgeWidthsCalls += 1
        return backGestureEdgeWidthsValue
    }

    /// px/dp(既定 1 = AppDriver の既定実装と同じ)
    var pointScaleValue: Double = 1
    var pointScale: Double { pointScaleValue }

    func drag(fromX: Double, fromY: Double, toX: Double, toY: Double,
              pressSeconds: Double, durationSeconds: Double) async throws {
        lastDragArgs = (fromX, fromY, toX, toY, pressSeconds, durationSeconds)
        dragCalls.append((fromX, fromY, toX, toY))
        if let dragError {
            log.entries.append("\(name).drag(throws)")
            throw dragError
        }
        log.entries.append("\(name).drag")
    }

    /// 非 nil なら doubleTap/pinch がこのエラーを throw する(501 切替の検証用)。
    /// **実装しないと AppDriver 既定の 501 になる**ので、通常経路の検証にも実装が要る
    var doubleTapError: Error?
    var pinchError: Error?
    private(set) var lastDoubleTap: (x: Double, y: Double)?
    private(set) var lastPinch: (frame: FTRect?, identifier: String?,
                                 scale: Double, durationSeconds: Double)?

    /// doubleTap を受けた時の `DoubleTapTargetScope.ref`
    private(set) var lastDoubleTapScopeRef: Int?

    func doubleTap(x: Double, y: Double) async throws {
        lastDoubleTap = (x, y)
        lastDoubleTapScopeRef = DoubleTapTargetScope.ref
        if let doubleTapError {
            log.entries.append("\(name).doubleTap(throws)")
            throw doubleTapError
        }
        log.entries.append("\(name).doubleTap")
    }

    func pinch(frame: FTRect?, identifier: String?, scale: Double,
               durationSeconds: Double) async throws {
        lastPinch = (frame, identifier, scale, durationSeconds)
        if let pinchError {
            log.entries.append("\(name).pinch(throws)")
            throw pinchError
        }
        log.entries.append("\(name).pinch")
    }

    var pickerError: Error?
    private(set) var lastPickerSet: (ref: Int, frame: FTRect, currentValue: String?, value: String)?

    func setPickerValue(ref: Int, frame: FTRect, identifier: String?, currentValue: String?,
                        value: String) async throws -> PickerValueOutcome {
        lastPickerSet = (ref, frame, currentValue, value)
        pickerSets.append((ref, value))
        if let pickerError {
            log.entries.append("\(name).setPickerValue(throws)")
            throw pickerError
        }
        log.entries.append("\(name).setPickerValue")
        return PickerValueOutcome(value: value, steps: pickerSteps)
    }
    /// 撃った setPickerValue の (ref, 値) の順。`pickerSteps` = 返す送りの段数(0 = 既に合っていた)
    private(set) var pickerSets: [(ref: Int, value: String)] = []
    var pickerSteps = 1

    var sliderError: Error?
    private(set) var lastSliderSet: (ref: Int?, frame: FTRect, currentValue: String?, value: Double)?
    func setSliderValue(ref: Int?, frame: FTRect, area: FTRect, identifier: String?, currentValue: String?,
                        value: Double) async throws -> SliderValueOutcome {
        lastSliderSet = (ref, frame, currentValue, value)
        if let sliderError {
            log.entries.append("\(name).setSliderValue(throws)")
            throw sliderError
        }
        log.entries.append("\(name).setSliderValue")
        return SliderValueOutcome(value: SliderValueLoop.format(value), steps: 1)
    }

    /// waitForSettle の応答列(呼び出し回数ぶん。尽きたら最後を繰り返す)。空 = 常に静止して返す
    var waitForSettleResponses: [WaitForSettleResponse] = []
    /// 非 nil なら waitForSettle がこのエラーを throw する(501 = 画面全体を撮れないブリッジの検証用)
    var waitForSettleError: Error?
    /// waitForSettle に渡った要求と HTTP の待ちの上限(送り先の取り違え・範囲・窓の配線確認用)
    private(set) var waitForSettleRequests: [(request: WaitForSettleRequest, timeoutSeconds: Double)] = []
    /// 非 nil なら waitForSettle が応答を返す前にこの分だけ待つ(段1が waitSeconds を使うことの再現用)
    var waitForSettleDelay: Duration?

    func waitForSettle(_ request: WaitForSettleRequest, timeoutSeconds: Double) async throws -> WaitForSettleResponse {
        waitForSettleRequests.append((request, timeoutSeconds))
        log.entries.append("\(name).waitForSettle")
        if let waitForSettleDelay { try? await Task.sleep(for: waitForSettleDelay) }
        if let waitForSettleError { throw waitForSettleError }
        guard !waitForSettleResponses.isEmpty else {
            return WaitForSettleResponse(settled: true, elapsedMs: request.quietMs, frames: 2)
        }
        return waitForSettleResponses[min(waitForSettleRequests.count - 1, waitForSettleResponses.count - 1)]
    }

    /// 非 nil なら gesture がこのエラーを throw する(501 切替の検証用)
    var gestureError: Error?
    private(set) var lastGesture: GestureRequest?

    func gesture(_ request: GestureRequest) async throws {
        lastGesture = request
        if let gestureError {
            log.entries.append("\(name).gesture(throws)")
            throw gestureError
        }
        log.entries.append("\(name).gesture")
    }

    private(set) var screenshotCallCount = 0
    func screenshot() async throws -> Data {
        defer { screenshotCallCount += 1 }
        // 既定は「撮れたが復号できない絵」。空(0 バイト)は「撮れなかった」で、判定の手前で抜ける
        guard let screenshots, !screenshots.isEmpty else { return Data([0]) }
        return screenshots[min(screenshotCallCount, screenshots.count - 1)]
    }

    func terminate() async throws {}

    /// 非 nil なら pressEnter() がこのエラーを throw する(409 リアクティブ切替の検証用)
    var pressEnterError: Error?

    func pressEnter() async throws {
        if let pressEnterError {
            log.entries.append("\(name).pressEnter(throws)")
            throw pressEnterError
        }
        log.entries.append("\(name).pressEnter")
        afterPressEnter?()
    }
    /// pressEnter() の後に呼ぶ(Enter でキーボードが閉じる形を表すのに使う)
    var afterPressEnter: (() -> Void)?

    /// true のときだけホーム・前面へ戻すを受ける(false = AppDriver の既定と同じく home は 501)
    var supportsHome = false
    var homeError: Error?
    var activateError: Error?
    /// activate の後に呼ぶ(前面へ戻すとキーボードが閉じる形を表すのに使う)
    var afterActivate: (() -> Void)?
    func home() async throws {
        guard supportsHome else { throw DriverError.badResponse(status: 501, body: "This driver does not support the home button") }
        log.entries.append("\(name).home")
        if let homeError { throw homeError }
    }
    func activate(bundleID: String) async throws {
        guard supportsHome else { return try await launch(bundleID: bundleID) }
        log.entries.append("\(name).activate(\(bundleID))")
        if let activateError { throw activateError }
        afterActivate?()
    }

    /// 非 nil なら clearInput(ref:) がこのエラーを throw する(409/501 切替の検証用)
    var clearInputError: Error?

    func clearInput(ref: Int?) async throws {
        if let clearInputError {
            log.entries.append("\(name).clearInput(throws)")
            throw clearInputError
        }
        log.entries.append("\(name).clearInput(ref:\(ref.map(String.init) ?? "nil"))")
        onMutatingCall?()
    }

    func back() async throws {
        log.entries.append("\(name).back")
    }

    /// 非 nil なら hideKeyboard() がこのエラーを throw する(501/404 切替の検証用)
    var hideKeyboardError: Error?

    func hideKeyboard() async throws {
        if let hideKeyboardError {
            log.entries.append("\(name).hideKeyboard(throws)")
            throw hideKeyboardError
        }
        log.entries.append("\(name).hideKeyboard")
        afterHideKeyboard?()
    }

    /// false = キーボードが出ていない台本(Android のドライバと同じく何も送らずに false。投げる設定が先に効く)
    var keyboardShownForHide = true
    func hideKeyboardIfShown() async throws -> Bool {
        if hideKeyboardError == nil, !keyboardShownForHide { return false }
        try await hideKeyboard()
        return true
    }
    /// hideKeyboard() の後に呼ぶ(キーボードが閉じて窓が戻る形を表すのに使う)
    var afterHideKeyboard: (() -> Void)?
}

/// occlusion-guard 検証用の最小 delegate。verifyElementVisible だけ意味を持たせる。
final class FakeVisibilityDelegate: ReplayDelegate {
    var acceptsImages: Bool { true }
    /// テスト中に切り替えられる(門が可視の判定で消費されることを見るテストが使う)
    var visible: Bool
    /// true の間は「答え無し」(nil)を返す。控えに nil が入らないことを見るテストが使う
    var answersNothing = false
    /// 可視のときに返す state(TranscriptMatch.State の rawValue)。nil なら fullyVisible
    var visibleState: String?
    private(set) var visibleCalls = 0
    /// この回数目の呼び出しから可視と答える(1 始まり。nil = `visible` のまま)。訊き直しで読めた形を作るテストが使う
    var visibleFromCall: Int?
    init(visible: Bool) { self.visible = visible }
    func verifyScreen(expected: String, screenshotPNG: Data) async -> (pass: Bool, reason: String)? { nil }
    func verifyElementVisible(expectedText: String, frame: FTRect, screen: FTRect,
                              screenshotPNG: Data) async
        -> (visible: Bool, state: String, reason: String, observedText: String)? {
        visibleCalls += 1
        if answersNothing { return nil }
        let visible = visibleFromCall.map { visibleCalls >= $0 } ?? self.visible
        return (visible, visible ? (visibleState ?? "fullyVisible") : "covered", "test", "")
    }
}

/// FM が判定を返せない(実呼び出しの失敗・ブレーカ開・直列化待ちの期限切れ)ときの delegate。
/// `verifyElementVisible` は nil を返す = 実装(ReplayAssist)が FM 失敗時に返す形そのもの
final class NoVerdictVisibilityDelegate: ReplayDelegate {
    var acceptsImages: Bool { true }
    private(set) var visibleCalls = 0
    func verifyScreen(expected: String, screenshotPNG: Data) async -> (pass: Bool, reason: String)? { nil }
    func verifyElementVisible(expectedText: String, frame: FTRect, screen: FTRect,
                              screenshotPNG: Data) async
        -> (visible: Bool, state: String, reason: String, observedText: String)? {
        visibleCalls += 1
        return nil
    }
}

/// verifyElementVisible が呼び出しごとに指定の visible 列を返す(尽きたら最後を繰り返す)。
/// 過渡的オーバーレイ(covered→visible)の poll-until-visible 検証用。
final class SequenceVisibilityDelegate: ReplayDelegate {
    var acceptsImages: Bool { true }
    private let results: [Bool]
    /// 見えないと答えるときの状態(`.hidden` の「描かれていない」に数えるのは notRendered だけ = VisibilityVerdict.ofRed)
    private let hiddenState: String
    private(set) var calls = 0
    init(_ results: [Bool], hiddenState: String = "covered") { self.results = results; self.hiddenState = hiddenState }
    func verifyScreen(expected: String, screenshotPNG: Data) async -> (pass: Bool, reason: String)? { nil }
    func verifyElementVisible(expectedText: String, frame: FTRect, screen: FTRect,
                              screenshotPNG: Data) async
        -> (visible: Bool, state: String, reason: String, observedText: String)? {
        let v = calls < results.count ? results[calls] : (results.last ?? true)
        calls += 1
        return (v, v ? "fullyVisible" : hiddenState, "test", "")
    }
}

/// [F22] verifyElementVisible が**指定の遅延を払ってから**列の結果を返す(尽きたら最後を繰り返す)。
/// ガード自身の所要(FM の直列化待ち+推論)が単独でステップの待ち予算を食い潰す退行の再現用 ——
/// `delayMs` をステップの `timeout` より長くすると、1回目の評価だけで deadline を跨がせられる
final class SlowSequenceVisibilityDelegate: ReplayDelegate {
    var acceptsImages: Bool { true }
    private let results: [Bool]
    private let delayMs: UInt64
    private(set) var calls = 0
    init(results: [Bool], delayMs: UInt64) {
        self.results = results
        self.delayMs = delayMs
    }
    func verifyScreen(expected: String, screenshotPNG: Data) async -> (pass: Bool, reason: String)? { nil }
    func verifyElementVisible(expectedText: String, frame: FTRect, screen: FTRect,
                              screenshotPNG: Data) async
        -> (visible: Bool, state: String, reason: String, observedText: String)? {
        try? await Task.sleep(nanoseconds: delayMs * 1_000_000)
        let v = calls < results.count ? results[calls] : (results.last ?? true)
        calls += 1
        return (v, v ? "fullyVisible" : "textMismatch", "test", v ? expectedText : "-")
    }
}

/// screenMatches の撮り直し検証用: verdict を順番に返し、呼び出し回数を数える
/// (列を使い切ったら最後の verdict を返し続ける)
final class ScriptedScreenDelegate: ReplayDelegate {
    var acceptsImages: Bool { true }
    private(set) var verifyScreenCalls = 0
    private let verdicts: [Bool]
    init(_ verdicts: [Bool]) { self.verdicts = verdicts }
    func verifyScreen(expected: String, screenshotPNG: Data) async -> (pass: Bool, reason: String)? {
        let pass = verdicts[min(verifyScreenCalls, verdicts.count - 1)]
        verifyScreenCalls += 1
        return (pass, pass ? "ok" : "mismatch")
    }
}

/// screenMatches 検証用: verifyScreen が常に pass を返し、呼び出し回数を数える
/// (screenLooksLikeEnabled=false で呼ばれないことの検証用)
final class CountingScreenDelegate: ReplayDelegate {
    var acceptsImages: Bool { true }
    private(set) var verifyScreenCalls = 0
    func verifyScreen(expected: String, screenshotPNG: Data) async -> (pass: Bool, reason: String)? {
        verifyScreenCalls += 1
        return (true, "ok")
    }
}

