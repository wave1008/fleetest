// MCP の ft_tap も、別の層の押せる要素・貼り付く見出しの帯に中心を覆われた対象は、XCTest が覆いの外に選んだ点を押す
// (DSL の `coveredTouchPlan` と同じ `TapTargetGeometry.hitPointClearOfCovers`。OI-216)

import XCTest
import FTCore
@testable import fleetest_mcp

final class MCPCoverHitPointTouchTests: XCTestCase {
    private let screen = FTRect(x: 0, y: 0, width: 402, height: 874)

    private func e(_ ref: Int, _ type: String, _ id: String, _ frame: FTRect, depth: Int, scrollable: Bool? = nil) -> ElementInfo {
        ElementInfo(ref: ref, type: type, identifier: id, label: id, value: nil, placeholder: nil, enabled: true,
                    frame: frame, depth: depth, scrollable: scrollable)
    }

    private func touch(_ tree: [ElementInfo], target: Int, point: (Double, Double)?, platform: String = "ios")
        async -> ((x: Double, y: Double, note: String)?, FakeDriver) {
        let driver = FakeDriver()
        driver.hitTestQueryAnswer = .hittable(true)
        driver.hitTestQueryPoint = point.map { (x: $0.0, y: $0.1) }
        let server = MCPServer(write: { _ in }, makeDriver: { _ in driver }, recordSnapshot: { _, _, _ in })
        let snapshot = SnapshotResponse(sessionBundleID: nil, screen: screen, elements: tree, truncatedCount: 0)
        let element = tree.first { $0.ref == target }!
        return (await server.coverHitPointTouch(element, in: snapshot, driver: driver, args: ["platform": platform]), driver)
    }

    private func sheetTree() -> [ElementInfo] {
        [e(1, "other", "list_main", FTRect(x: 0, y: 0, width: 402, height: 874), depth: 1, scrollable: true),
         e(2, "button", "row_main_07", FTRect(x: 0, y: 400, width: 402, height: 60), depth: 2),
         e(3, "other", "list_queue", FTRect(x: 0, y: 300, width: 402, height: 574), depth: 1, scrollable: true),
         e(4, "button", "queue_row_03", FTRect(x: 0, y: 380, width: 402, height: 60), depth: 2)]
    }

    func testOtherLayerCoverUsesThePointClearOfIt() async {
        let (hit, _) = await touch(sheetTree(), target: 2, point: (200, 450))
        XCTAssertEqual(hit?.x, 200)
        XCTAssertEqual(hit?.y, 450)
        XCTAssertTrue(hit?.note.contains("queue_row_03") == true, hit?.note ?? "nil")
        XCTAssertTrue(hit?.note.contains("may have landed on the cover") == true, hit?.note ?? "nil")
        let (inside, _) = await touch(sheetTree(), target: 2, point: (200, 420))
        XCTAssertNil(inside, "覆いの中の点は使わない")
        let edge = [e(1, "other", "list_main", FTRect(x: 0, y: 0, width: 402, height: 874), depth: 1, scrollable: true),
                    e(2, "button", "row_main_00", FTRect(x: 0, y: -20, width: 402, height: 60), depth: 2),
                    e(3, "other", "list_queue", FTRect(x: 0, y: 0, width: 402, height: 874), depth: 1, scrollable: true),
                    e(4, "button", "queue_row_00", FTRect(x: 0, y: 5, width: 402, height: 60), depth: 2)]
        let (outside, asked) = await touch(edge, target: 2, point: (200, -4))
        XCTAssertNil(outside, "画面の外の点は使わない")
        XCTAssertEqual(asked.hitTestQueries.count, 1, "この経路を通っていない")
    }

    /// 実測の A13: 同じ層の押せる兄弟が最前面の覆い(DSL と同じ入口)
    func testOperableFrontCoverOfTheSameLayerUsesThePoint() async {
        let tree = [e(1, "other", "list_q", FTRect(x: 0, y: 160, width: 402, height: 600), depth: 1, scrollable: true),
                    e(2, "button", "row_q_03", FTRect(x: 0, y: 351, width: 402, height: 56), depth: 2),
                    e(3, "button", "btn_partial_cover", FTRect(x: 16, y: 375, width: 370, height: 40), depth: 2)]
        let (hit, _) = await touch(tree, target: 2, point: (40.2, 357.3))
        XCTAssertEqual(hit?.x, 40.2)
        XCTAssertTrue(hit?.note.contains("btn_partial_cover") == true, hit?.note ?? "nil")
    }

    func testStickyHeaderUsesThePointClearOfTheBand() async {
        let rn = [e(1, "other", "scroll", FTRect(x: 16, y: 157, width: 370, height: 700), depth: 1, scrollable: true),
                  e(2, "staticText", "hdr_A", FTRect(x: 16, y: 157, width: 370, height: 33), depth: 2),
                  e(3, "button", "row_s_A0", FTRect(x: 32, y: 166, width: 338, height: 44), depth: 2)]
        let (hit, _) = await touch(rn, target: 3, point: (65.8, 205.6))
        XCTAssertEqual(hit?.y, 205.6)
    }

    func testNoCoverOrAndroidNeverAsks() async {
        let plain = [e(1, "other", "list", FTRect(x: 0, y: 0, width: 402, height: 874), depth: 1, scrollable: true),
                     e(2, "button", "row", FTRect(x: 0, y: 400, width: 402, height: 60), depth: 2)]
        let (none, driver) = await touch(plain, target: 2, point: (200, 450))
        XCTAssertNil(none)
        XCTAssertEqual(driver.hitTestQueries.count, 0, "覆いの疑いが無いのに聞いた")
        let (android, d2) = await touch(sheetTree(), target: 2, point: (200, 450), platform: "android")
        XCTAssertNil(android)
        XCTAssertEqual(d2.hitTestQueries.count, 0)
    }

    /// 指の操作の4つ(ft_tap・ft_double_tap・ft_drag の始点・ft_long_press)が、覆いの断りより前に点の選び直しを通す
    func testEveryFingerTouchToolConsultsTheHitPoint() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let text = try ["MCPServer+ScreenTools.swift", "MCPServer+GesturesTools.swift"].map {
            try String(contentsOf: root.appendingPathComponent("Sources/fleetest-mcp/\($0)"), encoding: .utf8)
        }.joined()
        XCTAssertEqual(text.components(separatedBy: "await coverHitPointTouch(element").count - 1, 4)
    }
}
