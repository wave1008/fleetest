// 一覧がキーボードの下にあって探索が1度も動かないときの救済(キーボードを閉じて探し直す・唯一の容器の中で払い直す)の判定。
// 幾何は横向きの E2EX-RN の入力の種類の実測: 一覧 (16,228 842x67) が丸ごとキーボード (0,218 874x184) の下、複数行の欄は scroll の印つき
import XCTest
@testable import FTCore

private func el(_ ref: Int, _ type: String, id: String? = nil, _ x: Double, _ y: Double, _ w: Double, _ h: Double,
                scrollable: Bool? = nil, actions: [String]? = nil) -> ElementInfo {
    ElementInfo(ref: ref, type: type, identifier: id, label: nil, value: nil, placeholder: nil, enabled: true,
                frame: FTRect(x: x, y: y, width: w, height: h), depth: 1, scrollable: scrollable, scrollActions: actions)
}

private func landscapeInputs(_ elements: [ElementInfo]) -> SnapshotResponse {
    SnapshotResponse(sessionBundleID: nil, screen: FTRect(x: 0, y: 0, width: 874, height: 402), elements: elements,
                     truncatedCount: 0, keyboardShown: true, keyboardFrame: FTRect(x: 0, y: 218, width: 874, height: 184))
}

private let list = el(1, "other", 16, 228, 842, 67, scrollable: true, actions: ["up", "down"])
private let multiline = el(2, "textView", id: "field_multiline", 16, 131, 842, 56, scrollable: true, actions: ["up", "down"])

/// キーボードが開いている間は何も動かず、閉じた後の払いだけが中身を 100 ずつ送る。送りが `appearsAt` に達すると対象が出る
private final class ClosesThenScrollsDriver: AppDriver {
    private(set) var hideCount = 0
    private(set) var swipesAfterClose = 0
    private var closed = false
    private var offset = 0.0
    private let appearsAt: Double
    private let closes: Bool
    init(appearsAt: Double, closes: Bool = true) { self.appearsAt = appearsAt; self.closes = closes }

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
    func swipe(_ direction: FTSwipeDirection) async throws { moved() }
    func swipe(_ direction: FTSwipeDirection, intent: FTSwipeIntent, path: FTSwipePath?) async throws { moved() }
    private func moved() { if closed { offset += 100; swipesAfterClose += 1 } }
    func hideKeyboard() async throws { hideCount += 1; closed = closes }
    func snapshot() async throws -> SnapshotResponse {
        var elements = [el(1, "other", id: "form", 48, 811, 1184, 1997, scrollable: true, actions: ["up", "down"]),
                        el(2, "clickable", id: "row", 48, 900 - offset, 1184, 168)]
        if closed, offset >= appearsAt { elements.append(el(3, "clickable", id: "field_bottom", 48, 2000, 1184, 168)) }
        return SnapshotResponse(sessionBundleID: nil, screen: FTRect(x: 0, y: 0, width: 1280, height: 2856),
                                elements: elements, truncatedCount: 0, keyboardShown: !closed,
                                keyboardFrame: closed ? nil : FTRect(x: 0, y: 1848, width: 1280, height: 1008))
    }
}

final class KeyboardCoveredListRescueTests: XCTestCase {
    /// 複数行の欄は scroll の印が付いても救済の「唯一の容器」に数えない。破ると: 一覧と欄の2つで唯一が決まらず払い直しが撃たれない
    func testUniqueListContainerIgnoresInputFields() {
        XCTAssertEqual(ContainerGeometry.uniqueListContainer(in: landscapeInputs([list, multiline]), vertical: true)?.frame, list.frame)
        XCTAssertNil(ContainerGeometry.uniqueScrollContainer(in: landscapeInputs([list, multiline]), vertical: true),
                     "端の申告・失敗文が使う数え方は変えていない")
    }

    /// 反例: 入力欄しか無ければ唯一の容器は無い(欄の中で払い直さない)
    func testUniqueListContainerIsNilWhenOnlyAnInputFieldScrolls() {
        XCTAssertNil(ContainerGeometry.uniqueListContainer(in: landscapeInputs([multiline]), vertical: true))
    }

    /// 推定が入力欄の枠なら容器と見ない。書き手が scrollFrame で指したときと、入力欄でない枠はそのまま
    func testUnlessInputFieldDropsOnlyAnInferredInputFieldFrame() {
        let snapshot = landscapeInputs([list, multiline])
        let plain = FlowStep(action: "type", locator: FlowLocator(id: "field_bottom"), direction: "up")
        XCTAssertNil(ContainerGeometry.unlessInputField(multiline.frame, step: plain, in: snapshot))
        XCTAssertEqual(ContainerGeometry.unlessInputField(list.frame, step: plain, in: snapshot), list.frame)
        var named = plain
        named.scrollFrame = FlowLocator(id: "field_multiline")
        XCTAssertEqual(ContainerGeometry.unlessInputField(multiline.frame, step: named, in: snapshot), multiline.frame)
    }

    /// 閉じて探し直すときは本数も数え直す。破ると: 閉じる前の2本で予算が尽き、閉じた後に1本も払わず赤
    func testClosingTheKeyboardRestartsTheSwipeCount() async {
        let driver = ClosesThenScrollsDriver(appearsAt: 100)
        let result = await StepExecutor(driver: driver, isAndroid: true, tunables: RunTunables()).execute(
            FlowStep(action: "scrollTo", locator: FlowLocator(id: "field_bottom"), direction: "up", timeout: 1, maxSwipes: 2))
        XCTAssertEqual(driver.hideCount, 1)
        XCTAssertGreaterThanOrEqual(driver.swipesAfterClose, 1)
        guard case .passed = result.status else { return XCTFail("\(result.status)") }
    }

    /// 閉じられなかったら、失敗文がその事実(試したこと)を言い、scrollFrame を勧めない。破ると: 閉じようとした事実が消え「scrollFrame か閉じよ」とだけ言う
    func testUnclosedKeyboardIsNamedInTheFailure() async {
        let driver = ClosesThenScrollsDriver(appearsAt: 100, closes: false)
        let result = await StepExecutor(driver: driver, isAndroid: true, tunables: RunTunables()).execute(
            FlowStep(action: "scrollTo", locator: FlowLocator(id: "field_bottom"), direction: "up", timeout: 1, maxSwipes: 2))
        XCTAssertEqual(driver.hideCount, 1)
        guard case .failed(let message) = result.status else { return XCTFail("\(result.status)") }
        XCTAssertTrue(message.contains("the search could not close it without side effects (hiding the keyboard (back key) did not close it)"), message)
        XCTAssertTrue(message.contains("Reach the element before the keyboard opens, or close the keyboard first in a way the app supports"), message)
        XCTAssertFalse(message.contains("Pass scrollFrame or close the keyboard."), message)
    }
}
