// 折り返した文中リンクを直に押すときの MCP の案内(判定は FTCore の LinkTextLocator.androidParagraphOfMissedLink)

import XCTest
import FTCore
@testable import fleetest_mcp

final class RefGuardWrappedLinkTests: XCTestCase {

    private func element(_ ref: Int, _ type: String, _ label: String?, id: String? = nil, depth: Int,
                         _ x: Double, _ y: Double, _ width: Double, _ height: Double) -> ElementInfo {
        ElementInfo(ref: ref, type: type, identifier: id, label: label, value: nil, placeholder: nil, enabled: true,
                    frame: FTRect(x: x, y: y, width: width, height: height), depth: depth, keptDepth: depth)
    }

    func testTheWarningPointsAtLinkTextOnTheParagraph() {
        let tree = [element(1, "other", nil, id: "txt_terms", depth: 0, 48, 537, 1184, 174),
                    element(2, "staticText", "続行すると", depth: 1, 36, 525, 330, 114),
                    element(3, "button", "利用規約", depth: 1, 339, 525, 270, 114),
                    element(4, "staticText", "と", depth: 1, 582, 525, 87, 114),
                    element(5, "button", "プライバシーポリシー", depth: 1, 36, 525, 1179, 201),
                    element(6, "staticText", "に同意したものとみなされます。", depth: 1, 96, 612, 933, 114)]
        func warning(_ index: Int, isAndroid: Bool = true, operation: String = "tap") -> String {
            RefGuard.wrappedLinkWarning(tree[index], in: tree, isAndroid: isAndroid, scale: 3, operation: operation)
        }
        XCTAssertTrue(warning(4).contains("linkText: \"プライバシーポリシー\""), warning(4))
        XCTAssertTrue(warning(4).contains("txt_terms"), warning(4))
        XCTAssertEqual(warning(2), "", "1行に収まるリンク")
        XCTAssertEqual(warning(4, isAndroid: false), "")
        XCTAssertEqual(warning(4, operation: "long press"), "", "linkText: は ft_tap だけ")
    }
}
