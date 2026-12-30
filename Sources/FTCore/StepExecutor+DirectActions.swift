// StepExecutor+DirectActions.swift
// executeAction(StepExecutor+Actions.swift)の入口分岐にある、ロケータ解決を経由しない早期 return の
// アクション本体(swipe/rotateTo/scroll/scrollToEdge/flick/座標 tap/対象未指定ジェスチャ/scrollTo/
// フォーカス中要素への type・pressEnter・hideKeyboard・clearInput)。呼び出し条件は
// StepExecutor+Actions.swift 側に残る(本体だけをここへ委譲する)

import Foundation

extension StepExecutor {

    func executeDirectSwipe(step: FlowStep, phase: inout PhaseAccumulator) async throws -> StepOutcome {
        let direction = FTSwipeDirection(rawValue: step.direction ?? "") ?? .up
        // **未指定でも撮る**: キーボード表示中かどうかは snapshot でしか
        // 分からない。キーボードが無ければ path は nil のまま = ブリッジ既定(1バイトも
        // 変わらない)。**path を付けるのはキーボードがあるときだけ** —— in-app の
        // contentOffset 経路はキーボードに塞がれないが、座標つきは Compose/Flutter で
        // 501 を返すため、swipeWithFallback が XCUITest の実ジェスチャへ回す
        // (キーボード上はそちらでないと動かないので、これが望ましい)
        // 枠は静止した木から取る(flick と同じ理由。executeDirectFlick の doc)
        let settledBefore = try await settledSignature(phase: &phase)
        if settledBefore.changed { noteCodesThisStep.insert(.settledBeforeGesture) }
        let snapshot = settledBefore.snapshot; treeBeforeSendThisStep = snapshot
        let hasKeyboard = KeyboardWait.isShown(snapshot)
        let path = hasKeyboard ? scrollPath(step: step, intent: .gesture, in: snapshot) : nil
        noteScrimStart(path: path, step: step, in: snapshot, finger: direction, intent: .gesture)
        let viaXCUITest = try await swipeWithFallback(direction, path: path, guardingKeyboardIn: snapshot, step: step,
                                                      phase: &phase)
        let beforeSwipe = keyboardClosedBeforeSwipe ?? snapshot
        // 慣性が止まるまで待つ。ランナー側は /swipe を整定対象から外している(そこで待っても
        // budget 内に収束しないため)ので、直後に tap する書き方をここで支える
        let settledAfter = skippingSettle(step) ? nil : try await settledSignature(phase: &phase)
        if settledAfter != nil { carrySettledTreeToNextStep() }
        let settled = settledAfter?.settled ?? true
        var notes: [String] = []
        if viaXCUITest { notes.append("fell back to XCUITest") }
        if !settled { note(.settleCapped, into: &notes) }
        noteModalGoneAfterPlainSend(before: snapshot, after: settledAfter?.snapshot, into: &notes)
        if let after = settledAfter?.snapshot {
            declaredEdgeDeparture.record(step: step, before: beforeSwipe, after: after, finger: direction)
        }
        // MCP の keyboardSwipeAreaNote と同じ判定(KeyboardSwipeCoverage)。払いは変えず、打鍵になりうることだけ言う
        if hasKeyboard, let keyboard = KeyboardSwipeCoverage.coveringFrame(snapshot) {
            notes.append(KeyboardSwipeCoverage.note(keyboard))
        }
        return StepOutcome(status: .passed,
                           driverFallback: notes.isEmpty ? nil : notes.joined(separator: " / "))
    }

    // Device-level, no locator.
    // **inapp-boost モード(typeDriver あり)は XCUITest の XCUIDevice.orientation で回す**。in-app ブリッジの回転は
    // シーンへの requestGeometryUpdate で、/rotate は scene.interfaceOrientation の一致しか見ないため、
    // React Native(react-native-screens)では 200 を返しても木の screen が縦のまま(6台中3台)・次の画面への
    // push で縦へ戻る(E2EX-RN 6/6)ことがあった。XCUITest 側の回転は端末の向きそのものを変えるので画面遷移でも戻らない
    // (xcuitest モードでは戻らない実測)。iPad の in-app 501 もここで不要になる。
    // **回した後は木の screen で向きを確かめる**(`verifyOrientation`)。ドライバの「一致した」は自己申告なので信用しない。
    // 戻すのはシナリオ終端の FTRuntime.restoreOrientationIfNeeded(typeDriver 側も戻す)
    func executeDirectRotateTo(step: FlowStep, phase: inout PhaseAccumulator) async throws -> StepOutcome {
        guard let raw = step.direction, let orientation = FTOrientation(rawValue: raw) else {
            return StepOutcome(status: .failed("rotateTo requires an orientation"))
        }
        let clock = ContinuousClock()
        let start = clock.now
        let rotator: AppDriver = typeDriver ?? driver
        let beforeRotation = lastKeyboardFreeSnapshot   // 整定の後の配置の確かめの基準(読みは足さない)
        var requests = 1
        rotationBaseline = beforeRotation.map { (orientation, $0) }
        do {
            _ = try await rotator.rotate(to: orientation)
        } catch DriverError.badResponse(status: 422, body: let body) where isAndroid && appUnderTestStopped {
            // 前面のアプリが回転を拒んだ。前面に居るのは止めたアプリではない(ランチャー等)ことを添える
            // (止めたまま回すこと自体は正しい = 断らない。失敗したときだけ言う)
            return StepOutcome(status: failed(.appStoppedBySession, FailureTextLayout.composed(body,
                ". The app under test (" + (appUnderTestBundleID ?? "the app") + ") is not running — this scenario stopped it — so the app in front"
                + " is another one"
                + FailureTextLayout.remedyLine(StoppedAppAdvice.startAgain(afterStopping: appUnderTestAdviceCommand)
                    + " before rotating if the rotation is meant for it"))))
        }
        // **アプリの窓で確かめられなかった回し**(アプリが止まっている・前面にいない): 端末は回したが、アプリの UI が従ったかは
        // ドライバも言えない。木を読みに行かない(背面・停止中のアプリの読みは待ちの上限まで返らない)ので、向きの確認と整定の待ちは
        // 飛ばし、事実だけを注記に残す(失敗にしない = 人も端末は回せる)
        if let unconfirmed = rotator.consumeRotationUnconfirmed() {
            phase.actionMs += DurationConversion.milliseconds(clock.now - start)
            return StepOutcome(status: .passed, driverFallback: RotateResponse.unconfirmedNote(unconfirmed))
        }
        let rotateMs = DurationConversion.milliseconds(clock.now - start)
        let verifyStart = clock.now
        var verified = await verifyOrientation(orientation)
        var matched = verified.matched
        if !matched {
            // 撃ち直してよい: 向きの変更は冪等(同じ向きへの要求を重ねても二重に効かない = 送信・購入のような
            // 取り返しのつかない副作用が無い)。届いたか分からない操作の自動リトライ禁止の対象ではない
            requests = 2
            _ = try await rotator.rotate(to: orientation)
            let firstReads = verified.reads
            verified = await verifyOrientation(orientation)
            verified.reads += firstReads
            matched = verified.matched
        }
        let verifyMs = DurationConversion.milliseconds(clock.now - verifyStart)
        phase.actionMs += DurationConversion.milliseconds(clock.now - start)
        // 返った時点の事実(測る口)。整定の所要は整定を飛ばした回は無い
        var appSettleFacts: [String: String] = [:]
        func recordSettled(settleMs: Int?) {
            var facts = ["orientation": orientation.rawValue, "requests": String(requests), "reads": String(verified.reads),
                         "matched": StepTraceFormat.bool(matched), "rotateMs": String(rotateMs), "verifyMs": String(verifyMs),
                         "totalMs": String(DurationConversion.milliseconds(clock.now - start))]
            if let settleMs { facts["settleMs"] = String(settleMs) }
            facts.merge(appSettleFacts) { _, new in new }
            trace(.rotateSettled, facts: facts)
            lastRotateTo = (clock.now, orientation.rawValue)
        }
        guard matched else {
            recordSettled(settleMs: nil)
            return StepOutcome(status: failed(
                .assertion,
                "rotateTo \(orientation.rawValue): the driver reported the orientation but the screen did not become"
                + " \(orientation.rawValue) (the tree's screen stayed the other way round) after a second request,"
                + " so the following steps would have run in the wrong orientation"))
        }
        // **向きが変わっただけでは終わりではない**: ドライバは「向きが要求と一致したか」までしか
        // 見ておらず、その時点でレイアウトはまだ動いている。直後のタップは動く前の座標を撃つ
        // (実測: 回転直後の `#tab_home` が (-6,45) 動いた後の位置に当たらず、
        // 別の要素を押していた)。スクロール後の静止をホスト側が担うのと同じ規律で、
        // 木が2回続けて同じ署名になるまで待つ
        var settledSnapshot: SnapshotResponse?
        let settleStart = clock.now
        if !skippingSettle(step) {
            // XCUITest で回した回は、アプリの中の回転アニメーションの終わりを in-app 側でも待つ(木が静止しても入力が届かない)。
            // 向きは確認済みなので、待てなくても失敗にしない
            if typeDriver != nil {
                do { try await driver.settleAfterRotation(to: orientation) } catch {
                    appSettleFacts["appSettleFailed"] = error.localizedDescription
                }
                appSettleFacts["appSettleMs"] = String(DurationConversion.milliseconds(clock.now - settleStart))
            }
            settledSnapshot = try? await settledSignature(phase: &phase).snapshot
            // 古い配置が2回そろうと整定は返る。配置し直されるまで読み直す(上限は向きの待ちと同じ。尽きても失敗にしない)
            let deadline = clock.now + .seconds(RotationSettle.deadlineSeconds)
            var rereads = 0
            while let tree = settledSnapshot,
                  OrientationCheck.layoutNotRedone(orientation, before: beforeRotation, after: tree), clock.now < deadline {
                rereads += 1
                try? await Task.sleep(for: .seconds(RotationSettle.pollIntervalSeconds))
                settledSnapshot = try? await settledSignature(phase: &phase).snapshot
            }
            if rereads > 0 { appSettleFacts["layoutRereads"] = String(rereads) }
        }
        let settleMs = skippingSettle(step) ? nil : DurationConversion.milliseconds(clock.now - settleStart)
        dropKeyboardMarksIfRotationRemovedKeyboard(isAndroid: isAndroid, after: settledSnapshot)
        recordSettled(settleMs: settleMs)
        return StepOutcome(status: .passed)
    }

    /// Android の回転は Activity を作り直してキーボードを消しうる: 回した後の木が「キーボード無し」と申告するなら、前の type の
    /// 「出るのを待つ」印は事実と違う(待って keyboard-not-shown-after-type を立てる)ので捨てる。木が読めない・キーボードが
    /// 残っているなら印は有効のまま(`clearTypeKeyboardMarks` の doc: キーボードが残る回転では印を消さない)。iOS は触らない
    func dropKeyboardMarksIfRotationRemovedKeyboard(isAndroid: Bool, after snapshot: SnapshotResponse?) {
        guard isAndroid, pendingTypeKeyboard != nil, let snapshot,
              !KeyboardWait.onScreen(snapshot.keyboardFrame, screen: snapshot.screen) else { return }
        clearTypeKeyboardMarks()
    }

    /// 木の screen が要求の向きになるまで待つ。上限と刻みは `RotationSettle`(ブリッジの待ちと同じ予算を使い、新しい数字を置かない)。
    /// 撮れない・screen が正方形/空のときは判定できないので一致扱い(読めないことを失敗にしない)
    /// 戻り値の `reads` = 木を読んだ回数(足跡 `rotate-settled` の材料)
    func verifyOrientation(_ orientation: FTOrientation) async -> (matched: Bool, reads: Int) {
        let clock = ContinuousClock()
        let deadline = clock.now + .seconds(RotationSettle.deadlineSeconds)
        var reads = 0
        while true {
            reads += 1
            if let snapshot = try? await freshSnapshot(.afterOwnMove) {
                if OrientationCheck.screenMatches(orientation, screen: snapshot.screen) { return (true, reads) }
            } else {
                return (true, reads)
            }
            if clock.now >= deadline { return (false, reads) }
            try? await Task.sleep(for: .seconds(RotationSettle.pollIntervalSeconds))
        }
    }

    // スクロールだけ行う(Shirates の scrollDown 等)。maxSwipes を繰り返し回数として使う
    func executeDirectScroll(step: FlowStep, phase: inout PhaseAccumulator) async throws -> StepOutcome {
        try await recordingSendGestures { try await sendScrolls(step: step, phase: &phase) }
    }

    private func sendScrolls(step: FlowStep, phase: inout PhaseAccumulator) async throws -> StepOutcome {
        let direction = FTSwipeDirection(rawValue: step.direction ?? "") ?? .up
        let times = max(1, step.maxSwipes ?? 1)
        var viaXCUITest = false
        var unsettled = false
        var sentSwipes = 0
        // **未指定でも撮る**: scrollPath には viewport(snapshot.screen)が要るので、
        // 木が無いと path ごと nil になり黙って全画面スワイプへ退化する
        // (scrollToEdge/flick は rect を見ている)。
        // **キーボード表示中はこれが唯一の検知手段でもある** —— ソフトキーボードの上で
        // スワイプすると始点がキーボード面に乗って何も動かない(scrollContainer 参照)。
        // 最初の1本の枠は静止した木から取る(flick と同じ理由)。2本目以降は直前の送りの整定で撮った木を使う。
        // 静止の確認(静止した画面で2枚・約 130ms)は scrollDown/scrollUp のたび毎回払う
        let settledBefore = try await settledSignature(phase: &phase)
        if settledBefore.changed { noteCodesThisStep.insert(.settledBeforeGesture) }
        let writtenFrame = step.scrollFrame
        var step = await scrollFrameFromXCUITestTree(step, inApp: settledBefore.snapshot,
                                                    vertical: direction == .up || direction == .down, phase: &phase)
        var latest: SnapshotResponse? = settledBefore.snapshot
        var beforeSends = settledBefore.snapshot  // 「何も動かなかった」の比較の元。1本目の前にキーボードを閉じた回は閉じた後の木(組み直しを送りの動きと数えない)
        logSearchRead("read s0", settledBefore.snapshot, container: SearchContentRegion.region(step, in: settledBefore.snapshot))
        if let reopened = try await snapshotRevealingNamedFrame(step: step, in: settledBefore.snapshot, phase: &phase) {
            latest = reopened
            beforeSends = reopened
        }
        // 名指しの容器が申告で別の軸にしか動かないなら1本も撃たずに断る(撃つと項目を押す)
        if let refusal = Self.declaredOtherAxisRefusal(step: step, in: latest ?? settledBefore.snapshot, vertical: direction == .up || direction == .down) {
            return StepOutcome(status: .failed("swipe not sent: " + refusal))  // 経路の分類が無い = failureKind は省く(DR-1)
        }
        for _ in 0..<times {
            // **明示 scrollFrame が解決できないなら、ここで打ち切る(1本も振らない)**。
            // 黙って全画面スワイプへ退化させない(runScrollSearch の fail-fast と同じ理由)
            if let latest, await scrollFrameGone(&step, in: latest, swipesSent: sentSwipes, phase: &phase) {
                return StepOutcome(status: await scrollFrameDisappearedStatus(
                    step, action: "swipe", swipes: sentSwipes, owner: latest.sessionBundleID,
                    typeAdvice: Self.scrollFrameTypeAdvice(step, in: latest)))
            }
            keyboardClosedBeforeSwipe = nil
            let path = latest.flatMap { scrollPath(step: step, intent: .search, in: $0) ?? unframedSwipeInsideOpenPanel(step: step, intent: .search, in: $0) ?? unframedSwipeStartingInsidePage(step: step, intent: .search, in: $0) }
            if let latest { noteScrimStart(path: path, step: step, in: latest, finger: direction, intent: .search) }
            if try await swipeWithFallback(direction, intent: .search, path: path,
                                           guardingKeyboardIn: latest, step: step,
                                           phase: &phase) { viaXCUITest = true }
            if let latest, let closed = keyboardClosedBeforeSwipe {
                step = NamedScrollFrame.reframed(step, before: latest, after: closed)
                if sentSwipes == 0 { beforeSends = closed }
            }
            sentSwipes += 1
            // 続けて投げるとフリングの停止だけに消費されて空振りする(Android 実測)。
            // 「repeat 回ぶん送る」を守るため、次のスワイプ前に静止を待つ。
            // 最後の1回の後も待つ: ランナーは /swipe を整定対象から外しているので、
            // 直後に tap する書き方をここで支える(index 条件を外した理由)
            // settle:false は最後の1本の後だけ飛ばす(本の間の静止待ちは「repeat 回ぶん送る」のための内側の整定)
            if sentSwipes == times, skippingSettle(step) { break }
            let settled = try await settledSignature(phase: &phase)
            if !settled.settled { unsettled = true }
            // 払う前にキーボードを閉じた回は、閉じた後の木から比べる(組み直しの動きを送りに数えない)
            if let previous = keyboardClosedBeforeSwipe ?? latest {
                declaredEdgeDeparture.record(step: step, before: previous, after: settled.snapshot, finger: direction)
            }
            // **常に引き継ぐ**: settledSignature は毎回木を撮り直しているので
            // 追加コストは無い。scrollFrame 未指定でもキーボードの開閉は周回ごとに変わりうる
            latest = settled.snapshot
            logSearchRead("read s\(sentSwipes)", settled.snapshot, container: SearchContentRegion.region(step, in: settled.snapshot))
            // 送りの後の木が別アプリのもので、アプリのプロセスが居ないなら、残りを別アプリの画面へ送らずに止める
            // (照会は持ち主が対象アプリと違うときだけ = `AppProcessGone.isGone`)
            if let gone = await appGoneFailure(owner: settled.snapshot.sessionBundleID, sentSwipes: sentSwipes, swipeKind: "scroll") {
                return StepOutcome(status: failedWithoutKind(gone))
            }
        }
        // 前面が起こしたアプリでも対象アプリでもない送りは注記する(断らない: リンクで開いたブラウザ・openURL の先・OS の設定画面を
        // 意図して送るシナリオと区別できない)。聞くのは Android で、手元の木の持ち主が起こしたアプリと違うときだけ(緑の経路の往復は 0)
        if isAndroid, sentSwipes > 0, let launched = launchedBundleID, let owner = latest?.sessionBundleID, owner != launched,
           let front = await frontAppIfSessionAppLeft(launched, tree: latest, asksAppState: false), front != appUnderTestBundleID {
            noteCodesThisStep.insert(.scrolledOnOtherApp)
        }
        var notes: [String] = []
        if viaXCUITest { notes.append("fell back to XCUITest") }
        if unsettled { note(.settleCapped, into: &notes) }
        if let note = pendingScrollFrameNote { notes.append(note) }
        // 前面の覆いが消えた注記(DR-311)。settle: false の最後の送りの後は撮っていない = latest は途中の木で、そこで消えていれば言う
        noteModalGoneAfterPlainSend(before: settledBefore.snapshot, after: latest, into: &notes)
        noteShrunkScrollFrame(writtenFrame, before: beforeSends, after: latest, direction: direction, into: &notes)
        // 送る前と最後の送りの後の静止した木(読みは足さない)の中身が同じ = 1本も効いていない。黙って ✅ にしない
        // (横向きの Android: 枠なしの上への払いの始点が画面の高さの 30% = 一覧の上の帯に落ち、一覧が動かなかった)。
        // 原因は名指さない(端に着いていても同じに見える)。settle: false の最後は撮っていないので比べない
        // **完全一致で比べる**(何も変わっていない = 確かに動いていない = 誤検知 0)。顔ぶれ・位置の閾値で緩めない: 長い本文1つ・
        // ラベルの無いタイル・値だけ変わるピッカーは、送れても顔ぶれが変わらない
        // scrollFrame を書いた送りは、その枠の中だけを比べる(探索と同じ `SearchContentRegion.sameContent`)。枠の外の地図のピンが1つ
        // 消えただけで「動いた」になり、半開きのシートの中で何も動かなかったことを黙っていた(Apple マップの場所カード)
        let wroteFrame = step.scrollFrame != nil || step.scrollFrameRect != nil
        if !skippingSettle(step), let latest,
           wroteFrame ? SearchContentRegion.sameContent(step, beforeSends, latest)
                      : ContentSignature.same(beforeSends.elements, latest.elements) {
            // 書いた枠が一覧でない要素(行・入力欄)で、枠の外の画面は変わった = 払いは効いている(返信の行は元へ戻り、結果は枠の外の表示に出る)。
            // 「動かなかった・端かも」と言わない
            let frameIsNotScroller = wroteFrame && ExplicitScrollFrame.writtenFrameIsNotScroller(step, in: latest)
            if frameIsNotScroller, !ContentSignature.same(beforeSends.elements, latest.elements) {
                return StepOutcome(status: .passed, driverFallback: notes.isEmpty ? nil : notes.joined(separator: " / "))
            }
            noteCodesThisStep.insert(.scrollMovedNothing)
            // scrollFrame: を書いた送りに「scrollFrame: を渡せ」と言わない
            if !wroteFrame {
                notes.append(StepNote.scrollMovedNothing.text)
            } else if frameIsNotScroller {
                notes.append(StepNote.scrollMovedNothingInNonScrollerFrameText)
            } else if let region = SearchContentRegion.explicitScrollFrameRegion(step, in: latest),
                      let grabber = SheetGeometry.halfOpenSheetGrabber(region: region, in: latest) {
                notes.append(StepNote.scrollMovedNothingInHalfOpenSheetText(grabber: grabber))
            } else {
                notes.append(StepNote.scrollMovedNothingInWrittenFrameText)
            }
        }
        return StepOutcome(status: .passed,
                           driverFallback: notes.isEmpty ? nil : notes.joined(separator: " / "))
    }

