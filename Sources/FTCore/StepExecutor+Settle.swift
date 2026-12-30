// StepExecutor+Settle.swift
// ジェスチャのフォールバックと整定(settle・空打ち・逆走査・clip 補正。drag/doubleTap/pinch の
// フォールバックは +Actions 側)。本体は StepExecutor.swift(instance 状態はそちらに置く)

import Foundation

extension StepExecutor {

    /// 前のステップの swipe が残した慣性を取り出して下げる(ステップの入口で1回)
    func takeSwipeInertia() -> Bool {
        defer { swipeInertiaPending = false; swipeInertiaDirection = nil }
        return swipeInertiaPending
    }

    /// swipe を通常ドライバ→(typeDriverGestures 申告/ラッチ済みなら最初から、501 ならキャッチしてから)
    /// typeDriver の順で試す。swipe は ref を使わないので要素再解決は不要。
    /// 戻り値: true = typeDriver(XCUITest)経由で実行した
    /// スクロール探索で要素を見つけた直後、**その要素の frame が動かなくなるまで**待つ。
    /// 連続2回同じ frame なら静止とみなす。見失った場合・上限に達した場合はそのまま抜ける
    /// (探索自体は成功しているので、ここで失敗にはしない = 判定を1箇所に保つ)。
    /// 上限はフリングの減速が収まる実測レンジに合わせた固定値で、調整ノブにはしない
    /// 戻り値: `rested` = **静止を確認できたか**(false = 周回上限で打ち切った = まだ動いているかもしれない。
    /// 呼び手は注記にする。黙ると「動いている画面の座標をタップ」が誤った成功として通る)/ `lastFrame` = 最後に見た対象の枠 /
    /// `movingPolls` = 対象が動いていた周回の数(1 = 最初の1周で動いてすぐ止まった段差・2 以上 = 動き続けた) /
    /// `lastSeen` = 最後に解決できた対象とその木(静止を確かめた周回のもの。解決できずに抜けた・上限で打ち切った回は nil)
    func settleAfterScroll(step: FlowStep, found: ElementInfo, foundIn foundElements: [ElementInfo],
                                   phase: inout PhaseAccumulator) async throws
        -> (rested: Bool, lastFrame: FTRect, movingPolls: Int, lastSeen: (element: ElementInfo, elements: [ElementInfo])?) {
        let clock = ContinuousClock()
        var previous = found.frame
        var lastSnapshotMs = 0
        // settledSignature と同じ規律: 基本予算を超えて回すのは**まだ減速しているとき**だけ
        var motion: [Double?] = []
        for poll in 0..<Self.scrollSettleMaxDeceleratingPolls {
            let waitStart = clock.now
            try await Task.sleep(for: .milliseconds(
                SettlePolling.settleSleepMs(afterSnapshotMs: lastSnapshotMs,
                                   bypassing: bypassesCache(.afterOwnMove),
                                   treeLags: driver.treeLagsBehindMotion)))
            phase.waitMs += DurationConversion.milliseconds(clock.now - waitStart)
            let start = clock.now
            // 静止判定も**キャッシュを捨てて**撮る。古いツリーは連続して同じ座標を返すので、
            // 素取得だと「2回続けて同じ = 止まった」が**遅れて公開された古い位置**で成立する
            // (runScrollSearch のスワイプ後の snapshot と同じ理由)
            let snapshot = try await freshSnapshot(.afterOwnMove)
            lastSnapshotMs = DurationConversion.milliseconds(clock.now - start)
            phase.snapshotMs += lastSnapshotMs
            // 解決できなくなった = このスナップショットでは判定材料が無い。静止は名乗らない
            guard let (element, _) = SameTargetResolution.resolve(step: step, original: found, originalElements: foundElements,
                                                                  in: snapshot, strictForAssert: true)
            else { return (false, previous, motion.count, nil) }
            if element.frame == previous { return (true, previous, motion.count, (element, snapshot.elements)) }
            let moved = max(abs(element.frame.x - previous.x), abs(element.frame.y - previous.y))
            if restsWithinThreshold(moved) { return (true, element.frame, motion.count, (element, snapshot.elements)) }
            motion.append(moved)
            previous = element.frame
            if poll + 1 >= Self.scrollSettleMaxPolls, !SettleMotion.isDecelerating(motion) { break }
        }
        return (false, previous, motion.count, nil)
    }

    /// `launchApp(url:)` が URL を配送する前に、最初の画面が描かれる(利用者が触れる要素が木に載る)
    /// まで待つ(規則は LaunchURLReadiness)。戻り値 false = `timeoutMs` 内に載らなかった(呼び手は
    /// 配送はしたうえで注記 `launch-url-before-interactive-ui` を残す —— 触れる要素の無い最初の画面も
    /// 正当にあり得るので失敗にはしない)。周期は整定ポーリングと同じ規則(settleSleepMs)
    public func awaitInteractiveUI(timeoutMs: Int) async throws -> Bool {
        let clock = ContinuousClock()
        let deadline = clock.now + .milliseconds(timeoutMs)
        var lastSnapshotMs = 0
        while true {
            let start = clock.now
            let bypass = bypassesCache(.afterOwnMove)
            if bypass { markRepollBypassed() }
            let snapshot = try await driver.snapshot(bypassingCache: bypass)
            lastSnapshotMs = DurationConversion.milliseconds(clock.now - start)
            if LaunchURLReadiness.hasInteractiveElement(snapshot.elements) { return true }
            if clock.now >= deadline { return false }
            try await Task.sleep(for: .milliseconds(
                SettlePolling.settleSleepMs(afterSnapshotMs: lastSnapshotMs, bypassing: bypassesCache(.afterOwnMove),
                                   treeLags: false)))
        }
    }

