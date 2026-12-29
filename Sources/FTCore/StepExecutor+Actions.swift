// StepExecutor+Actions.swift
// アクション実行(executeAction。tap / type の case の本文は +Actions+Tap / +Actions+Type・補助とフォールバックは +ActionHelpers・失敗文の案内は +ActionHints・操作前の待ちは +SystemUIWait・
// typeDriver 経由の type/press/clear は +TypeClear・swipe のフォールバックは +Settle 側)。
// 本体は StepExecutor.swift(instance 状態はそちらに置く)

import Foundation

extension StepExecutor {

    /// executeAction の case から切り出した関数(+Actions+Tap / +Actions+Type)が書き換える executeAction の局所変数。
    /// 呼び手は戻った後に5つとも書き戻す(case のときと同じ値で後続へ進む)
    struct ActionCaseLocals {
        var start: ContinuousClock.Instant
        var snapshot: SnapshotResponse
        var element: ElementInfo
        var driverFallback: String?
        var keyboardClosedThisStep: Bool
    }

    func executeAction(_ action: String, step: FlowStep,
                               fingerprint: LocatorFingerprint? = nil,
                               phase: inout PhaseAccumulator) async throws -> StepOutcome {
        var step = step
        // 前のステップの swipe が残した慣性(このステップの swipe が立て直す分とは別。swipeInertiaPending の doc)
        let inertiaDirection = swipeInertiaDirection
        let inertiaFromPriorStep = takeSwipeInertia()
        // waitForSettle は待ちの上限を必ず持たせてから解決する(ft_batch は waitSeconds 省略時に nil で来る)。
        // **上限の無いステップの解決は、容器の外の残骸(ghost)を戻すために容器を送る** = 待つだけのコマンドが画面を動かす。
        // 探す時間も waitSeconds ではなく約 0.7 秒(3回)になる
        if action == "waitForSettle", step.timeout == nil { step.timeout = waitForSettleSeconds(for: step).wait }
        // **デバイスに触る前に、入口1箇所で**ジェスチャの秒数を検査する(FlowStep.duration を
        // 使う action 全部: tap の長押し・flick・pinchOut/pinchIn・swipeBy・swipeElementToElement)。
        // duration が nil(既定のまま)は検査しない
        if let violation = FlowStep.gestureDurationViolation(
            action: action, duration: step.duration, maxGestureSeconds: step.maxGestureSeconds) {
            return StepOutcome(status: .failed(violation))
        }
        // type の文字数の上限もデバイスに触る前に入口で断る(超えるとランナーの見張りでブリッジごと落ちる)
        if let violation = FlowStep.typedTextViolation(action: action, text: step.text) {
            return StepOutcome(status: .failed(violation))
        }
        // waitForSettle の quietSeconds / waitSeconds もデバイスに触る前に入口で断る(範囲は BridgeAPI が定義元)
        if action == "waitForSettle", let violation = waitForSettleViolation(for: step) {
            return StepOutcome(status: .failed(violation))
        }
        // 前のステップが静止を確かめた木(settledTreeCarry の doc)。このステップの最初の解決でしか使わない
        let carriedTree = settledTreeCarryThisStep
        settledTreeCarryThisStep = nil
        let clock = ContinuousClock()
        let actionStart = clock.now   // waitForSettle の待ち時間(範囲の要素の解決を含む)の起点
        cachedScreenshot = nil   // 画面を変える操作 → occlusion-guard スクショ再利用を無効化
        // 直前の操作の記録は**次の操作が画面を変えるまで**有効(検証は画面を変えないので消さない)。
        // `select` は掴むだけでデバイス操作が無いので例外 —— `tap → select → textIs` という
        // 一番ありふれた形で、落ちるのは textIs 側だから、ここで消すと肝心なときに証跡が無くなる
        // 掴むだけでデバイスを動かさないアクション(スクロールしない findImage / findImages も同じ)。
        // waitForSettle は待つだけで画面にも焦点にも触れないので同じ扱い(`tap → waitForSettle → 検証` で証跡を消さない)
        // **ghost の救済(容器を送る)もこの集合には撃たない**(待ちの有無に依らない = 画面を動かさない)
        let grabsOnly = action == "select" || action == "waitForSettle"
            || (StepActionTraits.isFindImageAction(action) && step.direction == nil)
        // 解決できなかった失敗に添える証跡は、下で消す前に控える(タップ以外の手は記録を消すので、消した後では名指しできない)
        tapEvidenceAtEntry = (pending: lastInteraction, earlier: unchangedEarlierTaps)
        if action == "tap" {
            previousTapTree = lastInteraction?.before
            // 前のタップは、このタップが解決に使う木と比べてから確定する(tapAwaitingNextTree の doc)
            tapAwaitingNextTree = lastInteraction
            lastInteraction = nil
        } else if !grabsOnly {
            lastInteraction = nil
            tapAwaitingNextTree = nil
            unchangedEarlierTaps = []
        }
        // 焦点救済の「直前」は tap → type の並びだけ(select は掴むだけで焦点を動かさない)。
        // **ロケータを持つ type も捨てる**(欄を名指しした後のロケータなし type は、その欄の続き = MCP の recordInteraction と同じ)
        // 直前が tap、または直前の type / clearInput がこの欄を叩いて焦点を立てた形(Flutter の iOS 横向き: 欄は焦点を取るとキーボードの下へ潜る)
        tapTargetBeforeThisStep = lastTapTarget ?? lastFieldTouchTarget
        // tap のステップだけ(in-app ブリッジが叩き直しを省く根拠と同じ = inAppLeavesFocusedFieldReachable)
        tapStepTargetBeforeThisStep = lastTapTarget
        // hideKeyboard は下の lastTapTarget と同じく、直前の type / clearInput が叩いた欄も捨てない(type(セレクタ) → hideKeyboard →
        // ロケータなしの type が 409 で赤だった。tap から始めた並びだけ通っていた = 11周目の探索 im4 F1)
        if !grabsOnly, action != "hideKeyboard" { lastFieldTouchTarget = nil }
        typedFieldBeforeThisStep = lastTypedField
        typedTextMemory.beginStep(action: action, grabsOnly: grabsOnly)
        if !grabsOnly, action != "hideKeyboard", action != "type" || step.locator != nil { lastTypedField = nil }
        if !grabsOnly, !TypeClearFirstScope.keepsLeftover(action: action, hasLocator: step.locator != nil, replace: step.replace) {
            typedOverLeftover.value = false
        }
        // **hideKeyboard は「直前に叩いた欄」を変えない**(キーボードを閉じても次の ref 無し type の入れ先は同じ。捨てると救済・断りが
        // 効かず、前に焦点のあった別の欄へ打って緑になった)。焦点を動かす操作(tap・pressEnter・back 等)だけが捨てる
        if !grabsOnly, action != "hideKeyboard", (action != "type" && action != "clearInput") || step.locator != nil {
            lastTapTarget = nil
            tapTreeForRescue = nil
            typedSinceTap = false
        }
        // **OS のシステム UI が被さっている間は、どのアクションも撃たない**(SystemUIGate)。
        // ロケータ不要のアクション(swipe / scroll / tap(x:y:) / pressEnter / type(文字列) 等)は
        // 下で早期 return するので、ここで通さないと覆いを素通りする。①(シナリオ自身が
        // アラートを操作している)の判定は step.locator が要るので、locator を取らない
        // アクションでは②③(閉じる/待って落ちる)だけが働く = 正しい
        // `rotateTo` は門から外す(向きはアラートの上でも回せ、縦へ回すのが押せるようにする唯一の手)
        frontAlertTarget = .none
        if action != "rotateTo", let blocked = try await waitOutSystemUI(step: step, phase: &phase) {
            return StepOutcome(status: blocked)
        }
        // **登録が無いとき**の安い防御: launch 系の直後の**最初の触る操作**で1回だけ SpringBoard に
        // 聞き、前面にアラートがあれば注記と助言(題名・ボタン)を残す。操作は止めない
        // (閉じるのはシナリオの責務)。受け手報告: 再インストール後の通知 → ATT の
        // 2枚が登録漏れのまま前面にあり、背面の操作が緑になっていた
        if systemAlertProbePending,
           TouchAction.interactsByTouch(action) || action == "type" || action == "swipe" {
            systemAlertProbePending = false
            await adviseUnregisteredSystemAlert(step: step, phase: &phase)
        }
        if case .buttonOverTwin(let button, let title) = frontAlertTarget, let fb = fallbackDriver {
            return try await tapAlertButtonOverTwin(button, title: title, via: fb, phase: &phase)
        }
        // ロケータ不要のアクション
        if StepActionTraits.isFindImageAction(action) {
            return try await executeFindImage(action, step: step, phase: &phase)
        }
        if action == "swipe" {
            return try await executeDirectSwipe(step: step, phase: &phase)
        }
        // fold / unfold / hinge は DSL では FlowStep を通らない(FTDSL の CommandsFold)。下書き用の FlowStep が
        // ここへ来たら、未知 action の skipped(黙って成功扱い)に落とさず明示的に失敗にする
        if action == "fold" || action == "unfold" || action == "hinge" {
            return StepOutcome(status: failedWithoutKind(
                "\(action) is not executable as a step — run it with the \(action) DSL command"))
        }
        if action == "rotateTo" {
            rotatedThisScenario = true
            return try await executeDirectRotateTo(step: step, phase: &phase)
        }
        if action == "scroll" {
            return try await executeDirectScroll(step: step, phase: &phase)
        }
        if action == "scrollToEdge" {
            return try await executeDirectScrollToEdge(step: step, phase: &phase)
        }
        if action == "flick" {
            return try await executeDirectFlick(step: step, phase: &phase)
        }
        if action == "tap", let x = step.x, let y = step.y, step.locator == nil,
           step.fallbacks?.isEmpty ?? true {
            return try await executeDirectCoordinateTap(step: step, x: x, y: y, phase: &phase)
        }
        if action == "doubleTap", let x = step.x, let y = step.y, step.locator == nil,
           step.fallbacks?.isEmpty ?? true {
            return try await executeDirectCoordinateDoubleTap(step: step, x: x, y: y, phase: &phase)
        }
        if action == "swipePointToPoint" {
            return try await executeDirectPointToPoint(step: step, phase: &phase)
        }
        if Self.gestureActions.contains(action), step.locator == nil,
           step.fallbacks?.isEmpty ?? true {
            return try await executeDirectUntargetedGesture(action, step: step, phase: &phase)
        }
        if action == "scrollTo" {
            return try await executeDirectScrollTo(step: step, phase: &phase)
        }
        if action == "type", step.locator == nil, step.fallbacks?.isEmpty ?? true {
            // 印が残っているのは追記だけ(置き換える type は入口で捨てた)。改行は Enter として届く
            if typedOverLeftover.value, step.text?.contains("\n") == true {
                return StepOutcome(status: .failed("nothing was typed: the text contains a line break, which presses Enter, and "
                    + TypeClearFirstScope.enterAfterLeftover + Self.retypeAfterLeftover))
            }
            return notingTypedOverPreviousType(try await executeDirectUnfocusedType(step: step, phase: &phase), step: step)
        }
        if action == "pressEnter" {
            if typedOverLeftover.value {
                return StepOutcome(status: .failed("Enter was not pressed: " + TypeClearFirstScope.enterAfterLeftover + Self.retypeAfterLeftover))
            }
            return try await sendingToFocusedField(waitsForFocus: false, phase: &phase) {
                try await executeDirectPressEnter(forHideKeyboard: false, phase: &$0)
            }
        }
        if action == "hideKeyboard" {
            return try await executeDirectHideKeyboard(step: step, phase: &phase)
        }
        if action == "clearInput", step.locator == nil, step.fallbacks?.isEmpty ?? true {
            return try await sendingToFocusedField(phase: &phase) { try await executeDirectUnfocusedClearInput(phase: &$0) }
        }
        // holdEnd はロケータを取らない(何も送らない・ブリッジが離す時刻まで待つだけ)
        if action == "holdEnd" {
            return try await executeHoldEnd(step: step, phase: &phase)
        }
        // 範囲の指定が無い waitForSettle は画面全体。指定があるときは下の通常の解決(スクロールはしない)を通り、
        // 解決できなければ throwsException に関わらず失敗する(`case "waitForSettle"`)
        if action == "waitForSettle", step.locator == nil, step.fallbacks?.isEmpty ?? true {
            let waited = try await executeWaitForSettle(step: step, target: nil, startedAt: actionStart, phase: &phase)
            return StepOutcome(status: waited.status, driverFallback: waited.note)
        }

        // `tap(scroll:)` 等の内蔵スクロール探索。**別ステップにしない**のは
        // 利用者が書いたのは1コマンドだから(記録に scrollTo 行が増えると、書いていない行が
        // 現れ、しかもソース行を持たないためジャンプも修正提案の照合もできない)。
        // 探索は runScrollSearch が静止まで面倒を見るので、以降は通常の解決へ進んでよい
        // 探索がスワイプを撃ったか。直後の解決 snapshot も**キャッシュを捨てて**撮るために立てる
        // (探索が最後に見た木は新しいのに、ここで古い木を掴むと**見つけたはずの要素が消えて**
        // `cannot resolve the locator` になる。CMP/Android で実測した失敗そのもの)
        var searchSwiped = false
        // 探索の払い(DR-298)・下の再試行で眠ったか = ツールが時間を使った = 撃つ前のアラートの確かめ(recheckSystemUIAfterToolWait)の契機
        var toolWaitedForTarget = false
        // 探索が実際に送ったか(見つけただけの回は false)。前のステップの慣性は探索の送りでだけ吸われる
        var searchSentSwipes = false
        placeholderWaitStoppedAfter = nil
        if step.direction != nil, step.locator != nil {
            let result = try await runScrollSearch(step: step, phase: &phase)
            scrollSearchNote = recordedScrollSearchNote(result, scrollFrameNote: pendingScrollFrameNote)
            guard result.found else {
                // select はスクロール探索で見つからなくても空要素を返す契約(下の解決経路と同じ)
                // 探索の理由(端に着いた・動かなかった等)は捨てない: 後続の検証の赤は「見つからない」としか言えないので、
                // 書き手が次の手(maxSwipes・逆向き・scrollFrame)を選べるのはこの行だけ
                // アプリが落ちた・前面を離れた・書いた scrollFrame が引けなかったのは「見つからない」ではない = select でも失敗
                // (探索しない経路の appGoneFailure と同じ。空要素で分岐して緑にしない)
                if action == "select", ScrollSearchVerdict.searchStoppedWithoutLooking(result) || result.scrollFrameMissing {
                    return StepOutcome(status: failedWithoutKind(await scrollSearchFailureMessage(step, result)))
                }
                // scrollFrame の注記は scrollSearchNote が driverFallback で運ぶので、ここには足さない
                if action == "select" {
                    if let onSystemUI = await selectedFromSystemUI(step: step, phase: &phase) { return onSystemUI }
                    let message = leadingUnderreportedTree(await scrollSearchFailureMessage(step, result), result: result)
                    return StepOutcome(status: .skipped("select returned an empty element: " + message), selectNotFound: true)
                }
                // **scrollFrame の申告は失敗文へ畳んで返す**: 探索が空振りした理由がそこにある
                // のに、`StepOutcome(status:)` だけの return は driverFallback を運ばないので
                // `scrollSearchNote` が捨てられていた(MCP の失敗文にも一度も出ていなかった)。
                // 実測: 同名 `#recycler_view` が4つある画面で先頭の横チップ行を
                // 掴んだまま「element not found」としか言わず、曖昧だったことが伝わらなかった
                // 始点が幕の上だった探索は、始点の注記(pendingScrollFrameNote = noteScrimStart)と同じ事実を失敗文の括弧書き(scrimStartStopped)が言う = 括弧書きで3回目を足さない
                let why = result.startedOnScrim != nil ? "" : (pendingScrollFrameNote.map { " (\($0))" } ?? "")
                // アプリが落ちた・前面を離れた・モーダルで止めたのは「見つからない」ではない(失敗の記録に notFound を付けない = 言えない)。
                // モーダルで止めた回だけは下の XCUITest の木の照会へ進む(モーダルの中の部品が in-app の木に降りない形。照会は自分でモーダルの枠と消失を門にする)
                if ScrollSearchVerdict.searchStoppedWithoutLooking(result), !result.modalStopped {
                    return StepOutcome(status: failedWithoutKind(FailureTextLayout.addingToFact(why, to: await scrollSearchFailureMessage(step, result))))
                }
                // inapp-boost: in-app の木が降りない部品は XCUITest の木にだけ居る。失敗にする直前に1回だけ照会する(DR-254)
                var xcuitestFact = ""
                // 浮いた物だけが一致した探索は照会しない(XCUITest の木でも同じ物に解けて押す)
                if action == "tap", scrollSearchRelativeDrift.floating == nil {
                    switch await tapViaXCUITestTreeAfterSearchMiss(step: step, notes: scrollSearchNote, phase: &phase) {
                    case .tapped(let outcome): return outcome
                    case .refused(let fact): xcuitestFact = " — " + fact
                    case .notApplicable: break
                    }
                }
                let message = leadingUnderreportedTree(
                    FailureTextLayout.addingToFact(why + xcuitestFact, to: await scrollSearchFailureMessage(step, result)), result: result)
                return StepOutcome(status: result.modalStopped ? failedWithoutKind(message) : failed(.notFound, message))
            }
            searchSwiped = true
            searchSentSwipes = result.swipes > 0 || result.hintJumps > 0 || result.reverseSweepDrags > 0
            toolWaitedForTarget = searchSentSwipes
        }

        // ロケータ解決の再試行(ファイル冒頭のセマンティクス参照: 最大3回、計700ms)
        var start = clock.now
        // 素取得が既に見た木より古いかもしれなければ、この 1 枚はキャッシュを迂回する(nextResolveBypassesCache の doc)
        let freshness: SnapshotFreshness = nextResolveBypassesCache
            ? .afterOwnMove : .afterSearch(swiped: searchSwiped)
        nextResolveBypassesCache = false
        var snapshot: SnapshotResponse
        do {
            if let carriedTree, !searchSwiped, !systemUICoveredThisStep, !pendingLaunchSettle,
               !elementLimitCeilingLatchedThisStep, carriedTree.stillCovers(at: clock.now) {
                snapshot = carriedTree.snapshot
                lastTreeThisStep = snapshot; observeTreeAfterLastInteraction(snapshot.elements)
            } else {
                snapshot = try await freshSnapshot(freshness)
            }
        } catch where action == "select" && StepFailureKind.of(thrown: error) == .appStoppedBySession {
            // 止めたアプリの select は空要素(Android と同じ)。次の検証が app-stopped-by-session で赤になる
            return StepOutcome(status: .skipped(selectEmptyReason), selectNotFound: true)
        }
        phase.snapshotMs += DurationConversion.milliseconds(clock.now - start)
        // アプリのプロセスが居ないのに別アプリの木で解決しようとしているなら、撃たずに断る(AppProcessGone)
        if let gone = await appGoneFailure(owner: snapshot.sessionBundleID, sentSwipes: scrollSwipesThisStep ?? 0) {
            return StepOutcome(status: failedWithoutKind(gone))
        }
        // 起動直後の最初のロケータ操作だけ、配置の静止を待ってから解決する(pendingLaunchSettle の doc)。
        // **settledSignature が自分で phase へ計上する**(ここでは足さない)
        if pendingLaunchSettle {
            pendingLaunchSettle = false
            let settled = try await settledSignature(phase: &phase)
            snapshot = settled.snapshot
            if settled.changed { noteCodesThisStep.insert(.settledAfterLaunch) }
        }
        // **直前の type が「打つ前後」でキーボードを動かしたか、ここで初めて確かめる**
        // (pendingTypeKeyboard の doc)。上の freshSnapshot は元々撮る1枚なので、
        // 動いていなければ比較だけで追加コストはゼロ。動いていたときだけ収束を待って撮り直す。
        // **読み返し(verifiesTypedText)の有無やモードに依存しない** —— type を実行した
        // ドライバが何であれ、ここで木を見て比べる
        // 前の type の出現待ちを待ち切った後、キーボードが今ここで出ていれば上限不足の事例として数える
        if keyboardWaitExhausted,
           KeyboardWait.onScreen(snapshot.keyboardFrame, screen: snapshot.screen) {
            keyboardWaitExhausted = false
            noteCodesThisStep.insert(.keyboardAppearedLate)
        }
        if pendingTypeKeyboard != nil {
            snapshot = try await consumePendingTypeKeyboardCheck(snapshot, phase: &phase)
        }
        // hideKeyboard の後、木がまだキーボードを申告していれば消えるまで待つ(pendingHideKeyboardWait の doc)。
        // 消えた後は整定を見る(下端の要素が戻り、中身が伸びる)
        if pendingHideKeyboardWait != nil {
            snapshot = try await consumePendingHideKeyboardWait(snapshot, phase: &phase)
        }
        // 宣言された割り込み(アプリ内メッセージ等)が出ていれば先に閉じる。**解決を試みる前**に
        // 行う: 覆われているだけで要素自体は解決できてしまい、タップが吸われる形があるため
        // (層3 の coveringHint と同じ事象。あちらは診断、こちらは宣言があるときの自動処理)
        try await dismissInterruption(in: &snapshot, phase: &phase)
        var resolved = LocatorResolver.resolve(step: step, in: snapshot)
        // **切り詰めが原因の未発見に、リトライ/ghost 救済の予算を燃やさない**。
        // ここで撮り直さないと、下のリトライループが全予算(バックオフ3回 or step.timeout 全部)を
        // 当たるはずのない既定上限のスナップショットで使い切ってから、ループを抜けた後の
        // 1回でようやく天井に当たる。**ghost 救済(実ジェスチャで画面を動かす)より前**に置く ——
        // 切り詰めが原因なら画面を動かさずに解決できる。以後の読みは freshSnapshot がラッチ経由で
        // 自動的に天井を維持する(elementLimitCeilingLatchedThisStep の doc)
        if resolved == nil, snapshot.truncatedCount > 0, !elementLimitCeilingLatchedThisStep {
            elementLimitCeilingLatchedThisStep = true
            snapshot = try await retakenAtElementLimitCeiling(snapshot, bypassingCache: false, phase: &phase)
            resolved = LocatorResolver.resolve(step: step, in: snapshot)
        }
        // **探索の直後は容器の外に並ぶ ghost 行を掴むことがある**(Compose iOS は容器の外にも子を報告する。
        // docs/verification/judgment.md「Compose の探索直後タップ」)。掴んだままタップすると容器の外を撃って**黙って飲まれる**
        // (値が変わらず、後段の検証だけが落ちて原因が遠い)。判定は `isOutsideContainer`(容器と交差しない = 完全に外)。
        // **またぎ(縁をまたぐ要素)まで対象に広げてはいけない**(試して撤回: S0110 が 2/10 → 5/10 に悪化。縁で救済スワイプを撃つと
        // わずかに動いた先の座標でタップする)。またぎは探索ループ側の見切れ判定に任せる(あちらは掴む前に送る)。
        // **このステップが探索したかは条件にしない**: ghost は「直前の探索」でなく**アプリがスクロールしていること**の帰結で木に残り続ける。
        // `scrollTo` と `tap` を別ステップで書くと searchSwiped が false になり、防御がまるごと素通りしていた
        func grabbedGhost(_ candidate: (ElementInfo, FlowLocator?)?) -> Bool {
            guard let element = candidate?.0, step.containerInference ?? true
            else { return false }
            return ContainerGeometry.isOutsideContainer(element, in: snapshot.elements, screen: snapshot.screen)
        }
        // **`[n]` を書いていないセレクタの先頭の一致が容器の外の残りで、容器の中に別の一致があるなら、容器の中の最初の一致を掴む**
        // (人が見て押すのはそちら。UIKit は初めから外の行を木に出さないので同じ結果になる)。外の残りを掴むと救済の送りで一覧を
        // 戻し、行き過ぎて見失う・別の行を押す(10周目の探索 ilocal F1・F5: RN / SwiftUI の `tap("行 *")`)。序数・相対の指定は
        // 利用者が1つを選んでいるので替えない
        // **触れない形(覆いの下・外側の一覧に切り取られた。`TapTargetGeometry.touchBlock` = 探索・撃つ前の断りと同じ判定)の先頭の
        // 一致も同じく替える**(ヘッダの裏で人に見えない行を押して緑・見えているカードがあるのに断った。11周目の探索 ilocal F5・F9)
        var swappedFrom: ElementInfo?  // 足跡用: 触れない先頭の一致を替えたときの元の一致
        func untouchable(_ candidate: ElementInfo) -> Bool {
            guard step.containerInference ?? true else { return false }
            return ContainerGeometry.isOutsideContainer(candidate, in: snapshot.elements, screen: snapshot.screen)
                || TapTargetGeometry.touchBlock(candidate, in: snapshot.elements, screen: snapshot.screen,
                                                safeAreaTop: snapshot.safeAreaTop, scale: driver.pointScale,
                                                inferring: true, searchFinger: nil,
                                                paintOrderIsReal: paintOrderIsReal(snapshot.elements)) != nil
        }
        if let first = resolved?.0, untouchable(first), let locator = step.locator, resolved?.1 == nil, locator.index == nil,
           locator.relative?.isEmpty ?? true,
           let inside = LocatorResolver.candidates(locator, elements: snapshot.elements, screen: snapshot.screen)?.first(where: { !untouchable($0) }) {
            swappedFrom = first
            resolved = (inside, nil)
        }
        if let refusal = liftedEdgeRefusal(resolved?.0, ghost: grabbedGhost(resolved), action: action, step: step, in: snapshot) { return StepOutcome(status: failedWithoutKind(refusal)) }
        let initiallyOutside = grabbedGhost(resolved)  // 足跡用(判定には使わない): 救済の前に容器の外と読んだか・そのときの枠
        let initialTargetFrame = resolved?.0.frame
        var ghostRetries = 0
        var ghostSwipes = 0
        // 救済の送りごとの事実(送る前の対象と容器の枠・送り方・引き直した枠)。救済を通ったステップの注記と見失った失敗文の末尾にだけ出す
        var ghostTrace: [String] = []
        // 非有限の値で Int() が落ちないように(枠はブリッジの申告のまま)
        func traceNumber(_ v: Double) -> String { v.isFinite ? String(Int(saturating: v.rounded())) : "?" }
        func traceRect(_ r: FTRect) -> String {
            "(\(traceNumber(r.x)),\(traceNumber(r.y)) \(traceNumber(r.width))x\(traceNumber(r.height)))"
        }
        func traceAfterRescue() {
            guard rescuedFrom != nil, let last = ghostTrace.last, !last.contains(" -> ") else { return }
            ghostTrace[ghostTrace.count - 1] = last + " -> " + (resolved.map { traceRect($0.0.frame)
                + (grabbedGhost($0) ? " still outside" : "") } ?? "not in the tree")
        }
        // 救済の動きが慣性を残したか(下の空打ちの根拠。runScrollSearch の leftInertia と同じ規則)
        var ghostLeftInertia = false
        // 送っても対象が動かなかった(送る前と同じ矩形のまま容器の外)= スクロールの中身ではない。以後は送らない
        // (実機 Pixel 4a・E2EY-CMP の引き伸ばせるシート: 間引かれた入れ物のせいでシートの頭が本文の一覧の子に
        // 再配線され ghost と読まれ、tap が本文を2回送ってから押していた)。木だけでは Compose iOS の切り詰められた
        // 行の子(本物の ghost)と区別できないので、送った結果で止める
        // **ほかの要素は動いたのに対象だけが動かなかったときだけ**止める。何も動かなかった送り(容器が吸った・効かなかった)は
        // 対象がスクロールの中身でない証拠にならないので、従来どおり送り直す
        var ghostDidNotMove = false
        var frameBeforeGhostSwipe: FTRect?
        // 送る前の木の全要素の矩形(対象が動いていなければ、食い違い = ほかの何かが動いた)
        var framesBeforeGhostSwipe: [FTRect] = []
        // **比べるのは送った直後の1回だけ**(比べたら控えを捨てる)。待ち付きの分岐は送りの上限に達した後も読み直しを
        // 続けるので、古い控えと比べ続けると無関係なアニメーション(スピナー等)で「対象だけ動かない」が立ち、待ちが早く終わる
        func stillUnmovedGhost() -> Bool {
            defer { frameBeforeGhostSwipe = nil }
            guard let before = frameBeforeGhostSwipe, grabbedGhost(resolved), let now = resolved?.0.frame,
                  snapshot.elements.map(\.frame) != framesBeforeGhostSwipe else { return false }
            return ContainerGeometry.sameFrame(now, before)
        }
        // 救済の「送り」1回(2周目以降の再試行から呼ぶ・両分岐で同じ救済)。撮り直し・再解決・打ち切りは呼び手の周回の末尾。関所を外したステップは撃たない
        func sendGhostRescue(_ element: ElementInfo, phase: inout PhaseAccumulator) async throws {
            guard liftedModalFramesThisStep == nil else { return ghostTrace.append("\(traceRect(element.frame)): not sent (searched behind an open sheet)") }
            guard step.noScroll != true else { return ghostTrace.append("\(traceRect(element.frame)): not sent (scroll: .noScroll)") }
            frameBeforeGhostSwipe = element.frame
            framesBeforeGhostSwipe = snapshot.elements.map(\.frame)
            let finger = FTSwipeDirection(rawValue: step.direction ?? "") ?? .up
            let container = ContainerGeometry.clippingContainer(
                of: element, in: snapshot.elements,
                inferring: step.containerInference ?? true)
            // **探索の軸と直交する向きにだけ容器の外へ外れた対象(横の棚の窓の外のカード)は送らない**: 縦の払いは外側の一覧を動かして
            // 対象を木から追い出すだけ。撃つかの判断は下の `acrossAxisRefusal`
            if let container, ScrollRecoveryGeometry.isOutsideAcrossSwipeAxis(element, container: container, searching: finger) {
                return ghostTrace.append("\(traceRect(element.frame)) in \(traceRect(container)): not sent (outside the container across the swipe axis)")
            }
            // **距離を測ってその分だけ動かす**(recoveryJump 参照)。全画面スワイプだと
            // 100pt のずれに対して1ページ動いてしまい、**行き過ぎて往復する**。
            // 容器が分かるときだけ使える手なので、駄目なら全画面スワイプへ落ちる
            // **慣性を出さないドラッグで戻す**(`slowDrag`)。速いドラッグ(`hintDrag` = 0.3 秒)は CMP の iOS で指定の約2倍流れ
            // (441pt を戻す1本で中身が 810〜865pt 動いた・手元8台×2周で 16/16)、行が画面の上の外まで行き過ぎて見失った(8/16 赤)
            // 掴む枠は画面とキーボードの外で切る(slowDrag は渡した枠を始点・終点の両方に使う)。始点は押せる行の上に置かない
            // (遅いドラッグは行の上で始めると押下になり遷移する = 縁の見切れの寄せと同じ)
            if let container,
               let jump = ScrollRecoveryGeometry.recoveryJump(for: element, container: container),
               let dragArea = KeyboardGeometry.visibleDragArea(container, in: snapshot),
               await slowDrag(jump: jump, container: dragArea, screen: snapshot.screen, avoidingPressablesIn: snapshot.elements, phase: &phase) {
                ghostTrace.append("\(traceRect(element.frame)) in \(traceRect(container)): slow-dragged (jump \(traceNumber(jump)))"
                    + " within \(traceRect(dragArea))")
                ghostSwipes += 1
                recordContainerNudge(step: step, container: container, finger: jump > 0 ? .up : .down, jump: jump, treeBefore: snapshot.elements)
                // 送りの直後は容器が次の1タッチを吸う(実測で空打ちを足して 8/48 → 0/48。`testRecoverySwipeIsFollowedByTheEmptyDrag`)。
                // 遅いドラッグでも吸わないかは測っていないので、空打ちの根拠を残す
                ghostLeftInertia = true
                _ = try await settledSignature(phase: &phase)
                return
            }
            // **行き過ぎた側なら逆へ送る**(recoveryDirection 参照)。同じ向きに
            // 送り続けると遠ざかるだけで、実測でも2回撃って外のままだった
            var recovery = step
            recovery.direction = (container
                .map { ScrollRecoveryGeometry.recoveryDirection(for: element, container: $0,
                                              searching: finger) } ?? finger).rawValue
            // 横は対象の容器の中で払う(枠を渡さない既定の払いは画面の中央の高さ = 棚の外を通り、1ミリも動かさない)
            if finger == .left || finger == .right, recovery.scrollFrame == nil, recovery.scrollFrameRect == nil {
                recovery.scrollFrameRect = container
            }
            let swipedViaXCUITest = try await swipeWithFallback(
                FTSwipeDirection(rawValue: recovery.direction ?? "") ?? finger,
                intent: .search,
                // **座標も逆向きで作り直す**(path は向きを内包している)
                path: scrollPath(step: recovery, intent: .search, in: snapshot),
                guardingKeyboardIn: snapshot, step: recovery, phase: &phase)
            if !swipeLeavesNoInertia(swipedViaXCUITest: swipedViaXCUITest) { ghostLeftInertia = true }
            ghostTrace.append("\(traceRect(element.frame)) in \(container.map(traceRect) ?? "no container"): swiped \(recovery.direction ?? "?")")
            ghostSwipes += 1
            if let container { recordContainerNudge(step: step, container: container, finger: FTSwipeDirection(rawValue: recovery.direction ?? "") ?? finger, jump: nil, treeBefore: snapshot.elements) }
            _ = try await settledSignature(phase: &phase)
        }
        // 救済の送りを撃った後は、送りの元にした要素と同じ要素を引き直す(セレクタのまま引き直すと、序数・ワイルドカードは
        // 送りで入れ替わった木の先頭 = 別の行を返す。SameTargetResolution)。まだ一度も送っていない間はセレクタで引く
        var rescuedFrom: (element: ElementInfo, elements: [ElementInfo])?
        func reresolve(in snapshot: SnapshotResponse) -> (ElementInfo, FlowLocator?)? {
            guard let rescuedFrom else { return LocatorResolver.resolve(step: step, in: snapshot) }
            return SameTargetResolution.resolve(step: step, original: rescuedFrom.element,
                                                originalElements: rescuedFrom.elements, in: snapshot)
        }
        // この待ちで読んだ木に Compose の要素があったか(ラッチ。ここから先の再読みごとに足す)
        var composeSeenInWait = ElementRenderer.containsCompose(snapshot.elements)
        if resolved == nil || grabbedGhost(resolved) {
            if let timeout = step.timeout {
                // timeout == 0: リトライなし(初回スナップショットのみ。ifCanSelect/select の空振り短縮用)
                if timeout > 0 {
                    let retryDeadline = clock.now.advanced(by: .seconds(timeout))
                    var backoff = PollBackoff()
                    var attempt = 0
                    var lastAlertCheck: ContinuousClock.Instant?
                    var alertCheckable = true
                    let waitStart = clock.now
                    var lastTreeChange = waitStart
                    // **「対象だけ動かない」でも待ちは打ち切らない**(送りをやめるだけ)。明示した待ちは書き手が「この間に
                    // 落ち着く」と言っている = スピナー等で立った印で残りを捨てると、落ち着く前の残像を叩く
                    retryLoop: while resolved == nil || grabbedGhost(resolved), clock.now < retryDeadline {
                        toolWaitedForTarget = true
                        start = clock.now
                        try await Task.sleep(for: backoff.nextDelay())
                        phase.waitMs += DurationConversion.milliseconds(clock.now - start)
                        // **待ち付きでも既定の再試行と同じ救済を掛ける**(待つだけだと容器の外のまま期限が尽き、
                        // 画面外を撃って ok になる)。送る回数の上限は既定の再試行と同じ N-1 回(既定は attempt 1..N-1 で
                        // 送る = 1周目は撮り直しだけ。待ちの長さで送り続けない・既定より多く送ると行き過ぎて容器の外へ押し戻す)
                        if attempt > 0, !ghostDidNotMove, ghostSwipes < LocatorRetry.defaultAttempts - 1,
                           !grabsOnly,
                           grabbedGhost(resolved),
                           let element = resolved?.0 {
                            try await sendGhostRescue(element, phase: &phase)
                            rescuedFrom = (element, snapshot.elements)
                        }
                        attempt += 1
                        start = clock.now
                        // 探索後の再試行もキャッシュを捨てる。古い木は撮り直しても同じものが
                        // 返るので、素取得だと**再試行の予算をまるごと空振りに使う**
                        let elementsBefore = snapshot.elements, dismissalsBefore = interruptDismissalTotal
                        snapshot = try await freshSnapshot(.repoll(afterSearchSwiped: searchSwiped, composeSeen: composeSeenInWait))
                        composeSeenInWait = composeSeenInWait || ElementRenderer.containsCompose(snapshot.elements)
                        phase.snapshotMs += DurationConversion.milliseconds(clock.now - start)
                        // **探し直している間に湧いた割り込みも閉じる**(まだ撃つ前なので撃ち直しの問題は無い。
                        // 責務表の「操作可能になるのを待っている間」と同じ扱い)。実測(Apple マップ): 出発地を選んだ
                        // 後の「安全に目的地に到達するために」が、次の手の経路カードを探す間に出て、閉じないまま時間切れ
                        try await dismissInterruption(in: &snapshot, phase: &phase)
                        let previous = resolved
                        resolved = reresolve(in: snapshot)
                        traceAfterRescue()
                        if previous != nil { ghostRetries += 1 }
                        if stillUnmovedGhost() { ghostDidNotMove = true }
                        // 相手が登録の無いシステムアラートのボタンなら、待ちを打ち切って下のドライバ切替(fallback の木)へ渡す。
                        // 打ち切らないと、アプリの木を `waitSeconds` いっぱい探してからアラートを見る(Apple マップの起動直後の
                        // `tap '許可しない' waitSeconds: 10` が 12 秒)
                        // 照会は `unregisteredAlertCheckInterval` に1回まで(待ちの周回は最短 0.1 秒刻み = 毎周聞くと本物の待ちが照会の分だけ間延びする)
                        if resolved == nil, alertCheckable, lastAlertCheck.map({ clock.now - $0 >= Self.unregisteredAlertCheckInterval }) ?? true {
                            lastAlertCheck = clock.now
                            switch await targetIsOnUnregisteredSystemAlert(step: step, action: action, phase: &phase) {
                            case true?: break retryLoop
                            case false?: break
                            case nil: alertCheckable = false
                            }
                        }
                        // 割り込みを閉じた周も動いた扱い(閉じた後の木は出る前と同じになる)。指紋は値を含まないので別に比べる
                        if placeholderWaitCutoff != nil,
                           interruptDismissalTotal != dismissalsBefore
                            || StaleFrameDetector.treeFingerprint(of: snapshot.elements) != StaleFrameDetector.treeFingerprint(of: elementsBefore)
                            || snapshot.elements.map(\.value) != elementsBefore.map(\.value)
                            || snapshot.elements.map(\.checked) != elementsBefore.map(\.checked) {
                            lastTreeChange = clock.now
                        }
                        if let cutoff = placeholderWaitCutoff, resolved == nil, clock.now - lastTreeChange >= .seconds(cutoff.seconds),
                           clock.now < retryDeadline, cutoff.applies(step.locatorChain, snapshot) {
                            placeholderWaitStoppedAfter = Double(DurationConversion.milliseconds(clock.now - waitStart)) / 1000
                            break retryLoop
                        }
                    }
                }
            } else {
                var backoff = PollBackoff()
                for attempt in 0..<LocatorRetry.defaultAttempts {
                    toolWaitedForTarget = true
                    start = clock.now
                    try await Task.sleep(for: backoff.nextDelay())
                    phase.waitMs += DurationConversion.milliseconds(clock.now - start)
                    // **撮り直しだけでは戻らないことがある**(実測: 3回撮り直しても
                    // 容器の外に報告されたまま = タップが飲まれて `selected=-`)。
                    // 探索ループと同じく**もう1回送って**容器の中へ入れる。1周目は撮り直しだけ
                    // (木の遅れなら送らずに直る)、2周目以降だけ送る = 正常系のコストを増やさない
                    // **指の向きを持たないステップでも救済に入る**: 素の `tap` は direction を
                    // 持たないが、ghost は容器の外に居ることが分かっているので、戻す向きは
                    // `recoveryJump` / `recoveryDirection` が幾何から決められる(既定の finger は
                    // 「内側に居るとき」しか使われない)
                    if attempt > 0, !grabsOnly, grabbedGhost(resolved), let element = resolved?.0 {
                        try await sendGhostRescue(element, phase: &phase)
                        rescuedFrom = (element, snapshot.elements)
                    }
                    start = clock.now
                    snapshot = try await freshSnapshot(.repoll(afterSearchSwiped: searchSwiped, composeSeen: composeSeenInWait))
                    composeSeenInWait = composeSeenInWait || ElementRenderer.containsCompose(snapshot.elements)
                    phase.snapshotMs += DurationConversion.milliseconds(clock.now - start)
                    try await dismissInterruption(in: &snapshot, phase: &phase)  // 上の timeout 付きの再試行と同じ
                    let previous = resolved
                    resolved = reresolve(in: snapshot)
                    traceAfterRescue()
                    if previous != nil { ghostRetries += 1 }
                    if resolved != nil, !grabbedGhost(resolved) { break }
                    if stillUnmovedGhost() { ghostDidNotMove = true; break }
                }
            }
        }

        // driver フォールバック(ハイブリッド): primary(in-app)で解決できない、または primary が
        // label 部分一致(substring)でしか解決できていないとき、fallbackDriver(XCUITest=システム UI)
        // の snapshot でも解決を試す。act は解決した driver で行う。
        // substring 誤解決の誤検知(in-app の label がシステム UI label の部分文字列で contains 命中し、
        // 本来当てたいシステム UI 要素へフォールバックされない)を、fallback の exact 一致で上書きする。
        // primary が exact のときは fallback を照会しない(コスト増なし)。
        // **select はここでは照会しない**(空と答える直前の1回だけ `selectedFromSystemUI` が見る)。`select("wv_result=*")` は
        // ワイルドカードが quality=substring になり毎回ここを踏む。旧ランナーの fb.snapshot() は springboard セッションを張り、
        // **同一デバイス1セッション制約でアプリ attach を潰した**(WebView で直後の type が入らない。今の口は `SystemUIDriver` の doc)
        // 掴み直しの結果を**必ず注記に残す**: 救えたなら「なぜ遅かったか」の説明になり、
        // 救えなかったなら「タップが飲まれた可能性」を失敗調査の起点にできる(黙るのが最悪)
        // **救済で送った直後は、容器が次の1タッチを吸う**(探索終端と同じ既知の形。
        // docs/verification/resolved.md「スクロールした直後のタップ」)。探索終端では空打ちドラッグで
        // 肩代わりしているが、**救済経路には無かった** —— 実測(8並列 40 サンプル):
        // 救済が走った 18 件のうち **4 件が失敗**、走らなかった 22 件は **0 件**(p≈0.03)。
        // しかも失敗時の対象は容器のど真ん中(y=519〜534 / 容器 230..692)で座標は正しい。
        // 探索終端と**同じ順序**で肩代わり → 静止 → 掴み直しを行う
        // **直前のステップの swipe が慣性を残したまま、いまそのリストの中の要素を押す**ときも同じ空打ちで吸う。
        // 撃たないと tap が慣性を止めるだけで、`ok` のまま押せていない(CMP の iOS。swipeInertiaPending の doc)。
        // 探索で撃った場合(ghostSwipes / searchSentSwipes)は探索側の空打ちが吸っているので重ねない。
        // 木を撮り直して座標を引き直す理由と「待たない」理由は settleAfterFind と同じ(慣性の途中の空打ちが止める役も担う)
        // **容器の外の要素には撃たない**(動いていない物に約 1.3 秒払う)。**Flutter には撃たない** —— 空打ち自身が慣性を作り(FD-2.2)、
        // この経路が無くても DSL の tap は 6/6 正しく押せた(空打ちを切った対照。CMP は 11/16 が押せていない)
        if inertiaFromPriorStep, uiFramework != .flutter, ghostSwipes == 0, !searchSentSwipes, !grabsOnly, TouchAction.interactsByTouch(action),
           var target = resolved?.0, shouldEmptyDrag(for: target, renderer: await emptyDragRenderer(for: target)),
           ContainerGeometry.clippingContainer(of: target, in: snapshot.elements,
                                               inferring: step.containerInference ?? true) != nil {
            if driver.treeLagsBehindMotion {
                start = clock.now
                let fresh = try await freshSnapshot(.afterOwnMove)
                phase.snapshotMs += DurationConversion.milliseconds(clock.now - start)
                // 撮った時点でブリッジの ref の表はこの木のもの。下で空打ちを撃たない枝も `resolved` の ref で撃つので、
                // ここで引き直す。**引き直せなければ撃たずに失敗**(前の木の ref は別の要素を指しうる = 別の行を押して ok)
                guard let refreshed = SameTargetResolution.resolve(step: step, original: target,
                                                                   originalElements: snapshot.elements, in: fresh) else {
                    return StepOutcome(status: failed(.notFound,
                        "the element was found, but it could not be found again in the screen re-read to absorb the"
                        + " previous swipe's momentum. Nothing was tapped: the earlier reference would now point at"
                        + " another element"))
                }
                target = refreshed.0
                snapshot = fresh
                resolved = refreshed
            }
            let x = target.frame.centerX
            let y = min(target.frame.centerY,
                        snapshot.screen.y + snapshot.screen.height - ScrollGeometry.bottomUncoveredBand - 1)
            if EmptyDragGeometry.emptyDragIsSafe(x: x, y: y, of: target, in: snapshot.elements, screen: snapshot.screen),
               let stroke = EmptyDragGeometry.emptyDragStroke(of: EmptyDragGeometry.pressableToLeave(target, in: snapshot.elements), x: x, y: y, searching: inertiaDirection?.rawValue,
                                           in: snapshot.elements, screen: snapshot.screen) {
                await emptyDrag(x: stroke.from.x, y: stroke.from.y, toX: stroke.to.x, toY: stroke.to.y)
                let settled = try await settledSignature(phase: &phase)
                let beforeDrag = snapshot
                snapshot = settled.snapshot
                // 取り直せないなら撃たずに失敗(下の空打ち後の分岐と同じ理由: 古い ref のまま撃つと別の要素を押して ok になる)
                guard let refreshed = SameTargetResolution.resolve(step: step, original: target,
                                                                   originalElements: beforeDrag.elements, in: snapshot) else {
                    return StepOutcome(status: failed(.notFound,
                        "the element was found, but the drag that absorbs the previous swipe's momentum"
                        + " changed the screen and it is gone from the tree (the drag may have fired a"
                        + " row or button under it). Nothing was tapped: the earlier reference would now"
                        + " point at another element"))
                }
                resolved = refreshed
            }
        }

        if ghostSwipes > 0, ghostLeftInertia, let target = resolved?.0,
           shouldEmptyDrag(for: target, renderer: await emptyDragRenderer(for: target)) {
            let x = target.frame.centerX
            let y = min(target.frame.centerY,
                        snapshot.screen.y + snapshot.screen.height - ScrollGeometry.bottomUncoveredBand - 1)
            if EmptyDragGeometry.emptyDragIsSafe(x: x, y: y, of: target, in: snapshot.elements,
                                    screen: snapshot.screen),
               let stroke = EmptyDragGeometry.emptyDragStroke(of: EmptyDragGeometry.pressableToLeave(target, in: snapshot.elements), x: x, y: y, searching: step.direction,
                                           in: snapshot.elements, screen: snapshot.screen) {
                await emptyDrag(x: stroke.from.x, y: stroke.from.y, toX: stroke.to.x, toY: stroke.to.y)
                let settled = try await settledSignature(phase: &phase)
                let beforeDrag = snapshot
                snapshot = settled.snapshot
                // 空打ちで木が入れ替わるので ref を取り直す(古い ref は別要素を指す)。**取り直せないなら撃たずに失敗させる**: 空打ちが画面を変えた(下の行・ボタンが
                // 発火した)形で、古い ref のまま撃つと新しい木の別の要素を押して ok になる(物理 iPhone 13: 空打ちで診断画面へ遷移 → 古い ref が #tab_home を押して
                // ホームへ戻り ok)。救済(キャッシュ・指紋・FM)にも回さない —— 変わった画面で別の要素へ「修復」するのも同じ誤った緑。撃ち直しもしない(吸われた操作と同じ規律)
                guard let refreshed = SameTargetResolution.resolve(step: step, original: target,
                                                                   originalElements: beforeDrag.elements, in: snapshot) else {
                    return StepOutcome(status: failed(.notFound,
                        "the element was found, but the relief drag after \(ghostSwipes) extra swipe(s)"
                        + " changed the screen and it is gone from the tree (the drag may have fired a"
                        + " row or button under it). Nothing was tapped: the earlier reference would now"
                        + " point at another element"))
                }
                resolved = refreshed
            }
        }

        var straddleNote: String?
        var ghostNote: String?
        // 足跡: 容器の外の判定(外と読んだ回・救済した回だけ残す = 外れていない大多数のタップは何も足さない)
        let finallyOutside = grabbedGhost(resolved)
        if initiallyOutside || finallyOutside || ghostRetries > 0 || swappedFrom != nil {
            let grabbed = resolved?.0
            let container = grabbed.flatMap {
                ContainerGeometry.clippingContainer(of: $0, in: snapshot.elements, inferring: step.containerInference ?? true)
            }
            let screen = snapshot.screen
            let containerOffScreen = container.map {
                $0.x < screen.x || $0.y < screen.y
                    || $0.x + $0.width > screen.x + screen.width || $0.y + $0.height > screen.y + screen.height
            }
            var facts: [String: String] = [
                "initiallyOutside": StepTraceFormat.bool(initiallyOutside),
                "initialTargetFrame": StepTraceFormat.frame(initialTargetFrame),
                "outside": StepTraceFormat.bool(finallyOutside),
                "target": grabbed.map(TapTargetGeometry.describe) ?? "none",
                "targetFrame": StepTraceFormat.frame(grabbed?.frame),
                "container": StepTraceFormat.frame(container),
                "containerOffScreen": containerOffScreen.map(StepTraceFormat.bool) ?? "none",
                "retries": String(ghostRetries), "swipes": String(ghostSwipes),
                "didNotMove": StepTraceFormat.bool(ghostDidNotMove),
            ]
            // 先頭の一致が容器の外・覆いの下だったので、触れる別の一致へ替えた(押した物はセレクタの先頭の一致ではない)
            if let swappedFrom {
                facts["swappedFrom"] = TapTargetGeometry.describe(swappedFrom)
                facts["swappedFromFrame"] = StepTraceFormat.frame(swappedFrom.frame)
            }
            trace(.containerOutside, facts: facts)
        }
        if finallyOutside {
            // 掴むだけの手(select 等)は何も送らない = 「操作が飲まれたかも」と容器の外で撃った印を付けない
            if !grabsOnly { noteCodesThisStep.insert(.actedOutsideContainer) }
            ghostNote = "the element is still reported outside its scroll container"
                + " (\(ghostRetries) re-resolve(s), \(ghostSwipes) extra swipe(s))"
                + (ghostDidNotMove ? " and did not move when the container was swiped, so no more swipes were sent" : "")
                + (grabsOnly ? "" : "; the interaction may be swallowed")
                + (ghostTrace.isEmpty ? "" : " [rescue: " + ghostTrace.joined(separator: "; ") + "]")
            // `scroll: .noScroll` の明示は救済の払いも送らない(上の `sendGhostRescue`)= 外のまま押すと背面の物に当たるか飲まれる(DR-332)
            if !grabsOnly, step.noScroll == true {
                return StepOutcome(status: failed(.notFound, Self.noScrollLeftoverRefusal(step, target: resolved?.0, trace: ghostTrace)))
            }
            // 救済の後も容器の窓の外(軸と直交する向き)に居て、枠が窓と交わらない(見えている幅 0)対象は人に押せない = 撃たない(画面との交わりだけでは
            // 棚の切り取りが見えず「描かれている」と数えていた)。中心だけ外で枠が窓に掛かっているカードは見えているので断らない
            if !grabsOnly, let refusal = Self.acrossAxisLeftoverRefusalIfOutside(step, target: resolved?.0, in: snapshot, trace: ghostTrace,
                                                                                   rescueSentAndTargetFollowed: ghostSwipes > 0 && !ghostDidNotMove) {
                return StepOutcome(status: failed(.notFound, refusal))
            }
            if !grabsOnly, let target = resolved?.0, OcclusionGeometry.stackedRefs(snapshot.elements).contains(target.ref) {
                return StepOutcome(status: failed(.notFound, Self.stackedLeftoverRefusal(step, target: target, trace: ghostTrace)))
            }
        } else if ghostRetries > 0 {
            ghostNote = "re-resolved \(ghostRetries) time(s)"
                + (ghostSwipes > 0 ? " with \(ghostSwipes) extra swipe(s)" : "")
                + " — the element was first reported outside its scroll container"
                + (ghostTrace.isEmpty ? "" : " [rescue: " + ghostTrace.joined(separator: "; ") + "]")
        }

        // **解決できないのは上限で間引かれたからかもしれない**。否定アサーションと同じ retake を操作側にも入れる
        // (誤った成功ではなく**実在する要素での赤**(flake)になる形だが、直す手段は同じ)。
        // **ドライバ切替と指紋照合より前**に置く: 切り詰められた木で指紋を照合すると、実在する本命が
        // 候補に無いまま同じ型+ラベルの別要素が「ちょうど1件」になり、修正提案が利用者の .swift へ書き戻される。
        // **`select` も対象にする**(下のドライバ切替は select を除く = 部分一致のたびの照会とアラートを閉じる操作を、掴むだけの手でしない。
        // 空と答える直前の1回だけ `selectedFromSystemUI` が見る)。`ifCanSelect` が切り詰められた木で「無い」側の枝を選ぶのは
        // notExist の誤った成功と同じ形なので、掴めないことが答えになり得るコマンドこそ要る。
        // **ラッチが既に立っているならここは撮らない**(上のリトライループ入口で撮り直していれば、以後の周回は freshSnapshot が
        // ラッチ経由で天井のまま読んでいる = もう1枚撮っても同じ木が返るだけ)
        if resolved == nil, snapshot.truncatedCount > 0, !elementLimitCeilingLatchedThisStep {
            // **ラッチを立てる**: one-shot の arm はこの1枚にしか効かないので、このステップの後続読み(freshSnapshot 経由・
            // 下の readback ヘルパの直呼び)も天井で撮らせる(elementLimitCeilingLatchedThisStep の doc)。立てないと縁またぎの
            // 撮り直し(straddle 補正)や type/clearInput の読み返しが既定上限へ戻り、この撮り直しで拾えた対象がまた落ちる
            elementLimitCeilingLatchedThisStep = true
            snapshot = try await retakenAtElementLimitCeiling(snapshot, bypassingCache: false, phase: &phase)
            resolved = reresolve(in: snapshot)
        }

        var actingDriver: AppDriver = driver
        var switchedToFallbackDriver = false
        if action != "select", let fb = fallbackDriver {
            let primaryQuality = resolved == nil ? nil : LocatorResolver.resolveDetailed(step: step, in: snapshot)?.quality
            if resolved == nil || primaryQuality == .substring {
                start = clock.now
                var fsnap = try await fb.snapshot()
                phase.snapshotMs += DurationConversion.milliseconds(clock.now - start)
                // **どちらでも解決できないときだけ**システム許可アラートを閉じる(閉じたら
                // 木を取り直して1回やり直す)。解決できているならシナリオ自身がそのアラートを
                // 操作しようとしているので奪わない(dismissSystemAlert の宣言)
                if resolved == nil, LocatorResolver.resolveDetailed(step: step, in: fsnap) == nil {
                    var dismissed = await dismissSystemAlert(in: fsnap, via: fb) != nil
                    if uncertainAlertPress != nil {
                        // 押した手が届いたか分からない。閉じたと分かるまで進まず(門が待つ)、残れば門の文で落とす
                        if let blocked = try await waitOutSystemUI(step: step, phase: &phase) { return StepOutcome(status: blocked) }
                        dismissed = uncertainAlertPress == nil
                        // 印が残って通ったのは、対象がアラートの木で解けた回だけ。裏のアプリの木は採らない
                        if !dismissed {
                            fsnap = (try? await fb.snapshot()) ?? fsnap
                            if let uncertain = uncertainAlertPress, LocatorResolver.resolveDetailed(step: step, in: fsnap) == nil {
                                return StepOutcome(status: await failedByUncertainAlertPress(uncertain.failure))
                            }
                        }
                    }
                    if dismissed {
                        start = clock.now
                        fsnap = (try? await fb.snapshot()) ?? fsnap
                        phase.snapshotMs += DurationConversion.milliseconds(clock.now - start)
                        snapshot = (try? await driver.snapshot()) ?? snapshot
                        resolved = reresolve(in: snapshot)
                    }
                }
                // 救済の送りの後は替えない(素のセレクタの一致は送りの元にした要素と限らない)
                if rescuedFrom == nil, let r = LocatorResolver.resolveDetailed(step: step, in: fsnap),
                   resolved == nil || r.quality == .exact {
                    resolved = (r.element, r.usedFallback)
                    snapshot = fsnap
                    actingDriver = fb
                    switchedToFallbackDriver = true
                    actsOnFallbackTreeThisStep = true
                }
            }
        }
        // inapp-boost: in-app の木で解けない対象は、キーボードを閉じる・指紋で直す前に XCUITest の木を1回照会する(DR-202)
        if resolved == nil, rescuedFrom == nil, action != "select", let c = await appXCUITestTreeActionTarget(step: step, action: action, page: snapshot, phase: &phase) {
            (resolved, snapshot, actingDriver, switchedToFallbackDriver) = ((c.element, c.usedFallback), c.snapshot, c.driver, true)
            actsOnFallbackTreeThisStep = true
        }

        // 要素0個の木の読み直し。XCUITest の木への切り替え(上の2つ)の後に置く(前に置くと、その木でしか解けない対象への切り替えが遅れる)。
        // 全画面のキーボードが木を隠している間は読み直さない(閉じるまで要素は戻らない。Android の横向きの抽出ビューで毎回 5〜7 秒払っていた)
        if resolved == nil, step.timeout == nil, !switchedToFallbackDriver, EmptyTreeAbsence.isAwaitingRead(snapshot) {
            resolved = try await rereadWhileTreeIsEmpty(&snapshot, searchSwiped: searchSwiped, composeSeen: &composeSeenInWait,
                                                        phase: &phase, resolve: reresolve)
        }

        // select は掴むだけ(撃たない)ので、スコープの容器が in-app の木で空の形だけ XCUITest の木の要素を掴む(DR-199。ref は撃たないので使わない)
        var selectTreeSource: StaleFrameDetector.TreeSource?   // nil = `snapshot` は主ドライバの木のまま
        if resolved == nil, action == "select",
           let tree = await scopedPresenceTree(step: step, snapshot: snapshot, phase: &phase),
           let found = LocatorResolver.resolve(step: step, in: tree) {
            resolved = found
            snapshot = tree
            selectTreeSource = .xcuitest
            noteCodesThisStep.insert(.scopeResolvedViaXCUITestTree)
        }

        var status: StepResult.Status = .passed
        var healedStep: FlowStep?
        var healedByFingerprint = false
        // ロケータのフォールバック(.passedViaFallback)とは別物。ドライバ切替の注記のみで、
        // FTRuntime の修正提案(セレクタ更新)は誘発しない
        var driverFallback: String?
        var element: ElementInfo
        // このステップが(自分の手で)キーボードを閉じて木を引き直したか。閉じた後の木では覆いの送り・断りをやり直す
        var keyboardClosedThisStep = false

        if let (found, usedFallback) = resolved {
            element = found
            if let fallback = usedFallback { status = .passedViaFallback(fallback) }
        } else if action == "select" {
            // **select だけは掴めなくても失敗させない**(空要素を返して呼び出し側に .isEmpty で
            // 分岐させる契約)。自己修復の対象にもしない — 掴めないことが答えになり得るコマンドで
            // 別要素へ誤リダイレクトすると、空のはずが値を持って返る。システム UI は notExist と同じく空と答える前に1回だけ見る
            if let onSystemUI = await selectedFromSystemUI(step: step, phase: &phase) { return onSystemUI }
            return StepOutcome(status: .skipped(selectEmptyReason), selectNotFound: true)
        } else if let fingerprint,
                  let found = fingerprint.resolve(in: snapshot.elements.filter {
                      !ContainerGeometry.hasClampedCoordinates($0, in: snapshot.elements,
                                                  inferring: step.containerInference ?? true)
                  }) {
            // ロケータ指紋: 前回このロケータが解決できた要素の type+label が現在の木に
            // **ちょうど1件**だけ一致したので、決定的に解決する。0件・複数件のときは
            // `resolve(in:)` が nil を返し、下の「見つからない」へそのまま落ちる(採否は二値のみ)
            element = found
            var notes: [String] = []
            note(.healFingerprintMatch, into: &notes)
            if let graded = SelectorNaming(snapshot).graded(for: found, in: snapshot) {
                // 書けるセレクタは修正提案(FTRuntime.perform)に乗せる。**書けるセレクタは
                // `SelectorNaming` にだけ決めさせる**(一意性を見ずに id/label を採ると、同じ id を
                // 複数持つ画面で書いたセレクタが別要素に解決する)。indexed(位置依存)は
                // `Durability.caution` で必ず言う
                let parsed = FTSelector.parse(graded.selector)
                var healed = step
                healed.locator = parsed.primary
                healed.fallbacks = parsed.fallbacks.isEmpty ? nil : parsed.fallbacks
                healed.note = (step.note.map { $0 + " / " } ?? "")
                    + "self-healed: matched by locator fingerprint (type=\(found.type),"
                    + " label=\(found.label ?? "nil"))" + graded.durability.caution
                // スコープ付きをスコープ無しへ書き換えて書き戻さない(`HealWriteBackScope`)。操作は続ける
                if HealWriteBackScope.preservesScope(original: step.locator, healed: parsed.primary) {
                    healedStep = healed
                    healedByFingerprint = true
                    status = .healed(parsed.primary)
                } else {
                    // 書き戻さない理由を注記に残す(無いと緑の run で「直した」とも「書けない」とも見えず、ドリフトが黙って残る)
                    note(.healUnwritable, into: &notes)
                }
            } else {
                // **操作は続けるが healedStep は立てない**(healUnwritable と同じ規律)。
                // 掴んだ要素は手元にあるので叩くこと自体は正しく、書き戻せないという理由だけで緑の run を赤にしない
                note(.healUnwritable, into: &notes)
            }
            driverFallback = Self.joinNotes(driverFallback, notes.joined(separator: " / "))
        } else if let lost = rescuedFrom {
            // 救済の送りで一覧を戻した後に、送りの元にした要素を見失った(行き過ぎて画面の外へ)。待っても戻らないので
            // waitSeconds: を案内しない(10周目の探索 ilocal F5)
            return StepOutcome(status: failed(.notFound,
                "did not touch \(step.locatorSummary): it resolved to \(TapTargetGeometry.describe(lost.element)), which was reported"
                + " outside its scroll container, so the list was scrolled to bring it back — but after scrolling it is no longer"
                + " on the screen (nothing was touched)."
                + (ghostTrace.isEmpty ? "" : " [rescue: " + ghostTrace.joined(separator: "; ") + "]")
                + FailureTextLayout.remedyLine("Scroll it into view first (for example with scroll:) or point at an element that is inside the list")))
        } else {
            let retry = try await resolveAfterClosingKeyboard(action, step: step, in: snapshot, phase: &phase)
            if case .reached(let reachedElement, let usedFallback, let reachedSnapshot, let reachedNote) = retry {
                element = reachedElement
                snapshot = reachedSnapshot
                keyboardClosedThisStep = true
                if let usedFallback { status = .passedViaFallback(usedFallback) }
                driverFallback = Self.joinNotes(driverFallback, reachedNote)
            } else {
                // 惜しい候補を添える。これが無いと直すために snapshot を取り直す往復が必要になる
                // (レポート側の全要素一覧は ScenarioReportWriter が別途出す)
                // 閉じる試みをした回は、その結果(閉じた・閉じられなかった)を事実で言い、閉じた後の木で候補を作る
                let hintSnapshot: SnapshotResponse
                var keyboardClause: String
                var keyboardKeptUp = false
                var closedNoteForClause: String?
                var closeChangedScreen = false
                switch retry {
                case .closedButNotFound(let closedNote, let after):
                    hintSnapshot = after
                    closedNoteForClause = closedNote
                    keyboardClause = Self.keyboardClosedNotFoundClause(closedNote)
                case .closedChangedScreen(let closedNote, let gone, let touchedScreen, let after):
                    // 閉じた後に画面の要素が消えた(閉じるタップがダイアログのバリア等に当たった・焦点が外れてアプリが閉じた疑い)= 対象は撃っていない。
                    // この節が理由そのもの = 下で scope の案内に差し替えない(容器ごと閉じた回に「scope を外せ」と言うと裏を押させる)
                    hintSnapshot = after
                    closeChangedScreen = true
                    keyboardClause = Self.keyboardCloseChangedScreenClause(note: closedNote, gone: gone, touchedScreen: touchedScreen)
                case .notClosed(let tried) where KeyboardGeometry.targetWasInTreeBeforeKeyboard(step, lastKeyboardFreeSnapshot):
                    // **向き(上か下か)を言わない**: キーボードを避けて画面がずれる・縮むと、要素はキーボードの上へ押し出されても
                    // (SwiftUI の上端の戻るボタン・CMP の反転チャットの上端の行)下に隠れても木から消える。前は「下に居た要素が
                    // 消えた」と決めつけ、キーボードが出たままでは確かめていない「待て」も添えていた(下の waitHint を外す)。
                    // **キーボードのせいにするのは、対象がキーボードの出る前の木に居たときだけ**(最初から無い対象には従っても直らない)
                    hintSnapshot = snapshot
                    keyboardKeptUp = true
                    keyboardClause = Self.keyboardNotClosedClause(tried, suggestScroll: step.direction == nil && StepActionTraits.acceptsScrollArgument(step.action)
                        && snapshot.elements.contains { $0.scrollable == true })
                case .notClosed(let tried):
                    // 閉じられなかった事実だけ言う(キーボードの出る前の木が無い・そこにも居なかった = 帰属は言わない)。
                    // default の「閉じてから撃ち直せ」(keyboardResizedHint)は閉じる試みが失敗した事実と矛盾する
                    hintSnapshot = snapshot
                    keyboardClause = " (the soft keyboard is up; closing it without side effects failed: \(tried))"
                default:
                    hintSnapshot = snapshot
                    keyboardClause = ModalCoverGeometry.hasModalScope(snapshot) || !KeyboardGeometry.mayExplainMissing(step, snapshot, keyboardFree: lastKeyboardFreeSnapshot)
                        ? "" : Self.keyboardResizedHint(snapshot)
                }
                let hint = LocatorResolver.candidateHint(for: step, in: hintSnapshot)
                // 理由は1つだけ言う。順は「前面を離れた → スコープの容器に中身が無い → モーダル → 自分のダイアログ → 窓の覆い →
                // 待ち・送り」。**容器に中身が無いのはモーダルの有無に関わらない事実**で、モーダルの案内(閉じろ・送れ)に従っても
                // 直らない(57周目 im4・imax・alocal: シートの中で葉を容器にした tap が「閉じろ」だけを言った)。前面を離れたときの木は
                // 別のアプリの木なので、容器の判定より先に言う。
                // モーダルの中にも送れる一覧があれば、対象はモーダルの「裏」でなく「中」の送りの先かもしれない = 送りの案内も添える
                // (待ちの案内は添えない。E2EX-iOS のボトムシートの行で「閉じろ」だけを言っていた = 56周目 iultra F1)
                let scopeHint = closeChangedScreen ? "" : Self.scopeReasonHint(step, hintSnapshot.elements, isAndroid: isAndroid, framework: uiFramework)
                // スコープの容器が無いと分かっているときは、閉じた後の節が「対象が画面に無い」と言わない(対象は木に居る = 自己矛盾)
                if let closedNote = closedNoteForClause, !scopeHint.isEmpty {
                    keyboardClause = " (the soft keyboard was up: \(closedNote))"
                }
                let inFront = await xcuitestTreeInFrontOfEmptyTree(hintSnapshot)
                var reasonHint = await lockOrLeftForegroundHint(hintSnapshot)
                    ?? closedWithInterruptionHint()
                    ?? (scopeHint.isEmpty ? nil : scopeHint)
                    ?? (Self.scopeIsTheModalHint(step, hintSnapshot) ?? Self.modalScopeHint(hintSnapshot, step: step, systemUIWaited: noteCodesThisStep.contains(.waitedForSystemUI),
                                                                                      inFront: inFront)
                        .map { Self.modalHintWithFrontWindow($0, hintSnapshot, step: step) })
                        .map { $0 + Self.scrollOffHint(step, in: hintSnapshot) }
                    ?? ownDialogHint()
                    ?? (isAndroid ? nil : Self.inAppAlertHint(hintSnapshot))
                if reasonHint == nil { reasonHint = await ownDialogHintOffPool(treeOwner: hintSnapshot.sessionBundleID) }  // MCP の構成。Android は上の連鎖のこの後ろが nil = 順は同じ
                // SpringBoard の読み・申告の無い Android の Flutter のダイアログは他の案内が無いときだけ聞く(失敗の文に載る案内は1つ)
                if reasonHint == nil { reasonHint = await springBoardSheetHint(hintSnapshot) }
                if reasonHint == nil, scopeHint.isEmpty { reasonHint = await flutterDialogHint(hintSnapshot, step: step) }
                return StepOutcome(status: failed(
                    .notFound,
                    FailureTextLayout.composed(
                        "cannot resolve the locator: \(step.locatorSummary)" + (hint.map { ". \($0)" } ?? ""),
                        placeholderWaitStoppedAfter.map {
                            String(format: " (the wait stopped after %.1f s instead of running to waitSeconds: the screen had stopped"
                                + " changing and an empty input field was showing this text as its placeholder)", $0)
                        } ?? "",
                        Self.truncationHint(hintSnapshot),
                        keyboardClause,
                        Self.webViewPathHint(hintSnapshot, precedingTapWasWeb: tapTargetBeforeThisStep?.web == true),
                        unresolvedActionTapHint(hintSnapshot.elements),
                        (reasonHint ?? Self.frontWindowCoverHint(hintSnapshot)
                            ?? SystemUIOverEmptyTree.emptyTreeClause(inApp: hintSnapshot, xcuitest: inFront) ?? Self.emptyTreeActionHint(hintSnapshot)
                            ?? (keyboardKeptUp ? "" : Self.waitHintAfterSearch(step, settleCutOff: noteCodesThisStep.contains(.settleCapped),
                                                     hasScrollContainer: SnapshotContent.hasScrollContainer(hintSnapshot),
                                                     suggestScroll: Self.scrollOffHint(step, in: hintSnapshot).isEmpty,
                                                     treeUnderreports: TreeCoverage.underreports(hintSnapshot)))
                                + Self.scrollOffHint(step, in: hintSnapshot)))))
            }
        }
        resolvedElementThisStep = element
        // セレクタが2件以上に一致していたら数を控える(1件目を撃った。ft_batch が行に添える)。
        // 序数・相対の指定は利用者が1つを選んでいるので数えない(candidates はそれらを見ない)
        if let locator = step.locator, locator.index == nil, locator.relative?.isEmpty ?? true,
           let candidates = LocatorResolver.candidates(locator, elements: snapshot.elements, screen: snapshot.screen)?
               .filter({ !AmbiguousMatch.isFieldAndItsName($0, element, in: snapshot.elements) }), candidates.count > 1 {
            // **撃った要素と同じ鎖(祖先・子孫)の一致は1件に数える**: 行とその中のラベルはどちらを撃っても同じ
            // (実機 Pixel 4a・SE3: tap 'メディア 12' / '行 40' に毎回「2件に一致」と出ていた)。鎖に操作できる要素が
            // 2つ以上あるとき(画面規模の面と中の小さなボタン)は別の動作になりうるので従来どおり数える
            let chain = TapTargetGeometry.lineage(of: element, in: snapshot.elements)
            let inChain = candidates.filter { chain.contains($0.ref) }
            let collapses = inChain.filter { TapTargetGeometry.interactiveTypes.contains($0.type) }.count <= 1
            let count = collapses ? candidates.count - inChain.count + 1 : candidates.count
            if count > 1 { ambiguousMatchCountThisStep = count }
            // 先頭の候補が手前の要素に覆われ、覆われていない候補が別にあれば、そちらを撃つ(判定は `OcclusionGeometry` の1か所)。
            // **救済の送りの後は替えない**: 撃つ相手は送りの元にした要素で決まっている(替えると一覧を戻した後の別の行を押した。
            // 10周目の探索の回し直し・E2E-RN の `tap("行 *")` で 24 回中 3 回 row_04)。覆われていれば下の coveredTouchPlan が扱う
            // 替える・断るは手前の判定に頼るので、塗り順のある木だけ(`PaintOrder.isReal`)
            let paintOrderKnown = paintOrderIsReal(snapshot.elements)
            if TouchAction.interactsByTouch(action), count > 1, rescuedFrom == nil, paintOrderKnown,
               let uncovered = OcclusionGeometry.uncoveredAlternative(
                   to: element, among: candidates, in: snapshot.elements, screen: snapshot.screen) {
                element = uncovered
                resolvedElementThisStep = element
                driverFallback = Self.joinNotes(driverFallback, Self.uncoveredAlternativeNote(element))
            } else if TouchAction.interactsByTouch(action), count > 1, paintOrderKnown,
                      let over = OcclusionGeometry.coveringWhenEveryMatchIsCovered(
                          chosen: element, among: candidates, in: snapshot.elements, screen: snapshot.screen) {
                // どの一致も覆われていて押せる候補が無い: 撃たない(撃つと覆っている物を押す)。種別は付けない(言える仕分けが無い)
                return StepOutcome(status: .failed(Self.allMatchesCoveredMessage(step, count: count, over: over)))
            }
        }

        // **容器の縁にまたがった要素はそのまま撃たない**。見えている部分を撃っても、
        // Compose は focus 時に bringIntoView で内容を動かすため、離すまでに隣の行が指の下へ来る
        // (Emulator で約 50%・実測 135〜179px ずれて隣の行が反応した)。**容器の中へ寄せてから撃つ**。
        //
        // 撤回した「またぎも掴み直しの対象へ広げる」との違いは**送り方**:
        // あちらは全画面スワイプで行き過ぎて自傷した(S0110 が 2/10 → 5/10)。ここは
        // `straddleJump`(またぎ解消に必要な最小量。40% 位置への寄せは観測対象まで流す —
        // 定義部の実害参照)+ `slowDrag`(フリングを出さない)なので
        // 行き過ぎない。**1回だけ**(収束しなければ見えている部分を撃つ)
        // **fallback へ切り替えたステップでは寄せない**: 寄せは primary(`driver`)の木を撮り直して
        // ref を引くので、fallback の木から解決した要素に primary の名前空間を混ぜる
        if !switchedToFallbackDriver, TouchAction.interactsByTouch(action), step.containerInference ?? true,
           let (container, jump) = TapTargetGeometry.straddlingContainerEdge(element, in: snapshot.elements),
           let dragArea = KeyboardGeometry.visibleDragArea(container, in: snapshot),
           await slowDrag(jump: jump, container: dragArea, screen: snapshot.screen, avoidingPressablesIn: snapshot.elements, phase: &phase) {
            recordContainerNudge(step: step, container: container, finger: jump > 0 ? .up : .down, jump: jump, treeBefore: snapshot.elements); _ = try await settledSignature(phase: &phase)
            let refreshed = try await freshSnapshot(.afterOwnMove)
            // **寄せの後に引けなければ撃たない**: 寄せの払いが押下になって画面が変わることがある(RN の iOS の横向き: 行の上で始めた
            // XCUITest のドラッグがその行を押して遷移した)。寄せる前の ref は前の木の番号で、撃つと今の木の別の要素
            // (タブバーのホーム)を押して ok になった
            guard let (moved, _) = SameTargetResolution.resolve(step: step, original: element,
                                                                originalElements: snapshot.elements, in: refreshed) else {
                return StepOutcome(status: failed(.notFound, Self.nudgeLostMessage(step)
                    + (await leftForegroundSuffix(snapshot.sessionBundleID))))
            }
            let heightBeforeNudge = element.frame.height
            snapshot = refreshed
            element = moved
            resolvedElementThisStep = element
            // **収束を確かめてから「fully inside」と言う**(実機 Pixel 4a の WebView: 寄せは 131px しか動かず、
            // 行はまだ枠の上端をまたいでいたのに「fully inside」と出た)。1回で収まらなければ見えている部分を撃つ。
            // **包含を直接見る**(straddlingContainerEdge の nil は「収まった」だけでなく、行き過ぎて外へ出た・容器が引けない・
            // 容器より高い、も含む)
            let fullyInside = ContainerGeometry.clippingContainer(
                of: moved, in: refreshed.elements, inferring: true
            ).map { TapTargetGeometry.contains($0, moved.frame) } ?? false
            // 寄せたのに枠の高さが縮んだ = 重なる別の面(タブ列等)で切られた木の枠。包含を満たしても
            // 全体は見えていない(実測 SE3 CMP: 高さ 48 → 27・中心は当たり判定の外)
                && moved.frame.height >= heightBeforeNudge - Self.nudgeHeightShrinkTolerance
            straddleNote = fullyInside
                ? "nudged the element fully inside its container before touching it"
                : "nudged the element toward the inside of its container, but it is not fully inside"
                    + " — touched it where it is"
        }

        // **キーボードで枠が細い帯に潰れた対象は、閉じてから引き直して撃つ**(実機 CMP: 高さ 2 に潰れた送信・クリアを撃つと焦点の欄へ当たり
        // 「ok」のまま押されなかった)。閉じるのは副作用の無い手段だけ(`closeKeyboardWithoutSideEffects`)。閉じられなければ従来どおり撃つ
        let onlyDismissesKeyboard = action == "tap" && !switchedToFallbackDriver
            && PreFireGuard.tapOnlyDismissesKeyboard(element, in: snapshot, framework: uiFramework)
        var keyboardCloseOutcome: KeyboardClose?
        if action == "tap", !switchedToFallbackDriver,
           PreFireGuard.keyboardCover(
               of: element, in: snapshot,
               keyboard: KeyboardOcclusion.resolve(reported: snapshot.keyboardFrame, in: snapshot.elements,
                                                   screen: snapshot.screen)) != nil || onlyDismissesKeyboard {
            keyboardCloseOutcome = try await closeKeyboardWithoutSideEffects(step: step, phase: &phase)
        }
        // 閉じられないまま撃つ形を黙って ok にしない(PreTouch 側と同じ注記)
        if onlyDismissesKeyboard, case .notClosed(let why)? = keyboardCloseOutcome {
            driverFallback = Self.joinNotes(driverFallback, Self.keyboardStayedUpNote(why))
        }
        if case .closed(let closedNote, _, _)? = keyboardCloseOutcome {
            let start = ContinuousClock().now
            let after = try await freshSnapshot(.afterOwnMove)
            phase.snapshotMs += DurationConversion.milliseconds(ContinuousClock().now - start)
            // 引けなければ撃たない(閉じる前の要素は前の木の ref と枠 = 撃つと別の物に当たる。寄せの後と同じ)
            guard let (reached, _) = SameTargetResolution.resolve(step: step, original: element,
                                                                  originalElements: snapshot.elements, in: after) else {
                return StepOutcome(status: failed(.notFound, Self.keyboardClosedLostMessage(step, closedNote: closedNote)
                    + (await leftForegroundSuffix(snapshot.sessionBundleID))))
            }
            snapshot = after
            element = reached
            resolvedElementThisStep = element
            keyboardClosedThisStep = true
            driverFallback = Self.joinNotes(driverFallback,
                closedNote + " — the target was collapsed, covered by a bar raised above the keyboard, or inside a scroll view that only dismisses the keyboard on the first tap, while it was up")
        }

        // **無効な対象は操作可能になるまで待ってから撃つ**(ユーザー決定。出た直後の画面は要素が木に居てもまだ触れない = 受け手の
        // ログインフォーム。空振りは後段のアサーションまで分からない)。**待ち切れなくても撃つ**(無効な要素をわざと叩く書き方は正当。注記は出る)
        var enabledWaitNote: String?
        // 待ち切れずに撃つ回の待った時間(説明は「効かない」と断言しない = `disabledAfterWaitAdvisory`)
        var enabledWaitTimedOutMs: Int?
        // fallback へ切り替えたステップでは待たない(待ちは primary の木を読み直す = ref の名前空間が混ざる)。
        // 対象は指で触る操作すべて(撃つ段で XCUITest へ回る viaXCUITest は switchedToFallbackDriver と別物)
        if TouchAction.interactsByTouch(action), !switchedToFallbackDriver, !RowStatePart.isUsable(element, in: snapshot.elements) {
            let waited = try await awaitEnabledBeforeTap(step: step, element: &element, snapshot: &snapshot, phase: &phase)
            (enabledWaitNote, enabledWaitTimedOutMs) = (waited.note, waited.timedOutMs)
            // tap は自分の分岐で注記を載せる。他の操作はここで
            if action != "tap" { driverFallback = Self.joinNotes(driverFallback, waited.note) }
            if let ms = waited.lostMs {  // 最後の読みで引けなかった = 待つ前の ref は古い木のもの。撃たない
                return StepOutcome(status: failed(.notFound, "element not found: \(step.locatorSummary) — it was disabled, and after waiting \(ms)ms for it to become enabled it was no longer on the screen, so it was not tapped"))
            }
            toolWaitedForTarget = toolWaitedForTarget || waited.replaced
        }
        // 閉じ始めた全面の層(メニュー・ダイアログの背景)が消えるのを短く待つ。待った後の木・対象で続ける(撃つ前の ref は読み直しで無効)
        if ["tap", "holdStart", "doubleTap", "swipeElementToElement"].contains(action), !switchedToFallbackDriver,
           let waited = try await awaitClosingFullScreenLayer(element, in: snapshot, step: step, phase: &phase) {
            guard let again = waited.element else {
                return StepOutcome(status: failed(.notFound, "element not found: \(step.locatorSummary) — \(waited.note)"))
            }
            (element, snapshot) = (again, waited.snapshot)
            resolvedElementThisStep = element
            driverFallback = Self.joinNotes(driverFallback, waited.note)
            toolWaitedForTarget = true
        }
        if isAndroid, action == "type" || action == "clearInput", !switchedToFallbackDriver,
           let waited = try await awaitOverlayWindowGone(element, in: snapshot, step: step, phase: &phase) {
            (element, snapshot) = (waited.element, waited.snapshot)
            resolvedElementThisStep = element
            driverFallback = Self.joinNotes(driverFallback, waited.note)
            toolWaitedForTarget = true
        }
        // 待ちの間に出たシステムアラートの裏へ撃たない(recheckSystemUIAfterToolWait の doc)
        if toolWaitedForTarget, TouchAction.interactsByTouch(action), !switchedToFallbackDriver,
           let stop = try await recheckSystemUIAfterToolWait(step: step, element: &element, snapshot: &snapshot, phase: &phase) { return stop }

        // **要素を指で触る操作(長押し・doubleTap・要素から要素へのドラッグ・holdStart)の撃つ前の入口**。
        // 押すだけの tap は下の自前の経路で同じ部品を通る(判定の置き場は PreFireGuard / reachBeforeTouch)
        let entrance = PreTouchEntrance.entrancePlan(action: action, step: step, element: element, screen: snapshot.screen)
        if entrance != .skip {
            switch try await reachBeforeTouch(
                element, in: snapshot, step: step, action: action,
                snapshotSource: switchedToFallbackDriver ? .driver(actingDriver) : .primary,
                liftsTarget: entrance == .full, keyboardClosedEarlier: keyboardClosedThisStep, phase: &phase) {
            case .refused(let message, let kind):
                return StepOutcome(status: kind.map { failed($0, message) } ?? .failed(message))
            case .proceed(let reached, let after, let note):
                element = reached
                snapshot = after
                resolvedElementThisStep = element
                driverFallback = Self.joinNotes(driverFallback, note)
            }
        }

        if let refusal = Self.offscreenCentreRefusal(action: action, step: step, element: element,
                                                     screen: snapshot.screen, isAndroid: isAndroid)
            ?? Self.originPinnedRefusal(action: action, step: step, element: element, screen: snapshot.screen) {
            return StepOutcome(status: .failed(refusal))
        }

        switch action {
        case "select":
            // 掴むだけでデバイス操作はしない。可視性で採る一致の決め方は `chooseSelectTarget`(StepExecutor+VisibilitySelection.swift)
            switch try await chooseSelectTarget(step: step, element: element, snapshot: snapshot,
                                                    treeSource: selectTreeSource ?? .init(ofMainDriver: snapshot), phase: &phase) {
            case .use(let chosen, let chosenSnapshot):
                (element, snapshot) = (chosen, chosenSnapshot)
                resolvedElementThisStep = chosen
            case .empty(let outcome):
                return outcome
            }
        case "tap":
            var locals = ActionCaseLocals(start: start, snapshot: snapshot, element: element, driverFallback: driverFallback, keyboardClosedThisStep: keyboardClosedThisStep)
            let outcome = try await executeTapCase(&locals, step: step, action: action, clock: clock,
                actingDriver: actingDriver, switchedToFallbackDriver: switchedToFallbackDriver, status: status,
                healedStep: healedStep, healedByFingerprint: healedByFingerprint,
                enabledWaitNote: enabledWaitNote, enabledWaitTimedOutMs: enabledWaitTimedOutMs, phase: &phase)
            (start, snapshot, element, driverFallback, keyboardClosedThisStep) = (locals.start, locals.snapshot, locals.element, locals.driverFallback, locals.keyboardClosedThisStep)
            if let outcome { return outcome }
        case "waitForSettle":
            // 範囲 = 解決した要素の frame(解決できなかった失敗は上で確定済み)。待つだけで何も送らない
            let waited = try await executeWaitForSettle(step: step, target: element,
                                                        startedAt: actionStart, phase: &phase)
            driverFallback = Self.joinNotes(driverFallback, waited.note)
            guard case .passed = waited.status else {
                return StepOutcome(status: waited.status, driverFallback: driverFallback)
            }
        case "holdStart":
            // 二重 hold は禁止: ブリッジは指を1本下ろすだけで、前の hold がまだ下がっている間は
            // 離し時刻を上書きすると先に下ろした指がいつ離れるか分からなくなる
            if let liftsAt = holdLiftsAt, liftsAt > clock.now {
                return StepOutcome(status: .failed(
                    "hold cannot be nested — a previous hold has not been released yet"
                        + " (let its block finish before starting another hold)"))
            }
            let held = try await executeHoldStart(element: element, snapshot: snapshot,
                                                  step: step, phase: &phase)
            if let refusal = held.refusal { return StepOutcome(status: failed(.notFound, refusal)) }
            element = held.element
            snapshot = held.snapshot
            resolvedElementThisStep = element
            driverFallback = Self.joinNotes(driverFallback, held.driverFallback)
        case "type":
            var locals = ActionCaseLocals(start: start, snapshot: snapshot, element: element, driverFallback: driverFallback, keyboardClosedThisStep: keyboardClosedThisStep)
            let outcome = try await executeTypeCase(&locals, step: step, action: action, clock: clock,
                actingDriver: actingDriver, switchedToFallbackDriver: switchedToFallbackDriver, status: status,
                healedStep: healedStep, healedByFingerprint: healedByFingerprint,
                enabledWaitNote: enabledWaitNote, enabledWaitTimedOutMs: enabledWaitTimedOutMs, phase: &phase)
            (start, snapshot, element, driverFallback, keyboardClosedThisStep) = (locals.start, locals.snapshot, locals.element, locals.driverFallback, locals.keyboardClosedThisStep)
            if let outcome { return outcome }
        case "clearInput":
            if let refusal = await fieldPreflightRefusal(element, in: snapshot, step: step, action: "clearInput") {
                return StepOutcome(status: .failed(refusal))
            }
            // type と同じく、キーボードの下の欄は先に容器を送ってから撃つ(送ってなお下なら下の reachPastKeyboard が閉じる。inapp F8)
            if let lifted = try await liftCoveredTarget(
                element, in: snapshot, step: step, verb: "clearing",
                snapshotSource: switchedToFallbackDriver ? .driver(actingDriver) : .primary, phase: &phase) {
                guard let liftedElement = lifted.element else {
                    return StepOutcome(status: failed(.notFound, Self.coverLiftLostMessage(step, verb: "clearing", after: lifted.snapshot)
                        + (await leftForegroundSuffix(snapshot.sessionBundleID))))
                }
                element = liftedElement
                snapshot = lifted.snapshot
                driverFallback = Self.joinNotes(driverFallback, lifted.note)
            }
            var relitAfterClose = false
            switch try await reachPastKeyboard(
                element, in: snapshot, step: step, action: "clearInput", allowsVisiblePart: false, focusesVisiblePart: true, priorTap: tapTargetBeforeThisStep,
                retapsFocusedField: actingDriver.retapsFocusedFieldWithoutPriorTap,
                snapshotSource: switchedToFallbackDriver ? .driver(actingDriver) : .primary, phase: &phase) {
            case nil: break
            case .refused(let message)?: return StepOutcome(status: .failed(message))
            case .visiblePart?: preconditionFailure("allowsVisiblePart is false for this action")
            case .focusedVisiblePart(let focused, let after, let note)?:
                element = focused
                snapshot = after
                driverFallback = Self.joinNotes(driverFallback, note)
            case .reached(let reached, let after, let note)?:
                element = reached
                snapshot = after
                driverFallback = Self.joinNotes(driverFallback, note)
                keyboardClosedThisStep = true
                relitAfterClose = true
            }
            if keyboardClosedThisStep {
                switch try await settleCoverAfterKeyboardClose(
                    element, in: snapshot, step: step, verb: "clearing", relift: relitAfterClose, allowsVisiblePart: false,
                    snapshotSource: switchedToFallbackDriver ? .driver(actingDriver) : .primary, phase: &phase) {
                case .refused(let message, let kind):
                    return StepOutcome(status: kind.map { failed($0, message) } ?? .failed(message))
                case .settled(let settledElement, let settledSnapshot, let note):
                    element = settledElement
                    snapshot = settledSnapshot
                    driverFallback = Self.joinNotes(driverFallback, note)
                }
            }
            lastFieldTouchTarget = element
            tapTreeForRescue = snapshot.elements
            if let td = typeDriver, preferTypeDriver,
               try await clearViaTypeDriver(td, step: step, keyboardWitness: snapshot.keyboardFrame, phase: &phase) {
                return StepOutcome(status: .passed, healedStep: healedStep,
                                   healedByFingerprint: healedByFingerprint, driverFallback: driverFallback)
            }
            switch try await performClearInput(element: element, step: step,
                                               actingDriver: actingDriver, in: snapshot.elements,
                                               keyboardWitness: snapshot.keyboardFrame, phase: &phase) {
            case .cleared(let fallback, _):
                driverFallback = Self.joinNotes(driverFallback, fallback)
            case .failed(let message), .unemptied(let message):
                return StepOutcome(status: .failed(message))
            }
        case "pinchOut", "pinchIn", "doubleTap", "swipeBy", "gesture":
            // 対象を指定した版。要素の frame(Android のピンチ中心・swipeBy の基準領域)と
            // identifier(XCUITest のピンチ対象)の両方を渡す(理由は BridgeOperations.PinchRequest)
            // **doubleTap も指で触る操作**なので、tap と同じ注記を載せる
            // (MCP の ft_double_tap も同じ内容を出す。片方だけ黙ると判断が食い違う)。
            // pinch / swipeBy は「要素を掴んで動かす」形で、無効でも意味があるので対象外
            // pinch / gesture は中心がキーボードの下ならそう言う(注記のみ。swipeBy は容器の枠がキーボードの下まで伸びるのが通常で、
            // 中心が下でも払いは画面の中で切られるので言わない = 毎回の注記にしない)
            let touched = action == "doubleTap" ? nestedSwitchToTouch(element, in: snapshot) ?? element : element
            let doubleTapAdvisory = action == "doubleTap" ? await doubleTapAdvisoryResult(touched, in: snapshot) : nil
            if doubleTapAdvisory?.namingSuppressed == true { noteCodesThisStep.insert(.occluderNamingSuppressed) }
            let gestureAdvisory = action == "doubleTap"
                ? Self.joinNotes(doubleTapAdvisory?.text, duplicateRegionAdvisory(element, in: snapshot))
                : (["pinchOut", "pinchIn", "gesture"].contains(action)
                    ? KeyboardOcclusion.resolve(reported: snapshot.keyboardFrame, in: snapshot.elements,
                                                screen: snapshot.screen)
                        .advisory(for: element, operation: StepAction.touchNoun(for: action))
                    : nil)
            let pinchTapNote = isAndroid && ["pinchOut", "pinchIn"].contains(action)
                && PinchGesture.mayRegisterAsTapOnAndroid(element)
                ? PinchGesture.androidTapRiskNote(element) : nil
            // doubleTap は指で触る操作: 操作可能な帯に中心を覆われたままなら見えている部分を叩く(薄ければ撃たない)。
            // pinch / swipeBy / gesture は対象の枠そのものが入力なので対象外
            var gestureTarget = element.frame
            var coverPartNote: String?
            if action == "doubleTap" {
                // tap と同じく撃った要素の記録を残す(覆いの疑いの控え `noteCoverSuspect` は記録が無いと捨てられ、
                // 後続の赤が覆いを名指せなかった)。入口は doubleTap の記録を消す = ここで作り直す
                await recordInteraction(step: step, element: element, in: snapshot)
                if touched.ref != element.ref {
                    gestureTarget = touched.frame
                    driverFallback = Self.joinNotes(driverFallback, NestedSwitch.touchedNote(element))
                }
                switch await coveredTouchPlan(touched, in: snapshot, step: step) {
                case .none: break
                case .refuse(let message): return StepOutcome(status: failedWithoutKind(message))
                case .part(let rect, let note):
                    gestureTarget = rect
                    coverPartNote = note
                }
            }
            let outcome = try await DoubleTapTargetScope.$ref.withValue(action == "doubleTap" ? touched.ref : nil) {
                try await performGesture(action, step: step, target: gestureTarget, identifier: element.identifier,
                                         viewport: snapshot.screen, safeAreaTop: snapshot.safeAreaTop, phase: &phase)
            }
            guard case .passed = outcome.status else { return outcome }
            driverFallback = Self.joinNotes(driverFallback, gestureAdvisory, pinchTapNote, coverPartNote,
                                            outcome.driverFallback)
        case "setPickerValue":
            let wanted = step.text ?? ""
            if TextNormalization.isBlank(wanted) {
                return StepOutcome(status: .failed("setPickerValue needs a non-empty value to set"))
            }
            // 前の手が落ち着き確認を省いた(`nextStepSetsPicker`)。輪の並びが前の手の撃つ前と違えば、止まり切る前の木かもしれない =
            // 落ち着いてから解決し直す(この手はまだ輪を回していない。型・本数の断りもこの後 = 落ち着く前の木で誤って断らない)。
            // 同じなら、この木の輪はその後に値が動いただけ
            if let deferred = pickerDeferredTree {
                pickerDeferredTree = nil
                if !PickerValueMatch.sameWheelFrames(deferred, snapshot.elements) {
                    _ = try await settledSignature(phase: &phase)
                    return try await executeAction(action, step: step, fingerprint: fingerprint, phase: &phase)
                }
            }
            // 対象は pickerWheel(iOS)/ NumberPicker(Android)1本。型違い・複数本は撃たずに断る(別のホイールを回さない)
            guard element.type == "pickerWheel" else {
                return StepOutcome(status: .failed(Self.setPickerValueNotAWheelMessage(
                    element: element, treeHasPickerWheel: snapshot.elements.contains { $0.type == "pickerWheel" })))
            }
            if let locator = step.locator, let count = PickerValueMatch.ambiguousWheelCount(locator, in: snapshot.elements) {
                return StepOutcome(status: .failed(
                    "setPickerValue: the selector matches \(count) picker wheels,"
                        + " so which one to turn is ambiguous and nothing was sent. Narrow the selector to one wheel"))
            }
            var picked: PickerValueOutcome?
            do {
                let viaXCUITest = try await gestureWithFallback(phase: &phase) {
                    picked = try await $0.setPickerValue(ref: element.ref, frame: element.frame, identifier: element.identifier,
                                                         currentValue: element.value, value: wanted)
                }
                if viaXCUITest { driverFallback = Self.joinNotes(driverFallback, "fell back to XCUITest") }
            } catch DriverError.badResponse(let status, let body) where status == 422 {
                return StepOutcome(status: .failed("setPickerValue \"\(wanted)\" failed: \(body)"))
            }
            if let picked, !PickerValueMatch.matches(current: picked.value, wanted: wanted) {  // 一致の確認文は ⚠️ の注記に載せない
                driverFallback = Self.joinNotes(driverFallback, "picker now reads \"\(picked.value)\"")
            }
            // **Android で段を送った回は整定を省いても1回読む**(1段ずつ送るので隣の輪を繰りうる。読まないとツールがずらした値のまま緑になる)
            var skipSettle = skippingSettle(step)
            // ft_batch で次の手もピッカー(iOS): 落ち着き確認は次の手へ任せる(次の手が解決で読む。輪の並びの確かめは次の手の冒頭)
            if !skipSettle, !isAndroid, nextStepSetsPicker {
                skipSettle = true
                pickerDeferredTree = snapshot.elements
                let base = pickerRunBaseline?.tree ?? snapshot.elements
                pickerRunBaseline = (base, (pickerRunBaseline?.set ?? [])
                    + [(PickerValueMatch.frameInBase(element.frame, base: base, tree: snapshot.elements), wanted)])
            }
            if !skipSettle || (isAndroid && (picked?.steps ?? 0) > 0) {
                let settled = try await settledSignature(phase: &phase)
                if !settled.settled {
                    var settleNotes: [String] = []
                    note(.settleCapped, into: &settleNotes)
                    driverFallback = Self.joinNotes(driverFallback, settleNotes.joined(separator: " / "))
                }
                // 整定が読んだ木と撃つ前の木で、他の輪が動いたかを見る(読み足さない)。Android は1段ずつ送るので途中で隣の輪を
                // 繰ることがあり、1行だけ動いた輪は戻す(`PickerCarryRepair`)。iOS は値を直接置くので戻さず、動いていれば言うだけ。
                // 送っていない回(0 段)は見ない(アプリ自身の変化を戻しに行かない)
                var shifted = (picked?.steps ?? 0) > 0
                    ? PickerValueMatch.siblingWheelChanges(before: snapshot.elements, after: settled.snapshot.elements,
                                                           target: element.frame)
                    : []
                if isAndroid, !shifted.isEmpty {
                    let report = try await PickerCarryRepair.run(
                        before: snapshot.elements, after: settled.snapshot.elements, target: element.frame,
                        read: { try await settledSignature(phase: &phase).snapshot.elements },
                        set: { wheel, value in
                            _ = try await driver.setPickerValue(ref: wheel.ref, frame: wheel.frame, identifier: wheel.identifier,
                                                                currentValue: wheel.value, value: value)
                        })
                    driverFallback = Self.joinNotes(driverFallback, Self.pickerCarryNote(report.restored, report.remaining))
                    shifted = []
                    // ツールが動かした輪を戻し切れなかった = 画面がツールのずらした値のまま(緑にしない)
                    if !report.unrestored.isEmpty {
                        return StepOutcome(status: .failed("setPickerValue \"\(wanted)\": turning it moved another picker wheel,"
                            + " and setting it back did not hold: "
                            + report.unrestored.map { "\"\($0.before)\" is now \"\($0.after)\"" }.joined(separator: ", ")),
                                           driverFallback: driverFallback)
                    }
                    // 戻した輪につられて合わせた輪が外れた = 頼まれた値になっていない(緑にしない)。読み直せないのも確かめられていない = 緑にしない
                    if !report.restored.isEmpty {
                        guard let now = report.targetValue else {
                            return StepOutcome(status: .failed("setPickerValue \"\(wanted)\": the wheel reached it, but after setting back"
                                + " the other wheel it moved, this wheel could not be read again, so whether it still reads"
                                + " \"\(wanted)\" is not known"), driverFallback: driverFallback)
                        }
                        if !PickerValueMatch.matches(current: now, wanted: wanted) {
                            return StepOutcome(status: .failed("setPickerValue \"\(wanted)\": the wheel reached it, but setting back"
                                + " the other wheel it moved changed it to \"\(now)\""), driverFallback: driverFallback)
                        }
                    }
                }
                driverFallback = Self.joinNotes(driverFallback, Self.pickerCarryNote([], shifted))
                // 落ち着き確認を省いて続いた手の間の変化: 連続の最初の手の前の木と比べて言う(合わせた輪は頼んだ値から。この手の輪と上で言った分は除く)
                if let run = pickerRunBaseline {
                    let inBase = { (frame: FTRect) in PickerValueMatch.frameInBase(frame, base: run.tree, tree: snapshot.elements) }
                    let runChanges = PickerValueMatch.runWheelChanges(base: run.tree, final: settled.snapshot.elements, set: run.set,
                                                                      excluding: inBase(element.frame))
                        .filter { change in !shifted.contains { inBase($0.frame) == change.frame } }
                    driverFallback = Self.joinNotes(driverFallback, Self.pickerRunChangeNote(runChanges))
                }
                pickerRunBaseline = nil
                carrySettledTreeToNextStep()   // 戻しの撃ちは読み(settledSignature)で終わる = 最後のやり取りは読み
            }
        case "setSliderValue":
            guard let wanted = step.text.flatMap(Double.init) else {
                return StepOutcome(status: .failed("setSliderValue needs a number to set"))
            }
            // 動かすスライダーを決める・撃つ前に断れるものは断る(StepExecutor+SliderTarget.swift)
            let target: ElementInfo
            switch sliderTargetOrRefusal(element: element, snapshot: snapshot, step: step, wanted: wanted) {
            case .success(let resolved): target = resolved
            case .failure(let refusal): return refusal.outcome
            }
            let wantedText = step.text ?? ""
            let current = SliderTarget.currentValue(target)
            var moved: SliderValueOutcome?
            var tappedAlong: (frame: FTRect, area: FTRect, identifier: String?)?
            do {
                // **ref はこの木(主のドライバ)の番号**。typeDriver(XCUITest)へ回ったときは渡さない(別の名前空間)。
                // WebView の中のつまみは DOM から読んだ物で、ブリッジの木に番号が無い(渡すと「古い ref」で断られる)→ 帯のタップで合わせる
                let viaXCUITest = try await gestureWithFallback(phase: &phase) { performer in
                    let ownTree = (performer as AnyObject) === (self.driver as AnyObject)
                    moved = try await performer.setSliderValue(ref: ownTree && target.web != true ? target.ref : nil, frame: target.frame,
                                                               area: element.frame,
                                                        identifier: target.identifier,
                                                        currentValue: current, value: wanted)
                }
                if viaXCUITest { driverFallback = Self.joinNotes(driverFallback, "fell back to XCUITest") }
            } catch DriverError.badResponse(let status, let body) where status == 422 {
                return StepOutcome(status: .failed("setSliderValue \(wantedText) failed: \(body)"))
            } catch where DriverError.isBridgeIncapable(error) {
                // どのブリッジもアクセシビリティ・XCTest の操作で動かせなかった = 帯の上のタップで合わせる(MCP と共有)
                var fellBack: String?
                do {
                    moved = try await SliderTapPosition.set(driver: driver, frame: target.frame, area: element.frame,
                                                            identifier: target.identifier ?? element.identifier,
                                                            current: current, wanted: wanted) { x, y in
                        if let note = try await self.tapPoint(x: x, y: y, via: self.driver) { fellBack = note }
                    }
                    driverFallback = Self.joinNotes(driverFallback, fellBack)
                    tappedAlong = (target.frame, element.frame, target.identifier ?? element.identifier)
                    driverFallback = Self.joinNotes(driverFallback, "set by tapping along the slider")
                } catch let failure as SliderValueLoop.Failure {
                    return StepOutcome(status: .failed("setSliderValue \(wantedText) failed: \(failure.description)"
                        + " (no bridge could adjust it through accessibility, so setting it by tapping along its track was tried)" + (SliderTarget.isValueLessSemanticsNode(target) ? Self.valueLessSemanticsSliderNote : "")))
                }
            }
            if let moved, !SliderValueMatch.matches(current: moved.value, wanted: wanted) {
                driverFallback = Self.joinNotes(driverFallback, "slider now reads \"\(moved.value)\"")
            }
            if !skippingSettle(step), try await settledSignature(phase: &phase).settled == false {
                var settleNotes: [String] = []
                note(.settleCapped, into: &settleNotes)
                driverFallback = Self.joinNotes(driverFallback, settleNotes.joined(separator: " / "))
            }
            // 帯のタップの直後の値は一瞬のこともある(タップの間に中身がスクロールすると後で戻る)。整定の後にもう一度読んで保たれていなければ赤
            if let tappedAlong, let moved {
                let settledTree = driver.supportsCacheBypass ? try await driver.snapshot(bypassingCache: true) : try await driver.snapshot()
                if let failure = SliderTapPosition.heldFailure(reported: moved, tappedFrame: tappedAlong.frame, area: tappedAlong.area,
                                                               identifier: tappedAlong.identifier, wanted: wanted,
                                                               settled: settledTree.elements) {
                    return StepOutcome(status: .failed("setSliderValue \(wantedText) failed: \(failure)"))
                }
            }
        case "swipeElementToElement":
            guard let endLocator = step.endLocator else {
                return StepOutcome(status: .failed("swipeElementToElement requires an end locator"))
            }
            var endStep = step
            endStep.locator = endLocator
            endStep.fallbacks = nil
            var endResolved = LocatorResolver.resolve(step: endStep, in: snapshot)
            // **終点も上限で間引かれているなら撮り直す**(始点(上の truncatedCount
            // ブロック)だけ救済される非対称を埋める)。**始点も同じ撮り直した木から取り直す** ——
            // 片方だけ別の読みの座標のままだと frame の世代が混ざる
            if endResolved == nil, snapshot.truncatedCount > 0 {
                elementLimitCeilingLatchedThisStep = true
                snapshot = try await retakenAtElementLimitCeiling(snapshot, bypassingCache: false, phase: &phase)
                endResolved = LocatorResolver.resolve(step: endStep, in: snapshot)
                if let (refreshedStart, _) = LocatorResolver.resolve(step: step, in: snapshot) {
                    element = refreshedStart
                    resolvedElementThisStep = element
                }
            }
            guard let (endElement, _) = endResolved else {
                let hint = LocatorResolver.candidateHint(for: endStep, in: snapshot)
                return StepOutcome(status: .failed(
                    FailureTextLayout.composed(
                        "cannot resolve the end locator: \(endStep.locatorSummary)" + (hint.map { ". \($0)" } ?? ""),
                        Self.scopeReasonHint(endStep, snapshot.elements, isAndroid: isAndroid, framework: uiFramework),
                        Self.truncationAndKeyboardHint(snapshot, step: endStep, keyboardFree: lastKeyboardFreeSnapshot))))
            }
            if let refusal = Self.offscreenCentreRefusal(action: action, step: step, element: endElement,
                                                         screen: snapshot.screen, isAndroid: isAndroid, role: "end target") {
                return StepOutcome(status: .failed(refusal))
            }
            // 終点がキーボードの下なら指はキーボードの上で離れる(始点は入口が閉じて撃つ)。撃つ点が決まっているので注記のみ
            driverFallback = Self.joinNotes(driverFallback,
                KeyboardOcclusion.resolve(reported: snapshot.keyboardFrame, in: snapshot.elements, screen: snapshot.screen)
                    .advisory(for: endElement, operation: "drag end"))
            let swipeDuration = step.duration ?? tunables.defaultSwipeDuration
            // 始点は指を下ろす点: 操作可能な帯に中心を覆われたままなら見えている部分から(薄ければ撃たない)
            var startFrame = element.frame
            switch await coveredTouchPlan(element, in: snapshot, step: step) {
            case .none: break
            case .refuse(let message): return StepOutcome(status: failedWithoutKind(message))
            case .part(let rect, let note):
                startFrame = rect
                driverFallback = Self.joinNotes(driverFallback, note)
            }
            let startY: Double
            if let band = await driver.backGestureEdgeWidths(), band.bottom > 0 {
                let cleared = ScrollGeometry.clearingBottomGestureBand(
                    y: startFrame.centerY, viewport: snapshot.screen, bottom: band.bottom)
                startY = cleared.y
                if cleared.moved { driverFallback = Self.joinNotes(driverFallback, Self.bottomBandNote) }
            } else {
                startY = startFrame.centerY
            }
            // 座標はブリッジ間で共通 = XCUITest へ回る回も決めた始点・終点のまま送る(要素を引き直さない)
            start = clock.now
            if switchedToFallbackDriver {
                try await actingDriver.drag(fromX: startFrame.centerX, fromY: startY,
                                            toX: endElement.frame.centerX, toY: endElement.frame.centerY,
                                            pressSeconds: FlowStep.defaultDragPressSeconds, durationSeconds: swipeDuration)
                gestureDeliveredThisStep = true
            } else {
                try await dragWithFallback(fromX: startFrame.centerX, fromY: startY,
                                           toX: endElement.frame.centerX, toY: endElement.frame.centerY,
                                           pressSeconds: FlowStep.defaultDragPressSeconds, durationSeconds: swipeDuration)
                if dragFallbackLatched { driverFallback = Self.joinNotes(driverFallback, "fell back to XCUITest") }
            }
            phase.actionMs += DurationConversion.milliseconds(clock.now - start)
            // 払いの尾(慣性)が止まるまで待つ。swipeBy と同じ整定(待たないと Android では次の tap が慣性を止めるだけで ok のまま押せない)
            let dragSettled = skippingSettle(step) ? true : try await settledSignature(phase: &phase).settled
            if !dragSettled {
                var settleNotes: [String] = []
                note(.settleCapped, into: &settleNotes)
                driverFallback = Self.joinNotes(driverFallback, settleNotes.joined(separator: " / "))
            }
        default:
            // **スキップにしない** —— 分岐の足し忘れが「操作しないまま緑」になる
            return StepOutcome(status: failedWithoutKind(Self.unknownStepMessage(kind: "action", name: action)))
        }
        return StepOutcome(status: status, healedStep: healedStep,
                           healedByFingerprint: healedByFingerprint,
                           driverFallback: Self.joinNotes(Self.joinNotes(driverFallback, ghostNote),
                                                          straddleNote))
    }

    /// 探索付きの「見つからない」の失敗文へ、木が画面を覆わない事実(`TreeCoverage.underreports`)を待ち・探索の案内より先に足す。
    /// 覆いを既に言っている形(モーダルの関所・払いで閉じた覆い・シートの後ろ・覆いの下の対象・キーボード)には足さない
    func leadingUnderreportedTree(_ message: String, result: ScrollSearchResult) -> String {
        guard !result.modalStopped, !result.swipeClosedCover, !result.stoppedBehindSheet, !scrollSearchTargetStayedCovered,
              let tree = lastTreeThisStep, TreeCoverage.underreports(tree) else { return message }
        return UnderreportedTreeAdvice.leading(Self.underreportedTreeFact(true), in: message)
    }
}
