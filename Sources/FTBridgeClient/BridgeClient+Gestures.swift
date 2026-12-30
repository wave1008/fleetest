// BridgeClient の画面を触る操作(タップ・入力・スワイプ・ピッカー・スライダー・回転・長押し)。

import Foundation
import FTCore
import Synchronization

extension BridgeClient {
    /// ステップ実行器の期待(`RefExpectationScope`)が自分の最新の表と食い違えば撃たずに断る(Safari の DOM の ref は表に無いので照合しない)
    private func refuseIfStepExpectationContradicts(_ ref: Int) throws {
        guard let expected = RefExpectationScope.expected, let latest = refExpectations[ref],
              RefExpectationScope.contradicts(expected, latest: latest) else { return }
        throw DriverError.staleRef(detail: RefExpectationScope.refusalDetail(ref: ref, expected: expected, latest: latest))
    }

    /// 画面を触る操作の始まり: 前の操作の注記・当たり判定の外れ・届け方を消す(残すと次の操作のステップに前の事実が付く)。
    /// 触る操作を足したらここを通す(`ActionNoteResetScanTests` が走査する)
    func beginAction() {
        lastActionNote = nil
        lastTapHitAreaMiss = nil
        lastTapDelivery = nil
        lastBackCrossedTappables = false
    }

    /// 操作の前に読んだ木の注記(取りこぼしの申告 = snapshot の `note`)を、その操作の注記に足す。操作の `beginAction` が消した分を戻す
    /// (先に木を読んでから撃つ経路 = `back()`・`InAppDriver.tap(x:y:)` が使う)
    func appendActionNote(_ note: String?) {
        guard let note else { return }
        lastActionNote = [lastActionNote, note].compactMap { $0 }.joined(separator: " / ")
    }

    /// 押す前の待ちの所要を、束ねているステップの足跡へ(束ねていない呼び手では何もしない)
    static func recordSettleWait(_ res: OKResponse) {
        guard let ms = res.stableWaitMs else { return }
        StepTraceSink.record(.touchSettleWait, ["ms": String(ms)])
    }

    /// 入力の要求を断られたら、本文を足跡へ残して投げ直す(呼び手は断りをもう一方のブリッジへ回し、DSL の文言には本文を載せない)
    static func recordingRefusal<T>(_ route: String, _ send: () async throws -> T) async throws -> T {
        do { return try await send() } catch {
            if let facts = InputRefusalTrace.facts(route: route, error: error) { StepTraceSink.record(.inputRefused, facts) }
            throw error
        }
    }

    public func tap(ref: Int) async throws {
        beginAction()
        try refuseIfStepExpectationContradicts(ref)
        if let center = browserDOMCenters[ref] {
            try await tap(x: center.x, y: center.y)
            return
        }
        let probe = Self.staleTapProbeEnabled(ProcessInfo.processInfo.environment) ? true : nil
        let res: OKResponse = try await post("/tap", body: TapRequest(ref: ref, expect: refExpectations[ref],
                                                                      probeStaleRef: probe,
                                                                      handOffWhenHitElsewhere: RealTouchHandOffScope.enabled ? true : nil),
                                             timeout: interactionTimeout)
        lastActionNote = res.note
        lastTapHitAreaMiss = res.hitAreaMiss
        Self.recordSettleWait(res)
        lastTapDelivery = res.tapDelivery
    }

    /// **測定用の保守者のスイッチ**(`=1` のときだけ)。ref の `/tap` に `probeStaleRef` を付け、XCUITest ランナーが撃つ直前に
    /// 撮り直して古い ref を数える(1回 30〜120ms = 既定では撃たない)。シナリオの子へ届くのは `FT_` 接頭辞が
    /// `ScenarioSandbox.inheritedEnvironmentPrefixes` の許可リストを通るから(子の環境は許可リストで絞られる)
    public static let staleTapProbeKey = "FT_STALE_TAP_PROBE"

    static func staleTapProbeEnabled(_ environment: [String: String]) -> Bool {
        environment[staleTapProbeKey] == "1"
    }

    /// tap(ref:) が受け取った OKResponse.hitAreaMiss(AppDriver.lastTapHitAreaMiss)。tap(ref:) の冒頭でクリア
    public private(set) var lastTapHitAreaMiss: TapHitAreaMiss? {
        get { mutable.withLock { $0.lastTapHitAreaMiss } }
        set { mutable.withLock { $0.lastTapHitAreaMiss = newValue } }
    }

    /// 直前の back() が道筋に空きが無く、押せる要素を横切る高さで撃ったか(`AppDriver.lastBackCrossedTappables`)。beginAction でクリア
    public private(set) var lastBackCrossedTappables: Bool {
        get { mutable.withLock { $0.lastBackCrossedTappables } }
        set { mutable.withLock { $0.lastBackCrossedTappables = newValue } }
    }

    /// tap(ref:) が受け取った OKResponse.tapDelivery(AppDriver.lastTapDelivery)。tap(ref:) の冒頭でクリア
    public private(set) var lastTapDelivery: TapDelivery? {
        get { mutable.withLock { $0.lastTapDelivery } }
        set { mutable.withLock { $0.lastTapDelivery = newValue } }
    }

    public func tap(x: Double, y: Double) async throws {
        beginAction()
        // XCUITest ランナーは押す前の待ちが上限で切れたことを note で返す(tap(ref:) と同じく運ぶ)
        let res: OKResponse = try await post("/tap", body: TapRequest(x: x, y: y),
                                             timeout: interactionTimeout)
        lastActionNote = res.note
        Self.recordSettleWait(res)
        if let receipt = res.tapReceipt {
            StepTraceSink.record(.coordinateTapReceipt, [
                "point": "\(StepTraceFormat.number(x)),\(StepTraceFormat.number(y))", "window": receipt.window,
                "receiver": receipt.receiver ?? "none", "delivery": receipt.delivery.rawValue])
        }
    }