    /// 書いた枠が送りの間に大きく縮んだ(シートが畳まれた等)事実を注記する(`ExplicitScrollFrame.writtenFrameShrank`)
    private func noteShrunkScrollFrame(_ locator: FlowLocator?, before: SnapshotResponse?, after: SnapshotResponse?,
                                       direction: FTSwipeDirection, into notes: inout [String]) {
        guard let before, let after, let shrunk = ExplicitScrollFrame.writtenFrameShrank(
            locator, before: before, after: after, vertical: direction == .up || direction == .down) else { return }
        notes.append("the scrollFrame was \(Int(saturating: shrunk.before.rounded())) long before the swipes and"
            + " \(Int(saturating: shrunk.after.rounded())) after them — the swipes may have moved or collapsed the sheet or"
            + " panel that holds it instead of scrolling the list, so check where the list is")
    }

    // 端まで送る(Shirates の scrollToBottom 等)。**画面が変化しなくなったら端**とみなす。
    // 比較は**静止してから**行う(フリングの減速中に撮ると動いていないように見える)。
    // さらに **2 回続けて変化なし**を条件にする — Android では次のスワイプがフリングの
    // 停止だけに消費されて 1 回空振りすることがあり、1 回で打ち切ると途中で止まる
    // (実測: scrollToTop が row_22 付近で停止した)
    func executeDirectScrollToEdge(step: FlowStep, phase: inout PhaseAccumulator) async throws -> StepOutcome {
        try await recordingSendGestures { try await sendToEdge(step: step, phase: &phase) }
    }

