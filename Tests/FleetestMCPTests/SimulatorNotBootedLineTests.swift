import XCTest
import FTCore
import FTBridgeClient
@testable import fleetest_mcp

/// MCP の接続喪失の案内: 起動していない Simulator への接続拒否・応答なしだけ、事実の1行を足す
final class SimulatorNotBootedLineTests: XCTestCase {
    private let ctx = DriverErrorContext(bridge: .iosXCUITest, physicalDevice: false)

    private func facts(_ reading: SimulatorBootState.Reading?) -> ConnectionFacts {
        ConnectionFacts(scan: { _ in [] }, mayBeListening: { _, _ in false }, ownerAlive: { _, _ in nil },
                        probeStatus: { _, _ in .timedOut }, androidListed: { nil },
                        simulatorState: { _ in reading })
    }

    func testShutdownSimulatorIsNamedForRefusedAndUnreachable() async {
        let shutdown = facts(.init(name: "iPhone 17", state: "Shutdown"))
        for error in [DriverError.bridgeConnectionRefused(context: ctx, detail: ""),
                      DriverError.bridgeUnreachable(context: ctx, detail: "")] {
            let line = await MCPServer.simulatorNotBootedLine(error, udid: "U", facts: shutdown)
            XCTAssertTrue(line.contains("The Simulator iPhone 17 is not booted (state: Shutdown)"), line)
        }
    }

    func testNothingIsAddedWhenBootedUnreadableOrAnotherFailure() async {
        let refused = DriverError.bridgeConnectionRefused(context: ctx, detail: "")
        let booted = await MCPServer.simulatorNotBootedLine(refused, udid: "U", facts: facts(.init(name: "x", state: "Booted")))
        let unreadable = await MCPServer.simulatorNotBootedLine(refused, udid: "U", facts: facts(nil))
        let noUDID = await MCPServer.simulatorNotBootedLine(refused, udid: nil, facts: facts(.init(name: "x", state: "Shutdown")))
        let other = await MCPServer.simulatorNotBootedLine(DriverError.badResponse(status: 500, body: ""), udid: "U",
                                                           facts: facts(.init(name: "x", state: "Shutdown")))
        XCTAssertEqual([booted, unreadable, noUDID, other], ["", "", "", ""])
    }
}
