// キーボード表示中に、容器の外に固定された要素(タブ・フッター)がキーボードの下に居るとき、探索は「見つかった」と言わない。
// 撃つ前の「キーボードの下」の断りと同じ判定(`TapTargetGeometry.keyboardCoveredAdvisory`)。木の形は iPhone のキーボードの覆い画面の実測(M1Max)

import XCTest
@testable import FTCore

private final class FooterUnderKeyboardDriver: AppDriver {
    private let screen = FTRect(x: 0, y: 0, width: 402, height: 874)
    let footerY: Double

    init(footerY: Double) { self.footerY = footerY }

    func status() async throws -> StatusResponse {
        StatusResponse(ready: true, device: "fake", osVersion: "-", sessionBundleID: nil)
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
    func swipe(_ direction: FTSwipeDirection) async throws {}
    func drag(fromX: Double, fromY: Double, toX: Double, toY: Double,
              pressSeconds: Double, durationSeconds: Double) async throws {}

    func snapshot() async throws -> SnapshotResponse {
        func el(_ ref: Int, _ type: String, _ id: String, _ f: FTRect, depth: Int, scrollable: Bool? = nil, actions: [String]? = nil) -> ElementInfo {
            ElementInfo(ref: ref, type: type, identifier: id, label: nil, value: nil, placeholder: nil, enabled: true,
                        frame: f, depth: depth, scrollable: scrollable, scrollActions: actions)
        }
        let elements = [
            el(1, "scrollView", "list", FTRect(x: 0, y: 380, width: 402, height: 460), depth: 2, scrollable: true, actions: ["up", "down"]),
            el(2, "button", "kb_footer", FTRect(x: 16, y: footerY, width: 370, height: 44), depth: 2),
        ]
        return SnapshotResponse(sessionBundleID: nil, screen: screen, elements: elements, truncatedCount: 0,
                                keyboardShown: true, keyboardFrame: FTRect(x: 0, y: 573, width: 402, height: 301))
    }
}

final class KeyboardFooterUnderKeyboardSearchTests: XCTestCase {
    private func search(footerY: Double) async throws -> StepExecutor.ScrollSearchResult {
        let executor = StepExecutor(driver: FooterUnderKeyboardDriver(footerY: footerY), isAndroid: false, tunables: RunTunables())
        let step = FlowStep(action: "scrollTo", locator: FlowLocator(id: "kb_footer"), direction: "down", maxSwipes: 2)
        var phase = StepExecutor.PhaseAccumulator()
        return try await executor.runScrollSearch(step: step, phase: &phase)
    }

    func testAFooterUnderTheKeyboardIsNotFound() async throws {
        let result = try await search(footerY: 770)
        XCTAssertFalse(result.found, "キーボードの下の固定の要素を見つかったにした")
    }

    func testAFooterAboveTheKeyboardIsStillFound() async throws {
        let result = try await search(footerY: 500)
        XCTAssertTrue(result.found)
    }
}
