// `visibility:`(.visible / .any / .hidden)で同じセレクタの一致のうちどれを採るか(StepExecutor+VisibilitySelection.swift)。
// 判定の答えは SequenceVisibilityDelegate が呼ばれた順に返す(一致の木の順 × 観測の順)

import XCTest
@testable import FTCore

final class VisibilitySelectionTests: XCTestCase {
    /// FM の答え(偽の delegate)を使うテスト。macOS 26 では FM の段を撃たない(`FMVisionSupport.isSupported` が偽 = OCR だけの判定へ落ちる)ので飛ばす
    private static let needsFMVision: Set<String> = [
        "testSelectVisibleTakesTheLaterDrawnMatchWhenTheFirstStaysUndrawn", "testSelectVisibleKeepsTheFirstMatchWhenItIsDrawnOnTheRetake",
        "testSelectVisibleReturnsEmptyWhenNoMatchIsDrawn", "testSelectHiddenTakesTheUndrawnMatchConfirmedTwice",
        "testSelectHiddenDoesNotTakeAMatchThatIsDrawnOnTheRetake", "testSelectHiddenDoesNotTakeAMatchThatMovedToAnotherPositionOnTheRetake",
        "testExistHiddenSaysTheUndrawnReadWasNotConfirmed", "testExistHiddenPassesWhileTheLaunchGateIsOpenAndLeavesItOpen",
        "testExistHiddenDoesNotPassOnAMisreading", "testExistHiddenPassesOnAnUndrawnMatch", "testExistHiddenFailsWhenEveryMatchIsDrawn",
    ]

    override func setUpWithError() throws {
        try super.setUpWithError()
        let name = String(describing: name.split(separator: " ").last ?? "").replacingOccurrences(of: "]", with: "")
        if Self.needsFMVision.contains(name), !FMVisionSupport.isSupported { throw XCTSkip(FMVisionSupport.requirement) }
    }

    private func label(_ ref: Int, y: Double, type: String = "staticText") -> ElementInfo {
        ElementInfo(ref: ref, type: type, identifier: nil, label: "Price", value: nil, placeholder: nil, enabled: true,
                    frame: FTRect(x: 16, y: y, width: 200, height: 24), depth: 0)
    }

    private func run(_ step: FlowStep, verdicts: [Bool], elements: [ElementInfo]? = nil,
                     guardEnabled: Bool = true) async -> (StepOutcome, SequenceVisibilityDelegate) {
        let elements = elements ?? [label(1, y: 120), label(2, y: 300)]
        // 撮るたびに別の絵(同じ絵は VisibilityVerdictMemo が同じ判定を返す)
        let driver = FakeAppDriver(name: "primary", log: CallLog(), snapshotElements: [elements],
                                   screenshots: (1...40).map { Data([UInt8($0)]) })
        let delegate = SequenceVisibilityDelegate(verdicts, hiddenState: "notRendered")
        let executor = StepExecutor(driver: driver, delegate: delegate, occlusionOCRMode: .off,
                                    occlusionGuardEnabled: guardEnabled, isAndroid: false, tunables: RunTunables())
        return (await executor.execute(step), delegate)
    }

    private func select(_ visibility: Visibility) -> FlowStep {
        FlowStep(action: "select", locator: FlowLocator(label: "Price"), timeout: 0, visibility: visibility)
    }

    private func exist(_ visibility: Visibility, timeout: Double = 0) -> FlowStep {
        FlowStep(assert: "exists", locator: FlowLocator(label: "Price"), timeout: timeout, visibility: visibility)
    }

    // MARK: - .visible

    /// 先頭の一致が撮り直しても描かれていない → 後ろの描かれている一致を掴む(注記で言う)
    func testSelectVisibleTakesTheLaterDrawnMatchWhenTheFirstStaysUndrawn() async {
        let (outcome, delegate) = await run(select(.visible), verdicts: [false, false, true])
        guard case .passed = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertEqual(outcome.resolvedElement?.ref, 2)
        XCTAssertTrue(outcome.notes.contains(.visibleOtherMatchSelected))
        XCTAssertEqual(delegate.calls, 3)
    }

