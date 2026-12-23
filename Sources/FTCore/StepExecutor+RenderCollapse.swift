// StepExecutor+RenderCollapse.swift
// 描画崩壊(`RenderCollapse` の doc)の確かめ。**テキストの可視性検証が画素で文字を確かめなかった検証**が緑になったら義務を貯め、
// 区切り(アプリのプロセスが入れ替わる直前・afterEach の前・シナリオの終わり = FTRuntime.renderCollapseCheckpoint)で1回だけ撮る。
// 区切りで足りる根拠: 崩壊したプロセスは起動し直すまで戻らなかった(崩壊したプロセスを触らずに撮り続けた観察)。
// 検証のたびに撮らない理由: 撮影は Simulator で 1 回 100〜115ms(実測)で、E2E の iOS の 1 本あたり平均 6.6 回の検証に掛かる。
// 文字の検証が画素で文字を確かめた時点で義務を下ろす(そのときは描けていた)。Simulator の iOS だけ(ユーザー決定)

import Foundation

extension StepExecutor {

    /// 義務を貯めて区切りで確かめるか(赤にする・公表するのどちらかが有効)
    private var tracksRenderCollapse: Bool { renderCollapseCheckEnabled || screenStatePublisher != nil }

    /// 判定を公表へ反映する。`finding` が nil(異常なし)なら `clearsWhenHealthy` のときだけ公表を消す。
    /// 状態を持たない所見(全画面の一色 = 凍結の担当)は触らない。返り値は立てた注記
    @discardableResult
    func reflectScreenState(_ finding: RenderCollapse.Finding?, clearsWhenHealthy: Bool) -> StepNote? {
        guard let publisher = screenStatePublisher else { return nil }
        guard let finding else {
            if clearsWhenHealthy { publisher(nil) }
            return nil
        }
        guard let state = RenderCollapse.screenState(of: finding), screenReportedOff?() != true else { return nil }
        publisher(state)
        screenStateConfirmedDrawn = false
        let note: StepNote = state == .blank ? .screenBlank : .screenTextless
        noteCodesThisStep.insert(note)
        return note
    }

    /// テキストの可視性検証の赤が確定したときに、最後の `notRendered` の絵を1回判定して公表する。撮影は足さない。
    /// poll の途中で呼ばない(遷移の途中の1枚を白紙と呼ばない・1周ごとに失敗文の判定と二重になる)
    /// 止まった所は足跡 `screen-state-publish` に残す(白紙の赤に `screen-blank` が立たなかった回を、口が無い・絵が無い・
    /// 判定が言わない のどれかに分ける。控えの絵と木を判定に通すと「アプリの領域が一色」を返した回で立たなかった)
    func publishScreenStateAfterNotRendered() {
        defer { lastNotRenderedFrame = nil }
        guard screenStatePublisher != nil else { return trace(.screenStatePublish, ["publisher": "none"]) }
        guard let frame = lastNotRenderedFrame else {
            return trace(.screenStatePublish, ["publisher": "wired", "frame": "none"])
        }
        let systemBars = systemBarsDrawn(in: frame.screenshot)
        let finding = RenderCollapse.judge(pngData: frame.screenshot, elements: frame.elements, screen: frame.screen,
                                           keyboard: guardKeyboardFrame, inkThreshold: occlusionInkThreshold,
                                           minimumTextElements: RenderCollapse.minimumTextElements,
                                           systemBarsDrawn: systemBars)
        trace(.screenStatePublish, ["publisher": "wired", "frame": "kept",
                                    "systemBars": systemBars.map { $0 ? "drawn" : "not-drawn" } ?? "unknown",
                                    "finding": finding.map(Self.traceValue) ?? "none",
                                    "keyboard": guardKeyboardFrame.map(Self.traceFrame) ?? "none"])
        reflectScreenState(finding, clearsWhenHealthy: false)
    }

