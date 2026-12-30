// 画面を読めなかった(クラッシュ・接続断・固まり)ときの `ifCanSelect` / `repeatWhileCanSelect`。
// 読めなかったことを「無い」と言って不成立で緑へ抜けない: 失敗として記録し、失敗の素性は DriverError の型から採る。
// 一過性の失敗(途中で1回だけ読めない)は、後の読みが成功すれば不成立の根拠に影響しない。

import XCTest
@testable import FTDSL
import FTCore

final class IfCanSelectUnreadScreenTests: XCTestCase {

    /// `failuresBeforeReads` 回の snapshot が接続拒否で失敗し、以後は `elements` を返す(負数 = 永久に失敗)
    /// 読めたうえで対象が無い画面(空の木は「判定できない」の赤になる = DR-286 なので、別の要素を1つ置く)
    private static let otherElement = ElementInfo(ref: 1, type: "staticText", identifier: "title", label: "Title", value: nil,
                                                  placeholder: nil, enabled: true,
                                                  frame: FTRect(x: 0, y: 0, width: 100, height: 40), depth: 0)

    private final class FlakyDriver: AppDriver, @unchecked Sendable {
        var failuresLeft: Int
        let elements: [ElementInfo]
        init(failures: Int, elements: [ElementInfo] = []) {
            self.failuresLeft = failures
            self.elements = elements
        }
        func status() async throws -> StatusResponse {
            StatusResponse(ready: true, device: "-", osVersion: "-", sessionBundleID: nil)
        }
        func install(packagePath: String) async throws -> String? { nil }
        func uninstall(bundleID: String) async throws {}
        func launch(bundleID: String) async throws {}
        func isAppForeground(bundleID: String) async throws -> Bool { false }
        func snapshot() async throws -> SnapshotResponse {
            if failuresLeft != 0 {
                if failuresLeft > 0 { failuresLeft -= 1 }
                throw DriverError.bridgeConnectionRefused(
                    context: DriverErrorContext(bridge: .iosInApp, physicalDevice: false), detail: "refused")
            }
            return SnapshotResponse(sessionBundleID: nil,
                                    screen: FTRect(x: 0, y: 0, width: 400, height: 800),
                                    elements: elements, truncatedCount: 0)
        }
        func tap(ref: Int) async throws {}
        func tap(x: Double, y: Double) async throws {}
        func type(ref: Int?, text: String) async throws {}
        func swipe(_ direction: FTSwipeDirection) async throws {}
        func press(ref: Int, duration: Double) async throws {}
        func screenshot() async throws -> Data { Data() }
        func terminate() async throws {}
    }

    private func makeCore(_ driver: AppDriver, tunables: RunTunables = RunTunables(), emit: @escaping (ScenarioEvent) -> Void) -> FTDriveCore {
        FTDriveCore(driver: driver, platform: "ios", app: "com.example.app",
                    scenarioID: "T.S0010", scenarioTitle: "t",
                    delegate: nil, healingEnabled: false, tunables: tunables, dryRun: false,
                    fingerprintCacheURL: URL(fileURLWithPath: NSTemporaryDirectory())
                        .appendingPathComponent("ft-ifcanselect-unread-test.json"),
                    fallbackDriver: nil,
                    emit: emit)
    }

    private func run(_ driver: AppDriver, tunables: RunTunables = RunTunables(), _ body: @escaping () -> Void) -> [ScenarioEvent] {
        var steps: [ScenarioEvent] = []
        FTRuntime.bootstrap(core: makeCore(driver, tunables: tunables) { if $0.kind == "step" { steps.append($0) } },
                            dslThread: Thread.current)
        defer { FTRuntime.tearDown() }
        scenario { scene(1, "s") { action { body() } } }
        return steps
    }

    func testIfCanSelectFailsWhenTheScreenCannotBeRead() {
        var ran = false
        let steps = run(FlakyDriver(failures: -1)) { ifCanSelect("#email", waitSeconds: 0) { ran = true } }
        XCTAssertFalse(ran)
        guard let step = steps.first(where: { ($0.description ?? "").hasPrefix("ifCanSelect") }) else {
            return XCTFail("no ifCanSelect step: \(steps.map { $0.description ?? "" })")
        }
        XCTAssertEqual(step.status, "failed", "読めなかった条件は不成立(skipped)で緑へ抜けない")
        XCTAssertEqual(step.failureKind, StepFailureKind.driverUnreachable.rawValue)
    }

