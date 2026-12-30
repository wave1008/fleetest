// inapp-boost モードで Compose 等 UIKit 非依存アプリの type を XCUITest 実行するための attach 用ドライバ。
// springboard 参照の SystemUIDriver とは別用途(こちらはテスト対象アプリ自身に attach する)。
//
// 順序契約は SystemUIDriver と同じ: activate は refFrames をクリアするため snapshot() でのみ
// activate し、tap()/type()/press() は session せず直前 snapshot の ref を使う。

import Foundation
import FTCore

public final class AppAttachDriver: AppDriver {
    private let client: BridgeClient
    private let bundleID: String
    /// このインスタンスで一度でも attach(activate)したか。
    ///
    /// **XCUITest ブリッジは run 内で使い回される**(別プロジェクト・別シナリオ間で再利用)ため、
    /// セッションが**前に attach した別アプリ**を指したまま来ることがある。その状態で ref 無しの
    /// ジェスチャを撃つと、ブリッジは「セッションはある」ので 409 を返さず、XCUI が
    /// `application ... is not running` で失敗する(実測: E2E-iOS の次に E2E-Flutter を
    /// 回した run で、Flutter の scrollTo が com.ftester.e2e.ios を掴んで失敗)。
    /// **ランナーはこの失敗でプロセスごと落ちる**(BridgeRouter.requireLiveApp のコメント参照)ため、
    /// 撃つ前に対象を自分の bundleID へ揃える。activate は refFrames をクリアするので
    /// **1インスタンス1回だけ**(= 1シナリオ1回。以降は snapshot() の activate が維持する)
    private var attached = false

    /// host: 主ドライバと同じ宛先(SystemUIDriver.init と同じ理由で既定を置かない)。
    /// physicalUDID: 実機なら渡すこと(SystemUIDriver.init と同じ理由で既定を置かない ——
    /// usb トンネルは host だけでは実機と判別できず token を取り逃す)
    public init(port: UInt16, host: String, bundleID: String, physicalUDID: String?) {
        self.client = BridgeClient(port: port, host: host, physicalUDID: physicalUDID)
        self.bundleID = bundleID
    }

    /// activate の前に聞く「起こしてはいけないか」(断り文。nil = 撃ってよい)。**判定と文言は呼び手が持つ**(シナリオ実行 =
    /// FTDriveCore の `revivalRefusal()`。back / tapAppIcon と同じ「このシナリオが止めた後」の判定の1箇所)。設定されていない
    /// (ライブ操作・MCP)ならこれまでどおり activate する
    public let revivalRefusal = LockedValue<(@Sendable () async -> String?)?>(nil)

    /// **このシナリオが止めた対象アプリを activate で起こさない**。XCUITest の activate は止まったアプリを起動するが、そのアプリには
    /// in-app ブリッジが載らない(注入は InAppLauncher の起動だけ)ので、操作は ✅ のまま後続が全部届かず、run はそれを
    /// ブリッジ不達として振り直した(`terminateApp()` → `rotateTo()` が M1Ultra 6/6。プロセスは居るのに答えない)
    /// `checkingProcess`: activate の前にプロセスの生死を聞くか(前面に居ない・回復のときだけ true。snapshot ごとの activate では
    /// 聞かない = 5 秒上限の照会を毎回払わない)。**止めたアプリの断りを先に見る**(このシナリオが止めたアプリは
    /// `appStoppedBySession` で断る。生死の照会を先にすると汎用の 503 に化ける)
    private func activateRunningApp(checkingProcess: Bool) async throws {
        if let gate = revivalRefusal.withLock({ $0 }), let message = await gate() {
            throw StoppedAppRefusal(message: message)
        }
        if checkingProcess { try await refuseIfAppGone() }
        try await client.activate(bundleID: bundleID)
    }

