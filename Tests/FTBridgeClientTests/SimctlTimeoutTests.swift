import XCTest
@testable import FTBridgeClient

/// 時限の無い simctl / devicectl は、CoreSimulator が詰まると無期限に返らず呼び手ごと止まる(MCP は全部の呼び出しが止まる)
final class SimctlTimeoutTests: XCTestCase {
    func testValuesArePinned() {
        XCTAssertEqual(SimctlTimeout.command, 60)
        XCTAssertEqual(SimctlTimeout.copy, 600)
        XCTAssertEqual(SimctlTimeout.shutdownAll, 100)
    }

    /// Sources の全部の `Shell.run` のうち simctl / devicectl を起こすものは時限を持つ(引数を変数で渡す形は見えない)
    func testEverySimctlCallCarriesATimeout() throws {
        let sources = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("Sources")
        let files = try XCTUnwrap(FileManager.default.enumerator(at: sources, includingPropertiesForKeys: nil))
        var seen = 0
        var untimed: [String] = []
        for case let file as URL in files where file.pathExtension == "swift" {
            for call in try ShellCallScanner.calls(in: file) where call.contains("\"simctl\"") || call.contains("\"devicectl\"") {
                seen += 1
                if !call.contains("timeout:") { untimed.append("\(file.lastPathComponent): \(call)") }
            }
        }
        XCTAssertGreaterThan(seen, 30, "走査が呼び出しを拾えていない")
        XCTAssertEqual(untimed, [])
    }
}
