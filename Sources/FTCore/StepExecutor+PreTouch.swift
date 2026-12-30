import Foundation

extension StepExecutor {

    /// 撃つ前に対象へ届かせた結果
    enum PreTouch {
        /// 撃ってよい。**element / snapshot は撮り直した後のもの**(撃つ前の ref は無効)
        case proceed(element: ElementInfo, snapshot: SnapshotResponse, note: String?)
        case refused(String, kind: StepFailureKind?)
    }


    /// **要素を指で触る操作の撃つ前の入口**: 容器の縁の帯に潜っていれば送って外す → キーボードで潰れた・せり上がったバーに
    /// 覆われた対象はキーボードを閉じて引き直す → なお中心がキーボードの下なら閉じてから届かせる(閉じられなければ断る)。
    /// tap と type が使う部品(`liftCoveredTarget` / `closeKeyboardWithoutSideEffects` / `reachPastKeyboard`)をそのまま通す。
    /// 覆いの判定は `PreFireGuard` + `OcclusionGeometry` の1つ。**木の並びで手前が読めない覆い**(Flutter の貼り付く見出し)は
    /// `pinnedBandCovering` の帯の推定の範囲でだけ送る(推定の外は注記に止める = 誤って断らない)
    func reachBeforeTouch(_ element: ElementInfo, in snapshot: SnapshotResponse, step: FlowStep, action: String,
                          snapshotSource: CoverLiftSnapshotSource, liftsTarget: Bool, keyboardClosedEarlier: Bool,
                          phase: inout PhaseAccumulator) async throws -> PreTouch {
        var keyboardClosed = keyboardClosedEarlier
        var element = element
        var snapshot = snapshot
        var notes: [String?] = []
        if liftsTarget,
           let lifted = try await liftCoveredTarget(element, in: snapshot, step: step, verb: "touching",
                                                    snapshotSource: snapshotSource, phase: &phase) {
            guard let liftedElement = lifted.element else {
                return .refused(Self.coverLiftLostMessage(step, verb: "touching", after: lifted.snapshot)
                    + (await leftForegroundSuffix(snapshot.sessionBundleID)), kind: .notFound)
            }
            element = liftedElement
            snapshot = lifted.snapshot
            notes.append(lifted.note)
        }
        let keyboard = KeyboardOcclusion.resolve(reported: snapshot.keyboardFrame, in: snapshot.elements,
                                                 screen: snapshot.screen)
        var onlyDismissesKeyboard = false
        if case .primary = snapshotSource {
            onlyDismissesKeyboard = PreFireGuard.tapOnlyDismissesKeyboard(element, in: snapshot, framework: uiFramework)
        }
        var keyboardCloseOutcome: KeyboardClose?
        if case .primary = snapshotSource {
            var closes = PreFireGuard.keyboardCover(of: element, in: snapshot, keyboard: keyboard) != nil || onlyDismissesKeyboard
            if !closes { closes = await pushedOutByKeyboard(element, in: snapshot, keyboard: keyboard) }
            if closes { keyboardCloseOutcome = try await closeKeyboardWithoutSideEffects(step: step, phase: &phase) }
        }
        // 閉じられなかった(叩ける空きが無い・閉じなかった)まま撃つ形を黙って ok にしない(反転チャットは行が画面を埋めて空きが無く、
        // RN の iOS は最初のタップが閉じるだけで行へ届かなかった)。撃つ判断は変えず、事実を注記に残す
        if onlyDismissesKeyboard, case .notClosed(let why)? = keyboardCloseOutcome {
            notes.append(Self.keyboardStayedUpNote(why))
        }
        if case .closed(let closedNote, _, _)? = keyboardCloseOutcome {
            let start = ContinuousClock().now
            let after = try await freshSnapshot(.afterOwnMove)
            phase.snapshotMs += DurationConversion.milliseconds(ContinuousClock().now - start)
            // 引けなければ撃たない(閉じる前の要素は前の木の ref と枠 = 撃つと別の物に当たる。寄せの後と同じ)
            guard let (reached, _) = SameTargetResolution.resolve(step: step, original: element,
                                                                  originalElements: snapshot.elements, in: after) else {
                return .refused(Self.keyboardClosedLostMessage(step, closedNote: closedNote)
                    + (await leftForegroundSuffix(snapshot.sessionBundleID)), kind: .notFound)
            }
            snapshot = after
            element = reached
            keyboardClosed = true
            notes.append(closedNote + " — the target was collapsed, covered by a bar raised above the keyboard, or below its scroll view while it was up")
        }
        switch try await reachPastKeyboard(element, in: snapshot, step: step, action: "tap", allowsVisiblePart: false,
                                           priorTap: nil, retapsFocusedField: driver.retapsFocusedFieldWithoutPriorTap,
                                           snapshotSource: snapshotSource, phase: &phase) {
        case nil: break
        case .refused(let message)?: return .refused(message, kind: nil)
        case .visiblePart?: preconditionFailure("allowsVisiblePart is false for this action")
        case .focusedVisiblePart?: preconditionFailure("focusesVisiblePart is false for this action")
        case .reached(let reached, let after, let note)?:
            element = reached
            snapshot = after
            keyboardClosed = true
            notes.append(note)
        }
        if keyboardClosed, liftsTarget {
            switch try await settleCoverAfterKeyboardClose(element, in: snapshot, step: step, verb: "touching",
                                                           relift: liftsTarget, allowsVisiblePart: true, snapshotSource: snapshotSource, phase: &phase) {
            case .refused(let message, let kind): return .refused(message, kind: kind)
            case .settled(let settledElement, let settledSnapshot, let note):
                element = settledElement
                snapshot = settledSnapshot
                notes.append(note)
            }
        }
        return .proceed(element: element, snapshot: snapshot,
                        note: notes.compactMap { $0 }.isEmpty ? nil : notes.compactMap { $0 }.joined(separator: " / "))
    }

    /// **指で触る操作が、中心を操作可能な帯に覆われた対象をどう撃つか**(判定は `TapTargetGeometry.coveredTouch` = FTCore に1か所)。
    /// 撃つ段の直前に、送り(`liftCoveredTarget`)・キーボードを閉じる段を終えた木で呼ぶ。
    /// 覆われていなければ `.none`(従来どおり)。見えている部分が床以上なら `.part`(その中心を押す・注記つき)、
    /// 届かなければ `.refuse`(撃たない = 覆いを押して遷移するのを防ぐ。文言は事実だけ)
    enum CoveredTouchPlan {
        case none
        case part(FTRect, note: String)
        case refuse(String)
    }

    /// 容器の外で、1回の送りでは外せない覆いの下に潜った対象への断り文(撃たない)。nil = その形ではない。
    /// **触る操作の全経路が撃つ点を決める前に通す**(tap は「中心が容器の外なら見えている部分を押す」分岐が先にあり、
    /// そこを通る形 = 横向きの隠れたバー・CMP の縮み切ったヘッダでこの断りを素通りしていた。10周目の探索 iultra F2・F6)
    /// この木の z が本物の塗り順か(`PaintOrder.isReal` の転送。手前の推測で撃ち方を変えてよいか)
    func paintOrderIsReal(_ elements: [ElementInfo]) -> Bool {
        PaintOrder.isReal(in: elements, isAndroid: isAndroid, framework: uiFramework)
    }

    /// 覆いの下の対象を出す直し方(撃つ前の断り・失敗後の案内 `coveredTouchHint` で共有)。名指す覆いは中心を覆う最前面の要素
    /// (シートの中の行のことがある)なので、閉じる・畳む相手は「それを持つシート・パネル」と言う。`step` が分かれば `scroll:` の
    /// 書き方を出し分ける(書いた手 = 探索が送っても出せなかったので足せと言わない・`scroll:` を受けないコマンドは先に送る手)。
    /// nil = scroll: を勧めない(失敗後の案内・探索が覆いを見ない経路 = iOS の当たり判定の断り)
    /// 撃つ前の確かめ: 塗り順の分からない木で、中心に重なる要素の文字が対象の枠に描かれているか(画素 = OCR)。
    /// 木の枠が描画とずれる形(Flutter の Android のオートコンプリートの候補 = 枠の中心に欄が描かれ、押すと欄に当たる)と、
    /// 覆われた要素を押す形(塗り順の無い iOS の木 = in-app の activate は覆いに依らず要素へ届く = 人には押せない物を押す)を言う
    func preTapDrawnCover(_ element: ElementInfo, in snapshot: SnapshotResponse,
                          phase: inout PhaseAccumulator) async -> (element: ElementInfo, text: String)? {
        guard !paintOrderIsReal(snapshot.elements), let own = VerificationCover.drawnText(of: element) else { return nil }
        return await coverDrawnOver(element, ownText: own, elements: snapshot.elements, screen: snapshot.screen,
                                    keyboardShown: KeyboardWait.isShown(snapshot), phase: &phase)
    }

