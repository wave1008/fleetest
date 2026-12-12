@testable import fleetest
import FTBridgeClient
import FTCore
import XCTest

/// ライブ操作の「アプリを再起動」が起こし直す相手(前面のアプリ)と、断る形
final class ApiLiveRestartAppTests: XCTestCase {
    private typealias R = ApiLiveRestartApp

    func testIOSRestartsTheSessionApp() {
        XCTAssertEqual(R.target(platform: "ios", sessionTarget: "com.example.app", foreground: .notAnswerable, homePackage: nil),
                       .app("com.example.app"))
    }

    func testIOSRefusesWhenNoAppIsInFront() {
        XCTAssertEqual(R.target(platform: "ios", sessionTarget: nil, foreground: .notAnswerable, homePackage: nil), .refuse(R.noAppInFront))
        XCTAssertEqual(R.target(platform: "ios", sessionTarget: "com.apple.springboard", foreground: .notAnswerable, homePackage: nil),
                       .refuse(R.noAppInFront))
    }

    func testAndroidRestartsTheForegroundPackageNotTheSession() {
        XCTAssertEqual(R.target(platform: "android", sessionTarget: "com.other", foreground: .value("com.example.app"), homePackage: nil),
                       .app("com.example.app"))
    }

    func testAndroidRefusesWhenTheFrontIsUnknown() {
        XCTAssertEqual(R.target(platform: "android", sessionTarget: nil, foreground: .notAnswerable, homePackage: nil), .refuse(R.noAppInFront))
        guard case .refuse(let message) = R.target(platform: "android", sessionTarget: nil, foreground: .failed("adb gone"), homePackage: nil) else {
            return XCTFail("読めなかった前面で起こし直した")
        }
        XCTAssertTrue(message.contains("adb gone"), message)
    }

    /// systemui を起こし直すと先の force-stop が通知・アラームごと落とす
    func testRefusesSystemScreensAndTheBridge() {
        for id in ["com.android.systemui", "com.google.android.permissioncontroller", "com.example.ftbridge"] {
            guard case .refuse = R.target(platform: "android", sessionTarget: nil, foreground: .value(id), homePackage: nil) else {
                return XCTFail("\(id) を起こし直した")
            }
        }
        guard case .refuse = R.target(platform: "ios", sessionTarget: "com.example.ftrunner.uitests.xctrunner",
                                      foreground: .notAnswerable, homePackage: nil) else {
            return XCTFail("ランナーを起こし直した")
        }
    }

    /// Android のホーム画面はランチャーが前面の窓として答える = 前面のアプリと読まない
    func testAndroidRefusesTheLauncher() {
        XCTAssertEqual(R.target(platform: "android", sessionTarget: nil, foreground: .value("com.example.launcher"),
                                homePackage: "com.example.launcher"), .refuse(R.noAppInFront))
    }

    /// 観測の `restartableApp` は撃つときと同じ判定(null = ボタンを押せない)
    func testRestartableAppFollowsTheSameJudgement() {
        XCTAssertEqual(R.restartableApp(platform: "ios", sessionTarget: "com.example.app", snapshotPackage: nil, homePackage: nil),
                       "com.example.app")
        XCTAssertNil(R.restartableApp(platform: "ios", sessionTarget: "com.apple.springboard", snapshotPackage: nil, homePackage: nil))
        XCTAssertEqual(R.restartableApp(platform: "android", sessionTarget: nil, snapshotPackage: "com.example.app",
                                        homePackage: "com.example.launcher"), "com.example.app")
        XCTAssertNil(R.restartableApp(platform: "android", sessionTarget: nil, snapshotPackage: "com.example.launcher",
                                      homePackage: "com.example.launcher"))
        XCTAssertNil(R.restartableApp(platform: "android", sessionTarget: nil, snapshotPackage: "com.android.systemui",
                                      homePackage: nil))
        XCTAssertNil(R.restartableApp(platform: "android", sessionTarget: nil, snapshotPackage: nil, homePackage: nil))
    }

    func testRenderedLineNamesTheRestartedApp() {
        XCTAssertEqual(R.rendered(bundleID: "com.example.app")?.line, #"restartApp("com.example.app")"#)
        XCTAssertNil(R.rendered(bundleID: "com.example.app")?.selector)
    }

    func testWatchdogAllowanceCoversTheRelaunch() {
        let command = ApiLiveServeCommand(cmd: "restartApp", raw: ["cmd": "restartApp"])
        XCTAssertEqual(command.watchdogAllowanceSeconds, BridgeClient.Timeout.session)
        XCTAssertEqual(LiveHumanOperation.label(for: command), "restart app")
    }
}
