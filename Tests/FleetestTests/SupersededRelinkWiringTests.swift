import XCTest
import FTTestSupport

/// superseded の記録は reportPath の向け直しにだけ渡す(`--failed` の記録・自己修復・ホストの実測には混ぜない)
final class SupersededRelinkWiringTests: XCTestCase {
    func testSupersededRecordsReachOnlyTheRelink() throws {
        let source = try SplitSource.read("Sources/fleetest/RemoteRunDispatcher.swift", root: URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent())
        XCTAssertTrue(source.contains(
            "texts: texts + collectedScenarioTexts(project: project, transferredScenarioPaths: transferredSupersededPaths)"))
        XCTAssertTrue(source.contains("writeLastResults(texts: texts, project: project)"))
        XCTAssertTrue(source.contains("writeBackHealedSelectors(texts: texts, project: project)"))
    }
}
