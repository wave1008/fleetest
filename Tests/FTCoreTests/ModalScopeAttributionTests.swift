// in-app が「accessibilityViewIsModal の外を木から外した」と申告した木では、対象が無い理由をキーボードに帰属せず、
// キーボードを閉じる tap も撃たない。

import XCTest
import FTTestSupport
@testable import FTCore

final class ModalScopeAttributionTests: XCTestCase {
    private func source(_ path: String) throws -> String {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        if path == "Sources/FTCore/StepExecutor+Actions.swift" { return try SplitSource.read(path, root: root) }
        return try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)
    }

    private func snapshot(scope: ModalScopeCover?, keyboard: Bool = true) -> SnapshotResponse {
        SnapshotResponse(sessionBundleID: "app", screen: FTRect(x: 0, y: 0, width: 402, height: 874),
                         elements: [], truncatedCount: 0, keyboardShown: keyboard,
                         keyboardFrame: keyboard ? FTRect(x: 0, y: 600, width: 402, height: 274) : nil, modalScope: scope)
    }

    func testHintNamesTheModalAndDoesNotSuggestWaitingOrKeyboard() throws {
        var withContent = snapshot(scope: ModalScopeCover(
            droppedCount: 3, frames: [FTRect(x: 20, y: 300, width: 362, height: 200)]))
        withContent.elements = [ElementInfo(ref: 1, type: "button", identifier: "btn_ok", label: "OK", value: nil, placeholder: nil,
                                            enabled: true, frame: FTRect(x: 40, y: 420, width: 100, height: 44), depth: 2)]
        let hint = try XCTUnwrap(StepExecutor.modalScopeHint(withContent))
        XCTAssertTrue(hint.contains("(20,300 362x200)"))
        XCTAssertTrue(hint.contains("3 element group(s)"))
        XCTAssertTrue(hint.contains("close the modal"))
        XCTAssertTrue(hint.contains("waiting will not bring"))
        XCTAssertFalse(hint.lowercased().contains("hidekeyboard"))
    }

    /// 木が 0 要素のときは「閉じろ・待っても戻らない」と言わない(実測: メニューを閉じる間の約 1.2 秒だけこの形で、その後は申告ごと消えた)
    func testHintOnAnEmptyTreeDoesNotClaimWaitingWillNotHelp() throws {
        let hint = try XCTUnwrap(StepExecutor.modalScopeHint(snapshot(scope: ModalScopeCover(
            droppedCount: 3, frames: [FTRect(x: 0, y: 0, width: 402, height: 874)]))))
        XCTAssertTrue(hint.contains("0 elements"), hint)
        XCTAssertTrue(hint.contains("3 element group(s)"), hint)
        XCTAssertFalse(hint.contains("waiting will not bring"), hint)
        XCTAssertFalse(hint.contains("close the modal"), hint)
    }

    /// 既定の探し直し(約 0.7 秒)の間ずっと木が 0 要素でも、既定の待ちの上限までは読み直して押す(実測の形:
    /// 項目を選んだ後の約 1.1〜1.3 秒は 0 要素 + modalScope、その後に木が戻る)
    func testDefaultRetryKeepsReadingWhileTheTreeIsEmpty() async {
        let target = ElementInfo(ref: 7, type: "button", identifier: "btn_open_menu", label: "メニューを開く", value: nil,
                                 placeholder: nil, enabled: true, frame: FTRect(x: 16, y: 200, width: 200, height: 44), depth: 2)
        let driver = EmptyThenTreeDriver(emptyFor: .milliseconds(1300), filled: [target],
                                         modal: ModalScopeCover(droppedCount: 3, frames: [FTRect(x: 0, y: 0, width: 402, height: 874)]))
        let outcome = await StepExecutor(driver: driver, isAndroid: false, tunables: RunTunables(defaultTimeout: 10))
            .execute(FlowStep(action: "tap", locator: FlowLocator(id: "btn_open_menu")))
        if case .failed(let text) = outcome.status { XCTFail(text) }
        XCTAssertEqual(driver.tappedRefs.value, [7])
    }

    /// 上限まで空のままなら押さずに失敗する(空の木を「押せた」にしない)
    func testDefaultRetryGivesUpAtTheDefaultTimeoutWhenTheTreeStaysEmpty() async {
        let driver = EmptyThenTreeDriver(emptyFor: .seconds(60), filled: [], modal: nil)
        let clock = ContinuousClock()
        let start = clock.now
        let outcome = await StepExecutor(driver: driver, isAndroid: false, tunables: RunTunables(defaultTimeout: 1.5))
            .execute(FlowStep(action: "tap", locator: FlowLocator(id: "btn_open_menu")))
        guard case .failed(let text) = outcome.status else { return XCTFail("failed を期待: \(outcome.status)") }
        // 上限まで空なら「待て」と言わず、要素が0個だった事実を言う
        XCTAssertTrue(text.contains("0 elements at every read"), text)
        XCTAssertFalse(text.contains("add waitSeconds"), text)
        let elapsed = clock.now - start
        XCTAssertGreaterThanOrEqual(elapsed, .milliseconds(1400))
        // 上限(1.5 秒)で打ち切る: 既定の探し直し約 0.7 秒 + 上限 1.5 秒 + 撮影と backoff の端数。並列のテストの負荷に余裕を取って 10 秒
        // (打ち切りが外れると 60 秒の空の窓まで読み続けるので、この余裕でも外れは見分けられる)
        XCTAssertLessThan(elapsed, .seconds(10))
        XCTAssertEqual(driver.tappedRefs.value, [])
    }

    /// inapp-boost: in-app の木が空でも、XCUITest の木で解ける対象は待たずにそちらで押す(空の木の待ちは切り替えの後ろ)
    func testEmptyInAppTreeDoesNotDelayTheXCUITestFallback() async {
        let alertButton = ElementInfo(ref: 3, type: "button", identifier: nil, label: "許可", value: nil, placeholder: nil,
                                      enabled: true, frame: FTRect(x: 100, y: 500, width: 200, height: 44), depth: 2)
        let inApp = EmptyThenTreeDriver(emptyFor: .seconds(60), filled: [], modal: nil)
        let xcuitest = EmptyThenTreeDriver(emptyFor: .zero, filled: [alertButton], modal: nil)
        let clock = ContinuousClock()
        let start = clock.now
        let outcome = await StepExecutor(driver: inApp, fallbackDriver: xcuitest, isAndroid: false,
                                         tunables: RunTunables(defaultTimeout: 30))
            .execute(FlowStep(action: "tap", locator: FlowLocator(label: "許可")))
        if case .failed(let text) = outcome.status { XCTFail(text) }
        XCTAssertEqual(xcuitest.tappedRefs.value, [3])
        // 空の木の待ち(30 秒)を払っていない。既定の探し直し約 0.7 秒 + 端数に、並列のテストの負荷の余裕を取って 10 秒
        XCTAssertLessThan(clock.now - start, .seconds(10))
    }

    private final class EmptyThenTreeDriver: AppDriver, @unchecked Sendable {
        // 不変条件: 可変の状態は LockedValue の中だけ
        let started = ContinuousClock.now
        let emptyFor: Duration
        let filled: [ElementInfo]
        let modal: ModalScopeCover?
        let tappedRefs = LockedValue<[Int]>([])
        init(emptyFor: Duration, filled: [ElementInfo], modal: ModalScopeCover?) {
            self.emptyFor = emptyFor; self.filled = filled; self.modal = modal
        }
        func status() async throws -> StatusResponse {
            StatusResponse(ready: true, device: "fake", osVersion: "-", sessionBundleID: nil)
        }
        func install(packagePath: String) async throws -> String? { nil }
        func uninstall(bundleID: String) async throws {}
        func isAppForeground(bundleID: String) async throws -> Bool { true }
        func launch(bundleID: String) async throws {}
        func snapshot() async throws -> SnapshotResponse {
            let empty = ContinuousClock.now - started < emptyFor
            return SnapshotResponse(sessionBundleID: "app", screen: FTRect(x: 0, y: 0, width: 402, height: 874),
                                    elements: empty ? [] : filled, truncatedCount: 0, modalScope: empty ? modal : nil)
        }
        func tap(ref: Int) async throws { tappedRefs.withLock { $0.append(ref) } }
        func tap(x: Double, y: Double) async throws {}
        func type(ref: Int?, text: String) async throws {}
        func swipe(_ direction: FTSwipeDirection) async throws {}
        func press(ref: Int, duration: Double) async throws {}
        func screenshot() async throws -> Data { Data() }
        func terminate() async throws {}
    }

    func testNoHintWithoutTheReport() {
        XCTAssertNil(StepExecutor.modalScopeHint(snapshot(scope: nil)))
        XCTAssertNil(StepExecutor.modalScopeHint(snapshot(scope: ModalScopeCover(droppedCount: 0, frames: []))))
        XCTAssertFalse(ModalCoverGeometry.hasModalScope(snapshot(scope: nil)))
        XCTAssertTrue(ModalCoverGeometry.hasModalScope(snapshot(scope: ModalScopeCover(droppedCount: 1, frames: []))))
    }

    func testWireShapeRoundTrips() throws {
        let scope = ModalScopeCover(droppedCount: 2, frames: [FTRect(x: 0, y: 100, width: 402, height: 300)])
        let data = try JSONEncoder().encode(snapshot(scope: scope))
        XCTAssertEqual(try JSONDecoder().decode(SnapshotResponse.self, from: data).modalScope, scope)
    }

    /// 閉じる tap の入口はモーダルの申告で断る(キーボードが出ていても撃たない)
    func testKeyboardCloseEntryIsSkippedWhenModalIsReported() throws {
        let src = try source("Sources/FTCore/StepExecutor+TypeClear.swift")
        let entry = try XCTUnwrap(src.range(of: "func resolveAfterClosingKeyboard("))
        let head = String(src[entry.upperBound...].prefix(900))
        let modal = try XCTUnwrap(head.range(of: "guard !ModalCoverGeometry.hasModalScope(snapshot),"))
        let kb = try XCTUnwrap(head.range(of: "PreFireGuard.keyboardSensitiveActions.contains(action)"))
        XCTAssertLessThan(modal.lowerBound, kb.lowerBound)
    }

    func testFailureMessageDropsKeyboardClauseUnderModal() throws {
        let src = try source("Sources/FTCore/StepExecutor+Actions.swift")
        XCTAssertTrue(src.contains("keyboardClause = ModalCoverGeometry.hasModalScope(snapshot) || !KeyboardGeometry.mayExplainMissing(step, snapshot, keyboardFree: lastKeyboardFreeSnapshot)"))
        XCTAssertTrue(src.contains("? \"\" : Self.keyboardResizedHint(snapshot)"))
    }

    /// モーダルの中に送れる一覧があれば、tap の「解決できない」はモーダルを名指したうえで送りの案内も言う
    /// (対象はモーダルの裏でなく中の送りの先にありうる。待ちの案内は言わない。56周目 iultra F1 = E2EX-iOS のボトムシート)
    func testTapMissUnderModalKeepsScrollAdviceWhenAListIsInTheModal() async {
        let list = ElementInfo(ref: 1, type: "collectionView", identifier: "list_sheet", label: nil, value: nil, placeholder: nil,
                               enabled: true, frame: FTRect(x: 0, y: 300, width: 402, height: 574), depth: 3, scrollable: true)
        let row = ElementInfo(ref: 2, type: "staticText", identifier: "row_sheet_00", label: "シート行 00", value: nil,
                              placeholder: nil, enabled: true, frame: FTRect(x: 0, y: 300, width: 402, height: 44), depth: 4)
        let modal = ModalScopeCover(droppedCount: 1, frames: [FTRect(x: 0, y: 0, width: 402, height: 874)])
        // 実物のシートの一覧は下端の行が容器の縁をまたぐ(送れる中身がある)
        let lastRow = ElementInfo(ref: 3, type: "staticText", identifier: "row_sheet_12", label: "シート行 12", value: nil,
                                  placeholder: nil, enabled: true, frame: FTRect(x: 0, y: 850, width: 402, height: 44), depth: 4)
        let withList = await tapMissReason(elements: [list, row, lastRow], modal: modal)
        XCTAssertTrue(withList.contains("close the modal"), withList)
        XCTAssertTrue(withList.contains("add scroll:"), withList)
        XCTAssertFalse(withList.contains("add waitSeconds"), withList)
        // 一覧が無ければ従来どおりモーダルの案内だけ
        let withoutList = await tapMissReason(elements: [row], modal: modal)
        XCTAssertTrue(withoutList.contains("close the modal"), withoutList)
        XCTAssertFalse(withoutList.contains("add scroll:"), withoutList)
    }

    /// モーダルの中でも、スコープの容器に中身が無いことは言う(閉じろ・送れに従っても直らない)。
    /// 57周目 im4・imax・alocal: シートの中で葉の見出しを容器にした tap が「モーダルを閉じろ」だけを言った
    func testTapMissUnderModalStillSaysTheScopeContainerHasNothingUnderIt() async {
        let title = ElementInfo(ref: 1, type: "staticText", identifier: "txt_sheet_title", label: "シート", value: nil,
                                placeholder: nil, enabled: true, frame: FTRect(x: 0, y: 300, width: 200, height: 20), depth: 3,
                                keptDepth: 1)
        let option = ElementInfo(ref: 2, type: "button", identifier: "btn_sheet_opt_2", label: "選択肢 2", value: nil,
                                 placeholder: nil, enabled: true, frame: FTRect(x: 0, y: 340, width: 402, height: 44), depth: 4,
                                 keptDepth: 1)
        let modal = ModalScopeCover(droppedCount: 1, frames: [FTRect(x: 0, y: 0, width: 402, height: 874)])
        var locator = FlowLocator(id: "btn_sheet_opt_2")
        locator.scope = [FlowLocator(id: "txt_sheet_title")]
        let reason = await tapMissReason(elements: [title, option], modal: modal, locator: locator)
        XCTAssertTrue(reason.contains("the scope's container #txt_sheet_title"), reason)
        XCTAssertTrue(reason.contains("has nothing under it"), reason)
        XCTAssertFalse(reason.contains("close the modal"), reason)
        XCTAssertFalse(reason.contains("add scroll:"), reason)
        // 検証(exist)も同じ順で理由を1つだけ言う
        let assertion = await tapMissReason(elements: [title, option], modal: modal, locator: locator, assert: "exists")
        XCTAssertTrue(assertion.contains("element not found"), assertion)
        XCTAssertTrue(assertion.contains("has nothing under it"), assertion)
        XCTAssertFalse(assertion.contains("close the modal"), assertion)
        // 容器に中身があれば、検証でも従来どおりモーダルの案内
        let ordinary = await tapMissReason(elements: [title, option], modal: modal, assert: "exists")
        XCTAssertTrue(ordinary.contains("close the modal"), ordinary)
    }

    private func tapMissReason(elements: [ElementInfo], modal: ModalScopeCover,
                               locator: FlowLocator = FlowLocator(id: "row_sheet_28"), assert: String? = nil) async -> String {
        let driver = ModalDriver(snapshot: SnapshotResponse(
            sessionBundleID: "app", screen: FTRect(x: 0, y: 0, width: 402, height: 874), elements: elements,
            truncatedCount: 0, modalScope: modal))
        let outcome = await StepExecutor(driver: driver, isAndroid: false, tunables: RunTunables())
            .execute(assert.map { FlowStep(assert: $0, locator: locator, timeout: 0.2) }
                     ?? FlowStep(action: "tap", locator: locator, timeout: 0.2))
        if case .failed(let text) = outcome.status { return text }
        XCTFail("failed を期待: \(outcome.status)")
        return ""
    }

    private final class ModalDriver: AppDriver {
        let fixed: SnapshotResponse
        init(snapshot: SnapshotResponse) { fixed = snapshot }
        func status() async throws -> StatusResponse {
            StatusResponse(ready: true, device: "fake", osVersion: "-", sessionBundleID: nil)
        }
        func install(packagePath: String) async throws -> String? { nil }
        func uninstall(bundleID: String) async throws {}
        func isAppForeground(bundleID: String) async throws -> Bool { true }
        func launch(bundleID: String) async throws {}
        func snapshot() async throws -> SnapshotResponse { fixed }
        func tap(ref: Int) async throws {}
        func tap(x: Double, y: Double) async throws {}
        func type(ref: Int?, text: String) async throws {}
        func swipe(_ direction: FTSwipeDirection) async throws {}
        func press(ref: Int, duration: Double) async throws {}
        func screenshot() async throws -> Data { Data() }
        func terminate() async throws {}
    }

    func testInAppReportsTheDroppedSiblingsAndBridgeVersionIsBumped() throws {
        let snap = try source("InAppBridge/Sources/InAppSnapshot.swift")
        XCTAssertTrue(snap.contains("tally.recordModal(dropped: dropped"))
        XCTAssertTrue(snap.contains("modalScope: tally.modalResult"))
        let bridge = try source("InAppBridge/Sources/InAppBridge.swift")
        XCTAssertTrue(bridge.contains("modalScope: base.modalScope"))
        XCTAssertGreaterThanOrEqual(BridgeAPI.bridgeProtocolVersion, 278)
    }
}
