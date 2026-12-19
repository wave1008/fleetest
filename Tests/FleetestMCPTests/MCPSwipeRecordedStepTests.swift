// ft_swipe(scrollFrame:) の下書きへ残す手と、ft_scroll_to の位置指定セレクタの注記。
// デバイス無しで判定できる純関数だけを固定する。

import XCTest
@testable import FTCore
@testable import fleetest_mcp

final class MCPSwipeRecordedStepTests: XCTestCase {
    private let locator = FTSelector.parse("#sw_row_1").primary

    private func recorded(_ direction: FTSwipeDirection, declares: Bool?) -> FlowStep {
        let arg = MCPServer.ScrollFrameArg(locator: locator, declaresScrollable: declares)
        let step = MCPServer.swipeScrollFrameStep(direction: direction, scrollFrameArg: arg)
        return MCPServer.swipeRecordedStep(direction: direction, scrollFrameArg: arg,
                                           locator: locator, scrollStep: step)
    }

    func testScrollableFrameKeepsScrollStep() {
        for declares in [true, nil] as [Bool?] {
            let step = recorded(.left, declares: declares)
            XCTAssertEqual(step.action, "scroll")
            XCTAssertEqual(step.direction, "left")
        }
    }

    func testNonScrollableFrameRecordsSwipeByWithFingerSign() {
        let expected: [(FTSwipeDirection, Double, Double)] = [
            (.left, -0.5, 0), (.right, 0.5, 0), (.up, 0, -0.5), (.down, 0, 0.5)]
        for (direction, dx, dy) in expected {
            let step = recorded(direction, declares: false)
            XCTAssertEqual(step.action, "swipeBy")
            XCTAssertEqual(step.dxRatio, dx)
            XCTAssertEqual(step.dyRatio, dy)
            XCTAssertEqual(step.locator?.summary, locator.summary)
        }
    }

    func testNonScrollableFrameGeneratesSwipeByLine() {
        let line = ScenarioCodeGen.command(for: recorded(.left, declares: false)) ?? ""
        XCTAssertTrue(line.hasPrefix("swipeBy("), line)
        XCTAssertTrue(line.contains("dxRatio: -0.5"), line)
        XCTAssertTrue(line.contains("dyRatio: 0"), line)
        XCTAssertFalse(line.contains("scroll"), line)
    }

    /// セレクタ文字列の容器も、直近に読んだ木で申告を見る(MCP でシナリオを書く評価: スクロールしないスワイプ領域
    /// `#pad_swipe` を文字列で渡すと「確かめられない」になり、下書きが scrollRight(scrollFrame:) になった)
    func testSelectorFrameIsJudgedOnTheLastReadTree() {
        func node(_ ref: Int, _ type: String, _ id: String?, y: Double, h: Double, depth: Int, scrollable: Bool? = nil) -> ElementInfo {
            ElementInfo(ref: ref, type: type, identifier: id, label: nil, value: nil, placeholder: nil, enabled: true,
                        frame: FTRect(x: 0, y: y, width: 402, height: h), depth: depth, scrollable: scrollable)
        }
        let tree = SnapshotResponse(sessionBundleID: "com.example.app", screen: FTRect(x: 0, y: 0, width: 402, height: 874), elements: [
            node(1, "other", "pad_swipe", y: 156, h: 300, depth: 1),
            node(2, "scrollView", "list", y: 460, h: 300, depth: 1, scrollable: true),
            node(3, "cell", "row_1", y: 470, h: 40, depth: 2),
        ], truncatedCount: 0)
        func judged(_ text: String, vertical: Bool = false, in cached: SnapshotResponse? = nil) -> Bool? {
            MCPServer.cachedScrollFrameDeclaresScrollable(FTSelector.parse(text).primary, in: cached ?? tree, vertical: vertical)
        }
        XCTAssertEqual(judged("#pad_swipe"), false, "申告の無い領域 = swipeBy で残す側")
        XCTAssertEqual(judged("#list", vertical: true), true)
        XCTAssertEqual(judged("#row_1", vertical: true), true, "行は収める容器へ寄せてから見る(ref 形と同じ)")
        XCTAssertNil(judged("#gone"), "控えで当たらなければ確かめられない = 従来の scroll の手")
        XCTAssertNil(MCPServer.cachedScrollFrameDeclaresScrollable(FTSelector.parse("#pad_swipe").primary, in: nil, vertical: false))
        XCTAssertEqual(MCPServer.scrollFrameIsVertical(["finger": "left"]), false)
        XCTAssertEqual(MCPServer.scrollFrameIsVertical(["direction": "up"]), true)
    }

    func testPositionalSelectorNote() {
        func note(_ text: String) -> String {
            MCPServer.positionalSelectorNote(selector: FTSelector.parse(text), selectorText: text)
        }
        XCTAssertTrue(note(".clickable[12]").contains("picks by position"))
        XCTAssertEqual(note("#row_12"), "")
        XCTAssertEqual(note("#list >> .clickable[2]"), "")
        XCTAssertEqual(note("Settings"), "")
    }
}
