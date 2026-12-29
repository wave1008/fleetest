// 実機のランナーは udid を名乗らないので、run 側の本人確認も台帳で補った status を判定へ渡す
// (補わないと、同じポートの別の実機のブリッジを自分のものとして扱う)。

import XCTest

final class RunBridgeIdentityRecordFillTests: XCTestCase {
    private func source(_ path: String) throws -> String {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        return try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)
            .split(whereSeparator: \.isWhitespace).joined()
    }

    func testScenarioPreflightFillsUDIDFromRecord() throws {
        let code = try source("Sources/FTScenarioRunner/ScenarioRunnerMain.swift")
        XCTAssertTrue(code.contains("BridgeDiscovery.statusForIdentityCheck(preflightStatus,"))
        XCTAssertTrue(code.contains("expected:expected,status:identityStatus,"))
    }

    func testWorkerProbeFillsUDIDFromRecord() throws {
        let code = try source("Sources/fleetest/ProfileRunOrchestrator.swift")
        XCTAssertTrue(code.contains("status:BridgeDiscovery.statusForIdentityCheck(status,port:port,repoRoot:repoRoot),"))
    }
}
