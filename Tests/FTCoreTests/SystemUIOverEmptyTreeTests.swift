// アプリの木が空でシステムの UI を待った事実があるとき、3つの失敗文(閉じている途中・木から消えた・木が未構築)が
// 「前面のシステムの UI(アプリの外)の下で木が空」に揃うこと。事実が無ければ従来の文のまま
import XCTest
import FTTestSupport
@testable import FTCore

final class SystemUIOverEmptyTreeTests: XCTestCase {
    private func tree(elements: [ElementInfo] = [], scope: Bool = false) -> SnapshotResponse {
        SnapshotResponse(sessionBundleID: "app", screen: FTRect(x: 0, y: 0, width: 402, height: 874), elements: elements, truncatedCount: 0,
                         modalScope: scope ? ModalScopeCover(droppedCount: 3, frames: [FTRect(x: 0, y: 300, width: 402, height: 574)]) : nil)
    }

    private let step = FlowStep(assert: "notExists", locator: FlowLocator(id: "x"))

    func testAppliesOnlyWhenTheTreeIsEmptyAndSystemUIWasWaitedFor() {
        let full = tree(elements: [ElementInfo(ref: 1, type: "button", identifier: "a", label: nil, value: nil, placeholder: nil,
                                               enabled: true, frame: FTRect(x: 0, y: 0, width: 10, height: 10), depth: 1)])
        XCTAssertTrue(SystemUIOverEmptyTree.applies(tree(), waitedForSystemUI: true))
        XCTAssertFalse(SystemUIOverEmptyTree.applies(tree(), waitedForSystemUI: false))
        XCTAssertFalse(SystemUIOverEmptyTree.applies(full, waitedForSystemUI: true))
        XCTAssertFalse(SystemUIOverEmptyTree.applies(nil, waitedForSystemUI: true))
    }

    func testModalScopeHintNamesTheSystemUIInsteadOfAClosingMenu() throws {
        let plain = try XCTUnwrap(StepExecutor.modalScopeHint(tree(scope: true)))
        XCTAssertTrue(plain.contains("still closing"), plain)
        let hint = try XCTUnwrap(StepExecutor.modalScopeHint(tree(scope: true), systemUIWaited: true))
        XCTAssertTrue(hint.contains("system UI in front of the app"), hint)
        XCTAssertFalse(hint.contains("still closing"), hint)
    }

    func testEmptyTreeAbsenceMessageNamesTheSystemUI() {
        let plain = StepExecutor.emptyTreeAbsenceMessage("absence", step: step, last: tree())
        XCTAssertTrue(plain.contains("not built yet"), plain)
        let text = StepExecutor.emptyTreeAbsenceMessage("absence", step: step, last: tree(), systemUIWaited: true)
        XCTAssertTrue(text.contains("system UI in front of the app"), text)
        XCTAssertFalse(text.contains("not built yet"), text)
    }

    func testVanishedAfterSeenFailureNamesTheSystemUIOnlyAfterWaitingForIt() {
        let executor = StepExecutor(driver: NoSystemUIDriver(), isAndroid: false, tunables: RunTunables())
        func text(_ status: StepResult.Status) -> String {
            guard case .failed(let t) = status else { XCTFail("failed を期待"); return "" }
            return t
        }
        let before = text(executor.vanishedAfterSeenFailure(step, subject: "text", lastActual: "a", lastSnapshot: tree()))
        XCTAssertTrue(before.contains("and then left it"), before)
        executor.noteCodesThisStep.insert(.waitedForSystemUI)
        let after = text(executor.vanishedAfterSeenFailure(step, subject: "text", lastActual: "a", lastSnapshot: tree()))
        XCTAssertTrue(after.contains("system UI in front of the app"), after)
        XCTAssertFalse(after.contains("and then left it"), after)
    }

    private final class NoSystemUIDriver: AppDriver, @unchecked Sendable {
        // 不変条件: 状態を持たない
        func status() async throws -> StatusResponse {
            StatusResponse(ready: true, device: "fake", osVersion: "-", sessionBundleID: nil)
        }
        func install(packagePath: String) async throws -> String? { nil }
        func uninstall(bundleID: String) async throws {}
        func isAppForeground(bundleID: String) async throws -> Bool { true }
        func launch(bundleID: String) async throws {}
        func snapshot() async throws -> SnapshotResponse {
            SnapshotResponse(sessionBundleID: nil, screen: FTRect(x: 0, y: 0, width: 402, height: 874), elements: [], truncatedCount: 0)
        }
        func tap(ref: Int) async throws {}
        func tap(x: Double, y: Double) async throws {}
        func type(ref: Int?, text: String) async throws {}
        func press(ref: Int, duration: Double) async throws {}
        func swipe(_ direction: FTSwipeDirection) async throws {}
        func screenshot() async throws -> Data { Data() }
        func terminate() async throws {}
    }
}
