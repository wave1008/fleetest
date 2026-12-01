// 契約: 他の ft_* と同じ書き方で渡されがちな引数のそろい。木を返す道具は interactiveOnly / expandBulk を受けて引き継ぎ、
// 受けない引数(木を常に返す道具の snapshotAfter・run を pid で引く道具の project)は無視したと言うときに理由を添える。
// 列挙の値に DSL の書き方(`.down`)を渡したら、受け入れずに外し方を言う(緩めると DSL と割れる = DR-3)

import XCTest
import FTCore
@testable import fleetest_mcp

final class MCPArgumentParityTests: XCTestCase {

    private func properties(_ tool: String) -> [String: Any] {
        let definition = MCPServer.toolDefinitions.first { $0["name"] as? String == tool }
        return ((definition?["inputSchema"] as? [String: Any])?["properties"] as? [String: Any]) ?? [:]
    }

    func testTreeReturningToolsTakeTheTreeShapingArguments() {
        for tool in ["ft_rotate", "ft_fold", "ft_scroll_to"] {
            let props = properties(tool)
            XCTAssertNotNil(props["interactiveOnly"], "\(tool) が interactiveOnly を受けない")
            XCTAssertNotNil(props["expandBulk"], "\(tool) が expandBulk を受けない")
        }
    }

    /// 木を返す口は指定を覚え・引き継ぐ(`inheritingSnapshotFilters`)
    func testRotateAndFoldInheritTheTreeFilters() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        for (file, function) in [("MCPServer+GesturesTools.swift", "func ftRotate("), ("MCPServer+FoldTool.swift", "func ftFold(")] {
            let source = try String(contentsOf: root.appendingPathComponent("Sources/fleetest-mcp/\(file)"), encoding: .utf8)
            let start = try XCTUnwrap(source.range(of: function))
            let rest = source[start.upperBound...]
            // 本体は次の同じ字下げの宣言(修飾子付きの func も)まで
            let body = rest.range(of: #"\n    (?:@\w+ )?(?:(?:private|fileprivate|static|public|nonisolated) )*func "#, options: .regularExpression)
                .map { rest[..<$0.lowerBound] } ?? rest
            XCTAssertTrue(body.contains("inheritingSnapshotFilters(args)"), "\(function) が指定を引き継がない")
            XCTAssertFalse(body.contains("snapshotBody(rotated, driver: rotateDriver, args: args")
                || body.contains("snapshotBody(settled.snapshot, driver: foldDriver, args: args"),
                "\(function) が引き継いだ args でなく素の args で木を書いている")
        }
    }

    func testSnapshotAfterOnAlwaysTreeToolsSaysWhy() {
        for tool in ["ft_rotate", "ft_fold", "ft_scroll_to"] {
            let note = MCPServer.unknownArgumentNote(tool: tool, args: ["snapshotAfter": true])
            XCTAssertTrue(note.contains("always replies with the resulting tree"), "\(tool): \(note)")
            // 操作の道具でも読み方だけの欄は断らない(注記で通す)
            XCTAssertNil(MCPServer.unknownArgumentRefusal(tool: tool, args: ["snapshotAfter": true]), tool)
        }
    }

    func testProjectOnRunToolsSaysThePidAloneFindsTheRun() {
        let note = MCPServer.unknownArgumentNote(tool: "ft_run_status", args: ["project": "E2E-iOS"])
        XCTAssertTrue(note.contains("by pid alone"), note)
        let stop = MCPServer.unknownArgumentNote(tool: "ft_stop_run", args: ["project": "E2E-iOS"])
        XCTAssertTrue(stop.contains("by pid alone"), stop)
    }

    func testDSLSpellingOfAnEnumValueIsRefusedWithHowToWriteIt() throws {
        let message = try XCTUnwrap(MCPServer.enumValueRefusal(tool: "ft_scroll_to", args: ["direction": ".down"]))
        XCTAssertTrue(message.contains("write down without the leading \".\""), message)
        XCTAssertTrue(message.hasSuffix("— nothing was sent"), message)
        // 先頭の . を外しても候補に無い値・. の無い打ち間違いには添えない
        let other = try XCTUnwrap(MCPServer.enumValueRefusal(tool: "ft_scroll_to", args: ["direction": ".sideways"]))
        XCTAssertFalse(other.contains("leading"), other)
        let plain = try XCTUnwrap(MCPServer.enumValueRefusal(tool: "ft_scroll_to", args: ["direction": "Down"]))
        XCTAssertFalse(plain.contains("leading"), plain)
    }
}