    /// iOS は覆いの文字が読めたら撃たずに断る文(XCUITest の座標 = DR-234 / in-app の activate・合成タッチ = DR-240。
    /// activate は覆いを素通りして要素へ届く = 人には押せない物を押した緑になる)。Android は nil = 注記のまま
    func drawnCoverRefusal(_ drawnCover: (element: ElementInfo, text: String)?, step: FlowStep) -> String? {
        guard let drawnCover, !isAndroid else { return nil }
        let name = drawnCover.element.identifier.map { "#\($0)" } ?? "a \(drawnCover.element.type)"
        noteCodesThisStep.insert(.tapTargetDrawnOver)
        return "did not touch \(step.locatorSummary): where its frame is, the screen shows the text of \(name)"
            + " (\"\(drawnCover.text)\") instead of its own, so a touch there would land on \(name)"
            + " (nothing was touched)." + Self.uncoverRemedy(cover: name, step: step, searchMovedContent: searchMovedContentThisStep)
    }

    /// 当たり判定の断りに足す、対象の枠が画面の端を越えている事実(越えていなければ空)。判定は変えない(覆いの有無は言い切らない)。
    /// **向き(`scroll:`)を勧めるのは、`scroll:` を書いていない手で、対象が画面より低いときだけ**: 探索は見切れた対象を画面の中へ寄せてから
    /// 見つかったとする(`clipRecoveryJump`)ので従える。書いた手は探索の後も越えたまま(寄せても動かない・最後の周・画面より高い対象)なので
    /// 事実だけ言う(勧めると続く `uncoverRemedy` の「scroll: で出なかった」と食い違う)。寄せは覆いから出ることまでは約束しない。
    /// 単位は木のまま(iOS = pt / Android = px)
    static func screenEdgeOverrunSentence(_ element: ElementInfo, screen: FTRect, step: FlowStep) -> String {
        func n(_ v: Double) -> String { StepTraceFormat.number(v) }
        let advises = step.direction == nil && element.frame.height <= screen.height
        switch TapTargetGeometry.screenEdgeOverrun(of: element.frame, screen: screen) {
        case .below(let edge, let limit)?:
            let fact = " The target's frame extends past the bottom edge of the screen (its bottom \(n(edge)) > \(n(limit)))"
            return advises ? fact + "; scroll: .down brings it onto the screen (it may still be under what covers it)."
                : fact + (step.direction != nil ? " even after the search." : ".")
        case .above(let edge, let limit)?:
            let fact = " The target's frame extends past the top edge of the screen (its top \(n(edge)) < \(n(limit)))"
            return advises ? fact + "; scroll: .up brings it onto the screen (it may still be under what covers it)."
                : fact + (step.direction != nil ? " even after the search." : ".")
        case nil:
            return ""
        }
    }

    /// このステップの探索が中身を実際に動かしたか(最後の `scroll-search-end` の `contentEverMoved`)。文言の出し分け専用で判定には使わない。
    /// 探索の足跡が無い(1本も送らずに見つかった回は残らない)・動いていないは false
    var searchMovedContentThisStep: Bool {
        traceThisStep.entries.last { $0.stage == StepTraceStage.scrollSearchEnd.rawValue }?
            .facts["contentEverMoved"] == StepTraceFormat.bool(true)
    }

    /// `searchMovedContent` = 探索が中身を動かしたか。false(探索が一度も動かさずに見つけた)のときは「送ったが出なかった」と言わない
    /// `placement` = 覆いと対象の位置(渡せる呼び手だけ)。`scroll:` を書いた手の向きの案内を決める(`CoverClearAdvice`。
    /// 渡さない・言えない形は向きを言わない)
    /// 戻り値は「事実の文(あれば。先頭に空白・末尾に句点)+ 対処の行(`FailureTextLayout.remedyLine`)」。呼び手は1行目の事実の後ろへ
    /// そのまま連結し、これを**最後**に置く(この後ろへ事実を足すなら `FailureTextLayout.addingToFact`)
    /// `coverType` = 覆いの型。画面に据え付けのバーは閉じられず、`scroll:` も効かない(探索は木に居る対象をその場で「見つかった」にする)ので、
    /// 前の手で送る案内だけにする
    static func uncoverRemedy(cover: String, coverType: String? = nil, step: FlowStep?, searchMovedContent: Bool = true,
                              placement: (target: FTRect, cover: FTRect, screen: FTRect)? = nil) -> String {
        if let coverType, let scroll = Self.scrollClearOfFixedBar[coverType] {
            let fact = step?.direction == nil ? "" : searchMovedContent
                ? " Scrolling in the step's scroll: direction did not bring the target out."
                : " The search never moved the content, so the target is where it was."
            return fact + FailureTextLayout.remedyLine("\(cover) is a fixed bar, so scroll the list before this step (\(scroll)) until"
                + " the target is clear of it; if the soft keyboard is up, close it first (hideKeyboard()) to leave room for the target")
        }
        let close = "If \(cover) is part of a sheet or panel, close or collapse it first"
        func layout(_ fact: String, _ remedy: String) -> String {
            (fact.isEmpty ? "" : " " + fact) + FailureTextLayout.remedyLine(remedy)
        }
        guard let step else { return layout("", close + "; otherwise scroll the list before this step until the target is clear of it") }
        if step.direction != nil {
            if !searchMovedContent {
                return layout("The search never moved the content, so the target is where it was.",
                              close + "; otherwise scroll it out from under \(cover) (e.g. one scroll in the step's direction) before tapping")
            }
            let advice = placement.flatMap { p in
                FTSwipeDirection(rawValue: step.direction ?? "").map {
                    CoverClearAdvice.advice(target: p.target, cover: p.cover, screen: p.screen, finger: $0) } } ?? .unknown
            switch advice {
            case .sameDirection:
                return layout("The target is still under \(cover).",
                              close + "; otherwise scroll further in the step's scroll: direction, which moves it out past"
                              + " the edge of \(cover) (one more scroll before this step)")
            case .oppositeDirection:
                return layout("Scrolling in the step's scroll: direction did not bring the target out.",
                              close + "; otherwise scroll the other way")
            case .unknown:
                return layout("Scrolling in the step's scroll: direction did not bring the target out.",
                              close + "; otherwise scroll the list until the target is clear of \(cover)")
            }
        }
        if StepActionTraits.coveredTouchAcceptsScroll(step.action) { return layout("", close + "; otherwise add scroll: so the target is scrolled clear of it") }
        // type・clearInput は `scroll:` を受けるが、その探索はシート・パネルの覆いの下で見つかったにして止まる(`searchTouchBlock`)= 足せとは言わない
        return layout("", close + "; otherwise scroll the list before this step (scrollUp() / scrollDown()) until the target is clear of it"
            + (StepActionTraits.acceptsScrollArgument(step.action) ? "" : " — this command has no scroll: argument"))
    }

    /// 据え付けのバーの型と、中身をその外へ出す手(ナビゲーションバーの下に入った中身は下へ、タブバーの下なら上へ動かす)。
    /// `toolbar` は上端にも下端にも置かれるので両方を言う
    static let scrollClearOfFixedBar = ["navigationBar": "scrollUp()", "tabBar": "scrollDown()", "toolbar": "scrollUp() / scrollDown()"]

    func buriedOutsideContainerRefusal(_ element: ElementInfo, in snapshot: SnapshotResponse, step: FlowStep) -> String? {
        // 判定は探索の「見つかった」・最初に掴む一致と同じ `TapTargetGeometry.touchBlock`(1か所)。撃つ前に断る形:
        // 一覧の外で1回の送りでは外せない覆い(ナビゲーションバー・折りたたみヘッダ)の下・入れ子の外側の一覧に切り取られた対象。
        // 見えている部分を押しても覆いや画面の上端に当たり、何も起きないまま ok になった(9〜11周目の探索)
        guard let block = TapTargetGeometry.touchBlock(
            element, in: snapshot.elements, screen: snapshot.screen, safeAreaTop: snapshot.safeAreaTop,
            scale: driver.pointScale, inferring: step.containerInference ?? true, searchFinger: nil,
            paintOrderIsReal: paintOrderIsReal(snapshot.elements)) else { return nil }
        let head = "did not touch \(step.locatorSummary): its centre is under \(block.cover), and touching it there would"
            + " land on something else (nothing was touched)."
        // `scroll:` を書いた手がここへ来た = 探索が送っても出せなかった(探索は同じ判定で見つかったにしない)。足せとは言わない
        if step.direction != nil {
            return head + " Scrolling in the written direction did not bring it out."
                + FailureTextLayout.remedyLine("Scroll the other way, or point at an element that is not hidden")
        }
        // `scroll:` を受ける操作だけ(doubleTap・ドラッグ・swipeElementToElement 等は引数が無い = 先に送る手を案内する)。
        // この覆い(`touchBlock`)は探索がどの操作でも避けるので、type・clearInput にも足せと言える
        if StepActionTraits.acceptsScrollArgument(step.action) {
            return head + FailureTextLayout.remedyLine("Add scroll: \(block.scroll) so the list is scrolled until the target comes out")
        }
        let call = [".up": "scrollUp()", ".down": "scrollDown()", ".left": "scrollLeft()", ".right": "scrollRight()"][block.scroll]
            ?? "scrollUp()"
        return head + FailureTextLayout.remedyLine("Scroll the list first (for example \(call) before this step) until the target comes out"
            + " — this command has no scroll: argument")
    }

