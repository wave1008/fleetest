import Foundation

// tap の送りの探索が「見つからない」で終わる直前、アプリの XCUITest の木を1回だけ照会して押す(DR-254)。
// 原因: in-app の木は isAccessibilityElement の view を葉として降りない(InAppSnapshot の「AX 子の探索」)。標準アプリのリマインダーの
// 行は in-app では1つの `clickable "題名、未実行、今日 7:30"` で、XCUITest の木だけが完了ボタン `button "円"` を持つ
// (MCP = XCUITest で書いた `tap("円")` が本番だけ赤)
extension StepExecutor {
    enum XCUITestTreeTapResult {
        /// 照会しなかった・XCUITest の木にも無かった(失敗文は従来のまま)
        case notApplicable
        /// 押した
        case tapped(StepOutcome)
        /// 一致はあったが押さなかった(失敗文へ添える事実)
        case refused(String)
    }

    /// 呼び手は送りの探索が見つけられなかった tap の失敗の直前だけ(送りごとには呼ばない)。
    /// **XCUITest の木はモーダルの裏の要素も残す**ので、一致だけで押さない = 一意・中心が画面の中・XCUITest が押せる(`isHittable`)と答える・
    /// in-app の木で中心がキーボード・手前の別ウィンドウ・ページの別の部品の下でない、の全部を満たしたときだけ中心を押す。**撃ち直さない**(DR-136)
    func tapViaXCUITestTreeAfterSearchMiss(step: FlowStep, notes: String?, phase: inout PhaseAccumulator) async -> XCUITestTreeTapResult {
        guard !isAndroid, step.action == "tap", step.linkText == nil, let locator = step.locator,
              let xcuitest = typeDriver else { return .notApplicable }
        // 序数は木の並びに依存し、モードで別の要素を指しうる(`ordinalWithoutScope`)
        if locator.hasUnscopedOrdinal || (step.fallbacks ?? []).contains(where: \.hasUnscopedOrdinal) { return .notApplicable }
        guard let bundleID = consultBundleID() else { return .notApplicable }
        guard let tree = await readAppXCUITestTree(xcuitest: xcuitest, bundleID: bundleID, phase: &phase) else { return .notApplicable }
        guard let (element, usedFallback) = LocatorResolver.resolve(step: step, in: tree) else {
            noteCodesThisStep.insert(.xcuitestTreeNoMatch)
            return .notApplicable
        }
        let f = element.frame
        let at = "(\(Int(saturating: f.centerX.rounded())), \(Int(saturating: f.centerY.rounded())))"
        let head = "the app's XCUITest tree has \(TapTargetGeometry.describe(element)) at \(at)"
        // 一意性は実際に一致した側(代替セレクタを含む)で見る。明示の序数は曖昧さを引き受けている
        let matched = usedFallback ?? locator
        if matched.index == nil,
           let all = LocatorResolver.candidates(matched, elements: tree.elements, screen: tree.screen), all.count > 1 {
            return .refused("\(head), but it matched \(all.count) elements there, so it was not pressed")
        }
        let s = tree.screen
        guard f.width > 0, f.height > 0, f.centerX >= 0, f.centerX <= s.width, f.centerY >= 0, f.centerY <= s.height else {
            return .refused("\(head), but its centre is outside the screen, so it was not pressed")
        }
        guard (try? await xcuitest.hitTest(ref: element.ref)) == .hittable(true) else {
            return .refused("\(head), but XCTest does not report it hittable there, so it was not pressed")
        }
        // 押す点: 折り返した要素(2行の外接矩形)は中心が行間に落ちる = XCTest の押す点が枠の中・中心から離れていればそれを押す。
        // 押せるかの門は ref 版のまま(押す点は素性の問いでしか返らないので、ここだけもう1回聞く)
        let hit = await Self.linkHitPoint(child: element, in: tree.elements, via: xcuitest)
        let px = hit?.x ?? f.centerX, py = hit?.y ?? f.centerY
        let pressedAt = "(\(Int(saturating: px.rounded())), \(Int(saturating: py.rounded())))"
        // 中心が画面の中でも、一覧の縁で切れた要素の押す点は画面の外に出る(実測: 横向きで上へ送り過ぎたチェックボックスの点が y=-4 =
        // ステータスバーのタップになり一覧が先頭へ戻った)。中心へ戻さない(中心は切り取られている)
        guard TapTargetGeometry.isPointOnScreen(x: px, y: py, screen: s) else {
            return .refused("\(head), but the point XCTest presses \(pressedAt) is outside the screen, so it was not pressed"
                            + " (scroll: \(TapTargetGeometry.scrollTowardPoint(x: px, y: py, screen: s)) searches toward it)")
        }
        // 手前の覆いは in-app の木で見る(判定は DR-253 の文中リンクと同じ)。読めなければ押さない
        guard let inApp = try? await driver.snapshot() else {
            return .refused("\(head), but the in-app tree could not be read to check what covers it, so it was not pressed")
        }
        // 探索の始めに開いていたモーダルが今の in-app の木で閉じていたら押さない(`ScrollSearchVerdict.modalGone`): 閉じた後の画面の、モーダルの裏だった
        // 要素を押すことになる(CMP のメニューの形: 探索が止まった後にここが `#btn_back` を押して緑)。開いたままなら下の枠の門に任せる
        if let start = modalAtSearchStart, ScrollSearchVerdict.modalGone(start: start.scope, startElements: start.elements, now: inApp, open: searchOpenCover) {
            traceModalWatch("before-xcuitest-press", inApp)
            return .refused("\(head), but the modal (\(start.scope.frames.map { StepTraceFormat.rect($0) }.joined(separator: ", "))) that was open when the search began is gone, so it was not pressed")
        }
        // 申告の無い木で探索の始めに控えた暗幕が今の in-app の木から消えていたら押さない(同じ理由。DR-331 の止めの後にここが裏を押す)
        if let scrim = scrimAtSearchStart, !inApp.elements.isEmpty, !SheetScrim.persists(scrim, in: inApp) {
            return .refused("\(head), but the sheet's dimmed background at \(StepTraceFormat.rect(scrim.frame)) that was in front when the search began is gone, so it was not pressed")
        }
        if let cover = PointCover.at(x: px, y: py, in: inApp) {
            let what = cover == .keyboard ? "the software keyboard" : "an overlay window drawn above the app"
            return .refused("\(head), but the point to press \(pressedAt) is under \(what) in the in-app tree, so it was not pressed")
        }
        // in-app は手前の別ウィンドウを overlayWindowFrames で申告しない(上の PointCover では分からない)ので、落とした要素の申告で見る
        let driver = self.driver
        let underFrontWindow = if let hit {
            await FrontWindowCoverMatch.pointIsCovered(element, point: hit, page: inApp) { await driver.touchLands(x: $0, y: $1, refs: $2) }
        } else { FrontWindowCoverMatch.isCovered(element, page: inApp) }
        if underFrontWindow {
            return .refused("\(head), but a window in front of the app covers it, so it was not pressed")
        }
        switch await ScrollContainerTouch.miss(element, point: (px, py), in: tree.elements, page: inApp, ask: { await driver.touchLands(x: $0, y: $1, refs: $2) }) {
        case .outside(let container):
            return .refused("\(head), but the point to press \(pressedAt) is outside its scroll container \(StepTraceFormat.rect(container)), so it was not pressed"
                            + " (scroll: \(TapTargetGeometry.scrollTowardPoint(x: px, y: py, screen: container)) searches toward it)")
        case .takenByAnother(let container, let receiver):
            return .refused("\(head), but the app's own hit test gives a touch at \(pressedAt) to \(receiver), outside its scroll container"
                            + " \(StepTraceFormat.rect(container)), so it was not pressed")
        case nil:
            break
        }
        // ページの覆いは中心の場所で決める判定なので、中心を押す回だけ(折り返した文の中心には隣の文字がありうる)
        if hit == nil, let cover = WebPageCover.cover(of: element, in: tree.elements, page: inApp) {
            return .refused("\(head), but \(TapTargetGeometry.describe(cover)) is what the page shows there, so it was not pressed")
        }
        // モーダル(in-app の申告)の枠の外の点は押さない: Compose のポップアップの層は外の触れで閉じ、裏の物を押して緑になる(探索のモーダルの門と同じ判定 = `ScrollSearchVerdict`)
        if let scope = inApp.modalScope, ScrollSearchVerdict.startsOutsideModalScope(scope, at: (x: px, y: py)) {
            return .refused("\(head), but the point to press \(pressedAt) is outside the open modal's frame in the in-app tree, so it was not pressed")
        }
        let clock = ContinuousClock()
        let start = clock.now
        // 押し方は元の操作のまま写す: 長押し(`holdSeconds:` = step.duration)を普通のタップへ落とすと、効かないのに ✅ になる。
        // tap の他の押し方の引数(linkText は冒頭で除外・x/y 等は別の action)は救済に入らないので、写すのはこの1つだけ
        let hold = step.duration ?? FlowStep.defaultTapHoldSeconds
        do {
            if hold > 0 { try await xcuitest.press(x: px, y: py, duration: hold) } else { try await xcuitest.tap(x: px, y: py) }
        } catch {
            // 届いたか分からない(DR-136)ので撃ち直さず、失敗に事実を添える
            return .refused("\(head); pressing it through XCUITest failed (\(error)) — it is not known whether the press arrived, so it was not retried")
        }
        phase.actionMs += DurationConversion.milliseconds(clock.now - start)
        noteCodesThisStep.insert(.xcuitestTreeTap)
        return .tapped(StepOutcome(status: usedFallback.map { .passedViaFallback($0) } ?? .passed,
            driverFallback: Self.joinNotes(notes, "located by the app's XCUITest tree (not in the in-app tree) at \(pressedAt)"
                                           + (hit != nil ? " (the point XCTest presses, away from the centre of its frame)" : ""),
                                           hold > 0 ? "sent via XCUITest (hold \(hold)s)" : "sent via XCUITest",
                                           xcuitest.lastActionNote)))
    }
}