    /// 画面は読めていて空だっただけの赤(判定できない)に、「画面を読めなかった」の前置きを付けない
    func testAnEmptyTreeVerdictIsNotSaidToBeAReadFailure() {
        let steps = run(FlakyDriver(failures: 0, elements: []), tunables: RunTunables(defaultTimeout: 0.3)) {
            ifCanSelect("#email", waitSeconds: 0) {}
        }
        let step = steps.first { ($0.description ?? "").hasPrefix("ifCanSelect") }
        XCTAssertEqual(step?.status, "failed", "\(step?.description ?? "")")
        XCTAssertFalse(step?.detail?.contains("could not read the screen") == true, step?.detail ?? "")
        XCTAssertTrue(step?.detail?.contains("cannot decide") == true, step?.detail ?? "")
    }

    func testIfCanSelectStillNotMetWhenTheScreenWasReadAndTheTargetIsAbsent() {
        let steps = run(FlakyDriver(failures: 0, elements: [Self.otherElement])) { ifCanSelect("#email", waitSeconds: 0) {} }
        let step = steps.first { ($0.description ?? "").hasPrefix("ifCanSelect") }
        XCTAssertEqual(step?.status, "skipped", "読めたうえで無いなら従来どおり不成立")
    }

    func testTransientReadFailureThenSuccessIsNotAFailure() {
        var ran = false
        let target = ElementInfo(ref: 1, type: "button", identifier: "email", label: "Email", value: nil,
                                 placeholder: nil, enabled: true,
                                 frame: FTRect(x: 0, y: 0, width: 10, height: 10), depth: 0)
        let steps = run(FlakyDriver(failures: 1, elements: [target])) {
            ifCanSelect("#email", waitSeconds: 2) { ran = true }
        }
        XCTAssertTrue(ran)
        XCTAssertTrue(steps.contains { ($0.description ?? "").hasPrefix("ifCanSelect") && $0.status == "passed" })
    }

    func testRepeatWhileCanSelectFailsWhenTheScreenCannotBeRead() {
        let steps = run(FlakyDriver(failures: -1)) {
            repeatWhileCanSelect("#more", waitSeconds: 0) {}
        }
        let step = steps.first { ($0.description ?? "").hasPrefix("repeatWhileCanSelect") }
        XCTAssertEqual(step?.status, "failed")
    }

    // MARK: - terminateApp の直後(シナリオが止めたアプリは「読めない」でなく「無い」)

    func testIfCanSelectAfterTerminateAppIsNotMetNotFailed() {
        var ran = false
        let steps = run(FlakyDriver(failures: -1)) {
            terminateApp()
            ifCanSelect("#email", waitSeconds: 0) { ran = true }
        }
        XCTAssertFalse(ran)
        let step = steps.first { ($0.description ?? "").hasPrefix("ifCanSelect") }
        XCTAssertEqual(step?.status, "skipped", "止めたアプリの読み失敗は不成立(失敗でも crashed でもない)")
        XCTAssertTrue(step?.note?.contains("stopped by terminateApp") == true, "注記に残す(説明に重ねない = DR-283): \(step?.note ?? "")")
    }

    /// `repeatWhileCanSelect` も同じ注記を持つ(止めていない不成立には付けない)
    func testRepeatWhileCanSelectAfterTerminateAppCarriesTheStoppedNote() {
        func note(stopping: Bool) -> (status: String?, note: String) {
            let steps = run(stopping ? FlakyDriver(failures: -1) : FlakyDriver(failures: 0, elements: [Self.otherElement])) {
                if stopping { terminateApp() }
                repeatWhileCanSelect("#email", waitSeconds: 0) {}
            }
            let step = steps.first { ($0.description ?? "").hasPrefix("repeatWhileCanSelect") }
            return (step?.status, step?.note ?? "")
        }
        let stopped = note(stopping: true)
        XCTAssertEqual(stopped.status, "passed")
        XCTAssertTrue(stopped.note.contains("stopped by terminateApp"), stopped.note)
        let plain = note(stopping: false)
        XCTAssertEqual(plain.status, "passed")
        XCTAssertFalse(plain.note.contains("stopped by"), plain.note)
    }

    /// 止めたから不成立の回は、レポートの修正の提案(「一度も当たらなかった」)の集計に数えない。ただの不成立は数える
    func testNotMetBecauseTheAppWasStoppedIsNotCountedForTheNeverMatchedSuggestion() {
        var core: FTDriveCore?
        _ = run(FlakyDriver(failures: -1)) {
            core = FTRuntime.requireCore(command: "test")
            terminateApp()
            ifCanSelect("#stopped", waitSeconds: 0) {}
        }
        XCTAssertNil(core?.branchOutcomes["#stopped"], "止めた回は記録しない: \(String(describing: core?.branchOutcomes))")
        var plain: FTDriveCore?
        _ = run(FlakyDriver(failures: 0, elements: [Self.otherElement])) {
            plain = FTRuntime.requireCore(command: "test")
            ifCanSelect("#absent", waitSeconds: 0) {}
        }
        XCTAssertEqual(plain?.branchOutcomes["#absent"], false, "読めたうえでの不成立は従来どおり数える")
    }

