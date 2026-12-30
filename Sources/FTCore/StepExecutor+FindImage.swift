// StepExecutor+FindImage.swift
// findImage / findImages / existImage(Shirates Vision の移植)のアクション。照合の中核は FindImage.swift。
// **existImage は findImage と同じ探索を通り、見つからなかったときだけ失敗にする**(Shirates の existImage =
// findImage(throwsException = false) + isFound の検査。探索を2つ持たない)。
// **findImage / findImages は見つからなくても失敗にしない**(select と同じ = ユーザー決定。見つけた要素は
// `imageMatchesThisStep` → StepOutcome.imageMatches で DSL へ返し、空なら空要素)。
// 失敗にするのは設定の誤り(テンプレートが無い・引数が範囲外・scrollFrame が解決できない)と、
// Vision が答えを出せない状態(縮退 = `FindImage.isDegenerate` / 要求の失敗 = execution error)だけ。

import CoreGraphics
import Foundation
import ImageIO

extension StepExecutor {

    func executeFindImage(_ action: String, step: FlowStep,
                          phase: inout PhaseAccumulator) async throws -> StepOutcome {
        let single = action != "findImages"
        let label = step.expected ?? ""
        if FindImage.isBlankName(label) {
            markFailure(.argumentRejected)
            return StepOutcome(status: .failed(FindImage.blankNameRefusal(command: action, name: label)))
        }
        let tolerance = step.aspectRatioTolerance ?? FindImage.defaultAspectRatioTolerance
        if let error = FindImage.validate(aspectRatioTolerance: tolerance) {
            return StepOutcome(status: .failed(error))
        }
        guard let root = visionClassifierProjectRoot else {
            return StepOutcome(status: .failed("\(action) needs the project directory to read template images"
                + " from vision/classifiers/\(DefaultClassifier.name)"))
        }
        let directory = VisionClassifier.directory(projectRoot: root, name: DefaultClassifier.name)
        let allTemplates = FindImage.templateFiles(label: label, classifierDirectory: directory, isAndroid: isAndroid)
        guard !allTemplates.isEmpty else {
            return StepOutcome(status: .failed(FindImage.MatchError.noTemplate(
                label: label, directory: "vision/classifiers/\(DefaultClassifier.name)").description))
        }
        // findImages もラベルの見本を全部使う(Shirates は getFile の1枚だけ。差は FindImage.mergeAcrossTemplates)
        let templates = allTemplates
        let threshold: Double? = single ? (step.imageThreshold ?? FindImage.defaultThreshold) : step.imageThreshold

        var notes: [String] = []
        var scan = ImageScan(found: [], nearest: nil, classified: false)
        if let rawDirection = step.direction {
            let direction = FTSwipeDirection(rawValue: rawDirection) ?? .up
            let maxSwipes = max(0, step.maxSwipes ?? tunables.defaultMaxSwipes)
            var previous: String?
            var unchanged = 0
            var swipes = 0
            var viaXCUITest = false
            var step = step
            var attempt = -1, keyboardClosed = false
            var keyboardHeldAtSwipes: Int?, frameReopened = false
            while attempt < maxSwipes {
                attempt += 1
                // 送った直後は整定を待ってから撮る(スクロール探索と同じ。動いている画面を切り出さない)
                var snapshot = try await settledSignature(phase: &phase).snapshot
                try await dismissInterruption(in: &snapshot, phase: &phase)
                scan = try await scanImage(templates: templates, label: label, single: single,
                                           threshold: threshold, tolerance: tolerance,
                                           snapshot: snapshot, carried: scan.nearest, phase: &phase)
                if !scan.found.isEmpty || attempt == maxSwipes { break }
                // 2周続けて木が変わらなければ端(runScrollSearch と同じ打ち切り。1周で切らないのは
                // 遅れて描画される行を「動かなかった」と誤断しないため)
                let signature = Self.edgeSignature(snapshot, contentRegion: edgeContentRegion(step: step, in: snapshot), vertical: direction == .up || direction == .down)
                unchanged = signature == previous ? unchanged + 1 : 0
                previous = signature
                if unchanged >= 2 { break }
                if !frameReopened, try await snapshotRevealingNamedFrame(step: step, in: snapshot, phase: &phase) != nil {
                    frameReopened = true
                    previous = nil; unchanged = 0; attempt -= 1
                    continue
                }
                if ScrollFrameResolution.scrollFrameUnresolved(step, in: snapshot) {
                    return StepOutcome(status: await scrollFrameDisappearedStatus(
                        step, action: "search", swipes: swipes, owner: snapshot.sessionBundleID,
                        typeAdvice: Self.scrollFrameTypeAdvice(step, in: snapshot)))
                }
                let path = scrollPath(step: step, intent: .search, in: snapshot)
                    ?? unframedSwipeInsideOpenPanel(step: step, intent: .search, in: snapshot)
                    ?? unframedSwipeInsideWebArea(step: step, intent: .search, in: snapshot)
                    ?? unframedSwipeStartingInsidePage(step: step, intent: .search, in: snapshot)
                // 名指しの枠をキーボードが隠していて払えない回は、閉じて照合し直してから払う(閉じて見えた画像を通り過ぎない。`runScrollSearch` と同じ)
                if path == nil, let noRoom = scrollFrameNoRoomThisStep, !keyboardClosed, KeyboardWait.isShown(snapshot) {
                    keyboardClosed = true
                    let after = try await closeKeyboardHidingNamedFrame(noRoom, in: snapshot, step: step, phase: &phase)
                    step = NamedScrollFrame.reframed(step, before: snapshot, after: after)
                    previous = nil; unchanged = 0; attempt -= 1
                    continue
                }
                keyboardClosedBeforeSwipe = nil
                // 出口がキーボードを閉じた回は送らず、閉じた後の画面を照合し直す(`runScrollSearch` と同じ)
                let holding = keyboardHeldAtSwipes != swipes
                if try await swipeWithFallback(direction, intent: .search, path: path,
                                               guardingKeyboardIn: snapshot, step: step,
                                               holdingAfterKeyboardClose: holding,
                                               phase: &phase) { viaXCUITest = true }
                if let closed = keyboardClosedBeforeSwipe {
                    step = NamedScrollFrame.reframed(step, before: snapshot, after: closed)
                    if holding {
                        keyboardHeldAtSwipes = swipes
                        previous = nil; unchanged = 0; attempt -= 1
                        continue
                    }
                    previous = Self.edgeSignature(closed, contentRegion: edgeContentRegion(step: step, in: closed), vertical: direction == .up || direction == .down)
                }
                swipes += 1
            }
            scrollSwipesThisStep = swipes
            if viaXCUITest { notes.append("fell back to XCUITest") }
            if swipes > 0 { notes.append("\(swipes) swipe\(swipes == 1 ? "" : "s")") }
        } else {
            let clock = ContinuousClock()
            let deadline = Date().addingTimeInterval(step.timeout ?? tunables.defaultTimeout)
            var backoff = PollBackoff()
            var freshRetry = AssertFreshRetry(bypassOnRepoll: repollBypassesCache, bypassOnComposeTree: repollMayBypassOnComposeTree)
            while true {
                let start = clock.now
                var snapshot = try await assertionSnapshot(&freshRetry)
                phase.snapshotMs += DurationConversion.milliseconds(clock.now - start)
                try await dismissInterruption(in: &snapshot, phase: &phase)
                scan = try await scanImage(templates: templates, label: label, single: single,
                                           threshold: threshold, tolerance: tolerance,
                                           snapshot: snapshot, carried: scan.nearest, phase: &phase)
                if !scan.found.isEmpty { break }
                if Date() >= deadline {
                    // existImage は失敗と決める前にキャッシュを捨てた1周を確かめる(findImage は空を返すだけなので足さない)
                    if action == "existImage", freshRetry.arm(ifSupported: driver.supportsCacheBypass) { continue }
                    break
                }
                let waitStart = clock.now
                try await Task.sleep(for: backoff.nextDelay())
                phase.waitMs += DurationConversion.milliseconds(clock.now - waitStart)
            }
        }
        notes.insert(Self.findImageNote(scan, single: single, threshold: threshold), at: 0)
        notes.insert("\(scan.compared) compared", at: 1)
        if let used = Self.templateNote(scan, single: single) { notes.insert(used, at: 2) }
        if action == "existImage", scan.found.isEmpty {
            let hint = FindImage.variantTemplateHint(
                variant: variantName, label: label,
                hasVariantTemplate: variantName.map {
                    FindImage.hasVariantTemplate(variant: $0, label: label, classifierDirectory: directory)
                } ?? false)
            return StepOutcome(status: failed(.notFound, Self.existImageFailure(
                label: label, scan: scan, threshold: threshold,
                attached: classifierScreenshotThisStep != nil, variantHint: hint)),
                               driverFallback: notes.dropFirst().joined(separator: " / "))
        }
        imageMatchesThisStep = scan.found
        if single { resolvedElementThisStep = scan.found.first?.element }
        // 採った要素を続く検証が確かめて落ちたとき用に、照合した絵を次の1ステップへ持ち越す(StepExecutor の doc)
        if single, !scan.found.isEmpty { imageMatchScreenshotForNextStep = classifierScreenshotThisStep }
        return StepOutcome(status: .passed, driverFallback: notes.joined(separator: " / "))
    }