    /// XCUITest の木(xcuitest モード・inapp-boost で XCUITest の木に撃つ回)で、対象の一覧の枠が画面の外へはみ出すときだけ
    /// XCTest に押せるか・押す点を聞く(`TapTargetGeometry.screenOverrunningContainer`)。押す点が中心から外れていればその点を押す
    /// (押せる子の上の点は使わず中心 = `hitPointAwayFromCentre`。DR-252)。
    /// 押せないと答えたら撃たずに断る。例外は inapp-boost で後段の別の層の門が聞く形(覆いの候補がある)だけ —— XCUITest の false は
    /// 誤ることがあり(SwiftUI で送って戻した FAB)、その門は in-app の当たり判定で確かめてから断る。候補が無いとその門は聞かずに
    /// 中心を撃つ(切り取られた項目が効かないまま ✅)ので、ここで断る。警告にしない理由は DR-252
    /// それ以外は nil(従来どおり)。in-app の木は切り取りの範囲で枠を絞って出すので聞かない
    func clippedByUndrawnAreaPlan(_ element: ElementInfo, in snapshot: SnapshotResponse, step: FlowStep) async -> CoveredTouchPlan? {
        guard !isAndroid, !primaryCaptureOmitsSystemUI || actsOnFallbackTreeThisStep,
              TapTargetGeometry.screenOverrunningContainer(of: element, in: snapshot.elements, screen: snapshot.screen) != nil
        else { return nil }
        // ref は使わない(素性と枠で引く = inapp-boost の木の番号でも同じ問い)
        let detail = await driver.hitTestWithPoint(query: HitTestQuery(element))
        if detail.answer == .hittable(false),
           !primaryCaptureOmitsSystemUI
            || TapTargetGeometry.otherLayerCoverCandidates(element, in: snapshot.elements, screen: snapshot.screen).isEmpty {
            return .refuse(Self.clippedOffTreeRefusal(step, verb: "touch"))
        }
        guard let point = TapTargetGeometry.hitPointAwayFromCentre(detail, target: element, in: snapshot.elements) else { return nil }
        guard TapTargetGeometry.isPointOnScreen(x: point.x, y: point.y, screen: snapshot.screen) else {
            return .refuse("did not touch \(step.locatorSummary): the point XCUITest reports as touchable"
                + " (\(Int(saturating: point.x.rounded())), \(Int(saturating: point.y.rounded()))) is outside the screen (nothing was touched)."
                + FailureTextLayout.remedyLine("Bring it into view first (scroll: / scrollTo)"))
        }
        return .part(FTRect(x: point.x - 0.5, y: point.y - 0.5, width: 1, height: 1),
                     note: "touched the part of the target that XCUITest reports as touchable (its centre may be cut off"
                        + " on screen by an area that is not in the tree)")
    }

    /// 覆いに中心を覆われた対象を、XCTest が覆いの外に選んだ押す点で押す計画(`TapTargetGeometry.hitPointClearOfCovers`)。nil = 従来どおり。
    /// 欄の操作(type・clearInput)は使わない(欄は中心で操作する = 点を押しても焦点の tap は中心へ行く)。避ける枠は MCP と共有の
    /// `hitPointAvoidedCovers`。主が in-app で主の木で解決した回は、点で届く先を聞き、答えが揃っていて対象に届かないなら使わない。
    /// 使うときは避けた覆いを疑いに控える(赤になったときの名指し = `lastTapHint`)。`known` = 同じ木で聞いた答え(往復を増やさない)
    func hitPointPartPlan(_ element: ElementInfo, in snapshot: SnapshotResponse, step: FlowStep,
                          known: HitTestDetail?) async -> CoveredTouchPlan? {
        guard !isAndroid, !step.operatesFieldWithoutCoordinates else { return nil }
        let avoid = TapTargetGeometry.hitPointAvoidedCovers(for: element, in: snapshot.elements, screen: snapshot.screen,
                                                            inferContainer: step.containerInference ?? true,
                                                            paintOrderIsReal: paintOrderIsReal(snapshot.elements))
        guard !avoid.isEmpty else { return nil }
        let detail: HitTestDetail
        if let known { detail = known } else { detail = await driver.hitTestWithPoint(query: HitTestQuery(element)) }
        guard let point = TapTargetGeometry.hitPointClearOfCovers(detail, target: element, covers: avoid.map(\.frame),
                                                                   in: snapshot.elements),
              TapTargetGeometry.isPointOnScreen(x: point.x, y: point.y, screen: snapshot.screen) else { return nil }
        // 聞くのは主が in-app で主の木で解決した回だけ(XCUITest の木の ref を in-app の答えで引かない。xcuitest モードは答えない)。
        // ref は `snapshot`(直前に撮った木)の番号 = 間に木を撮らないこと。答えが揃っていて対象に届かないなら点を使わない
        var facts = ["point": "\(point.x),\(point.y)", "target": "\(element.ref)",
                     "avoid": avoid.map { "\($0.ref)" }.joined(separator: ",")]
        let asks = primaryCaptureOmitsSystemUI && !actsOnFallbackTreeThisStep
        facts["asked"] = asks ? "yes" : "no"
        var confirmed = false
        if asks {
            let lands = await driver.touchLands(x: point.x, y: point.y, refs: [element.ref] + avoid.map(\.ref))
            facts["lands"] = lands.map { $0.lands.map(String.init).joined(separator: ",") } ?? "unanswered"
            facts["unresolved"] = lands.map { $0.unresolved.map(String.init).joined(separator: ",") } ?? ""
            facts["receiver"] = lands?.receiver ?? "none"
            if let lands, lands.unresolved.isEmpty, !lands.lands.contains(element.ref) {
                facts["outcome"] = "dropped"
                trace(.hitPointPart, facts: facts)
                return nil
            }
            confirmed = lands?.unresolved.isEmpty == true && lands?.lands == [element.ref]
        }
        facts["outcome"] = "used"
        trace(.hitPointPart, facts: facts)
        let names = avoid.map(TapTargetGeometry.describe).joined(separator: ", ")
        noteCoverSuspect(names, for: element)
        return .part(FTRect(x: point.x - 0.5, y: point.y - 0.5, width: 1, height: 1),
                     note: Self.hitPointPartNote(x: point.x, y: point.y, covers: names, confirmed: confirmed))
    }

    /// 避けたのは木に出ている覆いの枠だけ。覆いの台(シートの背景)は木に出ないことがあり、XCTest は台の中の点も押せると答えるので、
    /// in-app の当たり判定が「対象だけに届く」と答えた回(`confirmed`)以外は、覆いに当たった可能性を言う
    static func hitPointPartNote(x: Double, y: Double, covers: String, confirmed: Bool) -> String {
        func n(_ v: Double) -> String { String(format: "%g", (v * 10).rounded() / 10) }
        let base = "touched the target at (\(n(x)), \(n(y))), a point XCUITest chose away from \(covers) over its centre"
        return confirmed ? base : base + "; the tree may not show all of what covers the target (a sheet's background, for example),"
            + " so the touch may have landed on the cover instead: check the result"
    }

    /// 焦点がすでにその欄にありキーボードが出ている = 打つ・消すは触らずに撃つ(撃つ前の覆い・切り取りの断りを飛ばす条件の1箇所。
    /// 木に焦点の印を出さない構成は直前の tap がこの欄に焦点を立てた形で見る = `reachPastKeyboard` と同じ式)
    func fieldFocusedWithKeyboardShown(_ element: ElementInfo, in snapshot: SnapshotResponse) -> Bool {
        KeyboardWait.isShown(snapshot)
            && (element.focused == true || InputFocusRescue.tapFocusedIt(element, priorTap: tapTargetBeforeThisStep, in: snapshot.elements))
    }

    /// type / clearInput の撃つ前の断り: 確実に入力欄でないもの(`nonTextInputPreflightRefusal`)→ iOS は欄の中心が描かれていない
    /// 範囲に切り取られた形(`clippedFieldRefusal`)。replace の消去も焦点のタップを伴うので、どちらもその前に置く
    func fieldPreflightRefusal(_ element: ElementInfo, in snapshot: SnapshotResponse, step: FlowStep, action: String) async -> String? {
        if let refusal = nonTextInputPreflightRefusal(element, in: snapshot.elements, action: action) { return refusal }
        guard !isAndroid else { return nil }
        return await clippedFieldRefusal(element, in: snapshot, step: step, verb: action == "type" ? "type" : "clear")
    }

    /// iOS の type / clearInput の焦点のタップの前の断り(門は `clippedByUndrawnAreaPlan` と同じ = XCUITest の木で一覧の枠が画面の外へ
    /// はみ出すときだけ聞く)。欄は中心で操作する(ランナーの焦点のタップは中心の座標)ので、押せない欄も、押せる点が中心から外れた欄も断る。
    /// tap と違い、覆いの候補があっても後段の門へ任せない(type の覆いの門 `coveredTouchPlan` は `.refuse` だけを断る = 候補があっても `.part` は撃つので、ここで断る)。
    /// 中心がキーボードの下の欄の false は断らない(XCUITest はキーボードに覆われて false と答える = 後の段が出してから打つ)。
    /// 焦点がすでにその欄にありキーボードが出ていれば触らずに打つので聞かない(`coveredFieldRefusal` と同じ条件)
    func clippedFieldRefusal(_ element: ElementInfo, in snapshot: SnapshotResponse, step: FlowStep, verb: String) async -> String? {
        if fieldFocusedWithKeyboardShown(element, in: snapshot) { return nil }
        guard !isAndroid, !primaryCaptureOmitsSystemUI || actsOnFallbackTreeThisStep,
              TapTargetGeometry.screenOverrunningContainer(of: element, in: snapshot.elements, screen: snapshot.screen) != nil
        else { return nil }
        let detail = await driver.hitTestWithPoint(query: HitTestQuery(element))
        if detail.answer == .hittable(false) {
            return KeyboardWait.centreUnderKeyboard(element, in: snapshot) ? nil : Self.clippedOffTreeRefusal(step, verb: verb)
        }
        guard TapTargetGeometry.hitPointAwayFromCentre(detail, target: element, in: snapshot.elements) != nil else { return nil }
        return "did not \(verb) \(step.locatorSummary): XCUITest reports that only part of it away from its centre can be"
            + " touched, and the field is operated through its centre, so the touch would land outside it (nothing was"
            + " \(Self.pastTense(verb))). Its list runs past the edge of the screen in the tree, so it may be"
            + " cut off on screen by an area the tree does not show; scroll that list before this step until the field is shown"
    }

