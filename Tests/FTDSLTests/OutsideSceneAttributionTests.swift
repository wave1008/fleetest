// scene の外のステップの帰属(DR-296): scene が閉じた後のステップは閉じた scene に入れず、後ろの暗黙の scene 0 に入れる。
// 閉じた scene に入れると、md はその scene を ❌、結果 JSON の `scenes[].passed`(sceneFinished の時点の合否)は true と食い違う

import XCTest
@testable import FTDSL
import FTCore

final class OutsideSceneAttributionTests: XCTestCase {

    private func makeCore(emit: @escaping @Sendable (ScenarioEvent) -> Void = { _ in }) -> FTDriveCore {
        FTDriveCore(driver: NoDeviceDriver(), platform: "ios", app: "com.example.app",
                    scenarioID: "T.S0010", scenarioTitle: "t",
                    delegate: nil, healingEnabled: false, tunables: RunTunables(), dryRun: false,
                    fingerprintCacheURL: URL(fileURLWithPath: NSTemporaryDirectory())
                        .appendingPathComponent("ft-outside-scene-\(UUID().uuidString).json"),
                    emit: emit)
    }

    func testStepsAfterASceneClosesGoToATrailingSceneZero() {
        let events = LockedValue<[ScenarioEvent]>([])
        let core = makeCore { event in events.withLock { $0.append(event) } }
        core.recordStep(description: "before", status: .passed, file: #filePath, line: 1)
        core.runScene(1, "s") {
            core.recordStep(description: "inside", status: .passed, file: #filePath, line: 2)
        }
        core.recordStep(description: "after", status: .failed("nope"), file: #filePath, line: 3)
        core.runScene(2, "t") {
            core.recordStep(description: "inside 2", status: .passed, file: #filePath, line: 4)
        }
        core.recordStep(description: "after 2", status: .passed, file: #filePath, line: 5)

        let scenes = core.finalRecord.scenes
        XCTAssertEqual(scenes.map(\.number), [0, 1, 0, 2, 0])
        XCTAssertEqual(scenes.map { $0.steps.map(\.description) }, [["before"], ["inside"], ["after"], ["inside 2"], ["after 2"]])
        XCTAssertTrue(scenes[1].passed, "閉じた scene の合否に後ろの失敗を混ぜない")
        XCTAssertFalse(scenes[2].passed)
        let failed = events.withLock { $0 }.first { $0.kind == "step" && $0.description == "after" }
        XCTAssertEqual(failed?.scene, 0, "結果 JSON の failedSteps.scene も scene 0")
    }

    /// 入れ子の scene の内側を出た後は外側の scene に属す(scene の外ではない)
    func testStepsAfterANestedSceneStayInTheOuterScene() {
        let core = makeCore()
        core.runScene(1, "outer") {
            core.runScene(2, "inner") {
                core.recordStep(description: "inner", status: .passed, file: #filePath, line: 1)
            }
            core.recordStep(description: "outer", status: .passed, file: #filePath, line: 2)
        }
        let scenes = core.finalRecord.scenes
        XCTAssertEqual(scenes.map(\.number), [1, 2])
        XCTAssertEqual(scenes.map { $0.steps.map(\.description) }, [["outer"], ["inner"]])
    }
}
