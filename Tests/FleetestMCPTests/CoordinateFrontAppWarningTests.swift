// 座標で撃つ操作の「前面が起動したアプリではない」警告(MCPServer.frontAppWarning)。
// ref の操作は verifiedRef が断るが、座標の操作は木を読まないので、アプリを抜けた後の操作が
// ランチャーや他のアプリへ黙って届いた(実機で実測 → MN-60)。

import XCTest
import FTCore
@testable import fleetest_mcp

final class CoordinateFrontAppWarningTests: XCTestCase {

    private let app = "com.ftester.e2e.android"

    func testSilentWhileTheLaunchedAppIsInFront() {
        XCTAssertEqual(MCPServer.frontAppWarning(launched: app, front: app), "")
    }

    /// 前面のアプリを名指しし、戻り方を言う
    func testNamesTheAppInFrontWhenItIsAnotherApp() {
        let launcher = "com.google.android.apps.nexuslauncher"
        let warning = MCPServer.frontAppWarning(launched: app, front: launcher)
        XCTAssertTrue(warning.contains("\(launcher) was in front, not \(app)"), warning)
        XCTAssertTrue(warning.contains("ft_launch \(app)"), warning)
    }

    /// 撃たずに断る側の文は「would act on」(「nothing was sent」と「this acted on」を同時に言わない)。
    /// ref なしの断りはその文を使う
    func testRefusalSideSaysWouldActOn() throws {
        let warning = MCPServer.frontAppWarning(launched: app, front: "com.other", sent: false)
        XCTAssertTrue(warning.contains("would act on com.other"), warning)
        XCTAssertFalse(warning.contains("acted on"), warning)
        let source = try String(contentsOf: URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Sources/fleetest-mcp/MCPServer+Hints.swift"), encoding: .utf8)
        XCTAssertEqual(source.components(separatedBy: "frontAppWarning(probed.verdict, launched: probed.launched, sent: false)").count - 1, 2,
                       "ref なし入力の断りは ft_type / ft_clear_input と ft_batch の2か所で frontAppWarning(sent: false) を通す。増減したなら MCPServer+Hints.swift の断り経路が判定(PreFireGuard.refLessInputBlocked)と揃っているか確かめる")
    }

    /// **断る判定(`PreFireGuard.refLessInputBlocked`)と断り文の材料(`frontAppWarning`)が全ケースで一致する**。
    /// 断り文は警告が空なら nil を返すので、片方だけに判定結果を足すと黙って断らなくなる(または断るのに理由が無くなる)
    func testRefLessBlockingAndTheWarningAgreeForEveryVerdict() {
        let verdicts: [ForegroundVerdict] = [
            .inFront, .covered(.coverSheet), .covered(.shade), .covered(.controlCenter), .covered(.appSwitcher),
            .covered(.other("x")), .locked, .dialog(package: "com.android.permissioncontroller"),
            .otherApp(name: "com.other"), .otherApp(name: nil), .processGone, .toolStopped(by: "terminate"), .home,
            .unknown(.failed), .unknown(.notAnswerable),
        ]
        for verdict in verdicts {
            let warning = MCPServer.frontAppWarning(verdict, launched: app, sent: false)
            XCTAssertEqual(PreFireGuard.refLessInputBlocked(by: verdict), !warning.isEmpty,
                           "\(verdict): 断る判定と frontAppWarning の空/非空が食い違う。新しい verdict の扱いは PreFireGuard.refLessInputBlocked と MCPServer.frontAppWarning の両方に足す。警告: \(warning)")
        }
    }

    /// 前面のアプリ名を答えないドライバ(iOS)では黙る(答えられないことを「前面ではない」と読まない)
    func testSilentWhenTheDriverCannotTell() {
        XCTAssertEqual(MCPServer.frontAppWarning(launched: app, front: nil), "")
    }

    /// 権限ダイアログは座標で押すのが正規の操作
    func testSilentOnASystemDialogDrawnOverTheApp() throws {
        let dialog = try XCTUnwrap(MCPServer.systemDialogPackages.first)
        XCTAssertEqual(MCPServer.frontAppWarning(launched: app, front: dialog), "")
    }

    /// iOS のブリッジは前面のアプリ名を実装せず既定の `.notAnswerable` で答える(座標の操作に往復を足さない前提)
    func testIOSBridgeClientAnswersNoFrontAppName() throws {
        let dir = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Sources/FTBridgeClient")
        let source = try ["BridgeClient.swift", "BridgeClient+AppLifecycle.swift", "BridgeClient+Gestures.swift"]
            .map { try String(contentsOf: dir.appendingPathComponent($0), encoding: .utf8) }.joined(separator: "\n")
        XCTAssertFalse(source.contains("func foregroundAppID("))
    }

    /// 座標で撃つ経路の集合を本数で固定する(tap / tap の linkText / double tap / long press / drag / pinch / gesture / 全画面 swipe / ft_batch の座標の手)。
    /// 経路を足したらここも増やす。**撃つ前に読むこと**は各経路で警告の取得が発火より前にあることで見る
    func testEveryCoordinatePathAsksBeforeFiring() throws {
        let source = try MCPServerSourceText.combined()
        let code = source.components(separatedBy: "\n")
            .filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//") }.joined(separator: "\n")
        let calls = code.components(separatedBy: "await coordinateFrontAppWarning(").count - 1
        XCTAssertEqual(calls, 10, "coordinateFrontAppWarning の呼び出し本数が10でない。座標で撃つ経路を足したら発火の前で coordinateFrontAppWarning を呼び、この本数と下の (警告, 発火) の表へ足す(.claude/rules/mcp.md)")
        for (warning, fire) in [
            ("coordinateFrontAppWarning(d, args: args)", "try await d.tap(x: x, y: y)"),
            ("coordinateFrontAppWarning(swipeDriver, args: args)", "try await swipeDriver.swipe(direction)"),
            ("coordinateFrontAppWarning(doubleTapDriver, args: args)", "try await doubleTapDriver.doubleTap("),
            ("coordinateFrontAppWarning(dragDriver, args: args)", "try await dragDriver.drag("),
            ("coordinateFrontAppWarning(pinchDriver, args: args)", "try await pinchDriver.pinch("),
            ("coordinateFrontAppWarning(gestureDriver, args: args)", "try await gestureDriver.gesture("),
            ("coordinateFrontAppWarning(pressDriver, args: args)", "try await pressDriver.press(x: x, y: y"),
            ("linkFrontWarning = await coordinateFrontAppWarning(d, args: args)", "try await d.tap(x: point.x, y: point.y)"),
        ] {
            let asked = try XCTUnwrap(code.range(of: warning), warning)
            let fired = try XCTUnwrap(code.range(of: fire, range: asked.upperBound..<code.endIndex),
                                      "\(fire) が警告の取得より後に無い")
            XCTAssertLessThan(asked.lowerBound, fired.lowerBound,
                              "\(warning) が \(fire) より後にある。座標の操作は撃つ前に前面のアプリを確かめる(撃ったあとの警告では他のアプリへ届いた後になる)")
        }
    }
}