    private static func pastTense(_ verb: String) -> String {
        ["touch": "touched", "type": "typed", "clear": "cleared"][verb] ?? verb + "ed"
    }

    /// XCUITest が押せないと答えた対象の断り。原因は木から言い切れない(切り取り・覆い・無効のどれでも false)ので、
    /// 「かもしれない」と両方の直し方を言う。`scroll:` の案内は書いた手で分ける(書いた手でも探索は木の位置を見て送らずに
    /// 見つけうる = 「逆へ送れ」とは言わない)
    static func clippedOffTreeRefusal(_ step: FlowStep, verb: String) -> String {
        let scroll: String
        if step.direction == nil, StepActionTraits.acceptsScrollArgument(step.action) {
            scroll = "add scroll: in the direction the list continues (for example scroll: .down)"
        } else {
            scroll = "scroll that list before this step (for example scrollDown()) until the target is shown"
        }
        return "did not \(verb) \(step.locatorSummary): XCUITest reports that no part of it can be touched (nothing was"
            + " \(pastTense(verb)))."
            + " The list it is in runs past the edge of the screen in the tree, so it may be cut off"
            + " on screen by an area the tree does not show (a menu panel shrunk to fit above the keyboard, for example), or something"
            + " may be drawn over it. If it is cut off, \(scroll); if something covers it, close that first"
    }

    /// 「外側の一覧に切り取られている」と断る直前に、切り取る枠を 0.1 秒後の読みでも測って足跡へ残す(判定は変えない。測る口:
    /// 遷移の途中の木で前の画面の一覧が画面で切った幅 281 で読まれた形を見分けた材料)。切り取りの形でなければ何もしない
    func traceOuterClipReread(_ element: ElementInfo, in snapshot: SnapshotResponse, step: FlowStep) async {
        guard step.containerInference ?? true,
              let outer = TapTargetGeometry.clippedByOuterScroller(element, in: snapshot.elements, screen: snapshot.screen,
                                                                   scale: driver.pointScale) else { return }
        var facts = ["outer": StepTraceFormat.frame(outer), "target": StepTraceFormat.frame(element.frame),
                     "screen": StepTraceFormat.frame(snapshot.screen)]
        try? await Task.sleep(for: .milliseconds(100))
        if Task.isCancelled { return }
        if let again = try? await driver.snapshot(bypassingCache: true) {
            let same = again.elements.first { $0.identifier != nil && $0.identifier == element.identifier }
            facts["rereadOuter"] = same.flatMap {
                TapTargetGeometry.clippedByOuterScroller($0, in: again.elements, screen: again.screen, scale: driver.pointScale)
            }.map(StepTraceFormat.frame) ?? "none"
            facts["rereadWidestScrollable"] = StepTraceFormat.frame(
                again.elements.filter { $0.scrollable == true }.max { $0.frame.width < $1.frame.width }?.frame)
        } else {
            facts["rereadOuter"] = "unread"
        }
        trace(.outerClipRefusal, facts: facts)
    }

    /// 別の層の覆いで断られた tap の読み直し(まだ何も送っていない・1ステップ1回): 画面の切り替わりの途中で読んだ木には前の画面の部品が
    /// 残り、覆いに数えて断っていた(RN の xcuitest)。覆いの候補が1つも残らず、対象の枠が同じで、当たると答えたときだけ新しい木を返す。
    /// 呼び手は対象・木・飲まれたタップの基準を差し替え、押す前の確かめを新しい木で最初から通す
    func rereadAfterStaleCover(_ element: ElementInfo, in snapshot: SnapshotResponse, step: FlowStep)
        async -> (element: ElementInfo, snapshot: SnapshotResponse, note: String)? {
        guard !isAndroid,
              let cover = TapTargetGeometry.otherLayerCoverCandidates(element, in: snapshot.elements, screen: snapshot.screen).first,
              let next = try? await freshSnapshot(.afterOwnMove),
              let (again, _) = SameTargetResolution.resolve(step: step, original: element, originalElements: snapshot.elements, in: next),
              again.frame == element.frame,
              TapTargetGeometry.otherLayerCoverCandidates(again, in: next.elements, screen: next.screen).isEmpty,
              await driver.hitTest(query: HitTestQuery(again)) == .hittable(true)
        else { return nil }
        return (again, next, "\(TapTargetGeometry.describe(cover)) was over the target when the screen was first read"
            + " and was gone when it was read again")
    }

    /// 可視域の申告が大きさ 0(`DeclaredVisibleFrame.isEmptyDeclared`)で当たり判定も「触れない」= 描かれていない。
    /// 押す直前の断りと探索の「見つかった」が同じ材料で答える。in-app・Android の木は申告を持たない。答えられない回は false。
    /// 照会は申告が空のときだけ
    func reportedNotDrawn(_ element: ElementInfo) async -> Bool {
        guard !isAndroid, DeclaredVisibleFrame.isEmptyDeclared(element) else { return false }
        return await driver.hitTest(query: HitTestQuery(element)) == .hittable(false)
    }

    /// キーボードで縮んだ容器の下の外へ出て、押しても届かない対象か(閉じれば戻る)
    func pushedOutByKeyboard(_ element: ElementInfo, in snapshot: SnapshotResponse, keyboard: KeyboardOcclusion) async -> Bool {
        guard PreFireGuard.belowShrunkContainer(element, in: snapshot, keyboard: keyboard.frame) != nil else { return false }
        return await reportedNotDrawn(element)
    }

    /// 見つかったにしてよいか: 描かれていない申告で退けるのは触る操作のときだけ。検証・`select`・`scrollTo` は触らない ——
    /// 切り取らない親の枠の外に描かれたバッジも可視域が空・当たり判定なしと申告されうるので、退けると見えている対象が赤になる
    func drawnOrUntouched(_ element: ElementInfo, step: FlowStep) async -> Bool {
        guard step.assert == nil, let action = step.action, action != "scrollTo", action != "select" else { return true }
        return await !reportedNotDrawn(element)
    }

    /// Android の覆いで断る tap のうち、`waitSeconds` を明示した回だけ、その秒数まで読み直して覆いが外れるのを待つ
    /// (閉じかけの暗幕は画面を覆わないので `awaitClosingFullScreenLayer` に当たらない)。まだ何も送っていない。
    /// 対象が同じ枠のまま覆いが1つも掛からなくなったときだけ新しい木を返す。外れなければ呼び手の断りのまま
    func waitOutCoverWithinWaitSeconds(_ element: ElementInfo, in snapshot: SnapshotResponse, step: FlowStep,
                                       phase: inout PhaseAccumulator) async throws
        -> (element: ElementInfo, snapshot: SnapshotResponse, note: String)? {
        func cover(_ target: ElementInfo, _ tree: SnapshotResponse) -> TapTargetGeometry.CoveredTouch? {
            paintOrderIsReal(tree.elements)
                ? TapTargetGeometry.coveredTouch(for: target, in: tree.elements, screen: tree.screen,
                                                 inferring: step.containerInference ?? true, scale: driver.pointScale,
                                                 zIsPaintOrder: true)
                : nil
        }
        guard isAndroid, let seconds = step.timeout, seconds > 0,
              case .tooThin(_, _, let over)? = cover(element, snapshot) else { return nil }
        let clock = ContinuousClock()
        let began = clock.now
        let deadline = began.advanced(by: .seconds(seconds))
        var backoff = PollBackoff()
        while clock.now < deadline {
            let slept = clock.now
            try await Task.sleep(for: backoff.nextDelay())
            phase.waitMs += DurationConversion.milliseconds(clock.now - slept)
            let next = try await freshSnapshot(.afterOwnMove)
            guard let (again, _) = SameTargetResolution.resolve(step: step, original: element,
                                                                originalElements: snapshot.elements, in: next),
                  again.frame == element.frame, cover(again, next) == nil else { continue }
            return (again, next, "waited \(DurationConversion.milliseconds(clock.now - began)) ms (waitSeconds) for "
                + "\(TapTargetGeometry.describe(over)) over the target to go away")
        }
        return nil
    }