    /// 入力の要求に載せるランナーの ref。DOM の欄(`browserDOMCenters`)はランナーが知らないので、置き換えた a11y の欄があればその ref、
    /// 無ければ座標で焦点を立てて nil(焦点中の欄へ打つ。ランナーの requireKeyboardFocus が確かめる)。
    /// 断りは 400 = 何も送っていない / 412 = 押した後。**409・422 を使わない** —— 409 は `SessionRecoveryDriver` がセッションの消失と読み、
    /// どちらも `DriverError.isClearInputFallback` が「ref 無しで消してよい」と読む(断った別の欄を消す)
    private func runnerFieldRef(_ ref: Int?, action: String) async throws -> Int? {
        guard let ref else { return nil }
        try refuseIfStepExpectationContradicts(ref)
        guard let center = browserDOMCenters[ref] else { return ref }
        let (bridgeRef, page) = mutable.withLock { ($0.domBridgeRefs[ref], $0.appWebPage) }
        if let bridgeRef { return bridgeRef }
        if let page, await page.markFocusTarget(x: center.x, y: center.y) != true {
            throw DriverError.badResponse(status: 400, body: "the web page could not confirm the field to act on, so \(action)"
                + " could act on another field (nothing was sent)")
        }
        try await tap(x: center.x, y: center.y)
        if let page, await !page.focusMoved() {
            throw DriverError.badResponse(status: 412, body: "the web page's focus did not move to the tapped field, so \(action)"
                + " would act on another field")
        }
        return nil
    }

    public func type(ref: Int?, text: String) async throws {
        beginAction()
        let ref = try await runnerFieldRef(ref, action: "typing")
        func send(clearFirst: Bool) async throws -> OKResponse {
            let request = TypeRequest(ref: ref, text: text, expect: ref.flatMap { refExpectations[$0] },
                                      focusTapWhenImeHidden: Self.focusTapWhenImeHidden(for: mutable.withLock { $0.appUIFramework }, ref: ref),
                                      clearFirst: clearFirst ? true : nil,
                                      focusWaitMs: ref == nil ? FocusedInputProbe.current?.focusWaitMs : nil,
                                      replaceLateContent: TypeClearFirstScope.replacesLateContent ? true : nil)
            return try await FocusedInputProbe.track(.text, ref: ref) {
                try await Self.recordingRefusal("/type") {
                    try await post("/type", body: request, timeout: timeout(forTypedText: text))
                }
            }
        }
        let clearFirst = TypeClearFirstScope.isOn
        // 断り(`ClearFirstRefused`)は何も送られていない = 呼び手のやり直し(読み直し → 消去の段)へそのまま返す。ここで消去から撃つと、
        // 消去で欄が動いた後の引き直し・消した事実・消去の失敗の救済を呼び手が失う。断った事実をここに残さない(やり直しが失敗すると
        // 以後の type まで消去を先に撃つ)
        let res = try await send(clearFirst: clearFirst)
        if res.leftoverNotCleared == true {
            TypeClearFirstScope.leftoverSeen?.value = true
            if TypeClearFirstScope.returnFollows || text.hasSuffix("\n") {
                throw DriverError.badResponse(status: 422, body: TypeClearFirstScope.enterNotPressedAfterLeftover)
            }
        }
        // ランナーの打ち直し(TypeReadback.Plan.retype)の申告。tap と同じく driverFallback へ運ぶ
        lastActionNote = res.note
    }

    public func pressEnter() async throws {
        beginAction()
        // XCUITest ランナーは静止の待ちが上限で切れたことを note で返す(in-app は返さない)
        let res: OKResponse = try await FocusedInputProbe.track(.enter, ref: nil) {
            try await Self.recordingRefusal("/pressEnter") {
                try await post("/pressEnter", body: OKResponse(), timeout: interactionTimeout)
            }
        }
        lastActionNote = res.note
    }

    public func clearInput(ref: Int?) async throws {
        beginAction()
        let ref = try await runnerFieldRef(ref, action: "clearing")
        let request = ClearRequest(ref: ref, expect: ref.flatMap { refExpectations[$0] },
                                   focusTapWhenImeHidden: Self.focusTapWhenImeHidden(for: mutable.withLock { $0.appUIFramework }, ref: ref),
                                   focusWaitMs: ref == nil ? FocusedInputProbe.current?.focusWaitMs : nil)
        let res: OKResponse = try await FocusedInputProbe.track(.clear, ref: ref) {
            try await Self.recordingRefusal("/clear") {
                try await post("/clear", body: request,
                               timeout: Self.clearTimeout(base: interactionTimeout,
                                                          valueLength: ref.flatMap { r in mutable.withLock { $0.refValueLengths[r] } }))
            }
        }
        ClearedFieldScope.report(res.clearedField)
        appendActionNote(res.note)
    }

    public func hideKeyboard() async throws {
        beginAction()
        let _: OKResponse = try await post("/hidekeyboard", body: OKResponse(), timeout: interactionTimeout)
    }