    private func sendToEdge(step: FlowStep, phase: inout PhaseAccumulator) async throws -> StepOutcome {
        let writtenFrame = step.scrollFrame
        var step = step
        let direction = FTSwipeDirection(rawValue: step.direction ?? "") ?? .up
        var viaXCUITest = false
        var previous: String?
        // この送りの中で一度見た署名。**前の状態に戻ったのは進んでいない**(本当に送れていれば同じ状態には
        // 戻らない)。上端で送るたびに引っ張って更新が走る一覧は「上端」と「上端 + 更新中の表示」を行き来し、
        // 2回続けて同じにならないまま上限まで送り続けた(実測: Flutter の RefreshIndicator で 50 回・更新 25 回)
        var seenSignatures = Set<String>()
        var unchanged = 0
        var reachedEdge = false
        // 端を、払って確かめずに木の申告(`declaredAtEdge`)だけで確定した。外側の自前の折りたたみ(木に居ない)が残っていても申告は端と言う
        var edgeFromDeclarationOnly = false
        var edgeReportStale = false
        var edgeByDeclaration = false
        var sawUnsettled = false
        // 送りの間に見えている中身が一度でも変わった(または確かに動かしたと申告された)か。
        // false のまま「端」と確定した = 1行も動いていない(端に着いたのと区別して言う)
        var contentEverMoved = false
        let limit = max(0, step.maxSwipes ?? FlowStep.defaultMaxEdgeSwipes)
        var hintJumps = 0
        var sentSwipes = 0
        // 見えている中身が最後に変わった時刻(端を確定してよいかの起点)。**変わっていないときはステップの開始が起点**:
        // 開いた直後の骨組み・再試行直後の「読み込み中」の末尾は、払っても動かないまま端と確定して ✅ になり、本物の行が足されても
        // 末尾へ行かなかった(DR-321)。本当に端に居る送りは最大 `edgeClaimGraceAfterMove` ぶん余計に待つ(その間に木が変われば続けて払う)
        let clock = ContinuousClock()
        var lastChangeAt: ContinuousClock.Instant? = clock.now, lastEdgeRead: (sent: Int, tree: SnapshotResponse)?
        var retryAfterGrace = false
        var frameReopened = false
        // 申告の近道で猶予を待ち、払わずに読み直した周の数。**周回の上限(`maxSwipes:`)に数えない**: 起点がステップの開始なので、
        // 申告で既に端に居る `scrollToTop(maxSwipes: 1)` は待った周で上限を使い切り「stopped at the limit」と言った。
        // 待った直後の周に1本払う経路(不変・ドライバの端申告)では足さない = 足すと払いが `maxSwipes:` を超える。足せるのは上限と同じ周まで
        var graceRounds = 0
        // 端を確定する前に、最後の変化から `edgeClaimGraceAfterMove` 経っているかを見る。
        // 経っていなければ残りを待って true(= もう1本送ってから判断し直す)
        func waitedForGrace() async throws -> Bool {
            guard let lastChangeAt else { return false }
            let remaining = Self.edgeClaimGraceAfterMove - (clock.now - lastChangeAt)
            guard remaining > .zero else { return false }
            let waitStart = clock.now
            try await Task.sleep(for: remaining)
            phase.waitMs += DurationConversion.milliseconds(clock.now - waitStart)
            return true
        }
        // ドライバの端申告を確かめた読みは**次の周回の読みとして使い回す**
        // (捨てて撮り直すと、端の確定のために木を1周ぶん余計に読む)
        var carried: (signature: String, snapshot: SnapshotResponse, settled: Bool, changed: Bool)?
        let vertical = direction == .up || direction == .down
        // **端を申告しない構成(iOS の XCUITest)の確かめは短いドラッグで撃つ**(`EdgeProbe`): 全力の送りが基準より
        // 動かなかった = 途中で端に当たった、と読めたら、端を確かめる送りを引っ張りにならない短いドラッグに替える。
        // 基準は指の移動量(経路が分かるとき)か、この送りの中の1本前の全力の送りが動かした量(scrollFrame 未指定 =
        // ブリッジ既定の払いで経路が分からないとき)。端の確定は今までどおり署名の不変だけ(短いドラッグで中身が動けば
        // 署名が変わり、全力の送りへ戻る)
        var lastFullSwipe: (before: SnapshotResponse, travel: Double?)?
        var lastFullMoved: Double?
        var probeNext = false
        var lastWasProbe = false
        var probes = 0
        var probeEvidence: (moved: Double, travel: Double)?
        var probeFlush = false, probeUnmoved = false
        // 既定の払いが何も動かさなかったので、唯一の scroll 容器の中で払い直した(`ContainerRedirect`。一覧の外に落ちる既定の始点の救済)。
        // 払い直しで中身が動いたら注記を残す(`redirectNoted`)
        var redirectedTo: ElementInfo?
        var redirectNoted = false
        var movedSinceRedirect = false
        // 短いドラッグの始点にする「動いた中身」の #id(ref は撮るたびに振り直されるので id で控える。EdgeProbe.path)
        var probeAnchorIDs: Set<String> = []
        var startScreen: FTRect?
        // 送りを始めた時点で木が名乗っていたアプリと、最後に読んだ木(終わりに「前面は対象のままか」を1回だけ引く)
        var edgeBundleID: String?
        var lastEdgeTree: SnapshotResponse?
        var edgeStartTree: SnapshotResponse?
        // 端の控え(`DeclaredEdgeDeparture`)へ記録した送りの数。記録は送りごと(正味で比べると行って戻った分が消える)
        var recordedSwipes = 0
        // 明示 scrollFrame を XCUITest の木で解く(DR-241)のは、1周目の比べる範囲(region)を作る前。後で解くと1周目だけ
        // 別の範囲で比べ、動いていないのに「動いた」と数える。読みは1周目へ持ち越す(読みを足さない)
        if limit > 0, step.scrollFrame != nil, typeDriver != nil {
            let first = try await settledSignature(phase: &phase)
            carried = first
            step = await scrollFrameFromXCUITestTree(step, inApp: first.snapshot,
                                                    vertical: direction == .up || direction == .down, phase: &phase)
        }
        // 名指しの容器が申告で別の軸にしか動かないなら撃たずに断る(scroll と同じ。申告の端の近道が別の軸の汎用の申告を端と読んで緑にもしない)。読みは1周目へ持ち越す
        if limit > 0, step.scrollFrame != nil || step.scrollFrameRect != nil {
            if carried == nil { carried = try await settledSignature(phase: &phase) }
            let first = carried!
            if let refusal = Self.declaredOtherAxisRefusal(step: step, in: first.snapshot, vertical: vertical) {
                return StepOutcome(status: .failed("swipe not sent: " + refusal))  // 経路の分類が無い = failureKind は省く(DR-1)
            }
        }
        var rounds = 0
        var redirectInAppOnly = false
        // 払い直しを in-app の送りで始めた(断られて指へ回った後も枠を引き直すための印)/ その容器を今の木で言えない
        var redirectStartedInApp = false
        var redirectAreaLost = false
        // 断られた in-app の枠つきの送りを指で確かめる間だけ立てる(この端送りの外へ残すと、以後の枠つきの払いが全部 XCUITest へ回る)
        let pathLatchBefore = pathSwipeFallbackLatched
        var askedByFinger = false
        defer { if askedByFinger { pathSwipeFallbackLatched = pathLatchBefore } }
        while rounds < limit + graceRounds {
            rounds += 1
            let settled: (signature: String, snapshot: SnapshotResponse, settled: Bool, changed: Bool)
            if let carried {
                settled = carried
            } else {
                settled = try await settledSignature(phase: &phase)
            }
            carried = nil
            edgeBundleID = edgeBundleID ?? settled.snapshot.sessionBundleID
            if sentSwipes > recordedSwipes, let previous = keyboardClosedBeforeSwipe ?? lastEdgeTree {
                declaredEdgeDeparture.record(step: step, before: previous, after: settled.snapshot, finger: direction)
                recordedSwipes = sentSwipes
                keyboardClosedBeforeSwipe = nil
            }
            lastEdgeTree = settled.snapshot
            edgeStartTree = edgeStartTree ?? settled.snapshot
            if !settled.settled { sawUnsettled = true }
            // **探索の途中で画面の大きさが変わった(端末が回った)なら、端とは言わず止める**(scrollTo と同じ。座標系が替わると
            // 容器・始点の前提が崩れ、潰れた容器へ上限まで払い続けて ok を返していた)
            if let startScreen, startScreen != settled.snapshot.screen {
                return StepOutcome(status: failed(.notFound,
                    "\(step.action ?? "scrollToEdge") stopped after \(sentSwipes) swipe(s): the screen size changed during the swipes"
                    + " (the device was probably rotated), so the layout and the scroll area moved and the end of the list is"
                    + " not known — take a fresh snapshot and scroll again"))
            }
            startScreen = startScreen ?? settled.snapshot.screen
            // in-app は今の枠と重ならない枠を 501 で断る。払い直しで縮むヘッダが動くと一覧の枠も変わるので、周ごとに引き直す。
            // 断られて指へ回った後も引き直す(古い枠のままだと始点がヘッダに乗り、動かないのを端と読む)。
            // Android の指の払いも同じ。申告の無い WebView への払い直しは `sameAreaNow` で言えないので引き直さない
            if let area = redirectedTo, redirectStartedInApp || (isAndroid && area.scrollable == true) {
                let current = ContainerRedirect.sameAreaNow(as: area, in: settled.snapshot, step: step, vertical: vertical,
                                                            finger: direction)
                redirectAreaLost = current == nil
                if let current {
                    redirectedTo = current
                    step.scrollFrameRect = current.frame
                }
            }
            let region = edgeContentRegion(step: step, in: settled.snapshot)
            let contentSignature = Self.edgeSignature(settled.snapshot, contentRegion: region, vertical: vertical)
            // **ドライバが「確かに動かした」と申告した直後(previous == nil)は戻りを数えない**: 飛ぶたびに同じ並びになる
            // 一覧(RN の FlatList)では、動いても前に見た署名と同じになる。申告は推測より強い
            let revisited = previous != nil && contentSignature != previous
                && seenSignatures.contains(contentSignature)
            unchanged = (contentSignature == previous || revisited) ? unchanged + 1 : 0
            if let previous, contentSignature != previous, !revisited, EdgeGrace.restarts(since: lastEdgeRead, sent: sentSwipes, tree: settled.snapshot, positions: { Self.edgeSignature($0, contentRegion: region, vertical: vertical, positionsOnly: true) }) { lastChangeAt = clock.now }
            if let previous, contentSignature != previous { contentEverMoved = true; movedSinceRedirect = redirectedTo != nil }
            if redirectedTo != nil, movedSinceRedirect, !redirectNoted {
                redirectNoted = true
                noteCodesThisStep.insert(.scrollRedirectedToContainer)
                if pendingScrollFrameNote == nil { pendingScrollFrameNote = ContainerRedirect.note(vertical: vertical) }
            }
            seenSignatures.insert(contentSignature); lastEdgeRead = (sentSwipes, settled.snapshot)
            // 周ごとの記録: 署名の変化(first / same / changed / revisited)・不変の連続数・端の申告・比べた範囲と、申告された容器
            logSearchNote("e\(rounds) signature=\(previous == nil ? "first" : contentSignature == previous ? "same" : revisited ? "revisited" : "changed")"
                + " unchanged=\(unchanged) declaredAtEdge=\(StepTraceFormat.bool(DeclaredScrollEdge.declaredAtEdge(step: step, in: settled.snapshot, finger: direction)))"
                + " region=\(StepTraceFormat.frame(region))"
                + " declared=\(StepTraceFormat.frame(DeclaredScrollEdge.scrollContainerElement(step: step, in: settled.snapshot, vertical: vertical)?.frame))")
            logSearchRead("read e\(rounds)", settled.snapshot, container: region)
            if let last = lastFullSwipe {
                let moved = EdgeProbe.contentDisplacement(before: last.before.elements, after: settled.snapshot.elements,
                                                          region: region, vertical: vertical)
                if let moved, let reference = last.travel ?? lastFullMoved,
                   EdgeProbe.stoppedShort(displacement: moved, fingerTravel: reference) {
                    probeNext = true; probeEvidence = (moved, reference)
                // 「揃った」は中身が動いた回だけ読む。nil(共通の行が残らないほど動いた = 窓の狭い一覧)も動いた側に数える
                } else if moved != 0,
                          EdgeProbe.flushAgainstStaticFrame(before: last.before.elements, after: settled.snapshot.elements,
                                                            region: region, finger: direction) {
                    probeNext = true; probeFlush = true
                // 署名は変わったのに中身は1つも動いていない = 送りの副作用(引っ張って更新の一時的な表示)で変わっただけ
                } else if let previous, contentSignature != previous,
                          EdgeProbe.nothingMoved(before: last.before.elements, after: settled.snapshot.elements, region: region, vertical: vertical) {
                    probeNext = true; probeUnmoved = true
                }
                if probeNext {
                    probeAnchorIDs = EdgeProbe.movedIDs(before: last.before.elements, after: settled.snapshot.elements,
                                                        region: region, vertical: vertical)
                }
                lastFullMoved = moved; lastFullSwipe = nil
            }
            // 短いドラッグで中身が動いた = 端ではなかった → 全力の送りへ戻る
            if lastWasProbe, unchanged == 0 { probeNext = false }
            lastWasProbe = false
            // ヒント跳躍(WebView): 端までの残り距離が分かるときは長距離ドラッグで寄せる
            let jump = ScrollHintJump.offscreenEdgeJump(snapshot: settled.snapshot, finger: direction)
            // **変わってから `edgeClaimGraceAfterMove` 経つまでは端と確定しない**: 端へ飛ぶと続きを
            // 非同期に描き足す仮想化リスト(RN の FlatList)は、描き足しが**窓の外**に起きるので
            // 見えている署名が変わらない。待った直後の周回は必ず1本送る(描き足されていれば先へ進む)
            if !retryAfterGrace,
               unchanged >= ScrollSearchVerdict.unchangedRoundsForEdge(snapshot: settled.snapshot,
                                                        remainingJump: jump) {
                // **端と確定する前に、既定の払いが一覧を動かしていないなら画面で唯一のその軸の scroll 容器の中で払い直す**(探索の `container-redirect-swipe` と同じ判定)。
                // 既定の始点が画面の中心で、固定の領域に乗って一覧の外を払うと、署名が2回不変で端と確定して ✅ になった。
                // 次の周から枠つきの払いで送る(読みは持ち越す = 足さない)。この周の不変は新しい枠では数え直す。払い直しも動かなければ従来どおり端と確定する
                // 払い直してよい条件は `ContainerRedirect.edgeRedirectAllowed`
                if let only = ContainerRedirect.target(in: settled.snapshot, step: step, vertical: vertical, alreadyTried: redirectedTo != nil,
                                                       contentEverMoved: contentEverMoved, finger: direction, liftedModal: false),
                   ContainerRedirect.edgeRedirectAllowed(only, screen: settled.snapshot.screen, finger: direction,
                                                         viaAccessibilityScroll: framedSwipeUsesInAppAccessibilityScroll(viaXCUITest: viaXCUITest),
                                                         in: settled.snapshot, vertical: vertical),
                   !redirectReadsAsTap(only, step: step, in: settled.snapshot) {
                    redirectInAppOnly = framedSwipeUsesInAppAccessibilityScroll(viaXCUITest: viaXCUITest)
                    redirectStartedInApp = redirectInAppOnly
                    redirectedTo = only
                    step.scrollFrameRect = only.frame
                    logSearchNote("e\(rounds) container-redirect in=\(StepTraceFormat.frame(only.frame))")
                    carried = settled
                    previous = nil
                    unchanged = 0
                    graceRounds = min(graceRounds + 1, limit)
                    continue
                }
                guard try await waitedForGrace() else { reachedEdge = true; break }
            }
            retryAfterGrace = false
            // キーボードが隠した名指しの枠は、閉じて読み直す(読み直しは周回に数えない・閉じた動きは送りに数えない)
            if !frameReopened, let reopened = try await snapshotRevealingNamedFrame(step: step, in: settled.snapshot, phase: &phase) {
                if let refusal = Self.declaredOtherAxisRefusal(step: step, in: reopened, vertical: vertical) {
                    return StepOutcome(status: .failed("swipe not sent: " + refusal))
                }
                frameReopened = true
                previous = nil; edgeStartTree = nil; rounds -= 1
                continue
            }
            // **明示 scrollFrame が解決できないなら、ここで打ち切る(1本も振らない)**。
            // 黙って全画面スワイプへ退化させない
            if await scrollFrameGone(&step, in: settled.snapshot, swipesSent: sentSwipes, phase: &phase) {
                return StepOutcome(status: await scrollFrameDisappearedStatus(
                    step, action: "swipe", swipes: sentSwipes, owner: settled.snapshot.sessionBundleID,
                    typeAdvice: Self.scrollFrameTypeAdvice(step, in: settled.snapshot)))
            }
            previous = contentSignature
            // **Android の AX 申告で「もう動かせない」と分かるなら、確かめの1本を送らずに端と確定する**(先頭で確かめの1本を送ると引っ張り更新に化ける)。
            // 申告が無い(iOS・旧ブリッジ)なら撃って確かめる。Chrome のページの申告は内側の一覧を含まず古いこともある = ページに聞き「動く」なら送る
            let scrollingElement = DeclaredScrollEdge.scrollContainerElement(step: step, in: settled.snapshot, vertical: vertical)
            let declared = DeclaredScrollEdge.declaredAtEdge(step: step, in: settled.snapshot, finger: direction)
            let page = await webPageEdgeBeforeClaim(step: step, finger: direction, in: settled.snapshot, declared: declared, stuck: unchanged > 0)
            if page == .atEdge || (declared && page == nil) {
                // 申告で確定する近道も、最後に動いてから `edgeClaimGraceAfterMove` 経つまでは端と言わない(末尾で足す無限スクロールは
                // 足す前の「余地が無い」を申告する = 束の切れ目で止まって ✅ にした)。待ったら読み直す
                if try await waitedForGrace() { graceRounds = min(graceRounds + 1, limit); retryAfterGrace = true; continue }
                reachedEdge = true
                edgeByDeclaration = true
                edgeReportStale = sentSwipes == 0 && declaredEdgeDeparture.contradicts(step: step, in: settled.snapshot, finger: direction)
                // 払った後の周で申告が端になったのは「申告だけで決めた」ではない(注記の「no swipe was sent」が事実に反する)
                edgeFromDeclarationOnly = sentSwipes == 0 && page == nil
                break
            }
            if let jump, let container = hintDragArea(step: step, in: settled.snapshot),
               let visibleScreen = keyboardFreeDragArea(settled.snapshot.screen, screen: settled.snapshot.screen,
                                                        keyboard: KeyboardOcclusion.swipeBlockedFrame(in: settled.snapshot)),
               await hintDrag(jump: jump, container: container,
                              viewport: visibleScreen,
                              screen: settled.snapshot.screen, stopsAtTarget: false, phase: &phase) != nil {
                hintJumps += 1
                sentSwipes += 1
                continue
            }
            if probeNext, let region,
               let touchable = keyboardFreeDragArea(region, screen: settled.snapshot.screen,
                                                    keyboard: KeyboardOcclusion.swipeBlockedFrame(in: settled.snapshot)),
               let probePath = EdgeProbe.path(in: touchable, finger: direction, avoiding: settled.snapshot.elements,
                                              moved: probeAnchorIDs) {
                if try await dragWithFallback(path: probePath,
                                              durationSeconds: EdgeProbe.durationSeconds,
                                              phase: &phase) { viaXCUITest = true }
                sentSwipes += 1
                probes += 1
                lastWasProbe = true
                continue
            }
            keyboardClosedBeforeSwipe = nil
            let path = scrollPath(step: step, intent: .edge, in: settled.snapshot)
                ?? unframedSwipeInsideOpenPanel(step: step, intent: .edge, in: settled.snapshot)
            noteScrimStart(path: path, step: step, in: settled.snapshot, finger: direction, intent: .edge)
            // **行が逆順の容器(RN の反転一覧)へは Android の a11y の scroll 操作を使わず、容器の中のストロークで払う**:
            // 端送りの Android は a11y の操作で先に送るが、反転一覧はその向きも鏡映で、最新の端から scrollToTop が
            // 居る側へ送って「動かない = 端」と ✅ にした(60周目 amax F2)。指の払いは見た目どおりに効く(scrollUp は 4/4 で動いた)。名指した Web の一覧の申告が誤りと分かった回も、同じ申告で断る a11y の操作を使わない
            if isAndroid, let element = scrollingElement,
               (page == .canMoveInside && (declared || unchanged > 0)) || DeclaredScrollEdge.rowsRunAgainstAxis(of: element, in: settled.snapshot, vertical: vertical),
               let stroke = try await reversedListStroke(path, element: element, direction: direction, in: settled.snapshot, step: step, phase: &phase) {
                if let closed = keyboardClosedBeforeSwipe {
                    if redirectedTo == nil { step = NamedScrollFrame.reframed(step, before: settled.snapshot, after: closed) }
                    previous = Self.edgeSignature(closed, contentRegion: edgeContentRegion(step: step, in: closed), vertical: vertical)
                }
                let tree = keyboardClosedBeforeSwipe ?? settled.snapshot, frame = keyboardClosedBeforeSwipe.flatMap { _ in stroke.region } ?? element.frame
                let avoided = avoidingPickerWheelStart(try await clearingBottomGestureBand(stroke, frame: frame, screen: tree.screen),
                                                       vertical: vertical, aim: frame, in: tree.elements, screen: tree.screen)
                let viaTypeDriver = try await dragWithFallback(path: avoided.path, durationSeconds: FlowStep.defaultFlickDurationSeconds,
                                                               phase: &phase)
                notePickerStart(avoided.note)
                // フリングは慣性を残す = 次のステップが吸収する(swipeWithFallback と同じ印)
                swipeInertiaPending = !swipeLeavesNoInertia(swipedViaXCUITest: viaTypeDriver)
                swipeInertiaDirection = direction
                sentSwipes += 1
                continue
            }
            let swipedViaXCUITest: Bool
            do {
                swipedViaXCUITest = try await swipeWithFallback(direction, intent: .edge, path: path, guardingKeyboardIn: settled.snapshot,
                                                                step: step, allowsFallback: !redirectInAppOnly, phase: &phase)
            } catch where redirectInAppOnly && DriverError.isBridgeIncapable(error) {
                logSearchNote("e\(rounds) container-redirect refused by the in-app bridge")
                // 一度でも動いた後の断りは端の根拠にならない(一覧の途中)。XCUITest へ回せる従来の送りで続ける
                if movedSinceRedirect {
                    redirectInAppOnly = false
                    previous = nil
                    graceRounds = min(graceRounds + 1, limit)
                    continue
                }
                // 断られた送りは届いていない。まだ動いていないので、本物の指へ回すと上端では引っ張って更新が走る = 払い直しをやめて端と確定する
                redirectedTo = nil
                step.scrollFrameRect = nil
                reachedEdge = true
                break
            }
            if swipedViaXCUITest { viaXCUITest = true }
            // 閉じた後の木から比べる(組み直しの動きを送りに数えると「何も動かなかった」の注記が消える)
            if let closed = keyboardClosedBeforeSwipe {
                if redirectedTo == nil { step = NamedScrollFrame.reframed(step, before: settled.snapshot, after: closed) }
                previous = Self.edgeSignature(closed, contentRegion: edgeContentRegion(step: step, in: closed), vertical: vertical)
            }
            sentSwipes += 1
            // 端を申告しない構成のときだけ、次の周回で中身の動いた量を基準と比べる
            // (ドライバの申告・容器の scrollActions がある構成は今までどおり)。**iOS だけ** —— `EdgeProbe.distance` は pt で
            // 詰めた値で、Android の木は px(30px ≈ 11dp は Flutter のタッチの遊び 18 に届かず、端でなくても動かない =
            // 早すぎる端の確定になる)
            // **上端(指を下へ)だけ**: 副作用(引っ張って更新)があるのは上端だけ(EdgeProbe の冒頭)。
            // **本物の指の送りだったときだけ**: inapp-boost モードの in-app の送り(Compose / Flutter はアクセシビリティの
            // scroll)は端で撃っても引っ張りにならず、確かめを本物の短いドラッグに替えると逆に引っ張って更新を走らせた
            // (E2EX-CMP の S0020 が inapp-boost でだけ赤 = 実測)。inapp-boost モードの印は primaryCaptureOmitsSystemUI
            // (そのモードでだけ立つ = 主ドライバが in-app)、XCUITest へ回った送りは本物の指
            let fingerSwipe = !primaryCaptureOmitsSystemUI || swipedViaXCUITest
            if !isAndroid, direction == .down, fingerSwipe, driver.reachedEdgeOnLastSwipe == nil,
               scrollingElement?.scrollActions == nil {
                lastFullSwipe = (keyboardClosedBeforeSwipe ?? settled.snapshot,
                                 path.map { vertical ? abs($0.toY - $0.fromY) : abs($0.toX - $0.fromX) })
            }
            // **ドライバが「もう端」と言えるなら、署名の2回不変を待たない**。
            // 位置を直接動かせる経路(Android の CDP・in-app の contentOffset)は
            // 「余地が無い」を**事実として**知っており、こちらの推測より強い。
            // 申告も上の「不変」と同じく、最後の変化から `edgeClaimGraceAfterMove` 経つまでは確定しない
            // (飛んだ直後の申告は、描き足す前の「今は余地が無い」でしかない)。確認の読みで木が
            // 変わっていたらループへ戻る
            // **false(= 確かに動かした)は署名より強い「動いた」**: 端へ飛ぶたびにセルが同じ座標に並ぶ
            // 画面(RN の FlatList)では、動いても型と座標の署名が変わらず「不変」に見える
            // XCUITest へ回った送りの後は、in-app の控え(前の送りの答え)を読まない
            let reported = swipedViaXCUITest ? nil : driver.reachedEdgeOnLastSwipe
            // **自前描画の枠つきの送りが「受け付けない」で返す端は、末尾側に限り本物の指で1回確かめる**: 内側の一覧が送りを受け付けない画面
            // (Flutter の折りたたみヘッダ・横向き)では途中でも同じ答えになり、動かないまま ✅ だった。先頭側は引っ張って更新が走るので確かめない
            if reported == true, direction == .up, !askedByFinger, redirectedTo == nil, typeDriver != nil, path != nil,
               framedSwipeUsesInAppAccessibilityScroll(viaXCUITest: viaXCUITest) {
                askedByFinger = true
                pathSwipeFallbackLatched = true
                graceRounds = min(graceRounds + 1, limit)
                logSearchNote("e\(rounds) edge-refused-in-app next=finger")
                continue
            }
            if reported == false {
                contentEverMoved = true
                movedSinceRedirect = redirectedTo != nil
                lastChangeAt = clock.now
                previous = nil
            }
            if reported == true {
                let confirm = try await settledSignature(phase: &phase)
                if !confirm.settled { sawUnsettled = true }
                declaredEdgeDeparture.record(step: step, before: keyboardClosedBeforeSwipe ?? settled.snapshot,
                                             after: confirm.snapshot, finger: direction)
                recordedSwipes = sentSwipes
                keyboardClosedBeforeSwipe = nil
                let confirmed = Self.edgeSignature(confirm.snapshot,
                                                   contentRegion: edgeContentRegion(step: step, in: confirm.snapshot), vertical: vertical)
                if confirmed == previous {
                    guard try await waitedForGrace() else { reachedEdge = true; break }
                    retryAfterGrace = true
                } else {
                    previous = confirmed
                    lastChangeAt = clock.now
                    contentEverMoved = true
                    movedSinceRedirect = redirectedTo != nil
                }
                carried = confirm
            }
        }
        // **前面を奪われていたなら、端に着いたとも ok とも言わない**(ランチャーの上を払って「端」と確定し、失敗が次の手まで出なかった)。
        // 木が変わらない = 端、は自アプリが前面に居る間だけ成り立つ。確かめるのは送り終えた後の1回だけ(scrollTo の打ち切りと同じ)
        // **始点の木が起こしたアプリのものでないとき**(送る前から前面を離れていた = Android の木はランチャー)は、起こしたアプリを基準に引く
        let leftBeforeStart = launchedBundleID.flatMap { launched in
            edgeBundleID.map { $0 != launched ? ($0, launched) : nil } ?? nil
        }
        let expectedBundleID = leftBeforeStart?.1 ?? edgeBundleID
        if sentSwipes > 0, let front = await frontAppIfSessionAppLeft(expectedBundleID, tree: lastEdgeTree, asksAppState: false) {
            let before = leftBeforeStart.map { " (the tree was already \($0.0), not \($0.1), when the swipes started)" } ?? ""
            return StepOutcome(status: failed(.notFound,
                "\(step.action ?? "scrollToEdge") stopped after \(sentSwipes) swipe(s): the app was not in the foreground"
                + " (\(front) was in front)\(before), so the swipes did not reach its list and the end of the list is not known"
                + FailureTextLayout.remedyLineCapitalizing(Self.bringBackAdvice(front: front))))
        }
        // 上限で抜けたら**端に着いたとは限らない**。黙って成功にすると
        // 「scrollToBottom したのに末尾が無い」の原因が読めなくなる
        var notes: [String] = []
        if !reachedEdge { notes.append("stopped at the limit of \(limit) (may not have reached the edge yet)") }
        if reachedEdge, sentSwipes > 0, !contentEverMoved {
            let aimed = step.scrollFrame != nil || step.scrollFrameRect != nil
            notes.append("the visible content did not move during \(sentSwipes) swipe(s) — the list was either already at"
                + " that edge, or the swipes did not reach a scrolling list"
                + (aimed ? "" : " (pass scrollFrame: to aim at the list)"))
        }
        // 申告でなく送って動かないことで端と確定した = 控えを外す
        if sentSwipes > 0, reachedEdge, !edgeByDeclaration, !redirectAreaLost { declaredEdgeDeparture.confirm(direction) }
        if reachedEdge, redirectAreaLost {
            notes.append("the scroll area the swipes were sent into can no longer be identified on screen, so the end of the"
                + " list is not confirmed (pass scrollFrame: to name the list)")
        }
        if edgeReportStale {
            notes.append(DeclaredEdgeDeparture.staleNote(finger: direction))
        } else if edgeFromDeclarationOnly {
            notes.append("took the edge from the scroll declaration alone — no swipe was sent to confirm it, so a collapsing header or"
                + " other scrolling the tree does not show may still be unscrolled")
        }
        if let note = pendingScrollFrameNote { notes.append(note) }
        if sentSwipes > 0 {
            noteModalGoneAfterPlainSend(before: edgeStartTree, after: lastEdgeTree, into: &notes)
            noteShrunkScrollFrame(writtenFrame, before: edgeStartTree, after: lastEdgeTree, direction: direction, into: &notes)
        }
        if viaXCUITest { notes.append("fell back to XCUITest") }
        if hintJumps > 0 { notes.append("\(hintJumps) long drag(s) from scroll hints") }
        if probes > 0 {
            noteCodesThisStep.insert(.edgeProbedGently)
            let why = probeFlush ? "the content came to rest flush with the edge of its frame"
                : probeEvidence.map { "the last swipe moved the content \(Int(saturating: $0.moved.rounded()))pt,"
                    + " short of \(Int(saturating: $0.travel.rounded()))pt" }
                    ?? (probeUnmoved ? "the last swipe changed the screen without moving the content" : "the last swipe stopped short")
            notes.append("confirmed the edge with \(probes) short drag(s) instead of full swipes (\(why))")
        }
        if sawUnsettled { note(.settleCapped, into: &notes) }
        return StepOutcome(status: .passed,
                           driverFallback: notes.isEmpty ? nil : notes.joined(separator: " / "))
    }

