// 全画面のキーボード(Android の横向きの抽出ビュー)が木を隠して要素0個のとき: 操作は要素0個の読み直しで既定の待ちを払わない・
// 不在の文はキーボードを名指す。判定は KeyboardWait.fullScreenKeyboardHidingTree(MCP の emptyTreeNote と共有)。

import XCTest
@testable import FTCore

final class FullScreenKeyboardEmptyTreeTests: XCTestCase {
    private static let screen = FTRect(x: 0, y: 0, width: 2856, height: 1280)

    private static func emptyTree(keyboardHeight: Double?) -> SnapshotResponse {
        var snap = SnapshotResponse(sessionBundleID: "app", screen: screen, elements: [], truncatedCount: 0)
        if let keyboardHeight {
            snap.keyboardFrame = FTRect(x: 0, y: screen.height - keyboardHeight, width: screen.width, height: keyboardHeight)
        }
        return snap
    }

    func testJudgmentNeedsAnEmptyTreeAndAKeyboardOverHalfTheHeight() {
        XCTAssertNotNil(KeyboardWait.fullScreenKeyboardHidingTree(Self.emptyTree(keyboardHeight: 1200)))
        XCTAssertNil(KeyboardWait.fullScreenKeyboardHidingTree(Self.emptyTree(keyboardHeight: 600)), "下端の普通のキーボード")
        XCTAssertNil(KeyboardWait.fullScreenKeyboardHidingTree(Self.emptyTree(keyboardHeight: nil)), "キーボードの申告なし")
        var withElement = Self.emptyTree(keyboardHeight: 1200)
        withElement.elements = [ElementInfo(ref: 1, type: "button", identifier: "a", label: "a", value: nil, placeholder: nil,
                                            enabled: true, frame: FTRect(x: 0, y: 0, width: 10, height: 10), depth: 1)]
        XCTAssertNil(KeyboardWait.fullScreenKeyboardHidingTree(withElement), "要素がある木")
    }

    /// 木が空でなくても、残る要素がキーボードの上の中身の無い帯だけなら全画面のキーボード(端末によって statusBarBackground の1要素が残る)
    func testInertStripAboveTheKeyboardStillCountsAsHidden() {
        var tree = Self.emptyTree(keyboardHeight: 1000)
        let kb = tree.keyboardFrame!
        tree.elements = [ElementInfo(ref: 1, type: "other", identifier: "bar", label: nil, value: nil, placeholder: nil,
                                     enabled: true, frame: FTRect(x: 0, y: 0, width: kb.width, height: kb.y), depth: 1)]
        XCTAssertNotNil(KeyboardWait.fullScreenKeyboardHidingTree(tree))
        var labelled = tree
        labelled.elements[0].label = "Title"
        XCTAssertNil(KeyboardWait.fullScreenKeyboardHidingTree(labelled), "ラベルのある要素 = 窓が縮んだだけ")
        var below = tree
        below.elements[0].frame = FTRect(x: 0, y: 0, width: kb.width, height: kb.y + 50)
        XCTAssertNil(KeyboardWait.fullScreenKeyboardHidingTree(below), "キーボードに食い込む要素")
    }

    /// 既定の待ち(30 秒)を払わずにキーボードを閉じる段へ進む(実測: 横向きの抽出ビューの下で毎回 5〜7 秒余計に待っていた)
    func testActionDoesNotRereadAnEmptyTreeUnderAFullScreenKeyboard() async {
        let driver = KeyboardDriver(snapshot: Self.emptyTree(keyboardHeight: 1200))
        let clock = ContinuousClock()
        let start = clock.now
        let outcome = await StepExecutor(driver: driver, isAndroid: true, tunables: RunTunables(defaultTimeout: 30))
            .execute(FlowStep(action: "tap", locator: FlowLocator(id: "key_1")))
        guard case .failed = outcome.status else { return XCTFail("failed を期待: \(outcome.status)") }
        // 読み直すと 30 秒。既定の探し直し約 0.7 秒 + キーボードを閉じる段の端数に、並列のテストの負荷の余裕を取って 15 秒
        XCTAssertLessThan(clock.now - start, .seconds(15))
    }

    func testNotExistNamesTheFullScreenKeyboard() async {
        let driver = KeyboardDriver(snapshot: Self.emptyTree(keyboardHeight: 1200))
        let outcome = await StepExecutor(driver: driver, isAndroid: true, tunables: RunTunables())
            .execute(FlowStep(assert: "notExists", locator: FlowLocator(id: "no_such"), timeout: 0, occlusionGuard: false))
        guard case .failed(let text) = outcome.status else { return XCTFail("failed を期待: \(outcome.status)") }
        XCTAssertTrue(text.contains("soft keyboard covers most of the screen"), text)
        XCTAssertTrue(text.contains("hideKeyboard()"), text)
    }

    func testNotExistKeepsTheTransitionWordingWithoutAFullScreenKeyboard() async {
        let driver = KeyboardDriver(snapshot: Self.emptyTree(keyboardHeight: 600))
        let outcome = await StepExecutor(driver: driver, isAndroid: true, tunables: RunTunables())
            .execute(FlowStep(assert: "notExists", locator: FlowLocator(id: "no_such"), timeout: 0, occlusionGuard: false))
        guard case .failed(let text) = outcome.status else { return XCTFail("failed を期待: \(outcome.status)") }
        XCTAssertTrue(text.contains("a tree that was not built yet"), text)
        XCTAssertFalse(text.contains("soft keyboard"), text)
    }

    private final class KeyboardDriver: AppDriver, @unchecked Sendable {
        // 不変条件: 状態を持たない(毎回同じ木を返す)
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
        func press(ref: Int, duration: Double) async throws {}
        func swipe(_ direction: FTSwipeDirection) async throws {}
        func screenshot() async throws -> Data { Data() }
        func terminate() async throws {}
    }
}