    /// エッジスワイプ = iOS の戻る操作(pop ジェスチャ)。ブリッジに /back ルートは無い(版上げ回避。
    /// /drag で表現する)。スワイプバック無効の画面では効かない
    /// **戻るボタンがあれば押す。無ければ左端エッジスワイプ**。
    ///
    /// エッジスワイプは iOS 標準の interactive pop を再現したものだが、**成立を保証できない** ——
    /// 成立しなければ同じタッチが下の要素へ渡り、押していない行が反応し得る。
    /// Android のシステムキーと違って決定的でないため、外部フィードバックで
    /// 「戻ったはずが別の画面に居た」と報告された(こちらでは9回試して再現せず。
    /// 報告者も後に別原因と訂正したが、**機構として非決定的なのは事実**なので直す)。
    ///
    /// UIKit / SwiftUI のナビゲーションバーは戻るボタンに `BackButton` という識別子を付ける
    /// (iOS 27.0 の設定アプリで実測: `button id=BackButton label=設定 (16,62 44x44)`)。
    /// **Compose / Flutter は自前描画でシステムのナビゲーションバーを持たない**ので nil になり、
    /// エッジスワイプへ落ちる
    public func back() async throws {
        beginAction()
        let tree = try await snapshot()
        if let button = Self.navigationBackButton(in: tree) {
            // XCUITest の木には pop の直後も去り際の戻るボタンが残る。in-app が「積みは全部根」と言えたら押さない
            if let gate = BackGestureGate.current, await gate.skipsBackButton() {
                gate.recordFired(.none, backButton: button.frame)
                appendActionNote(tree.note)
                return
            }
            try await tap(x: button.frame.x + button.frame.width / 2,
                          y: button.frame.y + button.frame.height / 2)
            BackGestureGate.current?.recordFired(.tapBackButton, backButton: button.frame)
            appendActionNote(tree.note)
            return
        }
        // in-app の申告で「戻る身振りが無い」と言えた画面では撃たない(BackGestureGate。最初の画面のドラッグが行を押した = DR-294)
        if let gate = BackGestureGate.current, await gate.skipsDrag() {
            gate.recordFired(.none, backButton: nil)
            appendActionNote(tree.note)
            return
        }
        let screen = tree.screen
        let fromX = screen.x + 1, toX = screen.x + screen.width * 0.65
        // 道筋が押せる要素を横切らない高さ(BackEdgeDragLane。真ん中固定ではボタンが押された = 26周目 iultra F1/F2)。
        // 空きが無ければ真ん中で撃ち、横切ったことを注記する(撃たないと、全幅の行が並ぶ戻れる画面の back() が全部効かなくなった =
        // E2EY-CMP の反転チャット 2/2。戻る身振りの無い最初の画面では行を押しうる = 注記で言う。DR-292)
        let keyboard = KeyboardOcclusion.resolve(reported: tree.keyboardFrame, in: tree.elements, screen: screen).frame
        // キーボードが全ての高さを塞ぐときは、押せる要素を避けるだけの高さへ戻す(横切った注記は要素を横切ったときだけ = 原因を取り違えない)
        let lane = BackEdgeDragLane.y(elements: tree.elements, screen: screen, fromX: fromX, toX: toX, keyboard: keyboard)
            ?? BackEdgeDragLane.y(elements: tree.elements, screen: screen, fromX: fromX, toX: toX)
        let y = lane ?? (screen.y + screen.height * 0.5)
        try await drag(fromX: fromX, fromY: y, toX: toX, toY: y,
                       pressSeconds: FlowStep.defaultDragPressSeconds, durationSeconds: 0.25)
        if lane == nil { lastBackCrossedTappables = true }
        BackGestureGate.current?.recordFired(.drag, backButton: nil,
                                             drag: (.init(x: fromX, y: y), .init(x: toX, y: y)))
        appendActionNote(tree.note)
    }

    /// ナビゲーションバーの戻るボタン。**識別子で引く**(位置や順序で当てると、左に別のボタンを
    /// 置く画面で取り違える)。無効(戻れない)なものは採らない
    static func navigationBackButton(in snapshot: SnapshotResponse) -> ElementInfo? {
        snapshot.elements.first {
            $0.identifier == "BackButton" && $0.type == "button" && $0.enabled
        }
    }

    public func swipe(_ direction: FTSwipeDirection) async throws {
        beginAction()
        try await swipe(direction, intent: .gesture)
    }

    /// 直前の端送りで「もう端」とブリッジが答えたか(`AppDriver.reachedEdgeOnLastSwipe`)。
    /// **答えない旧ブリッジでは nil のまま** = ホストは木の署名で判定する
    public private(set) var atEdgeOnLastSwipe: Bool? {
        get { mutable.withLock { $0.atEdgeOnLastSwipe } }
        set { mutable.withLock { $0.atEdgeOnLastSwipe = newValue } }
    }
    public var reachedEdgeOnLastSwipe: Bool? { atEdgeOnLastSwipe }

    public func swipe(_ direction: FTSwipeDirection, intent: FTSwipeIntent,
                      path: FTSwipePath? = nil) async throws {
        beginAction()
        atEdgeOnLastSwipe = nil
        let response: OKResponse = try await post(
            "/swipe",
            body: SwipeRequest(direction: direction,
                               scroll: intent == .gesture ? nil : true,
                               durationMs: Self.strokeMs(for: intent, path: path),
                               fling: Self.fling(for: intent),
                               velocity: Self.velocity(for: intent, path: path),
                               path: path,
                               edge: intent == .edge ? true : nil),
            timeout: interactionTimeout)
        atEdgeOnLastSwipe = response.atEdge
        // **送りの応答で必ず書き直す**(注記が無ければ nil)。書かないと、送りの直後に読む `consumeSwipeBridgeNote` が前の tap の
        // 注記(「activate did not fire -> synthetic touch」)を読み、送りのステップに起きていない事実を残した(RN の inapp-boost で毎回)
        lastActionNote = response.note
    }

    /// 端送りの1本を a11y のスクロール操作で送る(**Android ブリッジだけ**が持つ口。契約は BridgeOperations.ScrollActionRequest)
    public func scrollAction(finger: FTSwipeDirection, x: Double, y: Double) async throws -> ScrollActionResponse {
        try await post("/scrollAction", body: ScrollActionRequest(finger: finger, x: x, y: y),
                       timeout: interactionTimeout)
    }

    /// scrollToEdge のジェスチャ(Android)。**行き過ぎても無害な用途にだけ使う**(探索に使うと
    /// 1回の移動量がビューポート高を超えて要素を飛び越す)。iOS 側は未使用フィールドとして無視する。
    ///
    /// **`SwipeRequest.distance` は送らない**(= ブリッジの軸別既定 縦 0.4・横 0.6 のまま)。
    /// 距離を広げてはいけない: スワイプは画面中央基準の全画面固定(design/ 承認済み差分)なので、
    /// 0.8 にすると始点が y=画面の10% になり**スクロール領域の外から始まって1ミリも動かない**。
    /// 実際に踏んだ(scrollToBottom は始点がリスト内なので成功し、scrollToTop だけが
    /// 3 SUT とも row_29 で止まって直後の `exist "#row_01"` が落ちた)。速くするのはストロークだけ。
    /// 実測(Android View/XML): 300ms/実時計 276px → 200ms/合成 1,156px
    static let edgeSwipeDurationMs = 150