    /// ref を使わない操作の前に呼ぶ。ref を使う操作からは呼ばない(直前 snapshot で
    /// attached=true になっており、ここで activate すると refFrames が消えて別要素を指す)
    private func ensureAttached() async throws {
        // **付いた後も、ランナーのセッションが今も自分のアプリを指しているかを確かめる**。同じ XCUITest ブリッジを
        // 別の役(SpringBoard・別アプリを開く foreignApp、旧ランナーの SystemUIDriver)が黙って移すことがあり、
        // SpringBoard は動いているので 409/503 にならず、焦点を使う操作(ref なしの type・clearInput)が別の木の上で
        // 空振りする(E2E-Flutter S0010 の ref なしの clearInput が 422)。答えが無ければ従来どおり付いたものとみなす
        if attached {
            // 待ちは短い「1回だけ引く」上限(答えない = 判定材料なし)。駆動中の XCUITest は /status に答えないことがある
            guard let session = (try? await client.status(
                    timeout: BridgeLauncher.quickProbeTimeoutSeconds))?.sessionBundleID,
                  session != bundleID else { return }
        }
        try await attachOrActivate(checkingProcess: true)
        attached = true
    }

    /// **前面に居るなら activate せず付けるだけ**(attachOnly = 前面の確認だけ)。iPad では activate の直後のタッチが
    /// 飲まれる(文中リンクの OCR の点を撃つ tap が activate の約 70ms 後で毎回効かず、activate の無い2回目は
    /// 同じ点・同じ合成で効いた。iPhone では起きない)。前面に居ない・照会に答えない・付けられないときは従来どおり activate
    /// (home の後の背面のアプリを前へ戻す役はそちら)。前面の照会を先にするのは、attachOnly が前面に来るまで 5 秒待つため。
    /// **snapshot もここを通す**: 直後に ref で撃つ tap・長押しが iPad で毎回消え、ステップは ✅ のままだった
    /// (activate の応答から約 0.25 秒以内のタッチが 0/8。attachOnly なら 4/4)
    private func attachOrActivate(checkingProcess: Bool) async throws {
        if (try? await client.isAppForeground(bundleID: bundleID)) == true {
            // セッションが既に自分のアプリなら付け直さない。実機では新しい proxy の state が前面でも false のことがあり、
            // attachOnly は 5 秒待って 500 になる(`handleAppState`)= 読むたびに 5 秒払って activate へ落ちる
            let session = (try? await client.status(timeout: BridgeLauncher.quickProbeTimeoutSeconds))?.sessionBundleID
            if session == bundleID { return }
            if (try? await client.attach(bundleID: bundleID)) != nil { return }
        }
        try await activateRunningApp(checkingProcess: checkingProcess)
    }

    /// ref を使わない操作の失敗からの回復(activate して呼び手が1回だけ撃ち直す)。**ref を使う操作では使わない**。
    /// 409 = セッション無し → 付け直せば通る。503 = **セッションのアプリが動いていない**(BridgeRouter.requireLiveApp)——
    /// セッションが自分のアプリを指していれば、そのアプリが落ちている事実なので起こさずに投げる(activate は in-app ブリッジ無しで
    /// 最初の画面から起動し、撃ち直しが読んでいない画面で成功する)。別のアプリを指していた(付け直しが照会に答えず揃わなかった)ときだけ
    /// 付け直す。照会に答えないときは投げる側(落ちたアプリを起こすほうが害が大きい)
    private func recoverSession(after error: Error) async throws {
        switch error as? DriverError {
        case .badResponse(409, _)?:
            break
        case .appNotRunning?, .badResponse(503, _)?:
            let session = (try? await client.status(timeout: BridgeLauncher.quickProbeTimeoutSeconds))?.sessionBundleID
            guard let session, session != bundleID else { throw error }
        default:
            throw error
        }
        try await activateRunningApp(checkingProcess: true)
    }

    /// activate の前に聞くアプリのプロセスの生死(true = 居る / false = 居ない / nil = 判定できない)。呼び手が注入する
    /// (シナリオ実行 = Simulator の launchctl。無ければ判定しない)。**前面に居ない・回復のときだけ聞く**(毎回の activate では聞かない =
    /// snapshot ごとに 5 秒上限の照会を払わない)
    public let appIsRunning = LockedValue<(@Sendable (String) async -> Bool?)?>(nil)