    /// 端まで送っても見つからなかったときの**拾い直し**。探索方向を反転し、
    /// **容器基準の細刻み**(容器の約半分)で戻りながら毎周解決を試す。
    ///
    /// **なぜ失敗が確定してからだけ掛けるか**: 既定経路(`scrollFrame` 未指定)は刻みが
    /// ブリッジ任せで、1回の移動が容器を超えると要素がスワイプの合間に一度も木へ出ない。
    /// 通常の送りを容器基準に変える案は**2度実装して2度撤回**している(到達距離が縮んで
    /// 既定 maxSwipes で届かなくなる。PT-3.19)。ここは
    /// **もう届かないと確定した後**なので、その撤回理由に触れない。
    /// 容器は推測なので `containerInference` で切れる(呼び出し側で判定済み)
    /// **開始位置より先は探さない**(DR-189): 逆走査は飛び越した分の救済で、指定と逆の向きを探す機能ではない。
    /// `start`(送る前の木)にあった `#id` の要素が開始位置を越えて戻ったら、越えた帯で見つけた物は採らずに止める
    /// 戻り値の `element` は逆走査が最後に読んだ木のもの(呼び手は `ScrollSearchResult.element` に必ず入れる。nil のままだと DSL の scrollTo が空の要素を返す)
    func reverseSweep(step: FlowStep, container: FTRect,
                              searching finger: FTSwipeDirection, start: SnapshotResponse?, maxDrags: Int,
                              phase: inout PhaseAccumulator) async throws -> (fallback: FlowLocator?, element: ElementInfo)? {
        let back: FTSwipeDirection = switch finger {
        case .up: .down
        case .down: .up
        case .left: .right
        case .right: .left
        }
        // **スワイプではなくドラッグで戻す**。スワイプはフリングになり、この局面(端に着いている =
        // 残りの可動域が短い)では1回で反対の端まで走り切って、また同じ飛び越しを起こす
        // (Emulator で観測: path 付きスワイプでは1本も拾えなかった)。
        // slowDrag は距離ぶんの時間を必ず取るのでフリング閾値を下回る
        let vertical = back == .up || back == .down
        // 横方向も同じ経路を通す —— RN の横 FlatList がフリングで #tag_15 を飛び越して右端に着き、
        // 救済されず 4/10 で失敗した実測が動機

        // 覆いの判定(縁のバー・送れば離れる覆い)は**いま送っている指の向き**で読む(元の step の向きは逆)
        var reverseStep = step
        reverseStep.direction = back.rawValue
        reverseSweepStop = nil
        reverseSweepDragsSent = 0
        reverseSweepMovedContent = false
        reverseSweepReachedStart = false
        let sweepClock = ContinuousClock(), sweepBegan = sweepClock.now
        defer {
            reverseSweepSpentThisStep = ReverseSweepSpent(drags: (reverseSweepSpentThisStep?.drags ?? 0) + reverseSweepDragsSent,
                ms: (reverseSweepSpentThisStep?.ms ?? 0) + DurationConversion.milliseconds(sweepClock.now - sweepBegan))
        }
        // 逆走査で中身が1度でも変わったかの基準(失敗経路だけの1枚。吸着するページャは半ページのドラッグで元へ戻り、
        // 下の「もう動かない」で止まるのを「始めた位置まで探した」と言わないため)
        let sweepStart = try await freshSnapshot(.afterOwnMove)
        // ドラッグはキーボードの外に置く(置けなければ戻らない)。刻みも指を置ける範囲の長さで決める
        guard let touchable = keyboardFreeDragArea(insideOpenPanel(container, in: sweepStart, finger: back), screen: sweepStart.screen,
                                                   keyboard: KeyboardOcclusion.swipeBlockedFrame(in: sweepStart)) else { return nil }
        // + = 進む向き(縦は指を上・横は指を左)。dragGesture の規約と対
        let jump = (back == .up || back == .left ? 1.0 : -1.0)
            * ScrollRecoveryGeometry.reverseSweepJump(extent: vertical ? touchable.height : touchable.width)
        var previousRead = sweepStart
        var sweptStep = reverseStep
        if sweptStep.scrollFrame == nil, sweptStep.scrollFrameRect == nil { sweptStep.scrollFrameRect = container }
        func stayed(_ before: SnapshotResponse, _ after: SnapshotResponse) -> Bool {
            ScrollMotionEvidence.heldStill(before: before, after: after, area: container, pointScale: driver.pointScale)
                || DeclaredEndStill.onlyTextChanged(before, after, step: sweptStep, finger: back, isAndroid: isAndroid)
        }
        let readsRoomAbove = back == .down && !isAndroid && ScrollHintJump.keepsDistantContent(start: start, moved: sweepStart)
        for _ in 0..<maxDrags {
            if back == .down, await reverseDragPullsPage(step: step, container: touchable, in: previousRead) {
                reverseSweepReachedStart = reverseSweepDragsSent > 0
                return nil
            }
            var distance = jump
            if readsRoomAbove, let room = ScrollHintJump.roomAbove(container: touchable, in: previousRead) {
                // 残りより長く引くとページを引っ張る。撃てる長さが残っていなければ先頭に着いている
                guard room * ScrollGeometry.dragGestureTravelRatio > ScrollGeometry.minimumDragDistance else {
                    logSearchNote("reverse drag not sent: the web page has \(StepTraceFormat.number(room.rounded())) pt left above")
                    reverseSweepReachedStart = reverseSweepDragsSent > 0
                    return nil
                }
                distance = max(jump, -room)
            }
            guard await slowDrag(jump: distance, container: touchable, screen: sweepStart.screen, vertical: vertical,
                                 avoidingPickerWheelsIn: previousRead.elements, phase: &phase) else {
                // 撃てなかった・投げた理由は slowDrag が畳む。アプリが居なければ「見つからない」でなく不在を言う(撃ち直さない)
                if let gone = await appGoneAfterFailedReverseDrag() { reverseSweepStop = .appGone(gone) }
                return nil
            }
            reverseSweepDragsSent += 1
            scrollTraceLastSend = "reverse-sweep-drag"
            let snapshot = try await freshSnapshot(.afterOwnMove)
            logSearchRead("read back\(reverseSweepDragsSent)", snapshot, container: container)
            // 「戻した」の材料なので止まる間際の揺れは数えない(`ScrollMotionEvidence`)
            if !stayed(sweepStart, snapshot) {
                reverseSweepMovedContent = true
            }
            // 本番の払いと同じ確かめ: このドラッグが一覧でなく前面の覆い(シート・ダイアログ)を閉じたら、続けず止める
            if let closed = coverClosedByReverseDrag(step: step, before: previousRead, after: snapshot) {
                reverseSweepStop = .coverClosed(closed)
                return nil
            }
            // 払っている容器そのものが消えた = シートが閉じた・畳まれた。上の2つは始めに控えた覆いと閉じる前から木に居る対象に頼り、
            // 背面を木から外すシート(CMP の ModalBottomSheet)では掛からない
            if ScrollRecoveryGeometry.sweptContainerGone(container: container, before: previousRead.elements, after: snapshot.elements,
                                                         vertical: vertical) {
                reverseSweepStop = .coverClosed(sweptContainerGoneResult(step: step, container: container))
                return nil
            }
            // 2本目から: このドラッグが払った領域の中を動かさなかった(1本目だけで決めない = 飲まれた1本で諦めない)
            let heldStill = reverseSweepDragsSent > 1
                && stayed(previousRead, snapshot)
            let readBeforeDrag = previousRead
            previousRead = snapshot
            let crossed = start.map { ScrollRecoveryGeometry.reverseSweepCrossing(start: $0.elements, now: snapshot.elements,
                                                                 region: container, finger: back) } ?? 0
            if let (element, fallback) = ScrollFrameResolution.searchMatch(step, in: snapshot).match,
               !scrollSearchRelativeDrift.rejects(step: step, target: element, usedFallback: fallback, vertical: vertical,
                                                  previous: readBeforeDrag, now: snapshot),
               !ScrollRecoveryGeometry.liesBeyondStart(element.frame, crossed: crossed, container: container, finger: back) {
                // **見つけただけでは足りない**(本編の探索と同じ規則): 容器の縁で見切れている
                // 要素は frame がクランプされていてタップが外れる。まだ戻せるなら送り続ける
                // (iOS/Compose は可視域の外の行も木に残すので、ここを省くと ghost を掴む)。
                // **画面外ゲートも本編と同じ**(isOffscreenForSearch): isClippedByViewport は
                // 容器より大きい/ゼロサイズの要素を意図的に false にするので、縦が oversized なだけで
                // 横に完全に画面外の要素を「拾い直した」と返していた(探索本体は 81db3385 で塞いだが、
                // この逆走査には無かった = 通り過ぎた要素への exist(scroll:) が遅い成功に化ける経路)
                // 覆いの下に潜った対象も本編と同じく拾い直したと言わない(`buriedUnderBarForTouch`)
                if !TapTargetGeometry.isClippedByViewport(element, screen: ScrollFrameResolution.isPageIndicatorOutsideFrame(element, step: step, in: snapshot)
                                                            ? snapshot.screen : container),
                   !TapTargetGeometry.isOffscreenForSearch(element, in: snapshot.elements, screen: snapshot.screen, vertical: vertical, leavesAcrossClip: searchLeavesAcrossClip(step), inferring: step.containerInference ?? true, scale: driver.pointScale),
                   !buriedUnderBarForTouch(element, step: reverseStep, in: snapshot),
                   await drawnOrUntouched(element, step: step) {
                    // 空打ちの抜き先・流れ続けの判定は**いま送っている指の向き**(reverseStep)で読む
                    _ = try await settleAfterFind(step: reverseStep, element: element,
                                                  snapshot: snapshot, afterInertialMove: true, returnsDrift: true, phase: &phase)
                    // **連続2回一致まで待つ**(settleAfterScroll より強い)。逆走査のドラッグは
                    // 遅い代わりに離した後もしばらく減速しながら動き、**掴んだ座標が
                    // タップまでにずれる**(実測: 176px ずれて隣の行を叩いた)
                    if !skippingSettle(step) { _ = try await settledSignature(phase: &phase) }
                    noteCodesThisStep.formUnion(SearchMatchCaveat.notes(locator: fallback ?? step.locator, target: element, start: start, now: snapshot,
                                                                        finger: finger, hasScrollFrame: step.scrollFrame != nil || step.scrollFrameRect != nil,
                                                                        swiped: true))
                    return (fallback, element)
                }
            }
            // 開始位置まで戻った = 飛び越した区間は見終えた
            if crossed > 0 { reverseSweepReachedStart = true; return nil }
            // 出発点が一覧の端だと戻り切っても「越えた」が起きない。前向きの払いで動いた行が全部出発前と同じ位置へ戻ったら止める
            if let start, ScrollRecoveryGeometry.reverseSweepBackAtStart(start: start.elements, beforeSweep: sweepStart.elements,
                                                                         now: snapshot.elements, region: container, vertical: vertical) {
                reverseSweepReachedStart = true
                return nil
            }
            // 反対の端まで戻った(もう動かない)なら、この画面には無い
            if heldStill {
                reverseSweepReachedStart = true
                return nil
            }
        }
        return nil
    }

    /// 逆走査のドラッグの後の読みで、そのドラッグが前面の覆いを閉じたか。判定は本番の払いと同じ2つを共有する
    /// (`modalClosedBySearchResult` = 探索の始めに控えた覆いが消えた / `swipeClosedCoverResult` = 対象の手前の物だけが消えて何も動かなかった)。
    /// 数は送った払い + 逆走査のドラッグ(文は「after N scroll(s)」)
    func coverClosedByReverseDrag(step: FlowStep, before: SnapshotResponse, after: SnapshotResponse) -> ScrollSearchResult? {
        let sent = (scrollSwipesThisStep ?? 0) + reverseSweepDragsSent
        let base = Self.searchBaselineBundleID(treeSession: before.sessionBundleID, launched: launchedBundleID)
        if let closed = modalClosedBySearchResult(after, previous: before, step: step, base: base, viaXCUITest: false, hintJumps: 0, swipes: sent) { return closed }
        guard let (target, _) = LocatorResolver.resolve(step: step, in: after, strictForAssert: true) else { return nil }
        return swipeClosedCoverResult(step: step, element: target, before: before, after: after,
                                      viaXCUITest: false, hintJumps: 0, swipes: sent)
    }

