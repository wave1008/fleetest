// MCP のツール dispatch を実デバイス無しで検証するための AppDriver スタブ。
// 「どのメソッドがどの引数で呼ばれたか」を記録し、任意のメソッドを失敗させられる。

import Foundation
import FTCore

final class FakeDriver: AppDriver, @unchecked Sendable {

    /// 呼ばれたメソッドを引数込みで記録する(例: `tap(ref:3)`)
    private(set) var calls: [String] = []
    /// ここに入れた名前のメソッドは throw する(エラー整形の検証用)
    var failing: Set<String> = []
    /// **既定実装(AppDriver extension)は常に nil**。テスト用に、次回の `tap(ref:)` が
    /// 返す `lastActionNote` を差し替えられるようにする(実ブリッジの「activate 不発 → 合成タッチ」を模す)
    var scriptedActionNote: String?
    var lastActionNote: String?
    /// 次回の `tap(ref:)` が返す `lastTapHitAreaMiss`(in-app の当たり判定の申告を模す)
    var scriptedHitAreaMiss: TapHitAreaMiss?
    var lastTapHitAreaMiss: TapHitAreaMiss?

    var statusResponse = StatusResponse(
        ready: true, device: "iPhone 17", osVersion: "26.0", sessionBundleID: "com.example.app")
    var snapshotResponse = SnapshotResponse(
        sessionBundleID: "com.example.app",
        screen: FTRect(x: 0, y: 0, width: 390, height: 844),
        elements: [
            ElementInfo(ref: 1, type: "Button", identifier: "login_btn", label: "ログイン",
                        value: nil, placeholder: nil, enabled: true,
                        frame: FTRect(x: 10, y: 20, width: 100, height: 40), depth: 1),
        ],
        truncatedCount: 0)
    var screenshotData = Data([0x89, 0x50, 0x4E, 0x47])
    /// `semanticsOrder()` の答え(DR-235)と、聞かれた回数
    var semanticsOrderAnswer: SemanticsOrderResponse?
    private(set) var semanticsOrderCalls = 0
    func semanticsOrder() async -> SemanticsOrderResponse? {
        semanticsOrderCalls += 1
        return semanticsOrderAnswer
    }

    struct Boom: Error, LocalizedError {
        let what: String
        var errorDescription: String? { "\(what) が失敗しました" }
    }

    /// 設定すると、この接頭辞の呼び出し(例 `"tap("` / `"swipe("`)を1度でも撃った後の snapshot が投げる
    /// (撃った操作でアプリが落ち、ランナーが以後の読み取りを 422 で断る形を模す)
    var snapshotsFailAfterCallPrefix: String?

    /// n 回目以降の snapshot 読みが throw する(1 始まり。整定の読み直しだけ失敗させる検証用)
    var snapshotFailsFromReadNumber: Int?

    private func record(_ call: String, _ name: String) throws {
        calls.append(call)
        if failing.contains(name) { throw Boom(what: name) }
        if let from = snapshotFailsFromReadNumber, name == "snapshot",
           calls.filter({ $0.hasPrefix("snapshot") }).count >= from {
            throw Boom(what: "snapshot read #\(from)")
        }
        if let prefix = snapshotsFailAfterCallPrefix, name == "snapshot",
           calls.contains(where: { $0.hasPrefix(prefix) }) {
            throw Boom(what: "snapshot after \(prefix)")
        }
    }

    func status() async throws -> StatusResponse {
        try record("status", "status")
        return statusResponse
    }

    /// 非 nil にすると install がその1行を返す(ft_install の応答に載ることの確認用)
    var installNote: String?

    func install(packagePath: String) async throws -> String? {
        try record("install(\(packagePath))", "install")
        return installNote
    }

    func uninstall(bundleID: String) async throws {
        try record("uninstall(\(bundleID))", "uninstall")
    }

    /// 画面の真実としての前面のアプリ(`isAppForeground` は構成に関わらずここから答える = iOS の /appstate も答える)
    var foregroundBundleID: String?
    /// どの構成として観測に答えるか(`DriverAnswers`)。**既定は iOS の XCUITest = 前面のアプリ名は答えない**
    /// (本物の iOS が答えない観測に偽物が値を返すと、本番で届かない判定が緑になる)。Android の経路を試すテストは `.android` を宣言する
    var answers: DriverAnswers = .iosXCUITest
    /// キーガード(Android の dumpsys)。nil = 行が無かった
    var keyguardShowingAnswer: Bool?

