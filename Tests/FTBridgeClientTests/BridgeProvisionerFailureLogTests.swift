// 供給が**全滅した回でも、1台ずつ理由が残る**ことの回帰。
//
// なぜ要るか(2026-09-04 の実機調査): `FleetOutcome.resolve` は全滅のとき**最初の1件だけ**を
// throw する規約で、`BridgeProvisioner` の per-device ログはその後ろに置かれていた。
// そのため8台が同時に落ちた回の記録が1ポートぶんしか残らず、「全機が同じ理由で死んだのか、
// 別々の理由なのか」を後から言えなかった —— 原因の切り分けが1回ぶん丸ごと潰れる。
//
// 配線はソース走査で固定する(供給そのものは実デバイスを要求するのでテストから通せない)。

import XCTest
@testable import FTBridgeClient

final class BridgeProvisionerFailureLogTests: XCTestCase {

    private func source() throws -> String {
        let dir = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()   // Tests/FTBridgeClientTests
            .deletingLastPathComponent()   // Tests
            .deletingLastPathComponent()   // リポジトリ直下
            .appendingPathComponent("Sources/FTBridgeClient")
        return try ["BridgeProvisioner.swift", "BridgeProvisioner+RunnerRecovery.swift", "BridgeProvisioner+ExecuteBridge.swift"]
            .map { try String(contentsOf: dir.appendingPathComponent($0), encoding: .utf8) }.joined(separator: "\n")
    }

    private func compact(_ text: String) -> String {
        text.components(separatedBy: .whitespacesAndNewlines).joined()
    }

    /// **理由の出力が resolve より前にあること**。順序が入れ替わると、全滅の回だけ静かになる
    func testEveryFailureIsLoggedBeforeTheThrowingResolve() throws {
        let text = try source()
        let logIndex = try XCTUnwrap(compact(text).range(of: compact(
            "if case .failure(let error) = outcome.result {safeLog(")))
        let resolveIndex = try XCTUnwrap(compact(text).range(of: compact(
            "let resolved = try Self.resolveOutcomes(collected)")))
        XCTAssertTrue(logIndex.upperBound <= resolveIndex.lowerBound,
                      "1台ずつの理由が resolveOutcomes より後に出ている ——"
                      + " 全滅の回は throw が先に走るので、その記録が丸ごと消える")
    }

    /// 名前で始まるエラーの文に名前を重ねない(`-02: -02: …` と出ていた)。名前で始まらない文には付ける
    func testFailureLineNamesTheDeviceOnce() throws {
        let name = "iPhone 17 Pro(iOS 27.0)-02"
        let named = BridgeProvisionerError.runnerNotAnswering(name: name, port: 8124, waited: 21)
        XCTAssertEqual(BridgeProvisioner.deviceFailureLine(name: name, description: named.localizedDescription),
                       "❌ " + named.localizedDescription)
        let unnamed = BridgeProvisionerError.noFreePort(scanned: 8123...8154)
        XCTAssertEqual(BridgeProvisioner.deviceFailureLine(name: name, description: unnamed.localizedDescription),
                       "❌ \(name): " + unnamed.localizedDescription)
    }

    /// 集めた結果を**そのまま** resolve へ渡していること(ログ用に別の配列を作って
    /// 片方だけ絞ると、出力と判定が食い違う)
    func testTheSameCollectionFeedsBothTheLogAndTheResolve() throws {
        let text = compact(try source())
        XCTAssertTrue(text.contains(compact("for outcome in collected {")))
        XCTAssertTrue(text.contains(compact("try Self.resolveOutcomes(collected)")))
    }

    /// **起動より前の段(UDID の解決・採番)で落ちた機も、その機だけの失敗として集約へ合流すること**。
    /// 手順1/4 で throw すると、Simulator が1台消えた(作り直された)・実機が1台外れただけで
    /// 健全な残り全台の iOS レーンが空になる
    func testResolveAndPlanningFailuresStayPerDevice() throws {
        let text = compact(try source())
        XCTAssertTrue(text.contains(compact(
            "do { let sim = try SimulatorCatalog.resolve(spec: device.spec, in: catalog)")),
            "UDID の解決が do/catch の外にある —— 1台の解決失敗が provision 全体の throw になる")
        let planning = try XCTUnwrap(text.range(of: compact("do { if mode == IOSMode.inappBoost {")),
                                     "採番の do ブロックが見つからない")
        let planningCatch = try XCTUnwrap(text.range(
            of: compact("} catch { earlyFailures[index] = error continue }"),
            range: planning.upperBound..<text.endIndex))
        let planningBody = text[planning.lowerBound..<planningCatch.lowerBound]
        XCTAssertEqual(planningBody.components(separatedBy: "tryplanBridge(").count - 1, 3,
                       "planBridge の3呼び出しのどれかが採番の do/catch の外にある")
        XCTAssertEqual(text.components(separatedBy: "tryplanBridge(").count - 1, 3)
        XCTAssertEqual(text.components(separatedBy: "trySimulatorCatalog.resolve(").count - 1, 1)
        XCTAssertTrue(text.contains(compact(
            "if let error = earlyFailures[index] { return (name: devices[index].name, result: .failure(error)) }")),
            "早い段の失敗が集約(collected)へ合流していない —— 理由のログも全滅の throw も欠ける")
    }

    func testCancellationIsDescribedAsAFactNotItsInternalForm() {
        let text = BridgeProvisioner.failureDescription(CancellationError())
        XCTAssertFalse(text.contains("CancellationError"), text)
        XCTAssertTrue(text.contains("cancelled"), text)
        XCTAssertEqual(BridgeProvisioner.failureDescription(BridgeProvisionerError.noFreePort(scanned: 8100...8110)),
                       BridgeProvisionerError.noFreePort(scanned: 8100...8110).localizedDescription)
    }

    func testInstallReasonDoesNotClaimAChangeOnAPhysicalDevice() {
        XCTAssertEqual(BridgeProvisioner.installReason(physical: false), "the contents changed")
        let physical = BridgeProvisioner.installReason(physical: true)
        XCTAssertFalse(physical.contains("changed"), physical)
        XCTAssertTrue(physical.contains("cannot be compared"), physical)
    }

    /// 実機は simctl で確かめない(Invalid device で常に false になり毎回入れ直していた)・コンテナ照会は時間切れ付き
    func testPhysicalDevicesAreNotCheckedWithSimctlAndContainerQueriesHaveTimeouts() throws {
        let text = try source()
        let start = try XCTUnwrap(text.range(of: "private func checkInstalledAppCurrency("))
        let body = String(text[start.upperBound...].prefix(900))
        XCTAssertTrue(body.contains("!$0.sim.physical"), "実機を simctl の照会に載せている")
        for file in ["BridgeProvisioner", "BridgeProvisioner+RunnerRecovery", "BridgeProvisioner+ExecuteBridge", "BridgeClient", "BridgeClient+AppLifecycle", "BridgeClient+Gestures", "InstalledAppCheck"] {
            let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
                .deletingLastPathComponent().appendingPathComponent("Sources/FTBridgeClient/\(file).swift")
            let code = try String(contentsOf: url, encoding: .utf8)
            for (index, line) in code.components(separatedBy: "\n").enumerated() where line.contains("\"get_app_container\"") {
                let window = code.components(separatedBy: "\n")[index...min(index + 2, code.components(separatedBy: "\n").count - 1)]
                    .joined(separator: " ")
                XCTAssertTrue(window.contains("timeout:"), "\(file):\(index + 1) の get_app_container に時間切れが無い")
            }
        }
    }
}