    // フリック(Shirates flickXxx 8種)。scrollableElement は持たず scrollFrame のセレクタ式
    // (nil = 画面全体)で表す。**repeat 回とも同じ座標を撃つ**(Shirates は容器を毎回測り直さない。
    // TestDriveSwipeExtension.kt 参照)。整定待ちは「swipe」アクションと同じ形で末尾に1回だけ
    // (ランナー側は /swipe を整定対象から外しているため)
    func executeDirectFlick(step: FlowStep, phase: inout PhaseAccumulator) async throws -> StepOutcome {
        var step = step
        let clock = ContinuousClock()
        guard let kind = FlickKind(rawValue: step.direction ?? "") else {
            return StepOutcome(status: .failed("unknown flick kind: \(step.direction ?? "")"))
        }
        let times = max(1, step.maxSwipes ?? 1)
        let durationSeconds = step.duration ?? tunables.defaultFlickDuration
        let intervalSeconds = step.intervalSeconds ?? tunables.defaultFlickInterval

        var path: FTSwipePath?
        var flickPickerNote: StepNote?
        var flickBefore: SnapshotResponse?
        if ScrollGeometry.coordinateScrollEnabled {
            // **枠は静止した木から取る**(キャッシュを迂回して2枚一致まで。settledSignature が phase へ計上する)。
            // 画面遷移の直後に撃つと、動いている最中か古い木の枠へ指を置いてリストが1pt も動かない
            // (Android の CMP / Flutter / RN で間欠。遷移のタップから約 0.5 秒後に撃って `top=row_01` のまま)
            let settled = try await settledSignature(phase: &phase)
            if settled.changed { noteCodesThisStep.insert(.settledBeforeGesture) }
            var snapshot = settled.snapshot; treeBeforeSendThisStep = snapshot
            flickBefore = snapshot
            step = await scrollFrameFromXCUITestTree(step, inApp: snapshot, vertical: kind.isVertical, phase: &phase)
            if let reopened = try await snapshotRevealingNamedFrame(step: step, in: snapshot, phase: &phase) {
                snapshot = reopened
                flickBefore = reopened
            }
            let container: FTRect?
            if let rect = step.scrollFrameRect {
                container = rect
                // **XCUITest の木で解いた枠(inapp-boost の型だけの指定)も軸の注記を言う**: 矩形の分岐は注記を計算せず、型だけの
                // `.scrollView` が全画面の縦の容器に当たったページャへの横の flick が、動かないのに注記なしの ✅ だった(xcuitest モードは注記が出る)。
                // 中身の並びは in-app の木の同じ枠の容器で見る(払う前の門で同じ枠の scrollable があると確かめ済み)
                if scrollFrameViaXCUITestTreeThisStep != nil, pendingScrollFrameNote == nil,
                   let inApp = DeclaredScrollEdge.scrollContainerElement(step: step, in: snapshot) {
                    pendingScrollFrameNote = Self.scrollFrameOtherAxisNote(inApp, in: snapshot, vertical: kind.isVertical)
                }
            } else if let locator = step.scrollFrame {
                // 払う軸に動けない先頭は、払う軸を申告する一致へ移す。移せないまま軸違いの枠を払う回と複数の一致は注記する
                // (`scrollContainer` と同じ注記。flick は払った後の前後比較をしないので、撃つ前の木で言えることを言う)
                let picked = ScrollFrameResolution.resolve(locator, in: snapshot, vertical: kind.isVertical)
                container = picked?.frame
                if let picked, pendingScrollFrameNote == nil {
                    pendingScrollFrameNote = Self.scrollFrameNote(picked, in: snapshot)
                        ?? Self.ambiguousScrollFrameNote(locator, picked: picked, in: snapshot)
                        ?? Self.scrollFrameOtherAxisNote(picked, in: snapshot, vertical: kind.isVertical)
                }
            } else {
                container = snapshot.screen
            }
            // **明示 scrollFrame が解決できないなら、ここで打ち切る(1本も振らない)**。
            // 黙って全画面スワイプへ退化させない(scroll/scrollToEdge と同じ理由)。
            // rect は常に解決済みなのでこの分岐に来ない
            if step.scrollFrame != nil, container == nil {
                noteCodesThisStep.insert(.scrollFrameMissing)
                return StepOutcome(status: failed(
                    .notFound,
                    Self.scrollFrameFailFastMessage(step, action: "flick", swipes: 0,
                                                    typeAdvice: Self.scrollFrameTypeAdvice(step, in: snapshot))))
            }
            // 名指しの容器が申告で別の軸にしか動かないなら撃たずに断る(scroll と同じ。撃つと項目を押す)
            if let refusal = Self.declaredOtherAxisRefusal(step: step, in: snapshot, vertical: kind.isVertical) {
                return StepOutcome(status: .failed("flick not sent: " + refusal))
            }
            if var container {
                path = namedOrFullFlickPath(kind, container: container, step: step, in: snapshot)
                // **名指しの容器に動かせる幅が無い**(margin で潰れた・画面の外等)なら全画面へ落とさず止める(scroll と同じ。DR-386)。
                // キーボードが隠しているだけなら閉じて作り直す
                if path == nil, let named = namedScrollFrameThisStep {
                    do {
                        (path, container, snapshot) = try await flickPathAfterClosingKeyboard(kind, named: named, container: container, step: step,
                                                                                              in: snapshot, phase: &phase)
                        flickBefore = snapshot
                    } catch let noRoom as ScrollFrameNoRoom {
                        return StepOutcome(status: .failed(noRoom.message(what: "flick")))
                    }
                }
                if let built = path {
                    let avoided = avoidingPickerWheelStart(try await clearingBottomGestureBand(built, frame: container, screen: snapshot.screen),
                                                           vertical: kind.isVertical, aim: container, in: snapshot.elements, screen: snapshot.screen)
                    path = avoided.path
                    flickPickerNote = avoided.note
                }
            }
        }

        var viaXCUITest = false
        if let path {
            for _ in 0..<times {
                if times > 1 {
                    let waitStart = clock.now
                    try await Task.sleep(for: .milliseconds(Int(intervalSeconds * 1000)))
                    phase.waitMs += DurationConversion.milliseconds(clock.now - waitStart)
                }
                // in-app の drag は自前描画だけ(それ以外は 501)ため、inapp-boost モードでは
                // typeDriver(XCUITest)へ回す(swipePointToPoint と同じ理由)
                if try await dragWithFallback(path: path, durationSeconds: durationSeconds,
                                              phase: &phase) {
                    viaXCUITest = true
                }
                notePickerStart(flickPickerNote)
            }
        } else {
            // 殺しスイッチ有効時、または領域を削りすぎて座標を作れないとき: 向き基準の汎用スワイプへ
            // 落ちる(scroll アクションが scrollPath nil のとき辿る経路と同じ考え方)
            // 木だけ渡す(キーボードの寄せは step を渡したときだけ = ここはホイールの始点だけ確かめる)
            if try await swipeWithFallback(kind.fingerDirection, guardingKeyboardIn: flickBefore, phase: &phase) { viaXCUITest = true }
        }
        let settledAfter = skippingSettle(step) ? nil : try await settledSignature(phase: &phase)
        if settledAfter != nil { carrySettledTreeToNextStep() }
        let settled = settledAfter?.settled ?? true
        var notes: [String] = []
        if let note = pendingScrollFrameNote { notes.append(note) }
        noteModalGoneAfterPlainSend(before: flickBefore, after: settledAfter?.snapshot, into: &notes)
        if let before = keyboardClosedBeforeSwipe ?? flickBefore, let after = settledAfter?.snapshot {
            declaredEdgeDeparture.record(step: step, before: before, after: after, finger: kind.fingerDirection)
        }
        if viaXCUITest { notes.append("fell back to XCUITest") }
        if !settled { note(.settleCapped, into: &notes) }
        return StepOutcome(status: .passed,
                           driverFallback: notes.isEmpty ? nil : notes.joined(separator: " / "))
    }

    /// 枠つきの払いが in-app のアクセシビリティの scroll で送られるか(inapp-boost モードの自前描画。XCUITest へ回る状態なら本物の指)
    func framedSwipeUsesInAppAccessibilityScroll(viaXCUITest: Bool) -> Bool {
        !isAndroid && primaryCaptureOmitsSystemUI && !viaXCUITest
            && !typeDriverGestures.contains("swipe") && uiFramework?.isSelfRendered == true
    }

    /// 払いの始点がブリッジ既定のまま(path も scrollFrame も無い)で、そこが全面を覆う押せる要素の上なら、撃ったうえで注記する
    /// (判定は `ScrollStartCover`。枠なしの scrollUp / swipe / scrollToEdge / scrollTo の探索が共通で通る)。
    /// 撃つと暗幕を押してボトムシートが閉じることがある(Android の View・CMP)一方、シートを閉じる払いを意図した書き方もあるので、
    /// 撃たずに断らない(誤った断りが出た = DR-249)。ステップの注記 1 つだけ(`pendingScrollFrameNote` の空きで 1 ステップ 1 回)。
    /// **Android だけ**(観測したのは Android・始点はブリッジ既定の点 = `androidDefaultSwipeStart`。iOS の既定の始点は別で、clickable も申告しない)
    func noteScrimStart(path: FTSwipePath?, step: FlowStep, in snapshot: SnapshotResponse,
                        finger: FTSwipeDirection, intent: FTSwipeIntent) {
        guard isAndroid, path == nil, step.scrollFrame == nil, step.scrollFrameRect == nil,
              pendingScrollFrameNote == nil else { return }
        let remedy = ScrollFrameRemedy(action: step.action, finger: finger)
        let start = ScrollStartCover.androidDefaultSwipeStart(finger: finger, intent: intent, screen: snapshot.screen)
        if let scrim = ScrollStartCover.coveringScrim(in: snapshot, at: start) {
            pendingScrollFrameNote = ScrollStartCover.startNote(name: TapTargetGeometry.describe(scrim),
                                                                hasList: ScrollStartCover.treeHasList(snapshot), remedy: remedy)
        } else if ScrollStartCover.startsOutsideFloatingWindow(in: snapshot, at: start) {
            pendingScrollFrameNote = ScrollStartCover.outsideWindowNote(hasList: ScrollStartCover.treeHasList(snapshot), remedy: remedy)
            // 判定の入力(申告された前面の窓の枠・画面・始点)を残す(測る口)
            trace(.floatingWindowStart, facts: [
                "window": StepTraceFormat.frame(snapshot.activeWindowFrame), "screen": StepTraceFormat.frame(snapshot.screen),
                "start": "\(StepTraceFormat.number(start.x.rounded())),\(StepTraceFormat.number(start.y.rounded()))",
            ])
        } else if let changing = ScrollStartCover.stateChangingElement(in: snapshot, at: start) {
            pendingScrollFrameNote = ScrollStartCover.stateChangeNote(name: TapTargetGeometry.describe(changing),
                                                                      actions: changing.stateActions ?? [],
                                                                      hasList: ScrollStartCover.treeHasList(snapshot), remedy: remedy)
        } else if finger == .left || finger == .right,
                  let row = ScrollStartCover.rowUnderHorizontalStart(in: snapshot, at: start) {
            pendingScrollFrameNote = ScrollStartCover.rowTapNote(name: TapTargetGeometry.describe(row), remedy: remedy)
        }
    }

    // **座標タップ**(`tap(x:y:)`)。要素解決を一切通さない = アプリが要素を1つも公開しない
    // 画面のための経路。**locator があるときはここへ来ない** —— セレクタで指せるなら常に
    // そちらを使う(FlowStep.x の宣言。用途を問わない規律)
    func executeDirectCoordinateTap(step: FlowStep, x: Double, y: Double,
                                    phase: inout PhaseAccumulator) async throws -> StepOutcome {
        let hold = step.duration ?? FlowStep.defaultTapHoldSeconds
        return try await executeCoordinateTouch(operation: "tap", x: x, y: y, phase: &phase) { driver in
            if hold > 0 {
                try await driver.press(x: x, y: y, duration: hold)
            } else {
                try await driver.tap(x: x, y: y)
            }
        }
    }

    /// **座標のダブルタップ**(`doubleTap(x:y:)`)。座標タップと同じ安全策を共有する。
    /// **`gestureActions` の対象未指定経路へ流さない**(x/y を見ず画面中心を撃つ)。
    /// **撃った後に整定を待つ**(セレクタ形・画面中心形の doubleTap = `performGesture` と揃える。
    /// ダブルタップはズーム等のアニメーションを起こすので、待たないと形によって次の解決が古い木を掴む)
    func executeDirectCoordinateDoubleTap(step: FlowStep, x: Double, y: Double,
                                          phase: inout PhaseAccumulator) async throws -> StepOutcome {
        let outcome = try await executeCoordinateTouch(operation: "doubleTap", x: x, y: y, phase: &phase) {
            try await $0.doubleTap(x: x, y: y)
        }
        let settled = skippingSettle(step) ? true : try await settledSignature(phase: &phase).settled
        guard !settled else { return outcome }
        var notes = outcome.driverFallback.map { [$0] } ?? []
        note(.settleCapped, into: &notes)
        return StepOutcome(status: outcome.status, driverFallback: notes.joined(separator: " / "))
    }

    /// 座標で撃つ操作(tap / press / doubleTap)の共通部。`fire` は撃つドライバを受ける。
    /// **画面の外の点は撃たずに断る**。木を読まない経路は負の座標だけ(`swipePointToPoint` と同じ = 正常系に往復を足さない。
    /// executor は直前の木を控えていない)、木を読む経路(iOS の inapp-boost の自前描画)は画面の大きさまで見る。
    /// 正の画面外は木を読まない経路では各ブリッジの判定に任せる(フレームワークで割れる = framework-differences FD-2.1)
    private func executeCoordinateTouch(operation: String, x: Double, y: Double, phase: inout PhaseAccumulator,
                                        fire: (AppDriver) async throws -> Void) async throws -> StepOutcome {
        if let refusal = Self.offscreenTouchPointRefusal(operation: operation, x: x, y: y, screen: nil) {
            return StepOutcome(status: .failed(refusal))
        }
        let clock = ContinuousClock()
        let start = clock.now
        var note: String?
        // **自前描画(か判定不明)のアプリで、木のどの要素も含まない点は最初から XCUITest で撃つ**。
        // in-app の合成タッチは要素の無い点で届いた確証が無く、Compose の Popup の「外側タップで閉じる」に
        // 届かないまま成功を返していた(実測: E2EX-CMP のメニュー。XCUITest では閉じる)
        if let td = typeDriver, uiFramework?.isSelfRendered != false {
            let snapshot = try await driver.snapshot()
            if let refusal = Self.offscreenTouchPointRefusal(operation: operation, x: x, y: y, screen: snapshot.screen) {
                return StepOutcome(status: .failed(refusal))
            }
            if !snapshot.elements.contains(where: { $0.frame.containsClosed(x: x, y: y) }) {
                try await fire(td)
                phase.actionMs += DurationConversion.milliseconds(clock.now - start)
                return StepOutcome(status: .passed,
                                   driverFallback: Self.joinNotes("sent via XCUITest (no element at this point in the tree)",
                                                                  td.lastActionNote))
            }
        }
        // 撃ったドライバの注記(XCUITest の押す前の待ちが上限で切れた等)を運ぶ
        var fired: AppDriver = driver
        do {
            try await fire(driver)
        } catch {
            // in-app は座標ジェスチャを持たない(501)。inapp-boost モードでは XCUITest へ回す
            guard DriverError.isBridgeIncapable(error), let td = typeDriver else { throw error }
            try await fire(td)
            fired = td
            note = "fell back to XCUITest"
        }
        phase.actionMs += DurationConversion.milliseconds(clock.now - start)
        return StepOutcome(status: .passed, driverFallback: Self.joinNotes(note, fired.lastActionNote))
    }