    /// 逆走査のドラッグの後に、払っていた容器が木から消えたときの結果(`ScrollRecoveryGeometry.sweptContainerGone`)。閉じたのがドラッグのせいかは言わない
    func sweptContainerGoneResult(step: FlowStep, container: FTRect) -> ScrollSearchResult {
        let sent = (scrollSwipesThisStep ?? 0) + reverseSweepDragsSent
        var result = ScrollSearchResult(found: false, fallback: nil, viaXCUITest: false, hintJumps: 0, swipes: sent)
        result.immediateRefusal = "\(ScrollSearchVerdict.refusalHeadline(for: step)): \(step.locatorSummary) — the scroll area being swept back"
            + " (\(StepTraceFormat.rect(container))) was no longer in the tree after \(sent) scroll(s): the sheet or dialog it was in most likely"
            + " closed or collapsed, so the search stopped instead of acting on what is now on the screen"
            + FailureTextLayout.remedyLine("If the target is behind it, close it first; if it is inside, name the scroll area inside it with scrollFrame:")
        result.modalStopped = true
        return result
    }

    /// 逆走査のドラッグが撃てなかったとき、起こしたアプリのプロセスが居ないと既存の生死の照会(`appAliveProbe` = iOS Simulator・
    /// `appProcessRunning` = Android)が答えたなら、不在の文。居る・答えない・起こしていない(止めた後)は nil = 従来どおり「見つからない」側
    func appGoneAfterFailedReverseDrag() async -> String? {
        guard let launched = launchedBundleID, let probe = appAliveProbe ?? appProcessRunning,
              await probe(launched) == false else { return nil }
        return AppProcessGone.messageAfterFailedDrag(launched: launched, sentSwipes: scrollSwipesThisStep ?? 0,
                                                     sentDrags: reverseSweepDragsSent)
    }

    /// `reverseSweepStop` を探索の結果へ写す(`appGone` / `immediateRefusal` は `scrollNotFoundMessage` が先頭で拾う)
    func adoptReverseSweepStop(into result: inout ScrollSearchResult) {
        switch reverseSweepStop {
        case .appGone(let text)?:
            result.appGone = text
            searchReportedAppGoneThisStep = true
        case .coverClosed(let stopped)?:
            result.immediateRefusal = stopped.immediateRefusal
            result.modalStopped = stopped.modalStopped
            result.swipeClosedCover = stopped.swipeClosedCover
        case nil:
            break
        }
    }

    /// 1 周の変位が `SettleMotion.restThresholdPt` 以内なら止まったとみなすか。**iOS だけ**。
    /// Android の一覧(RecyclerView 等)は這っている間もフリング中で、その間のタッチは「フリングを止める」に
    /// 消費されてタップにならない(M1Ultra で実測: 探索直後の tap が緑のまま行を選ばず、次の検証で赤)。
    /// Android は従来どおり枠・署名が完全に一致するまで待つ。
    /// **iOS の Flutter も外す**: Flutter は一覧が動いている間(慣性の這いを含む)その中の操作を全部塞ぐ(Scrollable の
    /// IgnorePointer = `isBlockingUserActions`)ので、這っている最中のタップは activate も合成タッチも効かず流れを止めるだけになる
    /// (E2EY-Flutter の折りたたみヘッダ: 1.98pt/周で「止まった」と読んで撃ち、緑のまま押せていなかった)。Flutter の木は
    /// 這いの間も毎回変わる(in-app は小数の枠)ので、完全な一致は「本当に止まった」を言える
    func restsWithinThreshold(_ moved: Double) -> Bool {
        !isAndroid && uiFramework != .flutter && moved <= SettleMotion.restThresholdPt
    }

    /// `settle: false` のステップの操作後の整定を飛ばすか。**飛ばすときは待つ代わりに次の解決を
    /// キャッシュ迂回にする**(`settledSignature` が副作用で立てていた印。立てないと Android で古い木を掴む)
    func skippingSettle(_ step: FlowStep) -> Bool {
        guard step.skipsSettle else { return false }
        nextResolveBypassesCache = true
        return true
    }