    func coveredTouchPlan(_ element: ElementInfo, in snapshot: SnapshotResponse, step: FlowStep) async -> CoveredTouchPlan {
        realTouchElsewhereThisStep = nil
        if let message = buriedOutsideContainerRefusal(element, in: snapshot, step: step) {
            await traceOuterClipReread(element, in: snapshot, step: step)
            return .refuse(message)
        }
        // 見えている部分を押す/薄ければ断るは手前の判定に頼るので、塗り順のある木だけ(`PaintOrder.isReal`)
        let covered = paintOrderIsReal(snapshot.elements)
            ? TapTargetGeometry.coveredTouch(for: element, in: snapshot.elements, screen: snapshot.screen,
                                             inferring: step.containerInference ?? true, scale: driver.pointScale,
                                             zIsPaintOrder: true)
            : nil
        switch covered {
        case nil:
            if let plan = await clippedByUndrawnAreaPlan(element, in: snapshot, step: step) { return plan }
            // 塗り順の無い木(iOS)で別の層の押せる要素が中心に重なるときだけプラットフォームに聞く。断るのは false の答えだけ
            // (true・引き当て不能・答えられないは従来どおり = true は誤ることがある。門の doc 参照)。
            // **見えている部分を押す判定(上の .visiblePart)より後に聞く**: 中心だけ帯に覆われた対象は中心で聞くと false になり、
            // 見えている部分を押せば通る形を断ってしまう
            // **撃つ前の重なりの疑いは、ここでは言わない**(緑の run では黙る)。直前の操作の記録に控え、後続のステップが赤に
            // なったときだけ失敗の文言で名指す(`lastTapHint`)。重なりは画面の大きさで変わり書く時点では避けられないので、
            // 実際に効かなかった回(= 赤)にだけ、直す先(シナリオ)を案内する。判定は足さない(既存の疑いを写すだけ)
            var suspect: ElementInfo?
            // 疑いを立てた経路(足跡 `cover-suspect` の `path`)
            var suspectPath = ""
            // 下の当たり判定の照会の答え(聞いたら AX の当たり判定もそこから読む = 同じ点を2回聞かない)
            var askedLands = false
            var priorLands: TouchLandsResponse?
            let kindResult = await resolvingPaintOrder(snapshot, fetch: true, {
                TapTargetGeometry.advisoryKindResult(for: element, in: snapshot.elements, screen: snapshot.screen, naming: $0)
            }, suppressed: \.namingSuppressed)
            // 塗り順の答え(DR-235)は名指しだけに使う: 答えが無ければ抑えていた組は、下の推定した容器の門(OI-282)も閉じたまま
            let suppressedWithoutPaintOrder = kindResult.namingSuppressed
                || TapTargetGeometry.advisoryKindResult(
                    for: element, in: snapshot.elements, screen: snapshot.screen,
                    naming: OccluderNamingContext(isAndroid: isAndroid, framework: uiFramework, paintRanks: nil)).namingSuppressed
            // 塗り順の答え(DR-235)で手前と言えた覆いが中心に残った = 撃つ前の送り(`liftCoveredTarget`)で外せなかった。撃つと覆いに当たる(DR-262)。
            // 欄の操作(消去・打鍵)は除く: 焦点のタップを伴う回の断りは `coveredFieldRefusal` が同じ答えで行う
            // 判定は送りの段と同じ `semanticsConfirmedCover`(別に組むと送りと断りが割れる)。塗り順の答えは木ごとに控えるので照会は増えない
            if !step.operatesFieldWithoutCoordinates, let over = await semanticsConfirmedCover(element, in: snapshot) {
                let name = TapTargetGeometry.describe(over)
                return .refuse("did not touch \(step.locatorSummary): its centre is covered by \(name), which the app reports is drawn"
                    + " in front of it, so a touch would land on \(name) (nothing was touched)."
                    + Self.uncoverRemedy(cover: name, coverType: over.type, step: step, searchMovedContent: searchMovedContentThisStep,
                                         placement: (element.frame, CoverClearAdvice.coveringFrame(of: over, target: element, in: snapshot.elements), snapshot.screen)))
            }
            if case .overlayCovering(let over)? = kindResult.kind {
                suspect = over
                suspectPath = "advisory-overlay"
            }
            // 名指さない組(`OccluderNaming`)は疑いに記録しない。抑えた事実は赤の案内を組む時点で注記にする(`coveredTouchHint`)
            if kindResult.namingSuppressed, interactionIsFor(element) {
                lastInteraction?.coverSuspectSuppressed = true
            }
            let covers = isAndroid ? [] : TapTargetGeometry.otherLayerCoverCandidates(element, in: snapshot.elements,
                                                                                     screen: snapshot.screen)
            if let cover = covers.first {
                // XCUITest の false は誤ることがある(SwiftUI で送って戻した FAB = 本物のタッチは FAB に届く)。in-app の当たり判定で
                // 「対象に届き、覆いの候補のどれにも届かない」と言えたときだけ撃つ(言えない・xcuitest モード・自前描画は断るまま)。
                // ref は `snapshot`(直前に撮った木)の番号 = 間に木を撮らないこと
                let detail = await driver.hitTestWithPoint(query: HitTestQuery(element))
                let hit = detail.answer
                if hit == .hittable(true) {
                    // XCTest が覆いの外の点を選んだら、その点を押す(中心は覆いの上 = E2EY の A13)。中心で届く先の断りより先に見る
                    // (中心は覆いに届くのが当然 = 点で届く先は `hitPointPartPlan` が確かめる)
                    if let plan = await hitPointPartPlan(element, in: snapshot, step: step, known: detail) { return plan }
                    // true も誤ることがある(SwiftUI の半分のシートの裏の行)。対象に届かず覆いに届くと言い切れたときだけ断る(自前描画・xcuitest モードは素通り)
                    let lands = await touchLandsReusingThisStep(x: element.frame.centerX, y: element.frame.centerY,
                                                                refs: [element.ref] + covers.map(\.ref), in: snapshot.elements, reuse: false)
                    askedLands = true; priorLands = lands
                    if let landed = TapTargetGeometry.touchLandsOnCoverInstead(lands, target: element.ref, covers: covers) {
                        let name = TapTargetGeometry.describe(landed)
                        return .refuse("did not touch \(step.locatorSummary): the app's hit test says a touch at its position lands on"
                            + " \(name), not on the target, so a touch would press that instead (nothing was touched)."
                            + Self.uncoverRemedy(cover: name, coverType: landed.type, step: StepActionTraits.hitTestRemedyStep(step), searchMovedContent: searchMovedContentThisStep))
                    }
                }
                if hit == .hittable(false) {
                    let lands = await touchLandsReusingThisStep(x: element.frame.centerX, y: element.frame.centerY,
                                                                refs: [element.ref] + covers.map(\.ref), in: snapshot.elements, reuse: false)
                    askedLands = true; priorLands = lands
                    guard TapTargetGeometry.touchClearsCovers(lands, target: element.ref, covers: covers.map(\.ref)) else {
                        let name = TapTargetGeometry.describe(cover)
                        return .refuse("did not touch \(step.locatorSummary): the platform reports it cannot be hit at its position —"
                            + " \(name) is drawn over it, so a touch would land there (nothing was touched)."
                            + Self.screenEdgeOverrunSentence(element, screen: snapshot.screen, step: step)
                            // scroll: は勧めない: 塗り順の無い木の探索は当たり判定を見ないので、足しても同じ断りになる
                            // (例外は画面の端を越えた対象 = 探索の見切れの寄せで画面へ出る。`screenEdgeOverrunSentence`)
                            + Self.uncoverRemedy(cover: name, coverType: cover.type, step: StepActionTraits.hitTestRemedyStep(step), searchMovedContent: searchMovedContentThisStep))
                    }
                    noteCodesThisStep.insert(.touchReachesTargetDespiteHitTest)
                }
                if suspect == nil,
                   let named = TapTargetGeometry.reportableCoverSuspect(for: element, among: covers, in: snapshot.elements,
                                                                        screen: snapshot.screen) {
                    suspect = named
                    suspectPath = "other-layer-cover"
                }
            } else if !isAndroid,
                      let outside = TapTargetGeometry.outsideWindowOverlapProbe(element, in: snapshot.elements,
                                                                               screen: snapshot.screen) {
                // 送り残しと読まれた行(窓の外)が中心に重なる形: 手前かは木から言えないので名指さず、答えが false のときだけ断る
                let hit = await driver.hitTest(query: HitTestQuery(element))
                if hit == .hittable(false) {
                    let lands = await driver.touchLands(x: element.frame.centerX, y: element.frame.centerY,
                                                        refs: [element.ref, outside.ref])
                    askedLands = true; priorLands = lands
                    guard TapTargetGeometry.touchClearsCovers(lands, target: element.ref, covers: [outside.ref]) else {
                        return .refuse("did not touch \(step.locatorSummary): the platform reports it cannot be hit at its position"
                            + " (something else is drawn over it) — nothing was touched."
                            + Self.screenEdgeOverrunSentence(element, screen: snapshot.screen, step: step)
                            + Self.uncoverRemedy(cover: "what is drawn over it", step: StepActionTraits.hitTestRemedyStep(step), searchMovedContent: searchMovedContentThisStep))
                    }
                    noteCodesThisStep.insert(.touchReachesTargetDespiteHitTest)
                }
            } else if !isAndroid,
                      let overlapping = TapTargetGeometry.sharedFullScreenScrollerOverlapProbe(element, in: snapshot.elements,
                                                                                               screen: snapshot.screen) {
                // 木の容器で層を分けられない重なり(CMP の xcuitest)。false は「覆われている」と「描かれていない」のどちらでも来るので、
                // 言うのは重なりの事実と両方の可能性まで
                let hit = await driver.hitTest(query: HitTestQuery(element))
                if hit == .hittable(false) {
                    let lands = await driver.touchLands(x: element.frame.centerX, y: element.frame.centerY,
                                                        refs: [element.ref, overlapping.ref])
                    askedLands = true; priorLands = lands
                    guard TapTargetGeometry.touchClearsCovers(lands, target: element.ref, covers: [overlapping.ref]) else {
                        let name = TapTargetGeometry.describe(overlapping)
                        return .refuse("did not touch \(step.locatorSummary): the platform reports it cannot be hit at its position, where"
                            + " \(name) overlaps its centre — it is covered, or not drawn there at all (nothing was touched)."
                            + Self.screenEdgeOverrunSentence(element, screen: snapshot.screen, step: step)
                            + Self.uncoverRemedy(cover: name, coverType: overlapping.type, step: StepActionTraits.hitTestRemedyStep(step), searchMovedContent: searchMovedContentThisStep))
                    }
                    noteCodesThisStep.insert(.touchReachesTargetDespiteHitTest)
                }
            } else {
                // 重なる相手が無くても描かれていないことがある(CMP の半分のシートの裏の行 = 隙間に当たると何も起きず ✅)
                if await reportedNotDrawn(element) {
                    return .refuse("did not touch \(step.locatorSummary): the platform reports it cannot be hit at its position,"
                        + " and its visible area is reported as empty, so it may not be drawn there (nothing was touched)."
                        + Self.screenEdgeOverrunSentence(element, screen: snapshot.screen, step: step)
                        + FailureTextLayout.remedyLine("Bring it into view first (scroll the list, or open the sheet further)"))
                }
            }
            // 容器の縁に貼り付いた見出しの下(木の並びでは見出しが奥 = 上の3つは拾わない)。塗り順の無い木では送り出しを撃たない
            // (`liftCoveredTarget`)ので、赤になったときに名指す(E2EX の sticky・xcuitest = OI-216)
            // 名指しを抑えたときは、推定した容器での判定を新しく動かさない(MCP の `pinnedBandNote` と同じ門 = OI-282)
            if suspect == nil,
               let container = ContainerGeometry.clippingContainer(of: element, in: snapshot.elements,
                                                                   inferring: step.containerInference ?? true),
               !suppressedWithoutPaintOrder
                   || TapTargetGeometry.isDeclaredScrollerFrame(container, in: snapshot.elements) {
                suspect = TapTargetGeometry.pinnedBandCovering(element, in: snapshot.elements, container: container)
                if suspect != nil { suspectPath = "pinned-band" }
            }
            // 別の層の覆いが無い回(上で聞いていない): 押せる最前面の覆い(E2EY の A13)・貼り付く見出しの帯(OI-216 の RN)に中心を覆われた行も、
            // XCTest が覆いの外の点を選んだらその点を押す。入口と避ける枠は MCP と同じ(`hitPointAvoidedCovers` が空でない)。
            // 自前描画は点が中心のまま(実測)なので聞かない
            if covers.isEmpty, uiFramework?.isSelfRendered != true,
               let plan = await hitPointPartPlan(element, in: snapshot, step: step, known: nil) {
                return plan
            }
            if let suspect {
                noteCoverSuspect(TapTargetGeometry.describe(suspect), for: element)
                trace(.coverSuspect, ["path": suspectPath, "target": TapTargetGeometry.describe(element),
                                      "targetFrame": StepTraceFormat.frame(element.frame),
                                      "suspect": TapTargetGeometry.describe(suspect), "suspectType": suspect.type,
                                      "suspectId": suspect.identifier ?? "none", "suspectFrame": StepTraceFormat.frame(suspect.frame),
                                      "suppressed": StepTraceFormat.bool(kindResult.namingSuppressed)])
            }
            // 疑いが立っていても聞く(本物のタッチの行き先は疑いと別の材料)。AX の当たり判定の警告だけは疑いが無いときに限る
            if !isAndroid, primaryCaptureOmitsSystemUI, !actsOnFallbackTreeThisStep,
                    snapshot.elements.allSatisfy({ $0.z == nil }),
                    TapTargetGeometry.centreOverlappedOutsideLineage(element, in: snapshot.elements) {
                // `/touchlands` は in-app だけが答える = 主が in-app(inapp-boost)で、主の木で解決した回だけ聞く
                // (XCUITest の木の ref を in-app の答えで引かない)。問い合わせは木の上で別の要素が中心に重なるタップだけ(普通のタップに往復を足さない)。
                // AX の当たり判定の答えは警告だけ(赤の案内を組む時点で名指す = `coveredTouchHint`)。
                // 中心を含む別の要素とその子も一緒に聞く: 本物のタッチが木の別の要素(畳んだシートのグラバー)へ届くなら断る。
                // 先に聞いた回(askedLands)の答えは相手を含まないので、断る材料には使わない
                let asked = askedLands ? [] : TapTargetGeometry.unrelatedLandsCandidates(for: element, in: snapshot.elements)
                let lands = askedLands
                    ? priorLands : await driver.touchLands(x: element.frame.centerX, y: element.frame.centerY,
                                                           refs: [element.ref] + asked.map(\.ref))
                if let landed = TapTargetGeometry.touchLandsOnUnrelatedElement(
                    lands, target: element.ref, centre: (x: element.frame.centerX, y: element.frame.centerY), asked: asked) {
                    let named = TapTargetGeometry.landedNameTarget(
                        lands, asked: asked, centre: (x: element.frame.centerX, y: element.frame.centerY), decided: landed)
                    let name = TapTargetGeometry.describe(named)
                    return .refuse("did not touch \(step.locatorSummary): the app's hit test says a touch at its position lands on"
                        + " \(name), not on the target, so a touch would press that instead (nothing was touched)."
                        + Self.uncoverRemedy(cover: name, coverType: named.type, step: StepActionTraits.hitTestRemedyStep(step), searchMovedContent: searchMovedContentThisStep))
                }
                // 聞いた相手に届かず AX の当たり判定が別の枝の要素を答えたら、その要素だけを1回聞き直し、届くと言えれば断る(畳んだシートのグラバー)
                if let other = TapTargetGeometry.axHitToConfirm(lands, target: element, in: snapshot.elements) {
                    let again = await driver.touchLands(x: element.frame.centerX, y: element.frame.centerY,
                                                        refs: [element.ref, other.ref])
                    if let landed = TapTargetGeometry.touchLandsOnUnrelatedElement(
                        again, target: element.ref, centre: (x: element.frame.centerX, y: element.frame.centerY), asked: [other]) {
                        let named = TapTargetGeometry.landedNameTarget(
                            again, asked: [other], centre: (x: element.frame.centerX, y: element.frame.centerY), decided: landed)
                        let name = TapTargetGeometry.describe(named)
                        return .refuse("did not touch \(step.locatorSummary): the app's hit test says a touch at its position lands on"
                            + " \(name), not on the target, so a touch would press that instead (nothing was touched)."
                            + Self.uncoverRemedy(cover: name, coverType: named.type, step: StepActionTraits.hitTestRemedyStep(step), searchMovedContent: searchMovedContentThisStep))
                    }
                }
                if let landed = TapTargetGeometry.touchLandsOnElementAtCentre(
                    lands, target: element.ref, centre: (x: element.frame.centerX, y: element.frame.centerY), asked: asked) {
                    realTouchElsewhereThisStep = (element.ref, TapTargetGeometry.describe(landed))
                }
                if suspect == nil,
                   let other = TapTargetGeometry.axHitElsewhere(target: element, in: snapshot.elements, axHit: lands?.axHit),
                   interactionIsFor(element) {
                    lastInteraction?.axHitSuspect = TapTargetGeometry.describe(other)
                }
                // 測る口(OI-170 ①。注記 `ax-hit-other-element-at-centre` の doc)
                if uiFramework?.isSelfRendered == true,
                   let other = TapTargetGeometry.axHitCoversCentre(target: element, in: snapshot.elements, axHit: lands?.axHit) {
                    noteCodesThisStep.insert(.axHitOtherElementAtCentre)
                    var facts = ["axHit": TapTargetGeometry.describe(other), "suspect": suspect.map(TapTargetGeometry.describe) ?? "none"]
                    facts["action"] = step.action.map { $0 + ((step.duration ?? 0) > 0 ? "+hold" : "") }  // 言えないときは欄ごと省く
                    traceThisStep.append(.axHitAtCentre, facts: facts)
                }
            }
            return .none
        case .visiblePart(let rect, let over)?:
            // 撃つ点(見えている部分の中心)の本物の当たり判定: 対象に届かず木の別の要素(覆いの親の大きな枠 = 半分に開いたシート)に
            // 届くと言い切れたときだけ断る。答えが無い・自前描画で対象にも届くときは撃つ(`touchLandsOnCoverInstead` = 他の断りと同じ判定)
            if !isAndroid, primaryCaptureOmitsSystemUI, !actsOnFallbackTreeThisStep {
                let point = (x: rect.centerX, y: rect.centerY)
                let asked = TapTargetGeometry.unrelatedLandsCandidates(for: element, in: snapshot.elements, at: point)
                if !asked.isEmpty {
                    let lands = await driver.touchLands(x: point.x, y: point.y, refs: [element.ref] + asked.map(\.ref))
                    if let landed = TapTargetGeometry.touchLandsOnCoverInstead(lands, target: element.ref, covers: asked) {
                        let name = TapTargetGeometry.describe(landed)
                        return .refuse("did not touch \(step.locatorSummary): the app's hit test says a touch at the part of it not covered by"
                            + " \(TapTargetGeometry.describe(over)) lands on \(name), not on the target, so a touch would press that instead"
                            + " (nothing was touched)." + Self.uncoverRemedy(cover: name, coverType: landed.type, step: StepActionTraits.hitTestRemedyStep(step), searchMovedContent: searchMovedContentThisStep))
                    }
                }
            }
            return .part(rect, note: "touched the part of the target not covered by \(TapTargetGeometry.describe(over))"
                + " or anything else in front (the target's centre is under it)")
        case .tooThin(let visible, let floor, let over)?:
            func n(_ v: Double) -> String { String(format: "%g", (v * 10).rounded() / 10) }
            let name = TapTargetGeometry.describe(over)
            return .refuse("did not touch \(step.locatorSummary): its centre is covered by \(name),"
                + " and only \(n(visible)) of the target is left uncovered by what is in front of it"
                + " (the minimum is \(n(floor)), in the snapshot's units), so a touch would land on \(name)"
                + " (nothing was touched)." + Self.uncoverRemedy(cover: name, coverType: over.type, step: step, searchMovedContent: searchMovedContentThisStep,
                                                                   placement: (element.frame, CoverClearAdvice.coveringFrame(of: over, target: element, in: snapshot.elements), snapshot.screen)))
        }
    }