    /// 座標の tap / doubleTap の点が画面の外なら断る文。`screen` が nil なら負の座標と非有限だけ(`isDragPointOffScreen`)、
    /// あれば MCP・CLI・ライブ操作と同じ `TapTargetGeometry.isPointOnScreen`(半開区間 = 幅ちょうどは外。ft_batch の座標の手と
    /// 1:1 で書き換えられる行なので、同じ点の判定を MCP と割らない)
    static func offscreenTouchPointRefusal(operation: String, x: Double, y: Double, screen: FTRect?) -> String? {
        let outside = screen.map { !TapTargetGeometry.isPointOnScreen(x: x, y: y, screen: $0) }
            ?? TapTargetGeometry.isDragPointOffScreen(x: x, y: y, screen: nil)
        guard outside else { return nil }
        let size = screen.map { " (\(Int(saturating: $0.width))x\(Int(saturating: $0.height)))" } ?? ""
        return "\(operation): the point (\(x), \(y)) is outside the screen\(size), so nothing was sent."
            + " Use coordinates inside the screen"
    }

    /// 座標どうしのドラッグ(DSL の `swipePointToPoint` / ft_batch)。**撃つのは `dragWithFallback` だけ**
    /// (in-app の drag は UIKit/SwiftUI で 501。直に `driver.drag` を呼ぶと inapp-boost モードで XCUITest へ回らない)。
    /// 押してから動かすまでは 0.05 秒固定(長押しから始まる並べ替えは `gesture` の `.hold` で書く)
    func executeDirectPointToPoint(step: FlowStep, phase: inout PhaseAccumulator) async throws -> StepOutcome {
        guard let x = step.x, let y = step.y, let toX = step.toX, let toY = step.toY else {
            return StepOutcome(status: .failed("swipePointToPoint needs startX, startY, endX and endY"))
        }
        if let refusal = Self.offscreenDragPointRefusal(x: x, y: y, toX: toX, toY: toY, screen: nil) {
            return StepOutcome(status: .failed(refusal))
        }
        let clock = ContinuousClock()
        let start = clock.now
        let latchedBefore = dragFallbackLatched
        var startX = x
        var startY = y
        var bandNote: String?
        if let band = await driver.backGestureEdgeWidths(), band.bottom > 0 || band.left > 0 || band.right > 0 {
            let screen = try await snapshotForScrollFrame(phase: &phase).screen
            if let refusal = Self.offscreenDragPointRefusal(x: x, y: y, toX: toX, toY: toY, screen: screen) {
                return StepOutcome(status: .failed(refusal))
            }
            let cleared = ScrollGeometry.clearingBottomGestureBand(y: y, viewport: screen, bottom: band.bottom)
            startY = cleared.y
            if cleared.moved { bandNote = Self.bottomBandNote }
            let side = ScrollGeometry.clearingSideGestureBand(x: x, viewport: screen, left: band.left, right: band.right)
            startX = side.x
            if side.moved { bandNote = Self.joinNotes(bandNote, Self.sideBandNote) }
        }
        try await dragWithFallback(fromX: startX, fromY: startY, toX: toX, toY: toY, pressSeconds: FlowStep.defaultDragPressSeconds,
                                   durationSeconds: step.duration ?? tunables.defaultSwipeDuration)
        phase.actionMs += DurationConversion.milliseconds(clock.now - start)
        // 払いの尾(慣性)が止まるまで待つ(swipeBy と同じ整定。待たないと Android では次の tap が慣性に吸われる)
        var settleNotes: [String] = []
        if !(skippingSettle(step) ? true : try await settledSignature(phase: &phase).settled) {
            note(.settleCapped, into: &settleNotes)
        }
        return StepOutcome(status: .passed,
                           driverFallback: Self.joinNotes(
                               dragFallbackLatched && !latchedBefore ? "fell back to XCUITest" : nil, bandNote,
                               settleNotes.first))
    }

    /// 始点か終点が画面の外なら撃たずに断る文(判定は `TapTargetGeometry.isDragPointOffScreen`。縁ちょうどは内)。
    /// `screen` が nil の段は木を読まずに言える負の座標・非有限だけ、Android の帯の補正で木を読んだ段は画面の大きさまで見る
    static func offscreenDragPointRefusal(x: Double, y: Double, toX: Double, toY: Double, screen: FTRect?) -> String? {
        let size = screen.map { " (\(Int(saturating: $0.width))x\(Int(saturating: $0.height)))" } ?? ""
        for (label, px, py) in [("start", x, y), ("end", toX, toY)]
        where TapTargetGeometry.isDragPointOffScreen(x: px, y: py, screen: screen) {
            return "swipePointToPoint: the \(label) point (\(px), \(py)) is outside the screen\(size), so the drag would"
                + " not start or end on the screen and nothing was sent. Use coordinates inside the screen"
        }
        return nil
    }

    static let sideBandNote = "start point moved clear of the Android back-gesture band at the screen edge (a touch there is taken as back)"

    /// 始点を下端のジェスチャ帯の外へ寄せたときの注記(Android のジェスチャナビ。
    /// 帯の中から始めると OS のホーム・アプリ切替に取られてアプリが離脱する)
    static let bottomBandNote = "start point moved above the Android bottom gesture band (home / app switch)"

    /// swipeBy が Android の戻るジェスチャの帯幅を読めず、帯を除かずに払った回の注記
    static let backGestureBandUnreadNote = "could not read the Android back-gesture band (dumpsys of SystemUI), so the drag"
        + " was not kept out of it — a drag that starts or ends at a screen edge can be taken as back"

    /// 要素を押す点を下端のジェスチャ帯の外へ寄せたときの注記(タップ・長押し・ダブルタップ)
    public static let bottomBandTapNote = "touched the part of the element above the Android bottom gesture band"
        + " (its centre is inside the band, where a touch can go to home / app switch)"

    /// 要素が丸ごと下端のジェスチャ帯の中にあり、寄せずに中心を押したときの注記(警告。断らない)
    static func bottomBandWholeTapNote(bandTopY: Double) -> String {
        "the element lies entirely inside the Android bottom gesture band (y >= \(Int(saturating: bandTopY.rounded())) px)"
            + " and its centre inside the band was touched: a touch there can be taken by the system back / home gesture."
            + " Check the result of the touch, or bring the element above the band before touching it"
    }

    /// 押す点を下端のジェスチャ帯の外へ寄せた y(寄せなければ nil)。判定は `BottomGestureBandTap`(MCP と共有)
    func bottomBandTapY(for frame: FTRect, screen: FTRect) async -> Double? {
        await BottomGestureBandTap.tapY(for: frame, screen: screen, isAndroid: isAndroid, driver: driver)
    }

    /// 要素が丸ごと下端の帯の中なら警告の注記(寄せられない = 押し方は変えない。ref で押す経路の撃つ前の守りを残すため、
    /// `bandClearedTap` には載せず呼び手が注記として足す)
    func bottomBandWholeAdvisory(for frame: FTRect, screen: FTRect) async -> String? {
        guard case .entirelyInBand(let top)? = await BottomGestureBandTap.placement(
            for: frame, screen: screen, isAndroid: isAndroid, driver: driver) else { return nil }
        return Self.bottomBandWholeTapNote(bandTopY: top)
    }

    // ピンチ・ダブルタップ・相対ドラッグ(斜め可)の**対象未指定版** = 画面全体を対象にする。
    // ロケータ付きは下の switch(要素解決・ヒール・スクロール探索にそのまま乗せるため)で、
    // 対象の決め方以外は performGesture に集約してある
    func executeDirectUntargetedGesture(_ action: String, step: FlowStep,
                                        phase: inout PhaseAccumulator) async throws -> StepOutcome {
        let snapshot = try await snapshotForScrollFrame(phase: &phase)
        // **ピンチだけは領域を絞る** —— 指の2点が別々のものに載るとパンに化ける
        // (理由と実測は PinchRegion)。doubleTap は中心を叩くだけ・swipeBy は比率の基準が
        // 変わるので絞らない。Android は領域の短辺から指の幅を決めるので渡さない
        // キーボードが出ていればその上だけ(`PinchRegion.area(in:)` = MCP と同じ。キーの上の指は欄の文字を消す)
        let picked = PinchRegion.area(in: snapshot)
        let area = !isAndroid && ["pinchOut", "pinchIn"].contains(action)
            && (picked.narrowed || picked.region != snapshot.screen) ? picked.region : nil
        let outcome = try await performGesture(
            action, step: step, target: area ?? snapshot.screen, identifier: nil,
            viewport: snapshot.screen, safeAreaTop: snapshot.safeAreaTop, phase: &phase)
        guard area != nil else { return outcome }
        return StepOutcome(status: outcome.status, driverFallback: Self.joinNotes(
            outcome.driverFallback,
            "pinched the middle of the screen so both fingers stay on the same thing"))
    }

    // 要素が見つかるまでスクロール(見つかったら成功。操作はしない)
    func executeDirectScrollTo(step: FlowStep, phase: inout PhaseAccumulator) async throws -> StepOutcome {
        let result = try await runScrollSearch(step: step, phase: &phase)
        let note = recordedScrollSearchNote(result, scrollFrameNote: pendingScrollFrameNote)
        guard result.found else {
            // 複数一致・払う軸と違う軸などの scrollFrame の申告は、失敗文にも載せる(成功の注記と同じ事実。直す手がかりがここにしか無い)
            let why = pendingScrollFrameNote.map { " (\($0))" } ?? ""
            if ScrollSearchVerdict.searchStoppedWithoutLooking(result) {
                return StepOutcome(status: failedWithoutKind(FailureTextLayout.addingToFact(why, to: await scrollSearchFailureMessage(step, result))))
            }
            return StepOutcome(status: failed(.notFound, FailureTextLayout.addingToFact(why, to: await scrollSearchFailureMessage(step, result))))
        }
        resolvedElementThisStep = result.element
        if let fallback = result.fallback {
            return StepOutcome(status: .passedViaFallback(fallback), driverFallback: note)
        }
        return StepOutcome(status: .passed, driverFallback: note)
    }

    /// **ロケータなしの type / clearInput / pressEnter は焦点の欄へ撃つ** —— Android で前面が起こしたアプリでなければ
    /// 注記 `ref-less-input-on-other-app` を立てる(撃つ。断らない = 新しい検知は警告から。基準の `launchedBundleID` は
    /// openURL やアプリ内のリンクで別のアプリへ移っても残るので、断ると正しいシナリオを赤にする)。
    /// 判定は MCP(こちらは断る)と共有の `PreFireGuard.refLessInputBlocked`。聞くのは Android の前面のアプリ名だけ
    /// (dumpsys 1回。Emulator で約 30ms)。起こしていない(home / アプリ切替の後)ときは聞かない。
    /// シェード・ロック画面の下は前面のアプリ名が下のアプリのままなので、シェードの焦点とキーガードも聞く(MCP と同じ材料)
    func noteRefLessInputOnOtherApp() async {
        guard isAndroid, let launched = launchedBundleID else { return }
        var facts = ForegroundFacts(launched: launched, sessionBundleID: launched)
        facts.front = await ForegroundState.frontProbe(driver)
        facts.shadeHoldsInputFocus = await driver.systemUIHoldsInputFocus()
        if facts.shadeHoldsInputFocus.value == true { facts.keyguardShowing = await ForegroundState.keyguardProbe(driver) }
        if PreFireGuard.refLessInputBlocked(by: ForegroundState.judge(facts)) {
            noteCodesThisStep.insert(.refLessInputOnOtherApp)
        }
    }

    /// iOS の swipe 系の操作が通った直後に SpringBoard の覆いが前面へ出ていたら注記 `cover-opened-by-swipe` を立てる(合否は変えない・
    /// 何も撃ち返さない)。照会は `systemUICovering`(セッションを触らない読み取り)の1往復。答えられない・失敗は何も言わない
    func noteCoverOpenedBySwipe(action: String) async {
        guard !isAndroid, Self.coverProbeActions.contains(action) else { return }
        if case .value(let surface) = await ForegroundState.coveringProbe(driver), surface != nil {
            noteCodesThisStep.insert(.coverOpenedBySwipe)
        }
    }

    static let coverProbeActions: Set<String> = ["swipe", "swipeBy", "swipeElementToElement"]

    // ロケータ指定のない type はフォーカス中の要素へ送る(直前の tap でフォーカスした欄など)。
    // ref: nil = ブリッジがフォーカス中要素へ入力(iOS/Android とも)。ロケータ解決を挟まない。
    func executeDirectUnfocusedType(step: FlowStep, phase: inout PhaseAccumulator) async throws -> StepOutcome {
        var clearedContent = false
        let outcome: StepOutcome
        do {
            // 送り直した回の欄は空なので、前の回が中身を消した事実は別に持つ
            var clearedEarlier = false
            defer { clearedContent = clearedContent || clearedEarlier }
            outcome = try await sendingToFocusedField(phase: &phase) {
                clearedEarlier = clearedEarlier || clearedContent
                clearedContent = false
                return try await unfocusedTypeBody(step: step, clearedContent: &clearedContent, phase: &$0)
            }
        } catch {
            // 言い換えが先(本文を差し替えるので、後だと消した事実が落ちる)
            let refusal = Self.unfocusedTypeRefusalInDSLTerms(error)
            throw clearedContent ? Self.notingClearedContent(refusal) : refusal
        }
        guard clearedContent, case .failed(let message) = outcome.status else { return outcome }
        return StepOutcome(status: .failed(TypeReadback.notingClearedContent(message)))
    }

