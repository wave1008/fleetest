import XCTest
@testable import FTCore

final class UnobservedAppProcessLossTests: XCTestCase {
    func testTruthTable() {
        typealias U = UnobservedAppProcessLoss
        XCTAssertTrue(U.shouldWarn(passed: true, life: .launched, processRunning: false))
        XCTAssertFalse(U.shouldWarn(passed: true, life: .launched, processRunning: true))
        XCTAssertFalse(U.shouldWarn(passed: true, life: .launched, processRunning: nil))
        XCTAssertFalse(U.shouldWarn(passed: true, life: .stoppedByScenario, processRunning: false))
        XCTAssertFalse(U.shouldWarn(passed: true, life: .notLaunched, processRunning: false))
        XCTAssertFalse(U.shouldWarn(passed: false, life: .launched, processRunning: false))
    }

    func testRunnerWiresTheCheckIntoTheGreenEnd() throws {
        var url = URL(fileURLWithPath: #filePath)
        for _ in 0..<3 { url.deleteLastPathComponent() }
        let src = try String(contentsOf: url.appendingPathComponent("Sources/FTScenarioRunner/ScenarioRunnerMain.swift"), encoding: .utf8)
        XCTAssertTrue(src.contains("UnobservedAppProcessLoss.shouldWarn(passed: passed, life: core.appUnderTestLife"))
        XCTAssertTrue(src.contains("appLossNotices.append(notice)"))
    }
}
