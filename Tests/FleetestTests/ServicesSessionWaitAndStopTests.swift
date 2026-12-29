// 初期化サービスの完了で満たす待ちと、pull / build の途中の中断の扱い

import FTServices
import XCTest
@testable import fleetest

final class ServicesSessionWaitAndStopTests: XCTestCase {
    private func source() throws -> String {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        return try String(contentsOf: root.appendingPathComponent("Sources/fleetest/ServicesSession.swift"), encoding: .utf8)
    }

    func testCompletionSatisfiesEveryConditionOnTheInitService() throws {
        XCTAssertEqual(ServicesSession.keysSatisfiedByCompletion("migrate"),
                       ["migrate|service_started", "migrate|service_healthy", "migrate|service_completed_successfully"])
        XCTAssertTrue(try source().contains("satisfied.formUnion(Self.keysSatisfiedByCompletion(launch.service))"))
    }

    func testAStoppedChildIsAnInterruptionNotAFailure() {
        let interrupt = RunInterruptState(recorder: nil, notice: "stop", forceExit: { _ in })
        interrupt.requestStop()
        let cli = RuntimeCLI(runtime: LocatedRuntime(kind: .apple, executable: "/usr/bin/false", endpoint: "e"))
        XCTAssertThrowsError(try cli.runLongStoppingOnInterrupt(
            ["x"], label: "the pull", interrupt: interrupt, phase: "the image pull", log: { _ in })) {
            XCTAssertTrue($0 is RunInterruptedBeforeStartError, "\($0)")
        }
        XCTAssertNoThrow(try cli.runLongStoppingOnInterrupt(
            ["x"], label: "the pull", interrupt: nil, phase: "the image pull", log: { _ in }))
    }

    func testEveryLongRuntimeCommandOfARunGoesThroughTheCheck() throws {
        XCTAssertFalse(try source().contains("cli.runLong("))
    }
}