    /// 居ないと確かめられたら activate を撃たない(冷間起動 = in-app ブリッジ無しで最初の画面から起動し、この手が別の画面で成功する)
    private func refuseIfAppGone() async throws {
        guard let probe = appIsRunning.withLock({ $0 }), await probe(bundleID) == false else { return }
        throw DriverError.appNotRunning(detail: Self.appGoneMessage(bundleID: bundleID))
    }

    /// 対象アプリが前面にいないと確かめられたか(`rotate` の付け直しを外す材料)。答えない・食い違うときは false
    /// **前面かを先に聞く**(前面なら 5 秒上限のプロセス照会を払わない = `activateRunningApp` と同じ方針)
    private func appConfirmedOutOfForeground() async -> Bool {
        let target = try? await client.isAppForeground(bundleID: bundleID)
        if target == true { return false }
        let running: Bool? = if let probe = appIsRunning.withLock({ $0 }) { await probe(bundleID) } else { nil }
        if running == false { return true }
        let home = target == false ? (try? await client.isAppForeground(bundleID: "com.apple.springboard")) : nil
        return Self.outOfForeground(processRunning: running, targetForeground: target, homeScreenInFront: home)
    }

    /// 判定そのもの(照会の答えだけから決める純粋関数)。プロセスが居ない、または対象が前面でないと答えホーム画面が前面のときだけ真。
    /// 対象の false だけでは言わない(セッション外の proxy の state は実機で前面のアプリにも false = `handleAppState`)
    static func outOfForeground(processRunning: Bool?, targetForeground: Bool?, homeScreenInFront: Bool?) -> Bool {
        if processRunning == false { return true }
        return targetForeground == false && homeScreenInFront == true
    }

    static func appGoneMessage(bundleID: String) -> String {
        "the app \(bundleID) is not running (it was not launched in this scenario, or it crashed or exited), so this step was not sent. It is not relaunched here:"
            + " a relaunch starts from the first screen without the in-app bridge, so the step would act on a screen the"
            + " scenario did not read. Start it again with launchApp"
    }

    public func snapshot() async throws -> SnapshotResponse {
        try await snapshot(bypassingCache: false)
    }

    /// bypassingCache 版の素通し(既定実装に任せるとフラグが落ちて最内へ届かない。
    /// SnapshotCacheBypassForwardingTests がラッパー全体でこれを守る)。
    /// **attach の前処理は必ずこちらに置く** —— snapshot() を素通し側にすると片方だけ attach を飛ばす
    /// **転送必須**(既定実装 nil に落ちると、ラッパー越しでは常に「答えられない」になる。
    /// AppDriver.hittable の doc と AppDriverDefaultDispatchTests 参照)
    public func hitTest(ref: Int) async throws -> HitTestAnswer {
        try await client.hitTest(ref: ref)
    }
    public func hitTestWithPoint(ref: Int) async throws -> HitTestDetail {
        try await client.hitTestWithPoint(ref: ref)
    }

    /// **転送必須**。ref は `client`(XCUITest ブリッジ)の最後の木のもの = hitTest(ref:) と同じ宛先
    public func elementRenderer(ref: Int) async -> String? { await client.elementRenderer(ref: ref) }

    /// **転送必須**(同上)。ランナーのセッションが自分のアプリを指していなければ、先に attach(attachOnly = 起動も
    /// 前面化もしない)してから聞く —— inapp-boost モードはアプリを in-app 側で起こすのでランナーにセッションが無く、
    /// そのまま聞くと「no session」で全部「答えられない」に落ちていた(デバイスで実測。偽ドライバの単体テストでは通らない)。
    /// activate(`ensureAttached`)は使わない = 照会のために画面を動かさない
    public func hitTest(query: HitTestQuery) async -> HitTestAnswer {
        await hitTestWithPoint(query: query).answer
    }
    public func hitTestWithPoint(query: HitTestQuery) async -> HitTestDetail {
        let session = (try? await client.status(timeout: BridgeLauncher.quickProbeTimeoutSeconds))?.sessionBundleID
        if session != bundleID {
            guard (try? await client.attach(bundleID: bundleID)) != nil else { return HitTestDetail(answer: .unavailable) }
        }
        return await client.hitTestWithPoint(query: query)
    }

