// モーダルと手前の窓の両方の申告がある木では、手前の窓を先に言いモーダルは条件付きで続ける。破ると: 手前の窓が落とした
// 要素をモーダルのせいにする

import XCTest
@testable import FTCore

final class WindowBeforeModalHintTests: XCTestCase {
    private final class CoveredDriver: AppDriver, @unchecked Sendable {
        let tree: SnapshotResponse
        init(_ tree: SnapshotResponse) { self.tree = tree }
        func status() async throws -> StatusResponse {
            StatusResponse(ready: true, device: "-", osVersion: "-", sessionBundleID: nil, orientation: nil)
        }
        func install(packagePath: String) async throws -> String? { nil }
        func uninstall(bundleID: String) async throws {}
        func launch(bundleID: String) async throws {}
        func isAppForeground(bundleID: String) async throws -> Bool { true }
        func snapshot() async throws -> SnapshotResponse { tree }
        func tap(ref: Int) async throws {}
        func tap(x: Double, y: Double) async throws {}
        func type(ref: Int?, text: String) async throws {}
        func swipe(_ direction: FTSwipeDirection) async throws {}
        func press(ref: Int, duration: Double) async throws {}
        func screenshot() async throws -> Data { Data() }
        func terminate() async throws {}
    }

    private func tree(modal: Bool, window: Bool) -> SnapshotResponse {
        var tree = SnapshotResponse(
            sessionBundleID: "app", screen: FTRect(x: 0, y: 0, width: 402, height: 874),
            elements: [ElementInfo(ref: 1, type: "staticText", identifier: "title", label: "別の窓", value: nil,
                                   placeholder: nil, enabled: true, frame: FTRect(x: 20, y: 80, width: 200, height: 20), depth: 0)],
            truncatedCount: 0,
            coveredByFrontWindow: window
                ? FrontWindowCover(droppedCount: 7, frames: [FTRect(x: 0, y: 0, width: 402, height: 874)]) : nil)
        if modal { tree.modalScope = ModalScopeCover(droppedCount: 3, frames: [FTRect(x: 41, y: 388, width: 320, height: 126)]) }
        return tree
    }

    private func assertWindowFirst(_ text: String, file: StaticString = #filePath, line: UInt = #line) {
        let fact = text.components(separatedBy: "\n")[0]
        guard let window = fact.range(of: "a window in front of the app"),
              let modal = fact.range(of: "a modal view or popup layer") else {
            return XCTFail(text, file: file, line: line)
        }
        XCTAssertTrue(window.lowerBound < modal.lowerBound, text, file: file, line: line)
        XCTAssertTrue(text.contains("still missing after that window is closed"), text, file: file, line: line)
        XCTAssertTrue(text.contains("Close that window"), text, file: file, line: line)
    }

    func testCoverReportNamesTheFrontWindowFirst() throws {
        assertWindowFirst(try XCTUnwrap(StepExecutor.coverReportHint(tree(modal: true, window: true))))
        let modalOnly = try XCTUnwrap(StepExecutor.coverReportHint(tree(modal: true, window: false)))
        XCTAssertFalse(modalOnly.contains("window"), modalOnly)
        XCTAssertTrue(modalOnly.contains("close the modal"), modalOnly)
        let windowOnly = try XCTUnwrap(StepExecutor.coverReportHint(tree(modal: false, window: true)))
        XCTAssertFalse(windowOnly.contains("modal view"), windowOnly)
    }

    func testUnresolvedTapNamesTheFrontWindowFirst() async {
        let executor = StepExecutor(driver: CoveredDriver(tree(modal: true, window: true)), isAndroid: false, tunables: RunTunables())
        let outcome = await executor.execute(FlowStep(action: "tap", locator: FlowLocator(id: "btn_ok"), timeout: 0))
        guard case .failed(let message) = outcome.status else { return XCTFail("\(outcome.status)") }
        assertWindowFirst(message.description)
    }
}
