// launchApp() を書かず openURL でアプリへ入ったシナリオも、前面を離れた後の失敗の帰属(leftForegroundHint / AppLeftRefusal)の基準を持つ

import XCTest
@testable import FTCore

final class OpenURLEntersAppBaselineTests: XCTestCase {
    private func executor() -> StepExecutor {
        StepExecutor(driver: FakeAppDriver(name: "p", log: CallLog()), typeDriver: nil, isAndroid: true, tunables: RunTunables(),
                     uiFramework: .uikit)
    }

    func testURLEntryRecordsTheBaselineOnlyWhenNoLaunchRanBefore() {
        let fresh = executor()
        XCTAssertNil(fresh.lastLaunchedAppBundleID)
        fresh.noteAppEnteredByURL(bundleID: nil, withPackage: true)
        XCTAssertNil(fresh.lastLaunchedAppBundleID)
        fresh.noteAppEnteredByURL(bundleID: "com.example.app", withPackage: true)
        XCTAssertEqual(fresh.lastLaunchedAppBundleID, "com.example.app")
        XCTAssertNil(fresh.launchedBundleID, "launchedBundleID は scrollTo の始点の基準 = 起こした事実だけ")
        let launched = executor()
        launched.noteAppLaunched(bundleID: "com.example.other")
        launched.noteAppEnteredByURL(bundleID: "com.example.app", withPackage: false)
        XCTAssertEqual(launched.lastLaunchedAppBundleID, "com.example.other")
    }

    func testOpenURLCommandRecordsTheBaseline() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let text = try String(contentsOf: root.appendingPathComponent("Sources/FTDSL/CommandsAppControl.swift"), encoding: .utf8)
        XCTAssertTrue(text.contains("core.executor.noteAppEnteredByURL(bundleID: core.appBundleID, withPackage: true)"))
        // package なしで配った回は、着いた先が対象アプリのときだけ控える(ブラウザに着いた回の続く送りを「背面」で断らない)
        XCTAssertTrue(text.contains("if front == core.appBundleID {\n                core.executor.noteAppEnteredByURL(bundleID: core.appBundleID, withPackage: false)"))
        XCTAssertEqual(text.components(separatedBy: "noteAppEnteredByURL(").count - 1, 2, "呼び口は package なし(着いた先を確かめた回)と Android の package つきの2つだけ")
    }
}