    /// ストローク時間。**探索では触らない**(ブリッジ既定 300ms)。
    /// 200ms を試したが、Android の Compose で慣性が出て
    /// **探索直後のタップが 9 行ずれた**(row_30 を狙って row_39)。
    /// 逆に 300ms のままだと Flutter/Android は負荷時に到達し損ねることがある ——
    /// **どちらかに倒せるだけの較正が無い**ので現状維持(PT-3.16 の
    /// 「較正できるまで触らない」に従う)
    static func strokeMs(for intent: FTSwipeIntent, path: FTSwipePath?) -> Int? {
        intent == .edge ? edgeSwipeDurationMs : nil
    }

    /// ACTION_UP を合成時刻で送るか(Android だけが読む。`SwipeRequest.fling`)。探索の既定は送らない
    /// (慣性で対象を飛び越す)。`searchFling` は探索が動かなかった直後の1本だけ(FTSwipeIntent の doc)
    static func fling(for intent: FTSwipeIntent) -> Bool? {
        intent == .edge || intent == .searchFling ? true : nil
    }

    /// XCUITest ランナー側の同じ用途のノブ(points/sec。`XCUIGestureVelocity`)。
    /// 距離ではなく速度で効かせるので、Android のような「始点がスクロール領域の外に出る」
    /// 事故は起きない(XCTest が要素の中で始点を決める)。
    ///
    /// **2500 ではなく 1500**: 3設定×3周(交互)の実測で、scrollToTop の中央値はほぼ同じ
    /// (8,251 対 8,287ms)なのに**最悪ケースが 12.9s 対 18.5s**と差が付き、周ごとのばらつきも
    /// 小さかった。sum では 2500 が 8.8s 勝つ(壁時計 約1.1s/プロファイル)が、尾を引く挙動は
    /// フレーク耐性の観点で割に合わない。詳細は PT-3.17
    static let edgeSwipeVelocity = 1500.0

    /// 用途から velocity を決める。**探索では送らない**(既定速度のまま)。
    /// 慣性を消す狙いで v350 を試したが、**ブリッジを跨ぐと収束しなかった** ——
    /// iOS では刻み = 実移動量にできる一方、Android は速度ノブが無く(距離とストローク時間で
    /// 決まる)同じ設計にできない。実測は PT-3.18
    static func velocity(for intent: FTSwipeIntent, path: FTSwipePath?) -> Double? {
        intent == .edge ? edgeSwipeVelocity : nil
    }

    public func drag(fromX: Double, fromY: Double, toX: Double, toY: Double,
                     pressSeconds: Double, durationSeconds: Double) async throws {
        beginAction()
        let res: OKResponse = try await post("/drag", body: Self.dragRequest(
            fromX: fromX, fromY: fromY, toX: toX, toY: toY,
            pressSeconds: pressSeconds, durationSeconds: durationSeconds, comesToRest: RestingDrag.requested),
            timeout: timeout(forDuration: pressSeconds + durationSeconds))
        lastActionNote = res.note
    }

    /// `/drag` と `/systemui/drag` の要求(純粋)。`comesToRest` = 慣性を残さずに終える形を頼まれた(`RestingDrag.requested`)。
    /// 一定の速さより短く撃てるときだけ経路(`DragRequest.path`)を載せる。座標の単位は木のまま(iOS は pt)
    static func dragRequest(fromX: Double, fromY: Double, toX: Double, toY: Double,
                            pressSeconds: Double, durationSeconds: Double, comesToRest: Bool) -> DragRequest {
        let path = comesToRest
            ? RestingDrag.points(fromX: fromX, fromY: fromY, toX: toX, toY: toY,
                                 linearDurationMs: Int((durationSeconds * 1000).rounded()))
            : nil
        return DragRequest(fromX: fromX, fromY: fromY, toX: toX, toY: toY,
                           press: pressSeconds, duration: durationSeconds, path: path)
    }

    public func doubleTap(x: Double, y: Double) async throws {
        beginAction()
        let res: OKResponse = try await post("/doubletap", body: TapRequest(x: x, y: y),
                                             timeout: interactionTimeout)
        lastActionNote = res.note
        Self.recordSettleWait(res)
    }

    /// XCUITest ランナー向けの呼び出し。**指の置き方はホスト(`FTCore.PinchGesture.ios`)が決める**
    /// (ランナーは `fingers` をそのまま再生し、非公開のポインタイベント API が無いときだけ
    /// `identifier` の要素ピンチへ縮退する)。`frame == nil` は「対象なし = アプリ全体」で、
    /// この場合だけ `fingers` を送らない(縮退先が要る唯一のケース)。
    /// 座標ピンチも要素ピンチも**1回の呼び出しの中で指を動かし切る**ので、移動時間ぶん応答が遅れる ——
    /// interactionTimeout に収まる範囲でしか使えない
    public func pinch(frame: FTRect?, identifier: String?, scale: Double,
                      durationSeconds: Double) async throws {
        beginAction()
        try await pinch(request: PinchRequest(
            scale: scale, durationSeconds: durationSeconds, frame: frame, identifier: identifier,
            fingers: try frame.map { try PinchGesture.ios(frame: $0, scale: scale,
                                                           durationSeconds: durationSeconds) }))
    }

    /// 呼び手が自分で組んだ `PinchRequest`(`fingers` 込み)をそのまま送る低水準の口。
    /// `AndroidDriver`(`FTCore.PinchGesture.android`)と `InAppDriver`(`FTCore.PinchGesture.ios`)が
    /// これを使う —— 上の `pinch(frame:identifier:scale:durationSeconds:)` は XCUITest 向けの
    /// 組み立て済みの形でしかない
    public func pinch(request: PinchRequest) async throws {
        beginAction()
        let res: OKResponse = try await post("/pinch", body: request,
                                             timeout: timeout(forDuration: request.durationSeconds ?? 0))
        // 全体をピンチした・座標ピンチが使えなかった事実はここにしか無い
        lastActionNote = res.note
    }

