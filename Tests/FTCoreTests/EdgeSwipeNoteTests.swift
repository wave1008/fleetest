// scrollToBottom / scrollToTop の in-app の払いの注記: 端に着いた後の確かめの払いはステップの注記に残さず足跡だけ・
// どの一覧も動かせなかった払いの注記は残す

import XCTest
@testable import FTCore

/// in-app ブリッジの端送りの役。`list` = 1本目で端まで動き、以後は端。false = 指の下に動かせる一覧が無い
private final class EdgeSendingDriver: AppDriver {
    let list: Bool
    private(set) var swipes = 0
    private(set) var reachedEdgeOnLastSwipe: Bool?
    private(set) var lastActionNote: String?
    init(list: Bool) { self.list = list }

    func swipe(_ direction: FTSwipeDirection, intent: FTSwipeIntent, path: FTSwipePath?) async throws {
        swipes += 1
        if list, swipes == 1 {
            reachedEdgeOnLastSwipe = false
            lastActionNote = "in-app swipe moved: target UITableView id=rows offset 0,0>0,1844 content 370x2240"
        } else {
            reachedEdgeOnLastSwipe = true
            lastActionNote = FTSwipeDirection.inAppSwipeWithoutRoomNote(ended: list ? "UITableView id=rows" : nil,
                                                                        candidates: "UIScrollView id=tags")
        }
    }
    func swipe(_ direction: FTSwipeDirection) async throws { try await swipe(direction, intent: .gesture, path: nil) }
    func snapshot() async throws -> SnapshotResponse {
        let first = list && swipes > 0 ? 41 : 1
        return SnapshotResponse(
            sessionBundleID: nil, screen: FTRect(x: 0, y: 0, width: 400, height: 800),
            elements: (0..<5).map { i in
                ElementInfo(ref: i + 1, type: "staticText", identifier: "row_\(first + i)", label: "行 \(first + i)", value: nil,
                            placeholder: nil, enabled: true, frame: FTRect(x: 0, y: Double(100 + i * 60), width: 400, height: 50),
                            depth: 1)
            }, truncatedCount: 0)
    }
    func status() async throws -> StatusResponse {
        StatusResponse(ready: true, device: "fake", osVersion: "-", sessionBundleID: nil)
    }
    func install(packagePath: String) async throws -> String? { nil }
    func uninstall(bundleID: String) async throws {}
    func launch(bundleID: String) async throws {}
    func isAppForeground(bundleID: String) async throws -> Bool { true }
    func tap(ref: Int) async throws {}
    func tap(x: Double, y: Double) async throws {}
    func type(ref: Int?, text: String) async throws {}
    func press(ref: Int, duration: Double) async throws {}
    func screenshot() async throws -> Data { Data() }
    func terminate() async throws {}
}

final class EdgeSwipeNoteTests: XCTestCase {
    private func run(_ driver: EdgeSendingDriver, direction: String) async -> StepOutcome {
        await StepExecutor(driver: driver, primaryCaptureOmitsSystemUI: true, isAndroid: false, tunables: RunTunables())
            .execute(FlowStep(action: "scrollToEdge", direction: direction, maxSwipes: 20))
    }

    func testReachingTheEndLeavesNoSwipeNoteOnTheStep() async {
        for direction in ["up", "down"] {
            let driver = EdgeSendingDriver(list: true)
            let outcome = await run(driver, direction: direction)
            XCTAssertTrue(outcome.status.isSuccess, "\(outcome.status)")
            XCTAssertGreaterThan(driver.swipes, 1, "端の確かめの払いを通っていない")
            XCTAssertFalse(outcome.driverFallback?.contains("in-app swipe") == true, outcome.driverFallback ?? "")
            let trace = outcome.trace.flatMap { $0.facts.values }.joined(separator: "\n")
            XCTAssertTrue(trace.contains("in-app swipe at the end"), "足跡には残す: \(trace)")
        }
    }

    func testASendNoScrollViewTakesKeepsItsNote() async {
        for direction in ["up", "down"] {
            let outcome = await run(EdgeSendingDriver(list: false), direction: direction)
            XCTAssertTrue(outcome.driverFallback?.contains("no scroll view takes this path") == true, outcome.driverFallback ?? "nil")
        }
    }
}
