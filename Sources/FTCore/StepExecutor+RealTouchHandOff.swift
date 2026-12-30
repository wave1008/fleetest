import Foundation

extension StepExecutor {
    /// 座標のタップ。in-app が何も送らずに 501 で断った点(SwiftUI の activate 不発・キーボードの上・メニューを開く部品 等)は、
    /// **同じ点へ** XCUITest の本物のタッチで送る(要素で引き直すと、呼び手が避けた覆い・容器の外に戻る)。戻り値は回したときの注記。
    func tapPoint(x: Double, y: Double, via acting: AppDriver) async throws -> String? {
        do {
            try await acting.tap(x: x, y: y)
            return nil
        } catch {
            guard DriverError.isBridgeIncapable(error), let td = typeDriver, (td as AnyObject) !== (acting as AnyObject) else { throw error }
            try await td.tap(x: x, y: y)
            return Self.joinNotes("fell back to XCUITest", td.lastActionNote)
        }
    }

    /// in-app が ref の tap を何も撃たずに断ったときの XCUITest への回し先。撃ち直しではない(501・断りはどれも in-app が何も撃たずに返した場合だけ)。
    /// 戻り値は送らずに止めた赤。送ったら nil で、注記は driverFallback へ足す。回せない error はそのまま投げる
    func tapAfterInAppRefusal(_ error: Error, element: ElementInfo, step: FlowStep, snapshot: SnapshotResponse,
                              driverFallback: inout String?, phase: inout PhaseAccumulator) async throws -> StepOutcome? {
        if case DriverError.realTouchElsewhere(let detail)? = error as? DriverError {
            guard let td = typeDriver else { throw error }
            return try await sendRealTouchAfterInAppRefusal(element, step: step, snapshot: snapshot, detail: detail, via: td,
                                                            driverFallback: &driverFallback, phase: &phase)
        }
        // 「activate 不発・合成タッチは効かない」(SwiftUI)の 501: 長押しと同じく XCUITest の木で同じ要素を引き直して ref で押す(木を撮る段でランナーの
        // セッションが今のアプリへ向く。座標を直に撃つと、直前のプロファイルのアプリに向いたままのランナーが「対象アプリが動いていない」(503)で
        // 断った = E2E-iOS で実測)。同じ要素と言い切れなければ決めた枠の中心(座標)
        guard DriverError.isBridgeIncapable(error), let td = typeDriver else { throw error }
        try await tapViaTypeDriver(td, element: element, in: snapshot, phase: &phase)
        // XCUITest の注記(押す前の待ちが上限で切れた等)。呼び手の末尾の合流は in-app 側を読むので、ここで足す
        driverFallback = Self.joinNotes(driverFallback, "fell back to XCUITest", td.lastActionNote)
        return nil
    }

