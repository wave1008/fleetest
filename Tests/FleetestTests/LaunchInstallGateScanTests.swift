// CLI(Sources/fleetest)から任意の bundle ID で launch / activate を撃つ経路は、
// 撃つ前に `InstalledAppCheck.launchGuard` の門を通すこと。未インストールのまま
// `XCUIApplication.launch()` を撃つと XCUITest ランナーが約60秒ハングして自壊する ——
// MCP(ft_launch)には門があったのに `fleetest launch` だけ素通しで、
// 実地でランナーを落とした。シナリオ実行の経路は
// `LaunchPreflightDriver` が守るのでここでは見ない。
//
// 走査はソース全文(門を通す関数と撃つ行が別関数でも、同じファイルに門があれば通す)。

import XCTest

final class LaunchInstallGateScanTests: XCTestCase {

    private static var sourcesDir: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()   // FleetestTests
            .deletingLastPathComponent()   // Tests
            .deletingLastPathComponent()   // リポジトリ直下
            .appendingPathComponent("Sources/fleetest")
    }

    /// 門が要らない呼び出し(理由つき)。キーは「ファイル名: 呼び出し行(前後空白を除く)」
    private static let exempt: [String: String] = [
        "ApiLiveCommand.swift: try await driver.launch(bundleID: LiveSessionTarget.springboard)":
            "springboard は常に在る(launchGuard も素通しにする)",
        "ApiLiveCommand.swift: try await driver.launch(bundleID: frontApp)":
            "ライブ操作の「アプリを再起動」。撃つ直前に前面で動いていると確かめた相手(iOS は isAppForeground・Android は前面の窓)"
            + " = 入っている。門は実機で在否を読めないと断るので、通すと実機の再起動が断られる",
        "LiveSessionFollower.swift: try await driver.launch(bundleID: target)":
            "今まさに前面にあるアプリへ向け直すだけ(入っていることが観測で確定している)",
    ]

    func testEveryLaunchOrActivateFromTheCLIGoesThroughTheInstallGate() throws {
        let files = try FileManager.default.contentsOfDirectory(
            at: Self.sourcesDir, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "swift" }
        XCTAssertGreaterThan(files.count, 20, "走査が Sources/fleetest に届いていない")
        var offenders: [String] = []
        var seenExempt: Set<String> = []
        var sawLaunchCLI = false
        for file in files {
            let text = try String(contentsOf: file, encoding: .utf8)
            let hasGate = text.contains("InstalledAppCheck.launchGuard(")
            for line in text.components(separatedBy: "\n") {
                let code = line.components(separatedBy: "//")[0].trimmingCharacters(in: .whitespaces)
                guard code.contains(".launch(bundleID:") || code.contains(".activate(bundleID:") else { continue }
                let key = "\(file.lastPathComponent): \(code)"
                if file.lastPathComponent == "ManualDriveCommands.swift" { sawLaunchCLI = true }
                if Self.exempt[key] != nil { seenExempt.insert(key); continue }
                if !hasGate { offenders.append(key) }
            }
        }
        XCTAssertTrue(sawLaunchCLI, "`fleetest launch` の呼び出しが見つからない(走査の前提が崩れた)")
        XCTAssertEqual(offenders, [],
                       "門(InstalledAppCheck.launchGuard)を通さずに launch / activate を撃つ CLI 経路がある")
        XCTAssertEqual(seenExempt, Set(Self.exempt.keys),
                       "免除が当たらなくなった(直したなら免除から外す)")
    }

    /// `fleetest launch` は門を **driver.launch より前に** 撃つこと
    func testLaunchCommandChecksBeforeLaunching() throws {
        let text = try String(contentsOf: Self.sourcesDir.appendingPathComponent("ManualDriveCommands.swift"),
                              encoding: .utf8)
        let gate = try XCTUnwrap(text.range(of: "try await Self.refuseIfNotInstalled(bundleID: bundleID"))
        let launch = try XCTUnwrap(text.range(of: "try await driver.launch(bundleID: bundleID)"))
        XCTAssertLessThan(gate.lowerBound, launch.lowerBound)
    }
}