    /// XCUITest ランナー(POST /pickerValue)。候補は `PickerValueMatch.iosCandidates`。**合ったかの判定はここ(ホスト)** ——
    /// ランナーは最後に読めた値を返すだけ。読めない・合わないときは事実(止まった値・試した候補)を言って 422 で投げる。
    /// **残りの候補をまとめて送り、ランナーが止まった所(`tried` の数)から続ける**: ランナーは XCTest に断られた候補
    /// (行に無い値 = 動かさずに投げる)を飛ばして次を試し、値が動いたら残りを試さずに止まる。止まった後の候補("14" で 9時から12時へ
    /// 動いた後の "14 o’clock")は次のリクエストで送る = 1本ずつ送るのと同じ順に試し、外れの候補の往復(1回 約 0.3 秒)だけを省く(DR-351)
    public func setPickerValue(ref: Int, frame: FTRect, identifier: String?, currentValue: String?,
                               value: String) async throws -> PickerValueOutcome {
        beginAction()
        let candidates = PickerValueMatch.iosCandidates(current: currentValue ?? "", wanted: value)
        let adjust: ([String]) async throws -> PickerValueResponse = { batch in
            // 上限は候補1つ = 操作1回ぶん × 送る本数(ランナーは候補ごとに adjust を1回撃つ)
            try await self.post("/pickerValue", body: PickerValueRequest(frame: frame, identifier: identifier, candidates: batch),
                                timeout: self.interactionTimeout * Double(max(1, batch.count)))
        }
        do {
            return try await Self.searchPickerValueOrStop(candidates: candidates, wanted: value, startingValue: currentValue,
                                                          send: adjust)
        } catch let stopped as PickerSearchStopped {
            // 押す前と後の木で他の輪を比べる(実測: Apple マップは日付を翌日へ動かして戻すと時・分を 0時・00分 に戻した)
            let before = try? await snapshot().elements
            let sample = await Self.samplePickerRow(
                frame: frame, stoppedAt: stopped.read, wanted: value,
                tap: { x, y in try await self.tap(x: x, y: y) },
                read: { try await self.pickerWheelValue(at: frame) },
                restore: { try await adjust([$0]).value })
            let changes: [PickerValueMatch.WheelChange]
            if sample.tapped, let before, let after = try? await snapshot().elements {
                changes = PickerValueMatch.siblingWheelChanges(before: before, after: after, target: frame)
            } else {
                changes = []
            }
            if let reached = sample.reached(value) {
                return PickerValueOutcome(value: reached, steps: stopped.tried + 1, tappedWheelChanges: changes)
            }
            let body = stopped.message + sample.sentence(stoppedAt: stopped.read) + PickerRowSample.siblingSentence(changes)
            throw DriverError.badResponse(status: 422, body: body)
        }
    }

    /// 今の木で `frame`(1pt 以内)の pickerWheel の値。無い・複数なら nil
    private func pickerWheelValue(at frame: FTRect) async throws -> String? {
        let wheels = try await snapshot().elements.filter {
            $0.type == "pickerWheel" && abs($0.frame.x - frame.x) <= 1 && abs($0.frame.y - frame.y) <= 1
                && abs($0.frame.width - frame.width) <= 1 && abs($0.frame.height - frame.height) <= 1
        }
        return wheels.count == 1 ? wheels[0].value : nil
    }

    /// 値で合わなかった輪の隣の行を押して読む(失敗の経路だけで撃つ)。行の文字は今の行しか木に出ないので、輪の中心の1行下、
    /// 次に1行上を押して読む。**読めた行が頼まれた値ならそこで止める**(合わせた)。そうでなければ最初に読めた行を見本として持ち、
    /// 逆側の1行を押して元の行へ戻す。戻らなければ値の指定(adjust)で戻し、それでも戻らなければもう押さない。
    /// 押して戻すのが先: Apple マップの日付の輪は adjust で一度も動かず(「明日」も実際の行「12月21日, 月」も、隣の「今日」へも)、
    /// 1行を押すと1行ずつ動いた。adjust の成否は同じ輪でも行の書き方・向きで割れる(E2EX-iOS の時の輪: '11' は届き '11 o’clock' は
    /// 届かなかった)ので、戻しの成否から「値で動く輪か」を言わない。
    /// **押した結果が読めなければ次を押さない**(届いたか分からない操作を重ねない)。
    /// 行の高さは木に無い: `rowStep` = 枠の高さの 1/8(実測: 枠 291pt・行 約 36pt)。外れても別の行に当たるか動かないだけで、
    /// 動かなければ見本を言わない(読めた行の文字だけを言う)。隣より遠い行は探さない(行の数も向きも木から分からない = 日付の輪は1年分ある)
    static func samplePickerRow(frame: FTRect, stoppedAt: String, wanted: String,
                                tap: (Double, Double) async throws -> Void,
                                read: () async throws -> String?,
                                restore: (String) async throws -> String?) async -> PickerRowSample {
        let rowStep = frame.height / 8
        let centreX = frame.x + frame.width / 2
        let centreY = frame.y + frame.height / 2
        var sample = PickerRowSample(row: nil, leftAt: stoppedAt, tapped: false)
        sides: for offset in [rowStep, -rowStep] {
            sample.tapped = true
            var tapped = true
            do { try await tap(centreX, centreY + offset) } catch { tapped = false }
            sample.leftAt = try? await read()
            guard let landed = sample.leftAt else { break sides }
            guard landed != stoppedAt else {
                if tapped { continue sides } else { break sides }
            }
            if sample.row == nil { sample.row = landed }
            if PickerValueMatch.matches(current: landed, wanted: wanted) {
                sample.row = landed
                return sample
            }
            if (try? await tap(centreX, centreY - offset)) != nil {
                sample.leftAt = try? await read()
                if sample.leftAt == stoppedAt { continue sides }
            }
            break sides
        }
        // 押して戻らなかった・読めなかったなら値の指定で戻す(押すのはもうやめる)
        if sample.leftAt != stoppedAt {
            sample.leftAt = (try? await restore(stoppedAt)) ?? nil
        }
        return sample
    }

