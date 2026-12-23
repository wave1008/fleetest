// `id=2` の形の指定が条件として読まれて解けず、画面にはその文字がある回: 失敗は `text=` を案内し、「無い」で通った検証は注記だけ

import XCTest
@testable import FTCore

final class SelectorTextOnScreenTests: XCTestCase {

    private final class Driver: AppDriver, @unchecked Sendable {
        var label = "id=2"
        func status() async throws -> StatusResponse {
            StatusResponse(ready: true, device: "-", osVersion: "-", sessionBundleID: nil)
        }
        func install(packagePath: String) async throws -> String? { nil }
        func uninstall(bundleID: String) async throws {}
        func launch(bundleID: String) async throws {}
        func isAppForeground(bundleID: String) async throws -> Bool { true }
        func snapshot() async throws -> SnapshotResponse {
            SnapshotResponse(sessionBundleID: nil, screen: FTRect(x: 0, y: 0, width: 400, height: 800),
                             elements: [ElementInfo(ref: 1, type: "staticText", identifier: "txt", label: label, value: nil,
                                                    placeholder: nil, enabled: true,
                                                    frame: FTRect(x: 10, y: 100, width: 100, height: 30), depth: 0)],
                             truncatedCount: 0)
        }
        func tap(ref: Int) async throws {}
        func tap(x: Double, y: Double) async throws {}
        func type(ref: Int?, text: String) async throws {}
        func swipe(_ direction: FTSwipeDirection) async throws {}
        func press(ref: Int, duration: Double) async throws {}
        func screenshot() async throws -> Data { Data() }
        func terminate() async throws {}
    }

    private func run(_ step: FlowStep, label: String = "id=2") async -> StepOutcome {
        let driver = Driver()
        driver.label = label
        let executor = StepExecutor(driver: driver, occlusionOCRMode: .off, isAndroid: false, tunables: RunTunables())
        executor.presenceOCRMode = .off
        var step = step
        step.occlusionGuard = false
        return await executor.execute(step)
    }

    private static let selector = FTSelector.parse("id=2").primary

    func testFailuresPointAtTheTextForm() async {
        for step in [FlowStep(assert: "exists", locator: Self.selector, timeout: 0.1),
                     FlowStep(action: "tap", locator: Self.selector, timeout: 0.1)] {
            let outcome = await run(step)
            guard case .failed(let message) = outcome.status else { XCTFail("\(outcome.status)"); continue }
            XCTAssertTrue(message.contains("write text=id=2"), message)
            let other = await run(step, label: "別の文字")
            guard case .failed(let plain) = other.status else { XCTFail("\(other.status)"); continue }
            XCTAssertFalse(plain.contains("text=id=2"), plain)
        }
    }

    func testAbsenceThatPassesIsNotedAndStaysGreen() async {
        for step in [FlowStep(assert: "notExists", locator: Self.selector, timeout: 0.1),
                     FlowStep(assert: "count", locator: Self.selector, timeout: 0.1, expectedCount: 0)] {
            let outcome = await run(step)
            guard case .passed = outcome.status else { XCTFail("\(outcome.status)"); continue }
            XCTAssertTrue(outcome.notes.contains(.selectorTextOnScreen), "\(outcome.notes)")
            let other = await run(step, label: "別の文字")
            XCTAssertFalse(other.notes.contains(.selectorTextOnScreen), "\(other.notes)")
        }
    }
}
