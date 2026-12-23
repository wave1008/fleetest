// XCUITest(typeDriver)で回した回だけ、アプリ側のドライバに「回さない整定」を頼む。待てなくても rotateTo は緑。
// 整定が前の向きの配置のまま返ったら、配置し直されるまで読み直す。

import XCTest
@testable import FTCore

final class RotateToAppSettleTests: XCTestCase {
    private func makeExecutor(withTypeDriver: Bool = true) -> (StepExecutor, FakeAppDriver, FakeAppDriver, CallLog) {
        let log = CallLog()
        let primary = FakeAppDriver(name: "primary", log: log)
        let typeDriver = FakeAppDriver(name: "typedriver", log: log)
        let executor = StepExecutor(driver: primary, fallbackDriver: withTypeDriver ? typeDriver : nil,
                                    typeDriver: withTypeDriver ? typeDriver : nil,
                                    isAndroid: false, tunables: RunTunables())
        return (executor, primary, typeDriver, log)
    }

    private func rotate(_ executor: StepExecutor, settle: Bool? = nil) async -> StepOutcome {
        var step = FlowStep(action: "rotateTo", direction: "portrait", timeout: 0.3)
        step.settle = settle
        return await executor.execute(step)
    }

    private func settleCalls(_ log: CallLog) -> [String] {
        log.entries.filter { $0.contains("settleAfterRotation") }
    }

    func testAsksTheAppSideToSettleWhenTheOtherDriverRotated() async {
        let (executor, primary, _, log) = makeExecutor()
        primary.screenOrientation = .portrait
        let outcome = await rotate(executor)
        guard case .passed = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertEqual(settleCalls(log), ["primary.settleAfterRotation(portrait)"])
    }

    /// 回したのが主ドライバなら、ブリッジの /rotate が待ちを持つ
    func testDoesNotAskWhenThePrimaryRotated() async {
        let (executor, _, _, log) = makeExecutor(withTypeDriver: false)
        _ = await rotate(executor)
        XCTAssertEqual(settleCalls(log), [])
    }

    func testSettleFalseDoesNotAsk() async {
        let (executor, primary, _, log) = makeExecutor()
        primary.screenOrientation = .portrait
        _ = await rotate(executor, settle: false)
        XCTAssertEqual(settleCalls(log), [])
    }

    func testAFailedSettleStaysGreen() async {
        let (executor, primary, _, log) = makeExecutor()
        primary.screenOrientation = .portrait
        primary.settleAfterRotationError = DriverError.badResponse(status: 422, body: "did not settle")
        let outcome = await rotate(executor)
        guard case .passed = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertEqual(settleCalls(log).count, 1)
        let settled = outcome.trace.last { $0.stage == StepTraceStage.rotateSettled.rawValue }
        XCTAssertNotNil(settled?.facts["appSettleFailed"])
    }

    // MARK: - 配置し直しの判定

    private func tree(_ screen: FTRect, _ frames: [FTRect]) -> SnapshotResponse {
        let elements = frames.enumerated().map { index, frame in
            ElementInfo(ref: index + 1, type: "button", identifier: nil, label: "b", value: nil,
                        placeholder: nil, enabled: true, frame: frame, depth: 1)
        }
        return SnapshotResponse(sessionBundleID: nil, screen: screen, elements: elements, truncatedCount: 0)
    }

    func testLayoutNotRedone() {
        let wide = FTRect(x: 0, y: 0, width: 874, height: 402)
        let tall = FTRect(x: 0, y: 0, width: 402, height: 874)
        let old = [FTRect(x: 400, y: 300, width: 70, height: 44)]
        let new = [FTRect(x: 160, y: 300, width: 70, height: 44)]
        XCTAssertTrue(OrientationCheck.layoutNotRedone(.portrait, before: tree(wide, old), after: tree(tall, old)))
        XCTAssertFalse(OrientationCheck.layoutNotRedone(.portrait, before: tree(wide, old), after: tree(tall, new)))
        XCTAssertFalse(OrientationCheck.layoutNotRedone(.portrait, before: tree(tall, old), after: tree(tall, old)),
                       "向きが変わっていない回は枠が同じで当然")
        XCTAssertFalse(OrientationCheck.layoutNotRedone(.portrait, before: nil, after: tree(tall, old)))
        let fixed = [FTRect(x: 16, y: 60, width: 200, height: 20)]
        XCTAssertFalse(OrientationCheck.layoutNotRedone(.portrait, before: tree(wide, fixed), after: tree(tall, fixed)),
                       "左上に固定の要素だけの画面は、配置し直しても枠が変わらない")
        XCTAssertFalse(OrientationCheck.layoutNotRedone(.portrait, before: tree(wide, []), after: tree(tall, [])))
    }
}
