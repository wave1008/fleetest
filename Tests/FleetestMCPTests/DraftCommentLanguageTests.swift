// ft_draft_scenario の `commentLanguage`(必須 ja / en)。下書きの各コマンド行の前に説明コメントが付くこと・
// 無い/範囲外は撃つ前に断ることを固定する(DR-271)。

import XCTest
import FTCore
@testable import fleetest_mcp

final class DraftCommentLanguageTests: XCTestCase {

    private var driver: FakeDriver!
    private var server: MCPServer!

    override func setUp() {
        super.setUp()
        driver = FakeDriver()
        let fake = driver!
        server = MCPServer(write: { _ in }, makeDriver: { _ in fake }, recordSnapshot: { _, _, _ in })
        driver.snapshotResponse = SnapshotResponse(
            sessionBundleID: "com.example.app", screen: FTRect(x: 0, y: 0, width: 390, height: 844),
            elements: [ElementInfo(ref: 1, type: "button", identifier: "login_btn", label: "ログイン", value: nil,
                                   placeholder: nil, enabled: true,
                                   frame: FTRect(x: 10, y: 20, width: 100, height: 40), depth: 1)],
            truncatedCount: 0)
    }

    private func bodyText(_ content: [[String: Any]]) -> String {
        content.compactMap { $0["text"] as? String }.joined(separator: "\n")
    }

    private func tapOnce() async throws {
        _ = try await server.call(tool: "ft_launch", args: ["bundleId": "com.example.app"])
        _ = try await server.call(tool: "ft_snapshot", args: [:])
        _ = try await server.call(tool: "ft_tap", args: ["ref": 1])
    }

    func testJapaneseCommentsUseTheNameShownOnScreen() async throws {
        try await tapOnce()
        let text = bodyText(try await server.call(tool: "ft_draft_scenario", args: ["commentLanguage": "ja"]))
        XCTAssertTrue(text.contains("// アプリを起動する"), text)
        XCTAssertTrue(text.contains("// 「ログイン」をタップする\n                    tap(\"#login_btn\")"), text)
    }

    func testEnglishComments() async throws {
        try await tapOnce()
        let text = bodyText(try await server.call(tool: "ft_draft_scenario", args: ["commentLanguage": "en"]))
        XCTAssertTrue(text.contains("// Tap \"ログイン\"\n                    tap(\"#login_btn\")"), text)
    }

    func testMissingOrUnknownLanguageIsRefused() async throws {
        try await tapOnce()
        for args in [[:], ["commentLanguage": "fr"], ["commentLanguage": ""]] as [[String: Any]] {
            do {
                _ = try await server.call(tool: "ft_draft_scenario", args: args)
                XCTFail("commentLanguage \(args) が通った")
            } catch {
                XCTAssertTrue(error.localizedDescription.contains("commentLanguage"), error.localizedDescription)
            }
        }
    }
}