    struct ImageScan {
        var found: [FindImage.Match]
        /// 見つからなかったときの理由文に使う、最も近かった候補(周回を跨いで最小を持つ)
        var nearest: FindImage.Match?
        /// findImage の1位が閾値を超え、DefaultClassifier の分類(classificationConfirmed)で採った
        var classified: Bool
        /// 最後に照合した画面で特徴量を比べた候補の数(テンプレートを複数試したら合計)。所要の説明に出す
        var compared = 0
        /// 最後のスクリーンショットが画像として読めなかった(「似た形の要素が無い」と言い分けるため)
        var screenshotUnreadable = false
        /// findImage で採った見本の照合で、採った距離と同じ距離だった候補の数(採った候補を含む)と次点の距離。
        /// 記述に残す事実(文字だけ違う行が距離 0.000 で木の先頭の行に当たった = 全候補が同じ特徴量になる縮退か、
        /// その行だけかを分ける材料。判定には使わない)
        var tiedAtBest = 0
        var nextDistance: Double?
    }

    /// 1枚の画面で照合する。findImage はテンプレートを順に試し、最初に見つかった1件で止める
    /// (Shirates の findImageCore)。1位が閾値を超えたら1位の画像を DefaultClassifier に掛け、
    /// 短いラベルが一致し、かつ `classificationConfirmed` が通れば採る(分類器が無い・学べないときは
    /// この救済を飛ばす)
    /// 1回の走査。Vision の呼び出しの控え(VisionUsageLedger)は走査につき1回だけ書く
    /// (特徴量を候補の数だけ作るので、1件ずつ書くと書き込みが照合より重くなる)
    private func scanImage(templates: [URL], label: String, single: Bool, threshold: Double?,
                           tolerance: Double, snapshot: SnapshotResponse, carried: FindImage.Match?,
                           phase: inout PhaseAccumulator) async throws -> ImageScan {
        // Vision の一時的な異常は待って走査ごとやり直す(撮り直しも含む = デバイスへの操作は撃たない)。
        // 絵が追いつかないまま待ちが尽きたら、古い絵の確認を外して最新の絵で照合する(FindImage.staleRetryDelays)
        var judgeStale = true
        // 異常を検知した最初の1回だけ補助プロセスに頼む(平常時はここから先 helper に一切触れない)
        let helper = VisionHelperClient.fromEnvironment().map { FindImage.PrintSource.helper($0) }
        while true {
        do {
        return try await FindImage.retryingTransientAnomalies(
            delays: { $0.isStaleScreenshot ? FindImage.staleRetryDelays : FindImage.anomalyRetryDelays },
            sleep: { seconds in
                let token = DeadlineExclusion.begin(cap: .seconds(seconds))
                defer { DeadlineExclusion.end(token) }
                try await Task.sleep(for: .seconds(seconds))
            },
            onRetry: { _, error in
                if case .blankScreenshot = error {
                    noteCodesThisStep.insert(.blankScreenshotRetaken)
                } else if case .staleScreenshot = error {
                    noteCodesThisStep.insert(.staleScreenshot)
                } else {
                    noteCodesThisStep.insert(.visionAnomalyRetried)
                }
            },
            rescueSource: helper,
            onRescue: { outcome in
                noteCodesThisStep.insert(outcome == .rescued ? .visionHelperRescued : .visionHelperUnavailable)
            }) { printSource in
            try await VisionUsageLedger.batched {
                try await scanImageOnce(templates: templates, label: label, single: single, threshold: threshold,
                                        tolerance: tolerance, snapshot: snapshot, carried: carried,
                                        judgeStale: judgeStale, printSource: printSource, phase: &phase)
            }
        }
        } catch let error as FindImage.PersistentAnomaly where error.last.isStaleScreenshot && judgeStale {
            judgeStale = false
        }
        }
    }