    public func snapshot(bypassingCache: Bool) async throws -> SnapshotResponse {
        try await attachOrActivate(checkingProcess: false)
        attached = true
        var response = try await client.snapshot(bypassingCache: bypassingCache)
        response.elements = SnapshotDedupe.wrapperScrollMerge(response.elements)
        return response
    }

    /// **`snapshot(bypassingCache:)` の非 activate 版**(HybridFallbackDriver 専用)。
    /// 通常経路は前面に居なければ activate する契約(上のメソッド参照)だが、それは
    /// home()/openAppSwitcher() で背面化した対象を**読むだけで前面へ戻してしまう**
    /// (発覚: MCP の snapshot が「最後の状態」の案内に反して、読むたびに
    /// 前面へ戻された「今の」アプリの木を返していた)。activate を挟まないので、
    /// セッションのアプリが前面に無ければランナー側 `requireForegroundApp()` が 422 で断る ——
    /// **ここで activate へフォールバックしない**(呼び手には「アプリが背面にある」とそのまま伝わる)
    func snapshotWithoutReactivating(bypassingCache: Bool) async throws -> SnapshotResponse {
        var response = try await client.snapshot(bypassingCache: bypassingCache)
        response.elements = SnapshotDedupe.wrapperScrollMerge(response.elements)
        return response
    }
    /// **転送必須**(既定実装に任せると最内のブリッジ接続へ届かず、上げたつもりで 120 のまま)
    public func raiseElementLimitOnNextSnapshot(_ max: Int?) {
        client.raiseElementLimitOnNextSnapshot(max)
    }
    public var supportsCacheBypass: Bool { client.supportsCacheBypass }
    public var treeLagsBehindMotion: Bool { client.treeLagsBehindMotion }
    public var pointScale: Double { client.pointScale }
    public var verifiesTypedText: Bool { client.verifiesTypedText }
    public var retapsFocusedFieldWithoutPriorTap: Bool { client.retapsFocusedFieldWithoutPriorTap }
    public var clearsEmptyFieldWhileTyping: Bool { client.clearsEmptyFieldWhileTyping }
    public var tapsWithSystemTouch: Bool { client.tapsWithSystemTouch }

    /// タッチ(tap・press・doubleTap)は `fresh` で包む: この間の操作は in-app ブリッジが撃っており、ランナーの木の履歴は
    /// その変化を見ていない(古い読みと同じ署名を「ずっと静止」と読んで遷移の途中に撃たせない。`StableBeforeTouch`)
    private func fresh<T>(_ body: () async throws -> T) async rethrows -> T {
        try await StableBeforeTouchOverride.$ignoreEarlierReads.withValue(true) { try await body() }
    }

    public func tap(ref: Int) async throws { try await fresh { try await client.tap(ref: ref) } }
    /// ref 無し(フォーカス中要素への入力)は swipe と同じ回復を入れる(下の swipe のコメント参照)。
    /// **ref 有りには入れない**: activate が refFrames をクリアするため再試行時に別要素を指す
    public func type(ref: Int?, text: String) async throws {
        guard ref == nil else { return try await client.type(ref: ref, text: text) }
        try await ensureAttached()
        do {
            try await client.type(ref: nil, text: text)
        } catch {
            try await recoverSession(after: error)
            try await client.type(ref: nil, text: text)
        }
    }
    /// pressEnter も ref を使わないので swipe と同じ回復を入れる(下の swipe のコメント参照)。
    /// in-app が 409 を返して初めてここへ来るため、attach 前=セッション無しに当たりやすい
    public func pressEnter() async throws {
        try await ensureAttached()
        do {
            try await client.pressEnter()
        } catch {
            try await recoverSession(after: error)
            try await client.pressEnter()
        }
    }
    public func press(ref: Int, duration: Double) async throws {
        await InAppTouchClock.separate()
        try await fresh { try await client.press(ref: ref, duration: duration) }
    }
    /// 座標も ref を使わないので撃つ前に対象へ揃える(揃えないと前に attach した別アプリを指したまま
    /// ランナーが「対象アプリが動いていない」(503)で断る。文中リンクの OCR の点を撃つ経路で踏む)
    public func tap(x: Double, y: Double) async throws {
        try await ensureAttached()
        try await fresh { try await client.tap(x: x, y: y) }
    }

