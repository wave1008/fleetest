// MCP の iOS は profile 無しなら常に XCUITest(`MCPBridgeFollowingTests` が経路を固定)。ツールの説明文が「profile: を渡せば
// 別のモードになる」と存在しない切替を案内していた(ft_double_tap・ft_pinch)ので、説明文の側を縛る。

import XCTest
@testable import fleetest_mcp

final class IOSModeWordingTests: XCTestCase {

    private func description(_ tool: String) -> String {
        MCPServer.toolDefinitions.first { $0["name"] as? String == tool }?["description"] as? String ?? ""
    }

    func testNoToolDescriptionPromisesAModeSwitchThroughProfile() {
        let offenders = MCPServer.toolDefinitions.compactMap { def -> String? in
            guard let name = def["name"] as? String, let text = def["description"] as? String,
                  text.contains("pass profile:") else { return nil }
            return name
        }
        XCTAssertEqual(offenders, [], "モードを変えるのは ft_launch の iosMode だけ(profile の受け渡しでモードが変わると説明しない): \(offenders)")
        XCTAssertTrue(description("ft_double_tap").contains("XCUITest only"), description("ft_double_tap"))
    }

    func testRunScenarioNoteSaysWhichModeRanAndWhy() {
        let profile = MCPServer.iosRunModeNote(mode: "inapp-boost", fromProfile: true, physical: false)
        XCTAssertTrue(profile.contains("inapp-boost mode") && profile.contains("run profile's iOS mode"), profile)
        let direct = MCPServer.iosRunModeNote(mode: "xcuitest", fromProfile: false, physical: false)
        XCTAssertTrue(direct.contains("xcuitest mode") && direct.contains("without profile always uses XCUITest"), direct)
        XCTAssertFalse(direct.contains("ft_run_scenario always runs iOS through XCUITest"))
        // 実機は MCP では注入しない: 「プロファイルのモードで走った」と言うと、inapp-boost のプロファイルの本番との割れを隠す
        let physical = MCPServer.iosRunModeNote(mode: "xcuitest", fromProfile: true, physical: true)
        XCTAssertTrue(physical.contains("physical device through XCUITest only"), physical)
        XCTAssertFalse(physical.contains("run profile's iOS mode"), physical)
    }
}
