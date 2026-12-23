// 画面の縁に細くかかっただけの棚(カードの中心が枠の外)でも、中身の動きを「動いた」と数える(`SearchContentRegion.contentElements`)。
// 破ると: カードが流れたのに「nothing the search was reading moved」で打ち切る
import XCTest
@testable import FTCore

private final class EdgeShelfDriver: AppDriver {
    private var offset: Double = 0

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
    func swipe(_ direction: FTSwipeDirection) async throws { offset -= 40 }
    func drag(fromX: Double, fromY: Double, toX: Double, toY: Double,
              pressSeconds: Double, durationSeconds: Double) async throws { offset -= 40 }

    func snapshot() async throws -> SnapshotResponse {
        SnapshotResponse(sessionBundleID: nil, screen: FTRect(x: 0, y: 0, width: 400, height: 800),
                         elements: SearchContentElementsTests.shelf(offset: offset), truncatedCount: 0)
    }
}

final class SearchContentElementsTests: XCTestCase {
    fileprivate static func shelf(offset: Double) -> [ElementInfo] {
        let frame = ElementInfo(ref: 1, type: "scrollView", identifier: "shelf", label: nil, value: nil, placeholder: nil,
                                enabled: true, frame: FTRect(x: 0, y: 780, width: 400, height: 10), depth: 0, scrollable: true)
        let cards = (0..<6).map { index in
            ElementInfo(ref: 2 + index, type: "button", identifier: "card_\(index)", label: nil, value: nil, placeholder: nil,
                        enabled: true, frame: FTRect(x: Double(index) * 150 + offset, y: 780, width: 140, height: 100), depth: 1)
        }
        return [frame] + cards
    }

    func testOverlappingElementsAreComparedOnlyWhenNoContentCentreIsInside() {
        let region = FTRect(x: 0, y: 780, width: 400, height: 10)
        let edge = Self.shelf(offset: 0)
        XCTAssertEqual(SearchContentRegion.contentElements(region, edge).map(\.ref), [1, 2, 3, 4])
        // 中身の中心が中にあれば、縁にかかるだけの要素は数えない
        let tall = FTRect(x: 0, y: 780, width: 400, height: 200)
        let ticker = ElementInfo(ref: 20, type: "staticText", identifier: "ticker", label: nil, value: nil, placeholder: nil,
                                 enabled: true, frame: FTRect(x: 0, y: 700, width: 100, height: 100), depth: 1)
        XCTAssertFalse(SearchContentRegion.contentElements(tall, edge + [ticker]).contains { $0.ref == 20 })
    }

    func testCardsMovingOnAnEdgeShelfCountAsMovement() async throws {
        let executor = StepExecutor(driver: EdgeShelfDriver(), isAndroid: false, tunables: RunTunables())
        let step = FlowStep(action: "scrollTo", locator: FlowLocator(id: "card_nothing"), direction: "left", maxSwipes: 2,
                            scrollFrame: FlowLocator(id: "shelf"))
        var phase = StepExecutor.PhaseAccumulator()

        let result = try await executor.runScrollSearch(step: step, phase: &phase)

        XCTAssertFalse(result.stoppedUnmoving, "棚の中身の動きを読めていない")
    }
}