    /// `clearedContent` は `executeTypeCase` と同じ意味(replace の消去が中身のあった欄を消した)
    private func unfocusedTypeBody(step: FlowStep, clearedContent: inout Bool,
                                   phase: inout PhaseAccumulator) async throws -> StepOutcome {
        await noteRefLessInputOnOtherApp()
        let clock = ContinuousClock()
        // **replace はここでも型の有無に関わらず効かせる**(下の clearInput ロケータなし版と
        // 同じヘルパを通す)。ここで見落とすと `type(text, replace: true)` だけ無言で追記に戻る
        var replaceFallbackNote: String?
        replaceClearSkippedFocusedField = nil
        var joinsReplaceClear = false
        let text = step.text ?? ""
        if step.replace == true {
            let skipsWhenEmpty = ReplaceClearSkip.allows(profile: fastReplace, step: step.fastReplace, text: text)
            var clearTarget: ElementInfo?
            let clearOutcome: ClearOutcome
            var emptyRefusal: Error?
            let joins: (ElementInfo, SnapshotResponse) -> Bool = { [driver, fastReplace, clearsBeforeTyping] field, tree in
                let answer = !clearsBeforeTyping && ReplaceClearSkip.joinsClear(profile: fastReplace, step: step.fastReplace, text: text,
                                                         field: field, in: tree, named: false, driver: driver)
                joinsReplaceClear = answer
                return answer
            }
            do {
                clearOutcome = try await adoptingClearedField { try await performClearInputFocused(
                    phase: &phase, skipsWhenEmpty: skipsWhenEmpty, joinsClear: joins, onTarget: { clearTarget = $0; self.typedTextMemory.clearedField = $0 }) }
            } catch where UnemptiedFieldAppend.isEmptyRefusal(error) {
                emptyRefusal = error
                clearOutcome = .unemptied("\(error)")
            }
            switch clearOutcome {
            case .cleared(let fallback, _):
                replaceFallbackNote = fallback
                clearedContent = replaceClearSkippedFocusedField == nil
                    && clearTarget.map { !TypeReadback.normalizedValue(of: $0).isEmpty } == true
            case .failed(let message):
                return StepOutcome(status: .failed(message))
            case .unemptied(let message):
                if let outcome = try await typeOnceIntoUnemptied(before: clearTarget, reader: driver,
                                                                 runnerRefused: emptyRefusal != nil, text: text,
                                                                 clearFailure: message, phase: &phase) {
                    if !step.skipsSettle {
                        pendingTypeKeyboard = TypeKeyboardMark(keyboardBefore: nil, endedWithNewline: false, followsFieldTap: false)
                    }
                    return outcome
                }
                if let emptyRefusal { throw emptyRefusal }
                return StepOutcome(status: .failed(message))
            }
        }
        // **消去を省いた回の安全網**(`ReplaceClearSkip`。失敗経路だけ): 打った後に `reader` で1回読み返し、打った文字列のほかの中身があれば
        // 消してから全文を打ち直す(1回まで)。`locate` = 読み返しで欄を引く規則・`clearAgain` = 消す手(欄の引き方が経路で違う)
        func netAfterSkippedClear(reader: AppDriver, locate: @escaping (SnapshotResponse) -> ElementInfo?,
                                  clearAgain: (SnapshotResponse, ElementInfo) async throws -> String?) async throws -> String? {
            guard replaceClearSkippedFocusedField != nil else { return nil }
            guard case .extra(let readSnapshot, let readField) = await readSkippedClear(
                reader: reader, locate: locate, text: text, phase: &phase) else { return nil }
            if let failure = try await clearAgain(readSnapshot, readField) { return failure }
            return try await retypeAfterSkippedClear(reader: reader, locate: locate, text: text, phase: &phase)
        }
        // **`tap(入力欄)` → `type("文字列")` を成立させる**(Shirates 伝統の書き方)。
        // Android の入力欄は容器(TextInputLayout)と中身(TextInputEditText)に分かれ、
        // **id は容器側に付くことが多い** —— 容器を叩いても入力フォーカスは中身へ移らないので、
        // 素直に書くと次の type が「フォーカスが無い」で落ちていた。
        // **払うのは tap の直後だけ**(木を1枚読む)。自動フォーカスに任せる書き方や、
        // pressEnter で欄を移った直後の type は読み足さない。
        // 改行入りは typeDriver があるとき(inapp-boost)だけ XCUITest へ回り ref の体系が別なので触らない。typeDriver が無い構成
        // (Android・xcuitest モード)は主ドライバの ref のまま打てるので通す(通さないと焦点の残った前の欄へ改行つきで入る)
        // 直前に叩いた欄は tap だけでなく、hideKeyboard を挟んだ直前の type / clearInput の欄も含む(`tapTargetBeforeThisStep`)
        if let tapped = tapTargetBeforeThisStep, typeDriver == nil || !text.contains("\n"),
           let recovered = try await retypeTargetIfUnfocused(after: tapped, phase: &phase) {
            // retypeTargetIfUnfocused が撮った撮り直し後の snapshot の keyboardFrame
            // (= 打つ前の状態。retypeRescueKeyboardFrame の doc)
            let keyboardBefore = retypeRescueKeyboardFrame
            let start = clock.now
            do {
                try await TypeClearFirstScope.typing(clearFirst: joinsReplaceClear, replacing: step.replace == true, with: driver) {
                    try await driver.type(ref: recovered.ref, text: text)
                }
            } catch where typeDriver != nil && DriverError.isTextInputFallback(error) {
                // typeDriver がある = inapp-boost モードで主ドライバは in-app。その 409 は「打たずに断った」(焦点が別の欄・受け口が無い・
                // 挿入の失敗・キーウィンドウが無い)で、どれかは文言に入れない(検知の入力から決まらない)。**xcuitest モードの 409 は
                // セッション消失**(`SessionRecoveryDriver`)なので捕まえない。ブリッジの文言は「ref を渡せ」(MCP の語彙)で DSL では
                // 従えないので載せない。叩きは届いていることがあるので撃ち直さない。Flutter の SearchAnchor は叩くと検索欄を新しい層に開き、
                // 閉じる前の木に残った古いバーの欄を救済が選ぶ(焦点を申告しない木では見分けられない)
                phase.actionMs += DurationConversion.milliseconds(clock.now - start)
                clearedContent = false   // 文言が自分で言う
                return StepOutcome(status: failed(.driverError,
                    Self.rescuedTypeRefusalMessage(aimedAt: TapTargetGeometry.describe(recovered))
                        + (replaceFallbackNote.map { " (before this, replace: true cleared the focused field: \($0))" }
                            ?? (replaceClearSkippedFocusedField != nil
                                ? " (replace: true skipped clearing because the field read as empty)"
                                : step.replace == true ? " (before this, replace: true cleared the focused field)" : ""))))
            }
            phase.actionMs += DurationConversion.milliseconds(clock.now - start)
            let bridgeNote = driver.lastActionNote
            // 文言は動的(入れた先を名指しする)のでコードだけ立てる
            // —— 外側の execute が collectedNotes() で拾う(StepOutcome.notes の doc)
            noteCodesThisStep.insert(.typeFocusRecovered)
            // ロケータ有り type(case "type")と同じ読み返し規律: in-app は「200 が返った = 入った」
            // を保証しない。**ここには actingDriver が無い**(この分岐はロケータ解決前の早期
            // return で、フォールバックドライバの選定を通らない)ので driver で判定する。
            // recovered は retypeTargetIfUnfocused が撮った撮り直し後のスナップショット由来
            // なので、その時点の値をそのまま「撃つ前の値」として使ってよい(clearInput 等の
            // 反映も込み)
            if !driver.verifiesTypedText, TypeReadback.isTextInput(recovered) {
                let existingValue = TypeReadback.normalizedValue(of: recovered)
                if let failure = try await verifyTypedText(driver, element: recovered,
                                                            expected: existingValue + text,
                                                            typedOnly: text, consumptionBaseline: retypeRescueTreeBefore,
                                                            phase: &phase) {
                    return StepOutcome(status: .failed(failure))
                }
            }
            let recoveredPrior = TypedInputCheck.Prior(
                target: recovered, priorValue: TypeReadback.normalizedValue(of: recovered), replace: false,
                // 打つ前の木(撮り直し後)= 途中に改行のある text の誤配の検知(`newlineMisdelivery`)が他の欄の変化を比べる相手。
                // recovered も同じ木から引いたので焦点の有無は変わらない
                treeBefore: retypeRescueTreeBefore)
            if let failure = await typedInputFailure(driver, prior: recoveredPrior, text: text, phase: &phase) {
                return StepOutcome(status: .failed(failure))
            }
            if let failure = try await netAfterSkippedClear(
                reader: driver, locate: { TypeReadback.match(of: recovered, in: $0.elements) },
                clearAgain: { _, readField in try await self.emptyReadField(readField, trackedFrom: recovered, reader: driver)
                }) {
                return StepOutcome(status: .failed(failure))
            }
            if step.replace != true,
               let failure = await appendOverwriteFailure(reader: driver, before: recovered, text: text, phase: &phase) {
                return StepOutcome(status: .failed(failure))
            }
            // ロケータ有り type(case "type")と同じ判定(TypeKeyboardMark.keyboardBefore の doc)。
            // 「打った後」はここでは読まない —— 次のロケータ操作が解決のために撮る最初の
            // 木で比べる(ブリッジに依存しない)
            if !step.skipsSettle {
                pendingTypeKeyboard = TypeKeyboardMark(keyboardBefore: keyboardBefore, endedWithNewline: text.hasSuffix("\n"),
                                                       followsFieldTap: false)
            }
            // 改行(IME アクション)で焦点は次の欄へ移りうる = 下の通常経路と同じく叩いた欄を覚えたままにしない
            if text.contains("\n") { lastTapTarget = nil; lastTypedField = nil }
            return StepOutcome(status: .passed,
                               driverFallback: Self.joinNotes(replaceFallbackNote,
                                   "typed into \(TapTargetGeometry.describe(recovered))"
                                       + " (the tree showed no focused field, so it went to the field touched last)", bridgeNote))
        }
        // ロケータ有り type(下記 case "type")と同じ規則: "\n" を含むときだけ
        // typeDriver(XCUITest)へ回し、iOS の Return キー既定挙動に揃える(理由は同 case のコメント参照)。
        // **tap の直後なら、先に焦点が立つのを待つ**(pressEnter と同じ待ち)。この経路は焦点救済
        // (上の retypeTargetIfUnfocused)も読み返しも通らず、Return で即確定するので打ち直せない ——
        // E2E-RN で tap(#field_single) → type("pqr\n") が "pq" で確定した(tap が速くなった v110 以降に初出)。
        // 焦点が既に立っていれば 1 枚読むだけで抜ける
        var focusNote: String?
        if text.contains("\n"), typeDriver != nil, lastTapTarget != nil {
            focusNote = try await awaitFocusBeforeKeyInput("type", phase: &phase)
        }
        // 事後の照合の「打つ前」: 前の数が要る形(iOS の非 ASCII)だけ打つ直前に木を1枚読む(`TypedInputCheck.Prior(focusedIn:)`)
        let typedPrior = await focusedPriorForTyping(driver, text: text, phase: &phase)
        // 追記が置き換えになったかの判定(`AppendOverwrite`)の「打つ前の欄」。明示の replace: false だけ木を1枚読む
        var appendBefore: ElementInfo?
        if step.replace == false {
            let readStart = clock.now
            let before = try? await driver.snapshot(bypassingCache: driver.supportsCacheBypass)
            phase.snapshotMs += DurationConversion.milliseconds(clock.now - readStart)
            let focused = before?.elements.filter { $0.focused == true } ?? []
            if focused.count == 1 { appendBefore = focused[0] }
        }
        let start = clock.now
        // ブリッジが type の応答に載せた注記(末尾が欄に残らなかった等)は打った直後にこのステップで読む。読まないと、Android の
        // ドライバは読むまで持ち越すので次の操作(tap)の説明に付き、次が検証なら消える(40周目 phys F1・F2)
        let bridgeNote: String?
        // 消去を任せた回の driver は XCUITest ランナー = typeDriver へ回さない(回すと前の中身を見ずに追記する)
        if text.contains("\n"), !joinsReplaceClear, let td = typeDriver {
            try await td.type(ref: nil, text: text)
            bridgeNote = td.lastActionNote
        } else {
            try await TypeClearFirstScope.typing(clearFirst: joinsReplaceClear, replacing: step.replace == true, with: driver) { try await driver.type(ref: nil, text: text) }
            bridgeNote = driver.lastActionNote
        }
        phase.actionMs += DurationConversion.milliseconds(clock.now - start)
        if let failure = await typedInputFailure(driver, prior: typedPrior, text: text, phase: &phase) {
            return StepOutcome(status: .failed(failure))
        }
        if let skipped = replaceClearSkippedFocusedField {
            if let failure = try await netAfterSkippedClear(
                reader: driver, locate: { TypeReadback.match(of: skipped, in: $0.elements) },
                clearAgain: { readSnapshot, readField in
                    // 焦点が次の欄へ進んでいたら(打つと自動で進む画面)、焦点の欄を消すと別の欄の値を失う
                    if readField.focused != true, readSnapshot.elements.contains(where: { $0.focused == true }) {
                        return try await self.emptyReadField(readField, trackedFrom: skipped, reader: driver)
                    }
                    switch try await self.performClearInputFocused(phase: &phase) {
                    case .failed(let message), .unemptied(let message): return message
                    case .cleared: return nil
                    }
                }) {
                return StepOutcome(status: .failed(failure))
            }
        }
        if let failure = await appendOverwriteFailure(reader: driver, before: appendBefore, text: text, phase: &phase) {
            return StepOutcome(status: .failed(failure))
        }
        // **改行(IME アクション)で焦点は次の欄へ移りうる** —— 叩いた欄を覚えたままだと、続くロケータなしの type が
        // 「焦点が木に無い」(次の欄がキーボードの下)を救済の対象と読んで、叩いた欄(移る前の欄)へ打つ
        if text.contains("\n") { lastTapTarget = nil; lastTypedField = nil }
        else if isAndroid, !text.isEmpty {
            // 改行を含む打鍵は IME アクションで焦点が移りうるので見ない。1枚読むのは Android の改行なしの打鍵だけ
            let readStart = clock.now
            if let after = try? await driver.snapshot(bypassingCache: driver.supportsCacheBypass) {
                phase.snapshotMs += DurationConversion.milliseconds(clock.now - readStart)
                // Android の改行を含まない ref 無しの type の注記は、注入器が焦点の欄を読み返せた後にだけ付く(`InputInjector` の `truncationNote` / `noKeyboardInputNote` / `offKeyboardNote`)= 焦点の欄を掴めている。
                // 並べると「読み返した」と「どこにも行っていないかも」が同じ行で矛盾する(41周目 phys F1)
                if bridgeNote == nil, TypeFocusConfirmation.verdict(after) != .reported {
                    noteCodesThisStep.insert(.typeFocusNotReported)
                }
            }
        }
        return StepOutcome(status: .passed, driverFallback: Self.joinNotes(replaceFallbackNote, focusNote, bridgeNote))
    }

    /// 焦点救済で選んだ欄への type を in-app ブリッジが 409 で断ったときの失敗文。
    /// **直前の操作を tap と決めない**(救済の入力は hideKeyboard を挟んだ直前の type / clearInput の欄でもある。成功の注記と同じ言い方)
    static func rescuedTypeRefusalMessage(aimedAt target: String) -> String {
        "did not type: the tree reported no focused field, so the text was aimed at the field touched last,"
            + " \(target), but the in-app bridge refused to type into it (HTTP 409) and nothing was typed."
            + " If the last operation opened a new input (a search field that opens over the screen), point at"
            + " that field with a selector: type(\"<selector of the opened field>\", …)"
    }

    // pressEnter もロケータを持たない(フォーカス中の入力欄への Enter 押下)ので、type(ref: nil)
    // と同じ理由でロケータ解決を挟まない。409(inapp が Compose 以外の入力欄/フォーカス無しで
    // 出す。InAppBridge.handlePressEnter 参照)は type のロケータ版と同じ形で
    // typeDriver(xcuitest)へフォールバックする(判定は DriverError.isTextInputFallback)
    /// フォーカス中の欄への操作を 409 で断られ、引き受け直す相手も無いときの失敗文。構成の事実だけを言う
    /// (Android に in-app / XCUITest ブリッジは無い)。clearInput の同じ経路も共有する
    static func focusedFieldRefusal(_ operation: String, isAndroid: Bool) -> String {
        isAndroid
            ? "the Android bridge refused to \(operation) the focused field (HTTP 409)"
            : "the in-app bridge refused to \(operation) the focused field (HTTP 409), and no XCUITest bridge is available to retry"
    }

    static let retypeAfterLeftover = FailureTextLayout.remedyLine("Tap the field, type the text again, then press Enter."
        + " If Enter is meant for the field that has focus now, tap that field first, then press Enter.")

    /// 409 の後の対処。**このシナリオが対象アプリを止めたままなら、欄をタップしろとは言わない**(アプリが居ないので従えない)
    static func pressEnterRefusalAdvice(isAndroid: Bool, stopped: Bool, stoppedCommand: String?,
                                        multiLineNotInTree: Bool) -> String {
        if multiLineNotInTree {
            return " — the focused field makes a new line on Enter, but the keyboard squeezed it out of the accessibility tree,"
                + " and a key event Enter sent to such a field can move focus elsewhere instead of adding the line, so it was not sent."
                + FailureTextLayout.remedyLine("Close the keyboard (hideKeyboard()) and type the whole value into the named field, with the"
                    + " newline inside the text, not at its end: type(\"<field>\", \"first line\\nsecond line\"). Pressing Enter again"
                    + " fails the same way while the keyboard squeezes the field out.")
        }
        if stopped {
            return " — the app under test was stopped by this scenario (\(stoppedCommand ?? "terminateApp")()), so no field has input focus."
                + FailureTextLayout.remedyLine("\(StoppedAppAdvice.startAgain(afterStopping: stoppedCommand)) before pressing Enter.")
        }
        return isAndroid
            ? " — no field has input focus, or the focused field's input connection is closed (Flutter"
                + " closes it after an Enter), so nothing would receive it"
                + FailureTextLayout.remedyLine("Tap the field before pressing Enter again.")
            : ""
    }

    /// `forHideKeyboard`: 焦点の欄の Enter が改行を入れるとブリッジが断った(`DriverError.returnKeyInsertsLine`)ら XCUITest へ回さずに投げ返す
    func executeDirectPressEnter(forHideKeyboard: Bool, phase: inout PhaseAccumulator) async throws -> StepOutcome {
        await noteRefLessInputOnOtherApp()
        let clock = ContinuousClock()
        let focusNote = try await awaitFocusBeforeKeyInput("pressEnter", phase: &phase)
        // Enter はキーボードを正当に閉じうる = 改行で終わった type と同じ扱い。直前の type の出現待ちが残ったままだと、
        // 次のロケータ操作が閉じたキーボードの戻りを待ち切り(約3秒)、事実と違う keyboard-not-shown-after-type を立てる
        pendingTypeKeyboard?.endedWithNewline = true
        let start = clock.now
        do {
            try await driver.pressEnter()
        } catch {
            if case DriverError.returnKeyInsertsLine = error {
                if forHideKeyboard { throw error }
                // 焦点はある(ブリッジが焦点の欄のリターンキーを読んだ)= 「欄を先に叩け」の案内へ落とさない
                if typeDriver == nil {
                    phase.actionMs += DurationConversion.milliseconds(clock.now - start)
                    return StepOutcome(status: failed(.argumentRejected, "Enter was not pressed: the focused Flutter text field's return"
                        + " key is the default (↵), which has no input action the in-app bridge can fire; nothing was sent. To press the"
                        + " real Enter key (it inserts a new line in a multi-line field), run with an iosMode: \"xcuitest\" run profile"),
                                       driverFallback: focusNote)
                }
            }
            guard DriverError.isTextInputFallback(error) else { throw error }
            guard let td = typeDriver else {
                // Android の 409 は「焦点の欄が無い・欄の入力の接続が閉じている」(Flutter は Enter の後に接続を閉じる = OI-163 ⑬)
                // home() / back() でアプリを出た後なら「欄をタップし直せ」でなく前面に無いことを言う
                let left = appUnderTestStopped ? nil : await lockOrLeftForegroundHint(lastTreeThisStep ?? treeBeforeSendThisStep)
                return StepOutcome(status: .failed(Self.focusedFieldRefusal("press Enter in", isAndroid: isAndroid)
                    + (left ?? Self.pressEnterRefusalAdvice(isAndroid: isAndroid, stopped: appUnderTestStopped,
                                                            stoppedCommand: appUnderTestStoppedCommand,
                                                            multiLineNotInTree: DriverError.isMultiLineNotInTreeRefusal(error)))))
            }
            try await td.pressEnter()
            phase.actionMs += DurationConversion.milliseconds(clock.now - start)
            return StepOutcome(status: .passed,
                               driverFallback: Self.joinNotes(focusNote, "fell back to XCUITest", td.lastActionNote))
        }
        phase.actionMs += DurationConversion.milliseconds(clock.now - start)
        // ドライバが Enter をどう送ったかの事実(Android = 木に無い欄へキーイベントで送った等・iOS の XCUITest = 静止の待ちが上限で切れた)。
        // どちらのドライバも pressEnter の始まりで前の操作の注記を消すので、読むのはこの Enter の注記だけ
        var enterNote = driver.lastActionNote
        if let note = enterNote, BridgeMeasurementNote.isTraceOnly(note) {
            trace(.pressEnterFocus, facts: ["note": note])
            enterNote = nil
        }
        return StepOutcome(status: .passed, driverFallback: Self.joinNotes(focusNote, enterNote))
    }

