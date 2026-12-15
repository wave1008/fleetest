// ft_batch の `scroll: .noScroll` の明示を FlowStep.noScroll へ写す(DSL の tapImpl 等と同じ。DR-332)。
// 写さないと、バッチで通った行をシナリオへ写したときだけ救済の払いを止めて赤になる(MCP と DSL で割れる)

import XCTest
@testable import FTCore
@testable import fleetest_mcp

final class BatchNoScrollMarkTests: XCTestCase {
    func testExplicitNoScrollIsCarriedOnTapTypeAndClearInput() throws {
        let cases: [(String, [String: Any])] = [
            ("tap", ["selector": "#row"]),
            ("type", ["selector": "#field", "text": "a"]),
            ("clearInput", ["selector": "#field"]),
        ]
        for (command, base) in cases {
            let builder = try XCTUnwrap(MCPServer.batchStepBuilders[command], command)
            var explicit = base
            explicit["scroll"] = "noScroll"
            let marked = try builder.build(explicit).step
            XCTAssertEqual(marked.noScroll, true, command)
            XCTAssertNil(marked.direction, command)
            XCTAssertNil(try builder.build(base).step.noScroll, "\(command): 省略は印を載せない")
            var down = base
            down["scroll"] = "down"
            XCTAssertNil(try builder.build(down).step.noScroll, "\(command): 向きの指定は印を載せない")
            // 下書き(ft_draft_scenario)へ写すと `.noScroll` が戻る(落とすと写したシナリオだけ救済の払いを撃つ)
            let drafted = ScenarioCodeGen.command(for: marked) ?? ""
            XCTAssertTrue(drafted.contains("scroll: .noScroll"), "\(command): \(drafted)")
            XCTAssertFalse((ScenarioCodeGen.command(for: try builder.build(base).step) ?? "").contains("scroll:"), command)
        }
    }
}
