// アプリの木が空でシステムの UI を待った事実があるとき、3つの失敗文(閉じている途中・木から消えた・木が未構築)が
// 「前面のシステムの UI(アプリの外)の下で木が空」に揃うこと。事実が無ければ従来の文のまま。
// 注記が無くても、in-app の木が空でアプリの XCUITest の木に要素があれば、XCUITest が読んだ物を名指す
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
        let plain = StepExecutor.emptyTreeAbsenceMessage("absence", step: step, last: tree(), inFront: nil)
        XCTAssertTrue(plain.contains("not built yet"), plain)
        let text = StepExecutor.emptyTreeAbsenceMessage("absence", step: step, last: tree(), systemUIWaited: true, inFront: nil)
        XCTAssertTrue(text.contains("system UI in front of the app"), text)
        XCTAssertFalse(text.contains("not built yet"), text)
    }

    func testVanishedAfterSeenFailureNamesTheSystemUIOnlyAfterWaitingForIt() async {
        let executor = StepExecutor(driver: NoSystemUIDriver(), isAndroid: false, tunables: RunTunables())
        func text(_ status: StepResult.Status) -> String {
            guard case .failed(let t) = status else { XCTFail("failed を期待"); return "" }
            return t
        }
        let before = text(await executor.vanishedAfterSeenFailure(step, subject: "text", lastActual: "a", lastSnapshot: tree()))
        XCTAssertTrue(before.contains("and then left it"), before)
        executor.noteCodesThisStep.insert(.waitedForSystemUI)
        let after = text(await executor.vanishedAfterSeenFailure(step, subject: "text", lastActual: "a", lastSnapshot: tree()))
        XCTAssertTrue(after.contains("system UI in front of the app"), after)
        XCTAssertFalse(after.contains("and then left it"), after)
    }

    // MARK: XCUITest の木の照会(注記が無くても、in-app の木が空で XCUITest の木に要素があれば言う)

    private func picker() -> SnapshotResponse {
        func el(_ ref: Int, _ type: String, _ id: String?, _ label: String?) -> ElementInfo {
            ElementInfo(ref: ref, type: type, identifier: id, label: label, value: nil, placeholder: nil,
                        enabled: true, frame: FTRect(x: 0, y: 78, width: 402, height: 96), depth: 1)
        }
        return tree(elements: [el(1, "other", nil, nil), el(2, "navigationBar", "写真", nil), el(3, "button", "Cancel", "キャンセル"),
                               el(4, "button", nil, "完了")])
    }

    func testXCUITestReadsInFrontNeedsAnEmptyInAppTreeAndANonEmptyXCUITestTree() {
        XCTAssertTrue(SystemUIOverEmptyTree.xcuitestReadsInFront(inApp: tree(), xcuitest: picker()))
        XCTAssertFalse(SystemUIOverEmptyTree.xcuitestReadsInFront(inApp: tree(), xcuitest: tree()), "両方空")
        XCTAssertFalse(SystemUIOverEmptyTree.xcuitestReadsInFront(inApp: picker(), xcuitest: picker()), "in-app の木に要素がある")
        XCTAssertFalse(SystemUIOverEmptyTree.xcuitestReadsInFront(inApp: nil, xcuitest: picker()))
        XCTAssertFalse(SystemUIOverEmptyTree.xcuitestReadsInFront(inApp: tree(), xcuitest: nil))
        let fact = SystemUIOverEmptyTree.xcuitestFact(picker())
        XCTAssertTrue(fact.contains("XCUITest reads 4 element(s) in the app (#写真, #Cancel)"), fact)
        XCTAssertFalse(fact.contains("waiting"), "待てば戻るかは言わない: \(fact)")
    }

    func testModalScopeHintAndEmptyTreeMessageNameWhatXCUITestReads() throws {
        let hint = try XCTUnwrap(StepExecutor.modalScopeHint(tree(scope: true), inFront: picker()))
        XCTAssertTrue(hint.contains("XCUITest reads 4 element(s)"), hint)
        XCTAssertFalse(hint.contains("still closing"), hint)
        // 注記の言い分が先(アプリの外と言える)
        let waited = try XCTUnwrap(StepExecutor.modalScopeHint(tree(scope: true), systemUIWaited: true, inFront: picker()))
        XCTAssertTrue(waited.contains("system UI in front of the app"), waited)
        let text = StepExecutor.emptyTreeAbsenceMessage("absence", step: step, last: tree(), inFront: picker())
        XCTAssertTrue(text.contains("XCUITest reads 4 element(s)"), text)
        XCTAssertFalse(text.contains("not built yet"), text)
        // XCUITest の木も空なら従来の文
        let both = StepExecutor.emptyTreeAbsenceMessage("absence", step: step, last: tree(), inFront: tree())
        XCTAssertTrue(both.contains("not built yet"), both)
    }

    /// 実行機の経路: 登録の手が押したのは前のステップ(注記なし)で、in-app の木が空・XCUITest の木に選択シート
    func testVanishedAfterSeenFailureConsultsTheXCUITestTree() async {
        let xcuitest = TreeDriver(tree: picker())
        let executor = StepExecutor(driver: NoSystemUIDriver(), typeDriver: xcuitest, isAndroid: false, tunables: RunTunables())
        executor.launchedBundleID = "app"
        guard case .failed(let text) = await executor.vanishedAfterSeenFailure(step, subject: "text", lastActual: "a", lastSnapshot: tree()) else {
            return XCTFail("failed を期待")
        }
        XCTAssertTrue(text.contains("XCUITest reads 4 element(s) in the app"), text)
        XCTAssertFalse(text.contains("and then left it"), text)
        // in-app の木に要素があれば照会しない(従来の文)
        let full = tree(elements: picker().elements)
        guard case .failed(let plain) = await executor.vanishedAfterSeenFailure(step, subject: "text", lastActual: "a", lastSnapshot: full) else {
            return XCTFail("failed を期待")
        }
        XCTAssertTrue(plain.contains("and then left it"), plain)
    }

    /// 照会の後に in-app を読み直して組み上がっていたら(期限の時点は組み上がり途中だった)「覆っている」と言わない
    func testInAppTreeBuiltDuringTheConsultIsNotCalledCovered() async {
        let executor = StepExecutor(driver: TreeDriver(tree: picker()), typeDriver: TreeDriver(tree: picker()), isAndroid: false, tunables: RunTunables())
        executor.launchedBundleID = "app"
        let inFront = await executor.xcuitestTreeInFrontOfEmptyTree(tree())
        XCTAssertNil(inFront)
        XCTAssertNil(SystemUIOverEmptyTree.emptyTreeClause(inApp: tree(), xcuitest: inFront))
        XCTAssertTrue(SystemUIOverEmptyTree.emptyTreeClause(inApp: tree(), xcuitest: picker())?.contains("XCUITest reads 4 element(s) in the app") == true)
    }

    /// 照会の木が読めなかったとき、DR-199 の照会の率を数える注記 `xcuitestTreeUnread` を残さない
    func testFailedConsultLeavesNoUnreadNote() async {
        let executor = StepExecutor(driver: NoSystemUIDriver(), typeDriver: ThrowingDriver(), isAndroid: false, tunables: RunTunables())
        executor.launchedBundleID = "app"
        let inFront = await executor.xcuitestTreeInFrontOfEmptyTree(tree())
        XCTAssertNil(inFront)
        XCTAssertFalse(executor.noteCodesThisStep.contains(.xcuitestTreeUnread))
    }

    private final class ThrowingDriver: AppDriver, @unchecked Sendable {
        // 不変条件: 状態を持たない。前面の確認だけ投げる
        struct Unanswered: Error {}
        func status() async throws -> StatusResponse {
            StatusResponse(ready: true, device: "fake", osVersion: "-", sessionBundleID: nil)
        }
        func install(packagePath: String) async throws -> String? { nil }
        func uninstall(bundleID: String) async throws {}
        func isAppForeground(bundleID: String) async throws -> Bool { throw Unanswered() }
        func launch(bundleID: String) async throws {}
        func snapshot() async throws -> SnapshotResponse { throw Unanswered() }
        func tap(ref: Int) async throws {}
        func tap(x: Double, y: Double) async throws {}
        func type(ref: Int?, text: String) async throws {}
        func press(ref: Int, duration: Double) async throws {}
        func swipe(_ direction: FTSwipeDirection) async throws {}
        func screenshot() async throws -> Data { Data() }
        func terminate() async throws {}
    }

    private final class TreeDriver: AppDriver, @unchecked Sendable {
        // 不変条件: 木は生成時に固定・書き換えない
        let tree: SnapshotResponse
        init(tree: SnapshotResponse) { self.tree = tree }
        func status() async throws -> StatusResponse {
            StatusResponse(ready: true, device: "fake", osVersion: "-", sessionBundleID: nil)
        }
        func install(packagePath: String) async throws -> String? { nil }
        func uninstall(bundleID: String) async throws {}
        func isAppForeground(bundleID: String) async throws -> Bool { true }
        func launch(bundleID: String) async throws {}
        func snapshot() async throws -> SnapshotResponse { tree }
        func tap(ref: Int) async throws {}
        func tap(x: Double, y: Double) async throws {}
        func type(ref: Int?, text: String) async throws {}
        func press(ref: Int, duration: Double) async throws {}
        func swipe(_ direction: FTSwipeDirection) async throws {}
        func screenshot() async throws -> Data { Data() }
        func terminate() async throws {}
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
