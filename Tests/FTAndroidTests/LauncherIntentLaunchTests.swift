// ツールの起動は monkey(action・category の無い intent)でなくランチャーと同じ MAIN/LAUNCHER intent で行う。
// standard の Activity のアプリで home → アイコンのタップが、積み直さず元の画面へ戻るための前提。

import XCTest
@testable import FTAndroid
@testable import FTCore

final class LauncherIntentLaunchTests: XCTestCase {

    private func source(_ path: String) throws -> String {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        return try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)
    }

    func testLauncherStartArgumentsCarryMainAndLauncherAndTheLauncherFlags() throws {
        XCTAssertEqual(try AndroidDriver.launcherStartArguments(component: "com.x/.MainActivity"),
                       ["shell", "am", "start", "-a", "android.intent.action.MAIN", "-c", "android.intent.category.LAUNCHER",
                        "-f", "0x10200000", "-n", "com.x/.MainActivity"])
        XCTAssertThrowsError(try AndroidDriver.launcherStartArguments(component: "com.x/.Main;reboot"))
        XCTAssertThrowsError(try AndroidDriver.launcherStartArguments(component: "com.x/.Main$Inner"))
    }

    func testParseLauncherComponentTakesTheComponentLine() {
        XCTAssertEqual(AndroidDriver.parseLauncherComponent("priority=0 preferredOrder=0\ncom.x/.MainActivity\n", bundleID: "com.x"), "com.x/.MainActivity")
        XCTAssertNil(AndroidDriver.parseLauncherComponent("No activity found", bundleID: "com.x"))
        XCTAssertNil(AndroidDriver.parseLauncherComponent("com.x/.Main$Inner", bundleID: "com.x"))
        // LAUNCHER が複数ある = 選択画面が返る。対象の起動口ではないので monkey へ戻す
        XCTAssertNil(AndroidDriver.parseLauncherComponent("android/com.android.internal.app.ResolverActivity", bundleID: "com.x"))
        XCTAssertNil(AndroidDriver.parseLauncherComponent("com.xy/.MainActivity", bundleID: "com.x"))
    }

    /// ブリッジ: am start(MAIN/LAUNCHER)が monkey より先。monkey は解決できなかったときの最後の手段だけ
    func testBridgeLaunchesWithTheLauncherIntentBeforeMonkey() throws {
        let java = try source("AndroidRunner/src/com/example/ftbridge/BridgeRouter.java")
        let start = try XCTUnwrap(java.range(of: "private boolean attemptLaunch(String bundleID) {"))
        let body = String(java[start.upperBound...].prefix(2500))
        let am = try XCTUnwrap(body.range(of: "am start -a android.intent.action.MAIN "))
        let monkey = try XCTUnwrap(body.range(of: #"shell("monkey "#))
        XCTAssertLessThan(am.lowerBound, monkey.lowerBound)
        XCTAssertTrue(body.contains("-c android.intent.category.LAUNCHER -f 0x10200000 -n "))
    }

    /// ブリッジの monkey はホストの `activateMonkeyArguments` と同じ引数(`--pct-syskeys 0` が無いと物理キーの無い端末で何も送らない)
    func testBridgeMonkeyUsesTheSameArgumentsAsTheHost() throws {
        let java = try source("AndroidRunner/src/com/example/ftbridge/BridgeRouter.java")
        let host = try AndroidDriver.activateMonkeyArguments(bundleID: "PKG").dropFirst().joined(separator: " ")
        let bridge = #"shell(""# + host.components(separatedBy: "PKG")[0] + #"" + bundleID + ""# + host.components(separatedBy: "PKG")[1] + #"")"#
        XCTAssertTrue(java.contains(bridge), bridge)
    }

    /// ホストの activate も同じ intent(解決できたとき)
    func testHostActivateUsesTheLauncherIntentWhenTheComponentResolves() throws {
        let text = try source("Sources/FTAndroid/AndroidDriver+Lifecycle.swift")
        let start = try XCTUnwrap(text.range(of: "public func activate(bundleID: String) async throws {"))
        let body = String(text[start.upperBound...].prefix(1200))
        let am = try XCTUnwrap(body.range(of: "Self.launcherStartArguments(component:"))
        let monkey = try XCTUnwrap(body.range(of: "Self.activateMonkeyArguments"))
        XCTAssertLessThan(am.lowerBound, monkey.lowerBound)
    }
}