    /// in-app が押す前の当たり判定で何も押さずに断った ref の tap(`DriverError.realTouchElsewhere`)を、同じ点へ XCUITest の本物のタッチで
    /// 送る(DR-306)= 人がそこを押したのと同じ結果。tap(ref:) の経路は hold == 0 だけ(長押しは press 側)。
    /// **XCUITest の送信が投げたら撃ち直さない**(DR-136: 届いたか分からない)。detail は表示だけ(分岐に使わない)。
    /// 戻り値は送らずに止めた赤(押す点がキーボード・別の窓の下、今の枠が決まらない)。送ったら nil で、注記は driverFallback へ足す
    private func sendRealTouchAfterInAppRefusal(_ element: ElementInfo, step: FlowStep, snapshot: SnapshotResponse, detail: String, via td: AppDriver,
                                        driverFallback: inout String?, phase: inout PhaseAccumulator) async throws -> StepOutcome? {
        let clock = ContinuousClock()
        // 座標を直に撃つと、前のアプリを向いたままのランナーが 503 で断った(tapAfterInAppRefusal の 501 の経路と同じ)ので木を1回読んでセッションを揃える。
        // 押す点は撮った時の枠でなく**今の枠**(in-app は撃つ前に枠を取り直す = 撮った後に動きうる。`frameForRealTouch`)
        var phaseStart = clock.now
        let xcTree = try await td.snapshot()
        try yieldToDeclaredInterruption(in: xcTree)
        let current = try await frameForRealTouch(element, step: step, snapshot: snapshot, xcTree: xcTree, via: td)
        phase.snapshotMs += DurationConversion.milliseconds(clock.now - phaseStart)
        guard let (pressFrame, stillMoving) = current else {
            return StepOutcome(status: failedWithoutKind("cannot tap \(TapTargetGeometry.describe(element)): a real touch at its centre"
                + " lands on another view, and when the screen was read again the element was no longer where it had been, and either could not be told apart or had moved completely out of its container,"
                + " so nothing was sent"
                + FailureTextLayout.remedyLine("Wait for the screen to finish changing (check something that is there only afterwards), then tap again")))
        }
        // in-app の当たり判定はキーボードの窓を見ない = 中心がキーボード・別の窓の下でもアプリの view を名指しうる。
        // そこへ本物のタッチを送るとキーを打つので送らずに赤(何も押していない)
        if let cover = PointCover.at(x: pressFrame.centerX, y: pressFrame.centerY, in: snapshot)
            ?? PointCover.at(x: pressFrame.centerX, y: pressFrame.centerY, in: xcTree) {
            let what = cover == .keyboard ? "the software keyboard" : "an overlay window drawn above the app"
            return StepOutcome(status: failedWithoutKind("cannot tap \(TapTargetGeometry.describe(element)): a real touch at its centre"
                + " lands on another view, and the centre is under \(what), so nothing was sent"
                + FailureTextLayout.remedyLine(cover == .keyboard ? "Close the keyboard first (hideKeyboard()), then tap again"
                                                                 : "Dismiss it first, then tap again")))
        }
        guard TapTargetGeometry.isPointOnScreen(x: pressFrame.centerX, y: pressFrame.centerY, screen: xcTree.screen) else {
            return StepOutcome(status: failedWithoutKind("cannot tap \(TapTargetGeometry.describe(element)): a real touch at its centre"
                + " lands on another view, and when the screen was read again its centre was outside the screen, so nothing was sent"
                + FailureTextLayout.remedyLine("Bring it into view first (scroll: / scrollTo), then tap again")))
        }
        phaseStart = clock.now
        try await td.tap(x: pressFrame.centerX, y: pressFrame.centerY)
        phase.actionMs += DurationConversion.milliseconds(clock.now - phaseStart)
        noteCodesThisStep.insert(.realTouchAfterInAppHitMiss)
        driverFallback = Self.joinNotes(driverFallback, StepNote.realTouchAfterInAppHitMiss.text + " (" + detail + ")",
                                        stillMoving, td.lastActionNote)
        noteCoverSuspect("another view", for: element)
        return nil
    }

    /// 本物のタッチを送る今の枠。同じ要素が今どこにあるか決まらなければ nil(古い枠は押さない)。
    /// 実測(E2EX-RN の標準の日付ピッカー): 「翌月」の直後の日のマスは横へめくられる途中の枠で木に載り、id が無いので XCUITest の木と
    /// 照合できず、撮った時の枠 = 2列隣の日を押して緑だった。XCUITest の木 → in-app の撮り直し、の順に引く
    private func frameForRealTouch(_ element: ElementInfo, step: FlowStep, snapshot: SnapshotResponse, xcTree: SnapshotResponse,
                                   via td: AppDriver) async throws -> (frame: FTRect, note: String?)? {
        let startedOutside = leftItsContainer(element, in: snapshot, step: step)
        // in-app の木で1つに決まらない要素は、XCUITest の木の1つと照合しない(別の行の枠を押す)
        if ElementCorrespondence.isTheOnlyOne(element, in: snapshot.elements),
           case let read = try await settledFrame(of: element, startedOutside: startedOutside, step: step, first: xcTree, reader: td), read != .absent { return read.pressable }
        return try await settledFrame(of: element, startedOutside: startedOutside, step: step, first: try await driver.snapshot(), reader: driver).pressable
    }

    /// `absent` = その木に居ない(別の木で引き直してよい)・`leftContainer` = 居るが容器の外へ出切った(引き直さずに止める)
    private enum SettledFrame: Equatable {
        case at(FTRect, note: String?), absent, leftContainer
        var pressable: (frame: FTRect, note: String?)? { if case .at(let frame, let note) = self { return (frame, note) } else { return nil } }
    }