    /// 探索が要素を見つけた直後の後始末。**スワイプを撃った周回だけ**呼ぶ。戻り値は
    /// 「静止待ちが収束せず打ち切られた」= 呼び手はそれを注記に載せる。
    /// **順序に意味がある**(逆にすると Android で誤タップが再発する。実測)
    /// `afterInertialMove` = 探索の動きが慣性を残しうる(`swipeLeavesNoInertia` でない送り・ドラッグが1本でもあった)。
    /// false なら空打ちを撃たない —— 空打ちは慣性を吸うための操作で、吸う慣性が無いと空打ち自身が慣性を作る
    /// `returnsDrift`: 流れて縁で切られた行を戻す段(`SettleDriftClip`)を掛けるか。戻した後の2回目の呼び出しだけ false(戻しを繰り返さない)
    func settleAfterFind(step: FlowStep, element: ElementInfo,
                                 snapshot: SnapshotResponse, afterInertialMove: Bool, returnsDrift: Bool,
                                 phase: inout PhaseAccumulator) async throws -> Bool {
        // 順序:
        //  1. **空打ちの極小ドラッグ**: iOS(Compose)のスクロール容器は次の1タッチを
        //     消費してしまい、タップもプレスも効かない(2回目は効く)。原因は慣性が残っている間にタッチが届くこと
        //     (画素の静止まで待つ waitForSettle を挟めば届く。木を見る待ちは CMP の木が慣性中に凍るので解けない。
        //     FD-2.2)。待つと 2〜3 秒かかるので、ここは空打ち(約 0.3 秒)で肩代わりする。
        //     **横へ抜けるドラッグ**でその1回ぶんを肩代わりする。向きの根拠は
        //     `emptyDragEndX` に書いてある(縦に抜くと容器がスクロールとして消費し、
        //     直後のアサーションが壊れる / 矩形の中で離すとクリックとして成立してしまう)
        //  2. **静止待ち**: 空打ちでリストが微動するので、止まってから返す
        //  **uikit はスキップ**(容器がタッチを消費しない。RN は横抜き4ptが pressRetentionOffset
        //  20pt 内でクリック成立し scrollTo が行を選択した。S0100 実測。shouldEmptyDrag 参照)
        // **触る点が他の要素に取られるなら打たない**。空打ちは手前の要素
        // (タブバー等)に届き、そのボタンが反応してしまう
        // (実測: E2E-iOS の #txt_offscreen はタブバーの帯の中に出るため、
        // 空打ちでホームタブへ切り替わっていた)
        // **点は容器の中でありさえすればよい**(容器の1タッチを肩代わりするだけで、
        // 対象要素に当てる必要は無い)。そこで下端の a11y 空白帯に掛かるときは
        // 上へずらす —— 探索は「見えた瞬間」に止まるので、**1回の移動量が小さいほど
        // 対象は下端で見つかり**、ずらさないと空打ちが常に抑止される
        // (実測: CMP で scrollFrame 指定時に #row_40 が y=829 で見つかり、
        // 空打ちが飛ばされてタップが容器に吸われた。従来の全画面スワイプでは y=720)
        // **木が動きに遅れるブリッジ(XCUITest)は、押す直前に木を1枚だけ撮り直して座標を引き直す(待たない)**。
        // 見つけた木は慣性の途中に撮られている。押すまでに一覧が止まっていると、古い座標は隣の行の上で、全幅の行は
        // 縦に 4pt 抜くだけなので離す点も同じ行の中 = 隣の行のクリックが成立する(E2EX-CMP / Flutter のホームの最下段で
        // 隣の画面へ移った)。**止まるのを待ってはいけない** —— 慣性の途中の空打ちは指が触れて慣性を止める役も担っていて、
        // 待つと対象が流れ去る・ヘッダの裏に止まる(試して取り消した。MN-74.10)。
        // 撮り直した木に対象が居なければ見つけた木の座標のまま(従来どおり)
        var element = element
        var snapshot = snapshot
        if driver.treeLagsBehindMotion, shouldEmptyDrag(for: element, in: snapshot.elements, renderer: await emptyDragRenderer(for: element)) {
            let fresh = try await freshSnapshot(.afterOwnMove)
            if let (moved, _) = SameTargetResolution.resolve(step: step, original: element, originalElements: snapshot.elements,
                                                              in: fresh, strictForAssert: true) {
                element = moved
                snapshot = fresh
            }
        }
        let x: Double = element.frame.x + element.frame.width / 2
        let y: Double = min(element.frame.y + element.frame.height / 2,
                            snapshot.screen.y + snapshot.screen.height
                                - ScrollGeometry.bottomUncoveredBand - 1)
        var drag: (from: (x: Double, y: Double), to: (x: Double, y: Double))?
        if afterInertialMove, shouldEmptyDrag(for: element, in: snapshot.elements, renderer: await emptyDragRenderer(for: element)),
           EmptyDragGeometry.emptyDragIsSafe(x: x, y: y, of: element,
                                in: snapshot.elements, screen: snapshot.screen),
           let stroke = EmptyDragGeometry.emptyDragStroke(of: element, x: x, y: y, searching: step.direction,
                                             in: snapshot.elements, screen: snapshot.screen) {
            let (from, end) = stroke
            if EmptyDragGeometry.endsInSamePressable(from: from, to: end, of: element, vertical: EmptyDragGeometry.emptyDragSearchVertical(step),
                                                  alongAxisMinTravel: EmptyDragGeometry.emptyDragMinAlongAxisTravelPt, in: snapshot.elements, screen: snapshot.screen) {
                traceEmptyDrag(sent: false, from: from, to: end, pass: 1)
            } else {
                await emptyDrag(x: from.x, y: from.y, toX: end.x, toY: end.y)
                traceEmptyDrag(sent: true, from: from, to: end, pass: 1)
                drag = (from, end)
            }
        }
        // 空打ちは次のタッチのための操作なので残し、その後の静止待ちだけ飛ばす
        if skippingSettle(step) { return false }
        let settled = try await settleAfterScroll(step: step, found: element, foundIn: snapshot.elements, phase: &phase)
        // **空打ちの後も探索の向きへ流れ続けた回だけ、止まった位置へもう1回空打ちしてから返す**。空打ちのタッチが容器に
        // 吸われて慣性が止まらず、一覧が末尾を越えて引っ張られたまま止まると、次のタッチで引っ張りが解けて戻り、そのタッチは
        // クリックにならない(E2EX-CMP の無限スクロール・XCUITest: 250〜290pt 流れて 346..414 に止まり、撃った瞬間に +247pt 戻った)。
        // 2回目の空打ちがその戻りを吸う(この形は 1回のままだと 4 回中 4 回が赤・2回目ありで 6 回中 6 回が緑)。
        // **空打ち自身の送り(22pt)や逆向きの戻り(+123..152pt)では撃たない** —— 前者で撃つと2回目がさらに送ってタップが
        // 吸われ、後者は緑の回の形(MN-74.11)。**1周で動いてすぐ止まった段差でも撃たない**(隠れるバー・折りたたみ
        // ヘッダが縮んだ分。E2EY-CMP の隠れるバーで 2回目が指を下へ動かしてバーを戻し、24 回中 23 回が赤になった)
        let keptFlowing = drag.map {
            EmptyDragGeometry.keptFlowingAfterEmptyDrag(before: element.frame, after: settled.lastFrame, movingPolls: settled.movingPolls,
                                           dragFrom: $0.from, dragTo: $0.to,
                                           finger: FTSwipeDirection(rawValue: step.direction ?? "") ?? .up)
        } ?? false
        // **空打ちの後に流れて、進む側の縁で切られたまま止まった行は、流れた分だけ戻す**(`SettleDriftClip`)。切られた行の見えている
        // 所は縁の外の帯(画面の見出し等)の下のことがあり、押しても何も起きなかった(E2EX-CMP のホーム・実機 xcuitest で 10 回中 6 回)。
        // 流れ続けた形(下の2回目の空打ち)とは別: あちらは止まっていない
        let finger = FTSwipeDirection(rawValue: step.direction ?? "") ?? .up
        // 空打ち自身の送り(探索軸上の移動)より流れた回だけ(空打ちの送りだけで縁に掛かった行は戻さない = 指を逆へ動かすと隠れるバーを戻す。
        // keptFlowingAfterEmptyDrag の doc)
        let ownTravel = drag.map { abs($0.to.y - $0.from.y) } ?? 0
        // 枠は縮まずに文字だけ潰れた・消えた行も切られたと数える(帯の下まで描く一覧。`SettleDriftClip.textLost`)
        let textLost = settled.lastSeen.map {
            SettleDriftClip.textLost(found: element, in: snapshot.elements, settled: $0.element, in: $0.elements,
                                     scale: driver.pointScale)
        } ?? false
        let backJump = returnsDrift && drag != nil && !keptFlowing && settled.rested
            ? SettleDriftClip.backJump(found: element.frame, settled: settled.lastFrame, finger: finger, ownTravel: ownTravel,
                                       textLost: textLost) : nil
        var sentJump: Double?
        if let backJump {
            // dragGesture は量の 0.9 倍が minimumDragDistance を超えないと撃たない(`clipRecoveryMinimumJump`)ので小さい量は広げる
            let widened = (backJump < 0 ? -1.0 : 1.0) * max(abs(backJump), Self.clipRecoveryMinimumJump)
            if let area = keyboardFreeDragArea(insideOpenPanel(SearchContentRegion.region(step, in: snapshot) ?? snapshot.screen, in: snapshot,
                                                               finger: finger == .up ? .down : .up),
                                               screen: snapshot.screen,
                                               keyboard: KeyboardOcclusion.swipeBlockedFrame(in: snapshot)),
               await slowDrag(jump: widened, container: area, screen: snapshot.screen, vertical: true,
                              avoidingPickerWheelsIn: snapshot.elements, phase: &phase) { sentJump = widened }
        }
        if drag != nil {
            var facts = ["found": StepTraceFormat.frame(element.frame), "lastFrame": StepTraceFormat.frame(settled.lastFrame),
                         "movingPolls": String(settled.movingPolls), "rested": StepTraceFormat.bool(settled.rested),
                         "secondDrag": keptFlowing ? "considered" : "not-flowing", "pass": returnsDrift ? "1" : "2"]
            if textLost { facts["textLost"] = "true" }
            if let backJump {
                facts["clippedBack"] = StepTraceFormat.number(backJump)
                facts["clippedBackSent"] = sentJump.map(StepTraceFormat.number) ?? "refused"
            }
            trace(.settleAfterFind, facts: facts)
        }
        // 戻しの遅いドラッグも次のタッチを容器に吸わせうる(探索の見切れの寄せと同じ扱い = `leftInertia`)ので、空打ちと静止待ちをもう1回。
        // 戻しは慣性を残しうるので、撮り直した木の枠と ref で渡す(古い木で空打ちの安全を決めると隣の行の上で撃ちうる)
        if sentJump != nil {
            let fresh = try await freshSnapshot(.afterOwnMove)
            guard let (returned, _) = SameTargetResolution.resolve(step: step, original: element, originalElements: snapshot.elements,
                                                                    in: fresh, strictForAssert: true) else {
                return try await !settleAfterScroll(step: step, found: element, foundIn: snapshot.elements, phase: &phase).rested
            }
            return try await settleAfterFind(step: step, element: returned, snapshot: fresh, afterInertialMove: true,
                                             returnsDrift: false, phase: &phase)
        }
        guard drag != nil, keptFlowing else { return !settled.rested }
        let fresh = try await freshSnapshot(.afterOwnMove)
        guard let (stopped, _) = SameTargetResolution.resolve(step: step, original: element, originalElements: snapshot.elements,
                                                              in: fresh, strictForAssert: true) else {
            return !settled.rested
        }
        let againX = stopped.frame.x + stopped.frame.width / 2
        let againY = min(stopped.frame.y + stopped.frame.height / 2,
                         fresh.screen.y + fresh.screen.height - ScrollGeometry.bottomUncoveredBand - 1)
        guard EmptyDragGeometry.emptyDragIsSafe(x: againX, y: againY, of: stopped, in: fresh.elements, screen: fresh.screen),
              let againStroke = EmptyDragGeometry.emptyDragStroke(of: stopped, x: againX, y: againY, searching: step.direction,
                                                    in: fresh.elements, screen: fresh.screen)
        else { return !settled.rested }
        let (againFrom, againEnd) = againStroke
        if EmptyDragGeometry.endsInSamePressable(from: againFrom, to: againEnd, of: stopped, vertical: EmptyDragGeometry.emptyDragSearchVertical(step),
                                                 alongAxisMinTravel: EmptyDragGeometry.emptyDragMinAlongAxisTravelPt, in: fresh.elements, screen: fresh.screen) {
            traceEmptyDrag(sent: false, from: againFrom, to: againEnd, pass: 2)
            return !settled.rested
        }
        await emptyDrag(x: againFrom.x, y: againFrom.y, toX: againEnd.x, toY: againEnd.y)
        traceEmptyDrag(sent: true, from: againFrom, to: againEnd, pass: 2)
        return try await !settleAfterScroll(step: step, found: stopped, foundIn: fresh.elements, phase: &phase).rested
    }