    func keyguardShowing() async -> Probe<Bool> {
        do { try record("keyguardShowing", "keyguardShowing") } catch { return .failed(error.localizedDescription) }
        guard answers.contains(.keyguardShowing), let keyguardShowingAnswer else { return .notAnswerable }
        return .value(keyguardShowingAnswer)
    }

    /// `GET /hittable` の答え。既定は「答えられない」= 旧ブリッジ / in-app / Android と同じ縮退
    var hitTestAnswer: HitTestAnswer = .unavailable
    /// 番号ごとの答え(無い番号は `hitTestAnswer`)
    var hitTestAnswersByRef: [Int: HitTestAnswer] = [:]

    /// `GET /systemui/covering` の答え。nil = 覆い無し(答える構成なら本物と同じく `covering: false` を返す)
    var systemUICoveringResponse: SystemUICoveringResponse?

    func systemUICovering() async -> Probe<SystemUICoveringResponse> {
        do { try record("systemUICovering", "systemUICovering") } catch { return .failed(error.localizedDescription) }
        guard answers.contains(.systemUICovering) else { return .notAnswerable }
        return .value(systemUICoveringResponse ?? SystemUICoveringResponse(covering: false, marker: nil))
    }

    /// `GET /systemalert` の答え。nil = 出ていない(答える構成なら本物と同じく `present: false` を返す)
    var scriptedSystemAlert: SystemAlertProbeResponse?
    /// true = ref のタップでアラートが閉じる(本物はボタンを押すと閉じる)
    var tapClosesSystemAlert = false
    /// 照会に答える直前に呼ぶ(何回目かの照会でアラートが出る形を作る)
    var onSystemAlertProbe: (() -> Void)?

    func systemAlert() async -> Probe<SystemAlertProbeResponse> {
        do { try record("systemAlert", "systemAlert") } catch { return .failed(error.localizedDescription) }
        guard answers.contains(.systemAlert) else { return .notAnswerable }
        onSystemAlertProbe?()
        return .value(scriptedSystemAlert ?? SystemAlertProbeResponse(present: false, title: nil, buttons: []))
    }

    func hitTest(ref: Int) async throws -> HitTestAnswer {
        try record("hitTest(\(ref))", "hitTest")
        return hitTestAnswersByRef[ref] ?? hitTestAnswer
    }

    /// ref の問いで XCTest が答える押す点(`hitTestWithPoint(ref:)`)。nil = 点を返さない(既定)。押せる答えのときだけ載せる(本物と同じ)
    var hitTestRefPoint: (x: Double, y: Double)?

    func hitTestWithPoint(ref: Int) async throws -> HitTestDetail {
        let answer = try await hitTest(ref: ref)
        guard answer == .hittable(true), let hitTestRefPoint else { return HitTestDetail(answer: answer) }
        return HitTestDetail(answer: answer, pointX: hitTestRefPoint.x, pointY: hitTestRefPoint.y)
    }

    /// 素性と枠で引く問い(`hitTest(query:)`)の答え。既定は「答えられない」(番号の答え `hitTestAnswer` とは別に持つ =
    /// 既存のテストの番号の答えを素性の問いへ漏らさない)
    var hitTestQueryAnswer: HitTestAnswer = .unavailable
    private(set) var hitTestQueries: [HitTestQuery] = []

    func hitTest(query: HitTestQuery) async -> HitTestAnswer {
        hitTestQueries.append(query)
        return hitTestQueryAnswer
    }

    /// 素性の問いで XCTest が答える押す点(`hitTestWithPoint`)。nil = 点を返さない(既定)
    var hitTestQueryPoint: (x: Double, y: Double)?

    func hitTestWithPoint(query: HitTestQuery) async -> HitTestDetail {
        HitTestDetail(answer: await hitTest(query: query), pointX: hitTestQueryPoint?.x, pointY: hitTestQueryPoint?.y)
    }

    func isAppForeground(bundleID: String) async throws -> Bool {
        try record("isAppForeground(\(bundleID))", "isAppForeground")
        return foregroundBundleID == bundleID
    }

    func foregroundAppID() async -> Probe<String> {
        do { try record("foregroundAppID", "foregroundAppID") } catch { return .failed(error.localizedDescription) }
        guard answers.contains(.foregroundAppID), let foregroundBundleID else { return .notAnswerable }
        return .value(foregroundBundleID)
    }

    /// launch / activate / clearAppData を撃った瞬間に呼ぶ(段階の内訳の検証用)
    var onLifecycle: (() -> Void)?

