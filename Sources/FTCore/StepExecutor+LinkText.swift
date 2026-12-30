// tap(sel, linkText:) の本体。位置の決め方は 主の木 → (iOS の inapp-boost)アプリの XCUITest の木 → OCR(DR-253)。
// 位置が決まったら座標タップの既存経路(executeDirectCoordinateTap)で撃つ
// = in-app が要素の無い点を XCUITest へ回す等の振り分けをそのまま通る

import Foundation

extension StepExecutor {

    func executeTapLinkText(_ linkText: String, element: ElementInfo, snapshot: SnapshotResponse,
                            step: FlowStep, notes: String?, phase: inout PhaseAccumulator) async throws -> StepOutcome {
        let primaryChild = LinkTextLocator.treeChild(linkText: linkText, element: element, in: snapshot.elements)
        var point = primaryChild.map(LinkTextLocator.centrePoint(of:))
        // XCUITest の木を読んだ時間は、後の OCR の読み直しの予算(stepStart からの経過)に数える(数えないと締め切りを越えて読み直す)
        let lookupClock = ContinuousClock()
        let lookupStart = lookupClock.now
        // iOS の inapp-boost: in-app の木に子の文字が無くても、アプリの XCUITest の木はリンクを子として持つ(SwiftUI の文中のリンク。
        // xcuitest モードはこれで押せていた)。同じ要素を引けて子に文字があれば、その点を本物のタッチ(XCUITest)で押す。
        // OCR の有無に関わらず OCR より先に見る(子の枠は読み違いが無い・機械で経路を割らない = DR-253)。読むのは主の木で見つからなかったときだけ
        if point == nil, !isAndroid, let td = typeDriver, let bundleID = consultBundleID(),
           let tree = await readAppXCUITestTree(xcuitest: td, bundleID: bundleID, phase: &phase),
           let twin = ElementCorrespondence.sameElement(element, in: tree.elements),
           let child = LinkTextLocator.treeChild(linkText: linkText, element: twin, in: tree.elements) {
            // 折り返したリンクの子の枠は2行の外接矩形で、中心は行間に落ちうる = XCTest の押す点を聞く → 中心と同じなら段落の他の片を引いた残り
            // (`uncoveredPoint`)→ どちらも無ければ中心
            let answer = await Self.linkHitAnswer(child: child, in: tree.elements, via: td)
            let hit = answer.point
            let uncovered = hit == nil && answer.hittable && LinkTextLocator.maybeWrapped(child)
                ? LinkTextLocator.uncoveredPoint(of: child, paragraph: twin, in: tree.elements, scale: td.pointScale) : nil
            let found = hit.map { LinkTextLocator.Point(x: $0.x, y: $0.y, source: .tree) } ?? uncovered ?? LinkTextLocator.centrePoint(of: child)
            if let refusal = await linkTextPointRefusal(x: found.x, y: found.y, element: element, snapshot: snapshot) {
                return StepOutcome(status: failed(.notFound,
                    "cannot tap the link text \"\(linkText)\" inside \(TapTargetGeometry.describe(element)): \(refusal)"))
            }
            let clock = ContinuousClock()
            let start = clock.now
            try await td.tap(x: found.x, y: found.y)
            phase.actionMs += DurationConversion.milliseconds(clock.now - start)
            return StepOutcome(status: .passed, driverFallback: Self.joinNotes(notes,
                "link text \"\(linkText)\" located by the app's XCUITest tree at (\(Int(saturating: found.x.rounded())), \(Int(saturating: found.y.rounded())))"
                    + (hit != nil ? Self.linkHitPointNote : uncovered != nil ? Self.linkUncoveredNote : Self.linkCentreNote),
                "sent via XCUITest", td.lastActionNote))
        }
        // 主の木で決まった点でも、子の枠が1行の高さに収まらないとき(折り返したかもしれない)だけ、アプリの XCUITest の木の同じ子で
        // XCTest の押す点を聞き直す。1行のリンクでは木も照会も増やさない(Android は XCTest が無い)
        // XCUITest の木で同じ子を引け、押せると答えた点が中心と同じなら、主の木で段落の前後の片を引いた残り(`uncoveredPoint`)。
        // 木を読めない・同じ子を引けない・押せないと答えた・xcuitest モード(typeDriver なし)は中心
        var xcuitestHit = false, uncoveredHit = false
        if let primary = point, primary.source == .tree, let child = primaryChild, LinkTextLocator.maybeWrapped(child),
           !isAndroid, let td = typeDriver, let bundleID = launchedBundleID,
           let tree = await readAppXCUITestTree(xcuitest: td, bundleID: bundleID, phase: &phase),
           let twin = ElementCorrespondence.sameElement(child, in: tree.elements) {
            let answer = await Self.linkHitAnswer(child: twin, in: tree.elements, via: td)
            if let hit = answer.point {
                point = LinkTextLocator.Point(x: hit.x, y: hit.y, source: .tree)
                xcuitestHit = true
            } else if answer.hittable, let free = LinkTextLocator.uncoveredPoint(of: child, paragraph: element, in: snapshot.elements, scale: driver.pointScale) {
                point = free
                uncoveredHit = true
            }
        }
        if isAndroid, let primary = point, primary.source == .tree, let child = primaryChild,
           let free = LinkTextLocator.androidWrappedPoint(of: child, paragraph: element, in: snapshot.elements, scale: driver.pointScale) {
            point = free
            uncoveredHit = true
        }
        // どちらの木にも無くて OCR が要るのに OCR が使えない環境(macOS 26)は、撮る前に断る(「読めなかった」と言わない)
        if point == nil, !OCRSupport.isSupported {
            return StepOutcome(status: failed(.notFound, Self.linkTextOCRUnsupportedMessage(linkText: linkText, element: element)))
        }
        var ocrLines: [String] = []
        var ocrAttempts = 0
        // OCR へ渡した絵のうちアプリの領域が一色だった枚数(失敗文に事実として添える。読めないのが絵のせいか読みのせいかを分ける)
        var blankShots = 0
        // 読み手が戻るのを待った時間(待った回だけ文言に添える)
        var readerWait: Duration?
        var waitedForBlankShots = false
        // 読みが要素のテキストと一致せず撮り直した枚数(iOS。撮り直した回だけ注記に添える)
        var unsettledShots = 0
        if point == nil {
            // コンパイルを待つ(待った分は DeadlineExclusion が締め切りから差し引く。テキストの可視性検証の OCR と同じ使い方)
            let compileStart = lookupClock.now
            let compiled = await RegionText.awaitModelCompile(mode: .on)
            // コンパイルの待ちは締め切りから外す(DeadlineExclusion)ので、読み直しの予算にも数えない
            let compileWait = lookupClock.now - compileStart
            let clock = ContinuousClock()
            let stepStart = clock.now - (lookupClock.now - lookupStart - compileWait)
            var roundStart = clock.now
            if let failure = try await ocrRound(linkText, element: element, snapshot: snapshot, compiled: compiled, phase: &phase,
                                                point: &point, lines: &ocrLines, attempts: &ocrAttempts, blanks: &blankShots, unsettled: &unsettledShots) {
                return failure
            }
            // **読み手がその瞬間に失敗していたなら、戻るのを待って読み直す**(読みは操作ではないので撃ち直しても二重にならない。
            // 文字は画面にあるので人なら押せる)。高負荷・FM が死ぬ前の ANE で数分のうちに読めたり読めなかったりした。
            // 上限はステップの外枠の中にもう1周(確かめ + 撮影 + OCR)が収まる間 = `SlowSnapshotBudget` と同じ見積もり。
            // 外枠の無い呼び手(MCP)は待たない
            // **渡した絵が全部一色だったときも同じく待つ**(撮った絵が白い = 描画か撮影が追いついていない。撮り直しの 1 秒で
            // 足りなかった高負荷の Emulator で、OCR が 1 文字も読めずに落ちた)。読み手の故障の確かめは絵が描かれていた回だけ
            let allShotsBlank = blankShots >= LinkTextLocator.ocrShotAttempts
            // 待つのは読み手が死んでいる回だけ(取り合い = ほかの確かめがロックを持つ間は、待っても読み手の回復を見ていない)
            let readerFailed = ocrAttempts > 0 && blankShots < LinkTextLocator.ocrShotAttempts
                ? await RegionText.readerCheckWithoutOverlap() == .dead : false
            if point == nil, ocrLines.isEmpty, allShotsBlank || readerFailed, commandTimeoutMs != nil {
                waitedForBlankShots = allShotsBlank
                let waitStart = clock.now
                var roundMs = DurationConversion.milliseconds(clock.now - roundStart)
                while SlowSnapshotBudget.mayRetake(stepElapsedMs: DurationConversion.milliseconds(clock.now - stepStart), lastSnapshotMs: roundMs,
                                                   commandTimeoutMs: commandTimeoutMs) {
                    roundStart = clock.now
                    try? await Task.sleep(for: LinkTextLocator.ocrReshotInterval)
                    let readerUp = allShotsBlank ? true : await RegionText.readerCheckWithoutOverlap() != .dead
                    guard readerUp else { roundMs = DurationConversion.milliseconds(clock.now - roundStart); continue }
                    blankShots = 0
                    if let failure = try await ocrRound(linkText, element: element, snapshot: snapshot, compiled: compiled, phase: &phase,
                                                        point: &point, lines: &ocrLines, attempts: &ocrAttempts,
                                                        blanks: &blankShots, unsettled: &unsettledShots) {
                        return failure
                    }
                    roundMs = DurationConversion.milliseconds(clock.now - roundStart)
                    if point != nil || !ocrLines.isEmpty { break }
                }
                readerWait = clock.now - waitStart
            }
        }
        // 何も読めなかったのが読み手の故障か(描かれた絵が1枚でもあったときだけ確かめる。RegionText.readerIsAlive)
        let readerUnusable = point == nil && ocrLines.isEmpty && ocrAttempts > 0
            && blankShots < LinkTextLocator.ocrShotAttempts
            ? await OCRReaderFact.unusable() : nil
        let waitedFact = readerWait.map {
            "waited \(FTSeconds.format((Double(DurationConversion.milliseconds($0)) / 100).rounded() / 10))s for "
                + (waitedForBlankShots ? "a non-blank screenshot" : "the OCR reader to recover")
        }
        let unsettledFact: String? = unsettledShots == 0 ? nil
            : "retook the screenshot \(unsettledShots) time(s): the OCR read did not match the element's text yet (the screen was still moving)"
        guard let point else {
            let read = (ocrLines.isEmpty ? "OCR read no text in the element"
                : "OCR read: " + ocrLines.map { "\"\($0)\"" }.joined(separator: ", "))
                + (blankShots > 0 ? "; the app area of \(blankShots) of the screenshots given to OCR was a single colour"
                    + " (nothing drawn yet, or the capture failed)" : "")
                + (readerUnusable.map { "; \($0), so this does not show that the link text is missing" } ?? "")
                + (waitedFact.map { "; \($0)" } ?? "")
            return StepOutcome(status: failed(.notFound,
                "cannot find the link text \"\(linkText)\" inside \(TapTargetGeometry.describe(element)):"
                    + " no descendant in the tree has that label, and the text was not found in the element's pixels"
                    + " (\(read); \(ocrAttempts) OCR pass\(ocrAttempts == 1 ? "" : "es"))"))
        }
        if let refusal = await linkTextPointRefusal(x: point.x, y: point.y, element: element, snapshot: snapshot) {
            return StepOutcome(status: failed(.notFound,
                "cannot tap the link text \"\(linkText)\" inside \(TapTargetGeometry.describe(element)): \(refusal)"))
        }
        // **OCR で決めた点は1つのノードの中の点**。in-app の座標タップは「点を含むノードを activate」するので、
        // 段落ノードの activate(= 押した位置と無関係なリンク)に化ける。inapp-boost モードでは本物のタッチ(XCUITest)で撃つ。
        // 木の子孫で決めた点はそのノード自身なので従来の経路でよい
        if point.source == .ocr, let td = typeDriver {
            let clock = ContinuousClock()
            let start = clock.now
            try await td.tap(x: point.x, y: point.y)
            phase.actionMs += DurationConversion.milliseconds(clock.now - start)
            return StepOutcome(status: .passed,
                               driverFallback: Self.joinNotes(notes,
                                   "link text \"\(linkText)\" located by ocr"
                                       + " at (\(Int(saturating: point.x.rounded())), \(Int(saturating: point.y.rounded())))",
                                   "sent via XCUITest (a point inside one node)", td.lastActionNote, waitedFact, unsettledFact))
        }
        // XCTest が押す点は本物のタッチで押す(in-app の座標タップは点を含むノードの activate)
        if xcuitestHit, let td = typeDriver {
            let clock = ContinuousClock()
            let start = clock.now
            try await td.tap(x: point.x, y: point.y)
            phase.actionMs += DurationConversion.milliseconds(clock.now - start)
            return StepOutcome(status: .passed, driverFallback: Self.joinNotes(notes,
                "link text \"\(linkText)\" located by tree at (\(Int(saturating: point.x.rounded())), \(Int(saturating: point.y.rounded())))"
                    + Self.linkHitPointNote,
                "sent via XCUITest", td.lastActionNote, waitedFact, unsettledFact))
        }
        let tapped = try await executeDirectCoordinateTap(step: step, x: point.x, y: point.y, phase: &phase)
        return StepOutcome(status: tapped.status,
                           driverFallback: Self.joinNotes(notes,
                               "link text \"\(linkText)\" located by \(point.source.rawValue)"
                                   + " at (\(Int(saturating: point.x.rounded())), \(Int(saturating: point.y.rounded())))"
                                   + (uncoveredHit ? Self.linkUncoveredNote : ""),
                               tapped.driverFallback, waitedFact, unsettledFact))
    }