    /// 成立した id は「一度も解決しなかった」の提案から外す(前後の notExist が通っていても)。成立しなかった id・当たっていない候補には従来どおり言う
    func testAMetConditionCountsAsResolvedForTheNeverResolvedSuggestion() {
        func suggestions(_ body: @escaping () -> Void) -> [String] {
            var core: FTDriveCore?
            _ = run(FlakyDriver(failures: 0, elements: [Self.otherElement])) {
                core = FTRuntime.requireCore(command: "test")
                body()
                for id in ["title", "absent"] {
                    core?.trackIDResolution(step: FlowStep(assert: "notExists", locator: FlowLocator(id: id)), status: .passed,
                                            description: "notExist", behindModal: false)
                }
            }
            core?.warnAboutNeverResolvedIDs()
            return core?.finalRecord.fixSuggestions.map(\.message) ?? []
        }
        let met = suggestions { ifCanSelect("#absent||#title", waitSeconds: 0) {} }
        XCTAssertFalse(met.contains { $0.contains("`#title` never resolved") }, "\(met)")
        XCTAssertTrue(met.contains { $0.contains("`#absent` never resolved") }, "\(met)")
        let repeated = suggestions { repeatWhileCanSelect("#title", maxLoopCount: 1) {} }
        XCTAssertFalse(repeated.contains { $0.contains("`#title` never resolved") }, "\(repeated)")
        XCTAssertTrue(repeated.contains { $0.contains("`#absent` never resolved") }, "\(repeated)")
        let plain = suggestions {}
        XCTAssertTrue(plain.contains { $0.contains("`#title` never resolved") }, "\(plain)")
    }

    /// 層の裏で読んだ不成立(`behindModal`)も、止めたアプリと同じく「毎回不成立 = セレクタが古い」の集計に数えない。成立・ただの不成立は数える
    func testNotMetBehindAModalIsNotCountedForTheNeverMatchedSuggestion() {
        typealias Outcome = FTDriveCore.CanSelectOutcome
        XCTAssertTrue(Outcome(found: true, dismissed: nil, behindModal: .absenceBehindModal).countsForStaleSelectorTally)
        XCTAssertTrue(Outcome(found: false, dismissed: nil).countsForStaleSelectorTally)
        XCTAssertFalse(Outcome(found: false, dismissed: nil, behindModal: .absenceBehindModal).countsForStaleSelectorTally)
        XCTAssertFalse(Outcome(found: false, dismissed: nil, stoppedByScenario: true).countsForStaleSelectorTally)
    }

    /// 止めたアプリの空の木は「判定できない」の赤にしない(DR-286 の対象外 = 従来の不成立)
    func testIfCanSelectAfterTerminateAppOnAnEmptyTreeIsNotMetNotFailed() {
        var ran = false
        let steps = run(FlakyDriver(failures: 0, elements: [])) {
            terminateApp()
            ifCanSelect("#email", waitSeconds: 0) { ran = true }
        }
        XCTAssertFalse(ran)
        let step = steps.first { ($0.description ?? "").hasPrefix("ifCanSelect") }
        XCTAssertEqual(step?.status, "skipped", "\(step?.description ?? "") \(step?.detail ?? "")")
    }

    func testRepeatWhileCanSelectAfterTerminateAppRunsZeroTimes() {
        let steps = run(FlakyDriver(failures: -1)) {
            terminateApp()
            repeatWhileCanSelect("#more", waitSeconds: 0) {}
        }
        let step = steps.first { ($0.description ?? "").hasPrefix("repeatWhileCanSelect") }
        XCTAssertEqual(step?.status, "passed")
        XCTAssertTrue(step?.description?.contains("0 time(s)") == true, step?.description ?? "")
    }

    func testAnOperationAfterTerminateAppEndsTheStoppedState() {
        // 失敗でない別の操作(アプリを起こしうる)が入ったら、以後の読み失敗は従来どおり失敗
        let steps = run(FlakyDriver(failures: -1)) {
            terminateApp()
            launchApp()
            ifCanSelect("#email", waitSeconds: 0) {}
        }
        let step = steps.first { ($0.description ?? "").hasPrefix("ifCanSelect") }
        XCTAssertNotEqual(step?.status, "skipped")
    }
}