    /// ref を使わないので pressEnter と同じ回復を入れる(上の pressEnter のコメント参照)
    public func hideKeyboard() async throws {
        try await ensureAttached()
        do {
            try await client.hideKeyboard()
        } catch {
            try await recoverSession(after: error)
            try await client.hideKeyboard()
        }
    }

    /// ref 無し(フォーカス中要素のクリア)は type と同じ回復を入れる。ref 有りには入れない
    /// (activate が refFrames をクリアするため再試行時に別要素を指す)
    public func clearInput(ref: Int?) async throws {
        guard ref == nil else { return try await client.clearInput(ref: ref) }
        try await ensureAttached()
        do {
            try await client.clearInput(ref: nil)
        } catch {
            try await recoverSession(after: error)
            try await client.clearInput(ref: nil)
        }
    }

    /// back は drag と同じ扱い(座標操作でセッションが要る。BridgeClient.back() は内部で
    /// snapshot+drag するため home/appSwitcher のようなセッション不要経路ではない)
    public func back() async throws {
        try await ensureAttached()
        do {
            try await client.back()
        } catch {
            try await recoverSession(after: error)
            try await client.back()
        }
    }

    /// swipe は ref を使わないので、事前に attach を揃え(ensureAttached)、それでも
    /// 409/503 なら activate して1回だけ再試行する。snapshot() を経ずに swipe が先に来るシナリオ
    /// (scrollTo が最初の操作)が
    /// あり、そのままだと 409 で落ちる(TestProjects/E2E-iOS の inapp 実行で顕在化。
    /// Compose 版は press のフォールバックが先に snapshot=activate していて露呈していなかった)。
    /// ref を使う tap/type/press には同じ回復を入れない: activate は refFrames をクリアするため、
    /// 再試行時には直前 snapshot の ref が別要素を指してしまう。
    public func swipe(_ direction: FTSwipeDirection) async throws {
        try await swipe(direction, intent: .gesture, path: nil)
    }

    /// 用途つき版の素通し(FastLaunchDriver の注記と同じ理由)。
    /// **client.swipe へ intent と path を渡す**(落とすと用途別のジェスチャ調整と
    /// スクロール領域の指定が丸ごと効かなくなる)
    public func swipe(_ direction: FTSwipeDirection, intent: FTSwipeIntent,
                      path: FTSwipePath?) async throws {
        try await ensureAttached()
        do {
            try await client.swipe(direction, intent: intent, path: path)
        } catch {
            try await recoverSession(after: error)
            try await client.swipe(direction, intent: intent, path: path)
        }
    }
    /// drag も ref を使わないので swipe と同じ 409 回復を入れる(座標は対象アプリのセッションが要る)。
    /// in-app は drag を実装しないため、inapp-boost モードのスクロール探索の空打ちはここへ回ってくる
    public func drag(fromX: Double, fromY: Double, toX: Double, toY: Double,
                     pressSeconds: Double, durationSeconds: Double) async throws {
        try await ensureAttached()
        do {
            try await client.drag(fromX: fromX, fromY: fromY, toX: toX, toY: toY,
                                  pressSeconds: pressSeconds, durationSeconds: durationSeconds)
        } catch {
            try await recoverSession(after: error)
            try await client.drag(fromX: fromX, fromY: fromY, toX: toX, toY: toY,
                                  pressSeconds: pressSeconds, durationSeconds: durationSeconds)
        }
    }

    /// 座標ロングプレスも ref を使わないので drag と同じ 409 回復を入れる。
    /// **既定実装(501)に落としてはいけない**: inapp-boost モードのフォールバックで in-app が長押しを
    /// 持たない(501)ぶんをここが受けるため、無いと「どちらの経路でも 501」になる
    /// (MCP のブリッジ追従で実際に踏んだ)
    public func press(x: Double, y: Double, duration: Double) async throws {
        try await ensureAttached()
        await InAppTouchClock.separate()
        do {
            try await fresh { try await client.press(x: x, y: y, duration: duration) }
        } catch {
            try await recoverSession(after: error)
            try await fresh { try await client.press(x: x, y: y, duration: duration) }
        }
    }