    /// 揺れ: 1回目だけ描かれていなかった先頭は、撮り直しで描かれていれば先頭のまま(後ろへ移らない)
    func testSelectVisibleKeepsTheFirstMatchWhenItIsDrawnOnTheRetake() async {
        let (outcome, _) = await run(select(.visible), verdicts: [false, true, true])
        XCTAssertEqual(outcome.resolvedElement?.ref, 1)
        XCTAssertFalse(outcome.notes.contains(.visibleOtherMatchSelected))
    }

    /// どの一致も描かれていなければ今までどおり空の要素
    func testSelectVisibleReturnsEmptyWhenNoMatchIsDrawn() async {
        let (outcome, _) = await run(select(.visible), verdicts: [false])
        XCTAssertNil(outcome.resolvedElement)
        XCTAssertEqual(outcome.driverFallback, "not visible: returned an empty element")
    }

    /// `.any` は検証しない(木の順の先頭)
    func testSelectAnyTakesTheFirstMatchWithoutChecking() async {
        let (outcome, delegate) = await run(select(.any), verdicts: [false])
        XCTAssertEqual(outcome.resolvedElement?.ref, 1)
        XCTAssertEqual(delegate.calls, 0)
    }

    // MARK: - .hidden

    /// 描かれていない一致を、撮り直しでも描かれていないと確かめてから掴む
    func testSelectHiddenTakesTheUndrawnMatchConfirmedTwice() async {
        let (outcome, _) = await run(select(.hidden), verdicts: [true, false, true, false])
        guard case .passed = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertEqual(outcome.resolvedElement?.ref, 2)
    }

    /// 揺れ: 撮り直しで描かれていた一致は採らない(空の要素)
    func testSelectHiddenDoesNotTakeAMatchThatIsDrawnOnTheRetake() async {
        let (outcome, _) = await run(select(.hidden), verdicts: [true, false, true, true])
        XCTAssertNil(outcome.resolvedElement)
        XCTAssertEqual(outcome.driverFallback, "a match read as undrawn was not read as undrawn again on a retaken screen"
                       + " (visibility: .hidden): returned an empty element")
    }

    /// 撮り直しで「描かれていない」が別の一致へ移った(同じラベルのカードが動く途中)組は採らない
    func testSelectHiddenDoesNotTakeAMatchThatMovedToAnotherPositionOnTheRetake() async {
        let (outcome, delegate) = await run(select(.hidden), verdicts: [false, true, false])
        XCTAssertNil(outcome.resolvedElement)
        XCTAssertEqual(delegate.calls, 3)
    }

    /// 空の要素の理由に、一致の内訳を言う(MCP では照合が既定で無効 = 全部「確かめられない」)
    func testSelectHiddenSaysWhyItReturnedEmpty() async {
        let (outcome, _) = await run(select(.hidden), verdicts: [true], guardEnabled: false)
        XCTAssertNil(outcome.resolvedElement)
        XCTAssertEqual(outcome.driverFallback, "no match was read as undrawn (visibility: .hidden; 2 match(es): 0 drawn,"
                       + " 2 could not be checked): returned an empty element")
    }

    func testSelectHiddenRefusesScroll() async {
        var step = select(.hidden)
        step.direction = "down"
        let (outcome, _) = await run(step, verdicts: [false])
        guard case .failed(let message) = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertTrue(message.contains("does not take scroll:"), message)
    }

    /// 撮り直しで確かめられなかったときは、全部描かれていたとは言わない
    func testExistHiddenSaysTheUndrawnReadWasNotConfirmed() async {
        let (outcome, _) = await run(exist(.hidden), verdicts: [false, true], elements: [label(1, y: 120)])
        guard case .failed(let message) = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertTrue(message.contains("was not read as undrawn again on a retaken screen"), message)
    }

    // MARK: - 赤のうち「描かれていない」と数えるもの