    /// `setPickerValue` の候補ループ(送り口を差し替えられる形。単体テスト用に分けてある)。
    /// 合った時点で返す・読めた値が1度も無ければ「読めない」・読めたが合わなければ最後に読めた値を言う。
    /// **候補を一巡しても合わず値が動いていれば、もう一巡する**: XCTest の adjust は目標の手前の行で止まることがある
    /// (E2EX-RN の時のホイールで "14 o’clock" の adjust が 12 → 13 で止まった・同じ呼び出しのやり直しで届いた)。
    /// 値を目標へ合わせ直すだけなので繰り返して害は無い。**止めるのは、一巡の間に値が一度も変わらなかったとき(動かない = 候補を2巡撃たない)か、
    /// 一巡の終わりの値が前の巡の終わりに見た値に戻ったとき(往復)** = 行は有限なので必ず止まる(回数の定数は置かない)。
    /// **開始時の値を「見た値」に数えない** —— 1つ目の候補が逆へ回し 2つ目が手前で止まると、巡の終わりが開始時の値に戻るのに次の巡で届く(13 → 12 → 13 → 14)
    static func searchPickerValue(candidates: [String], wanted: String, startingValue: String?,
                                  send: ([String]) async throws -> PickerValueResponse) async throws -> PickerValueOutcome {
        do {
            return try await searchPickerValueOrStop(candidates: candidates, wanted: wanted, startingValue: startingValue, send: send)
        } catch let stopped as PickerSearchStopped {
            throw DriverError.badResponse(status: 422, body: stopped.message)
        }
    }

    /// `searchPickerValue` の本体。読めた値で止まった(合わなかった)回だけ `PickerSearchStopped` で投げる(呼び手が行の見本を足す)
    /// `send` は残りの候補を受け取り、ランナーが試した分を `tried` に返す。空の答えは1本と数える(必ず進む)・送った本数を超える答えは全部試したと数える
    /// (試したかもしれない候補を撃ち直さない)
    static func searchPickerValueOrStop(candidates: [String], wanted: String, startingValue: String?,
                                        send: ([String]) async throws -> PickerValueResponse) async throws -> PickerValueOutcome {
        var tried: [String] = []
        var lastRead: String?
        var lastNote: String?
        func triedText() -> String {
            var unique: [String] = []
            for candidate in tried where !unique.contains(candidate) { unique.append(candidate) }
            return unique.map { "'\($0)'" }.joined(separator: ", ") + (lastNote.map { "; the runner reported: \($0)" } ?? "")
        }
        var seenAtRoundEnd: Set<String> = []
        while true {
            let roundStart = lastRead ?? startingValue
            var movedThisRound = false
            var next = candidates.startIndex
            while next < candidates.endIndex {
                let res: PickerValueResponse
                do {
                    res = try await send(Array(candidates[next...]))
                } catch DriverError.staleRef(let detail) where !tried.isEmpty {
                    // 撃ち直してよいのは最初の候補への断りだけ(未達が確定)。前の候補が届いた後の「枠が無い」は、届いた操作の後なので撃ち直さない
                    throw DriverError.badResponse(status: 422, body: detail)
                }
                let count = min(max(res.tried.count, 1), candidates.endIndex - next)
                tried += candidates[next..<(next + count)]
                next += count
                if let note = res.note { lastNote = note }
                guard let read = res.value else { continue }
                // 表記の違い("13" と "13 o’clock")は動いたと数えない(木の値とランナーの読みは書き方が揃わない)。"1" と "1.5" は別の行
                let sameAsStart = roundStart.map { PickerValueMatch.sameRow(read, $0) } ?? false
                if !sameAsStart { movedThisRound = true }
                lastRead = read
                if PickerValueMatch.matches(current: read, wanted: wanted) {
                    return PickerValueOutcome(value: read, steps: tried.count)
                }
            }
            guard movedThisRound, let read = lastRead, seenAtRoundEnd.insert(read).inserted else { break }
        }
        guard let read = lastRead else {
            throw DriverError.badResponse(status: 422, body: "the picker's value could not be read after trying \(triedText())")
        }
        throw PickerSearchStopped(read: read, tried: tried.count, message: "the picker stopped at '\(read)', not '\(wanted)'"
            + " (tried \(triedText()); the wheel may not have a row with that text)")
    }

    /// Android ブリッジ(POST /pickerStep)。NumberPicker を1段送って値を読み直す。ref は直近の木の番号
    public func pickerStep(ref: Int, direction: PickerValueMatch.Step) async throws -> PickerStepResult {
        try refuseIfStepExpectationContradicts(ref)
        let res: PickerStepResponse = try await post(
            "/pickerStep", body: PickerStepRequest(ref: ref, direction: direction.rawValue), timeout: interactionTimeout)
        return PickerStepResult(performed: res.performed, value: res.value)
    }

    /// Android ブリッジ(POST /pickerType)。NumberPicker の入力欄へ値を打って合わせる。ref は直近の木の番号
    public func pickerType(ref: Int, value: String) async throws -> PickerTypeResponse {
        try refuseIfStepExpectationContradicts(ref)
        return try await post("/pickerType", body: PickerTypeRequest(ref: ref, value: value), timeout: interactionTimeout)
    }

