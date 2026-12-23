// 対象を渡さない ft_type(replace: false)でも、追記が置き換えになった回を赤にする(DSL のロケータなしの type と同じ判定 = `AppendOverwrite`)

import XCTest
import FTCore
@testable import fleetest_mcp

final class MCPAppendWithoutTargetTests: XCTestCase {

    private func tree(_ value: String) -> SnapshotResponse {
        var field = ElementInfo(ref: 1, type: "textField", identifier: "memo", label: nil, value: value, placeholder: "メモ",
                                enabled: true, frame: FTRect(x: 20, y: 100, width: 300, height: 44), depth: 1)
        field.focused = true
        return SnapshotResponse(sessionBundleID: "com.example.app", screen: FTRect(x: 0, y: 0, width: 402, height: 874),
                                elements: [field], truncatedCount: 0)
    }

    private func append(resultingIn value: String) async throws -> String {
        let fake = FakeDriver()
        fake.foregroundBundleID = "com.example.app"
        fake.snapshotResponse = tree("hello")
        fake.onSnapshot = { [weak self, unowned fake] in
            guard let self, fake.calls.contains(where: { $0.hasPrefix("type(") }) else { return }
            fake.snapshotResponse = self.tree(value)
        }
        let server = MCPServer(write: { _ in }, makeDriver: { _ in fake }, recordSnapshot: { _, _, _ in })
        server.settleWaitSeconds = 0
        return try await server.call(tool: "ft_type", args: ["text": "abc", "replace": false])
            .compactMap { $0["text"] as? String }.joined(separator: "\n")
    }

    func testReplacedContentFailsEvenWithoutATarget() async throws {
        do {
            let text = try await append(resultingIn: "abc")
            XCTFail(text)
        } catch {
            XCTAssertTrue("\(error)".contains("earlier content"), "\(error)")
            XCTAssertTrue("\(error)".contains("hello"), "\(error)")
        }
    }

    func testAppendedContentPasses() async throws {
        _ = try await append(resultingIn: "helloabc")
    }
}