    private func red(stage: VisibilityStage, state: String?, screenUndrawn: Bool = false,
                     inkWithoutReading: Bool = false, ocrReadText: Bool = false) -> VisibilityEvalFacts {
        VisibilityEvalFacts(positive: false, redStage: stage, redState: state, screenUndrawn: screenUndrawn,
                            inkWithoutReading: inkWithoutReading, ocrReadText: ocrReadText)
    }

    func testOnlyRedsThatSayNothingIsDrawnCountAsNotDrawn() {
        XCTAssertEqual(VisibilityVerdict.ofRed(red(stage: .offscreen, state: nil)), .notDrawn)
        XCTAssertEqual(VisibilityVerdict.ofRed(red(stage: .fmRed, state: "notRendered")), .notDrawn)
        // 読み違い・一部だけ読めた(一部は描かれている)・行の OCR の赤(状態を持たない)は数えない
        for state in ["textMismatch", "covered", "mostlyHidden"] {
            XCTAssertEqual(VisibilityVerdict.ofRed(red(stage: .fmRed, state: state)), .undetermined, state)
        }
        XCTAssertEqual(VisibilityVerdict.ofRed(red(stage: .rowByOCR, state: nil)), .undetermined)
    }

    /// 反対の事実(画面全体が描かれていない・空の転写なのにインク・OCR が文字を読んだ)があれば数えない
    func testContraryFactsMakeAnUndrawnReadUndetermined() {
        XCTAssertEqual(VisibilityVerdict.ofRed(red(stage: .fmRed, state: "notRendered", screenUndrawn: true)), .undetermined)
        XCTAssertEqual(VisibilityVerdict.ofRed(red(stage: .fmRed, state: "notRendered", inkWithoutReading: true)), .undetermined)
        XCTAssertEqual(VisibilityVerdict.ofRed(red(stage: .fmRed, state: "notRendered", ocrReadText: true)), .undetermined)
    }

    /// 起動直後の門が開いていても、描かれていない文字は `.hidden` で通る(門は使わずに残す)
    func testExistHiddenPassesWhileTheLaunchGateIsOpenAndLeavesItOpen() async {
        let driver = FakeAppDriver(name: "primary", log: CallLog(), snapshotElements: [[label(1, y: 120)]],
                                   screenshots: (1...40).map { Data([UInt8($0)]) })
        let executor = StepExecutor(driver: driver, delegate: NotRenderedVisibilityDelegate(), occlusionOCRMode: .off,
                                    occlusionGuardEnabled: true, isAndroid: false, tunables: RunTunables())
        executor.firstFrameGatePending = true
        let outcome = await executor.execute(exist(.hidden))
        guard case .passed = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertTrue(executor.firstFrameGatePending, "続く通常の exist の起動直後の猶予を使い切った")
    }

    /// 読み違いの赤で `.hidden` を緑にしない
    func testExistHiddenDoesNotPassOnAMisreading() async {
        let driver = FakeAppDriver(name: "primary", log: CallLog(), snapshotElements: [[label(1, y: 120)]],
                                   screenshots: (1...40).map { Data([UInt8($0)]) })
        let delegate = MisreadingVisibilityDelegate()
        let executor = StepExecutor(driver: driver, delegate: delegate, occlusionOCRMode: .off,
                                    occlusionGuardEnabled: true, isAndroid: false, tunables: RunTunables())
        let outcome = await executor.execute(exist(.hidden))
        guard case .failed(let message) = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertTrue(message.hasPrefix("cannot tell whether"), message)
    }

    func testExistHiddenPassesOnAnUndrawnMatch() async {
        let (outcome, _) = await run(exist(.hidden), verdicts: [false], elements: [label(1, y: 120)])
        guard case .passed = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertEqual(outcome.resolvedElement?.ref, 1)
    }

    func testExistHiddenFailsWhenEveryMatchIsDrawn() async {
        let (outcome, _) = await run(exist(.hidden), verdicts: [true])
        guard case .failed(let message) = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertTrue(message.contains("is drawn on the screen"), message)
    }

