// 起動していないシナリオの失敗に「アプリのプロセスが居ない・落ちたかも」を添えない門は、Android も iOS Simulator も同じ(常に true)。
// FTRuntime の判定は旗だけで除くので、Android の旗を afterAll の子だけに戻すと、
// 起動前に失敗したシナリオが誤った帰属を言う。子プロセス境界の注入なので走査で固定する。

import XCTest

final class AppProcessEvidenceLaunchGateTests: XCTestCase {
    func testEveryPlatformGatesProcessEvidenceOnLaunch() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let text = try String(contentsOf: root.appendingPathComponent("Sources/FTScenarioRunner/ScenarioRunnerMain.swift"), encoding: .utf8)
        let lines = text.components(separatedBy: "\n").map { $0.components(separatedBy: "//")[0] }
            .filter { $0.contains("appProcessEvidenceRequiresLaunch") }
        XCTAssertEqual(lines.count, 2, "Android と iOS Simulator の2か所で立てる")
        for line in lines {
            XCTAssertTrue(line.contains("= true"), "旗は条件付きにしない: \(line)")
        }
    }

    /// 訊く相手は問い合わせの側が決める(プロファイルのアプリへ固定しない)
    func testEveryPlatformAsksAboutTheRequestedApp() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let text = try String(contentsOf: root.appendingPathComponent("Sources/FTScenarioRunner/ScenarioRunnerMain.swift"), encoding: .utf8)
        XCTAssertTrue(text.contains("let package = request.bundleID"), "Android")
        XCTAssertTrue(text.contains("failureEvidence(bundleID: request.bundleID"), "iOS Simulator")
    }
}
