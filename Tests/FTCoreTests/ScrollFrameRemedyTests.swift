import XCTest
@testable import FTCore

/// 「スクロール領域を名指せ」の対処文は action で書き方が割れる(scrollFrame: を引数に取る操作 / 取らず `withScroll*` で包む操作)。
/// 探索から来る注記が固定で scrollFrame: を言うと、tap / exist ではコンパイルエラーになる書き方を勧める
final class ScrollFrameRemedyTests: XCTestCase {
    func testArgumentFormOnlyForActionsThatTakeScrollFrame() {
        for action in ["scrollTo", "scroll", "scrollToEdge", "flick"] {
            XCTAssertEqual(ScrollFrameRemedy(action: action, finger: .left).naming("it"), "name it with scrollFrame:", action)
        }
        for action in ["tap", "doubleTap", nil] {
            let text = ScrollFrameRemedy(action: action, finger: .left).naming("it")
            XCTAssertEqual(text, "name it by wrapping the step in withScrollRight(scrollFrame: …) { }", action ?? "nil")
        }
    }

    func testBlockNameFollowsTheFinger() {
        XCTAssertEqual(ScrollFrameRemedy.withScrollBlock(finger: .up), "withScrollDown")
        XCTAssertEqual(ScrollFrameRemedy.withScrollBlock(finger: .down), "withScrollUp")
        XCTAssertEqual(ScrollFrameRemedy.withScrollBlock(finger: .left), "withScrollRight")
        XCTAssertEqual(ScrollFrameRemedy.withScrollBlock(finger: .right), "withScrollLeft")
    }

    /// 6 つの注記・断りが、呼び手の渡した対処をそのまま言う(固定文を持たない)
    func testNotesCarryTheCallersRemedy() {
        let tap = ScrollFrameRemedy(action: "tap", finger: .left)
        let scrollTo = ScrollFrameRemedy(action: "scrollTo", finger: .left)
        let wrapped = "withScrollRight(scrollFrame: …) { }"
        let texts: [(String, String)] = [
            (ScrollStartCover.rowTapNote(name: "#row", remedy: tap), ScrollStartCover.rowTapNote(name: "#row", remedy: scrollTo)),
            (ScrollStartCover.stateChangeNote(name: "#s", actions: ["dismiss"], hasList: true, remedy: tap),
             ScrollStartCover.stateChangeNote(name: "#s", actions: ["dismiss"], hasList: true, remedy: scrollTo)),
            (ScrollStartCover.outsideWindowNote(hasList: true, remedy: tap), ScrollStartCover.outsideWindowNote(hasList: true, remedy: scrollTo)),
            (ScrollStartCover.startNote(name: "#s", hasList: true, remedy: tap), ScrollStartCover.startNote(name: "#s", hasList: true, remedy: scrollTo)),
            (ScrollSearchVerdict.scrimStartStopped(name: "#s", stillOnScreen: true, hasList: true, remedy: tap),
             ScrollSearchVerdict.scrimStartStopped(name: "#s", stillOnScreen: true, hasList: true, remedy: scrollTo)),
            (ScrollSearchVerdict.modalStartRefusal(headline: "h", locator: "#x", container: nil, scrollables: [], modalHint: "", remedy: tap),
             ScrollSearchVerdict.modalStartRefusal(headline: "h", locator: "#x", container: nil, scrollables: [], modalHint: "", remedy: scrollTo)),
        ]
        for (forTap, forScrollTo) in texts {
            XCTAssertTrue(forTap.contains(wrapped), forTap)
            XCTAssertFalse(forTap.contains("with scrollFrame:"), forTap)
            XCTAssertTrue(forScrollTo.contains("with scrollFrame:"), forScrollTo)
            XCTAssertFalse(forScrollTo.contains("withScroll"), forScrollTo)
        }
    }

    /// 探索の経路(注記・断り)に「name it with scrollFrame:」の固定文を書き戻さない
    func testNoFixedScrollFrameAdviceInTheSearchPaths() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        for file in ["ScrollStartCover.swift", "ScrollSearchVerdict.swift", "StepExecutor+ModalWatch.swift", "StepExecutor+DirectActions.swift"] {
            let text = try String(contentsOf: root.appendingPathComponent("Sources/FTCore/\(file)"), encoding: .utf8)
            XCTAssertFalse(text.contains("with scrollFrame:\""), file)
            XCTAssertFalse(text.contains("with scrollFrame:)"), file)
        }
    }

    /// swipe は withScroll* の枠を読まないので、包む案内でなく枠を取る送りのコマンドへの書き換えを勧める
    func testSwipeIsPointedToAScrollCommand() {
        XCTAssertEqual(ScrollFrameRemedy(action: "swipe", finger: .up).naming("it"),
                       "name it with scrollFrame: (in a scenario swipe() takes none — use scrollDown(scrollFrame: …) instead)")
        XCTAssertEqual(ScrollFrameRemedy(action: "swipe", finger: .right).naming("it"),
                       "name it with scrollFrame: (in a scenario swipe() takes none — use scrollLeft(scrollFrame: …) instead)")
    }
}
