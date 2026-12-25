// シナリオの終わりに開閉を戻すのに失敗したとき、理由を言う(素の FoldControl.Failure を投げると
// 「The operation couldn’t be completed. (FTCore.FoldControl.Failure error 1.)」としか出なかった = 21周目 duo F2)

import XCTest
@testable import FTDSL
@testable import FTCore

final class FoldRestoreMessageTests: XCTestCase {

    /// fold() と同じ文言の組み立てが、理由(状態を読めなかった・切り替わらなかった)を言う
    func testFoldFailureMessageNamesTheReason() {
        let unreadable = FoldCommandFailure(.unreadable("devicectl reports 0 active built-in displays"))
        XCTAssertTrue(unreadable.localizedDescription.contains("could not read whether the device is folded"),
                      unreadable.localizedDescription)
        XCTAssertTrue(unreadable.localizedDescription.contains("0 active built-in displays"), unreadable.localizedDescription)
    }

    /// 角度の範囲外だけが「撃つ前の引数の断り」(レーンの連続失敗に数えない)。読めない・切り替わらないは数える側
    func testOnlyOutOfRangeIsAnArgumentRejection() {
        XCTAssertEqual(StepFailureKind.of(thrown: FoldCommandFailure(.outOfRange(200))), .argumentRejected)
        XCTAssertNil(StepFailureKind.of(thrown: FoldCommandFailure(.unreadable("x"))))
        XCTAssertNil(StepFailureKind.of(thrown: FoldCommandFailure(.notFoldable)))
    }

    /// 配線: 戻しの経路が FoldControl.Failure を fold() と同じ文言へ写す(本物の Duo 無しでは通せない = ソース走査)
    func testRestoreMapsFoldFailuresToTheCommandMessage() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let source = try String(contentsOf: root.appendingPathComponent("Sources/FTDSL/FTRuntime.swift"), encoding: .utf8)
        guard let start = source.range(of: "public func restoreFoldIfNeeded() async throws {"),
              let end = source.range(of: "await driver.continueAfterFold()", range: start.upperBound..<source.endIndex)
        else { return XCTFail("走査の範囲が見つからない") }
        let body = String(source[start.upperBound..<end.lowerBound])
        XCTAssertTrue(body.contains("catch let failure as FoldControl.Failure"), "戻しの失敗を素のまま投げている")
        XCTAssertTrue(body.contains("throw FoldCommandFailure(failure)"))
    }

    /// 開閉は撃つ前に「向きを変えた」と数える(数えないと `unfold()` の後の失敗に「回転はシナリオの外から来た」と付いた = 25〜26周目 duo F1)
    func testFoldCommandsCountAsReorientationBeforeSending() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let source = try String(contentsOf: root.appendingPathComponent("Sources/FTDSL/CommandsFold.swift"), encoding: .utf8)
        guard let mark = source.range(of: "core.executor.noteDeviceReoriented()"),
              let send = source.range(of: "FoldControl.apply(target", range: mark.upperBound..<source.endIndex)
        else { return XCTFail("開閉の本体が向きの印を撃つ前に立てていない") }
        XCTAssertLessThan(mark.lowerBound, send.lowerBound)
    }

    /// 開いた状態を答え続け、送られた角度を控える(木は使わない)
    private final class HingeDriver: AppDriver {
        private let sent = LockedValue<[Double]>([])
        var angles: [Double] { sent.value }
        func status() async throws -> StatusResponse {
            StatusResponse(ready: true, device: "stub", osVersion: "-", sessionBundleID: nil)
        }
        func install(packagePath: String) async throws -> String? { nil }
        func uninstall(bundleID: String) async throws {}
        func isAppForeground(bundleID: String) async throws -> Bool { true }
        func launch(bundleID: String) async throws {}
        func snapshot() async throws -> SnapshotResponse {
            SnapshotResponse(sessionBundleID: nil, screen: FTRect(x: 0, y: 0, width: 400, height: 800), elements: [], truncatedCount: 0)
        }
        func tap(ref: Int) async throws {}
        func tap(x: Double, y: Double) async throws {}
        func type(ref: Int?, text: String) async throws {}
        func swipe(_ direction: FTSwipeDirection) async throws {}
        func press(ref: Int, duration: Double) async throws {}
        func screenshot() async throws -> Data { Data() }
        func terminate() async throws {}
        func setHingeAngle(degrees: Double) async throws { sent.withLock { $0.append(degrees) } }
        func foldObservation() async -> FoldObservation? { .state(.unfolded) }
    }

    /// 本文を回して戻しを2回撃ち、送られた角度を返す(2回目は控えが無い = 何も送らない)
    private func anglesAfterRestore(_ body: @escaping () -> Void) throws -> [Double] {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("ft-foldrestore-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let driver = HingeDriver()
        let core = FTDriveCore(driver: driver, platform: "android", app: "com.example.app",
                               scenarioID: "T.S0010", scenarioTitle: "t",
                               delegate: nil, healingEnabled: false, tunables: RunTunables(),
                               visionClassifierProjectRoot: dir, dryRun: false,
                               fingerprintCacheURL: dir.appendingPathComponent("fp.json"), emit: { _ in })
        FTRuntime.bootstrap(core: core, dslThread: Thread.current)
        defer { FTRuntime.tearDown() }
        scenario { scene(1, "s") { action { body() } } }
        for _ in 0..<2 {
            _ = try XCTUnwrap(FTSync.runThrowing { try await core.restoreFoldIfNeeded() }).get()
        }
        return driver.angles
    }

    /// 配線: 途中の角度を送ったシナリオは、状態の読みが元と同じ「開いている」でも全開へ戻す
    func testRestoreUnfoldsFullyAfterAPartialHingeAngle() throws {
        XCTAssertEqual(try anglesAfterRestore { hinge(130) }, [130, 180])
    }

    /// 角度を送っていなければ、元と同じ状態のとき何も送らない
    func testRestoreSendsNothingWhenOnlyUnfoldWasSent() throws {
        XCTAssertEqual(try anglesAfterRestore { unfold(waitSeconds: 0) }, [180])
    }
}
