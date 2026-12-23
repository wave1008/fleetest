import XCTest
@testable import FTCore

/// DR-283: 失敗文の1行目は事実だけ、対処は改行して次の行から。重複する節(20字以上)を同じ文に2度書かない。
final class FailureTextLayoutTests: XCTestCase {
    private func step() -> FlowStep {
        FlowStep(action: "scrollTo", locator: FlowLocator(id: "missing"), direction: "up", maxSwipes: 8)
    }

    /// 本番の組み立て関数が作る代表的な失敗文(手書きの文字列を置かない)
    private func corpus() -> [String] {
        func result(_ configure: (inout ScrollSearchResult) -> Void) -> ScrollSearchResult {
            var r = ScrollSearchResult(found: false, fallback: nil, viaXCUITest: false, hintJumps: 0, swipes: 3)
            configure(&r)
            return r
        }
        let keyboard = FTRect(x: 0, y: 509, width: 390, height: 335)
        let snapshot = SnapshotResponse(
            sessionBundleID: "app", screen: FTRect(x: 0, y: 0, width: 402, height: 874),
            elements: [ElementInfo(ref: 1, type: "button", identifier: "x", label: nil, value: nil, placeholder: nil, enabled: true,
                                   frame: FTRect(x: 0, y: 0, width: 10, height: 10), depth: 0)],
            truncatedCount: 0,
            modalScope: ModalScopeCover(droppedCount: 2, frames: [FTRect(x: 0, y: 0, width: 402, height: 874)]))
        return [
            StepExecutor.scrollNotFoundMessage(step(), result { $0.stoppedUnmoving = true }, defaultMaxSwipes: 8),
            StepExecutor.scrollNotFoundMessage(step(), result { $0.stoppedUnmoving = true; $0.contentEverMoved = true }, defaultMaxSwipes: 8),
            StepExecutor.scrollNotFoundMessage(step(), result { $0.stoppedUnmoving = true; $0.contentEverMoved = false; $0.keyboardFrame = keyboard },
                                               defaultMaxSwipes: 8),
            StepExecutor.scrollNotFoundMessage(step(), result { $0.exhaustedWhileMoving = true }, defaultMaxSwipes: 8),
            StepExecutor.scrollNotFoundMessage(step(), result { $0.stoppedUnmoving = true; $0.coverHint = StepExecutor.modalScopeHint(snapshot) },
                                               defaultMaxSwipes: 8),
            StepExecutor.modalScopeHint(snapshot) ?? "",
        ]
    }

    /// 同じ文の中で、20字以上の同じ節が2度出ない(区切りは句読点・括弧・ダッシュ・改行)
    static func repeatedClauses(in text: String) -> [String] {
        let separators = CharacterSet(charactersIn: ".;,()[]\n—:")
        var seen = Set<String>(), repeated = [String]()
        for part in text.components(separatedBy: separators) {
            let clause = part.trimmingCharacters(in: .whitespaces)
            guard clause.count >= 20 else { continue }
            if !seen.insert(clause).inserted { repeated.append(clause) }
        }
        return repeated
    }

    func testNoClauseOf20CharsRepeatsWithinOneFailureText() {
        for text in corpus() {
            XCTAssertEqual(Self.repeatedClauses(in: text), [], text)
        }
    }

    func testRepeatedClauseDetectorCatchesARepeat() {
        let text = "element not found: a (the target is under the soft keyboard) (the target is under the soft keyboard)"
        XCTAssertEqual(Self.repeatedClauses(in: text), ["the target is under the soft keyboard"])
    }

    func testRemedyGoesToTheLinesAfterTheFact() {
        let messages = corpus()
        for text in messages {
            let first = text.split(separator: "\n", omittingEmptySubsequences: false).first.map(String.init) ?? text
            XCTAssertFalse(first.contains("will not help"), text)
            XCTAssertFalse(first.contains("close the modal"), text)
        }
        XCTAssertTrue(messages[1].contains("\nRaising maxSwipes will not help"), messages[1])
        XCTAssertTrue(messages[5].contains("\nIf the target is behind it, close the modal"), messages[5])
    }

    func testAddingToFactInsertsBeforeTheFirstNewline() {
        XCTAssertEqual(FailureTextLayout.addingToFact(" [x]", to: "fact\nremedy"), "fact [x]\nremedy")
        XCTAssertEqual(FailureTextLayout.addingToFact(" [x]", to: "fact"), "fact [x]")
    }

    /// 事実の行(1行目)に対処の言い回しが載らず、対処は2行目以降にあること
    private func assertRemedyOnLaterLine(_ text: String, remedy: String, file: StaticString = #filePath, line: UInt = #line) {
        let lines = text.components(separatedBy: "\n")
        XCTAssertGreaterThan(lines.count, 1, text, file: file, line: line)
        XCTAssertFalse(lines[0].contains(remedy), "対処が事実の行に載っている: \(text)", file: file, line: line)
        XCTAssertTrue(lines.dropFirst().contains { $0.contains(remedy) }, "対処が後ろの行に無い: \(text)", file: file, line: line)
    }

