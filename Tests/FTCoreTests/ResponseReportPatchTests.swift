// iOS 実機の最初のフレームを Markdown レポートの該当ステップの行へ後から足す純粋な部分。
// 書き手との書式の一致は FTDSLTests の ScenarioReportWriterTests が突き合わせる。

import XCTest
@testable import FTCore

final class ResponseReportPatchTests: XCTestCase {

    private func response(firstFrame: Int? = nil, missing: ResponseMeasurementRecord.FirstFrameMissing? = nil)
        -> ResponseMeasurementRecord {
        ResponseMeasurementRecord(busyBeforeAction: false, quietWaitMs: 5, firstFrameMs: firstFrame,
                                  firstFrameMissing: missing)
    }

    // 行は `- <文> <応答の列> <!-- step N -->`(番号・所要時間は出さない。目印は応答を計測した行にだけ付く)

    func testInsertsBeforeReadyAndKeepsTheAnchor() {
        let md = "# T\n\n- tap \"#x\" · ready 69 ms <!-- step 5 -->\n- tap \"#y\" <!-- step 6 -->\n"
        let out = ResponseReportPatch.insertingFirstFrame(markdown: md, stepIndex: 5, response: response(firstFrame: 42))
        XCTAssertEqual(out, "# T\n\n- tap \"#x\" · first frame 42 ms · ready 69 ms <!-- step 5 -->\n- tap \"#y\" <!-- step 6 -->\n")
    }

    func testInsertsBeforeTheAnchorWhenThereIsNoReadyPart() {
        let md = "- tap \"#x\" <!-- step 5 -->\n"
        XCTAssertEqual(ResponseReportPatch.insertingFirstFrame(markdown: md, stepIndex: 5, response: response(firstFrame: 7)),
                       "- tap \"#x\" · first frame 7 ms <!-- step 5 -->\n")
        XCTAssertEqual(ResponseReportPatch.insertingFirstFrame(markdown: md, stepIndex: 5, response: response(missing: .noFrame)),
                       "- tap \"#x\" · first frame - (noFrame) <!-- step 5 -->\n")
    }

    func testInsertsBeforeAMissingReadyReason() {
        let md = "- tap · ready - (noTarget) <!-- step 5 -->\n"
        XCTAssertEqual(ResponseReportPatch.insertingFirstFrame(markdown: md, stepIndex: 5, response: response(firstFrame: 7)),
                       "- tap · first frame 7 ms · ready - (noTarget) <!-- step 5 -->\n")
    }

    func testStepNotFoundOrNothingToSayChangesNothing() {
        let md = "- tap <!-- step 5 -->\n"
        XCTAssertNil(ResponseReportPatch.insertingFirstFrame(markdown: md, stepIndex: 15, response: response(firstFrame: 7)))
        XCTAssertNil(ResponseReportPatch.insertingFirstFrame(markdown: md, stepIndex: 5, response: response()))
        // 番号の後方一致(15 と 5)を取り違えない
        XCTAssertNil(ResponseReportPatch.insertingFirstFrame(markdown: "- tap <!-- step 15 -->\n", stepIndex: 5,
                                                              response: response(firstFrame: 7)))
        XCTAssertNil(ResponseReportPatch.insertingFirstFrame(markdown: "- ✅ 5. tap — 1.10s\n", stepIndex: 5,
                                                              response: response(firstFrame: 7)), "目印の無い行は触らない")
    }

    func testAlreadyPatchedLineIsLeftAlone() {
        let md = "- tap · first frame 42 ms <!-- step 5 -->\n"
        XCTAssertNil(ResponseReportPatch.insertingFirstFrame(markdown: md, stepIndex: 5, response: response(firstFrame: 7)))
    }

    func testFailedStepLineKeepsItsFollowingReasonLine() {
        let md = "- ❌ tap \"#x\" (S.swift:12) · ready - (noTarget) <!-- step 5 -->\n  - element not found: ready 3 ms\n- tap <!-- step 6 -->\n"
        let out = ResponseReportPatch.insertingFirstFrame(markdown: md, stepIndex: 5, response: response(firstFrame: 42))
        XCTAssertEqual(out, "- ❌ tap \"#x\" (S.swift:12) · first frame 42 ms · ready - (noTarget) <!-- step 5 -->\n  - element not found: ready 3 ms\n- tap <!-- step 6 -->\n")
    }

    func testPatchingAppliesOnlyStepsWhoseResponseChanged() {
        func record(_ responses: [ResponseMeasurementRecord?]) -> ScenarioRunRecord {
            ScenarioRunRecord(
                scenarioID: "S", platform: "ios", passed: true, startedAt: "2026-01-01T00:00:00Z", durationMs: 1,
                steps: StepCountsRecord(total: responses.count, passed: responses.count),
                timeline: responses.enumerated().map {
                    TimelineStepRecord(index: $0.offset + 1, description: "d", status: "passed", response: $0.element)
                })
        }
        let before = record([response(), response(firstFrame: 9), nil])
        let after = record([response(firstFrame: 30), response(firstFrame: 9), nil])
        let md = "- a <!-- step 1 -->\n- b · first frame 9 ms <!-- step 2 -->\n- c\n"
        XCTAssertEqual(ResponseReportPatch.patching(markdown: md, before: before, after: after),
                       "- a · first frame 30 ms <!-- step 1 -->\n- b · first frame 9 ms <!-- step 2 -->\n- c\n")
        XCTAssertNil(ResponseReportPatch.patching(markdown: md, before: before, after: before))
    }
}
