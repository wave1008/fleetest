// describeCommand と @DescribeCommands の表(DR-273)の実行時の解決: 予約は次のステップが消費し、`//` の表より優先する・
// 使われなかった予約は区切りで説明だけの1行(command "describeCommand")になる・group の前の予約は group に当てない・
// クラスの表に無い行は @DescribeCommands の共有の表から引く

import XCTest
@testable import FTDSL
import FTCore

final class DescribeCommandRuntimeTests: XCTestCase {

    fileprivate func run(shared: [FTDescribeCommands] = [], _ body: @escaping () -> Void) -> [DSLStepRecord] {
        let core = FTDriveCore(driver: NoDeviceDriver(), platform: "ios", app: "com.example.app",
                               scenarioID: "T.S0010", scenarioTitle: "t",
                               delegate: nil, healingEnabled: false, tunables: RunTunables(), dryRun: false,
                               fingerprintCacheURL: URL(fileURLWithPath: NSTemporaryDirectory())
                                   .appendingPathComponent("ft-step-comment-\(UUID().uuidString).json"),
                               emit: { _ in })
        core.sharedDescribeCommands = shared
        FTRuntime.bootstrap(core: core, dslThread: Thread.current)
        defer { FTRuntime.tearDown() }
        scenario { scene(1, "s") { action { body() } } }
        return core.finalRecord.scenes.flatMap(\.steps)
    }