    /// 判定できない一致(照合が無効)しか無ければ赤(緑にすると誤った緑)
    func testExistHiddenFailsWhenTheCheckIsOff() async {
        let (outcome, delegate) = await run(exist(.hidden), verdicts: [false], guardEnabled: false)
        guard case .failed(let message) = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertTrue(message.hasPrefix("cannot tell whether"), message)
        XCTAssertEqual(delegate.calls, 0)
    }

    /// 型で検証を省く一致(ボタン)は判定できない側 = 描かれていない扱いにしない
    func testExistHiddenDoesNotPassOnAnUncheckedType() async {
        let (outcome, _) = await run(exist(.hidden), verdicts: [false], elements: [label(1, y: 120, type: "button")])
        guard case .failed(let message) = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertTrue(message.hasPrefix("cannot tell whether"), message)
    }

    func testExistHiddenFailsAsNotFoundWithoutAMatch() async {
        let (outcome, _) = await run(exist(.hidden), verdicts: [false], elements: [])
        guard case .failed(let message) = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertTrue(message.hasPrefix("element not found"), message)
        XCTAssertEqual(outcome.failureKind, .notFound)
    }

    // MARK: - 写像とコード生成

    func testFlowStepMapsVisibilityToGuardAndHidden() {
        XCTAssertEqual(FlowStep(assert: "exists", visibility: .any).occlusionGuard, false)
        XCTAssertEqual(FlowStep(assert: "exists", visibility: .visible).occlusionGuard, true)
        let hidden = FlowStep(assert: "exists", visibility: .hidden)
        XCTAssertEqual(hidden.occlusionGuard, true)
        XCTAssertEqual(hidden.visibility, .hidden)
        XCTAssertNil(FlowStep(assert: "exists").visibility)
    }

    func testCodeGenWritesOnlyNonDefaultVisibility() {
        let locator = FlowLocator(label: "Price")
        XCTAssertEqual(ScenarioCodeGen.command(for: FlowStep(assert: "exists", locator: locator, visibility: .visible)), "exist(\"Price\")")
        XCTAssertEqual(ScenarioCodeGen.command(for: FlowStep(assert: "exists", locator: locator, visibility: .any)),
                       "exist(\"Price\", visibility: .any)")
        XCTAssertEqual(ScenarioCodeGen.command(for: FlowStep(action: "select", locator: locator, visibility: .hidden)),
                       "select(\"Price\", visibility: .hidden)")
        // visibility: は waitSeconds: より前(DSL の引数の順。逆だとコンパイルが通らない)
        XCTAssertEqual(ScenarioCodeGen.command(for: FlowStep(assert: "exists", locator: locator, expected: nil, timeout: 3, visibility: .any)),
                       "exist(\"Price\", visibility: .any, waitSeconds: 3)")
        XCTAssertEqual(ScenarioCodeGen.command(for: FlowStep(assert: "textEquals", locator: locator, expected: "1", timeout: 3, visibility: .any)),
                       "select(\"Price\", visibility: .any, waitSeconds: 3).textIs(\"1\", visibility: .any, waitSeconds: 3)")
    }
}

/// FM が常に「別の文字が描かれている」(textMismatch)と答える
private final class MisreadingVisibilityDelegate: ReplayDelegate {
    func verifyScreen(expected: String, screenshotPNG: Data) async -> (pass: Bool, reason: String)? { nil }
    func verifyElementVisible(expectedText: String, frame: FTRect, screen: FTRect,
                              screenshotPNG: Data) async -> (visible: Bool, state: String, reason: String, observedText: String)? {
        (false, "textMismatch", "test", "Prize")
    }
}

/// FM が常に「読める文字が無い」(notRendered)と答える
private final class NotRenderedVisibilityDelegate: ReplayDelegate {
    func verifyScreen(expected: String, screenshotPNG: Data) async -> (pass: Bool, reason: String)? { nil }
    func verifyElementVisible(expectedText: String, frame: FTRect, screen: FTRect,
                              screenshotPNG: Data) async -> (visible: Bool, state: String, reason: String, observedText: String)? {
        (false, "notRendered", "test", "")
    }
}
