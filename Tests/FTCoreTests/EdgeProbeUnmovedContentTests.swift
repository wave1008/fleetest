// 先頭に居る一覧への scrollToTop: 1本目の全力の送りの後、名前の無い一時的な表示で署名だけが変わっても、中身が動いていなければ
// 次からは引っ張りにならない短いドラッグで確かめる(`EdgeProbe.nothingMoved`)。破ると: 送りのたびに引っ張って更新が走る
import XCTest
@testable import FTCore

/// 先頭から動かない一覧。全力の送りは更新を1回走らせ、次の送りまで名前の無い表示が1つ増える
private final class RefreshingListDriver: AppDriver {
    private(set) var pulls = 0
    private(set) var drags = 0
    private var spinner = false
    var reachedEdgeOnLastSwipe: Bool? { nil }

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
    func swipe(_ direction: FTSwipeDirection) async throws { try await swipe(direction, intent: .edge, path: nil) }
    func swipe(_ direction: FTSwipeDirection, intent: FTSwipeIntent, path: FTSwipePath?) async throws {
        pulls += 1
        spinner.toggle()
    }
    func drag(fromX: Double, fromY: Double, toX: Double, toY: Double,
              pressSeconds: Double, durationSeconds: Double) async throws {
        drags += 1
        spinner = false
    }
    func snapshot() async throws -> SnapshotResponse {
        SnapshotResponse(sessionBundleID: nil, screen: FTRect(x: 0, y: 0, width: 402, height: 874),
                         elements: EdgeProbeUnmovedContentTests.tree(offset: 0, spinner: spinner), truncatedCount: 0)
    }
}

final class EdgeProbeUnmovedContentTests: XCTestCase {
    fileprivate static func tree(offset: Double, spinner: Bool, rowIDs: Bool = true) -> [ElementInfo] {
        func el(_ ref: Int, _ type: String, _ id: String?, _ label: String?, _ f: FTRect, depth: Int, scrollable: Bool? = nil) -> ElementInfo {
            ElementInfo(ref: ref, type: type, identifier: id, label: label, value: nil, placeholder: nil, enabled: true,
                        frame: f, depth: depth, scrollable: scrollable)
        }
        var out = [el(1, "scrollView", nil, nil, FTRect(x: 0, y: 100, width: 402, height: 700), depth: 0, scrollable: true),
                   el(2, "staticText", "title", "見出し", FTRect(x: 16, y: 110, width: 200, height: 28), depth: 1)]
        for k in 0..<10 {
            out.append(el(10 + k, "other", rowIDs ? "row_\(k)" : nil, "行 \(k)",
                          FTRect(x: 0, y: 170 + Double(k) * 56 - offset, width: 402, height: 56), depth: 1))
        }
        if spinner { out.append(el(40, "other", nil, nil, FTRect(x: 181, y: 150, width: 40, height: 40), depth: 1)) }
        return out
    }

    func testAChangeThatMovesNothingIsConfirmedWithShortDrags() async {
        let driver = RefreshingListDriver()
        let outcome = await StepExecutor(driver: driver, isAndroid: false, tunables: RunTunables())
            .execute(FlowStep(action: "scrollToEdge", direction: "down", maxSwipes: 20))
        guard case .passed = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertEqual(driver.pulls, 1, "端に居るかを知るための1本だけ: \(outcome.driverFallback ?? "-")")
        XCTAssertGreaterThan(driver.drags, 0)
        XCTAssertTrue(outcome.driverFallback?.contains("without moving the content") == true, outcome.driverFallback ?? "-")
    }

    func testNothingMovedReadsRowsWithoutIDsByLabel() {
        let region = FTRect(x: 0, y: 100, width: 402, height: 700)
        func unmoved(_ a: [ElementInfo], _ b: [ElementInfo]) -> Bool {
            EdgeProbe.nothingMoved(before: a, after: b, region: region, vertical: true)
        }
        XCTAssertTrue(unmoved(Self.tree(offset: 0, spinner: false), Self.tree(offset: 0, spinner: true)), "増えた表示は見ない")
        XCTAssertFalse(unmoved(Self.tree(offset: 56, spinner: false, rowIDs: false), Self.tree(offset: 0, spinner: false, rowIDs: false)),
                       "見出しだけが #id を持つ一覧が動いた")
        XCTAssertFalse(unmoved(Self.tree(offset: 0, spinner: false), Array(Self.tree(offset: 0, spinner: false).dropLast())), "行が居なくなった")
        XCTAssertFalse(unmoved([], []), "突き合わせる要素が無い")
    }
}