    /// hold も ref を使わない(座標)ので press と同じ 409 回復を入れる。
    /// **既定実装(501)に落としてはいけない**: in-app に /hold は無いので inapp-boost モードのフォールバックは
    /// 必ずここを経由する
    public func hold(x: Double, y: Double, duration: Double) async throws {
        try await ensureAttached()
        await InAppTouchClock.separate()
        do {
            try await client.hold(x: x, y: y, duration: duration)
        } catch {
            try await recoverSession(after: error)
            try await client.hold(x: x, y: y, duration: duration)
        }
    }

    /// doubleTap / pinch も ref を使わない(座標・identifier)ので drag と同じ 409 回復を入れる。
    /// in-app が 501 を返す組み合わせ(UIKit/SwiftUI)の inapp-boost モードのピンチはここへ回ってくる
    public func doubleTap(x: Double, y: Double) async throws {
        try await ensureAttached()
        await InAppTouchClock.separate()
        do {
            try await fresh { try await client.doubleTap(x: x, y: y) }
        } catch {
            try await recoverSession(after: error)
            try await fresh { try await client.doubleTap(x: x, y: y) }
        }
    }

    public func pinch(frame: FTRect?, identifier: String?, scale: Double,
                      durationSeconds: Double) async throws {
        try await ensureAttached()
        do {
            try await client.pinch(frame: frame, identifier: identifier, scale: scale,
                                   durationSeconds: durationSeconds)
        } catch {
            try await recoverSession(after: error)
            try await client.pinch(frame: frame, identifier: identifier, scale: scale,
                                   durationSeconds: durationSeconds)
        }
    }

    /// pickerWheel は frame で引く(ref を使わない)ので pinch と同じ 409 回復を入れる。
    /// **既定実装(501)に落とさない**: in-app が持たない inapp-boost モードの操作はここを経由する
    public func setPickerValue(ref: Int, frame: FTRect, identifier: String?, currentValue: String?,
                               value: String) async throws -> PickerValueOutcome {
        try await ensureAttached()
        do {
            return try await client.setPickerValue(ref: ref, frame: frame, identifier: identifier,
                                                   currentValue: currentValue, value: value)
        } catch {
            try await recoverSession(after: error)
            return try await client.setPickerValue(ref: ref, frame: frame, identifier: identifier,
                                                   currentValue: currentValue, value: value)
        }
    }

    public func setSliderValue(ref: Int?, frame: FTRect, area: FTRect, identifier: String?, currentValue: String?,
                               value: Double) async throws -> SliderValueOutcome {
        try await ensureAttached()
        do {
            return try await client.setSliderValue(ref: ref, frame: frame, area: area, identifier: identifier,
                                                   currentValue: currentValue, value: value)
        } catch {
            try await recoverSession(after: error)
            return try await client.setSliderValue(ref: ref, frame: frame, area: area, identifier: identifier,
                                                   currentValue: currentValue, value: value)
        }
    }

    /// gesture も座標だけで完結するので pinch と同じ 409 回復を入れる
    public func gesture(_ request: GestureRequest) async throws {
        try await ensureAttached()
        do {
            try await client.gesture(request)
        } catch {
            try await recoverSession(after: error)
            try await client.gesture(request)
        }
    }

