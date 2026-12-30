// StepExecutor+Actions+Tap.swift
// executeAction の tap(呼び手は StepExecutor+Actions.swift の switch)

import Foundation

extension StepExecutor {

    /// executeAction の `case "tap"`。nil = case を抜けて executeAction の末尾へ進む / 値 = その結果で executeAction を終える。
    /// 書き換える局所変数は `locals` で受け、どの出口でも `defer` で書き戻す(本文は case のときのまま)
    func executeTapCase(_ locals: inout ActionCaseLocals, step: FlowStep, action: String, clock: ContinuousClock,
                        actingDriver: AppDriver, switchedToFallbackDriver: Bool, status: StepResult.Status,
                        healedStep: FlowStep?, healedByFingerprint: Bool,
                        enabledWaitNote: String?, enabledWaitTimedOutMs: Int?,
                        phase: inout PhaseAccumulator) async throws -> StepOutcome? {
        var start = locals.start
        var snapshot = locals.snapshot
        var element = locals.element
        var driverFallback = locals.driverFallback
        var keyboardClosedThisStep = locals.keyboardClosedThisStep
        // 中のスイッチへ押す点を移した手は、書き戻すのは名指した外側
        var namedSwitchRow: ElementInfo?
        defer { locals.start = start; locals.snapshot = snapshot; locals.element = namedSwitchRow ?? element; locals.driverFallback = driverFallback; locals.keyboardClosedThisStep = keyboardClosedThisStep }
        // 押す直前の木で1回だけ移す(送り・閉じる・待ちの引き直しは step から外側を引くので、その後で呼ぶ)
        func aimAtNestedSwitch() {
            guard let inner = nestedSwitchToTouch(element, in: snapshot) else { return }
            driverFallback = Self.joinNotes(driverFallback, NestedSwitch.touchedNote(element))
            namedSwitchRow = element
            element = inner
        }
        // Web の文を丸ごと指した tap は、中の押せる部品が1つならそれを押す(文の中心は飾りの文字で、何も起きない)
        // (選ぶのは `LocatorResolver.resolveDetailed` = 引き直しても同じ物になる。ここは注記だけ)
        if LocatorResolver.sentenceHolding(element, for: step, in: snapshot.elements) != nil {
            driverFallback = Self.joinNotes(driverFallback,
                "pressed the only \(element.type) inside that text, \(TapTargetGeometry.describe(element))")
        }
        // 飲まれたタップの証跡(LastInteraction 参照)。**操作の前**に採る = 比較の基準は
        // 「この操作を撃つ直前の画面」でなければ意味がない
        await recordInteraction(step: step, element: element, in: snapshot)
        lastTapTarget = element
        armKeyboardAppearanceWaitAfterFieldTap(element, in: snapshot)
        driverFallback = Self.joinNotes(driverFallback, enabledWaitNote)
        // **注記が出るときは解決先を1回だけ名乗る**(受け手報告)。
        // 連鎖(`A||B`)や型+順序(`.textField[1]`)では**書いた文字列から解決先が読めない**ので、
        // 「無効だ」「覆われている」と言われても**どの要素の話か分からない**
        // (Material の TextInputLayout/TextInputEditText のように、同じ矩形に容器と
        // 入力欄が重なる画面で実際に詰まった)。型も出す = 容器と中身を見分ける鍵はそこ。
        // **注記が1つも無いステップには付けない** = 通常の出力量は変わらない
        var namedTarget = false
        func adviseTarget(_ advisory: String?) {
            guard let advisory else { return }
            if !namedTarget {
                namedTarget = true
                driverFallback = Self.joinNotes(driverFallback,
                    "resolved to \(TapTargetGeometry.describe(element)) (\(element.type))")
            }
            driverFallback = Self.joinNotes(driverFallback, advisory)
        }
        // **撃つ前に言えることは言う**(判定は MCP と共有。TapTargetGeometry.advisory)。
        // 失敗にはしない —— 無効な要素をわざと叩いて反応しないことを確かめる書き方は正当で、
        // `enabledIsFalse` も用意されている。**注記に混ぜて、後段の失敗から原因へ辿れるようにする**
        // (これが無いと「押したのに何も起きない」が後段のアサーションでだけ落ち、原因から遠い)
        // **「そもそも無効」は撃つ座標に依らない**ので、この時点で載せてよい。
        // 中身外しのほうは**frame の中心を撃つと決まってから**(下の visibleTapRect で
        // 見えている部分へ寄せることがあり、寄せたなら「背後へ抜けた」は嘘になる)
        // **キーボード下は木の遮蔽判定が原理的に拾えない**(inputView は子孫が全部除外された
        // 空葉になり、既存の空葉コンテナ除外で候補から外れる)ので、ブリッジ申告の
        // keyboardFrame でだけ判定する。**disabled より先**(座標に依らず言えるのは同じだが、
        // 実害はキーボード誤タップのほうが具体的で誤操作に直結する)。
        // **offscreen/missedContent はここに混ぜない**: 撃つ座標(visibleTapRect で寄せるか
        // frame の中心か)が決まってからでないと嘘になる(下記2箇所参照)。混ぜると
        // keyboard/disabled が2回付く(発覚したバグ)ので、この2つだけをここで確定する。
        // **申告 keyboardFrame はキー面だけ**なので木の chrome で広げ、chrome 自身とその
        // 部分木(地球儀キー等)は除外して渡す(KeyboardOcclusion の doc。MCP 側も同じ型で揃える)
        let tapKeyboardOcclusion = KeyboardOcclusion.resolve(reported: snapshot.keyboardFrame, in: snapshot.elements, screen: snapshot.screen)
        // 押すだけの tap はキーボードの下なら閉じてから届かせる(下の reachPastKeyboard)ので、覆われたまま撃つのは長押しだけ
        if (step.duration ?? FlowStep.defaultTapHoldSeconds) > 0 {
            adviseTarget(tapKeyboardOcclusion.advisory(for: element))
        }
        // 語の部分一致で長い文を引いた(撃つのは文の中心)。座標に依らないのでここで言える
        adviseTarget(LocatorResolver.partialTextTapAdvisory(for: step.locator, element: element, linkText: step.linkText))
        // **木に出ないオーバーレイ・ウィンドウ**も同じ理由でここでしか言えない
        // (覆っている実体が elements に1要素も載らない。OverlayWindowOcclusion の doc)。
        // keyboard と同じく座標に依らないので、この時点で載せてよい
        adviseTarget(OverlayWindowOcclusion.forNote(snapshot).advisory(for: element))
        // 帯の外に見えている部分があれば寄せる(bandClearedTap)ので警告は寄せられないときだけ。寄せない枝は `bandAdvisoryIfNotCleared`
        let topBandAdvisory = TapTargetGeometry.topSafeAreaAdvisory(
            for: element, safeAreaTop: snapshot.safeAreaTop, screen: snapshot.screen)
        let topBandCanBeCleared = TapTargetGeometry.topBandTapY(
            for: element.frame, safeAreaTop: snapshot.safeAreaTop, screen: snapshot.screen) != nil
        if !topBandCanBeCleared { adviseTarget(topBandAdvisory) }
        func bandAdvisoryIfNotCleared() { if topBandCanBeCleared { adviseTarget(topBandAdvisory) } }
        adviseTarget(enabledWaitTimedOutMs.flatMap { RowStatePart.isUsable(element, in: snapshot.elements) ? nil : TapTargetGeometry.disabledAfterWaitAdvisory(waitedMs: $0) }
            ?? TapTargetGeometry.disabledAdvisory(for: element))
        adviseTarget(duplicateRegionAdvisory(element, in: snapshot))
        // 文中リンク: 要素の中の文字列の位置を座標で撃つ(中心へ黙って落とさない)
        if let linkText = step.linkText {
            bandAdvisoryIfNotCleared()
            return try await executeTapLinkText(linkText, element: element, snapshot: snapshot,
                                                step: step, notes: driverFallback, phase: &phase)
        }
        // **長押しは tap の引数**(Shirates 準拠。`tap(sel, holdSeconds:)`)。0 より大きいときだけ
        // ブリッジの /press へ回す。in-app は座標ジェスチャを持たない(501)ので XCUITest へ
        // フォールバックする経路も長押し側だけが必要
        let hold = step.duration ?? FlowStep.defaultTapHoldSeconds
        if hold > 0 {
            aimAtNestedSwitch()
            // 操作可能な帯に中心を覆われたままなら、覆われていない見えている部分を座標で押す(薄ければ撃たない)
            switch await coveredTouchPlan(element, in: snapshot, step: step) {
            case .none:
                // 長押しは press(ref:) = ブリッジが frame の中心へ解決するので、座標に依る
                // チェーン(画面外・遮蔽・中身外し等)が言える。**見えている部分を押す回(`.part`)には言わない**
                // (中心を押していないのに「覆いに当たったかもしれない」と並ぶ)。**keyboard/disabled はここでは
                // 足さない**(上ですでに1回付けている。ここで足すと同文が2回付く)
                adviseTarget(await occlusionAdvisoryNoted(for: element, in: snapshot))
            case .refuse(let message): return StepOutcome(status: failedWithoutKind(message))
            case .part(let rect, let note):
                let band = await bandClearedTap(for: rect, snapshot: snapshot)
                if band == nil { bandAdvisoryIfNotCleared(); adviseTarget(await bottomBandWholeAdvisory(for: rect, screen: snapshot.screen)) }
                let viaXCUITest = try await gestureWithFallback(phase: &phase) {
                    try await $0.press(x: rect.centerX, y: band?.y ?? rect.centerY, duration: hold)
                }
                return StepOutcome(status: .passed, healedStep: healedStep,
                                   healedByFingerprint: healedByFingerprint,
                                   driverFallback: Self.joinNotes(driverFallback, note,
                                                                  band?.note,
                                                                  viaXCUITest ? "fell back to XCUITest" : nil,
                                                                  (viaXCUITest ? typeDriver : driver)?.lastActionNote))
            }
            if typeDriverGestures.contains("press") || pressFallbackLatched, let td = typeDriver {
                try await pressViaTypeDriver(td, element: element, in: snapshot, step: step, phase: &phase)
                bandAdvisoryIfNotCleared()
                return StepOutcome(status: .passed, healedStep: healedStep,
                                   healedByFingerprint: healedByFingerprint,
                                   driverFallback: Self.joinNotes(driverFallback,
                                                                  "fell back to XCUITest", td.lastActionNote))
            }
            do {
                start = clock.now
                if let band = await bandClearedTap(for: element.frame, snapshot: snapshot) {
                    try await actingDriver.press(x: element.frame.centerX, y: band.y, duration: hold)
                    driverFallback = Self.joinNotes(driverFallback, band.note)
                } else {
                    adviseTarget(await bottomBandWholeAdvisory(for: element.frame, screen: snapshot.screen))
                    try await RefExpectationScope.firing(element) {
                        try await actingDriver.press(ref: element.ref, duration: hold)
                    }
                }
                phase.actionMs += DurationConversion.milliseconds(clock.now - start)
                // 撃ったドライバの注記(XCUITest の押す前の待ちが上限で切れた等)
                driverFallback = Self.joinNotes(driverFallback, actingDriver.lastActionNote)
            } catch {
                // 「このブリッジでは不可」(501 / ルート不明 404)だけ XCUITest へ回す。
                // 409 を含めない理由は DriverError.isBridgeIncapable 参照
                guard DriverError.isBridgeIncapable(error), let td = typeDriver else { throw error }
                try await pressViaTypeDriver(td, element: element, in: snapshot, step: step, phase: &phase)
                bandAdvisoryIfNotCleared()
                pressFallbackLatched = true
                driverFallback = Self.joinNotes(driverFallback, "fell back to XCUITest", td.lastActionNote)
            }
            return nil
        }
        // **縁の帯に潜っているだけなら、撃つ前に1回だけ送って外す**。
        // 判定と手順は liftCoveredTarget の1箇所。type も同じものを通る
        if let lifted = try await liftCoveredTarget(
            element, in: snapshot, step: step, verb: "touching",
            snapshotSource: switchedToFallbackDriver ? .driver(actingDriver) : .primary, phase: &phase) {
            guard let liftedElement = lifted.element else {
                return StepOutcome(status: failed(.notFound, Self.coverLiftLostMessage(step, verb: "touching", after: lifted.snapshot)
                    + (await leftForegroundSuffix(snapshot.sessionBundleID))))
            }
            element = liftedElement
            snapshot = lifted.snapshot
            // **飲まれたタップの基準を撮り直す**: 送った後の画面が「撃つ直前」なので、
            // 古い基準のままだと自分のスクロールを「画面が変わった」と数えてしまう
            await recordInteraction(step: step, element: liftedElement, in: lifted.snapshot)
            lastTapTarget = liftedElement
            driverFallback = Self.joinNotes(driverFallback, lifted.note)
        }
        var keyboardVisiblePartTap: FTRect?
        var relitAfterClose = false
        switch try await reachPastKeyboard(
            element, in: snapshot, step: step, action: "tap", allowsVisiblePart: true, priorTap: nil,
            retapsFocusedField: actingDriver.retapsFocusedFieldWithoutPriorTap,
            snapshotSource: switchedToFallbackDriver ? .driver(actingDriver) : .primary, phase: &phase) {
        case nil: break
        case .refused(let message)?: return StepOutcome(status: .failed(message))
        case .visiblePart(let rect, let note)?:
            keyboardVisiblePartTap = rect
            driverFallback = Self.joinNotes(driverFallback, note)
        case .focusedVisiblePart?: preconditionFailure("focusesVisiblePart is false for this action")
        case .reached(let reached, let after, let note)?:
            element = reached
            snapshot = after
            await recordInteraction(step: step, element: reached, in: after)
            lastTapTarget = reached
            driverFallback = Self.joinNotes(driverFallback, note)
            keyboardClosedThisStep = true
            // 閉じた後の木には覆いの送りをまだ当てていない(送りは閉じる前の木で済んでいる)
            relitAfterClose = true
        }
        if keyboardClosedThisStep {
            switch try await settleCoverAfterKeyboardClose(
                element, in: snapshot, step: step, verb: "touching", relift: relitAfterClose, allowsVisiblePart: true,
                snapshotSource: switchedToFallbackDriver ? .driver(actingDriver) : .primary, phase: &phase) {
            case .refused(let message, let kind):
                return StepOutcome(status: kind.map { failed($0, message) } ?? .failed(message))
            case .settled(let settledElement, let settledSnapshot, let note):
                element = settledElement
                snapshot = settledSnapshot
                if relitAfterClose {
                    await recordInteraction(step: step, element: settledElement, in: settledSnapshot)
                    lastTapTarget = settledElement
                }
                driverFallback = Self.joinNotes(driverFallback, note)
            }
        }
        if keyboardVisiblePartTap == nil, !switchedToFallbackDriver, !actsOnFallbackTreeThisStep,
           let settled = try await settledOutOfContainerTarget(element, in: snapshot, step: step, phase: &phase) {
            guard let now = settled.element else {
                return StepOutcome(status: failed(.notFound, Self.goneOutOfContainerMessage(verb: "tapped")
                    + (await leftForegroundSuffix(settled.snapshot.sessionBundleID))))
            }
            snapshot = settled.snapshot
            element = now
            driverFallback = Self.joinNotes(driverFallback, settled.note)
            resolvedElementThisStep = now
            await recordInteraction(step: step, element: now, in: snapshot)
            lastTapTarget = now
        }
        var coverVisiblePartTap: FTRect?
        var rereadForCover = false
        // 覆いで断られて木を差し替えた回(1回まで)は、押す前の確かめを新しい木で最初から通す
        preparing: while true {
            // **出てきたばかりのダイアログ・シートの中を、本物の指と同じ経路で押す前だけ待つ**(切り替えの最中の tap は
            // UIKit に捨てられる。判定と根拠は PresentedOverlayTapWait)。打ち直さない・画素を撮らない
            if !noteCodesThisStep.contains(.waitedForPresentedOverlay), PresentedOverlayTapWait.shouldWait(framework: uiFramework, tapsWithSystemTouch: actingDriver.tapsWithSystemTouch,
                                                  target: element, previousTapTree: previousTapTree, current: snapshot) {
                try await Task.sleep(nanoseconds: UInt64(PresentedOverlayTapWait.transitionSeconds * 1_000_000_000))
                noteCodesThisStep.insert(.waitedForPresentedOverlay)
                driverFallback = Self.joinNotes(driverFallback, StepNote.waitedForPresentedOverlay.text)
                // **待った後の位置で撃つ**(切り替えの途中に読んだ木 = せり上がる slide のシートなら動く前の枠)。
                // 撮り直しは primary の木なので、fallback へ切り替えたステップでは引き直さない(寄せと同じ規律)。
                // **引けなければ撃たずに失敗**(撮った時点でブリッジの ref の表はこの木のもの = 待つ前の要素の ref は
                // 別の要素を指しうる。executor.md「撮ったら、その後に撃つ ref はその木から引き直す」)
                if !switchedToFallbackDriver {
                    let refreshed = try await freshSnapshot(.afterOwnMove)
                    guard let (moved, _) = SameTargetResolution.resolve(step: step, original: element,
                                                                         originalElements: snapshot.elements, in: refreshed) else {
                        return StepOutcome(status: failed(.notFound,
                            "the element was found, but after waiting for the dialog or sheet that had just appeared it"
                            + " could not be found again in the re-read screen. Nothing was tapped: the earlier reference"
                            + " would now point at another element"
                            + (await leftForegroundSuffix(refreshed.sessionBundleID))))
                    }
                    snapshot = refreshed
                    element = moved
                    resolvedElementThisStep = element
                    // 飲まれたタップの基準も撃つ直前の木にする(寄せた後と同じ)
                    await recordInteraction(step: step, element: moved, in: refreshed)
                    lastTapTarget = moved
                }
            }
            // **見えている部分が床に届かず、中心が容器の外に落ちる要素は撃たない**(撃つ先が無い)。
            // ref で撃つと frame の中心 = 容器の外の余白を叩き、何も押さないまま ok になる。
            // 床は既存の `minimumVisibleTapExtent`(新しい定数は置かない)を木の単位へ換算したもの
            // **操作可能な帯(タブ列・バー)に中心を覆われたままの対象**(送っても外れなかった・キーボードを閉じた後に覆われた)は、
            // 覆われていない見えている部分を押す。床に届かなければ撃たない(中心を撃つとタブへ遷移していた)
            if keyboardVisiblePartTap == nil { aimAtNestedSwitch() }
            // 容器の外で1回の送りでは外せない覆いの下に潜った対象は、撃つ点を決める前に断る(下の見えている部分の分岐を通る形でも)
            if keyboardVisiblePartTap == nil, let message = buriedOutsideContainerRefusal(element, in: snapshot, step: step) {
                await traceOuterClipReread(element, in: snapshot, step: step)
                return StepOutcome(status: failedWithoutKind(message))
            }
            // 中心が容器の外に落ちる要素は、下の「容器の中の見えている部分」(visibleTapRect)が先(撃つ点はそちらが決める)
            if keyboardVisiblePartTap == nil,
               TapTargetGeometry.visibleTapRect(for: element, in: snapshot.elements, inferring: step.containerInference ?? true,
                                   scale: driver.pointScale) == nil {
                switch await coveredTouchPlan(element, in: snapshot, step: step) {
                case .none: break
                case .part(let rect, let note):
                    coverVisiblePartTap = rect
                    driverFallback = Self.joinNotes(driverFallback, note)
                case .refuse(let message):
                    // 読み直しは primary の木なので、fallback の木で解決した手と、中のスイッチへ移した手では使わない
                    guard !rereadForCover, !switchedToFallbackDriver, !actsOnFallbackTreeThisStep, namedSwitchRow == nil
                    else { return StepOutcome(status: failedWithoutKind(message)) }
                    var reread = await rereadAfterStaleCover(element, in: snapshot, step: step)
                    if reread == nil { reread = try await waitOutCoverWithinWaitSeconds(element, in: snapshot, step: step, phase: &phase) }
                    guard let again = reread else { return StepOutcome(status: failedWithoutKind(message)) }
                    rereadForCover = true
                    element = again.element
                    snapshot = again.snapshot
                    resolvedElementThisStep = element
                    await recordInteraction(step: step, element: element, in: snapshot)
                    lastTapTarget = element
                    driverFallback = Self.joinNotes(driverFallback, again.note)
                    continue preparing
                }
            }
            break
        }
        if keyboardVisiblePartTap == nil, coverVisiblePartTap == nil, let thin = TapTargetGeometry.thinVisibleSliver(
            for: element, in: snapshot.elements, inferring: step.containerInference ?? true,
            scale: driver.pointScale) {
            return StepOutcome(status: failedWithoutKind(Self.thinVisibleSliverMessage(step, thin: thin)))
        }
        start = clock.now
        // **中心が容器の外に落ちる要素だけ、見えている部分の中心を座標で撃つ**
        // (visibleTapRect 参照)。ref で撃つとブリッジが frame の中心へ解決するので、
        // 壊れた frame ではそのまま容器の外を叩いて黙って飲まれる
        if let kbVisible = keyboardVisiblePartTap {
            // キーボードを閉じられず、上端だけが見えている。中心はキーボードの下なので見えている部分を撃つ
            bandAdvisoryIfNotCleared()
            driverFallback = Self.joinNotes(driverFallback, try await tapPoint(x: kbVisible.centerX, y: kbVisible.centerY, via: actingDriver))
        } else if let coverPart = coverVisiblePartTap {
            let band = await bandClearedTap(for: coverPart, snapshot: snapshot)  // 帯の注記は押す枠・送った後で見る
            if band == nil { bandAdvisoryIfNotCleared(); adviseTarget(await bottomBandWholeAdvisory(for: coverPart, screen: snapshot.screen)) }
            driverFallback = Self.joinNotes(driverFallback, try await tapPoint(x: coverPart.centerX, y: band?.y ?? coverPart.centerY, via: actingDriver))
            if let band { driverFallback = Self.joinNotes(driverFallback, band.note) }
        } else if let visible = TapTargetGeometry.visibleTapRect(for: element, in: snapshot.elements,
                                            inferring: step.containerInference ?? true,
                                            scale: driver.pointScale) {
            let band = await bandClearedTap(for: visible, snapshot: snapshot)
            if band == nil { bandAdvisoryIfNotCleared(); adviseTarget(await bottomBandWholeAdvisory(for: visible, screen: snapshot.screen)) }
            driverFallback = Self.joinNotes(driverFallback, try await tapPoint(x: visible.centerX, y: band?.y ?? visible.centerY, via: actingDriver))
            driverFallback = Self.joinNotes(driverFallback, "tapped the visible part (the reported frame's centre falls outside its container)")
            if let band { driverFallback = Self.joinNotes(driverFallback, band.note) }
        } else if let band = await bandClearedTap(for: element.frame, snapshot: snapshot) {
            // ref で撃つと frame の中心(帯の中)を押すので座標で撃つ
            adviseTarget(await occlusionAdvisoryNoted(for: element, in: snapshot))
            driverFallback = Self.joinNotes(driverFallback, try await tapPoint(x: element.frame.centerX, y: band.y, via: actingDriver))
            driverFallback = Self.joinNotes(driverFallback, band.note)
        } else {
            // 寄せずに frame の中心を撃つ = 座標に依るチェーンが言える経路。
            // **keyboard/disabled はここでは足さない**(上ですでに1回付けている。ここで足すと同文が2回付く)
            // 中心の覆いの注記は撃った後に決める: in-app が activate で押したら座標を撃っていない = 覆いに当たりえない
            // (UIKit の縁の帯・SwiftUI の貼り付くタブで、押せているのに「may have hit」が付いた)。失敗後の案内の疑いも捨てる
            let centreResult = await resolvingPaintOrder(snapshot, fetch: true, {
                TapTargetGeometry.occlusionAdvisoryResult(for: element, in: snapshot.elements, screen: snapshot.screen,
                                                          naming: $0)
            }, suppressed: \.namingSuppressed)
            // タッチを下へ通す層の名指しは出さない(`centreCoverPassesTouch`。撃つ前の木の ref で聞く)
            let centrePassesTouch = centreResult.text == nil ? false : await centreCoverPassesTouch(element, in: snapshot)
            let centreAdvisory = centrePassesTouch ? nil : centreResult.text
            // 抑止の事実は、注記を実際に出す所(下の2か所)でだけ残す
            func adviseCentre() {
                adviseTarget(centreAdvisory)
                adviseTarget(wrappedLinkAdvisory(for: element, in: snapshot))
                if centreResult.namingSuppressed { noteCodesThisStep.insert(.occluderNamingSuppressed) }
            }
            var centreCoverOnly = false
            // 撃ち方の判断なので名指しの抑止は掛けない(`.alwaysName`)
            if case .overlayCovering? = TapTargetGeometry.advisoryKind(for: element, in: snapshot.elements,
                                                                       screen: snapshot.screen, naming: .alwaysName,
                                                                       paintOrderIsReal: paintOrderIsReal(snapshot.elements)) {
                centreCoverOnly = true
            }
            // 撃つ前の確かめ(DR-233)と、iOS の断り(DR-234・DR-240)。中身と理由は `preTapDrawnCover` / `drawnCoverRefusal`
            let drawnCover = await preTapDrawnCover(element, in: snapshot, phase: &phase)
            // iOS: 覆いの枠の外に押せる厚みの帯が残れば、そこを押す(人は覆いの外に見えている部分を押せる。断るのは帯が床に届かないときだけ)
            if !isAndroid, let drawnCover,
               let clear = TapTargetGeometry.drawnCoverClearPart(of: element, cover: drawnCover.element, in: snapshot.elements,
                                                                 screen: snapshot.screen, inferring: step.containerInference ?? true,
                                                                 scale: driver.pointScale) {
                let name = drawnCover.element.identifier.map { "#\($0)" } ?? "a \(drawnCover.element.type)"
                trace(.coverDrawnCheck, ["reason": "clear-part-tapped", "part": StepTraceFormat.rect(clear)])
                noteCoverSuspect(name, for: element)
                // 座標で押す他の経路(見えている部分)と同じく、帯(ジェスチャ帯等)の寄せと注記を通す
                let band = await bandClearedTap(for: clear, snapshot: snapshot)
                if band == nil { bandAdvisoryIfNotCleared(); adviseTarget(await bottomBandWholeAdvisory(for: clear, screen: snapshot.screen)) }
                traceTapPointStack(target: element, point: (x: clear.centerX, y: band?.y ?? clear.centerY), in: snapshot)
                driverFallback = Self.joinNotes(driverFallback, try await tapPoint(x: clear.centerX, y: band?.y ?? clear.centerY, via: actingDriver))
                driverFallback = Self.joinNotes(driverFallback, "touched the part of the target outside \(name), whose text"
                    + " (\"\(drawnCover.text)\") the screen shows over the target's centre")
                if let band { driverFallback = Self.joinNotes(driverFallback, band.note) }
                phase.actionMs += DurationConversion.milliseconds(clock.now - start)
                lastInteraction?.fired = true
                driverFallback = Self.joinNotes(driverFallback, actingDriver.lastActionNote)
                return nil
            }
            if let refusal = drawnCoverRefusal(drawnCover, step: step) {
                return StepOutcome(status: failedWithoutKind(refusal))
            }
            adviseTarget(await bottomBandWholeAdvisory(for: element.frame, screen: snapshot.screen))  // 送った後の枠で見る
            let declaredPart = DeclaredVisibleFrame.lastResortTapRect(for: element, scale: driver.pointScale)  // 確かめを全部通した後だけ(理由は doc)
            traceTapPointStack(target: element, point: declaredPart.map { (x: $0.centerX, y: $0.centerY) }
                                   ?? (x: element.frame.centerX, y: element.frame.centerY), in: snapshot)
            do {
                if let part = declaredPart {  // 押すのは中心ではない = 中心の覆いの疑いは捨てる
                    driverFallback = Self.joinNotes(driverFallback, try await tapDeclaredVisiblePart(part, snapshot: snapshot, driver: actingDriver))
                    lastInteraction?.coverSuspect = nil; lastInteraction?.axHitSuspect = nil
                } else {
                    // 撃つ前の当たり判定が別の要素に届くと答えた回は、in-app で押さずに下の catch から本物のタッチへ回す(まだ何も送っていない)
                    if typeDriver != nil, !switchedToFallbackDriver, let elsewhere = realTouchElsewhereThisStep, elsewhere.ref == element.ref {
                        throw DriverError.realTouchElsewhere(detail: "lands on \(elsewhere.landed)")
                    }
                    // XCUITest へ回せる(typeDriver がある)ときだけ、in-app に「別の view に当たるなら押さずに断れ」と頼む
                    try await RefExpectationScope.firing(element) {
                        try await RealTouchHandOffScope.firing(when: typeDriver != nil) { try await actingDriver.tap(ref: element.ref) }
                    }
                    let pressedByActivate = actingDriver.lastTapDelivery == .activate
                    if !(centreCoverOnly && pressedByActivate) { adviseCentre() }
                    if let drawnCover {
                        // ここへ来るのは Android だけ(iOS は上で断る)= 座標で撃った = そちらに当たったかもしれない
                        let name = drawnCover.element.identifier.map { "#\($0)" } ?? "a \(drawnCover.element.type)"
                        noteCodesThisStep.insert(.tapTargetDrawnOver)
                        driverFallback = Self.joinNotes(driverFallback,
                                                        StepNote.tapTargetDrawnOver.text + " (\(name), which reads \"\(drawnCover.text)\")")
                        noteCoverSuspect(name, for: element)
                    }
                    // 読むのは ref で撃った直後だけ(値は撃った tap のもの。どの操作も頭で消すので前の操作の値は残らない)
                    if let miss = actingDriver.lastTapHitAreaMiss {
                        let centre = "(\(Int(saturating: miss.x.rounded())), \(Int(saturating: miss.y.rounded())))"
                        switch miss.kind {
                        case .receivedBy(let receiver):
                            noteCodesThisStep.insert(.inAppTapOutsideHitArea)
                            driverFallback = Self.joinNotes(driverFallback, StepNote.inAppTapOutsideHitArea.text
                                + " (\(receiver) at \(centre))")
                            noteCoverSuspect("another view (\(receiver))", for: element)
                        case .activationPoint(let x, let y):
                            noteCodesThisStep.insert(.inAppActivationPointOffCentre)
                            driverFallback = Self.joinNotes(driverFallback, StepNote.inAppActivationPointOffCentre.text
                                + " (activation point (\(Int(saturating: x.rounded())), \(Int(saturating: y.rounded()))), centre \(centre))")
                        case .movedBeforeFire:
                            noteCodesThisStep.insert(.staleRefAtTap)
                            driverFallback = Self.joinNotes(driverFallback, StepNote.staleRefAtTap.text + " (at \(centre))")
                        }
                    }
                    // 本物のタッチは別の要素に届くと分かっていたのに、回す先(XCUITest のブリッジ)が無く in-app で押した回
                    if typeDriver == nil, let elsewhere = realTouchElsewhereThisStep, elsewhere.ref == element.ref,
                       noteCodesThisStep.insert(.inAppTapOutsideHitArea).inserted {
                        driverFallback = Self.joinNotes(driverFallback, StepNote.inAppTapOutsideHitArea.text + " (\(elsewhere.landed))")
                    }
                    // activate で押した = 座標を撃っていない = 撃つ前の判定や当たり判定の申告から立った「覆いかも」の疑いは失敗後の案内に使わない
                    if pressedByActivate { lastInteraction?.coverSuspect = nil; lastInteraction?.axHitSuspect = nil }
                }
            } catch {
                // in-app が何も撃たずに断ったら XCUITest へ回す(tapAfterInAppRefusal。ref は別名前空間なので枠の中心か引き直し)。
                // 申告の可視域を押した失敗は中心へ押し直さない
                guard declaredPart == nil else { throw error }
                adviseCentre()
                if let stop = try await tapAfterInAppRefusal(error, element: element, step: step, snapshot: snapshot,
                                                             driverFallback: &driverFallback, phase: &phase) { return stop }
            }
        }
        phase.actionMs += DurationConversion.milliseconds(clock.now - start)
        lastInteraction?.fired = true   // 撃った後の読みが木の変化を観測する起点(LastInteraction.treeChangedAfterFire)
        // ドライバが「無言 no-op になり得る経路を通った」と申告した注記(例: InAppBridge の activate 不発→合成タッチ)。失敗ではないので載せて可視化するだけ。
        // **代入ではなく合流**: 上書きすると直前に積んだ注記(無効な要素・中身外し)が、activate 不発のような**まさに飲まれた場面**で消える
        driverFallback = Self.joinNotes(driverFallback, actingDriver.lastActionNote)
        return nil
    }

