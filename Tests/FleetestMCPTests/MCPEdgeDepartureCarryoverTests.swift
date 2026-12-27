// Web の頁の端から離れた控えは、MCP では呼び出しごとに実行機を作り直すのでデバイスの記録で持ち越す。
// 落とすと、下へ送った次の呼び出しで古い「もう上へは動かせない」を信じ、払わずに「無い」と答える

import XCTest
import FTCore
@testable import fleetest_mcp

/// 申告は常に「上へは動かせない」の Web の頁。`offset` は行の位置
private final class StaleTopDriver: AppDriver, @unchecked Sendable {
    private var offset = 0
    func status() async throws -> StatusResponse {
        StatusResponse(ready: true, device: "fake", osVersion: "-", sessionBundleID: "com.example.app")
    }
    func install(packagePath: String) async throws -> String? { nil }
    func uninstall(bundleID: String) async throws {}
    func launch(bundleID: String) async throws {}
    func isAppForeground(bundleID: String) async throws -> Bool { true }
    func terminate() async throws {}
    func screenshot() async throws -> Data { Data() }
    func type(ref: Int?, text: String) async throws {}
    func tap(ref: Int) async throws {}
    func tap(x: Double, y: Double) async throws {}
    func press(ref: Int, duration: Double) async throws {}
    func swipe(_ direction: FTSwipeDirection) async throws { move(direction) }
    func swipe(_ direction: FTSwipeDirection, intent: FTSwipeIntent, path: FTSwipePath?) async throws { move(direction) }
    private func move(_ direction: FTSwipeDirection) {
        if direction == .up { offset += 1 } else if direction == .down { offset = max(0, offset - 1) }
    }
    func snapshot() async throws -> SnapshotResponse {
        var elements = [ElementInfo(ref: 1, type: "webView", identifier: "page", label: nil, value: nil, placeholder: nil,
                                    enabled: true, frame: FTRect(x: 0, y: 300, width: 1280, height: 2400), depth: 1,
                                    scrollable: true, scrollActions: ["forward", "down"])]
        for row in 0..<4 {
            elements.append(ElementInfo(ref: 10 + row, type: "staticText", identifier: nil, label: "品\(offset + row)", value: nil,
                                        placeholder: nil, enabled: true,
                                        frame: FTRect(x: 20, y: 400 + Double(row) * 300, width: 300, height: 56), depth: 2))
        }
        return SnapshotResponse(sessionBundleID: "com.example.app", screen: FTRect(x: 0, y: 0, width: 1280, height: 2800),
                                elements: elements, truncatedCount: 0)
    }
}

final class MCPEdgeDepartureCarryoverTests: XCTestCase {
    private func text(_ content: [[String: Any]]) -> String {
        content.compactMap { $0["text"] as? String }.joined(separator: "\n")
    }

    private func goBackUp(after first: (tool: String, args: [String: Any])) async throws -> String {
        let driver = StaleTopDriver()
        let server = MCPServer(write: { _ in }, makeDriver: { _ in driver }, recordSnapshot: { _, _, _ in })
        // 上端の申告を信じて払わずに止まるのは Android だけ
        _ = try await server.call(tool: first.tool, args: first.args.merging(["platform": "android"]) { a, _ in a })
        return text(try await server.call(tool: "ft_scroll_to", args: ["selector": "品0", "direction": "up", "maxSwipes": 6, "platform": "android"]))
    }

    func testScrollToRemembersTheDeparture() async throws {
        let reply = try await goBackUp(after: ("ft_scroll_to", ["selector": "品5", "maxSwipes": 4]))
        XCTAssertTrue(reply.contains("品0"), reply)
    }

    func testBatchRemembersTheDeparture() async throws {
        let reply = try await goBackUp(after: ("ft_batch", ["steps": "scrollTo '品5'"]))
        XCTAssertTrue(reply.contains("品0"), reply)
    }

    /// 枠なしの ft_swipe は、前後の木(直前の ft_snapshot と snapshotAfter)がある回に控える
    func testPlainSwipeRemembersTheDeparture() async throws {
        let driver = StaleTopDriver()
        let server = MCPServer(write: { _ in }, makeDriver: { _ in driver }, recordSnapshot: { _, _, _ in })
        _ = try await server.call(tool: "ft_snapshot", args: ["platform": "android"])
        _ = try await server.call(tool: "ft_swipe", args: ["finger": "up", "snapshotAfter": true, "platform": "android"])
        let reply = text(try await server.call(tool: "ft_scroll_to", args: ["selector": "品0", "direction": "up", "maxSwipes": 6, "platform": "android"]))
        XCTAssertTrue(reply.contains("品0"), reply)
    }

    func testSwipeInAContainerRemembersTheDeparture() async throws {
        let reply = try await goBackUp(after: ("ft_swipe", ["finger": "up", "scrollFrame": "#page"]))
        XCTAssertTrue(reply.contains("品0"), reply)
    }
}