    // hideKeyboard もロケータを持たない。Android はブリッジ(出ているときだけ戻るキー)、iOS は入力欄の外を叩く
    // (executeIOSHideKeyboard。iOS のブリッジは 501 のまま撃たない)
    func executeDirectHideKeyboard(step: FlowStep, phase: inout PhaseAccumulator) async throws -> StepOutcome {
        // **直前の type のキーボードが出るのを先に待つ**: type はキーボードの表示を待たずに返るので、すぐ閉じに行くと
        // 「まだ出ていない = 閉じるものが無い」で何もせずに返り、その後に出たキーボードが次の back() を飲む
        // (E2EY-RN の Android の戻るの横取り S0040: back が「画面が変わらない」で赤)
        if pendingTypeKeyboard != nil {
            _ = try await consumePendingTypeKeyboardCheck(try await freshSnapshot(.afterOwnMove), phase: &phase)
        }
        if !isAndroid { return try await executeIOSHideKeyboard(step: step, phase: &phase) }
        let clock = ContinuousClock()
        let start = clock.now
        // Android はドライバが出ているかを確かめてから送る = 送らなかった事実を印で返す(MCP が「送らなかった」と言う)
        hideKeyboardFoundNoKeyboard = !(try await driver.hideKeyboardIfShown())
        phase.actionMs += DurationConversion.milliseconds(clock.now - start)
        // 木からキーボードが消えるのを待つのは次のロケータ操作の解決(pendingHideKeyboardWait の doc)。
        // **何も送らなかった回も立てる** —— dumpsys が「出ていない」と答えても木はキーボードを数秒残す(doc の実測の形そのもの)。
        // 木にキーボードが無ければ費用はゼロ
        if isAndroid, !step.skipsSettle {
            pendingHideKeyboardWait = step.timeout ?? tunables.defaultTimeout
        }
        return StepOutcome(status: .passed)
    }

    /// **iOS の hideKeyboard はキーボードの上の空きを叩く**(ブリッジに依らない = 座標のタップだけ。ユーザー決定)。
    /// iOS には閉じる共通の手段が無い(`KeyboardDismissPoint` の doc)。叩く点はキーボードの上を下から上へ走査した空き
    /// (`KeyboardDismissPoint.candidates`。押せる部品が木に無い点)で、**木に載らないもの(キーボード・ステータスバー・
    /// トースト等の別のウィンドウ)の上でないとブリッジの当たり判定で確かめた点**(`AppDriver.tapProbe` = in-app だけが答える。
    /// 答えないブリッジは木だけで決め、木に載る最も上の要素より上は叩かない)。見つからなければ待って撮り直す(トーストが消えれば空きが出る)。
    /// 上限 = 検証の既定の待ち。叩いても閉じない・叩ける点が無いときは **Enter を送る**(ユーザー決定。欄の確定操作が走るので
    /// 注記に出す)。それでも閉じなければ失敗。**黙って成功にしない**: 叩いた点と、キーボード以外で画面が変わったかを注記に出す。
    /// キーボードが出ていなければ何もしない(Android と同じく冪等。`hideKeyboardFoundNoKeyboard` を立てるだけ)
    func executeIOSHideKeyboard(step: FlowStep, phase: inout PhaseAccumulator) async throws -> StepOutcome {
        let tried: String
        // 印はステップの入口(StepExecutor.executeStep)が戻し済み
        switch try await closeKeyboardByTappingOutside(step: step, phase: &phase) {
        case .notShown:
            if let popover = try await closeKeypadPopoverIfShown(phase: &phase) { return popover }
            hideKeyboardFoundNoKeyboard = true
            return StepOutcome(status: .passed)
        case .closed(let note, _, _): return StepOutcome(status: .passed, driverFallback: note)
        case .notClosed(let what): tried = what
        }
        guard hideKeyboardFallsBackToEnter, !typedOverLeftover.value else {
            // Enter を送らない呼び手(MCP)と、前の中身が残った type の後(`typedOverLeftover`)は、焦点の欄が無いかを木で見る(ランナーに聞く口は Enter を撃つものしか無い)
            // 閉じた木は1回では信じない(キーボードが出たままでも枠を申告しない瞬間がある = Enter の後と同じ)
            var now = try await freshSnapshot(.afterOwnMove)
            if !KeyboardWait.isShown(now) {
                try await Task.sleep(for: .seconds(Self.keyboardClosedConfirmSeconds))
                now = try await freshSnapshot(.afterOwnMove)
            }
            guard KeyboardWait.isShown(now) else {
                return StepOutcome(status: .passed, driverFallback: "the keyboard closed after a delay: \(tried)")
            }
            guard StrandedKeyboard.isStranded(now) else {
                return StepOutcome(status: .failed("the keyboard is still shown: \(tried); Enter was not sent"
                    + (typedOverLeftover.value ? ": " + TypeClearFirstScope.enterAfterLeftover + FailureTextLayout.remedyLine(
                        "Close it with the app's own control, or tap the field and type the text again.") : "")))
            }
            return try await closeStrandedKeyboard(tried: tried, noFocus: "no field in the tree reports keyboard focus",
                                                   before: now, step: step, phase: &phase)
        }
        // **背景で閉じなければ Enter**(ユーザー決定)。Enter はキーボードを閉じる操作ではなく欄の確定操作(検索・送信・
        // 次の欄への移動)なので、撃ったことを必ず注記に出す
        // 焦点の欄の値を Enter の前に控える(複数行の欄では Enter が改行を入れる。閉じなかったとき事実で言うため。値は文言に出さない)
        let beforeEnter = try? await freshSnapshot(.afterOwnMove)
        let focusedBeforeEnter = beforeEnter?.elements.first { $0.focused == true }
        let enter: StepOutcome
        do {
            enter = try await executeDirectPressEnter(forHideKeyboard: true, phase: &phase)
        } catch DriverError.returnKeyInsertsLine {
            // Flutter の既定(↵)の欄: 複数行の欄なら本物の Enter は改行を入れて閉じない。受け口から複数行かは読めないので撃たずに止める。
            // 種別は付けない(背景のタップは撃った = 「デバイスに触れていない」の argument-rejected にしない。DR-1)
            return StepOutcome(status: .failed(
                "the keyboard is still shown: \(tried); Enter was not sent: the focused Flutter text field's return key is the default"
                + " (↵), which inserts a new line in a multi-line field instead of closing the keyboard"
                + FailureTextLayout.remedyLine("Close it with the app's own control (a button that ends the editing),"
                    + " or tap an element that takes the focus away")))
        } catch DriverError.argumentRejected(let detail) {
            // ブリッジが Return の無いキーボード(数字パッド等)の欄への Enter を撃たずに断った = 人もこのキーボードでは Enter で閉じられない。
            // Enter へ進まず、背景では閉じなかった事実と断りの理由を言う(`DriverError.argumentRejected` は撃ち直さない種別)
            // 断りの理由が対処の行(改行の後ろ)を持つときは、事実を1行目・対処を次の行へ分ける
            let split = FailureTextLayout.splitRemedy(detail)
            return StepOutcome(status: .failed(  // 種別なし(背景のタップは撃った)
                "the keyboard is still shown: \(tried); Enter was not sent: \(Self.withoutPressEnterRefusalPrefix(split.fact))"
                + split.remedyLines))
        } catch DriverError.badResponse(422, let body) where body.hasPrefix(Self.runnerPressEnterNoFocusPrefix) {
            // XCUITest ランナーが「焦点の欄が無い」で Enter を撃たずに断った(xcuitest モード・inapp-boost の回送の両方)。
            // ランナーの本文は pressEnter 向けの案内(「欄を叩いてから Enter を押せ」)なので、hideKeyboard の事実と対処に言い換える。
            // 種別は付けない(背景のタップは撃った)
            return try await closeStrandedKeyboard(tried: tried, noFocus: "nothing has keyboard focus (the keyboard stays up without a"
                                                   + " focused field, so Enter has no field to go to)", before: beforeEnter, step: step, phase: &phase)
        }
        guard enter.status.isSuccess else {
            return StepOutcome(status: .failed("the keyboard was not closed: \(tried), and"
                + " sending Enter failed too"))
        }
        var afterEnter = try await awaitKeyboardClosed(within: step.timeout ?? tunables.defaultTimeout, phase: &phase)
        // Enter の直後の1回の読みは、キーボードが出たままでも枠を申告しない瞬間がある(複数行の欄で閉じていないのに閉じたと読んだ)。
        // 閉じたと読んだら、閉じるアニメーションの長さより空けてもう一度読み、まだ出ていれば失敗にする
        if !KeyboardWait.isShown(afterEnter) {
            try await Task.sleep(for: .seconds(Self.keyboardClosedConfirmSeconds))
            afterEnter = try await freshSnapshot(.afterOwnMove)
        }
        let enterNote = "sent Enter, which also fires the field's return-key action (search, submit or moving to the next field;"
            + " in a multi-line field it inserts a newline)"
        guard !KeyboardWait.isShown(afterEnter) else {
            let changed = TypedFieldEvidence.focusedValueChanged(before: focusedBeforeEnter, after: afterEnter)
            // enterNote は成功の注記の動詞句(「sent Enter, which also fires …」)= 失敗文では「then 〜, and that did not close it」で包む
            return StepOutcome(status: .failed("the keyboard is still shown: \(tried), and then \(enterNote) — that did"
                + " not close it either"
                + (changed ? " — the focused field's value changed after Enter (a newline was probably added to it; every"
                    + " further hideKeyboard() adds another)" : "")))
        }
        // 画面を叩いて閉じた経路と同じく、Enter の前後でキーボードより上の要素が消えたら言う(Enter はアラートの既定のボタン・
        // 欄の送信を発火させうる = SwiftUI の .alert の入力欄で保存が走りダイアログごと閉じた)。判定は `elementsGoneAfterKeyboardClose` の1か所
        var vanishedNote: String?
        if let beforeEnter, let keyboard = KeyboardOcclusion.resolve(reported: beforeEnter.keyboardFrame, in: beforeEnter.elements,
                                                                     screen: beforeEnter.screen).frame ?? beforeEnter.keyboardFrame {
            let vanished = Self.allElementsGoneAfterKeyboardClose(keyboard: keyboard, before: beforeEnter, after: afterEnter)
            if !vanished.isEmpty {
                vanishedNote = "\(vanished.count) element(s) that were above the keyboard are gone after Enter"
                    + " (\(vanished.prefix(3).joined(separator: ", "))) — check that it did not trigger something"
            }
        }
        return StepOutcome(status: .passed,
                           driverFallback: Self.joinNotes("closed the keyboard: \(tried), so \(enterNote)",
                                                          vanishedNote, enter.driverFallback))
    }

    /// **焦点の欄の無いまま残ったキーボードは、ホームへ出てアプリを前面へ戻すと閉じる**(実測の報告: iOS の Apple マップで検索の Enter の後に
    /// 残り、空きのタップも Enter も効かず、この手だけが画面の状態を保って閉じた = OI-916)。アプリは起動し直さない。
    /// 撃つのは閉じることを明示的に求めた hideKeyboard だけ(`hideKeyboardLeavesAppWhenStranded`)で、1回だけ。閉じたかを測って言う。
    /// **戻す口は XCUITest 側**(`typeDriver ?? driver`): inapp-boost の主ドライバの activate は注入付きの再起動に落ちて状態を失う
    /// `noFocus` = 焦点が無いと言える根拠(ランナーが断った / 木に申告が無いだけ)。後者は断定しない
    func closeStrandedKeyboard(tried: String, noFocus: String, before: SnapshotResponse?, step: FlowStep,
                               phase: inout PhaseAccumulator) async throws -> StepOutcome {
        hideKeyboardLeftStranded = true
        let fact = "the keyboard is still shown: \(tried); Enter was not sent: \(noFocus)"
        // inapp-boost の戻す口は対象アプリ専用(別のアプリを戻せと言うと、ホームへ出た後で断る)
        let bundleID = typeDriver == nil
            ? before?.sessionBundleID ?? lastLaunchedAppBundleID ?? appUnderTestBundleID
            : (lastLaunchedAppBundleID == nil || lastLaunchedAppBundleID == appUnderTestBundleID ? appUnderTestBundleID : nil)
        guard hideKeyboardLeavesAppWhenStranded, let bundleID, bundleID != "com.apple.springboard" else {
            return StepOutcome(status: .failed(fact + FailureTextLayout.remedyLine(StrandedKeyboard.manualRemedy)))
        }
        let mover = typeDriver ?? driver
        let clock = ContinuousClock()
        let start = clock.now
        // ブリッジが答えて断った(badResponse)だけをこの文で言う。不達・届いたか不明・取り消しは**投げたまま**(型から種別と届いたかの案内が付く)
        leavingAppForKeyboard = "; this happened while going to the home screen and back to close a keyboard no field had focus for,"
            + " so \(bundleID) may still be in the background"
        do {
            try await mover.home()
        } catch DriverError.badResponse(_, let body) {
            phase.actionMs += DurationConversion.milliseconds(clock.now - start)
            return StepOutcome(status: .failed(fact + "; going to the home screen and back to close it failed too: \(body)"
                + FailureTextLayout.remedyLine(StrandedKeyboard.manualRemedy)))
        } catch {
            if (error as? DriverError)?.deliveryIsUnknown != false { noteAppMayHaveLeft(true) }
            throw error
        }
        // ここから戻し終えるまで、アプリは背面
        noteAppMayHaveLeft(true)
        if let alive = appAliveProbe, await alive(bundleID) == false {
            phase.actionMs += DurationConversion.milliseconds(clock.now - start)
            return StepOutcome(status: .failed(fact + "; went to the home screen to close it, and \(bundleID) is no longer running"))
        }
        do {
            try await mover.activate(bundleID: bundleID)
        } catch DriverError.badResponse(_, let body) {
            phase.actionMs += DurationConversion.milliseconds(clock.now - start)
            return StepOutcome(status: .failed(fact + "; went to the home screen to close it, but \(bundleID) did not come back"
                + " to the foreground: \(body)"))
        }
        noteAppMayHaveLeft(false)
        leavingAppForKeyboard = nil
        phase.actionMs += DurationConversion.milliseconds(clock.now - start)
        var after = try await awaitKeyboardClosed(within: step.timeout ?? tunables.defaultTimeout, phase: &phase)
        // 前面へ戻った後に出直すキーボードを「閉じた」と言わない(出直しきるまで続けて見る)
        let watchUntil = clock.now + .seconds(Self.keyboardReturnWatchSeconds)
        while !KeyboardWait.isShown(after), clock.now < watchUntil {
            try await Task.sleep(for: .seconds(KeyboardWait.pollSeconds))
            after = try await freshSnapshot(.afterOwnMove)
        }
        guard !KeyboardWait.isShown(after) else {
            return StepOutcome(status: .failed(fact + "; went to the home screen and back to \(bundleID), and that did not"
                + " close it either" + FailureTextLayout.remedyLine(StrandedKeyboard.manualRemedy)))
        }
        hideKeyboardLeftStranded = false
        return StepOutcome(status: .passed, driverFallback: "closed the keyboard by going to the home screen and back to"
            + " \(bundleID): \(tried), and \(noFocus) (the app was in the background for a moment; this step did not terminate it"
            + (appAliveProbe == nil ? ", but if it had ended by itself there, coming back started it again)" : ")"))
    }

    /// キーボードを閉じた結果。`after` は閉じたのを確かめた木(主ドライバ)
    enum KeyboardClose {
        case notShown
        /// `touchedScreen`: 画面を叩いて閉じたか(キーボードの外の空き・ツールバーの完了)。戻るキー・resign は false。
        /// 使うのは失敗文の言い方だけ(「That tap」と言うか)。消えた要素の確かめは閉じ方に関わらず走る(`resolveAfterClosingKeyboard`)
        case closed(note: String, after: SnapshotResponse, touchedScreen: Bool)
        /// 閉じなかった。値は試したこと(失敗文・Enter の注記に入れる)
        case notClosed(String)
    }

    /// **副作用の無い手段だけで**キーボードを閉じる: iOS はキーボードの上の空きを叩く(`closeKeyboardByTappingOutside`)、
    /// Android は出ているときだけ戻るキー(ブリッジの hideKeyboard)。Enter は撃たない(欄の確定操作 = 送信・検索が走る)。
    /// 呼び手はキーボードの下の対象へ届かせる tap・type・clearInput(人も閉じてから押す。ユーザー決定)
    func closeKeyboardWithoutSideEffects(step: FlowStep, phase: inout PhaseAccumulator) async throws -> KeyboardClose {
        guard isAndroid else { return try await closeKeyboardByTappingOutside(step: step, phase: &phase) }
        let clock = ContinuousClock()
        var start = clock.now
        let before = try await freshSnapshot(.afterOwnMove)
        phase.snapshotMs += DurationConversion.milliseconds(clock.now - start)
        guard KeyboardWait.isShown(before) else { return .notShown }
        start = clock.now
        try await driver.hideKeyboard()
        phase.actionMs += DurationConversion.milliseconds(clock.now - start)
        let after = try await awaitKeyboardClosed(within: step.timeout ?? tunables.defaultTimeout, phase: &phase)
        guard !KeyboardWait.isShown(after) else { return .notClosed("hiding the keyboard (back key) did not close it") }
        return .closed(note: "closed the keyboard (back key)", after: after, touchedScreen: false)
    }

    /// 焦点の欄を resign して閉じられる構成の名前(注記に出す)。閉じられない構成は nil。
    /// Web は画面に WebView があれば撃つ(焦点が Web の欄かはブリッジが答える)
    static func resignableInput(_ framework: AppUIFramework?, on screen: SnapshotResponse) -> String? {
        let web = screen.elements.contains { $0.type == "webView" || $0.web == true }
        switch framework {
        case .flutter: return web ? "Flutter or web" : "Flutter"
        case .reactNative: return web ? "React Native or web" : "React Native"
        default: return web ? "web" : nil
        }
    }