    func launch(bundleID: String) async throws {
        try record("launch(\(bundleID))", "launch")
        onLifecycle?()
    }

    /// **既定実装(AppDriver extension)は launch へ落ちる**ので、上書きしないと resume(activate)
    /// を撃った呼び出しが "launch(...)" として記録され、activate 固有のテストが書けない
    func activate(bundleID: String) async throws {
        try record("activate(\(bundleID))", "activate")
        onLifecycle?()
    }

    /// 既定実装は 501(向け直せない)。記録だけして通す
    func attach(bundleID: String) async throws {
        try record("attach(\(bundleID))", "attach")
    }

    /// snapshot 1回の所要(秒)。読みが上限を跨ぐ形の検証用(0 = 待たない)
    var snapshotDelaySeconds: Double = 0

    /// snapshot() を撃った瞬間に呼ぶ(段階の内訳の検証用)
    var onSnapshot: (() -> Void)?

    /// 読みの最中に待つ(呼び出しの重なりの検証用)
    var onSnapshotAwait: (() async -> Void)?

    func snapshot() async throws -> SnapshotResponse {
        try record("snapshot", "snapshot")
        onSnapshot?()
        await onSnapshotAwait?()
        if snapshotDelaySeconds > 0 { try await Task.sleep(for: .seconds(snapshotDelaySeconds)) }
        // 待ちの検証用: 台本があれば呼ばれた順に返し、尽きたら最後の1枚を返し続ける
        if !scriptedSnapshots.isEmpty {
            let next = scriptedSnapshots.removeFirst()
            snapshotResponse = next
            scriptConsumed = true
        } else if failAfterScripted, scriptConsumed {
            throw NSError(domain: "FakeDriver", code: 1, userInfo: [NSLocalizedDescriptionKey: "snapshot failed after the script ran out"])
        }
        return snapshotResponse
    }

    /// Android を模す(既定 false = iOS 相当)。true にすると MCP は必ず
    /// `snapshot(bypassingCache: true)` を撃つはずで、呼び出し記録で区別できる
    var supportsCacheBypass = false

    /// `raiseElementLimitOnNextSnapshot` に渡された値を撮った順に記録する。
    /// **既定実装は no-op なので、記録しないと「上限を上げたつもり」を検証できない**
    var elementLimits: [Int?] = []

    func raiseElementLimitOnNextSnapshot(_ max: Int?) { elementLimits.append(max) }

    func snapshot(bypassingCache: Bool) async throws -> SnapshotResponse {
        guard bypassingCache else { return try await snapshot() }
        try record("snapshot(fresh)", "snapshot")
        if !scriptedSnapshots.isEmpty {
            snapshotResponse = scriptedSnapshots.removeFirst()
            scriptConsumed = true
        } else if failAfterScripted, scriptConsumed {
            throw NSError(domain: "FakeDriver", code: 1, userInfo: [NSLocalizedDescriptionKey: "snapshot failed after the script ran out"])
        }
        return snapshotResponse
    }

    /// true なら、台本を1枚でも読んだ後に尽きた撮り直しは投げる(読み直しの失敗の検証用)
    var failAfterScripted = false
    private var scriptConsumed = false

    /// snapshot が順に返す台本(空 = snapshotResponse を返し続ける)。
    ///
    /// **罠**: 操作の前後で `value` だけが違う木を並べても **ref は進まない** ——
    /// `adoptSnapshot` は identity(ref / type / identifier / **label**)が同じなら世代を
    /// 使い回すので、`lastSnapshots` は同じ番号のまま更新される。「操作の後に木が進む」
    /// 経路(記録が別世代の木を見てしまう類の欠陥)を再現したいときは、
    /// **顔ぶれを変える**こと(要素を足す・ラベルを変える)。
    /// 実機では入力後に候補一覧が現れる等で自然に変わる —— それを知らずに value だけ
    /// 変える台本を書くと、**流れのテストが黙って空回りする**
    /// (DraftTypeSelectorTests の配線テストがこの形)
    var scriptedSnapshots: [SnapshotResponse] = []

    /// **既定実装は 501 を投げる**ので、上書きしないと ft_open_url の経路が一切テストできない
    /// (2026-08-16 に着地待ちの既定を入れたときに必要になった)。順序の検証に使うので記録する
    func openURL(_ url: String, bundleID: String?) async throws {
        try record("openURL(\(url))", "openURL")
    }

