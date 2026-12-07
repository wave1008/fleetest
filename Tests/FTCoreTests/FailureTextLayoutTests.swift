import XCTest
@testable import FTCore

/// DR-283: 失敗文の1行目は事実だけ、対処は改行して次の行から。重複する節(20字以上)を同じ文に2度書かない。
final class FailureTextLayoutTests: XCTestCase {
    private func step() -> FlowStep {
        FlowStep(action: "scrollTo", locator: FlowLocator(id: "missing"), direction: "up", maxSwipes: 8)
    }

    /// 本番の組み立て関数が作る代表的な失敗文(手書きの文字列を置かない)
    private func corpus() -> [String] {
        func result(_ configure: (inout StepExecutor.ScrollSearchResult) -> Void) -> StepExecutor.ScrollSearchResult {
            var r = StepExecutor.ScrollSearchResult(found: false, fallback: nil, viaXCUITest: false, hintJumps: 0, swipes: 3)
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
}
