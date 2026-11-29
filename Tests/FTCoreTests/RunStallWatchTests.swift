import XCTest
@testable import FTCore

/// run の終わりの停止を分ける測る口(OI-429): 閾値の境界・文言・キューの待ちの分岐の控え
final class RunStallWatchTests: XCTestCase {
    private let t0 = Date(timeIntervalSince1970: 1_000_000)

    private func report(idle: TimeInterval, phase: RunStallWatch.Phase = .lanes,
                        lanes: [String: RunStallWatch.LaneState] = [:], waits: [String: String] = [:]) -> String? {
        RunStallWatch.report(now: t0.addingTimeInterval(idle), lastProgress: t0, phase: phase, lanes: lanes,
                             queueWaits: waits, threshold: 600)
    }

    func testDefaultThresholdIsPinned() {
        XCTAssertEqual(RunStallWatch.stallThreshold, 600)
    }

    func testReportBoundary() {
        XCTAssertNil(report(idle: 599))
        XCTAssertNotNil(report(idle: 600))
        XCTAssertNotNil(report(idle: 612))
    }

    func testReportShowsPhaseAndLaneStates() throws {
        let lanes: [String: RunStallWatch.LaneState] = [
            "X": .running(scenario: "S0001", since: t0.addingTimeInterval(12)),
            "Y": .waitingForNext, "Z": .reviving, "W": .ended,
        ]
        let line = try XCTUnwrap(report(idle: 612, phase: .afterAll, lanes: lanes,
                                        waits: ["Y": "waiting for lane Z's S0002 to come back"]))
        XCTAssertTrue(line.contains("no progress for 612s"), line)
        XCTAssertTrue(line.contains("phase: running afterAll"), line)
        XCTAssertTrue(line.contains("X running S0001 for 600s"), line)
        XCTAssertTrue(line.contains("Y waiting for the next scenario (queue: waiting for lane Z's S0002 to come back)"), line)
        XCTAssertTrue(line.contains("Z reviving"), line)
        XCTAssertTrue(line.contains("W ended"), line)
    }

    func testStateReportsOncePerThresholdAndProgressResets() {
        let state = RunStallWatch.State(now: t0)
        XCTAssertNil(state.reportIfDue(now: t0.addingTimeInterval(599), queueWaits: [:], threshold: 600))
        XCTAssertNotNil(state.reportIfDue(now: t0.addingTimeInterval(660), queueWaits: [:], threshold: 600))
        XCTAssertNil(state.reportIfDue(now: t0.addingTimeInterval(720), queueWaits: [:], threshold: 600), "同じ停止の間は閾値ごとに1回")
        XCTAssertNotNil(state.reportIfDue(now: t0.addingTimeInterval(1260), queueWaits: [:], threshold: 600))
        state.progress(at: t0.addingTimeInterval(1300))
        XCTAssertNil(state.reportIfDue(now: t0.addingTimeInterval(1400), queueWaits: [:], threshold: 600))
    }

    // MARK: ScenarioQueue の待ちの控え

    private func item(_ id: String) -> ScenarioRunItem {
        ScenarioRunItem(info: ScenarioInfo(id: id, title: id, platform: "ios", placement: nil, order: nil), variant: nil)
    }

    func testQueueExposesWaitForOtherLanesReturnAndClearsAfterReturn() async throws {
        let queue = ScenarioQueue([item("A.s1")])
        await queue.laneJoined("L1")
        await queue.laneJoined("L2")
        let taken = await queue.next(lane: "L2")
        XCTAssertEqual(taken?.info.id, "A.s1")
        // L2 が A.s1 を走らせている間、L1 は戻りを待つ(対象外で戻る見込み)
        let stop = LockedValue<Bool>(false)
        let waiter = Task { await queue.next(lane: "L1", shouldStop: { stop.value }) }
        var seen: String?
        for _ in 0..<100 {
            seen = await queue.waitDescriptions()["L1"]
            if seen != nil { break }
            try await Task.sleep(for: .milliseconds(20))
        }
        let text = try XCTUnwrap(seen, "待ちの分岐が出ていない")
        XCTAssertTrue(text.contains("lane L2's A.s1"), text)
        XCTAssertTrue(text.contains("come back"), text)
        stop.value = true
        let result = await waiter.value
        XCTAssertNil(result)
        let after = await queue.waitDescriptions()
        XCTAssertTrue(after.isEmpty, "返った後は消える: \(after)")
    }

    func testQueueWithoutWaitExposesNothing() async {
        let queue = ScenarioQueue([item("A.s1")])
        await queue.laneJoined("L1")
        _ = await queue.next(lane: "L1")
        let waits = await queue.waitDescriptions()
        XCTAssertTrue(waits.isEmpty)
    }
}
