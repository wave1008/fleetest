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
