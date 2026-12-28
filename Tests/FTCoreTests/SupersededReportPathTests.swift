import XCTest
@testable import FTRemote

final class SupersededReportPathTests: XCTestCase {
    func testSupersededRecordsAreListedApartFromTheScenarioRecords() {
        let output = """
        runs/2026-12/r1/scenarios/A.S1.json
        runs/2026-12/r1/superseded/A.S1.1.json
        runs/2026-12/r1/events/superseded/A.S1.1.ndjson
        runs/2026-12/r1/run.json
        """
        XCTAssertEqual(RemoteArtifactCollection.transferredSupersededJSONPaths(rsyncOutput: output),
                       ["runs/2026-12/r1/superseded/A.S1.1.json"])
        XCTAssertEqual(RemoteArtifactCollection.transferredScenarioJSONPaths(rsyncOutput: output),
                       ["runs/2026-12/r1/scenarios/A.S1.json"])
    }
}