    /// 判定用の絵にステータスバーが写る撮り方だったか。直近の `judgmentCapture` の絵と同じ絵のときだけ答える(違えば nil = 分からない)
    func systemBarsDrawn(in png: Data) -> Bool? {
        guard let last = lastJudgmentCapture, last.data == png else { return nil }
        return last.systemBarsDrawn
    }

    static func traceValue(_ finding: RenderCollapse.Finding) -> String {
        switch finding {
        case .blankAppArea(let n): return "blank-app-area(\(n))"
        case .wholeScreenBlank(let n): return "whole-screen-blank(\(n))"
        case .noTextDrawn(let n): return "no-text-drawn(\(n))"
        }
    }

    static func traceFrame(_ r: FTRect) -> String {
        "\(Int(saturating: r.x.rounded())),\(Int(saturating: r.y.rounded())) \(Int(saturating: r.width.rounded()))x\(Int(saturating: r.height.rounded()))"
    }

    /// 検証が緑になったら、画素で文字を確かめたかで義務を貯める・下ろす(execute の assert の枝が呼ぶ)
    func noteAssertionForRenderCollapse(_ assert: String, step: FlowStep, status: StepResult.Status) {
        guard tracksRenderCollapse, status.isSuccess else { return }
        if pixelsShowedTextThisStep {
            assertionsWithoutPixelProof.removeAll()
            drawingConfirmedThisScenario = true
            // 描けていると分かったので前の公表を消す。義務が無いと区切りの確かめは走らない = ここで消さないと印が鮮度切れまで残る
            if !screenStateConfirmedDrawn {
                screenStateConfirmedDrawn = true
                screenStatePublisher?(nil)
            }
            return
        }
        assertionsWithoutPixelProof.append(step.locator == nil ? assert : "\(assert) \(step.locatorSummary)")
    }

    /// **木から読んだだけの検証**(`select` と、掴んだ値で済ませた `textIs` 等)も、画素で文字を確かめていなければ義務に数える。
    /// `afterExecution`: executor を通った直後(`pixelsShowedTextThisStep` がそのステップのもの)なら true。
    /// 掴んだ値で済ませた回は executor を通らず、前のステップの値が残っているので false(画素は見ていない)
    public func noteTreeReadCheck(_ check: String, step: FlowStep, status: StepResult.Status, afterExecution: Bool) {
        if afterExecution {
            noteAssertionForRenderCollapse(check, step: step, status: status)
            return
        }
        guard tracksRenderCollapse, status.isSuccess else { return }
        assertionsWithoutPixelProof.append(step.locator == nil ? check : "\(check) \(step.locatorSummary)")
    }

    /// 区切りで1回撮って描画崩壊を確かめる。崩壊していれば失敗文、それ以外(義務が無い・崩壊していない・撮れない)は nil。
    /// 当たったら `renderCollapseRetakeSeconds` 待って撮り直し、同じときだけ言う(遷移の途中の一瞬を崩壊と呼ばない)。
    /// 撮れない・読めないは nil(判定できないことを崩壊と呼ばない)。呼ぶと義務は下ろす
    public func renderCollapseVerdict() async -> String? {
        renderCollapseNotes = []
        renderCollapseWarning = nil
        guard tracksRenderCollapse, !assertionsWithoutPixelProof.isEmpty else { return nil }
        let pending = assertionsWithoutPixelProof
        assertionsWithoutPixelProof.removeAll()
        guard await confirmedRenderCollapse() != nil else { return nil }
        try? await Task.sleep(nanoseconds: UInt64(Self.renderCollapseRetakeSeconds * 1_000_000_000))
        guard let finding = await confirmedRenderCollapse() else { return nil }
        renderCollapseNotes = reflectScreenState(finding, clearsWhenHealthy: true).map { [$0] } ?? []
        let message = Self.renderCollapseMessage(finding, unverified: pending,
                                                 confirmedBefore: drawingConfirmedThisScenario)
        guard renderCollapseCheckEnabled else {
            renderCollapseWarning = renderCollapseNotes.isEmpty ? nil : message
            return nil
        }
        return message
    }

