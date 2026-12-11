// iOS でアプリ自身のアラートが前面のときの ft_scroll_to の失敗文は、アラートの名指しと閉じ方を MCP の分岐(`frontInAppAlertWithButtons`)が
// 1回だけ言う。executor の探索の失敗文の名指し(`namesInAppAlertInSearchFailure`)を切り忘れると、同じアラートを2回名指す

import XCTest
import FTCore
@testable import fleetest_mcp

final class MCPScrollToInAppAlertTests: XCTestCase {
    func testAlertIsNamedOnceWhenTheSearchFailsBehindIt() async {
        let driver = FakeDriver()
        func el(_ ref: Int, _ type: String, _ label: String, _ frame: FTRect, depth: Int) -> ElementInfo {
            ElementInfo(ref: ref, type: type, identifier: nil, label: label, value: nil, placeholder: nil,
                        enabled: true, frame: frame, depth: depth)
        }
        driver.snapshotResponse = SnapshotResponse(
            sessionBundleID: "com.example.app", screen: FTRect(x: 0, y: 0, width: 400, height: 800),
            elements: [el(1, "alert", "確認", FTRect(x: 60, y: 350, width: 280, height: 160), depth: 1),
                       el(2, "button", "キャンセル", FTRect(x: 60, y: 460, width: 140, height: 50), depth: 2),
                       el(3, "button", "OK", FTRect(x: 200, y: 460, width: 140, height: 50), depth: 2)],
            truncatedCount: 0)
        driver.foregroundBundleID = "com.example.app"  // 前面に居る = 探索が「何も動かなかった」の分岐で止まる(居ないと前面を離れた文に着く)
        let server = MCPServer(write: { _ in }, makeDriver: { _ in driver }, recordSnapshot: { _, _, _ in })
        do {
            _ = try await server.call(tool: "ft_scroll_to", args: ["selector": "#behind", "maxSwipes": 2])
            XCTFail("アラートの裏の要素への ft_scroll_to が成功した")
        } catch {
            let message = error.localizedDescription
            XCTAssertTrue(message.contains("scrolling cannot move the screen behind the alert, so close it first"), "MCP のアラートの分岐に着いた: \(message)")
            XCTAssertTrue(message.contains("nothing moved"), "探索の「何も動かなかった」の分岐を通った: \(message)")
            XCTAssertFalse(message.contains("(the app's own alert)"), "executor の名指しが重なった: \(message)")
            XCTAssertFalse(message.contains("waitSeconds:"), "アラートの前面で待ちを勧めた(名指しを切っても待ちは外す): \(message)")
        }
    }
}
