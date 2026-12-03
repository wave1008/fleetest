import XCTest
@testable import FTCore

/// 閉じる途中の0要素の木 + モーダルの申告だけの窓で、探索の関所が断って 0.17 秒で赤になっていた。0要素の木では関所を掛けず読み直す
final class ScrollSearchEmptyModalTreeTests: XCTestCase {
    private let menu = ModalScopeCover(droppedCount: 3, frames: [FTRect(x: 0, y: 0, width: 402, height: 874)])

    private func el(_ id: String, y: Double) -> ElementInfo {
        ElementInfo(ref: 1, type: "staticText", identifier: id, label: "menu=share", value: nil, placeholder: nil, enabled: true,
                    frame: FTRect(x: 16, y: y, width: 200, height: 20), depth: 1)
    }

    private func run(_ trees: [[ElementInfo]]) async -> (StepOutcome, FakeAppDriver) {
        let driver = FakeAppDriver(name: "primary", log: CallLog(), snapshotElements: trees)
        driver.modalScope = menu
        let executor = StepExecutor(driver: driver, isAndroid: false, tunables: RunTunables(defaultTimeout: 2))
        let step = FlowStep(action: "select", locator: FlowLocator(id: "txt_menu_result"), direction: "down", maxSwipes: 2, occlusionGuard: false)
        return (await executor.execute(step), driver)
    }

    /// 0要素の木の窓の後に木が戻れば、関所の断り(0.17 秒の赤)でなく普通に解ける
    func testEmptyTreeIsRereadInsteadOfGatedAndTheTargetIsFoundWhenTheTreeReturns() async {
        let (outcome, driver) = await run([[], [], [el("txt_menu_result", y: 184)]])
        if case .failed(let message) = outcome.status { XCTFail(message.description) }
        XCTAssertTrue(driver.swipeDirections.isEmpty, "戻った木で見えている対象は払わずに掴む")
        XCTAssertGreaterThanOrEqual(driver.snapshotCallCount, 3)
    }

    /// 陽性対照: 上限まで0要素なら関所へ進む(従来の断り)。要素のある木の関所は変わらない
    func testStillEmptyAtTheDeadlineStillReachesTheGate() async {
        let driver = FakeAppDriver(name: "primary", log: CallLog(), snapshotElements: [[]])
        driver.modalScope = menu
        let executor = StepExecutor(driver: driver, isAndroid: false, tunables: RunTunables(defaultTimeout: 0.3))
        let step = FlowStep(action: "tap", locator: FlowLocator(id: "x"), direction: "down", maxSwipes: 2, occlusionGuard: false)
        let outcome = await executor.execute(step)
        guard case .failed(let message) = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertTrue(message.description.contains("0 elements"), message.description)
        XCTAssertTrue(driver.swipeDirections.isEmpty)
    }
}