    /// **欄の中心が木に出ない別ウィンドウ(候補のポップアップ等)の下なら、撃たずに断る文**(nil = 撃ってよい)。材料はブリッジの申告
    /// (`overlayWindowFrames`)だけで、塗り順の無い木(CMP・Flutter の Android)でも言える。打つ・消すは欄の中心へ焦点のタップを撃つので、
    /// 覆いの方を押して別の欄を書き換えた(43周目 alocal F2・F3: CMP の候補「Japan」を選び上の欄が書き換わって ✅)。
    /// 焦点がすでにその欄にありキーボードが出ていれば触らずに撃つので断らない(呼び手が先に見る)
    func overlayWindowFieldRefusal(_ element: ElementInfo, in snapshot: SnapshotResponse, step: FlowStep, verb: String) -> String? {
        guard let advisory = OverlayWindowOcclusion.resolve(reported: snapshot.overlayWindowFrames).advisory(for: element) else { return nil }
        return "did not \(verb) \(step.locatorSummary) (nothing was \(verb == "clear" ? "cleared" : "typed")): \(advisory)"
    }

    /// **打つ・消す欄の中心が覆われているとき、撃たずに断る文**(nil = 撃ってよい)。欄の ref に撃つ操作は覆いの下の部分を
    /// 選べないので、tap の `coveredTouchPlan` が `.part` と言う形も断る。判定は `coveredTouchPlan` を共有する(tap と同じ結論)。
    /// 焦点がすでにその欄にあるときは触らず撃つので飛ばす(`reachPastKeyboard` と同じ条件)
    func coveredFieldRefusal(_ element: ElementInfo, in snapshot: SnapshotResponse, step: FlowStep, verb: String) async -> String? {
        // (欄の中心が別ウィンドウの下なら、木の塗り順を見る前に断る = 下の overlayWindowFieldRefusal)
        if fieldFocusedWithKeyboardShown(element, in: snapshot) { return nil }
        if let refusal = overlayWindowFieldRefusal(element, in: snapshot, step: step, verb: verb) { return refusal }
        switch await coveredTouchPlan(element, in: snapshot, step: step) {
        case .none:
            // アプリが手前と答える覆い(DR-262)。`coveredTouchPlan` は欄の操作には聞かないのでここで見る
            guard isAndroid, let over = await semanticsConfirmedCover(element, in: snapshot) else { return nil }
            let name = TapTargetGeometry.describe(over)
            return "did not \(verb) \(step.locatorSummary): its centre is covered by \(name), which the app reports is drawn in"
                + " front of it, and the field is operated through its centre, so the touch would land on \(name) (nothing was \(verb == "clear" ? "cleared" : "typed"))."
                + Self.uncoverRemedy(cover: name, coverType: over.type, step: step, searchMovedContent: searchMovedContentThisStep,
                                     placement: (element.frame, CoverClearAdvice.coveringFrame(of: over, target: element, in: snapshot.elements), snapshot.screen))
        case .refuse(let message): return message
        case .part:
            guard case .visiblePart(_, let over)? = TapTargetGeometry.coveredTouch(
                for: element, in: snapshot.elements, screen: snapshot.screen, inferring: step.containerInference ?? true,
                scale: driver.pointScale, zIsPaintOrder: true) else { return nil }
            let name = TapTargetGeometry.describe(over)
            return "did not \(verb) \(step.locatorSummary): its centre is covered by \(name), and the field is operated through"
                + " its centre, so the touch would land on \(name) (nothing was \(verb == "clear" ? "cleared" : "typed"))."
                + Self.uncoverRemedy(cover: name, coverType: over.type, step: step, searchMovedContent: searchMovedContentThisStep,
                                     placement: (element.frame, CoverClearAdvice.coveringFrame(of: over, target: element, in: snapshot.elements), snapshot.screen))
        }
    }