    /// 空打ちの足跡。押せる要素の中で始まり終わる空打ちは Compose がクリックとして受けるので撃たない(撃たなかった回も残す)
    func traceEmptyDrag(sent: Bool, from: (x: Double, y: Double), to: (x: Double, y: Double), pass: Int) {
        func point(_ p: (x: Double, y: Double)) -> String { "\(Int(saturating: p.x.rounded())),\(Int(saturating: p.y.rounded()))" }
        trace(.emptyDrag, ["outcome": sent ? "sent" : "skipped-same-pressable",
                           "from": point(from), "to": point(to), "pass": String(pass)])
    }

    /// 見切れの寄せを広げるときの最小の量(pt/px)。`dragGesture` は量の 0.9 倍が `minimumDragDistance`(50)を
    /// 超えないと撃たない = 56 未満の寄せは撃たれずに払いへ落ちる。60 はそれを越える最小の切りのよい値
    static let clipRecoveryMinimumJump = 60.0


    /// 続く操作が同じ対象かを見る鍵(id、無ければラベル。どちらも無ければ空 = 照合しない)
    static func clipFactKey(_ element: ElementInfo) -> String {
        if let id = element.identifier, !id.isEmpty { return "#" + id }
        return element.label ?? ""
    }

    /// `ScrollSearchResult.clipRecoveryUnresolved` の文。はみ出し量は容器(viewport)の各縁からの最大値(単位は木と同じ)
    /// `acrossSearchAxisOnly` = 探索軸と直交する向きだけの見切れ(`TapTargetGeometry.isClippedOnlyAcrossSearchAxis`)。探索軸の送りでは直らないので、
    /// 寄せた事実でなく「その行を横(縦)に送る」書き方を言う
    static func clipRecoveryUnresolvedNote(element: ElementInfo, viewport: FTRect, sent: Int,
                                           acrossSearchAxisOnly: Bool = false, vertical: Bool = true) -> String {
        let f = element.frame
        let over = max(viewport.y - f.y, (f.y + f.height) - (viewport.y + viewport.height),
                       viewport.x - f.x, (f.x + f.width) - (viewport.x + viewport.width))
        if acrossSearchAxisOnly {
            let side = vertical
                ? ((f.x + f.width) - (viewport.x + viewport.width) > viewport.x - f.x ? "Right" : "Left")
                : ((f.y + f.height) - (viewport.y + viewport.height) > viewport.y - f.y ? "Down" : "Up")
            return "the element sticks out of the container \(vertical ? "sideways" : "vertically") by \(Int(saturating: over.rounded()))"
                + " — scrolling \(vertical ? "up or down" : "left or right") cannot bring it fully in; to show all of it, scroll the"
                + " \(vertical ? "row" : "column") it sits in (for example withScroll\(side)(scrollFrame: <that \(vertical ? "row" : "column")'s selector>) { … })"
        }
        return "sent \(sent) drag(s) to bring the element inside its container, but it still sticks out of the container by"
            + " \(Int(saturating: over.rounded())) — it was not fully inside when the search ended"
    }

    /// スクロール静止待ちの**基本予算**(回数 × 間隔 = 600ms)。多くのフリングはこの範囲で収まる。
    /// ここを超えても、**まだ減速しているうちは** scrollSettleMaxDeceleratingPolls まで待つ
    static let scrollSettleMaxPolls = 6
    /// 減速が続いている場合の周回上限(= 最大 2.4s)。**当たるのは異常**で、当たれば
    /// `settle-capped` が注記に出る —— 出たら「2.4 秒経っても減速し続ける画面」の実測を
    /// 取ってから見直すこと(数字を増やす前に、何が動き続けているのかを見る)。
    /// 基本予算の4倍にしてあるのは、600ms で打ち切られていた実測(全緑の run で 34 回・
    /// うち横カルーセルは 0.25 秒の肩代わりが消えると赤)に対して十分な余裕を取るため
    static let scrollSettleMaxDeceleratingPolls = 24
    /// screenLooksLike が不一致だったときに撮り直すまでの待ち(ms)。**遷移の描き終わりを待つだけ**なので
    /// スクロールの整定待ち(6×100ms)と同じオーダーに置く。長くすると失敗の確定が遅れる
    static let screenMatchRetryDelayMs = 600

    /// **端の判定(scrollToEdge の「続けて不変」)に使う署名 = 描かれていない残骸を除いた木**。
    /// XCUITest の木は、容器の外へ出た行のラベルを容器の縁へ寄せて積み(`OcclusionGeometry.stackedRefs`)、
    /// 容器の外の行も frame ごと残す(`TapTargetGeometry.outsideDeclaredScroller`)。その顔ぶれが撮るたびに
    /// 1つずつ揺れ、しかも整定の判定の後から遅れて出入りする(実測: E2E-iOS の一覧の先頭に止まったまま
    /// 63 ↔ 64 要素)ので、素の署名では端に着いても「不変」が成立せず上限まで払い切っていた
    /// (E2E-iOS の scrollToTop が 17 回中 9 回・1 回約 32 秒)。**整定の判定(`settledSignature`)には
    /// 使わない** —— あちらは「動いている最中か」を見るので、残骸の動きも動きとして数えてよい。
    ///
    /// **id とラベルも入れる**: 型と座標だけだと、同じレイアウトの面が同じ位置へスナップする容器
    /// (HorizontalPager・カルーセル)では送っても署名が変わらず、途中で端と誤認して緑のまま止まる
    /// (実測: E2EX-CMP のページャで page=4 → 2)。value は入れない(スライダー等が送りと無関係に動く)。
    /// **id とラベルを比べるのは `contentRegion`(送っている容器)の中の要素だけ**: 容器の外の表示
    /// (引っ張って更新の回数など)は送りの副作用で変わるので、入れると端でも「動いた」に見えて上限まで
    /// 送り続ける(実測: Flutter の RefreshIndicator で scrollToTop が refresh=25)。nil = 全要素
    ///
    /// **固有の id を持つ文字表示(staticText)はラベルを比べない**(id で足りる): 容器が画面全体のとき
    /// (CMP の XCUITest)、送りの副作用で変わる echo(引っ張って更新の `refresh=N`)が容器の中に入り、
    /// 上端で払うたびに「動いた」に見えて 120 秒の締切まで払い続けた(E2EX-CMP 引っ張って更新)。
    /// 面(other・cell 等)と id の無い・重複する要素はラベルを比べたまま(1面ずつ同じ位置へ並ぶページャ)
    ///
    /// **縦の送り(`vertical`)では、容器の外の文字表示と固有の id を持つ文字表示の x も比べない**: 中央寄せの回数の表示は、数が変わると
    /// 文字の幅と一緒に x が 1pt 未満動く(E2EX-Flutter の引っ張って更新で 20 本払い、更新が 9 回走った)。横の送りでは x が動きの証拠なので比べる
    ///
    /// `positionsOnly` = ラベルを比べない(id は比べる)・縦の送りでは x も比べない。払っていない間に中身が動いたかだけを見る(`EdgeGrace.restarts`)
    static func edgeSignature(_ snapshot: SnapshotResponse, contentRegion: FTRect?, vertical: Bool,
                              positionsOnly: Bool = false) -> String {
        let stacked = OcclusionGeometry.stackedRefs(snapshot.elements)
        var idCounts: [String: Int] = [:]
        for element in snapshot.elements { if let id = element.identifier { idCounts[id, default: 0] += 1 } }
        return snapshot.elements
            .filter { element in
                !stacked.contains(element.ref)
                    && TapTargetGeometry.outsideDeclaredScroller(
                        element, in: snapshot.elements, screen: snapshot.screen) == nil
            }
            .map { element -> String in
                let base = "\(element.type)|\(element.frame.x),\(element.frame.y)"
                if positionsOnly { return (vertical ? "\(element.type)|\(element.frame.y)" : base) + "|\(element.identifier ?? "")" }
                let isText = ElementInfo.normalizedType(element.type) == "staticText"
                let textBase = vertical ? "\(element.type)|\(element.frame.y)" : base
                if let region = contentRegion,
                   !region.containsClosed(x: element.frame.centerX, y: element.frame.centerY) {
                    return isText ? textBase : base
                }
                if let id = element.identifier, idCounts[id] == 1, isText {
                    return textBase + "|\(id)"
                }
                return base + "|\(element.identifier ?? "")|\(element.label ?? "")"
            }
            .joined(separator: ",")
    }

