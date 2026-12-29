// 並列 run の標準出力は、シナリオに属する行をそのシナリオの節(▶ から → の行まで)の中に出す。

import XCTest
@testable import FTCore

final class ScenarioLogBufferTests: XCTestCase {
    private let first = URL(fileURLWithPath: "/tmp/A.S0010")
    private let second = URL(fileURLWithPath: "/tmp/A.S0020")

    private func run(_ events: [RunEvent], quiet: Bool = false) -> [String] {
        var buffer = ScenarioLogBuffer(quiet: quiet)
        return events.compactMap { buffer.consume($0, lines: RunLogFormatter.lines(for: $0)) }
    }

    private func started(_ url: URL) -> RunEvent {
        .flowStarted(worker: "w", flowURL: url, flowName: url.lastPathComponent, isDirty: false)
    }

    private func finished(_ url: URL, passed: Bool) -> RunEvent {
        .flowFinished(worker: "w", flowURL: url, passed: passed, reportURL: nil, fm: nil, notApplicableReason: nil)
    }

    private func skippedScene(_ url: URL) -> RunEvent {
        .sceneFinished(worker: "w", flowURL: url, scene: 3, sceneTitle: "x", passed: true, skipped: true)
    }

    func testSkippedSceneLineStaysInsideItsScenarioSection() {
        for quiet in [false, true] {
            let out = run([started(first), started(second), skippedScene(second),
                           finished(first, passed: true), finished(second, passed: false)], quiet: quiet)
            XCTAssertEqual(out.count, 2, "\(out)")
            XCTAssertFalse(out[0].contains("skipped (not run)"), out[0])
            let lines = out[1].components(separatedBy: "\n")
            let header = lines.firstIndex { $0.hasPrefix("▶ A.S0020") }
            let skip = lines.firstIndex { $0.contains("scene 3: x — skipped (not run)") }
            let result = lines.firstIndex { $0.contains("→ ❌ failed") }
            XCTAssertNotNil(header)
            XCTAssertNotNil(skip)
            XCTAssertNotNil(result)
            if let header, let skip, let result { XCTAssertTrue(header < skip && skip < result, out[1]) }
        }
    }

    /// 代役の印は結果の行にだけ付き、使っていないシナリオの行は変わらない
    func testStandInMarksOnFinishLines() {
        let usage = StubUsage(stubs: 1, fakes: ["Shop"], stubReplies: 1, fakeReplies: 1, realReplies: 0)
        let marked = RunEvent.flowFinished(worker: "w", flowURL: first, passed: false,
                                           reportURL: URL(fileURLWithPath: "/tmp/r.md"), fm: nil,
                                           notApplicableReason: nil, stubUsage: usage)
        XCTAssertEqual(RunLogFormatter.lines(for: marked), ["  → ❌ failed [STUB][FAKE] — report: /tmp/r.md", ""])
        XCTAssertEqual(RunLogFormatter.lines(for: finished(first, passed: true)), ["  → ✅ passed", ""])

        var event = ScenarioEvent(kind: "scenarioFinished")
        event.scenario = "A.S0010"; event.passed = true
        XCTAssertEqual(ScenarioLogFormatter.lines(for: event, showsComments: true), ["S0010: ✅ passed"])
        XCTAssertEqual(ScenarioLogFormatter.lines(for: event, showsComments: false), ["  → ✅ passed"])
        event.stubUsage = usage
        XCTAssertEqual(ScenarioLogFormatter.lines(for: event, showsComments: true), ["S0010: ✅ passed [STUB][FAKE]"])
        XCTAssertEqual(ScenarioLogFormatter.lines(for: event, showsComments: false), ["  → ✅ passed [STUB][FAKE]"])

        var buffer = ScenarioLogBuffer(quiet: true)
        let passedWithStub = RunEvent.flowFinished(worker: "w", flowURL: first, passed: true, reportURL: nil, fm: nil,
                                                   notApplicableReason: nil, stubUsage: usage)
        XCTAssertEqual(buffer.consume(passedWithStub, lines: []), "✅ A.S0010 [STUB][FAKE]")
    }

    func testEventsOutsideScenariosAreNotHeldBack() {
        let out = run([started(first), .workerLog(worker: "w", message: "hello")])
        XCTAssertEqual(out, ["ℹ️ [w] hello"])
    }

    func testLinesHeldForARequeuedScenarioSurviveASkip() {
        let out = run([started(first), skippedScene(first),
                       .flowSkipped(worker: nil, flowURL: first, reason: "no worker")])
        XCTAssertEqual(out.count, 1, "\(out)")
        XCTAssertTrue(out[0].contains("skipped (not run)"), out[0])
        XCTAssertTrue(out[0].contains("Cannot run"), out[0])
    }
}