    /// rotate も ref を使わないので pinch と同じ回復を入れる(上の pinch のコメント参照)。
    /// **対象アプリが前面にいない(止まっている・背面にある)と確かめられたら、付け直さずそのままランナーの /rotate を撃つ**
    /// (人はアプリが止まっていても裏にあっても端末を回せる。付け直す activate は、`home()` の後に撃つと背面のアプリを黙って
    /// 前面へ戻し、止まったアプリは `refuseIfAppGone` で断っていた)。home / appSwitcher と同じ、セッション不要の端末の操作。
    /// ランナーはアプリの窓を読まずに端末の向きだけを変え、`unconfirmed` を返す(`consumeRotationUnconfirmed`)。
    /// 前面にいないと言うのは、プロセスが居ない(`appIsRunning` = false)か、ホーム画面が前面(SpringBoard のアイコンが木にある)と
    /// 確かめたときだけ。対象の `isAppForeground == false` だけでは言わない(セッション外の proxy の state は実機で前面のアプリにも
    /// false を返す = `handleAppState` のコメント。そこで外すと向きを確かめずに緑になる)。言えないときは従来どおり付け直す
    public func rotate(to orientation: FTOrientation) async throws -> FTOrientation {
        rotationUnconfirmed.withLock { $0 = nil }
        if await appConfirmedOutOfForeground() {
            let settled = try await client.rotate(to: orientation)
            let reason = client.consumeRotationUnconfirmed() ?? RotateResponse.appNotInForegroundReason
            rotationUnconfirmed.withLock { $0 = reason }
            return settled
        }
        // 前面外と確かめられないときは断らずに従来どおり付け直す(別のアプリ・スイッチャーなら activate で前へ戻る)。
        // 対象の false で断ると実機の inapp-boost では前面のアプリでも断る(セッション外の proxy の state は false、
        // attachOnly も同じ state を 5 秒待って 500 = `handleAppState`)
        try await ensureAttached()
        do {
            return try await client.rotate(to: orientation)
        } catch {
            try await recoverSession(after: error)
            return try await client.rotate(to: orientation)
        }
    }

    private let rotationUnconfirmed = LockedValue<String?>(nil)

    public func consumeRotationUnconfirmed() -> String? {
        let reason = rotationUnconfirmed.withLock { state -> String? in
            let value = state
            state = nil
            return value
        }
        return reason ?? client.consumeRotationUnconfirmed()
    }

    /// client 側の originalOrientation が nil(未 rotate)なら no-op で返る。rotate 済みなら
    /// そのとき既に attach 済みなので、ここで追加の ensureAttached は不要
    public func restoreOrientationIfNeeded() async throws {
        try await client.restoreOrientationIfNeeded()
    }

    /// home / appSwitcher は XCUITest ブリッジ側が**セッション不要**で処理する
    /// (XCUIDevice / springboard 座標。Runner の BridgeRouter.handleHome / handleAppSwitcher)。
    /// activate を挟まない = 対象アプリを前面に戻してしまわない。
    /// **返す前に対象アプリが前面から外れたのを確かめ、外れなければ押し直す**(ランナーがセッションのアプリで確かめられる経路
    /// = BridgeRouter.handleHome の `verifiable` と同じ形)。inapp-boost ではランナーのセッションが SpringBoard のままなので
    /// ランナーの /home は確かめずに返る。①返った直後の約 0.2〜0.45 秒は /appstate が前面と答え in-app は inactive のまま
    /// 読み・操作を受けた(18周目 im4 F2/F3)②Simulator でスイッチャーから押すとアプリへ戻り、前面のまま ✅ を返して後続の
    /// tap が押された(19周目 im4 F2: 2 秒・20 回聞き直して前面のまま。2 回目の home でホームへ出る)。
    /// 答えない・失敗するときは黙って返す(推測で失敗にしない。撃つ前の門 StepExecutor.backgroundedAppRefusal が聞き直す)
    public func home() async throws {
        for attempt in 1...Self.homeAttempts {
            try await client.home(bundleID: bundleID)
            guard await staysInForeground() else { return }
            if attempt == Self.homeAttempts {
                throw DriverError.badResponse(status: 422, body: "the home gesture was sent \(attempt) times but \(bundleID)"
                    + " is still in the foreground. Retry, or bring the home screen up by hand")
            }
        }
    }
    /// 上限まで前面と答え続けたら true。答えない・外れたと答えたら false
    private func staysInForeground() async -> Bool {
        let deadline = Date().addingTimeInterval(homeLeaveWindow)
        while Date() < deadline {
            guard (try? await client.isAppForeground(bundleID: bundleID)) == true else { return false }
            try? await Task.sleep(for: .milliseconds(100))
        }
        return true
    }
    /// ランナーの `homeAttempts` / `homeSettleSeconds`(BridgeRouter.swift)と同じ値・根拠(物理 iPhone で押して 1 秒以内に外れる
    /// 実測の倍)。手元の Simulator の実測は返ってから約 0.45 秒
    static let homeAttempts = 3
    static let homeLeaveSeconds = 2.0
    /// テストだけが縮める(既定は `homeLeaveSeconds`。AppAttachDriverAttachTests が既定をリテラルで固定する)
    var homeLeaveWindow = AppAttachDriver.homeLeaveSeconds
    public func setHingeAngle(degrees: Double) async throws { try await client.setHingeAngle(degrees: degrees) }
    public func foldObservation() async -> FoldObservation? { await client.foldObservation() }
    public func continueAfterFold() async { await client.continueAfterFold() }
    public func openAppSwitcher() async throws { try await client.openAppSwitcher() }