    /// iOS の RN・Flutter・Web: in-app ブリッジの /hidekeyboard が焦点の入力欄(RN の RCTUITextField / RCTUITextView・Flutter の受け口)を
    /// resign して閉じる(Enter を送らない = 送信が走らない。RN は一覧が画面を埋めると上の空きを叩いても閉じない・Flutter は空きを叩いても閉じない)。
    /// Web の欄は外側(アプリの余白)を叩いても閉じず、iPad では Done のバーも出ない。
    /// **RN・Flutter・WebView のある画面に限る**(`resignableInput`): 他の構成ではブリッジが 501 を返すだけで、往復が無駄になる。
    /// 閉じなければ `closed` が nil(呼び手は空きを叩く手順へ進む)。`refused` = 501 等で断られ、画面には触れていない
    func closeKeyboardByResign(_ input: String, phase: inout PhaseAccumulator) async throws -> (closed: KeyboardClose?, refused: Bool) {
        let clock = ContinuousClock()
        let start = clock.now
        do { try await driver.hideKeyboard() } catch {
            phase.actionMs += DurationConversion.milliseconds(clock.now - start)
            return (nil, DriverError.isBridgeIncapable(error))
        }
        phase.actionMs += DurationConversion.milliseconds(clock.now - start)
        let after = try await awaitKeyboardClosed(within: Self.keyboardCloseAfterTapWaitSeconds, phase: &phase)
        guard !KeyboardWait.isShown(after) else { return (nil, false) }
        return (.closed(note: "closed the keyboard by resigning the focused \(input) text input (no Enter sent)",
                        after: after, touchedScreen: false), false)
    }

    /// iOS: キーボードの上の空きを叩いて閉じる(手順は `executeIOSHideKeyboard` の doc。Enter へは進まない)
    func closeKeyboardByTappingOutside(step: FlowStep, phase: inout PhaseAccumulator) async throws -> KeyboardClose {
        let clock = ContinuousClock()
        let deadline = clock.now + .seconds(step.timeout ?? tunables.defaultTimeout)
        var lastReason = ""
        var point: KeyboardDismissPoint.Choice?
        // 叩ける空きが無いときの OS の入力補助バーの Done(WebView の欄。KeyboardAccessoryDone)
        var accessoryDone: ElementInfo?
        var unconfirmed = false
        // 木だけで決める経路(XCUITest)で前回の木が選んだ点。次の木も同じ点を選んだときだけ叩く
        var unconfirmedSeen: KeyboardDismissPoint.Choice?
        var before: SnapshotResponse
        var keyboard: FTRect
        // 当たり判定が同じ拒否を返し続ける点。点ごとに答えの文と初めて聞いた時刻を持ち、`keyboardDismissRefusalPatienceSeconds`
        // 同じ答えが続いたら以後は聞かない。候補が全部これなら待っても答えは変わらないので、deadline まで聞き直さず次の手段へ進む
        var refusedSince: [String: (answer: String, since: ContinuousClock.Instant)] = [:]
        var droppedSpots = Set<String>()
        let searchStart = clock.now
        var stoppedEarly = false
        var triedResign = false
        searching: while true {
            var nextUnconfirmed: KeyboardDismissPoint.Choice?
            defer { unconfirmedSeen = nextUnconfirmed }
            var start = clock.now
            before = try await freshSnapshot(.afterOwnMove)
            phase.snapshotMs += DurationConversion.milliseconds(clock.now - start)
            guard KeyboardWait.isShown(before) else { return .notShown }
            if !triedResign, let input = Self.resignableInput(uiFramework, on: before) {
                triedResign = true
                let attempt = try await closeKeyboardByResign(input, phase: &phase)
                if let closed = attempt.closed { return closed }
                if !attempt.refused { continue }  // 閉じる試みで画面が動いた後かもしれない = 叩く点は撮り直した木で選ぶ
            }
            let occlusion = KeyboardOcclusion.resolve(reported: before.keyboardFrame, in: before.elements,
                                                      screen: before.screen)
            guard let frame = occlusion.frame ?? before.keyboardFrame else { return .notShown }
            keyboard = frame
            var candidates = KeyboardDismissPoint.candidates(
                elements: before.elements, screen: before.screen, keyboard: keyboard,
                overlays: before.overlayWindowFrames ?? [])
            if candidates.isEmpty {
                lastReason = "there is no empty spot above the keyboard (every point is on an element that could react"
                    + " or on a text, an image, a card or an overlay)"
                // 空きが無くても、OS の入力補助バーに Done があれば人はそれを押す(待たずに)。Enter は欄の確定操作が走る
                if let done = KeyboardAccessoryDone.target(in: before.elements, keyboard: keyboard) {
                    accessoryDone = done
                    break searching
                }
                // Done も無ければ、押せる部品の当たり判定の余白の中の空きを試す(Enter = 欄の確定操作より害が小さい)
                candidates = KeyboardDismissPoint.candidatesIgnoringControlSlop(
                    elements: before.elements, screen: before.screen, keyboard: keyboard,
                    overlays: before.overlayWindowFrames ?? [])
            }
            var refusals: [String] = []
            let live = candidates.filter { !droppedSpots.contains(Self.spotKey($0)) }
            if !candidates.isEmpty, live.isEmpty { stoppedEarly = true; break searching }
            for candidate in live.prefix(Self.keyboardDismissProbeLimit) {
                start = clock.now
                let answer = await driver.tapProbe(x: candidate.x, y: candidate.y)
                phase.actionMs += DurationConversion.milliseconds(clock.now - start)
                guard let answer else {
                    // 答えられないブリッジ(XCUITest)は木だけで決める。別のウィンドウは木の overlayWindowFrames で
                    // 除いてある。木に載らないステータスバーは、木に載る最も上の要素より上を叩かないことで避ける
                    if let contentTop = SnapshotContent.topmostElementY(before), candidate.y >= contentTop {
                        // 木だけで決める点は、続けて2回の木で同じ点が選ばれてから叩く(キーボードの枠と木のレイアウトが
                        // 食い違っている間 = 下にあるはずのタブが枠の裏にいる木では、空きが実際には押せる部品の上になる)
                        if let seen = unconfirmedSeen, seen.x == candidate.x, seen.y == candidate.y {
                            point = candidate; unconfirmed = true; break searching
                        }
                        nextUnconfirmed = candidate
                        lastReason = "the tree and the keyboard frame had not settled (the spot to tap changed between two"
                            + " reads)"
                        break
                    }
                    lastReason = "this bridge cannot check a spot for a status bar or another window, and every"
                        + " empty spot is above the topmost element in the tree"
                    continue
                }
                if answer.background { point = candidate; break searching }
                let answerText = "\(answer.reason ?? "could react")" + (answer.receiver.map { " on \($0)" } ?? "")
                refusals.append("(\(Int(saturating: candidate.x)), \(Int(saturating: candidate.y))) \(answerText)")
                let key = Self.spotKey(candidate)
                if let seen = refusedSince[key], seen.answer == answerText {
                    if clock.now - seen.since >= .seconds(Self.keyboardDismissRefusalPatienceSeconds) { droppedSpots.insert(key) }
                } else {
                    refusedSince[key] = (answerText, clock.now)
                }
            }
            if !refusals.isEmpty {
                lastReason = "\(refusedSince.count) spot(s) checked, none could be tapped — " + refusals.prefix(3).joined(separator: "; ")
            }
            guard clock.now < deadline else { break }
            try await Task.sleep(for: .milliseconds(Int(FocusWait.pollSeconds * 1000)))
        }
        var tried: [String] = []
        if let point {
            var start = clock.now
            let fellBack = try await tapPoint(x: point.x, y: point.y, via: driver)
            phase.actionMs += DurationConversion.milliseconds(clock.now - start)
            let place = "(\(Int(saturating: point.x)), \(Int(saturating: point.y))) above the keyboard"
            let after = try await awaitKeyboardClosed(within: Self.keyboardCloseAfterTapWaitSeconds, phase: &phase)
            if !KeyboardWait.isShown(after) {
                var notes = [fellBack, "closed the keyboard by tapping \(place)"
                    + (unconfirmed ? " (this bridge cannot check for a status bar or another window there; chosen from"
                        + " the tree only)" : "")].compactMap { $0 }
                // 消えた要素の判定は `elementsGoneAfterKeyboardClose` の1か所(入力補助のバー・欄の飾りはキーボードと一緒に消えるのが正当)
                let vanished = Self.allElementsGoneAfterKeyboardClose(keyboard: keyboard, before: before, after: after)
                if !vanished.isEmpty {
                    notes.append("\(vanished.count) element(s) that were above the keyboard are gone after that tap"
                        + " (\(vanished.prefix(3).joined(separator: ", "))) — check that it did not trigger something")
                }
                return .closed(note: notes.joined(separator: " / "), after: after, touchedScreen: true)
            }
            tried.append("tapping \(place) did not close it")
        } else if accessoryDone == nil {
            let waited = clock.now - searchStart
            let waitedSeconds = stoppedEarly ? Double(waited.components.seconds) + Double(waited.components.attoseconds) / 1e18
                : (step.timeout ?? tunables.defaultTimeout)
            tried.append("\(lastReason) (waited \(FTSeconds.format((waitedSeconds * 10).rounded() / 10))s\(stoppedEarly ? ", the answers did not change" : "")),"
                + " so nothing was tapped")
        }
        // 空きを叩いても閉じなかった・叩ける空きが無かったときは、OS の入力補助バーの Done を押す(KeyboardAccessoryDone)
        // inapp-boost モードの主ドライバの木に OS のバーは載らない(別の窓)ので、XCUITest の木で探して XCUITest で押す
        var done = accessoryDone ?? KeyboardAccessoryDone.target(in: before.elements, keyboard: keyboard)
        var doneDriver = driver
        if done == nil, let td = typeDriver {
            // 読めない木は探さない(try?)。ただし**止めたアプリを起こさずに断った**(StoppedAppRefusal)は握りつぶさずに返す
            // (握ると「叩いても閉じなかった」の関係ない文で落ち、app-stopped-by-session の種別も失う)
            do {
                let tree = try await td.snapshot()
                done = KeyboardAccessoryDone.target(in: tree.elements, keyboard: tree.keyboardFrame ?? keyboard)
                doneDriver = td
            } catch let refusal as StoppedAppRefusal {
                throw refusal
            } catch {}
        }
        if let done {
            let x = done.frame.centerX, y = done.frame.centerY
            let start = clock.now
            let fellBack = try await tapPoint(x: x, y: y, via: doneDriver).map { "; \($0)" } ?? ""
            phase.actionMs += DurationConversion.milliseconds(clock.now - start)
            let after = try await awaitKeyboardClosed(within: Self.keyboardCloseAfterTapWaitSeconds, phase: &phase)
            if !KeyboardWait.isShown(after) {
                let why = tried.isEmpty ? lastReason : tried.joined(separator: "; ")
                return .closed(note: "closed the keyboard by tapping the Done button of its toolbar at (\(Int(saturating: x)), \(Int(saturating: y)))"
                    + (why.isEmpty ? "" : " (\(why))") + fellBack, after: after, touchedScreen: true)
            }
            tried.append("tapping the Done button of the keyboard's toolbar did not close it")
        }
        return .notClosed(tried.joined(separator: "; "))
    }

    /// キーボードが消えるまで撮り直して待つ(上限 `seconds`)。最後に撮った木を返す
    private func awaitKeyboardClosed(within seconds: Double, phase: inout PhaseAccumulator) async throws -> SnapshotResponse {
        let clock = ContinuousClock()
        let deadline = clock.now + .seconds(seconds)
        while true {
            let start = clock.now
            let snapshot = try await freshSnapshot(.afterOwnMove)
            phase.snapshotMs += DurationConversion.milliseconds(clock.now - start)
            if !KeyboardWait.isShown(snapshot) || clock.now >= deadline { return snapshot }
            try await Task.sleep(for: .milliseconds(Int(FocusWait.pollSeconds * 1000)))
        }
    }

    /// 背景を叩いた後、キーボードが閉じるのを待つ上限(秒)。**根拠**: iOS のキーボードが閉じるアニメーションは約 0.3 秒で、
    /// 閉じる作りのアプリはその直後の木で消える(閉じた瞬間に抜ける)。**尽きたときの発話**: 「叩いても閉じなかった」として Enter へ進む
    static let keyboardCloseAfterTapWaitSeconds: Double = 1.5

    /// Enter の後に「閉じた」と読んでから読み直すまでの間(秒)。**根拠**: 上の閉じるアニメーション約 0.3 秒より長く空ける。
    /// **尽きたときの発話**: 読み直しでまだ出ていれば「Enter でも閉じなかった」と失敗にする
    static let keyboardClosedConfirmSeconds: Double = 0.5

    /// ホームから前面へ戻した後、キーボードが出直さないかを見続ける長さ(秒)。**根拠**: 焦点が残っている欄のキーボードは前面へ戻ると出直し、
    /// XCUITest の木で上がりきるまで 0.6〜0.9 秒(`KeyboardWait.appearSeconds` の実測)。その間は「出ていない」と読める。
    /// **尽きたときの発話**: 出直さなければ閉じたと言う(注記)・出直したら「戻しても閉じなかった」と失敗にする
    static let keyboardReturnWatchSeconds: Double = 1.5

    /// 同じ点が同じ拒否(別の窓が手前)を返し続けたとき、その点を見切るまでの秒数。**根拠**: 実測なし(暫定)。トーストなら消えるのを待てるが、
    /// 入力バー(inputAccessoryView)のようにキーボードと一緒に居座る窓は永久に同じ答えを返す(既定の 5 秒を毎回使い切っていた)。
    /// 両者を答えから見分けられないので、閉じるアニメーション(約 0.3 秒)の5倍まで待つ折衷。
    /// **尽きたときの発話**: その点は以後聞かず、候補が全部こうなったら待たずに次の手段(Enter)へ進み、失敗文に待った秒数と「答えが変わらなかった」を出す
    static let keyboardDismissRefusalPatienceSeconds: Double = 1.5

    /// 当たり判定の拒否を数える点の鍵
    static func spotKey(_ c: KeyboardDismissPoint.Choice) -> String { "\(c.x),\(c.y)" }

    /// iOS の hideKeyboard で当たり判定を聞く候補の数の上限。**根拠**: 1点 = in-app への HTTP 1往復(数〜数十 ms)。
    /// 候補は領域ごとの代表なので、Compose・Flutter のように画面全体が1つの面のアプリでは全部同じ答えになる =
    /// 多く聞いても結果は変わらず待ちが延びるだけ。**尽きたときの発話**: 確かめた点と理由を3つまで失敗文に出す
    static let keyboardDismissProbeLimit = 8

    // clearInput もロケータ無しならフォーカス中欄へ作用する(type(ref: nil) と同じくロケータ解決を
    // 挟まない)。対象なし(409)またはこのブリッジでは未対応(isBridgeIncapable)なら
    // typeDriver(xcuitest)へフォールバックする
    func executeDirectUnfocusedClearInput(phase: inout PhaseAccumulator) async throws -> StepOutcome {
        await noteRefLessInputOnOtherApp()
        switch try await performClearInputFocused(phase: &phase) {
        case .cleared(let fallback, _):
            return StepOutcome(status: .passed, driverFallback: Self.joinNotes(fallback, isAndroid ? driver.lastActionNote : nil))
        case .failed(let message), .unemptied(let message):
            return StepOutcome(status: .failed(message))
        }
    }

    /// pressEnter 直前の焦点待ち(MCP の awaitFocus と同じレース対策: タップ直後、対象欄へ
    /// フォーカスが立つ前の Enter は前の欄へ飛ぶ)。pressEnter はロケータを持たないので特定の
    /// 要素は狙わず、**木のどこかが focused を申告する / キーボードが出ている**のどちらかを
    /// 合図として待つ。値は FTCore.FocusWait(MCP と共有)。
    ///
    /// **keyboardShown はプラットフォーム分岐せず毎回確かめる**: xcuitest/in-app は
    /// snapshot のたびに申告するが、Android は captureKeyboardStateOnNextSnapshot() を
    /// 撮る前に立てないと申告されない(executeAssertKeyboardShown と同じ制約)ので、
    /// 毎周回立て直す(iOS では no-op)。focused だけでは Compose iOS(in-app は
    /// UIResponder でない a11y 要素の focused を申告しない)を待ち続けてしまうので、
    /// keyboardShown を第二の合図として持つ。
    ///
    /// 合図が出ないまま waitSeconds 経過したら拒否せず注記を返す(呼び出し側で driverFallback へ合流)。
    /// **ロケータ無しで改行入りの type も同じ待ちを通す**(tap の直後だけ。下記 case "type" の呼び出し参照)
    private func awaitFocusBeforeKeyInput(_ operation: String,
                                          phase: inout PhaseAccumulator) async throws -> String? {
        let clock = ContinuousClock()
        let deadline = Date().addingTimeInterval(FocusWait.waitSeconds)
        while true {
            driver.captureKeyboardStateOnNextSnapshot()
            let start = clock.now
            let snapshot = try await driver.snapshot(bypassingCache: driver.supportsCacheBypass)
            phase.snapshotMs += DurationConversion.milliseconds(clock.now - start); treeBeforeSendThisStep = snapshot
            // 対象を持たない(ロケータ無しのキー入力)ので、どこかに焦点があれば撃つ。誰も名乗らなければ期限まで待つ(MCP は待たない)
            if FocusWait.verdict(targetIsFocused: nil, in: snapshot) == .reached { return nil }
            guard Date() < deadline else {
                return "no field ever took focus within \(FocusWait.waitSeconds)s before \(operation)"
                    + " — the keys may have gone to whichever field still had it"
            }
            let waitStart = clock.now
            try? await Task.sleep(for: .seconds(FocusWait.pollSeconds))
            phase.waitMs += DurationConversion.milliseconds(clock.now - waitStart)
        }
    }
}
