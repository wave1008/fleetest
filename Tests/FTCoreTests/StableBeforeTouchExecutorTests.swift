import XCTest
@testable import FTCore

/// `StepExecutor.execute` は `tunables.stableBeforeTouchSeconds`(アプリプロファイルの ios セクション)を TaskLocal に入れてから撃つ。
/// ブリッジへのヘッダはこの TaskLocal から作るので、外すと run ではプロファイルの値が黙って既定の 0.65 秒に負ける
final class StableBeforeTouchExecutorTests: XCTestCase {
    func testExecuteCarriesTheProfileValueToTheDriverCall() async {
        let button = ElementInfo(ref: 1, type: "button", identifier: "ok", label: "OK", value: nil, placeholder: nil,
                                 enabled: true, frame: FTRect(x: 20, y: 100, width: 120, height: 44), depth: 1)
        let driver = FakeAppDriver(name: "primary", log: CallLog(), snapshotElements: [[button]])
        var seen: [Double] = []
        driver.afterTap = { seen.append(StableBeforeTouchOverride.seconds) }
        var tunables = RunTunables(defaultTimeout: 0.2)
        tunables.stableBeforeTouchSeconds = 1.4
        let executor = StepExecutor(driver: driver, isAndroid: false, tunables: tunables)
        _ = await executor.execute(FlowStep(action: "tap", locator: FlowLocator(id: "ok")))
        XCTAssertEqual(seen, [1.4])
    }
}

/// ブリッジが操作の応答に載せた注記(XCUITest の押す前の待ちが上限で切れた等)は、座標のタップ・座標のダブルタップ・
/// セレクタのダブルタップ・長押しでも結果の `driverFallback` に残る(捨てると上限で押した事実が結果から消える)
final class TouchNoteInOutcomeTests: XCTestCase {
    private static let note = "the screen kept changing for 3s before the touch"

    private func run(_ step: FlowStep) async -> StepOutcome {
        let button = ElementInfo(ref: 1, type: "button", identifier: "ok", label: "OK", value: nil, placeholder: nil,
                                 enabled: true, frame: FTRect(x: 20, y: 300, width: 120, height: 44), depth: 1)
        let driver = FakeAppDriver(name: "primary", log: CallLog(), snapshotElements: [[button]])
        driver.actionNote = Self.note
        let executor = StepExecutor(driver: driver, isAndroid: false, tunables: RunTunables(defaultTimeout: 0.2))
        return await executor.execute(step)
    }

    func testNoteSurvivesOnEveryTouchPath() async {
        let steps: [(String, FlowStep)] = [
            ("coordinate tap", FlowStep(action: "tap", x: 50, y: 310)),
            ("coordinate doubleTap", FlowStep(action: "doubleTap", settle: false, x: 50, y: 310)),
            ("selector doubleTap", FlowStep(action: "doubleTap", locator: FlowLocator(id: "ok"), settle: false)),
            ("long press", FlowStep(action: "tap", locator: FlowLocator(id: "ok"), duration: 0.5)),
        ]
        for (name, step) in steps {
            let outcome = await run(step)
            XCTAssertTrue(outcome.status.isSuccess, "\(name): \(outcome.status)")
            XCTAssertTrue(outcome.driverFallback?.contains(Self.note) == true, "\(name): \(outcome.driverFallback ?? "nil")")
        }
    }
}