    /// iOS のスライダーを値で合わせる。in-app ブリッジは /sliderStep(accessibilityIncrement / Decrement を1段ずつ)、
    /// XCUITest ランナーは /sliderStep を持たない(404)ので /sliderPosition(adjust(toNormalizedSliderPosition:) で位置を狭める)。
    /// **合ったかの判定はホスト**(`SliderValueLoop`)。合わなければ止まった値を言って 422
    public func setSliderValue(ref: Int?, frame: FTRect, area: FTRect, identifier: String?, currentValue: String?,
                               value: Double) async throws -> SliderValueOutcome {
        beginAction()
        // ref が無い(別の木の番号しか無い)= 1段ずつの経路(ref で撃つ)を飛ばして位置で合わせる
        guard let ref else { return try await setSliderValueByPosition(frame: frame, identifier: identifier, value: value) }
        do {
            return try await SliderValueLoop.byStepping(start: currentValue, wanted: value) {
                try await self.sliderStep(ref: ref, direction: $0)
            }
        } catch let failure as SliderValueLoop.Failure {
            // 1段目で動かなかった = この送り方では動かせない(SwiftUI の刻み付きスライダーで実測)。位置で合わせる経路へ回す
            // (in-app はその経路を持たず 404 = inapp-boost モードが XCUITest ブリッジへ回す)
            guard case .firstStepDidNotMove = failure else {
                throw DriverError.badResponse(status: 422, body: failure.description)
            }
            return try await setSliderValueByPosition(frame: frame, identifier: identifier, value: value)
        } catch where DriverError.isBridgeIncapable(error) {
            return try await setSliderValueByPosition(frame: frame, identifier: identifier, value: value)
        }
    }

    private func setSliderValueByPosition(frame: FTRect, identifier: String?, value: Double) async throws -> SliderValueOutcome {
        do {
            let now: SliderPositionResponse = try await post(
                "/sliderPosition", body: SliderPositionRequest(frame: frame, identifier: identifier, position: nil),
                timeout: interactionTimeout)
            let start = now.value.map { (position: now.position, value: $0) }
            return try await SliderValueLoop.byPosition(
                start: start, wanted: value, resolution: frame.width > 0 ? 1 / frame.width : 1
            ) { position in
                let res: SliderPositionResponse = try await self.post(
                    "/sliderPosition", body: SliderPositionRequest(frame: frame, identifier: identifier, position: position),
                    timeout: self.interactionTimeout)
                return res.value
            }
        } catch let failure as SliderValueLoop.Failure {
            throw DriverError.badResponse(status: 422, body: failure.description)
        }
    }

    /// in-app ブリッジ・Android ブリッジ(POST /sliderStep)。1段動かして値を読み直す。ref は直近の木の番号
    /// `area` は Android だけが読む(SliderStepRequest.area)
    public func sliderStep(ref: Int, direction: SliderValueLoop.Step, area: FTRect? = nil) async throws -> SliderStepResult {
        try refuseIfStepExpectationContradicts(ref)
        let res: SliderStepResponse = try await post(
            "/sliderStep", body: SliderStepRequest(ref: ref, direction: direction.rawValue, area: area),
            timeout: interactionTimeout)
        return SliderStepResult(performed: res.performed, value: res.value, actions: res.actions)
    }

    /// Android ブリッジ(POST /sliderSet)。ACTION_SET_PROGRESS で値を直接置く(持たないノードなら supported: false で何も撃たない)
    public func sliderSet(ref: Int, value: Double, area: FTRect) async throws -> SliderSetResponse {
        try refuseIfStepExpectationContradicts(ref)
        return try await post("/sliderSet", body: SliderSetRequest(ref: ref, value: value, area: area),
                              timeout: interactionTimeout)
    }

    /// pinch と同じ理由(合成タッチを最後の指が離れるまで送り切ってから応答する)で
    /// `request.totalSeconds` ぶん timeout を延ばす
    public func gesture(_ request: GestureRequest) async throws {
        beginAction()
        let _: OKResponse = try await post("/gesture", body: request,
                                           timeout: timeout(forDuration: request.totalSeconds))
    }

    /// 応答は撮影を続けて静止するまで(最長 `request.timeoutMs`)返らないので、HTTP の待ちは呼び手が
    /// `timeoutSeconds` で渡す(要求の timeoutMs より長く取ること。短いと待っている最中に bridgeUnreachable を誤報する)。
    /// XCUITest ランナー v174〜 / Android v100〜 のみ。in-app ブリッジは持たない(InAppDriver が 501 で断る)
    public func waitForSettle(_ request: WaitForSettleRequest,
                              timeoutSeconds: Double) async throws -> WaitForSettleResponse {
        try await post("/waitForSettle", body: request, timeout: timeoutSeconds)
    }

    /// Android v174〜 のみ(`POST /quiet`)。a11y イベントが静かになるまでブリッジの中で最長 `capSeconds` 待つ。
    /// HTTP の待ちは上限に余裕を足す(短いと待っている最中に bridgeUnreachable を誤報する)
    public func waitForQuiet(capSeconds: Double) async throws -> QuietResponse {
        let capMs = Int((capSeconds * 1000).rounded())
        return try await post("/quiet", body: QuietRequest(capMs: capMs),
                              timeout: max(interactionTimeout, capSeconds + 5))
    }

    /// Captured only on this client's first `rotate(to:)` call in the current scenario (nil = not
    /// used yet, or already restored). Read from the bridge (GET /status) rather than assumed,
    /// since the bridge is the source of truth for its own orientation.
    private var originalOrientation: FTOrientation? {
        get { mutable.withLock { $0.originalOrientation } }
        set { mutable.withLock { $0.originalOrientation = newValue } }
    }

    public func rotate(to orientation: FTOrientation) async throws -> FTOrientation {
        beginAction()
        let capturedNow = originalOrientation == nil
        if capturedNow {
            let current: StatusResponse = try await status()
            originalOrientation = current.orientation ?? .portrait
        }
        do {
            let response: RotateResponse = try await post(
                "/rotate", body: RotateRequest(orientation: orientation), timeout: interactionTimeout)
            mutable.withLock { $0.rotationUnconfirmed = response.unconfirmed }
            return response.orientation
        } catch {
            if capturedNow, !Self.keepsOriginalOrientation(afterRotateError: error) { originalOrientation = nil }
            throw error
        }
    }

