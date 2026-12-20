import XCTest
@testable import FTCore

/// 失敗文に足す「Simulator が起動していない」事実の判定(state → 言えるか)と simctl の JSON の解析
final class SimulatorBootStateTests: XCTestCase {
    private let json = """
    {"devices": {"com.apple.CoreSimulator.SimRuntime.iOS-27-0": [
      {"udid": "AAAA-1111", "name": "iPhone 17", "state": "Shutdown", "isAvailable": true},
      {"udid": "BBBB-2222", "name": "iPhone 17 Pro", "state": "Booted", "isAvailable": true}]}}
    """.data(using: .utf8)!

    func testParsePicksTheTargetCaseInsensitively() {
        XCTAssertEqual(SimulatorBootState.parse(simctlJSON: json, udid: "aaaa-1111"),
                       SimulatorBootState.Reading(name: "iPhone 17", state: "Shutdown"))
        XCTAssertEqual(SimulatorBootState.parse(simctlJSON: json, udid: "BBBB-2222")?.state, "Booted")
        XCTAssertNil(SimulatorBootState.parse(simctlJSON: json, udid: "CCCC-3333"))
        XCTAssertNil(SimulatorBootState.parse(simctlJSON: Data("not json".utf8), udid: "AAAA-1111"))
    }

    func testOnlyAReadNonBootedStateProducesAFact() {
        XCTAssertEqual(SimulatorBootState.notBootedFact(.init(name: "iPhone 17", state: "Shutdown")),
                       "The Simulator iPhone 17 is not booted (state: Shutdown)")
        XCTAssertNotNil(SimulatorBootState.notBootedFact(.init(name: "x", state: "Shutting Down")))
        XCTAssertNil(SimulatorBootState.notBootedFact(.init(name: "x", state: "Booted")), "起動中は言わない")
        XCTAssertNil(SimulatorBootState.notBootedFact(.init(name: "x", state: "")), "空は読めていない")
        XCTAssertNil(SimulatorBootState.notBootedFact(nil), "読めなければ言わない")
    }
}