    enum KeyboardCloseSettle {
        case settled(element: ElementInfo, snapshot: SnapshotResponse, note: String?)
        case refused(String, kind: StepFailureKind?)
    }

    /// **キーボードを閉じて窓が伸びた後の木で、覆いの送り(`liftCoveredTarget`)をやり直し、外れなければ撃たずに断る**。
    /// キーボードが出ている間はタブ列も対象も窓の外(縮んだ窓の下)で最初の送りは何もせず、閉じた後に初めて下のタブ列が
    /// 中心を覆うことがある(Android の横向き: 覆いを注記だけにして撃つと、タブを押して別の画面へ遷移した)。
    /// 閉じたのは自分の手なので、閉じた後の画面で人が見る状態に対して判断する: 木に載る操作可能な帯が中心を覆っているなら、
    /// 送って外せたときだけ撃つ。`relift` = 呼び手がこの直前に送りを済ませていない(閉じた後の木へは未適用)。
    /// 断るときは何も撃たない(送りのドラッグは撃っている)。
    func settleCoverAfterKeyboardClose(_ element: ElementInfo, in snapshot: SnapshotResponse, step: FlowStep, verb: String,
                                       relift: Bool, allowsVisiblePart: Bool, snapshotSource: CoverLiftSnapshotSource,
                                       phase: inout PhaseAccumulator) async throws -> KeyboardCloseSettle {
        var element = element
        var snapshot = snapshot
        var note: String?
        if relift,
           let lifted = try await liftCoveredTarget(element, in: snapshot, step: step, verb: verb,
                                                    snapshotSource: snapshotSource, phase: &phase) {
            guard let liftedElement = lifted.element else {
                return .refused(Self.coverLiftLostMessage(step, verb: verb, after: lifted.snapshot)
                    + (await leftForegroundSuffix(snapshot.sessionBundleID)), kind: .notFound)
            }
            element = liftedElement
            snapshot = lifted.snapshot
            note = lifted.note
        }
        // 指で触る操作(allowsVisiblePart)は覆われていない見えている部分を押すか、薄ければ撃つ段(`coveredTouchPlan`)が断る。
        // 打鍵・消去は欄の ref に撃つので部分を選べない = 覆われたままなら断る
        let done = verb == "typing" ? "typed" : verb == "clearing" ? "cleared" : "touched"
        // 木に載る覆いの再判定は手前の判定に頼るので、塗り順のある木だけ(`PaintOrder.isReal`)
        let paintOrderKnown = paintOrderIsReal(snapshot.elements)
        if !allowsVisiblePart, paintOrderKnown,
           let over = TapTargetGeometry.overlayCoveringForUncover(element, in: snapshot.elements, screen: snapshot.screen,
                                                       paintOrderIsReal: paintOrderKnown) {
            return .refused("the soft keyboard was closed before \(verb) \(step.locatorSummary), and the target's centre"
                + " (\(Int(saturating: element.frame.centerX)), \(Int(saturating: element.frame.centerY))) is now covered by \(TapTargetGeometry.describe(over)),"
                + " which scrolling its container did not clear — a touch there would land on \(TapTargetGeometry.describe(over))"
                + " (nothing was \(done))", kind: nil)
        }
        // 見えている部分を押す形(覆いが残っている)は、窓が伸びきるまで読み直す(閉じた直後の木は窓が伸びる途中で、タブ列を
        // 実際より下に申告する = その木で決めた部分がタブを押して遷移した。Flutter の Android 横向き 5 回中 1 回)。
        // 対象と覆いの枠が続けて2回同じになったら決める。少なくとも1回は読み直し、上限はステップの待ちの予算(新しい数字を置かない)。
        // 読み直しはブリッジの ref の表を作り直すので、引けなくなったら前の木の要素では撃たない
        if allowsVisiblePart, paintOrderKnown,
           TapTargetGeometry.overlayCoveringForUncover(element, in: snapshot.elements, screen: snapshot.screen,
                                                       paintOrderIsReal: paintOrderKnown) != nil {
            let clock = ContinuousClock()
            let deadline = clock.now + .seconds(step.timeout ?? tunables.defaultTimeout)
            var settled = false
            var lost: SnapshotResponse?
            repeat {
                let start = clock.now
                let next: SnapshotResponse
                switch snapshotSource {
                case .primary: next = try await freshSnapshot(.afterOwnMove)
                case .driver(let other): next = try await other.snapshot(bypassingCache: true)
                }
                phase.snapshotMs += DurationConversion.milliseconds(clock.now - start)
                // 伸びる途中の1枚で一瞬引けないことはあるので、予算の内は読み直す。予算を使い切っても引けなければ撃たない
                guard let (moved, _) = SameTargetResolution.resolve(step: step, original: element,
                                                                    originalElements: snapshot.elements, in: next)
                else { lost = next; continue }
                lost = nil
                settled = TapTargetGeometry.coverGeometryUnchanged(element, in: snapshot, moved, in: next)
                element = moved
                snapshot = next
            } while !settled && clock.now < deadline
            if lost != nil {
                return .refused("the soft keyboard was closed before \(verb) \(step.locatorSummary), and the target was not on the"
                    + " screen while the window grew back (nothing was \(done))", kind: .notFound)
            }
            if !settled {
                note = Self.joinNotes(note, "the target or what covers it was still moving when the step's wait ran out —"
                    + " the uncovered part was chosen from the last reading")
            }
        }
        return .settled(element: element, snapshot: snapshot, note: note)
    }