    /// 端の署名で id とラベルを比べる領域(`edgeSignature` の doc)。`scrollFrame` があればそれ、
    /// 無ければブリッジが払う画面中央を含む最小のスクロール可能な要素。どちらも無ければ nil
    func edgeContentRegion(step: FlowStep, in snapshot: SnapshotResponse) -> FTRect? {
        let finger = FTSwipeDirection(rawValue: step.direction ?? "") ?? .up
        if let container = scrollContainer(step: step, in: snapshot,
                                           vertical: finger == .up || finger == .down) {
            return container
        }
        let screen = snapshot.screen, other = finger == .up || finger == .down ? "horizontal" : "vertical"
        let keyboard = KeyboardOcclusion.resolve(reported: snapshot.keyboardFrame, in: snapshot.elements, screen: screen)
        return snapshot.elements
            .filter { $0.scrollable == true && $0.scrollAxis != other  // Android の申告で別の軸の容器は外す(`DeclaredScrollEdge.scrollContainerElement` と揃える)
                && !keyboard.isKeyboardChrome($0)  // キーボードの部品も外す(同上)
                && $0.frame.containsClosed(x: screen.centerX, y: screen.centerY) }
            .min { $0.frame.width * $0.frame.height < $1.frame.width * $1.frame.height }?
            .frame
    }

    /// 画面が静止するまで待ち、そのときの要素配置の署名を返す(scrollToEdge の整定待ち。到達判定は `edgeSignature`)。
    /// **横スクロールでは y が動かない**ので x と y の両方を入れる。
    /// ref は取り直しで振り直されるため使わない(型と座標だけで比較する)。
    /// 静止時点のスナップショットも返す(scrollToEdge のヒント跳躍が再利用する。
    /// 別途撮り直すと iOS xcuitest では1周 約380ms の追加になるため)
    ///
    /// **label を署名に入れてはいけない**(実測。入れると SwiftUI List で永久に
    /// 収束しない): 画面外まで含む行のうち 2 件が、静止画面でも取得のたびに別の行のラベルを
    /// 名乗り、A↔B で交互に振れ続ける(XCUITest が再利用セル群の古いラベルを読むため。
    /// frame は 1pt も動かない)。結果 settledSignature は毎回 6 poll を使い切り、
    /// scrollToEdge の「連続2回不変=端」も成立せず maxSwipes 上限まで回っていた
    /// (E2E-iOS/ios-xcuitest の scrollToTop で 44〜55s。同じ画面が in-app では 1.5s)。
    /// **判定したいのは「動いているか」なので frame だけで足りる**
    /// (settleAfterScroll も同じ理由で frame だけを見ている)。
    /// 逆に**ランナー側の captureSettled では label を外さない** — あちらは tap 直後の
    /// 「内容が更新されたか」を待つので、レイアウトが変わらずテキストだけ変わる更新を
    /// 取りこぼすと stale なツリーを返す
    /// 戻り値の `settled` は false = **ポーリング上限で打ち切った**(静止を確認できていない)。
    /// 呼び出し側は note にして可視化する。黙って返すと「毎回上限を使い切っているのに緑」が
    /// 続き、実際そうなっていた(ラベル振れによる非収束)
    /// `changed` = 収束するまでの間に**少なくとも1回**署名が変わったか(= 待った甲斐があったか)。
    /// 最初の2枚が既に一致していれば false。type 後のキーボード押し上げ待ちのように
    /// 「実際に救えた回だけ」を注記したい呼び出し側が使う(guard-retaken と同じ思想)
    func settledSignature(
        phase: inout PhaseAccumulator) async throws
        -> (signature: String, snapshot: SnapshotResponse, settled: Bool, changed: Bool) {
        func signature(_ snapshot: SnapshotResponse) -> String {
            snapshot.elements
                .map { "\($0.type)|\($0.frame.x),\($0.frame.y)" }
                .joined(separator: ",")
        }
        // **全周キャッシュを捨てて撮る**(Android のみ実費。iOS は素通し)。素取得だと
        // 遅れて公開された古いツリーが2回続けて同じ署名を返し、**動いている最中に
        // 「静止した」が成立する** —— しかも返す `last` が古い木なので、呼び出し側は
        // そのまま古い座標で解決する(settleAfterScroll と同じ理由)。
        // 落ち着いた画面なら 2 枚で返るので固定費は約 +130ms/呼び出しに収まる
        let clock = ContinuousClock()
        var start = clock.now
        nextResolveBypassesCache = true   // 次のロケータ操作は解決の 1 枚をキャッシュ迂回で撮る
        var last = try await freshSnapshot(.afterOwnMove)
        var previous = signature(last)
        var previousElements = last.elements
        var lastSnapshotMs = DurationConversion.milliseconds(clock.now - start)
        phase.snapshotMs += lastSnapshotMs
        var previousReadEnd = clock.now
        lastSettleEvidence = nil
        /// 2枚続けて同じ署名を見た = 次のステップへ渡せる(渡すのは呼び手 = `carrySettledTreeToNextStep`)。
        /// 静止の間隔は読み終わりどうしの差だが、2枚目の読みの所要は眠った時間ぶんまでしか数えない(読みが遅かった回に窓だけ伸ばさない)
        func carrying(_ tree: SnapshotResponse, readStart: ContinuousClock.Instant) {
            let end = clock.now
            let slept = readStart - previousReadEnd
            lastSettleEvidence = SettledTreeCarry(snapshot: tree, readEnd: end, stableFor: min(end - previousReadEnd, slept * 2))
        }
        // 変位の履歴(古い順)。**縮んでいる間は待つ**ので、周回上限は日常的には当たらない
        var motion: [Double?] = []
        for poll in 0..<Self.scrollSettleMaxDeceleratingPolls {
            let waitStart = clock.now
            try await Task.sleep(for: .milliseconds(
                SettlePolling.settleSleepMs(afterSnapshotMs: lastSnapshotMs,
                                   bypassing: bypassesCache(.afterOwnMove),
                                   treeLags: driver.treeLagsBehindMotion)))
            phase.waitMs += DurationConversion.milliseconds(clock.now - waitStart)
            start = clock.now
            last = try await freshSnapshot(.afterOwnMove)
            let current = signature(last)
            lastSnapshotMs = DurationConversion.milliseconds(clock.now - start)
            phase.snapshotMs += lastSnapshotMs
            if current == previous { carrying(last, readStart: start); return (current, last, true, !motion.isEmpty) }
            let displacement = SettleMotion.displacement(from: previousElements, to: last.elements)
            // 名前のある要素が全部 restThresholdPt 以内しか動かず、要素の出入りも無ければ止まったとみなす
            // (フリングの尾は署名が一致しないまま這い続ける。settleAfterScroll と同じ規律)
            if let displacement, restsWithinThreshold(displacement),
               last.elements.count == previousElements.count {
                return (current, last, true, true)   // 動きは閾値の内で残る = 次の解決は読み直す(控えない)
            }
            motion.append(displacement)
            previousReadEnd = clock.now
            previous = current
            previousElements = last.elements
            // 基本予算(6周)を超えて回すのは**まだ減速しているとき**だけ。
            // 横ばい・増加は等速のアニメーションで、待っても止まらない
            if poll + 1 >= Self.scrollSettleMaxPolls, !SettleMotion.isDecelerating(motion) { break }
        }
        return (previous, last, false, !motion.isEmpty)
    }


    /// 空打ちの所要。速いとフリングになり、遅いと長押しになる
    static let emptyDragSeconds: Double = 0.30

    /// スクロール探索直後の「空打ち」極小ドラッグ(呼ぶ条件は呼び出し側の判定を参照)。
    /// **in-app の drag は自前描画(Compose・Flutter)だけ**(それ以外は 501)なので、inapp-boost モードでは typeDriver=XCUITest へ
    /// 回さないとこの対策が丸ごと不発になる(= Compose の容器がタッチを1回吸ったままになり、
    /// 直後の tap/press が空振りする)。空打ちは補助でありこれ自体の失敗はステップの失敗にしない
    /// (両経路とも失敗したら黙って進む = `try?` と同じ扱い)
    func emptyDrag(x: Double, y: Double, toX: Double, toY: Double) async {
        swipeInertiaPending = false
        swipeInertiaDirection = nil
        try? await dragWithFallback(fromX: x, fromY: y, toX: toX, toY: toY,
                                    pressSeconds: FlowStep.defaultDragPressSeconds, durationSeconds: Self.emptyDragSeconds)
    }