    /// 実機での 501("simulator-only")を模すための差し替え口。**`failing` の汎用 Boom は
    /// DriverError ではない**ので、`DriverError.badResponse` の status/body で分岐するテストは
    /// これを使う。設定が無ければ従来どおり成功する
    var clearAppDataError: Error?

    func clearAppData(bundleID: String) async throws {
        if let clearAppDataError {
            calls.append("clearAppData(\(bundleID))")
            throw clearAppDataError
        }
        try record("clearAppData(\(bundleID))", "clearAppData")
        onLifecycle?()
    }

    /// tap(ref:) / tap(x:y:) を撃った瞬間に呼ぶ(段階の内訳の検証用)
    var onTap: (() -> Void)?

    /// 設定すると waitForSettle がこれを返す(nil = 既定実装と同じ 501。MCPBatchWaitForSettleTests が 501 の形を見る)
    var waitForSettleResponse: WaitForSettleResponse?

    func waitForSettle(_ request: WaitForSettleRequest, timeoutSeconds: Double) async throws -> WaitForSettleResponse {
        try record("waitForSettle", "waitForSettle")
        guard let waitForSettleResponse else {
            throw DriverError.badResponse(status: 501, body: "This driver cannot capture the whole screen (waitForSettle)")
        }
        return waitForSettleResponse
    }

    /// tap のたびに木へ1行足す(ft_batch は tap の前後で木が同じなら「飲まれたかも」と結論を変える。
    /// その判定が主題でないテストで、実機のように tap が画面を変えた形にする)
    func changeTreeOnEveryTap() {
        onTap = { [unowned self] in
            snapshotResponse.elements.append(ElementInfo(
                ref: 9_000 + snapshotResponse.elements.count, type: "staticText", identifier: nil,
                label: "tapped \(snapshotResponse.elements.count)", value: nil, placeholder: nil, enabled: true,
                frame: FTRect(x: 0, y: 800, width: 10, height: 10), depth: 1))
        }
    }

    /// 回ごとに投げる・投げないを変えるテスト用
    var onTapThrowing: (() throws -> Void)?

    /// tap が投げるエラー(呼び出しは calls に積んでから投げる)。接続断・配達の注記の分岐を `call()` 経由で通すテスト用
    var tapError: Error?

    func tap(ref: Int) async throws {
        if tapClosesSystemAlert { scriptedSystemAlert = nil }
        lastActionNote = nil
        lastTapHitAreaMiss = nil
        try record("tap(ref:\(ref))", "tap")
        if let tapError { throw tapError }
        try onTapThrowing?()
        onTap?()
        lastActionNote = scriptedActionNote
        lastTapHitAreaMiss = scriptedHitAreaMiss
    }

    func tap(x: Double, y: Double) async throws {
        try record("tap(x:\(x),y:\(y))", "tap")
        if let tapError { throw tapError }
        onTap?()
    }

    /// true = ブリッジ側が打鍵を自分で検証すると名乗る(XCUITest ランナーと同じ立場)。ホストの読み返しを通さずに
    /// 配線だけを見るテスト用(この偽物は値を書き換えないので、読み返しを通すと「値が変わらない」で落ちる)
    var typedTextVerified = false
    var verifiesTypedText: Bool { typedTextVerified }
    /// 消去を打鍵の要求で引き受けるドライバ(XCUITest)を装う
    var clearsEmptyFieldWhileTyping = false
    /// type ごとの「消してから打つ」の指定(`TypeClearFirstScope`)
    private(set) var typedClearFirst: [Bool] = []
    private(set) var typedReturnFollows: [Bool] = []
    /// clearFirst の type が「前の中身を消せずに残した」と答える
    var leavesLeftover = false

    /// type が投げるエラー(呼び出しは calls に積んでから投げる)。DriverError の種類で案内が変わる経路のテスト用
    var typeError: Error?

    /// 打った直後の `lastActionNote`(Android の注入器が欄を読み返せたときの注記を模す)
    var scriptedTypeNote: String?

    /// まとめた type(clearFirst)を1回だけ「何も送っていない」で断る
    var refusesClearFirst = false

    func type(ref: Int?, text: String) async throws {
        typedClearFirst.append(TypeClearFirstScope.isOn)
        typedReturnFollows.append(TypeClearFirstScope.returnFollows)
        if refusesClearFirst, TypeClearFirstScope.isOn {
            throw ClearFirstRefused()
        }
        try record("type(ref:\(ref.map(String.init) ?? "nil"),text:\(text))", "type")
        if leavesLeftover, TypeClearFirstScope.isOn { TypeClearFirstScope.leftoverSeen?.value = true }
        if let typeError { throw typeError }
        if let scriptedTypeNote { lastActionNote = scriptedTypeNote }
        onType?()
    }