    public func screenshot() async throws -> Data { try await client.screenshot() }
    /// ensureAttached を挟まない(screenshot と同じ全画面の撮影でセッション不要。
    /// activate は待っている画面を動かしうる)
    public func waitForSettle(_ request: WaitForSettleRequest,
                              timeoutSeconds: Double) async throws -> WaitForSettleResponse {
        try await client.waitForSettle(request, timeoutSeconds: timeoutSeconds)
    }
    public func status() async throws -> StatusResponse { try await client.status() }
    // simctl/devicectl 経由のホスト操作でセッション不要(isAppForeground と同じくそのまま使える)
    public func openURL(_ url: String, bundleID: String?) async throws {
        try await client.openURL(url, bundleID: bundleID)
    }
    public func addMedia(path: String) async throws { try await client.addMedia(path: path) }
    /// **素通しが必須**: 既定実装(no-op)に落ちると、inapp-boost モードで WebViewDelegatingDriver がこの
    /// インスタンス(XCUITest 接続=springboard を見られる側)へ回した同意ステップが握りつぶされる
    public func acknowledgeOpenURLConsentIfPresent(bundleID: String, url: String) async {
        await client.acknowledgeOpenURLConsentIfPresent(bundleID: bundleID, url: url)
    }

    // ライフサイクル・install/uninstall はアプリ本体(primary=in-app)が担う。attach 用では no-op。
    public func install(packagePath: String) async throws -> String? { nil }
    public func uninstall(bundleID: String) async throws {}
    public func launch(bundleID: String) async throws {}
    /// 状態を保ったまま前面へ戻す(home() の後)。**既定実装(launch = 何もしない)に落とさない** —— 戻していないのに成功を返す。
    /// 対象のアプリだけ。プロセスが居なければ起こさずに投げる(in-app ブリッジ無しの冷間起動になる)
    public func activate(bundleID: String) async throws {
        guard bundleID == self.bundleID else {
            throw DriverError.badResponse(status: 422, body: "this driver is attached to \(self.bundleID), not \(bundleID)")
        }
        try await activateRunningApp(checkingProcess: true)
        attached = true
    }
    /// セッションを持つのは XCUITest 側だけなので、ここは素通しする(no-op にしない)
    public func attach(bundleID: String) async throws { try await client.attach(bundleID: bundleID) }
    public func terminate() async throws {}
    public func clearAppData(bundleID: String) async throws {}
    // /appstate はセッション不要の読み取り。attach 用も実体は BridgeClient なのでそのまま使える
    public func isAppForeground(bundleID: String) async throws -> Bool {
        try await client.isAppForeground(bundleID: bundleID)
    }
    public func foregroundAppID() async -> Probe<String> { await client.foregroundAppID() }
    public func systemAlert() async -> Probe<SystemAlertProbeResponse> { await client.systemAlert() }
    public func systemUITree() async -> Probe<SnapshotResponse> { await client.systemUITree() }
    public func systemUICovering() async -> Probe<SystemUICoveringResponse> { await client.systemUICovering() }
    public var lastActionNote: String? { client.lastActionNote }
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
    public func backGestureEdgeWidths() async -> (left: Double, right: Double, bottom: Double)? {
        await client.backGestureEdgeWidths()
    }
}
