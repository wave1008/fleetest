// MCP が Simulator の udid を選ぶ順(同名が2台ある機械で、名前引きは別の台を指す)

import XCTest
import FTCore
@testable import fleetest_mcp

final class MCPSimulatorUDIDChoiceTests: XCTestCase {

    private func status(udid: String?) -> StatusResponse {
        StatusResponse(ready: true, device: "iPhone 17", osVersion: "27.0", sessionBundleID: nil, udid: udid)
    }

    func testReportedUDIDIsUsedBeforeTheNameLookup() {
        var lookups = 0
        let byName: (String) -> String = { _ in lookups += 1; return "BY-NAME" }
        XCTAssertEqual(MCPServer.simulatorUDID(candidate: "ARG", status: status(udid: "REPORTED"), byName: byName), "ARG")
        XCTAssertEqual(MCPServer.simulatorUDID(candidate: nil, status: status(udid: "REPORTED"), byName: byName), "REPORTED")
        XCTAssertEqual(lookups, 0)
        XCTAssertEqual(MCPServer.simulatorUDID(candidate: nil, status: status(udid: nil), byName: byName), "BY-NAME")
    }

    /// ft_launch の入っているかの確かめも申告の udid を先に使う
    func testInstallVerdictUsesTheReportedUDID() throws {
        let text = try String(contentsOf: URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Sources/fleetest-mcp/MCPServer+Driver.swift"), encoding: .utf8)
        let branch = try XCTUnwrap(text.range(of: "if let udid = status.udid {"))
        XCTAssertTrue(text[branch.upperBound...].prefix(200)
            .contains("InstalledAppCheck.simulatorInstallVerdict(udid: udid, bundleID: bundleID)"))
    }
}