    private func truncatedSnapshot(keyboard: FTRect? = nil, truncated: Int = 5) -> SnapshotResponse {
        var snapshot = SnapshotResponse(
            sessionBundleID: "app", screen: FTRect(x: 0, y: 0, width: 402, height: 874),
            elements: [ElementInfo(ref: 1, type: "button", identifier: "x", label: nil, value: nil, placeholder: nil, enabled: true,
                                   frame: FTRect(x: 0, y: 0, width: 10, height: 10), depth: 0)],
            truncatedCount: truncated)
        snapshot.keyboardFrame = keyboard
        return snapshot
    }

    func testTruncationHintPutsTheNarrowingRemedyOnItsOwnLine() {
        let hint = StepExecutor.truncationHint(truncatedSnapshot())
        XCTAssertFalse(hint.isEmpty)
        assertRemedyOnLaterLine(hint, remedy: "Narrow the screen before this step")
    }

    func testKeyboardResizedHintPutsTheCloseRemedyOnItsOwnLine() {
        let hint = StepExecutor.keyboardResizedHint(truncatedSnapshot(keyboard: FTRect(x: 0, y: 509, width: 390, height: 335), truncated: 0))
        XCTAssertFalse(hint.isEmpty)
        assertRemedyOnLaterLine(hint, remedy: "Close it first (hideKeyboard())")
        // 全画面のキーボード(木が空・画面の半分超え)の形も対処は後ろの行
        var fullScreen = truncatedSnapshot(keyboard: FTRect(x: 0, y: 100, width: 402, height: 774), truncated: 0)
        fullScreen.elements = []
        let full = StepExecutor.keyboardResizedHint(fullScreen)
        XCTAssertTrue(full.contains("full-screen soft keyboard"), full)
        assertRemedyOnLaterLine(full, remedy: "Close it first (hideKeyboard())")
    }

    /// 切り詰めとキーボードの案内を続けても、後の事実は1行目に載り、対処の行は後ろへ集まる
    func testTruncationAndKeyboardHintKeepsFactsOnTheFirstLine() {
        let hint = StepExecutor.truncationAndKeyboardHint(
            truncatedSnapshot(keyboard: FTRect(x: 0, y: 509, width: 390, height: 335)))
        let lines = hint.components(separatedBy: "\n")
        XCTAssertEqual(lines.count, 3, hint)
        XCTAssertTrue(lines[0].contains("truncated") && lines[0].contains("soft keyboard"), hint)
        XCTAssertTrue(lines[1].hasPrefix("Narrow the screen"), hint)
        XCTAssertTrue(lines[2].hasPrefix("Close it first"), hint)
    }

    func testUncoverRemedyKeepsFactsOnTheFactLineAndTheRemedyAfterIt() {
        let step = FlowStep(action: "tap", locator: FlowLocator(id: "x"), direction: "down")
        let text = "did not touch #x: its centre is covered by #bar (nothing was touched)."
            + StepExecutor.uncoverRemedy(cover: "#bar", step: step)
        let lines = text.components(separatedBy: "\n")
        XCTAssertEqual(lines.count, 2, text)
        XCTAssertTrue(lines[0].hasSuffix("did not bring the target out."), text)
        XCTAssertFalse(lines[0].contains("close or collapse"), text)
        XCTAssertTrue(lines[1].hasPrefix("If #bar is part of a sheet or panel, close or collapse it first"), text)
    }

    func testOffscreenCentreRefusalPutsTheScrollRemedyOnItsOwnLine() {
        let element = ElementInfo(ref: 1, type: "button", identifier: "x", label: nil, value: nil, placeholder: nil, enabled: true,
                                  frame: FTRect(x: 10, y: 2000, width: 50, height: 40), depth: 0)
        let text = StepExecutor.offscreenCentreRefusal(
            action: "doubleTap", step: FlowStep(action: "doubleTap", locator: FlowLocator(id: "x")), element: element,
            screen: FTRect(x: 0, y: 0, width: 402, height: 874), isAndroid: false)
        guard let text else { return XCTFail("offscreen centre was not refused") }
        assertRemedyOnLaterLine(text, remedy: "Bring it into view first")
    }

    func testSystemAlertAdviceAndFailureMessagePutTheRemedyOnLaterLines() {
        assertRemedyOnLaterLine(SystemUIGate.unregisteredAdvice("a", title: "Allow “B” to x?", currentAppDisplayName: "A", inAppBridge: true, guidance: .scenario),
                                remedy: "Register iosAlertHandler")
        let advice = SystemUIGate.unregisteredAdvice("a", title: "Allow “B” to x?", currentAppDisplayName: "A", inAppBridge: true, guidance: .scenario)
        XCTAssertTrue(advice.components(separatedBy: "\n")[0].contains("left over"), advice)
        assertRemedyOnLaterLine(
            SystemUIGate.failureMessage(covering: "c", actualButtons: ["OK"], declaredButtons: ["Allow"], pressFailure: nil, suppressed: false, matchesFront: false,
                                        pressed: .notPressed, landscapeRemedy: nil, inAppBridge: true),
            remedy: "Register the one you want pressed")
    }

    func testAppendingPutsAdviceFactOnLineOneAndItsRemedyLast() {
        let advice = " — fact B" + FailureTextLayout.remedyLine("remedy B")
        XCTAssertEqual(FailureTextLayout.appending(advice, to: "fact A\nremedy A"), "fact A — fact B\nremedy A\nremedy B")
        XCTAssertEqual(FailureTextLayout.composed("A", " B\nrB", " C\nrC"), "A B C\nrB\nrC")
    }
}