    /// in-app ブリッジへ「回さずに整定だけ」を頼む。`rotate(to:)` と違い元の向きを控えない(戻しは回したドライバの仕事)。
    /// XCUITest ランナーは `settleOnly` を読まず回すので、in-app 以外へ呼ばない(= `AppDriver.settleAfterRotation` の実装にしない)
    func requestRotationSettle(to orientation: FTOrientation) async throws {
        let _: RotateResponse = try await post(
            "/rotate", body: RotateRequest(orientation: orientation, settleOnly: true), timeout: interactionTimeout)
    }

    /// 直近の `rotate(to:)` が「端末は回したがアプリの窓では確かめていない」と答えたときの理由(読んだら捨てる)
    public func consumeRotationUnconfirmed() -> String? {
        mutable.withLock { state in
            let reason = state.rotationUnconfirmed
            state.rotationUnconfirmed = nil
            return reason
        }
    }

    /// 回せなかった rotate の後も元の向きの控えを残すか。**このブリッジでは回せない(501 = iPad の in-app)なら捨てる** ——
    /// 残すと終端の restoreOrientationIfNeeded が同じブリッジへ撃って同じ 501 を出す(回したのは呼び手が回した先の XCUITest)。
    /// 422(撃ったが整定しない)は途中まで回った可能性があるので残す
    static func keepsOriginalOrientation(afterRotateError error: Error) -> Bool {
        !DriverError.isBridgeIncapable(error)
    }

    /// XCUITest ランナーの POST /device-orientation(in-app ブリッジはルートを持たない = 404)。アプリが前面に無い台の
    /// デバイスの向きだけを変える(アプリの UI の向きは約束しない)。`originalOrientation` の控えは触らない
    public func setDeviceOrientation(_ orientation: FTOrientation) async throws {
        let _: RotateResponse = try await post(
            "/device-orientation", body: RotateRequest(orientation: orientation), timeout: interactionTimeout)
    }

    /// XCUITest ランナーの POST /hinge(Simulator だけ。in-app ブリッジはルートを持たない = 404 → 呼び手が回す)
    public func setHingeAngle(degrees: Double) async throws {
        let _: OKResponse = try await post("/hinge", body: HingeRequest(degrees: degrees),
                                           timeout: interactionTimeout)
    }

    public func restoreOrientationIfNeeded() async throws {
        guard let original = originalOrientation else { return }
        originalOrientation = nil
        do {
            let response: RotateResponse = try await post(
                "/rotate", body: RotateRequest(orientation: original), timeout: interactionTimeout)
            OrientationRestoreFacts.record(port: port, original: original, answered: response.orientation)
        } catch {
            OrientationRestoreFacts.record(port: port, original: original, answered: nil)
            throw error
        }
    }

    public func press(ref: Int, duration: Double) async throws {
        beginAction()
        try refuseIfStepExpectationContradicts(ref)
        if let center = browserDOMCenters[ref] {
            try await press(x: center.x, y: center.y, duration: duration)
            return
        }
        let res: OKResponse = try await post("/press", body: PressRequest(ref: ref, duration: duration, expect: refExpectations[ref]),
                                             timeout: timeout(forDuration: duration))
        lastActionNote = res.note
        Self.recordSettleWait(res)
    }

    public func press(x: Double, y: Double, duration: Double) async throws {
        beginAction()
        let res: OKResponse = try await post("/press", body: PressRequest(x: x, y: y, duration: duration),
                                             timeout: timeout(forDuration: duration))
        lastActionNote = res.note
        Self.recordSettleWait(res)
    }

    /// `/hold` は `/press` と違い**指を離すのを待たずに応答する**(BridgeOperations.HoldRequest 参照)。
    /// そのため `timeout(forDuration:)` は要らない —— 応答は即返るので既定の interactionTimeout で足りる
    public func hold(x: Double, y: Double, duration: Double) async throws {
        beginAction()
        let _: OKResponse = try await post("/hold", body: HoldRequest(x: x, y: y, duration: duration),
                                           timeout: interactionTimeout)
    }
}

/// 候補を試し切って、読めた値のまま合わずに止まった(`searchPickerValueOrStop`)。`read` = 止まった値、`tried` = 送った候補の数、
/// `message` = 失敗の本文
struct PickerSearchStopped: Error {
    let read: String
    let tried: Int
    let message: String
}

/// `samplePickerRow` の結果。`row` = 隣の行の文字(読めなければ nil)、`leftAt` = 終わったときに読めた輪の値(nil = 読めない)
struct PickerRowSample: Equatable {
    var row: String?
    var leftAt: String?
    /// 輪を押したか(押していなければ他の輪を比べない)
    var tapped: Bool

    /// 隣の行が頼まれた値で、押したそこに止まっている(= 押して合わせた)ならその値
    func reached(_ wanted: String) -> String? {
        guard let row, leftAt == row, PickerValueMatch.matches(current: row, wanted: wanted) else { return nil }
        return row
    }

    /// 行を読むために押した間に他の輪が変わった事実(何が変えたかは言わない = アプリの連動か繰り上がりかは木から分からない)
    static func siblingSentence(_ changes: [PickerValueMatch.WheelChange]) -> String {
        guard !changes.isEmpty else { return "" }
        return " Tapping the wheel to read a row also changed other wheels: "
            + changes.map { "'\($0.before)' → '\($0.after)'" }.joined(separator: ", ") + " — set them again if they matter."
    }

    /// 失敗の本文に足す一文。見本も戻しの不一致も無ければ空
    func sentence(stoppedAt: String) -> String {
        var text = ""
        if let row {
            text += " A row next to '\(stoppedAt)' reads '\(row)' (read by tapping one row off the centre) — rows are"
                + " matched exactly as they read, punctuation and spaces included."
        }
        if leftAt != stoppedAt {
            text += leftAt.map { " Turning it back did not hold: the wheel now reads '\($0)'." }
                ?? " After tapping it to read a row, the wheel's value could not be read, so whether it is back at '\(stoppedAt)' is not known."
        }
        return text
    }
}
