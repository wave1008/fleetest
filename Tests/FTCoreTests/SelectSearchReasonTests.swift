// 探索付きの select が見つけられなかったとき、skip の理由に探索の理由(端・動かない等)を添える。
// 後続の検証の赤は「見つからない」としか言えないので、書き手が次の手を選べるのはこの行だけ

import XCTest
@testable import FTCore

final class SelectSearchReasonTests: XCTestCase {
    func testSkipCarriesTheScrollSearchReason() async {
        let list = ElementInfo(ref: 1, type: "scrollView", identifier: "list", label: nil, value: nil, placeholder: nil,
                               enabled: true, frame: FTRect(x: 0, y: 100, width: 400, height: 600), depth: 1, scrollable: true)
        let row = ElementInfo(ref: 2, type: "cell", identifier: "row_01", label: "行 01", value: nil, placeholder: nil,
                              enabled: true, frame: FTRect(x: 0, y: 110, width: 400, height: 60), depth: 2)
        let driver = FakeAppDriver(name: "d", log: CallLog(), snapshotElements: [[list, row]])
        let outcome = await StepExecutor(driver: driver, isAndroid: false, tunables: RunTunables())
            .execute(FlowStep(action: "select", locator: FlowLocator(id: "row_99"), direction: "up", maxSwipes: 2))
        guard case .skipped(let reason) = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertTrue(reason.hasPrefix("select returned an empty element: element not found after"), reason)
        XCTAssertTrue(reason.contains("nothing moved at all"), "探索の理由そのものを添える: \(reason)")
        XCTAssertTrue(outcome.selectNotFound, "掴めなかった印は文言でなく構造化した欄で運ぶ")
    }

    /// 探索の無い select の「掴めなかった」も同じ印(文言の一致で決めない)。失敗した select・他の操作には立たない
    func testSelectNotFoundMarkIsStructured() async {
        let row = ElementInfo(ref: 2, type: "cell", identifier: "row_01", label: "行 01", value: nil, placeholder: nil,
                              enabled: true, frame: FTRect(x: 0, y: 110, width: 400, height: 60), depth: 2)
        let driver = FakeAppDriver(name: "d", log: CallLog(), snapshotElements: [[row]])
        let executor = StepExecutor(driver: driver, isAndroid: false, tunables: RunTunables())
        let missing = await executor.execute(FlowStep(action: "select", locator: FlowLocator(id: "row_99")))
        guard case .skipped = missing.status else { return XCTFail("\(missing.status)") }
        XCTAssertTrue(missing.selectNotFound)
        let found = await executor.execute(FlowStep(action: "select", locator: FlowLocator(id: "row_01")))
        XCTAssertFalse(found.selectNotFound)
    }

    /// 止めたアプリの木の読みが app-stopped-by-session で断られたときの select(早い経路)も、掴めなかった印を構造化した欄で運ぶ
    func testSelectNotFoundMarkSurvivesTheStoppedAppEarlyPath() async {
        final class StoppedDriver: AppDriver, @unchecked Sendable {
            func status() async throws -> StatusResponse { StatusResponse(ready: true, device: "-", osVersion: "-", sessionBundleID: nil) }
            func install(packagePath: String) async throws -> String? { nil }
            func uninstall(bundleID: String) async throws {}
            func launch(bundleID: String) async throws {}
            func isAppForeground(bundleID: String) async throws -> Bool { true }
            func snapshot() async throws -> SnapshotResponse { throw StoppedAppRefusal(message: "stopped by this scenario") }
            func tap(ref: Int) async throws {}
            func tap(x: Double, y: Double) async throws {}
            func type(ref: Int?, text: String) async throws {}
            func swipe(_ direction: FTSwipeDirection) async throws {}
            func press(ref: Int, duration: Double) async throws {}
            func screenshot() async throws -> Data { Data() }
            func terminate() async throws {}
        }
        let outcome = await StepExecutor(driver: StoppedDriver(), isAndroid: false, tunables: RunTunables())
            .execute(FlowStep(action: "select", locator: FlowLocator(id: "txt_title"), timeout: 0))
        guard case .skipped = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertTrue(outcome.selectNotFound)
    }

    /// 書いた scrollFrame が引けずに探索が始まらなかったのは「見つからない」ではない = 空要素で分岐させず失敗にする
    func testMissingScrollFrameFailsInsteadOfSkipping() async {
        let row = ElementInfo(ref: 2, type: "cell", identifier: "row_01", label: "行 01", value: nil, placeholder: nil,
                              enabled: true, frame: FTRect(x: 0, y: 110, width: 400, height: 60), depth: 2)
        let driver = FakeAppDriver(name: "d", log: CallLog(), snapshotElements: [[row]])
        var step = FlowStep(action: "select", locator: FlowLocator(id: "row_99"), direction: "down", maxSwipes: 2)
        step.scrollFrame = FlowLocator(id: "typo_list")
        let outcome = await StepExecutor(driver: driver, isAndroid: false, tunables: RunTunables()).execute(step)
        guard case .failed = outcome.status else { return XCTFail("空要素で分岐させた: \(outcome.status)") }
    }
}