    /// 決めた点を押さない理由(無ければ nil)。in-app は手前の別ウィンドウを木で申告しない(`linkTextPointCoverRefusal` では分からない)ので、点のタッチが
    /// 要素の窓より手前の窓へ届くかをアプリに聞く。`lands` に無いことでは断らない(RN の文字のタッチは親が受ける)
    func linkTextPointRefusal(x: Double, y: Double, element: ElementInfo, snapshot: SnapshotResponse) async -> String? {
        if let refusal = Self.linkTextPointCoverRefusal(x: x, y: y, snapshot: snapshot) { return refusal }
        guard !isAndroid, primaryCaptureOmitsSystemUI, !actsOnFallbackTreeThisStep,
              await driver.touchLands(x: x, y: y, refs: [element.ref])?.behindWindow?.contains(element.ref) == true else { return nil }
        return "the link lies under another window in front of the app, which would take the touch (nothing was touched)"
            + FailureTextLayout.remedyLine("Close that window first")
    }

    /// linkText は tap 本線の reachPastKeyboard を通らないのでここで断る。木で決めた点・OCR で決めた点の両方に掛ける
    static func linkTextPointCoverRefusal(x: Double, y: Double, snapshot: SnapshotResponse) -> String? {
        guard TapTargetGeometry.isPointOnScreen(x: x, y: y, screen: snapshot.screen) else {
            return "the point to press (\(Int(saturating: x.rounded())), \(Int(saturating: y.rounded()))) is outside the screen (nothing was touched)"
                + FailureTextLayout.remedyLine("Bring the link into view first (scroll: / scrollTo)")
        }
        switch PointCover.at(x: x, y: y, in: snapshot) {
        case .keyboard: return "the link lies under the software keyboard"
            + FailureTextLayout.remedyLine("Close it first (hideKeyboard()), then tap again")
        case .overlayWindow: return "the link lies under an overlay window drawn above the app"
            + FailureTextLayout.remedyLine("Dismiss it first")
        case nil: return nil
        }
    }