    func swipe(_ direction: FTSwipeDirection) async throws {
        try record("swipe(\(direction.rawValue))", "swipe")
    }

    /// **`calls` には積まない**(既存のテストが `swipe(up)` の等値・件数で見ているため)。
    /// 領域指定つきかどうかは経路そのものでしか判定できないので、最後の経路だけ別に持つ
    private(set) var lastSwipePath: FTSwipePath?

    func swipe(_ direction: FTSwipeDirection, intent: FTSwipeIntent, path: FTSwipePath?) async throws {
        lastSwipePath = path
        try await swipe(direction)
    }

    func press(ref: Int, duration: Double) async throws {
        try record("press(ref:\(ref),duration:\(duration))", "press")
    }

    /// **既定実装(AppDriver extension)は 501 を投げる**ので、上書きしないと座標形の
    /// ft_long_press(オフスクリーン拒否・書き方の文言)が一切テストできない
    func press(x: Double, y: Double, duration: Double) async throws {
        try record("press(x:\(x),y:\(y),duration:\(duration))", "press")
    }

    /// doubleTap を受けた時の `DoubleTapTargetScope.ref`
    private(set) var doubleTapScopeRef: Int?
    /// type を受けた後に呼ぶ(打った結果を次の木に表す)
    var onType: (() -> Void)?

    func doubleTap(x: Double, y: Double) async throws {
        doubleTapScopeRef = DoubleTapTargetScope.ref
        try record("doubleTap(x:\(x),y:\(y))", "doubleTap")
    }

    func drag(fromX: Double, fromY: Double, toX: Double, toY: Double,
              pressSeconds: Double, durationSeconds: Double) async throws {
        try record("drag(\(fromX),\(fromY)->\(toX),\(toY),duration:\(durationSeconds))", "drag")
    }

    private(set) var lastPinchDurationSeconds: Double?

    func pinch(frame: FTRect?, identifier: String?, scale: Double,
               durationSeconds: Double) async throws {
        lastPinchDurationSeconds = durationSeconds
        let target = frame.map { "\($0.x),\($0.y),\($0.width)x\($0.height)" } ?? "screen"
        try record("pinch(\(target),id:\(identifier ?? "nil"),scale:\(scale))", "pinch")
    }

    /// ピッカーのホイールの偽。撃った引数を `calls` に積み、`scriptedPickerFailure` があればそれで失敗する(止まった値の文言の写し)
    var scriptedPickerFailure: String?
    /// iOS の隣の行を押して合わせた回に、ドライバが持ち帰る他の輪の変化の写し
    var scriptedPickerTappedWheelChanges: [PickerValueMatch.WheelChange] = []
    func setPickerValue(ref: Int, frame: FTRect, identifier: String?, currentValue: String?,
                        value: String) async throws -> PickerValueOutcome {
        try record("setPickerValue(ref:\(ref),id:\(identifier ?? "nil"),current:\(currentValue ?? "nil"),value:\(value))", "setPickerValue")
        if let scriptedPickerFailure { throw DriverError.badResponse(status: 422, body: scriptedPickerFailure) }
        return PickerValueOutcome(value: value, steps: 1, tappedWheelChanges: scriptedPickerTappedWheelChanges)
    }

    /// スライダーの偽。撃った引数を `calls` に積み、`scriptedSliderFailure` があればそれで失敗する
    var scriptedSliderFailure: String?
    /// 422 = 止まった(失敗)・501 = このブリッジでは動かせない(呼び手が帯の上のタップへ回る)
    var scriptedSliderFailureStatus = 422
    func setSliderValue(ref: Int?, frame: FTRect, area: FTRect, identifier: String?, currentValue: String?,
                        value: Double) async throws -> SliderValueOutcome {
        try record("setSliderValue(ref:\(ref.map(String.init) ?? "nil"),id:\(identifier ?? "nil"),current:\(currentValue ?? "nil"),value:\(SliderValueLoop.format(value)))", "setSliderValue")
        if let scriptedSliderFailure { throw DriverError.badResponse(status: scriptedSliderFailureStatus, body: scriptedSliderFailure) }
        return SliderValueOutcome(value: SliderValueLoop.format(value), steps: 1)
    }