    /// 折り返した文中リンクの中心が同じ段落の別の文字に落ちるときの、`linkText:` の案内(判定は `LinkTextLocator.androidParagraphOfMissedLink`)
    func wrappedLinkAdvisory(for element: ElementInfo, in snapshot: SnapshotResponse) -> String? {
        guard isAndroid, let label = element.label,
              let paragraph = LinkTextLocator.androidParagraphOfMissedLink(element, in: snapshot.elements, scale: driver.pointScale) else { return nil }
        let holder = paragraph.identifier.flatMap { SelectorNaming.isWritableIdentifier($0) ? "#\($0)" : nil } ?? "<the paragraph>"
        return "the target is a link that wraps onto another line, so the centre of its frame falls on other text of the same paragraph"
            + " — write tap(\"\(holder)\", linkText: \"\(label)\") to press the link's own text"
    }

    /// 撃つ点を決めた木(`snapshot`)で、その点を含む要素を木の順の後ろ(= 手前に描かれる側に多い。塗り順ではない)から最大5件、足跡へ残す。
    /// 新しい読みは足さない(測る口。判定には使わない)
    func traceTapPointStack(target: ElementInfo, point: (x: Double, y: Double), in snapshot: SnapshotResponse) {
        let hits = snapshot.elements.filter {
            $0.ref != target.ref && $0.frame.x <= point.x && point.x <= $0.frame.x + $0.frame.width
                && $0.frame.y <= point.y && point.y <= $0.frame.y + $0.frame.height
        }
        var facts = ["point": "\(StepTraceFormat.number(point.x)),\(StepTraceFormat.number(point.y))",
                     "target": TapTargetGeometry.describe(target), "n": String(hits.count)]
        for (i, e) in hits.reversed().prefix(5).enumerated() {
            var id = "-"
            if let raw = e.identifier, !raw.isEmpty { id = "#" + raw }
            var label = ""
            if let raw = e.label {
                let text = FlowMatchMode.normalizeInvisibleCharacters(raw)
                if !text.isEmpty { label = " \"" + String(text.prefix(30)) + "\"" }
            }
            facts["c\(i + 1)"] = "\(e.type) \(id) \(StepTraceFormat.frame(e.frame))\(label)"
        }
        trace(.tapPointStack, facts: facts)
    }
}
