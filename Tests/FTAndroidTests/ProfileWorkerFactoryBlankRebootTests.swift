// M18: guest reboot 前後の再判定(excludeOrRepairBlankScreenWorkers)の純粋部分。
// 実測: E2E-Flutter/android のラウンド開始時、毎回ちょうど1台が「flap 検知(2サンプル×1.5秒)」
// だけで持続と誤判定され、破壊的な guest reboot(1〜2分)まで走っていた。
// - reboot 直前の再判定(既定の5サンプル×8秒窓)で自然に晴れたかを見る側は、実機・adb が要るため
//   ここではその判定に使う純粋関数(evidence 文・ポーリング継続の可否)だけを検証する。

import XCTest
@testable import FTAndroid

final class ProfileWorkerFactoryBlankRebootTests: XCTestCase {

    // MARK: - uniformBlankEvidenceText(純粋関数)

    func testUniformBlankEvidenceTextMatchesTheFlapCheckParameters() {
        let text = ProfileWorkerFactory.uniformBlankEvidenceText(samples: 2, intervalMs: 1_500)
        XCTAssertEqual(text, "the screen was a single uniform color in 2 captures 1.5s apart")
    }

    func testUniformBlankEvidenceTextFormatsWholeSecondsWithoutADecimal() {
        let text = ProfileWorkerFactory.uniformBlankEvidenceText(samples: 5, intervalMs: 8_000)
        XCTAssertEqual(text, "the screen was a single uniform color in 5 captures 8s apart")
    }

    // MARK: - 回復の確かめ(撮れない回を「直った」と言わない)

    private func clearance(_ frames: [Bool?]) async -> AndroidHealthProbe.BlankClearance {
        var remaining = frames
        return await AndroidHealthProbe.blankClearance(samples: frames.count,
                                                       uniform: { remaining.removeFirst() }, pause: {})
    }

    func testAnUncapturableScreenIsNotReportedAsCleared() async {
        let failed = await clearance([nil])
        XCTAssertEqual(failed, .unobservable)
        let midway = await clearance([true, nil, false])
        XCTAssertEqual(midway, .drawing, "1回の撮影の失敗で残りを見ずに諦めた")
        let neverDrawn = await clearance([true, nil, true])
        XCTAssertEqual(neverDrawn, .stillBlank)
        let drawing = await clearance([true, false, true])
        XCTAssertEqual(drawing, .drawing)
        let blank = await clearance([true, true])
        XCTAssertEqual(blank, .stillBlank)
    }

    /// 回復を言う2か所が `isPersistentlyBlank` の否定に戻らない(実機の撮影を差し替えられないのでソース走査)
    func testTriageNeverReadsClearedFromTheNegatedBlankCheck() throws {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Sources/FTAndroid/ProfileWorkerFactory.swift")
        let code = try String(contentsOf: url, encoding: .utf8)
        XCTAssertFalse(code.contains("AndroidHealthProbe.isPersistentlyBlank("))
        XCTAssertEqual(code.components(separatedBy: "AndroidHealthProbe.blankClearance(").count - 1, 2)
    }

    // MARK: - blankPollShouldContinue(純粋関数)

    func testPollContinuesWhileWithinBudget() {
        XCTAssertTrue(ProfileWorkerFactory.blankPollShouldContinue(
            elapsedSeconds: 10, budgetSeconds: 120))
    }

    func testPollStopsOnceBudgetIsExhausted() {
        XCTAssertFalse(ProfileWorkerFactory.blankPollShouldContinue(
            elapsedSeconds: 120, budgetSeconds: 120))
        XCTAssertFalse(ProfileWorkerFactory.blankPollShouldContinue(
            elapsedSeconds: 121, budgetSeconds: 120))
    }
}
