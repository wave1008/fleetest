import XCTest
@testable import FTCore

/// OI-801: 可視性検証が注記の無いまま段の途中で緑に降りた回に、降りた段の名前を trace へ残す(判定は変えない)
final class VisibilityPassTraceTests: XCTestCase {
    private func run(guardOn: Bool) async -> StepOutcome {
        let element = ElementInfo(ref: 1, type: "staticText", identifier: "msg", label: "hello", value: nil, placeholder: nil,
                                  enabled: true, frame: FTRect(x: 0, y: 0, width: 100, height: 20), depth: 0)
        let driver = FakeAppDriver(name: "primary", log: CallLog(), snapshotElements: [[element]], screenshots: [StepExecutorTests.blankPNG])
        let executor = StepExecutor(driver: driver, delegate: nil, occlusionOCRMode: .off, fmVisibilityCheckEnabled: true,
                                    isAndroid: false, tunables: RunTunables())
        return await executor.execute(FlowStep(assert: "exists", locator: FlowLocator(id: "msg"), timeout: 0, occlusionGuard: guardOn))
    }

    /// FM も OCR も無い構成は V6(noStageConfigured)で降りる = その名前が残る
    func testEarlyExitRecordsTheStageName() async {
        let outcome = await run(guardOn: true)
        XCTAssertTrue(outcome.status.isSuccess, "\(outcome.status)")
        let entry = outcome.trace.first { $0.stage == StepTraceStage.visibilityPass.rawValue }
        XCTAssertEqual(entry?.facts["stage"], "noStageConfigured", "\(outcome.trace)")
    }

    /// 照合が無効(段 entry)は残さない
    func testDisabledGuardLeavesNoTrace() async {
        let outcome = await run(guardOn: false)
        XCTAssertNil(outcome.trace.first { $0.stage == StepTraceStage.visibilityPass.rawValue }, "\(outcome.trace)")
    }
}

/// OI-801: 足切りが測った sd と閾値を足跡の欄へ載せる(測っていない回は欄ごと無い)
final class VisibilityInkFactsTests: XCTestCase {
    func testMeasuredSdAndThresholdAreRecorded() {
        XCTAssertEqual(StepTraceFormat.inkFacts(sd: 8.894, threshold: 12), ["sd": "8.89", "inkThreshold": "12.00"])
    }

    func testUnmeasuredOrNonFiniteSdLeavesNoFields() {
        XCTAssertEqual(StepTraceFormat.inkFacts(sd: nil, threshold: 12), [:])
        XCTAssertEqual(StepTraceFormat.inkFacts(sd: .nan, threshold: 12), [:])
    }

    /// 段の配線(緑の降り口と赤の降り口が足跡へ載せる)はソースで固定する
    func testPipelineWiresBothSides() throws {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Sources/FTCore/StepExecutor+VisibilityPipeline.swift")
        let source = try String(contentsOf: url, encoding: .utf8)
        XCTAssertTrue(source.contains("trace(.visibilityPass, facts: [\"stage\": name].merging(inkFacts(evidence))"))
        XCTAssertTrue(source.contains("trace(.visibilityInk, facts: facts)"))
        XCTAssertTrue(source.contains("e.sd = sd\n                return .pass(.keep)"))
    }
}
