import XCTest
@testable import FTCore

/// 同じ run で旧セレクタがそのまま解決した場所は書き戻さない
final class HealWriteBackPartlyOutdatedTests: XCTestCase {

    private func plan(_ suggestions: [HealWriteBack.Suggestion]) -> HealWriteBack.Plan {
        HealWriteBack.plan(suggestions, scenariosDir: "/p/scenarios", projectDirNames: ["p"],
                           currentDirectory: "/p", fileExists: { _ in true })
    }

    private func suggestion(_ new: String?, line: Int = 3, old: String = "#v1",
                            file: String = "scenarios/A.swift") -> HealWriteBack.Suggestion {
        HealWriteBack.Suggestion(scenarioID: "A.s", file: file, line: line, oldSelector: old, newSelector: new)
    }

    func testDirectResolutionOfTheSameLineAndSelectorBlocksTheRewrite() {
        for direct in [suggestion(nil), suggestion(nil, file: "/runner/p/scenarios/A.swift")] {
            for order in [[suggestion("#v2"), direct], [direct, suggestion("#v2")]] {
                let result = plan(order)
                XCTAssertEqual(result.fixes, [])
                XCTAssertEqual(result.skipped.count, 1)
                XCTAssertTrue(result.skipped.first?.reason.contains("only under some conditions") == true)
            }
        }
    }

    func testDirectResolutionElsewhereDoesNotBlock() {
        for other in [suggestion(nil, line: 4), suggestion(nil, old: "#other"),
                      suggestion(nil, file: "scenarios/B.swift")] {
            let result = plan([suggestion("#v2"), other])
            XCTAssertEqual(result.fixes.map(\.newSelector), ["#v2"])
            XCTAssertEqual(result.skipped, [])
        }
        XCTAssertEqual(plan([suggestion(nil)]), HealWriteBack.Plan(fixes: [], skipped: []))
    }

    /// 子の step イベント → 記録 → 書き戻しの材料(run の経路)と、イベントから直接(MCP の経路)
    func testDirectSelectorTravelsThroughRecordAndEvent() throws {
        var event = ScenarioEvent(kind: "step")
        event.scenario = "A.s"
        event.status = "passed"
        event.file = "scenarios/A.swift"
        event.line = 3
        event.directSelector = "#v1"
        XCTAssertEqual(HealWriteBack.suggestion(from: event, fallbackScenarioID: "x"), suggestion(nil))

        var builder = ScenarioRecordBuilder(scenarioID: "A.s", variant: nil, platform: "android",
                                            title: nil, worker: nil, mode: nil)
        builder.consume(event)
        builder.consume(event)
        let record = builder.build(passed: true, timedOut: false, startedAt: Date(), durationMs: 1, packageRoot: nil)
        let decoded = try JSONDecoder().decode(ScenarioRunRecord.self, from: JSONEncoder().encode(record))
        XCTAssertEqual(HealWriteBack.suggestions(from: [decoded]), [suggestion(nil)])

        event.directSelector = nil
        XCTAssertNil(HealWriteBack.suggestion(from: event, fallbackScenarioID: "x"))
    }
}
