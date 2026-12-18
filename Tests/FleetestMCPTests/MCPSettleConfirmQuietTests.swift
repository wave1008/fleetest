// waitForChange の落ち着きの確認(DR-341): Android だけブリッジの a11y 静穏待ち → 即読み直し。判定の表・環境変数・配線を固定する。

import XCTest
@testable import fleetest_mcp
import FTCore

final class MCPSettleConfirmQuietTests: XCTestCase {
    func testQuietPathOnlyOnAndroidInQuietModeWithoutWebViewContent() {
        typealias S = MCPServer
        XCTAssertTrue(S.settleConfirmUsesQuiet(isAndroid: true, mode: .quiet, hasWebViewContent: false))
        XCTAssertFalse(S.settleConfirmUsesQuiet(isAndroid: false, mode: .quiet, hasWebViewContent: false), "iOS は常に固定の猶予")
        XCTAssertFalse(S.settleConfirmUsesQuiet(isAndroid: true, mode: .grace, hasWebViewContent: false))
        XCTAssertFalse(S.settleConfirmUsesQuiet(isAndroid: true, mode: .quiet, hasWebViewContent: true), "WebView は DOM の変化がイベントを出さない")
    }

    /// WebView の中身(DOM の変化は a11y イベントを出さない)のある画面は静穏の経路に回さない。ブラウザ本体は webView のノードが無くても含める
    func testWebViewContentDetection() {
        func snap(_ session: String?, types: [String], path: String? = nil) -> SnapshotResponse {
            let elements = types.enumerated().map { index, type in
                ElementInfo(ref: index + 1, type: type, identifier: nil, label: "x", value: nil, placeholder: nil, enabled: true,
                            frame: FTRect(x: 0, y: Double(index) * 100, width: 400, height: 80), depth: 1)
            }
            return SnapshotResponse(sessionBundleID: session, screen: FTRect(x: 0, y: 0, width: 1080, height: 2400),
                                    elements: elements, truncatedCount: 0, webViewPath: path)
        }
        XCTAssertFalse(MCPServer.hasWebViewContent(snap("com.example.app", types: ["button", "staticText"])))
        XCTAssertTrue(MCPServer.hasWebViewContent(snap("com.example.app", types: ["button", "webView"])))
        XCTAssertTrue(MCPServer.hasWebViewContent(snap("com.example.app", types: ["button"], path: "dom")))
        XCTAssertTrue(MCPServer.hasWebViewContent(snap("com.android.chrome", types: ["button", "staticText"])),
                      "ブラウザの webView ノード無しの画面")
    }

    /// 経路の判定はインスタンス側でも WebView の検出を通す(純粋関数の表だけでは配線の抜けが通る)
    func testInstanceDecisionUsesTheWebViewDetection() throws {
        let text = try source("Sources/fleetest-mcp/MCPServer+Snapshot.swift")
        let method = try slice(text, from: "func settleConfirmUsesQuiet(driver: AppDriver, snapshot: SnapshotResponse) -> Bool {", to: "}")
        XCTAssertTrue(method.contains("hasWebViewContent: Self.hasWebViewContent(snapshot)"), method)
        XCTAssertTrue(method.contains("isAndroid: driver is AndroidDriver"), method)
        XCTAssertTrue(method.contains("mode: changeSettleMode"), method)
    }

    func testSettleModeEnvironmentParsing() {
        XCTAssertEqual(MCPServer.changeSettleMode(fromEnvironment: nil).value, .quiet)
        XCTAssertNil(MCPServer.changeSettleMode(fromEnvironment: nil).warning)
        XCTAssertEqual(MCPServer.changeSettleMode(fromEnvironment: "").value, .quiet)
        XCTAssertNil(MCPServer.changeSettleMode(fromEnvironment: "").warning)
        XCTAssertEqual(MCPServer.changeSettleMode(fromEnvironment: "grace").value, .grace)
        XCTAssertEqual(MCPServer.changeSettleMode(fromEnvironment: " grace ").value, .grace)
        for junk in ["quiet2", "GRACE", "0"] {
            let parsed = MCPServer.changeSettleMode(fromEnvironment: junk)
            XCTAssertEqual(parsed.value, .quiet, junk)
            XCTAssertNotNil(parsed.warning, junk)
        }
        let server = MCPServer(write: { _ in }, recordSnapshot: { _, _, _ in })
        XCTAssertEqual(server.changeSettleMode, .quiet, "環境変数が無いのに既定が quiet でない")
    }

    private func source(_ path: String) throws -> String {
        let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent(path)
        let text = try String(contentsOf: url, encoding: .utf8)
        return text.split(separator: "\n", omittingEmptySubsequences: false)
            .filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//") }
            .joined(separator: "\n")
    }

    private func slice(_ text: String, from start: String, to end: String) throws -> String {
        let lower = try XCTUnwrap(text.range(of: start), "\(start) が見つからない")
        let upper = try XCTUnwrap(text[lower.upperBound...].range(of: end), "\(end) が見つからない")
        return String(text[lower.upperBound..<upper.lowerBound])
    }

    /// 落ち着きの確認の読み直しだけが新しい経路を通る(他の rereadAfterGrace の呼び手は変えない)
    func testSettleConfirmationLoopCallsTheHelperNotTheFixedGrace() throws {
        let text = try source("Sources/fleetest-mcp/MCPServer+Snapshot.swift")
        let loop = try slice(text, from: "confirming the change has settled", to: "var note = \"waitForChange:")
        XCTAssertTrue(loop.contains("settleConfirmReread(driver: driver, args: args, snapshot: snapshot)"), loop)
        XCTAssertFalse(loop.contains("rereadAfterGrace"), loop)
        XCTAssertTrue(loop.contains("looksUnchanged(snapshot, reread)"), "読み直しの比較は残す")
    }

    /// 静穏待ちの後に必ず読み直す(読みを飛ばさない)・上限は固定の猶予と同じ
    func testQuietPathWaitsThenRereads() throws {
        let text = try source("Sources/fleetest-mcp/MCPServer+Snapshot.swift")
        let helper = try slice(text, from: "func settleConfirmReread(", to: "func rereadAfterGrace(")
        let wait = try XCTUnwrap(helper.range(of: "waitForQuiet(capSeconds: grace)"), helper)
        let read = try XCTUnwrap(helper.range(of: "freshSnapshot(driver, args: args)"), helper)
        XCTAssertLessThan(wait.lowerBound, read.lowerBound)
        XCTAssertTrue(helper.contains("let grace = changeSettleGraceSeconds ?? settleWaitSeconds"), helper)
        XCTAssertTrue(helper.contains("android.waitForQuiet(capSeconds: grace)"), helper)
        XCTAssertTrue(helper.contains("if settleConfirmUsesQuiet(driver: driver, snapshot: snapshot), let android = driver as? AndroidDriver {"), helper)
        XCTAssertTrue(helper.contains("rereadAfterGrace(driver, args: args, grace: changeSettleGraceSeconds)"), "固定の猶予の経路が残っていない")
    }
}
