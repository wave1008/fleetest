// 台の条件(@RequiresDevice / @ExcludesDevice)は RunOrchestrator を通らない2経路(runSequential・ApiRunCommand.runDirect)でも
// 同じ入口(DirectRunDeviceGate)を通す。破ると: その経路で宣言が黙って効かず、外れるはずの組が走って緑に数えられる。
import XCTest

final class DirectRunDeviceGateWiringTests: XCTestCase {
    private func source(_ name: String) throws -> String {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        return try String(contentsOf: root.appendingPathComponent("Sources/fleetest/\(name)"), encoding: .utf8)
    }

    func testSequentialInFleetestCallsTheGate() throws {
        XCTAssertTrue(try source("Fleetest.swift").contains("DirectRunDeviceGate.verdict("), "runSequential が入口を呼んでいない")
    }

    /// dry-run は外さない(全件を構文検査する。MCP の ft_dry_run と同じ)= 本番だけ照合する
    func testApiRunDirectCallsTheGateOnlyForTheRealRun() throws {
        let text = try source("ApiRunCommand.swift")
        XCTAssertTrue(text.contains("dryRun ? .run\n                : DirectRunDeviceGate.verdict("))
    }

    func testRetryHeadingsComeFromTheSharedRenderer() throws {
        for file in ["Fleetest.swift", "ApiRunCommand.swift", "ProfileRunner.swift"] {
            let text = try source(file)
            XCTAssertTrue(text.contains("RetrySummaryLines.lines("), file)
            XCTAssertFalse(text.contains("Results discarded and requeued"), "\(file) が見出しを自前で組んでいる")
        }
    }
}
