import XCTest
import FTBridgeClient
import FTCore
@testable import FTAndroid

/// 止まった・起動したの両方を確かめたときだけ「戻った」と言う
final class SimulatorRebootTests: XCTestCase {
    private struct BootFailure: Error {}

    private func run(_ observation: SimulatorShutdownObservation, bootFails: Bool = false)
        async -> (result: Bool, boots: Int, lines: [String]) {
        let lines = LockedValue<[String]>([])
        var boots = 0
        let result = await SimulatorReboot.reboot(
            udid: "U", label: "L", log: { line in lines.withLock { $0.append(line) } },
            shutdown: { observation },
            boot: { boots += 1; if bootFails { throw BootFailure() } })
        return (result, boots, lines.value)
    }

    func testAStoppedSimulatorIsBootedAndReportedBack() async {
        let outcome = await run(.stopped)
        XCTAssertTrue(outcome.result)
        XCTAssertEqual(outcome.boots, 1)
        XCTAssertTrue(outcome.lines.contains { $0.contains("simulator is back") })
    }

    func testAnUnconfirmedShutdownIsNeverReportedBack() async {
        for observation in [SimulatorShutdownObservation.stillBooted, .unreadable("list failed")] {
            let outcome = await run(observation)
            XCTAssertFalse(outcome.result)
            XCTAssertEqual(outcome.boots, 0)
            XCTAssertFalse(outcome.lines.contains { $0.contains("simulator is back") }, "\(outcome.lines)")
            XCTAssertTrue(outcome.lines.contains { $0.contains("not rebooted") })
        }
    }

    func testAFailedBootIsNotReportedBack() async {
        let outcome = await run(.stopped, bootFails: true)
        XCTAssertFalse(outcome.result)
        XCTAssertFalse(outcome.lines.contains { $0.contains("simulator is back") })
    }
}
