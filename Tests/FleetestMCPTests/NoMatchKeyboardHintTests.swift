import XCTest
import FTCore
@testable import fleetest_mcp

/// 一致なしの断りの「木に無い理由の候補」。iOS でもキーボードが出ていれば閉じる手を先に言う
/// (Compose Multiplatform の iOS は窓をキーボードの上へ詰め、下の要素が木から消える)
final class NoMatchKeyboardHintTests: XCTestCase {
    private func snapshot(keyboard: FTRect?) -> SnapshotResponse {
        SnapshotResponse(sessionBundleID: "com.ftester.e2e",
                         screen: FTRect(x: 0, y: 0, width: 375, height: 667),
                         elements: [], truncatedCount: 0, keyboardFrame: keyboard)
    }

    /// 全画面のキーボードで木が空なら、窓ごと隠れていると言う(縮みの文言にしない)
    func testFullScreenKeyboardHidingTheTreeIsNamed() {
        let snap = SnapshotResponse(sessionBundleID: "com.ftester.e2e", screen: FTRect(x: 0, y: 0, width: 2340, height: 1080),
                                    elements: [], truncatedCount: 0, keyboardFrame: FTRect(x: 136, y: 77, width: 2204, height: 1003))
        let hint = MCPServer.hiddenOrOffscreenHint(in: snap, isAndroid: true)
        XCTAssertTrue(hint.contains("full-screen soft keyboard"), hint)
        XCTAssertFalse(hint.contains("what sits below it leaves the tree"), hint)
    }

    /// iPad のテンキーの吹き出しだけの木は、吹き出しを名指しする(スクロールを勧めない)
    func testKeypadPopoverHidingTheAppIsNamed() {
        let popover = ElementInfo(ref: 1, type: "other", identifier: KeypadPopover.layoutIdentifier, label: nil, value: nil,
                                  placeholder: nil, enabled: true, frame: FTRect(x: 300, y: 300, width: 320, height: 300), depth: 0)
        let snap = SnapshotResponse(sessionBundleID: "com.ftester.e2e", screen: FTRect(x: 0, y: 0, width: 834, height: 1210),
                                    elements: [popover], truncatedCount: 0)
        let hint = MCPServer.hiddenOrOffscreenHint(in: snap, isAndroid: false)
        XCTAssertTrue(hint.contains(KeypadPopover.fact), hint)
        XCTAssertTrue(hint.contains("ft_hide_keyboard"), hint)
        XCTAssertFalse(hint.contains("ft_scroll_to"), hint)
    }

    func testIOSWithKeyboardUpSaysCloseIt() {
        let hint = MCPServer.hiddenOrOffscreenHint(in: snapshot(keyboard: FTRect(x: 0, y: 399, width: 375, height: 268)),
                                                   isAndroid: false)
        XCTAssertTrue(hint.contains("ft_hide_keyboard"), hint)
        XCTAssertFalse(hint.contains("ft_scroll_to"), hint)
    }

    func testIOSWithoutKeyboardSaysScroll() {
        let hint = MCPServer.hiddenOrOffscreenHint(in: snapshot(keyboard: nil), isAndroid: false)
        XCTAssertTrue(hint.contains("ft_scroll_to"), hint)
    }

    /// 隠れたキーボードは画面の外の矩形で来る(`KeyboardWait.isShown` が出ていないと読む)
    func testIOSWithOffscreenKeyboardFrameSaysScroll() {
        let hint = MCPServer.hiddenOrOffscreenHint(in: snapshot(keyboard: FTRect(x: 0, y: 667, width: 375, height: 268)),
                                                   isAndroid: false)
        XCTAssertTrue(hint.contains("ft_scroll_to"), hint)
    }
}
