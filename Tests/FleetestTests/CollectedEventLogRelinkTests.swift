import XCTest
import FTCore
@testable import FTRemote
@testable import fleetest

/// 回収した実行の記録(events の NDJSON)と、scenario JSON の reportPath 以外の欄も、消えるランナーの隔離先でなく回収先を指す
final class CollectedEventLogRelinkTests: XCTestCase {
    private let stamp = "20261229-212832-43714"
    private let remote = "/Users/ci/fleetest-runner/users/alice/work/.fleetest/dispatch/20261229-212832-43714/reports"
    private var root: URL!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("ft-event-relink-\(UUID().uuidString)")
    }

    override func tearDownWithError() throws { try? FileManager.default.removeItem(at: root) }

    func testEventLogsAreListedFromTheTransfer() {
        let output = """
        runs/2026-12/r1/scenarios/A.S1.json
        runs/2026-12/r1/events/日本語.S1.ndjson
        runs/2026-12/r1/events/superseded/A.S1.1.ndjson
        runs/2026-12/r1/host-metrics.ndjson
        """
        XCTAssertEqual(RemoteArtifactCollection.transferredEventLogPaths(rsyncOutput: output),
                       ["runs/2026-12/r1/events/日本語.S1.ndjson", "runs/2026-12/r1/events/superseded/A.S1.1.ndjson"])
    }

    func testPathsInsideTheRecordsPointToTheCollectedCopies() throws {
        let project = TestProject(name: "E2E", rootURL: root.appendingPathComponent("TestProjects/E2E"))
        let dispatcher = RemoteRunDispatcher(host: try RemoteHostSpec.parse("user@host"), remoteDirRaw: "~/fleetest-runner", localRepoRoot: root)
        let run = "runs/2026-12/r1"
        let results = project.rootURL.appendingPathComponent("results")
        func write(_ relative: String, _ text: String) throws -> URL {
            let url = results.appendingPathComponent(relative)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try text.write(to: url, atomically: true, encoding: .utf8)
            return url
        }
        let otherStamp = "/Users/ci/x/.fleetest/dispatch/20260101-000000-1/reports/old.md"
        let eventText = "{\"reportPath\":\"\(remote)/日本語.md\"}\n{\"other\":\"\(otherStamp)\"}\n"
        let event = try write("\(run)/events/A.S1.ndjson", eventText)
        // このディスパッチの転送の一覧に無い記録には触らない
        let untouched = try write("runs/2026-12/r0/events/B.S1.ndjson", eventText)
        let withReport = "{\"reportPath\" : \"\(remote)/a.md\", \"cropDump\" : \"\(remote)/occlusion/c.png\"}"
        let withoutReport = "{\"cropDump\" : \"\(remote)/occlusion/c.png\"}"
        let first = try write("\(run)/scenarios/A.S1.json", withReport), second = try write("\(run)/scenarios/A.S2.json", withoutReport)

        dispatcher.relinkCollectedReports(project: project, stamp: stamp, texts: [(first, withReport), (second, withoutReport)],
                                          runJSONPaths: [], eventLogPaths: ["\(run)/events/A.S1.ndjson"])

        let reports = project.reportsDir.path
        XCTAssertEqual(try String(contentsOf: event, encoding: .utf8),
                       "{\"reportPath\":\"\(reports)/日本語.md\"}\n{\"other\":\"\(otherStamp)\"}\n")
        XCTAssertEqual(try String(contentsOf: untouched, encoding: .utf8), eventText)
        XCTAssertEqual(try String(contentsOf: first, encoding: .utf8),
                       "{\"reportPath\" : \"TestProjects/E2E/reports/a.md\", \"cropDump\" : \"\(reports)/occlusion/c.png\"}")
        XCTAssertEqual(try String(contentsOf: second, encoding: .utf8), "{\"cropDump\" : \"\(reports)/occlusion/c.png\"}")
    }
}