    private func scanImageOnce(templates: [URL], label: String, single: Bool, threshold: Double?,
                               tolerance: Double, snapshot: SnapshotResponse, carried: FindImage.Match?,
                               judgeStale: Bool, printSource: FindImage.PrintSource,
                               phase: inout PhaseAccumulator) async throws -> ImageScan {
        let clock = ContinuousClock()
        // 撮り分けの照会(フェーズに1回)は probeSystemAlert が自分で計時するので、撮影の計時の外で決める
        let wholeScreen = await judgmentUsesWholeScreen(keyboardShown: KeyboardWait.isShown(snapshot),
                                                        alwaysWholeScreen: false, phase: &phase)
        let shotStart = clock.now
        let png = try await judgmentCapture(wholeScreen: wholeScreen).data
        phase.snapshotMs += DurationConversion.milliseconds(clock.now - shotStart)
        guard let source = CGImageSourceCreateWithData(png as CFData, nil),
              let screenshot = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
            return ImageScan(found: [], nearest: carried, classified: false, screenshotUnreadable: true)
        }
        // existImage が落ちたときの証跡(StepOutcome.evidenceImage。通ったステップは持ち帰らない)
        classifierScreenshotThisStep = png
        // アプリの領域が一色の絵(撮れていない・何も描かれていない)では照合しない = 待って撮り直す(FindImage.MatchError.blankScreenshot)
        if BlankFrameDetector.isUnjudgeable(pngData: png) {
            throw FindImage.MatchError.blankScreenshot
        }
        // 絵が木に追いついていなければ照合しない(可視性検証と同じ判定・同じ控えを共有する)。控えが無ければ判定しない
        // = 前に検証が1度も走っていない場面(起動 → 遷移 → すぐ照合)は拾えない
        let treeSource = StaleFrameDetector.TreeSource(ofMainDriver: snapshot)
        let frame = StaleFrameDetector.judge(png: png, elements: snapshot.elements, treeSource: treeSource,
                                             previous: lastGuardFrameRecord)
        if judgeStale, frame.isStale || StaleFrameDetector.isKnownStale(png: png, knownStaleImageHash: knownStaleGuardImageHash) {
            knownStaleGuardImageHash = frame.record.imageHash
            trace(.staleFrame, facts: ["at": "find-image", "baseline": lastGuardFrameSource].merging(
                StaleFrameDetector.treeDiffFacts(before: lastGuardFrameElements[treeSource] ?? [], after: snapshot.elements)) { a, _ in a })
            throw FindImage.MatchError.staleScreenshot
        }
        storeGuardFrame(frame.record, elements: snapshot.elements, treeSource: treeSource, label: "find-image")
        knownStaleGuardImageHash = nil
        let matchStart = clock.now
        defer { phase.actionMs += DurationConversion.milliseconds(clock.now - matchStart) }
        var nearest = carried
        var compared = 0
        func named(_ matches: [FindImage.Match], classified: Bool, among ranked: [FindImage.Match] = []) -> ImageScan {
            guard !matches.isEmpty else {
                return ImageScan(found: [], nearest: nearest, classified: false, compared: compared)
            }
            let naming = SelectorNaming(snapshot)
            var scan = ImageScan(found: matches.map { match in
                var match = match
                match.selector = naming.selector(for: match.element, in: snapshot)
                return match
            }, nearest: nearest, classified: classified, compared: compared)
            if let best = ranked.first {
                scan.tiedAtBest = ranked.filter { $0.distance == best.distance }.count
                scan.nextDistance = ranked.dropFirst().first?.distance
            }
            return scan
        }
        var perTemplate: [[FindImage.Match]] = []
        let prints = FindImage.CandidatePrints(source: printSource)
        for template in templates {
            let matches = try await FindImage.match(template: template, elements: snapshot.elements,
                                                    screen: snapshot.screen, screenshot: screenshot,
                                                    tolerance: tolerance, prints: prints)
            compared += matches.count
            if let first = matches.first, first.distance < (nearest?.distance ?? .infinity) { nearest = first }
            guard single else {
                perTemplate.append(matches)
                continue
            }
            guard let primary = matches.first else { continue }
            let limit = threshold ?? FindImage.defaultThreshold
            if primary.distance <= limit {
                return named([primary], classified: false, among: matches)
            }
            if let classifier = await loadedVisionClassifier(DefaultClassifier.name),
               let crop = VisionClassifier.crop(image: screenshot, frame: primary.visibleFrame, screen: snapshot.screen),
               let classification = try? classifier.classify(crop),
               VisionClassifier.shortLabel(classification.label) == VisionClassifier.shortLabel(label),
               try await Self.classificationConfirmed(classification, crop: crop, templates: templates, threshold: limit) {
                return named([primary], classified: true)
            }
        }
        if !single {
            return named(FindImage.mergeAcrossTemplates(perTemplate, threshold: threshold), classified: false)
        }
        return ImageScan(found: [], nearest: nearest, classified: false, compared: compared)
    }

    /// Shirates の VisionElement.classifyFull と同じ確かめ方: 分類器の1位だけでは採らない
    /// (分類器は見本のどれかのラベルを必ず答えるので、ラベルが少ないと無関係な画像にも
    /// 探しているラベルを返す)。採るのは ①確信度が閾値以下(Shirates の shard 1 の枝をそのまま移した)
    /// か ②そのラベルの見本のどれかとの特徴量の距離が閾値以下 のときだけ
    static func classificationConfirmed(_ classification: VisionClassifier.Classification, crop: CGImage,
                                        templates: [URL], threshold: Double) async throws -> Bool {
        if classification.confidence <= threshold { return true }
        let observation = try await FindImage.featurePrint(crop)
        for template in templates {
            guard let image = FindImage.loadImage(template) else { continue }
            let print = try await FindImage.templatePrint(template, image: image)
            if try print.distance(to: observation) <= threshold { return true }
        }
        return false
    }

    /// existImage の失敗文言。距離と閾値を必ず出す(照合をやり直さずに閾値を決め直せるように)。
    /// **距離は撮り直し・スクロールの全周回の最小**で、添えるスクリーンショットは最後の1枚(別の周回のことがある)
    static func existImageFailure(label: String, scan: ImageScan, threshold: Double?, attached: Bool,
                                  variantHint: String? = nil) -> String {
        "image \"\(label)\" does not exist: \(findImageNote(scan, single: true, threshold: threshold))"
            + (templateNote(scan, single: true).map { " (\($0))" } ?? "")
            + (variantHint.map { "; \($0)" } ?? "")
            + (attached ? "; the screenshot it judged is attached to the report" : "")
    }

    /// 照合に使った(見つからなければ最も近かった)テンプレート画像のファイル名。実行ログと結果の注記に残す
    static func templateNote(_ scan: ImageScan, single: Bool) -> String? {
        if single {
            if let match = scan.found.first { return "template \(match.template.lastPathComponent)" }
            return scan.nearest.map { "nearest template \($0.template.lastPathComponent)" }
        }
        var names: [String] = []
        for match in scan.found where !names.contains(match.template.lastPathComponent) {
            names.append(match.template.lastPathComponent)
        }
        return names.isEmpty ? nil : "templates \(names.joined(separator: ", "))"
    }

    /// 記録の括弧書き(見つけた距離・見つからなかった理由)。数字は照合をやり直さずに閾値を
    /// 決め直せるようにするため必ず出す
    static func findImageNote(_ scan: ImageScan, single: Bool, threshold: Double?) -> String {
        // 0.001 未満を %.3f で出すと「0.000 > threshold 0.000」になり比べられない
        func format(_ value: Double) -> String {
            value != 0 && abs(value) < 0.001 ? String(format: "%.1e", value) : String(format: "%.3f", value)
        }
        let limit = threshold.map { " threshold \(format($0))" } ?? ""
        if single {
            if let match = scan.found.first {
                if scan.classified {
                    return "found by \(DefaultClassifier.name) (distance \(format(match.distance)) >\(limit))"
                }
                let tied = scan.tiedAtBest > 1 ? ", \(scan.tiedAtBest) candidates at that distance" : ""
                let next = scan.nextDistance.map { ", next \(format($0))" } ?? ""
                // 切り出した枠(見えている部分)。添えた照合の絵からこの候補の切り出しを再現する材料(OI-198)
                let v = match.visibleFrame
                let at = String(format: ", cropped at %.0f,%.0f %.0fx%.0f", v.x, v.y, v.width, v.height)
                return "found (distance \(format(match.distance))\(tied)\(next)\(at))"
            }
            if scan.nearest == nil, scan.screenshotUnreadable { return "not found (the screenshot could not be read)" }
            guard let nearest = scan.nearest else { return "not found (no element of a similar aspect ratio)" }
            return "not found (nearest distance \(format(nearest.distance)) >\(limit))"
        }
        if scan.found.isEmpty {
            if scan.nearest == nil, scan.screenshotUnreadable { return "0 found (the screenshot could not be read)" }
            guard let nearest = scan.nearest else { return "0 found (no element of a similar aspect ratio)" }
            return "0 found (nearest distance \(format(nearest.distance)),\(limit))"
        }
        return "\(scan.found.count) found (distance \(scan.found.map { format($0.distance) }.joined(separator: ", ")))"
    }
}
