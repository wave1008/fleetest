// 実アプリ(赤羽→立川の乗換案内)で見つかった形:
// waitForChange は「差が出た」だけで確定を返し、その木がネットワーク待ちの中間状態
// (検索の「候補なし」)でも読み手に最終形として渡っていた。修正は2段:
//   安定確認(差が出た後、直前の読みと一致するまで changeSettleRereads 回まで採り直す)
//   + 遷移を1度も観測していないとき(初回読みで既に差があった)の注意書き

import XCTest
import FTBridgeClient
import FTCore
@testable import fleetest_mcp

final class MCPWaitForChangeStabilizationTests: XCTestCase {

    /// **初回読みで既に差があった**(遷移を観測していない): 中間状態かもしれない旨を注記する
    func testChangedOnFirstReadCarriesTheAsyncPopulationCaveat() async throws {
        let text = try await runWaitForChange(
            script: [Self.screen("base"), Self.screen("empty-intermediate")])
        XCTAssertTrue(text.contains("waitForChange: the tree differs"), text)
        XCTAssertTrue(text.contains("had already completed by the first read"), text)
    }

    /// **この注記で ft_snapshot を撃たせない**(AI が「未確認」の合図と
    /// 読んで追加の ft_snapshot を撃つ例が実際に出た)。この分岐は撮り直して同一だったときに
    /// しか来ないので、素の読み直しは同じ木がもう1枚返るだけの丸損 —— **済んでいることを言い、
    /// 残る疑いに効く別の手(waitFor)を名指しする**
    func testChangedOnFirstReadDoesNotInviteAPlainReSnapshot() async throws {
        let text = try await runWaitForChange(
            script: [Self.screen("base"), Self.screen("empty-intermediate")])
        XCTAssertTrue(text.contains("a re-read right after it was identical"),
                      "済んでいる確認を言っていない: \(text)")
        XCTAssertTrue(text.contains("rather than a plain ft_snapshot"),
                      "素の読み直しより waitFor だと言っていない: \(text)")
        XCTAssertTrue(text.contains("ft_snapshot waitFor:"),
                      "残る疑いに効く手を名指ししていない: \(text)")
    }

    /// **「読み直しても同じ」と言い切らない**: 根拠は直後の読み直し1回だけで、1秒後に変わっていた回がある
    /// (Bench/measurements.md の waitForChange の落ち着きの確認の計測。OI-881 の一覧が後から変わる画面)
    func testChangedOnFirstReadDoesNotPromiseTheTreeStaysTheSame() async throws {
        let text = try await runWaitForChange(
            script: [Self.screen("base"), Self.screen("empty-intermediate")])
        XCTAssertFalse(text.contains("returns the same tree"), text)
        XCTAssertFalse(text.contains("has stopped changing"), text)
    }

    /// **ポーリング中に遷移を観測した**: 注意書きは出さない(どこにでも付く注意は読み飛ばされる)
    func testTransitionObservedOnALaterPollDoesNotCarryTheCaveat() async throws {
        let text = try await runWaitForChange(
            script: [Self.screen("base"), Self.screen("base"), Self.screen("new")])
        XCTAssertTrue(text.contains("waitForChange: the tree differs"), text)
        XCTAssertFalse(text.contains("already present on the first read"), text)
    }

    /// **揺れたら採り直す**: 差が出た木が次の読みと食い違ったら新しい方を採り、そう言う
    func testChurnAdoptsTheLatestReadAndSaysSo() async throws {
        let text = try await runWaitForChange(
            script: [Self.screen("base"), Self.screen("intermediate"), Self.screen("final")])
        XCTAssertTrue(text.contains("kept changing after the first difference"), text)
        XCTAssertTrue(text.contains("final"), text)
        XCTAssertFalse(text.contains("already present on the first read"), text)
    }