    static func linkTextOCRUnsupportedMessage(linkText: String, element: ElementInfo) -> String {
        "cannot find the link text \"\(linkText)\" inside \(TapTargetGeometry.describe(element)):"
            + " no descendant in the tree has that label, and reading the element's pixels is unavailable"
            + " (\(OCRSupport.requirement))"
    }

    /// OCR の1周: 最大 `ocrShotAttempts` 回撮って読む。位置が決まるか、文字が読めたら(= その絵にリンクの語が無い)止める。
    /// 戻り値は OCR が固まったときの失敗(それ以外は nil)
    private func ocrRound(_ linkText: String, element: ElementInfo, snapshot: SnapshotResponse, compiled: RegionText.ModelCompileWaitOutcome,
                          phase: inout PhaseAccumulator, point: inout LinkTextLocator.Point?, lines: inout [String],
                          attempts: inout Int, blanks: inout Int, unsettled: inout Int) async throws -> StepOutcome? {
        let clock = ContinuousClock()
        for attempt in 1...LinkTextLocator.ocrShotAttempts {
            if attempt > 1 { try? await Task.sleep(for: LinkTextLocator.ocrReshotInterval) }
            let start = clock.now
            // キーボード表示中は XCUITest の絵(inapp-boost の in-app の絵はキーボードが写らず、キーボードの下の位置を読んで撃つ)
            let png = try await judgmentScreenshot(keyboardShown: KeyboardWait.isShown(snapshot), phase: &phase)
            phase.snapshotMs += DurationConversion.milliseconds(clock.now - start)
            // 落ちたときの証跡は OCR が見た絵(StepOutcome.evidenceImage。失敗時の絵は判定の後に撮るので別物)
            classifierScreenshotThisStep = png
            if BlankFrameDetector.isUnjudgeable(pngData: png) { blanks += 1 }
            let frame = element.frame, screen = snapshot.screen
            let elementTexts = [element.label, element.value].compactMap { $0 }
            let outcome = await TaskBudget.run(LinkTextLocator.ocrBudget) {
                await RegionText.locateLink(linkText: linkText, pngData: png, frame: frame, screen: screen,
                                              elementTexts: elementTexts)
            }
            guard case .value(let located) = outcome else {
                return StepOutcome(status: failed(.timeout,
                    "cannot find the link text \"\(linkText)\" inside \(TapTargetGeometry.describe(element)):"
                        + " " + LinkTextLocator.ocrTimedOutText(afterCompileWait: compiled)))
            }
            attempts += located?.attempts ?? 0
            // **iOS は読みが要素のテキストと一致しない絵を撮り直す**(押し込みの遷移の途中 = 木は行き先の枠・絵は動いている途中。
            // 押し違いの ✅ と「見つからない」の赤の両方の元 = LinkTextLocator.readMatchesElement)。Android の木は今の画面そのもので
            // この食い違いが無い。最後の1枚は一致しなくても従来どおり使う(OCR の誤読で毎回一致しない要素を赤にしない)
            if !isAndroid, attempt < LinkTextLocator.ocrShotAttempts, let located, !located.lines.isEmpty,
               !LinkTextLocator.readMatchesElement(lines: located.lines, elementTexts: elementTexts) {
                lines = located.lines
                unsettled += 1
                continue
            }
            if let located {
                lines = located.lines
                if let p = located.point { point = .init(x: p.x, y: p.y, source: .ocr); return nil }
            }
            // 文字が読めたのに見つからない = その絵にリンクの文字列が無い(撮り直しても変わらない)
            if !lines.isEmpty { return nil }
        }
        return nil
    }
}

extension FlowStep {
    /// `tap(要素, linkText: "")` は押す先の語が無い引数の誤り(OCR を払ってから「見つからない」と言わず、撃つ前に断る)。
    /// 呼ぶのは `StepExecutor.executeStep` の入口(`secondsArgumentViolation` の隣)
    var linkTextArgumentViolation: String? {
        guard let linkText, TextNormalization.isBlank(linkText) else { return nil }
        return "linkText must not be empty (got \"\(linkText)\") — pass the text to press inside \(locatorSummary),"
            + " or leave linkText: out to tap the element itself"
    }
}
