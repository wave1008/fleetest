import XCTest
@testable import FTCore
@testable import fleetest_mcp

/// ft_scroll_to の `direction` を省いた(既定の down)のに、名指した scrollFrame が横にしか動かないと読めるときの注記。
/// 形は E2EY-Flutter の A1(縦の一覧の中の横の棚 #shelf_0。xcuitest の木 = 向きの申告なし・直下の子が横に並ぶ)
final class ScrollToOmittedDirectionNoteTests: XCTestCase {
    private func element(_ ref: Int, _ type: String, _ id: String?, _ frame: FTRect, depth: Int, scrollable: Bool? = nil) -> ElementInfo {
        var e = ElementInfo(ref: ref, type: type, identifier: id, label: id, value: nil, placeholder: nil, enabled: true,
                            frame: frame, depth: depth)
        e.scrollable = scrollable
        return e
    }

    private var tree: SnapshotResponse {
        let elements = [
            element(1, "scrollView", "list_outer", FTRect(x: 0, y: 100, width: 402, height: 700), depth: 1, scrollable: true),
            // デバイスの木の形: id は押せない入れ物(other)が持ち、同じ枠の scrollView を子に持つ
            element(2, "other", "shelf_0", FTRect(x: 0, y: 202, width: 402, height: 120), depth: 2),
            element(9, "scrollView", nil, FTRect(x: 0, y: 202, width: 402, height: 120), depth: 3, scrollable: true),
            element(3, "button", "card_0_00", FTRect(x: 16, y: 202, width: 140, height: 120), depth: 4),
            element(4, "button", "card_0_01", FTRect(x: 156, y: 202, width: 140, height: 120), depth: 4),
            element(5, "button", "card_0_02", FTRect(x: 296, y: 202, width: 106, height: 120), depth: 4),
            element(6, "button", "row_00", FTRect(x: 0, y: 330, width: 402, height: 56), depth: 2),
            element(7, "button", "row_01", FTRect(x: 0, y: 390, width: 402, height: 56), depth: 2),
            element(8, "button", "row_02", FTRect(x: 0, y: 450, width: 402, height: 56), depth: 2),
        ]
        return SnapshotResponse(sessionBundleID: nil, screen: FTRect(x: 0, y: 0, width: 402, height: 874),
                                elements: elements, truncatedCount: 0)
    }

    private func step(frame: String) -> FlowStep {
        FlowStep(action: "scrollTo", locator: FTSelector.parse("#card_0_08").primary,
                 scrollFrame: FTSelector.scrollFrameLocator(frame).locator)
    }

    func testOmittedDirectionOnAHorizontalShelfIsNoted() {
        let note = MCPServer.omittedDirectionOtherAxisNote(["selector": "#card_0_08", "scrollFrame": "#shelf_0"],
                                                          step: step(frame: "#shelf_0"), in: tree)
        XCTAssertTrue(note.contains("direction was left out"), note)
        XCTAssertTrue(note.contains("direction: \"right\""), note)
    }

    func testExplicitDirectionOrVerticalFrameOrNoTreeIsSilent() {
        XCTAssertEqual(MCPServer.omittedDirectionOtherAxisNote(
            ["selector": "#card_0_08", "scrollFrame": "#shelf_0", "direction": "down"], step: step(frame: "#shelf_0"), in: tree), "")
        XCTAssertEqual(MCPServer.omittedDirectionOtherAxisNote(
            ["selector": "#row_20", "scrollFrame": "#list_outer"], step: step(frame: "#list_outer"), in: tree), "")
        XCTAssertEqual(MCPServer.omittedDirectionOtherAxisNote(
            ["selector": "#card_0_08", "scrollFrame": "#shelf_0"], step: step(frame: "#shelf_0"), in: nil), "")
    }

    func testSameFrameVerticalOrAmbiguousScrollablesAreSilent() {
        // 入れ物の下の同じ枠の scrollable が縦の一覧 / 同じ枠の scrollable が2つ(どちらの軸か言えない)なら言わない
        let wrapper = element(2, "other", "box", FTRect(x: 0, y: 100, width: 402, height: 400), depth: 1)
        let vertical = element(3, "scrollView", nil, FTRect(x: 0, y: 100, width: 402, height: 400), depth: 2, scrollable: true)
        let rows = (0..<3).map { element(10 + $0, "button", "r\($0)", FTRect(x: 0, y: 100 + Double($0) * 60, width: 402, height: 56), depth: 3) }
        let pager = element(4, "scrollView", nil, FTRect(x: 0, y: 100, width: 402, height: 400), depth: 2, scrollable: true)
        let cards = (0..<3).map { element(20 + $0, "button", "c\($0)", FTRect(x: Double($0) * 130, y: 100, width: 120, height: 400), depth: 3) }
        let screen = FTRect(x: 0, y: 0, width: 402, height: 874)
        let args: [String: Any] = ["selector": "#x", "scrollFrame": "#box"]
        let oneVertical = SnapshotResponse(sessionBundleID: nil, screen: screen, elements: [wrapper, vertical] + rows, truncatedCount: 0)
        XCTAssertEqual(MCPServer.omittedDirectionOtherAxisNote(args, step: step(frame: "#box"), in: oneVertical), "")
        let two = SnapshotResponse(sessionBundleID: nil, screen: screen, elements: [wrapper, pager] + cards + [vertical] + rows, truncatedCount: 0)
        XCTAssertEqual(MCPServer.omittedDirectionOtherAxisNote(args, step: step(frame: "#box"), in: two), "")
    }
}
