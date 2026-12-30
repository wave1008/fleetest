import XCTest
import FTCore
@testable import fleetest_mcp

final class MCPSystemAlertButtonFrameTests: XCTestCase {
    private func el(_ type: String, _ label: String, _ f: FTRect, depth: Int) -> ElementInfo {
        ElementInfo(ref: depth, type: type, identifier: nil, label: label, value: nil, placeholder: nil,
                    enabled: true, frame: f, depth: depth)
    }
    private func board(buttonFrame: FTRect, screenWidth: Double = 402) -> SnapshotResponse {
        SnapshotResponse(sessionBundleID: "com.apple.springboard", screen: FTRect(x: 0, y: 0, width: screenWidth, height: 874),
                         elements: [el("alert", "Allow?", FTRect(x: 28, y: 277, width: 366, height: 320), depth: 1),
                                    el("button", "許可しない", buttonFrame, depth: 2)], truncatedCount: 0)
    }

    /// 横向きで縦の座標のまま回ったボタン(枠がアラートの外)は、アラートと対で返り押せない。画面は縦と横の窓の和(縦長でない)。
    /// DSL(ruleToApply)と同じ `pressableFrame` を使うので、判定を緩めると落ちる
    func testButtonOutsideTheAlertFrameIsNotPressable() {
        let landscape = MCPServer.systemAlertButtons(in: board(buttonFrame: FTRect(x: -1.7, y: 293, width: 48, height: 288), screenWidth: 874))
        XCTAssertEqual(landscape.count, 1)
        XCTAssertNil(SystemAlertDismissal.pressableFrame(of: landscape[0].button, inAlert: landscape[0].alert, isDescendant: true,
                                                         screen: FTRect(x: 0, y: 0, width: 874, height: 874)))
        let portrait = MCPServer.systemAlertButtons(in: board(buttonFrame: FTRect(x: 40, y: 500, width: 340, height: 44)))
        XCTAssertEqual(SystemAlertDismissal.pressableFrame(of: portrait[0].button, inAlert: portrait[0].alert, isDescendant: true,
                                                           screen: FTRect(x: 0, y: 0, width: 402, height: 874)), portrait[0].button.frame)
    }

    /// 呼び手(pressSystemAlertButton)が共有判定を使っている(ソース走査)
    func testPressUsesTheSharedFrameJudgment() throws {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("Sources/fleetest-mcp/MCPServer+SystemAlertTap.swift")
        let text = try String(contentsOf: url, encoding: .utf8)
        XCTAssertTrue(text.contains("SystemAlertDismissal.pressableFrame("))
        // 押した後の照会: 同じ題が残れば Pressed と言わない・別の題が開けば続きを送らない(撃ち直しはどちらもしない)
        XCTAssertTrue(text.contains("if restFollows, let after = afterPress, after.present, after.title != alert.title {"))
        XCTAssertTrue(text.contains("if let after = afterPress, after.present, after.title == alert.title {"))
    }
}