    func testDescribeCommandBecomesTheNextStepsDisplayAndWinsOverTheSharedTable() {
        let line = #line + 3
        let table = FTDescribeCommands(file: #filePath, byLine: [line: "// のコメント"])
        let steps = run(shared: [table]) {
            describeCommand("実行時の説明"); "a".thisIs("a")
        }
        XCTAssertEqual(steps.map(\.comment), ["実行時の説明"])
        XCTAssertEqual(steps.first?.command, "thisIs")
    }

    func testSharedTableGivesTheCommentWithoutDescribeCommand() {
        let line = #line + 3
        let table = FTDescribeCommands(file: #filePath, byLine: [line: "共通関数のコメント"])
        let steps = run(shared: [table]) {
            "a".thisIs("a")
        }
        XCTAssertEqual(steps.map(\.comment), ["共通関数のコメント"])
    }

    func testEachLoopIterationGetsItsOwnDescription() {
        let steps = run {
            for name in ["x", "y"] {
                describeCommand("「\(name)」を確かめる")
                name.thisIs(name)
            }
        }
        XCTAssertEqual(steps.map(\.comment), ["「x」を確かめる", "「y」を確かめる"])
    }

    func testUnusedDescribeCommandIsRecordedAsItsOwnLineAtTheEndOfTheSection() {
        let steps = run {
            "a".thisIs("a")
            describeCommand("後にステップが無い")
        }
        XCTAssertEqual(steps.map(\.comment), [nil, "後にステップが無い"])
        XCTAssertEqual(steps.last?.command, "describeCommand")
        XCTAssertEqual(steps.last.map { "\($0.status)" }, "passed")
    }

    func testCallingDescribeCommandTwiceFlushesTheFirstAsItsOwnLine() {
        let steps = run {
            describeCommand("1つ目")
            describeCommand("2つ目")
            "a".thisIs("a")
        }
        XCTAssertEqual(steps.map(\.comment), ["1つ目", "2つ目"])
        XCTAssertEqual(steps.map(\.command), ["describeCommand", "thisIs"])
    }

    func testDescribeCommandBeforeAGroupIsNotUsedForTheGroup() {
        let steps = run {
            describeCommand("group の前")
            group("まとまり") {
                "a".thisIs("a")
            }
        }
        XCTAssertEqual(steps.map(\.command), ["describeCommand", "thisIs"])
        XCTAssertEqual(steps.map(\.comment), ["group の前", "まとまり"])
    }
}

extension DescribeCommandRuntimeTests {
    /// 表の深さがステップの depth になり、group の中のステップは group を呼んだ行の深さになる
    func testDepthComesFromTheTableAndGroupUsesItsCallLine() {
        let base = #line
        let table = FTDescribeCommands(file: #filePath, byLine: [:],
                                   depthByLine: [base + 5: 1, base + 6: 2, base + 7: 3])
        let steps = run(shared: [table]) {
            "a".thisIs("a")
            "b".thisIs("b")
            group("g") {
                "c".thisIs("c")
            }
        }
        XCTAssertEqual(steps.map(\.depth), [0, 1, 2], "group の中(表では3)は group を呼んだ行の2")
    }
}

extension DescribeCommandRuntimeTests {
    /// 同じファイルにクラスの表と @DescribeCommands の表がある: クラスの表に無い行の深さは共有の表から引く
    func testDepthFallsBackToTheSharedTableForTheSameFile() {
        let line = #line + 11
        let classTable = FTDescribeCommands(file: #filePath, byLine: [1: "x"], depthByLine: [2: 1])
        let shared = FTDescribeCommands(file: #filePath, byLine: [:], depthByLine: [line: 2])
        let core = FTDriveCore(driver: NoDeviceDriver(), platform: "ios", app: "com.example.app",
                               scenarioID: "T.S0010", scenarioTitle: "t", delegate: nil, healingEnabled: false,
                               tunables: RunTunables(), dryRun: false, fingerprintCacheURL: URL(fileURLWithPath: NSTemporaryDirectory())
                                   .appendingPathComponent("ft-describe-\(UUID().uuidString).json"), emit: { _ in })
        core.describeCommands = classTable
        core.sharedDescribeCommands = [shared]
        FTRuntime.bootstrap(core: core, dslThread: Thread.current)
        defer { FTRuntime.tearDown() }
        scenario { scene(1, "s") { action { "a".thisIs("a") } } }
        XCTAssertEqual(core.finalRecord.scenes.flatMap(\.steps).map(\.depth), [2])
    }

    /// verify の前の予約は中の最初のステップに当てず1行で出す(group と同じ)
    func testDescriptionBeforeVerifyIsItsOwnLine() {
        let steps = run {
            describeCommand("verify の前")
            verify("確かめる") { "a".thisIs("a") }
        }
        XCTAssertEqual(steps.first?.command, "describeCommand")
        XCTAssertEqual(steps.first?.comment, "verify の前")
        XCTAssertNotEqual(steps.dropFirst().first?.comment, "verify の前")
    }

    /// ツールが合成したステップ(line 0)は describeCommand の予約を消費しない(利用者の次のステップに付く)
    func testSynthesizedStepDoesNotConsumeThePendingDescription() {
        var core: FTDriveCore?
        let steps = run {
            describeCommand("利用者のステップの説明")
            core = FTRuntime.requireCore(command: "test")
            core?.recordStep(description: "screen rendering check", status: .passed, file: "", line: 0)
            "a".thisIs("a")
        }
        XCTAssertEqual(steps.map(\.comment), [nil, "利用者のステップの説明"])
        XCTAssertNotNil(core)
    }
}


extension DescribeCommandRuntimeTests {
    func testDescribeCommandAtTheEndOfAGroupStaysInsideTheGroup() {
        let line = #line + 6
        let table = FTDescribeCommands(file: #filePath, byLine: [line: "外のステップのコメント"])
        let steps = run(shared: [table]) {
            group("まとまり") {
                "a".thisIs("a"); describeCommand("中で置いたまま")
            }
            "b".thisIs("b")
        }
        XCTAssertEqual(steps.map(\.command), ["thisIs", "describeCommand", "thisIs"])
        XCTAssertEqual(steps.map(\.comment), ["まとまり", "まとまり", "外のステップのコメント"])
    }

    /// 説明は1行にそろえる(改行は空白)・空の説明は置かない(コマンドのまま出す)
    func testDescribeCommandIsOneLineAndAnEmptyOneIsIgnored() {
        let steps = run {
            describeCommand("1行目\n2行目"); "a".thisIs("a")
            describeCommand("  "); "b".thisIs("b")
        }
        XCTAssertEqual(steps.map(\.comment), ["1行目 2行目", nil])
        XCTAssertEqual(steps.map(\.command), ["thisIs", "thisIs"])
    }

    func testDescribeCommandAtTheEndOfAProcedureIsNotUsedForItsClosingStep() {
        let steps = run {
            procedure("手順") {
                "a".thisIs("a"); describeCommand("中で置いたまま")
            }
        }
        XCTAssertEqual(steps.map(\.command), ["thisIs", "describeCommand", "procedure"])
        XCTAssertEqual(steps.last?.comment, "手順")
    }

    func testProcedureClosingStepFoldsIntoItsNameLine() {
        let steps = run {
            procedure("手順") {
                "a".thisIs("a")
            }
        }
        XCTAssertEqual(steps.map(\.command), ["thisIs", "procedure"])
        XCTAssertEqual(steps.map(\.comment), ["手順", "手順"])
        XCTAssertEqual(steps.map(\.continuesLine), [false, true])
        XCTAssertEqual(steps.last?.description, "procedure \"手順\"")
    }
}


extension DescribeCommandRuntimeTests {
    /// 同じ行の続きでも、自分の理由で飛ばした(打ち切りでない)ステップには続きの印を付けない = 畳まずに自分の行で出る
    func testContinuationSkippedOnItsOwnIsNotFolded() {
        let line = #line + 7
        let table = FTDescribeCommands(file: #filePath, byLine: [line: "結果を確かめる"])
        var core: FTDriveCore?
        let steps = run(shared: [table]) {
            core = FTRuntime.requireCore(command: "test")
            let file = "\(#filePath)"
            core?.recordStep(description: "select", status: .passed, file: file, line: line, command: "select")
            core?.recordStep(description: "textIs", status: .skipped("not found"), file: file, line: line, command: "textIs")
        }
        XCTAssertEqual(steps.map(\.continuesLine), [false, false])
        XCTAssertNotNil(core)
    }
}

/// デバイスに触れるコマンドを呼ばないテスト用(thisIs 系・describeCommand・group だけを使う)
private final class NoDeviceDriver: AppDriver {
    func status() async throws -> StatusResponse {
        StatusResponse(ready: true, device: "stub", osVersion: "-", sessionBundleID: nil)
    }
    func install(packagePath: String) async throws -> String? { nil }
    func uninstall(bundleID: String) async throws {}
    func isAppForeground(bundleID: String) async throws -> Bool { false }
    func launch(bundleID: String) async throws {}
    func clearAppData(bundleID: String) async throws {}
    func snapshot() async throws -> SnapshotResponse {
        SnapshotResponse(sessionBundleID: nil, screen: FTRect(x: 0, y: 0, width: 400, height: 800),
                         elements: [], truncatedCount: 0)
    }
    func tap(ref: Int) async throws {}
    func tap(x: Double, y: Double) async throws {}
    func type(ref: Int?, text: String) async throws {}
    func clearInput(ref: Int?) async throws {}
    func swipe(_ direction: FTSwipeDirection) async throws {}
    func press(ref: Int, duration: Double) async throws {}
    func screenshot() async throws -> Data { Data() }
    func terminate() async throws {}

}