    /// **既定実装(AppDriver extension)は 501 を投げる**ので、上書きしないと ft_gesture が
    /// 一切テストできない。組み立てた `GestureRequest` を丸ごと控える(点ごとの座標/時刻は
    /// `calls` の文字列化では読みにくいので、等値比較したいテストは `lastGestureRequest` を見る)
    private(set) var lastGestureRequest: GestureRequest?

    func gesture(_ request: GestureRequest) async throws {
        lastGestureRequest = request
        try record("gesture(fingers:\(request.fingers.count))", "gesture")
    }

    var onRotate: (() -> Void)?
    /// **既定実装(AppDriver extension)は 501 を投げる**ので、上書きしないと ft_rotate の
    /// 整定ループが一切テストできない。要求された向きをそのまま「一致した」と返す
    func rotate(to orientation: FTOrientation) async throws -> FTOrientation {
        try record("rotate(\(orientation.rawValue))", "rotate")
        onRotate?()
        return orientation
    }

    /// ft_fold 用。観測は台本を先頭から消費し、最後の1件は残し続ける(空なら notFoldable)
    var scriptedFoldObservations: [FoldObservation] = []
    func setHingeAngle(degrees: Double) async throws {
        try record("setHingeAngle(\(degrees))", "setHingeAngle")
    }
    func foldObservation() async -> FoldObservation? {
        guard let first = scriptedFoldObservations.first else { return .notFoldable }
        if scriptedFoldObservations.count > 1 { scriptedFoldObservations.removeFirst() }
        return first
    }

    /// **既定実装(AppDriver extension)は no-op で記録しない**ので、上書きしないと
    /// 「portrait へ戻したときだけ呼ばれる」ことをテストできない
    func restoreOrientationIfNeeded() async throws {
        try record("restoreOrientationIfNeeded", "restoreOrientationIfNeeded")
    }

    func back() async throws { try record("back", "back") }
    func home() async throws { try record("home", "home") }
    func openAppSwitcher() async throws { try record("appSwitcher", "appSwitcher") }
    func pressEnter() async throws { try record("pressEnter", "pressEnter") }

    /// 非 nil なら hideKeyboard がこのエラーを投げる(iOS の 501 を再現する)
    var hideKeyboardError: Error?
    /// hideKeyboard が成功した直後に呼ぶ(閉じた後の木へ差し替える台本用)
    var onHideKeyboard: (() -> Void)?
    func hideKeyboard() async throws {
        try record("hideKeyboard", "hideKeyboard")
        if let hideKeyboardError { throw hideKeyboardError }
        onHideKeyboard?()
    }

    /// false = キーボードが出ていない台本(何も送らずに false を返す = Android のドライバと同じ)
    var keyboardShownForHide = true
    func hideKeyboardIfShown() async throws -> Bool {
        guard keyboardShownForHide else { return false }
        try await hideKeyboard()
        return true
    }

    /// clearInput が投げるエラー(呼び出しは calls に積んでから投げる)。ランナーの 422 の扱いを見るテスト用
    var clearInputError: Error?
    /// 先頭から順に1回ずつ投げる(尽きたら `clearInputError`)
    var clearInputErrors: [Error] = []

    func clearInput(ref: Int?) async throws {
        try record("clearInput(ref:\(ref.map(String.init) ?? "nil"))", "clearInput")
        if !clearInputErrors.isEmpty { throw clearInputErrors.removeFirst() }
        if let clearInputError { throw clearInputError }
        if clearInputEmptiesField {
            for i in snapshotResponse.elements.indices where ref == nil || snapshotResponse.elements[i].ref == ref {
                snapshotResponse.elements[i].value = ""
            }
        }
    }

    /// true なら clearInput が対象の欄の value を空にする(消した後の読み返しを本物らしくする)
    var clearInputEmptiesField = false

    func screenshot() async throws -> Data {
        try record("screenshot", "screenshot")
        // 台本があれば呼ばれた順に返す(ft_screenshot の imageHash×treeFingerprint 判定を
        // 「同じバイト列を2回」「別バイト列」で作り分けるため。空 = screenshotData を返し続ける
        if !scriptedScreenshots.isEmpty {
            return scriptedScreenshots.removeFirst()
        }
        return screenshotData
    }

    /// screenshot が順に返す台本。scriptedSnapshots と対になる(FakeDriver.snapshot 参照)
    var scriptedScreenshots: [Data] = []

    /// 非 nil なら terminate がこれを投げる(XCUITest ランナーの 409 = セッションが無い、の再現)
    var terminateError: Error?

    func terminate() async throws {
        try record("terminate", "terminate")
        if let terminateError { throw terminateError }
    }
}