    /// **座標ドラッグの唯一の入口**(空打ち・見切れ回復の slowDrag・ヒント跳躍の hintDrag)。
    /// in-app の drag は自前描画(Compose・Flutter)だけで、それ以外は 501 なので inapp-boost モードでは typeDriver=XCUITest へ回す。
    /// slowDrag / hintDrag が `driver.drag` を直に呼んで 501 を「失敗」として握りつぶすと、
    /// **in-app 主の run(利用者の既定の inapp-boost モード)では見切れ回復のドラッグが一度も出なくなる**
    /// (受け手の最小再現 R0020: 容器推定を直しても全画面スワイプに落ちて届かず not-found。
    /// MCP は HybridFallbackDriver が drag を転送するので同じ探索が通った)。
    /// 501 を見たら以後は latch して typeDriver から撃つ(emptyDrag と同じ規律)。
    /// typeDriver が無いブリッジ非対応はそのまま投げる(呼び手が「ドラッグできない」として扱う)
    /// `avoidingXCUITest`: XCUITest へ回る回だけ撃たずに `XCUITestDragAvoided` を投げる(主ドライバの 501 は撃っていない =
    /// 届いていない)。呼び手は撃てなかった扱いで別の手段へ進む。撃って投げた回は払いの記録に `drag-failed` で残す(見送った回は撃っていないので残さない)
    func dragWithFallback(fromX: Double, fromY: Double, toX: Double, toY: Double,
                          pressSeconds: Double, durationSeconds: Double,
                          avoidingXCUITest: Bool = false) async throws {
        func drag(_ target: AppDriver) async throws {
            try await target.drag(fromX: fromX, fromY: fromY, toX: toX, toY: toY,
                                  pressSeconds: pressSeconds, durationSeconds: durationSeconds)
        }
        let clock = ContinuousClock()
        let start = clock.now
        let path = FTSwipePath(fromX: fromX, fromY: fromY, toX: toX, toY: toY)
        // モーダルの関所を外したステップはドラッグを撃たない(撃っていない = 呼び手は撃てなかった扱い。`liftedModalFramesThisStep`)
        guard liftedModalFramesThisStep == nil else {
            logSearchGesture("drag-withheld-behind-modal", path: path, viaXCUITest: false, ms: 0, isGesture: false)
            throw DragWithheldBehindModal()
        }
        func viaFallback(_ td: AppDriver) async throws {
            guard !avoidingXCUITest else { throw XCUITestDragAvoided() }
            do { try await drag(td) } catch {
                logSearchGesture("drag-failed", path: path, viaXCUITest: true, ms: DurationConversion.milliseconds(clock.now - start))
                throw error
            }
            gestureDeliveredThisStep = true
            logSearchGesture("drag", path: path, viaXCUITest: true, ms: DurationConversion.milliseconds(clock.now - start))
        }
        if dragFallbackLatched, let td = typeDriver {
            try await viaFallback(td)
            return
        }
        do {
            try await drag(driver)
            gestureDeliveredThisStep = true
            logSearchGesture("drag", path: path, viaXCUITest: false, ms: DurationConversion.milliseconds(clock.now - start))
        } catch {
            guard DriverError.isBridgeIncapable(error), let td = typeDriver else {
                logSearchGesture("drag-failed", path: path, viaXCUITest: false, ms: DurationConversion.milliseconds(clock.now - start))
                throw error
            }
            dragFallbackLatched = true
            try await viaFallback(td)
        }
    }

    /// `dragWithFallback(avoidingXCUITest: true)` が XCUITest へ回すのを見送った印(撃っていない)
    struct XCUITestDragAvoided: Error {}
    /// `dragWithFallback` がモーダルの関所を外したステップで撃たなかった印(撃っていない)
    struct DragWithheldBehindModal: Error {}

    /// intent: swipe の用途(`FTSwipeIntent`)。in-app の Compose/Flutter は
    /// gesture かどうかだけを見る(混ぜるとジェスチャ画面が黙って空振りする)。
    /// Android ブリッジは edge のときだけ強いフリングを使う(`SwipeRequest.fling`)
    func swipeWithFallback(_ direction: FTSwipeDirection,
                                   intent: FTSwipeIntent = .gesture,
                                   path givenPath: FTSwipePath? = nil,
                                   guardingKeyboardIn givenSnapshot: SnapshotResponse? = nil,
                                   step keyboardStep: FlowStep? = nil,
                                   allowsFallback: Bool = true,
                                   holdingAfterKeyboardClose: Bool = false,
                                   phase: inout PhaseAccumulator) async throws -> Bool {
        let clock = ContinuousClock()
        var requestedPath = givenPath, keyboardSnapshot = givenSnapshot
        // 名指しの scrollFrame で軌跡を作れなかった払いは画面全体へ落とさない(DR-386)。キーボードを閉じて作れればそれで払い、作れなければ投げる
        if givenPath == nil, let noRoom = scrollFrameNoRoomThisStep {
            scrollFrameNoRoomThisStep = nil
            (requestedPath, keyboardSnapshot) = try await framedPathOrStop(noRoom, direction: direction, intent: intent, in: givenSnapshot,
                                                                          step: keyboardStep, phase: &phase)
        }
        // **path の無い払い(= ブリッジ既定の全画面)は、キーボードが出ているとその上を通る**(Android の Gboard は滑らせ入力で
        // 単語が欄へ入る)。キーボードの帯を除いた軌跡を与え、作れなければ副作用なく閉じる。木を渡さない呼び手は従来どおり
        var path = requestedPath
        if let requestedPath, let recorded = lastScrollPathScreen, recorded.path == requestedPath {
            path = try await clearingBottomGestureBand(requestedPath, frame: requestedPath.region ?? recorded.screen,
                                                       screen: recorded.screen)
        }
        // 帯から寄せた後の path を渡す(requestedPath を渡すと寄せが消え、注記だけ残って帯の中を払う)
        if let keyboardSnapshot, let keyboardStep {
            path = try await keyboardSafePath(path, direction: direction, in: keyboardSnapshot,
                                              step: keyboardStep, phase: &phase)
        }
        // 閉じた回は送らずに返す(呼び手は `keyboardClosedBeforeSwipe` を見て、閉じた後の木で対象を照合してから軌跡を作り直す)
        if holdingAfterKeyboardClose, keyboardClosedBeforeSwipe != nil { return false }
        // キーボードの帯へ寄せた後の始点で見る(寄せた始点がホイールに落ちることもある)
        var pickerNote: StepNote?
        if let keyboardSnapshot { (path, pickerNote) = avoidingPickerWheelStart(path, direction: direction, intent: intent, in: keyboardSnapshot) }
        // allowsFallback: false の呼び手は in-app の払いだけを求めている(ラッチは別の容器・古い枠の 501 でも立つ)
        let latched = allowsFallback && (path == nil ? swipeFallbackLatched : pathSwipeFallbackLatched)
        let sendsToTypeDriver = typeDriver != nil && (typeDriverGestures.contains("swipe") || latched)
        // 指で送る回だけ、押し上がったタブを避ける(in-app が 501 で断って回す回は下の catch で)
        if sendsToTypeDriver || !primaryCaptureOmitsSystemUI {
            let clear = try await fingerPathOffRestingBar(path, requested: requestedPath, direction: direction, in: keyboardSnapshot,
                                                          step: keyboardStep, phase: &phase)
            if clear.closedKeyboard, holdingAfterKeyboardClose { return false }
            path = clear.path
        }
        if sendsToTypeDriver, let td = typeDriver {
            let start = clock.now
            try await td.swipe(direction, intent: intent, path: path)
            gestureDeliveredThisStep = true
            notePickerStart(pickerNote)
            consumeSwipeBridgeNote(from: td)
            phase.actionMs += DurationConversion.milliseconds(clock.now - start)
            logSearchGesture("swipe-\(direction.rawValue)", path: path, viaXCUITest: true, ms: DurationConversion.milliseconds(clock.now - start),
                             direction: direction, edge: intent == .edge, note: td.lastActionNote)
            swipeInertiaPending = !swipeLeavesNoInertia(swipedViaXCUITest: true)
            swipeInertiaDirection = direction
            return true
        }
        do {
            let start = clock.now
            try await driver.swipe(direction, intent: intent, path: path)
            gestureDeliveredThisStep = true
            notePickerStart(pickerNote)
            consumeSwipeBridgeNote(from: driver)
            phase.actionMs += DurationConversion.milliseconds(clock.now - start)
            logSearchGesture("swipe-\(direction.rawValue)", path: path, viaXCUITest: false, ms: DurationConversion.milliseconds(clock.now - start),
                             direction: direction, edge: intent == .edge, note: driver.lastActionNote)
            swipeInertiaPending = !swipeLeavesNoInertia(swipedViaXCUITest: false)
            swipeInertiaDirection = direction
            return false
        } catch {
            // 「このブリッジでは不可」(501 / ルート不明 404)だけ XCUITest へ回す。
            // 409 を含めない理由は DriverError.isBridgeIncapable 参照。
            // **座標つきの swipe は in-app が 501 を返す**(in-app の swipe は座標を撃たず AX の scroll / contentOffset で
            // 動かす = 領域の枠が無いと絞れない)ので、scrollFrame 指定時の inapp-boost モードはここで XCUITest へ落ちる
            guard allowsFallback, DriverError.isBridgeIncapable(error), let td = typeDriver else { throw error }
            let clear = try await fingerPathOffRestingBar(path, requested: requestedPath, direction: direction, in: keyboardSnapshot,
                                                          step: keyboardStep, phase: &phase)
            if clear.closedKeyboard, holdingAfterKeyboardClose { return false }  // 断られた送りは届いていない
            path = clear.path
            let start = clock.now
            try await td.swipe(direction, intent: intent, path: path)
            gestureDeliveredThisStep = true
            notePickerStart(pickerNote)
            consumeSwipeBridgeNote(from: td)
            phase.actionMs += DurationConversion.milliseconds(clock.now - start)
            if !DriverError.isOneOffScrollRefusal(error) {
                if path == nil { swipeFallbackLatched = true } else { pathSwipeFallbackLatched = true }
            }
            logSearchGesture("swipe-\(direction.rawValue)", path: path, viaXCUITest: true, ms: DurationConversion.milliseconds(clock.now - start),
                             direction: direction, edge: intent == .edge, note: td.lastActionNote)
            swipeInertiaPending = !swipeLeavesNoInertia(swipedViaXCUITest: true)
            swipeInertiaDirection = direction
            return true
        }
    }

