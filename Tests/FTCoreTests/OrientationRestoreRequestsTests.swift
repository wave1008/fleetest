// 向きを戻せなかったシナリオの事実が結果 JSON に残り、同じ台の次のシナリオの前に1回だけ取り出されること。

import XCTest
@testable import FTCore

final class OrientationRestoreRequestsTests: XCTestCase {
    func testRequestIsTakenOnceAndPerDevice() {
        let requests = OrientationRestoreRequests()
        requests.request(udid: "A")
        XCTAssertFalse(requests.take(udid: "B"))
        XCTAssertTrue(requests.take(udid: "A"))
        XCTAssertFalse(requests.take(udid: "A"))
    }

    /// 戻すのに失敗したら要求を戻して次のシナリオの前にまた試すが、続けて上限回失敗したら戻さない。成功で数え直す
    func testFailedRestoreIsRequeuedUntilTheConsecutiveLimit() {
        let requests = OrientationRestoreRequests()
        requests.request(udid: "A")
        XCTAssertTrue(requests.take(udid: "A"))
        XCTAssertTrue(requests.restoreFailed(udid: "A"), "1回目の失敗は次のシナリオの前にまた試す")
        XCTAssertTrue(requests.take(udid: "A"), "要求が戻っている")
        XCTAssertFalse(requests.restoreFailed(udid: "A"), "続けて上限回失敗したら諦める")
        XCTAssertFalse(requests.take(udid: "A"), "諦めたら要求は戻らない")
        XCTAssertTrue(OrientationRestoreRequests.failedMessage(label: "L", reason: "r", retrying: false).contains("not trying again"))
        requests.restoreSucceeded(udid: "A")
        XCTAssertTrue(requests.restoreFailed(udid: "A"), "成功で連続の数を捨てる")
    }

    func testFailureFactReachesTheRecordAndPassFlagIsUntouched() throws {
        var builder = ScenarioRecordBuilder(scenarioID: "S", variant: nil, platform: "ios", title: nil, worker: nil, mode: nil)
        var finished = ScenarioEvent(kind: "scenarioFinished")
        finished.passed = true
        finished.orientationRestoreFailure = "failed to restore original orientation: 422"
        builder.consume(finished)
        let record = builder.build(passed: true, timedOut: false, startedAt: Date(), durationMs: 1, packageRoot: nil)
        XCTAssertEqual(record.orientationRestoreFailure, "failed to restore original orientation: 422")
        XCTAssertTrue(record.passed)
        let data = try JSONEncoder().encode(record)
        XCTAssertTrue(String(decoding: data, as: UTF8.self).contains("orientationRestoreFailure"))
    }

    func testScenarioEndFailureMessageSaysTheToolRestoresIt() {
        let message = OrientationRestoreRequests.scenarioEndFailureMessage(
            reason: "422 ... Bring it back first (DSL: launchApp)")
        XCTAssertTrue(message.hasPrefix("failed to restore original orientation: 422"), message)
        XCTAssertTrue(message.contains("before the next scenario or at the end of the run"), message)
        XCTAssertTrue(message.contains("no change to the scenario is needed"), message)
    }

    func testNoteRawValue() {
        XCTAssertEqual(StepNote.coverOpenedBySwipe.rawValue, "cover-opened-by-swipe")
    }
}