    /// **frame の中心を撃つ指の操作で、中心が画面の外なら撃たずに断る文**(長押し・doubleTap・要素から要素へのドラッグの始点と終点・
    /// Android のピンチ)。ウィンドウ外のタッチは黙って落ちるので撃っても何も起きず ok になる。
    /// 判定は `TapTargetGeometry.offscreenScrollGateCentre`(画面より大きい軸は免除)。探索の「見つかった」ゲート(`isOffscreenForSearch`)はこの操作では
    /// 横の見切れの例外を効かせない(`searchLeavesAcrossClip`)ので、探索が見つけた対象をここで断ることはない形に揃う。
    /// **tap の押すだけの形は対象外**(`visibleTapRect` で見えている部分へ寄せる経路があり、助言に止めている)。
    /// iOS のピンチは XCUITest が identifier の要素へ撃つので対象外(中心の外を撃つとは限らない)。文言は呼び手ごと
    /// 探索が、探索軸と直交する向きだけで見切れた対象を寄せずに見つかったにしてよいか(DR-278)。検証(`assert` あり)は可視性の確認
    /// (`stageOffscreen` = 中心が画面の外なら見えない)と割れるので効かせない。中心を撃つ操作も断られるので効かせない。
    /// 効くのは見えている部分を押す tap と、撃たない scrollTo 等
    func searchLeavesAcrossClip(_ step: FlowStep) -> Bool {
        step.assert == nil && !PreFireGuard.touchesFrameCentre(action: step.action ?? "", step: step, isAndroid: isAndroid)
    }

    static func offscreenCentreRefusal(action: String, step: FlowStep, element: ElementInfo,
                                       screen: FTRect, isAndroid: Bool, role: String? = nil) -> String? {
        guard PreFireGuard.touchesFrameCentre(action: action, step: step, isAndroid: isAndroid), let c = TapTargetGeometry.offscreenScrollGateCentre(for: element, screen: screen) else { return nil }
        return "cannot \(action): the \(role ?? "target")'s centre (\(Int(saturating: c.x)), \(Int(saturating: c.y))) is outside the visible screen"
            + " (\(Int(saturating: screen.width))x\(Int(saturating: screen.height))), so the touch would land nowhere and nothing was sent."
            + FailureTextLayout.remedyLine("Bring it into view first (scroll: / scrollTo)")
    }

    /// 枠が画面の原点に貼り付いた小さな要素へ撃たない断り(描かれた位置が申告されていない = 撃つとステータスバーに当たり、前のアプリへ
    /// 移りうる。DR-203。判定は `TapTargetGeometry.isPinnedToScreenOrigin`。MCP は `aboveScreenRefusal`)。要素へ撃つ操作だけ
    static func originPinnedRefusal(action: String, step: FlowStep, element: ElementInfo, screen: FTRect) -> String? {
        guard action != "select", PreFireGuard.keyboardSensitiveActions.contains(action),
              TapTargetGeometry.isPinnedToScreenOrigin(element, screen: screen) else { return nil }
        return "did not touch \(step.locatorSummary): \(TapTargetGeometry.describe(element))'s reported frame sits at the top-left corner"
            + " of the screen, so the framework did not report where it is drawn — a touch would land on that corner (the status"
            + " bar, which can switch to the previous app), so nothing was touched"
            + FailureTextLayout.remedyLine("Point at a neighbouring element instead (the row or label next to it, or a relative selector such as :right)")
    }

    /// doubleTap の撃つ前の注記(tap と同じ内容。MCP の ft_double_tap も同じ。片方だけ黙ると判断が食い違う)
    /// `centreTouched` = 枠の中心を叩くか。覆われていない部分を叩く回は、中心の覆いの注記(「覆いに当たったかもしれない」)を言わない
    func doubleTapAdvisoryResult(_ element: ElementInfo, in snapshot: SnapshotResponse, centreTouched: Bool) async -> TapTargetGeometry.OcclusionAdvisory {
        guard centreTouched else {
            let keyboard = KeyboardOcclusion.resolve(reported: snapshot.keyboardFrame, in: snapshot.elements, screen: snapshot.screen)
            return .init(text: keyboard.advisory(for: element) ?? OverlayWindowOcclusion.forNote(snapshot).advisory(for: element)
                            ?? TapTargetGeometry.disabledAdvisory(for: element), namingSuppressed: false)
        }
        return await resolvingPaintOrder(snapshot, fetch: true, { naming in TapTargetGeometry.advisoryResult(
            for: element, in: snapshot.elements, screen: snapshot.screen,
            keyboardOcclusion: KeyboardOcclusion.resolve(reported: snapshot.keyboardFrame, in: snapshot.elements, screen: snapshot.screen),
            overlayWindows: OverlayWindowOcclusion.forNote(snapshot),
            // 上端の帯は撃つ点を寄せる(performGesture)ので警告しない(tap と同じ)
            safeAreaTop: TapTargetGeometry.topBandTapY(for: element.frame, safeAreaTop: snapshot.safeAreaTop,
                                                       screen: snapshot.screen) == nil ? snapshot.safeAreaTop : .unknown,
            naming: naming) }, suppressed: \.namingSuppressed)
    }

    /// 探索が送って木を動かした先の対象が、XCUITest の当たり判定では押せず、同じ中心を持つ別の押せる要素は押せる
    /// (= 対象は別の層の下に送り込まれている)ときの、その要素の名指し。**探索が「見つかった」と言わないためだけに使う**
    /// (撃つ前の断りにはしない: XCUITest の false は SwiftUI で送って戻した FAB で誤る)。同じ理由で、
    /// 枠が変わっていない対象(浮いたボタンは送りで動かない)には掛けない。中心が重ならなければ何も聞かない
    /// Android は当たり判定が無いので幾何で言う(`screenPinnedCover`)。比べる基準は両 OS とも探索の始めの読み(端に着いた後の直前の読みは対象も動かない)
    func unhittableUnderAnotherPressable(_ element: ElementInfo, previous: SnapshotResponse?,
                                         start: SnapshotResponse? = nil,
                                         in snapshot: SnapshotResponse) async -> String? {
        guard let base = start ?? previous else { return nil }
        if isAndroid {
            guard !paintOrderIsReal(snapshot.elements) else { return nil }
            return TapTargetGeometry.screenPinnedCover(element, previous: base.elements, in: snapshot.elements)
                .map(TapTargetGeometry.describe)
        }
        guard !primaryCaptureOmitsSystemUI else { return nil }
        let unmoved = base.elements.contains {
            $0.identifier == element.identifier && $0.label == element.label && $0.type == element.type
                && $0.frame == element.frame
        }
        guard !unmoved else { return nil }
        let centre = (x: element.frame.centerX, y: element.frame.centerY)
        let family = TapTargetGeometry.lineage(of: element, in: snapshot.elements)
        let others = snapshot.elements.filter { e in
            !family.contains(e.ref) && AmbiguousMatch.isPressable(e) && e.frame != element.frame
                && e.frame.x <= centre.x && centre.x <= e.frame.x + e.frame.width
                && e.frame.y <= centre.y && centre.y <= e.frame.y + e.frame.height
        }
        guard !others.isEmpty, await driver.hitTest(query: HitTestQuery(element)) == .hittable(false) else { return nil }
        // 手前に描かれやすい木の後ろから聞き、押せると答えた最初の1つで止める
        for other in others.reversed() where await driver.hitTest(query: HitTestQuery(other)) == .hittable(true) {
            return TapTargetGeometry.describe(other)
        }
        return nil
    }
}
