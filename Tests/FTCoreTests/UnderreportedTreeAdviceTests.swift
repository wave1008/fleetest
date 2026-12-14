import XCTest
import FTTestSupport
@testable import FTCore

/// 探索付きの tap・exist の「見つからない」に、木が画面を覆わない事実を待ち・探索の案内より先に言う
final class UnderreportedTreeAdviceTests: XCTestCase {
    func testLeadingPutsTheFactOnLineOneAndTheRemedyBeforeTheExistingRemedies() {
        let advice = StepExecutor.underreportedTreeFact(true)
        let text = "element not found: id=x\nAdd scroll: .up to search the other way\nAdd waitSeconds: 5"
        let out = UnderreportedTreeAdvice.leading(advice, in: text)
        let lines = out.components(separatedBy: "\n")
        XCTAssertTrue(lines[0].contains("does not appear to cover the whole screen"), out)
        XCTAssertTrue(lines[1].contains("close it first"), out)
        XCTAssertEqual(lines[2], "Add scroll: .up to search the other way")
        XCTAssertEqual(lines[3], "Add waitSeconds: 5")
        XCTAssertEqual(UnderreportedTreeAdvice.leading(advice, in: out), out, "二重に足さない")
        XCTAssertEqual(UnderreportedTreeAdvice.leading(StepExecutor.underreportedTreeFact(false), in: text), text)
    }

    func testSearchMissMessageNamesThePossibleCoverOnlyWhenTheTreeUnderreports() throws {
        let executor = StepExecutor(driver: NoopDriver(), isAndroid: false, tunables: RunTunables())
        let result = ScrollSearchResult(found: false, fallback: nil, viaXCUITest: false, hintJumps: 0,
                                        swipes: 3, stoppedUnmoving: true, contentEverMoved: false)
        let message = "element not found: id=x\nSearch with scroll: .up"
        executor.lastTreeThisStep = try TreeCoverageTrees.load("ios-flutter-menu")
        XCTAssertTrue(TreeCoverage.underreports(try XCTUnwrap(executor.lastTreeThisStep)), "前提: 覆いの形")
        let covered = executor.leadingUnderreportedTree(message, result: result)
        XCTAssertTrue(covered.components(separatedBy: "\n")[0].contains("the target may be behind it"), covered)
        XCTAssertLessThan(try XCTUnwrap(covered.range(of: "close it first")).lowerBound,
                          try XCTUnwrap(covered.range(of: "Search with scroll")).lowerBound)
        // 反例: 覆いの無い木・覆いを既に言っている回は変えない
        executor.lastTreeThisStep = SnapshotResponse(sessionBundleID: nil, screen: FTRect(x: 0, y: 0, width: 402, height: 874),
                                                     elements: [], truncatedCount: 0)
        XCTAssertEqual(executor.leadingUnderreportedTree(message, result: result), message)
        executor.lastTreeThisStep = try TreeCoverageTrees.load("ios-flutter-menu")
        var stopped = result; stopped.modalStopped = true
        XCTAssertEqual(executor.leadingUnderreportedTree(message, result: stopped), message)
    }

    private final class NoopDriver: AppDriver, @unchecked Sendable {
        // 不変条件: 状態を持たない
        func status() async throws -> StatusResponse { StatusResponse(ready: true, device: "fake", osVersion: "-", sessionBundleID: nil) }
        func install(packagePath: String) async throws -> String? { nil }
        func uninstall(bundleID: String) async throws {}
        func isAppForeground(bundleID: String) async throws -> Bool { true }
        func launch(bundleID: String) async throws {}
        func snapshot() async throws -> SnapshotResponse {
            SnapshotResponse(sessionBundleID: nil, screen: FTRect(x: 0, y: 0, width: 402, height: 874), elements: [], truncatedCount: 0)
        }
        func tap(ref: Int) async throws {}
        func tap(x: Double, y: Double) async throws {}
        func type(ref: Int?, text: String) async throws {}
        func press(ref: Int, duration: Double) async throws {}
        func swipe(_ direction: FTSwipeDirection) async throws {}
        func screenshot() async throws -> Data { Data() }
        func terminate() async throws {}
    }
}