    /// 画面を送る払いの始点が Android のピッカーのホイールの上なら、同じ高さで横にずらした軌跡(判定は `PickerSwipeStart`)。
    /// path なしの払いはブリッジ既定の軌跡(`ScrollStartCover.androidDefaultSwipePath`)で確かめ、ずらすときだけ座標つきに替える
    /// (ストロークの時間・速さは path の有無で変わらない = `BridgeClient.strokeMs`)。ずらせなければ撃ったうえで注記。iOS は始点を知らない
    /// (path なしの払いは XCUITest が決める)・観測していないので見ない
    /// `note` = 送れたときに呼び手が `notePickerStart` で残す注記(送る前に残さない = 送らずに投げた回に注記だけ残る)
    func avoidingPickerWheelStart(_ path: FTSwipePath?, direction: FTSwipeDirection, intent: FTSwipeIntent,
                                  in snapshot: SnapshotResponse) -> (path: FTSwipePath?, note: StepNote?) {
        guard isAndroid,
              let effective = path ?? ScrollStartCover.androidDefaultSwipePath(finger: direction, intent: intent, screen: snapshot.screen)
        else { return (path, nil) }
        let decided = avoidingPickerWheelStart(effective, vertical: direction == .up || direction == .down, aim: effective.region,
                                               in: snapshot.elements, screen: snapshot.screen)
        return (decided.path == effective ? path : decided.path, decided.note)
    }

    /// 軌跡が決まっている送り(ドラッグ・明示の軌跡)の版。Android だけ・木が無ければそのまま。塞がれていたら元の軌跡と
    /// `.swipeStartedOnPicker`、ずらしたら `.swipeStartMovedOffPicker`(注記は送れた後に呼び手が `notePickerStart` で残す)
    func avoidingPickerWheelStart(_ path: FTSwipePath, vertical: Bool, aim: FTRect?, in elements: [ElementInfo]?,
                                  screen: FTRect) -> (path: FTSwipePath, note: StepNote?) {
        guard isAndroid, let elements else { return (path, nil) }
        switch PickerSwipeStart.decide(path: path, vertical: vertical, aim: aim, elements: elements, screen: screen,
                                       minimumSpan: PickerSwipeStart.minimumFreeSpanDp * driver.pointScale) {
        case .keep:
            return (path, nil)
        case .moved(let moved, _):
            return (moved, .swipeStartMovedOffPicker)
        case .blocked:
            return (path, .swipeStartedOnPicker)
        }
    }

    func notePickerStart(_ note: StepNote?) {
        if let note { noteCodesThisStep.insert(note) }
    }

    /// Android の下端のジェスチャ帯(ホーム・アプリ切替)の中から始まるスクロールの払いを帯の外へ寄せる(`ScrollGeometry.clearingBottomGestureBand(path:)`)。
    /// 寄せられない(枠が帯より上に出ていない)なら撃たずに断る —— 帯の中の払いはアプリを背面へ回す
    func clearingBottomGestureBand(_ path: FTSwipePath, frame: FTRect, screen: FTRect) async throws -> FTSwipePath {
        // 始点が帯の高さの上限より上なら問い合わせない(横向きは帯を控えないので、払うたびに dumpsys を撃つ = tap と同じ前置きの篩い。
        // 密度が 1 以下の回の上限の見積もりは `BottomGestureBandTap.maxBandHeightPx`)
        guard isAndroid,
              BottomGestureBandTap.mayLieInBand(y: path.fromY, screen: screen, pointScale: driver.pointScale),
              let band = await driver.backGestureEdgeWidths(), band.bottom > 0 else { return path }
        let cleared = ScrollGeometry.clearingBottomGestureBand(path: path, frame: frame, screen: screen, bottom: band.bottom)
        guard cleared.moved else { return path }
        guard let moved = cleared.path else {
            throw ScrollSwipeInBottomGestureBand(limit: screen.y + screen.height - band.bottom)
        }
        if swipeBridgeNoteThisStep?.contains(Self.scrollStartBottomBandNote) != true {
            swipeBridgeNoteThisStep = [swipeBridgeNoteThisStep, Self.scrollStartBottomBandNote].compactMap { $0 }
                .joined(separator: " / ")
        }
        return moved
    }

    static let scrollStartBottomBandNote = "the swipe was moved above the Android bottom gesture band (home / app switch)"

    /// 座標ドラッグの始点を選ぶ枠から Android の下端のジェスチャ帯を切り落とす(始点を帯の外・枠の中で選び、押せる要素・入力欄を
    /// 避ける処理もその中で効かせるため。選んだ後に帯の外へ動かすと、枠の外や押せる要素の上へ出うる)。`areas` を同じ線で切り、
    /// どれかが帯より上に出ていなければ nil。**帯を問い合わせるのは `startY`(元の枠で選んだ始点)が帯の高さの上限より下のときだけ**
    /// (`clearingBottomGestureBand` と同じ篩い。横向きは帯を控えないので、枠の下端で篩うと全画面の一覧のドラッグのたびに dumpsys を撃つ)
    /// **iOS は問い合わせずに、画面の下端から `bottomUncoveredBand` を常に切る**(ホームインジケータの帯。startY で篩わない =
    /// 始点は切った後に押せる要素・入力欄を避けて下へ動きうる。E2EY-CMP の全画面の一覧で寄せの始点が y=866/874 に置かれ、
    /// 直前に使ったアプリへ切り替わった。iOS にはこの後の `clearingBottomGestureBand` の砦が無い)
    func areasAboveBottomGestureBand(_ areas: [FTRect], startY: Double, screen: FTRect) async -> [FTRect]? {
        guard isAndroid else {
            return ScrollGeometry.areas(areas, above: screen.y + screen.height - ScrollGeometry.bottomUncoveredBand)
        }
        guard BottomGestureBandTap.mayLieInBand(y: startY, screen: screen, pointScale: driver.pointScale),
              let band = await driver.backGestureEdgeWidths(), band.bottom > 0 else { return areas }
        return ScrollGeometry.areas(areas, above: screen.y + screen.height - band.bottom)
    }


    /// swipe の応答の注記(`/scrollAction` の「入れ子の容器へ送った」等)を**撃った直後に消費**して
    /// このステップの `swipeBridgeNoteThisStep` へ合流する。同じ注記の繰り返し(長い探索)は1回だけ残す
    private func consumeSwipeBridgeNote(from acting: AppDriver) {
        guard let note = acting.lastActionNote, swipeBridgeNoteThisStep?.contains(note) != true,
              !BridgeMeasurementNote.isTraceOnly(note) else { return }
        swipeBridgeNoteThisStep = [swipeBridgeNoteThisStep, note].compactMap { $0 }.joined(separator: " / ")
    }
}

extension StepExecutor {
    /// 端末の状態を変えた後(開閉)に木が静まるのを待つ(rotateTo と同じ待ち = 2回続けて同じ署名)。
    /// 画面の大きさごと変わるので、直後の操作が変わる前の座標を撃たないように払う
    public func settleAfterDeviceChange() async {
        var phase = PhaseAccumulator()
        _ = try? await settledSignature(phase: &phase)
    }
}

/// スクロールの払いが Android の下端のジェスチャ帯の中にしか置けず、ツールが撃たずに断った(ブリッジは何も受け取っていない)。
/// 失敗の素性(`StepFailureKindProviding`)は名乗らない —— 合う種類が無い(引数の検査でもブリッジの断りでもない)ので欄ごと省く
struct ScrollSwipeInBottomGestureBand: Error, LocalizedError {
    let limit: Double
    var errorDescription: String? {
        "the swipe for the scroll lies inside the Android bottom gesture band (y >= \(Int(saturating: limit))), where a touch"
            + " is taken as home / app switch, so nothing was sent. Scroll the screen first so the frame comes up above the band"
    }
}