    /// 撮った時と同じ枠に居ればそれ。動いていたら、続けて読んだ2回が同じ枠になるまで読む(動きの途中の枠を押さない)。
    /// 時間を使い切っても動き続ける要素は最後に読んだ枠と `stillMovingNote`(人も動いている物を押す)
    /// 動いて容器の外へ出切っていたら `leftContainer`(その枠の中心は隣の物の上)。最初から外と読まれた対象は容器の推定が外れうるので止めない
    private func settledFrame(of element: ElementInfo, startedOutside: Bool, step: FlowStep, first: SnapshotResponse,
                              reader: AppDriver) async throws -> SettledFrame {
        guard var found = ElementCorrespondence.sameElementMoved(element, in: first.elements) else { return .absent }
        if ElementCorrespondence.near(found.frame, element.frame) { return .at(found.frame, note: nil) }
        var tree = first
        let clock = ContinuousClock()
        let start = clock.now
        while clock.now - start < ElementCorrespondence.movingFrameLimit {
            try await ElementCorrespondence.pauseBeforeReread(reader)
            tree = try await reader.snapshot()
            guard let again = ElementCorrespondence.sameElementMoved(element, in: tree.elements) else { return .absent }
            let still = ElementCorrespondence.near(again.frame, found.frame)
            found = again
            if still { return !startedOutside && leftItsContainer(found, in: tree, step: step) ? .leftContainer : .at(found.frame, note: nil) }
        }
        return !startedOutside && leftItsContainer(found, in: tree, step: step) ? .leftContainer : .at(found.frame, note: ElementCorrespondence.stillMovingNote)
    }

    private func leftItsContainer(_ element: ElementInfo, in tree: SnapshotResponse, step: FlowStep) -> Bool {
        (step.containerInference ?? true) && ContainerGeometry.isOutsideContainer(element, in: tree.elements, screen: tree.screen)
    }

    /// 中心が容器の外にある対象を押す前の読み直し(iOS だけ)。nil = 読み直しは要らない。`element` nil = 新しい木に居ないか、容器の外へ出切った
    /// (枠の中心は隣の物の上。後段の見えている部分の判定は「重なり無し」を通すので、ここで止める)。
    /// 動いていなくても読み直した木を返す(ref の表は最後に撮った木のもの)。
    /// 見えている部分の中心は座標で送るので、送る直前に枠を取り直すブリッジの守りが効かない。実測(E2EZ-iOS の Web の日付ピッカー):
    /// 「翌月」の直後の日はめくられる途中の枠で一覧に載り、右端に残った部分の中心 = 隣の日を押して緑だった(4/10)
    func settledOutOfContainerTarget(_ element: ElementInfo, in snapshot: SnapshotResponse, step: FlowStep,
                                     phase: inout PhaseAccumulator) async throws
        -> (element: ElementInfo?, snapshot: SnapshotResponse, note: String?)? {
        guard !isAndroid, TapTargetGeometry.isPartlyOutsideContainer(element, in: snapshot.elements, inferring: step.containerInference ?? true,
                                                                     scale: driver.pointScale) else { return nil }
        let clock = ContinuousClock()
        let start = clock.now
        defer { phase.snapshotMs += DurationConversion.milliseconds(clock.now - start) }
        var last = (element: element, snapshot: snapshot)
        while clock.now - start < ElementCorrespondence.movingFrameLimit {
            try await ElementCorrespondence.pauseBeforeReread(driver)
            let fresh = try await freshSnapshot(.afterOwnMove)
            guard let (again, _) = SameTargetResolution.resolve(step: step, original: last.element, originalElements: last.snapshot.elements,
                                                                in: fresh) else { return (nil, fresh, nil) }
            let still = ElementCorrespondence.near(again.frame, last.element.frame)
            last = (again, fresh)
            if still { return (leftItsContainer(last.element, in: last.snapshot, step: step) ? nil : last.element, last.snapshot, nil) }
        }
        return (leftItsContainer(last.element, in: last.snapshot, step: step) ? nil : last.element, last.snapshot, ElementCorrespondence.stillMovingNote)
    }

    /// `settledOutOfContainerTarget` の読み直しで対象が消えていたときの文(tap と hold)
    static func goneOutOfContainerMessage(verb: String) -> String {
        "the element was found partly outside its container, but when the screen was read again it was no longer there, or had moved completely out of the container. Nothing was \(verb)"
            + FailureTextLayout.remedyLine("Wait for the screen to finish changing (check something that is there only afterwards), then try again")
    }
}