    /// **上限まで揺れ続けた**: 整定していないかもしれないと言う(嘘の安定を作らない)
    func testStillChurningAfterTheCapSaysItMayNotHaveSettled() async throws {
        let script = [Self.screen("base")]
            + (0...MCPServer.changeSettleRereads).map { Self.screen("churn-\($0)") }
        let text = try await runWaitForChange(script: script)
        XCTAssertTrue(text.contains("still changing between re-reads"), text)
        XCTAssertTrue(text.contains("churn-\(MCPServer.changeSettleRereads)"), text)
        XCTAssertFalse(text.contains("kept changing after the first difference"), text)
    }

    /// 猶予の切り替え(DR-339): 受け付けるのは 0〜0.4 秒だけ・読めない値は無視して名乗る・既定は切り替え無し(0.4 秒)
    func testChangeSettleGraceSwitchAcceptsOnlyShorterGraces() {
        XCTAssertNil(MCPServer.changeSettleGrace(fromEnvironment: nil).value)
        XCTAssertNil(MCPServer.changeSettleGrace(fromEnvironment: nil).warning)
        XCTAssertEqual(MCPServer.changeSettleGrace(fromEnvironment: "0.2").value, 0.2)
        XCTAssertEqual(MCPServer.changeSettleGrace(fromEnvironment: " 0 ").value, 0)
        XCTAssertEqual(MCPServer.changeSettleGrace(fromEnvironment: "0.4").value, 0.4)
        for bad in ["0.5", "-0.1", "fast", "", "nan"] {
            let parsed = MCPServer.changeSettleGrace(fromEnvironment: bad)
            XCTAssertNil(parsed.value, bad)
            XCTAssertNotNil(parsed.warning, bad)
        }
        let server = MCPServer(write: { _ in }, recordSnapshot: { _, _, _ in })
        XCTAssertEqual(server.settleWaitSeconds, 0.4, "既定の猶予")
        XCTAssertNil(server.changeSettleGraceSeconds, "環境変数が無いのに既定を縮めている")
    }

    /// 縮めた猶予は waitForChange の落ち着きの確認に効く(読み直し3回 × 1 秒の既定なら 3 秒かかる台本)
    func testChangeSettleGraceShortensOnlyTheSettleConfirmation() async throws {
        let script = [Self.screen("base")]
            + (0...MCPServer.changeSettleRereads).map { Self.screen("churn-\($0)") }
        let driver = FakeDriver()
        driver.scriptedSnapshots = script
        let server = MCPServer(write: { _ in }, makeDriver: { _ in driver }, recordSnapshot: { _, _, _ in })
        server.settleWaitSeconds = 1.0
        server.changeSettleGraceSeconds = 0
        _ = try await server.call(tool: "ft_snapshot", args: [:])
        let started = Date()
        _ = try await server.call(tool: "ft_tap", args: ["x": 10.0, "y": 10.0, "snapshotAfter": true,
                                                          "waitForChange": true])
        XCTAssertLessThan(Date().timeIntervalSince(started), 1.0, "落ち着きの確認が縮めた猶予を使っていない")
    }

    /// 台本の先頭1枚を ft_snapshot で基準にし、残りを操作後の読みとして流す
    private func runWaitForChange(script: [SnapshotResponse]) async throws -> String {
        let driver = FakeDriver()
        driver.scriptedSnapshots = script
        let server = MCPServer(write: { _ in }, makeDriver: { _ in driver },
                               recordSnapshot: { _, _, _ in })
        server.settleWaitSeconds = 0.01
        _ = try await server.call(tool: "ft_snapshot", args: [:])
        let content = try await server.call(
            tool: "ft_tap", args: ["x": 10.0, "y": 10.0, "snapshotAfter": true,
                                   "waitForChange": true])
        return try XCTUnwrap(content.first?["text"] as? String)
    }

    private static func screen(_ label: String) -> SnapshotResponse {
        SnapshotResponse(sessionBundleID: nil,
                         screen: FTRect(x: 0, y: 0, width: 400, height: 800),
                         elements: [ElementInfo(ref: 1, type: "staticText", identifier: "row",
                                                label: label, value: nil, placeholder: nil,
                                                enabled: true,
                                                frame: FTRect(x: 0, y: 0, width: 100, height: 40),
                                                depth: 1)],
                         truncatedCount: 0)
    }
}
