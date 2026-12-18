import Foundation

extension StepExecutor {
    /// in-app が ref の tap を何も撃たずに断ったときの XCUITest への回し先。撃ち直しではない(501・断りはどれも in-app が何も撃たずに返した場合だけ)。
    /// 戻り値は送らずに止めた赤。送ったら nil で、注記は driverFallback へ足す。回せない error はそのまま投げる
    func tapAfterInAppRefusal(_ error: Error, element: ElementInfo, step: FlowStep, snapshot: SnapshotResponse,
                              driverFallback: inout String?, phase: inout PhaseAccumulator) async throws -> StepOutcome? {
        if case DriverError.realTouchElsewhere(let detail)? = error as? DriverError {
            guard let td = typeDriver else { throw error }
            return try await sendRealTouchAfterInAppRefusal(element, snapshot: snapshot, detail: detail, via: td,
                                                            driverFallback: &driverFallback, phase: &phase)
        }
        // 「activate 不発・合成タッチは効かない」(SwiftUI)の 501: 長押しと同じく XCUITest の木で引き直して ref で押す(木を撮る段でランナーの
        // セッションが今のアプリへ向く。座標を直に撃つと、直前のプロファイルのアプリに向いたままのランナーが「対象アプリが動いていない」(503)で
        // 断った = E2E-iOS で実測)。引き直せなければ座標
        guard DriverError.isBridgeIncapable(error), let td = typeDriver else { throw error }
        if try await !tapViaTypeDriver(td, step: step, phase: &phase) {
            try await td.tap(x: element.frame.centerX, y: element.frame.centerY)
        }
        // XCUITest の注記(押す前の待ちが上限で切れた等)。呼び手の末尾の合流は in-app 側を読むので、ここで足す
        driverFallback = Self.joinNotes(driverFallback, "fell back to XCUITest", td.lastActionNote)
        return nil
    }

    /// in-app が押す前の当たり判定で何も押さずに断った ref の tap(`DriverError.realTouchElsewhere`)を、同じ点へ XCUITest の本物のタッチで
    /// 送る(DR-306)= 人がそこを押したのと同じ結果。tap(ref:) の経路は hold == 0 だけ(長押しは press 側)。
    /// **XCUITest の送信が投げたら撃ち直さない**(DR-136: 届いたか分からない)。detail は表示だけ(分岐に使わない)。
    /// 戻り値は送らずに止めた赤(押す点がキーボード・別の窓の下)。送ったら nil で、注記は driverFallback へ足す
    private func sendRealTouchAfterInAppRefusal(_ element: ElementInfo, snapshot: SnapshotResponse, detail: String, via td: AppDriver,
                                        driverFallback: inout String?, phase: inout PhaseAccumulator) async throws -> StepOutcome? {
        let clock = ContinuousClock()
        // 座標を直に撃つと、前のアプリを向いたままのランナーが 503 で断った(tapAfterInAppRefusal の 501 の経路と同じ)ので木を1回読んでセッションを揃える。
        // 押す点はその木で同じ要素(一意の id か、同じ枠・ラベル)の今の枠の中心(in-app は撃つ前に枠を取り直す = 起動直後の
        // レイアウト確定で最大 120pt 動く。撮った時の枠だと隣の要素を押しうる)。ロケータで引き直さない(ワイルドカード・位置の
        // 指定は2つの木で別の要素に当たりうる = 別の行を押して緑)。照合できなければ撮った時の枠
        var phaseStart = clock.now
        let xcTree = try await td.snapshot()
        phase.snapshotMs += DurationConversion.milliseconds(clock.now - phaseStart)
        // in-app の木でも id が一意のときだけ照合を使う(in-app に同じ id が2つ・XCUITest に1つだと別の行の枠を押す)
        let uniqueInApp = element.identifier.map { id in id.isEmpty || snapshot.elements.filter { $0.identifier == id }.count == 1 } ?? true
        let pressFrame = (uniqueInApp ? ElementCorrespondence.sameElement(element, in: xcTree.elements)?.frame : nil) ?? element.frame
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
        phaseStart = clock.now
        try await td.tap(x: pressFrame.centerX, y: pressFrame.centerY)
        phase.actionMs += DurationConversion.milliseconds(clock.now - phaseStart)
        noteCodesThisStep.insert(.realTouchAfterInAppHitMiss)
        driverFallback = Self.joinNotes(driverFallback, StepNote.realTouchAfterInAppHitMiss.text + " (" + detail + ")", td.lastActionNote)
        noteCoverSuspect("another view", for: element)
        return nil
    }
}
