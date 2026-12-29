// `services down` は片付け切れなかったときに成功と言わない

import FTServices
import XCTest
@testable import fleetest

final class ServicesDownOutcomeTests: XCTestCase {
    private func entry(_ name: String, _ state: ServicesLeaseEntry.State) -> ServicesLeaseEntry {
        ServicesLeaseEntry(url: URL(fileURLWithPath: "/tmp/\(name)"), pid: 1, prefix: "p", state: state)
    }

    func testRemainingLeasesFail() {
        for (owners, reaped) in [(0, 0), (1, 0)] {
            let outcome = ServicesCommand.Down.outcome(owners: owners, reaped: reaped, remaining: ["1~p.json"])
            XCTAssertTrue(outcome.failed)
            XCTAssertTrue(outcome.line.contains("1~p.json"), outcome.line)
        }
        XCTAssertFalse(ServicesCommand.Down.outcome(owners: 0, reaped: 0, remaining: []).failed)
        XCTAssertFalse(ServicesCommand.Down.outcome(owners: 1, reaped: 1, remaining: []).failed)
    }

    func testUnreadableAndOrphanLeasesRemain() {
        let lease = ServicesLease(pid: 1, pidStartedAt: "t", kind: .owner, runtime: "docker", endpoint: "e",
                                  prefix: "p", generation: "g", workspace: "w", project: "x", profile: "p",
                                  publishedPorts: [])
        let entries = [entry("orphan", .readable(lease)), entry("broken", .unreadable(reason: "x"))]
        XCTAssertEqual(ServicesCommand.Down.remainingLeases(entries, isAlive: { _, _ in false }), ["orphan", "broken"])
        XCTAssertEqual(ServicesCommand.Down.remainingLeases(entries, isAlive: { _, _ in true }), ["broken"])
    }
}