    /// 1組読んで崩壊なら所見。崩壊していないと言えた回は公表を消し、判定できない回は公表に触らない
    private func confirmedRenderCollapse() async -> RenderCollapse.Finding? {
        switch await observeRenderCollapse() {
        case .collapsed(let finding): return finding
        case .drawn: reflectScreenState(nil, clearsWhenHealthy: true)
        case .unjudged: break
        }
        return nil
    }

    enum RenderObservation {
        case collapsed(RenderCollapse.Finding)
        case drawn
        /// 撮れない・読めない・絵を木の向きに合わせられない・回した後の配置が前の向きのまま・確かめる文字の要素が無い
        case unjudged
    }

    /// 撮影と木を1組読んで判定する
    func observeRenderCollapse() async -> RenderObservation {
        // 陽性対照の注入(`RenderCollapse.injectionKey`)。崩壊は意図して起こせないので、観測の答えだけを差し替える
        if renderCollapseInjected { return .collapsed(.noTextDrawn(textElements: 0)) }
        guard let tree = try? await driver.snapshot(bypassingCache: true),
              let raw = try? await driver.screenshot() else { return .unjudged }
        // 画面は回ったのに要素の枠が回す前のまま = 枠が絵の別の場所を指す
        if let rotation = rotationBaseline,
           OrientationCheck.layoutNotRedone(rotation.orientation, before: rotation.before, after: tree) { return .unjudged }
        // XCUITest の横向きの絵は画素が縦のまま向きだけを持つ
        let shot = ImageDownscale.displayOrientedPNG(png: raw) ?? raw
        let finding = RenderCollapse.judge(pngData: shot, elements: tree.elements, screen: tree.screen,
                                           keyboard: tree.keyboardFrame, inkThreshold: occlusionInkThreshold,
                                           minimumTextElements: RenderCollapse.minimumTextElements,
                                           systemBarsDrawn: !primaryCaptureOmitsSystemUI)
        if let finding { return .collapsed(finding) }
        // 材料が無くて言えなかった回を「描けている」にしない(公表済みの白紙を消さない)
        guard RenderCollapse.material(pngData: shot, elements: tree.elements, screen: tree.screen,
                                      keyboard: tree.keyboardFrame) != nil,
              RegionInk.decode(shot) != nil else { return .unjudged }
        return .drawn
    }

    /// 失敗文(事実だけ。原因は書かない = ツールには測れない)
    static func renderCollapseMessage(_ finding: RenderCollapse.Finding, unverified: [String],
                                      confirmedBefore: Bool) -> String {
        let seen: String
        switch finding {
        case .blankAppArea(let count):
            seen = "the app's area of the screenshot is a single colour, although the tree reports \(count) text"
                + " element(s) there"
        case .wholeScreenBlank(let count):
            seen = "the whole screenshot is a single colour, status bar included (the screen itself was not captured"
                + " or the display stopped), although the tree reports \(count) text element(s)"
        case .noTextDrawn(let count):
            seen = "none of the \(count) text element(s) the tree reports is drawn in the screenshot (shapes may be drawn,"
                + " text is not)"
        }
        let names = unverified.prefix(3).joined(separator: ", ") + (unverified.count > 3 ? ", …" : "")
        return "the screen is not rendered: \(seen), on two screenshots \(FTSeconds.format(renderCollapseRetakeSeconds))s"
            + " apart. \(unverified.count) check(s) since \(confirmedBefore ? "the last confirmed drawing" : "the start of the scenario") passed without looking at the"
            + " screen (\(names)), so their results cannot be trusted"
    }

    /// 撮り直すまでの待ち(秒)。**根拠**: 画面の遷移のアニメーションは UIKit 約 0.35 秒・Compose の既定 300ms で、
    /// 起動画面から最初の描画もその桁。その約 3 倍。**尽きたときの発話**: 撮り直しても同じなら崩壊として赤にする
    static let renderCollapseRetakeSeconds: Double = 1.0
}
