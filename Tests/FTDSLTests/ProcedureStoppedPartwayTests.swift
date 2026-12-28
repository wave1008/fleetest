import XCTest
@testable import FTDSL
import FTCore

/// procedure の中で対象外になった回は、畳んだ中の成功を締めの行の理由に残す
final class ProcedureStoppedPartwayTests: XCTestCase {

    private func run(_ body: @escaping (FTDriveCore) -> Void) -> [DSLStepRecord] {
        let core = FTDriveCore(driver: NoDeviceDriver(), platform: "ios", app: "com.example.app",
                               scenarioID: "T.S0010", scenarioTitle: "t",
                               delegate: nil, healingEnabled: false, tunables: RunTunables(), dryRun: false,
                               fingerprintCacheURL: URL(fileURLWithPath: NSTemporaryDirectory())
                                   .appendingPathComponent("ft-procedure-partway-\(UUID().uuidString).json"),
                               emit: { _ in })
        FTRuntime.bootstrap(core: core, dslThread: Thread.current)
        defer { FTRuntime.tearDown() }
        scenario { scene(1, "s") { action { body(core) } } }
        return core.finalRecord.scenes.flatMap(\.steps)
    }

    private func closingReason(_ steps: [DSLStepRecord]) -> String? {
        guard let closing = steps.last(where: { $0.command == "procedure" }),
              case .skipped(let reason) = closing.status, !closing.continuesLine else { return nil }
        return reason
    }

    func testClosingStepNamesTheStepsThatRanBeforeNotApplicable() {
        let steps = run { core in
            procedure("手順") {
                "a".thisIs("a")
                core.skipScenarioNotApplicable(description: "fold", command: "fold", reason: "not foldable",
                                               file: #filePath, line: #line)
                "b".thisIs("b")
            }
        }
        let reason = closingReason(steps)
        XCTAssertNotNil(reason)
        let ran = steps.first { $0.command == "thisIs" }.map { String($0.description.dropFirst("[手順] ".count)) }
        XCTAssertEqual(reason, "stopped partway: not applicable; ran before that: \(ran ?? "?")")
    }

    func testFailureInsideAProcedureAddsNoClosingStep() {
        let steps = run { _ in
            procedure("手順") {
                "a".thisIs("a")
                "b".thisIs("c")
            }
        }
        XCTAssertFalse(steps.contains { $0.command == "procedure" })
    }
}
