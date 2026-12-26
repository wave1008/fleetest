// AndroidDriver.activate の失敗文言(monkey の引数エコーを落とす)。出力は emulator で実際に採った形
// (2026-10-06・未インストールの package を monkey -p で起動)。

import XCTest
@testable import FTAndroid
@testable import FTCore

final class MonkeyFailureDetailTests: XCTestCase {

    private let notInstalled = """
          bash arg: -p
          bash arg: com.not.installed.zz
          bash arg: -c
          bash arg: android.intent.category.LAUNCHER
          bash arg: 1
        args: [-p, com.not.installed.zz, -c, android.intent.category.LAUNCHER, 1]
         arg: "-p"
         arg: "com.not.installed.zz"
         arg: "-c"
         arg: "android.intent.category.LAUNCHER"
         arg: "1"
        data="com.not.installed.zz"
        data="android.intent.category.LAUNCHER"
        ** No activities found to run, monkey aborted.
        """

    /// 理由の1行だけが残る(引数のエコーは1行も残らない)
    func testKeepsOnlyTheReasonLine() {
        XCTAssertEqual(AndroidDriver.monkeyFailureDetail(notInstalled),
                       "** No activities found to run, monkey aborted.")
    }

    /// エコーしか無い出力(途中で切れた等)は理由を作らず、元の出力をそのまま返す
    func testFallsBackToTheRawOutputWhenOnlyEchoRemains() {
        let echoOnly = "  bash arg: -p\nargs: [-p]\n arg: \"-p\""
        XCTAssertEqual(AndroidDriver.monkeyFailureDetail(echoOnly), echoOnly)
    }

    /// adb 自体の失敗(monkey が動いていない)はそのまま通す
    func testPassesThroughAdbErrors() {
        XCTAssertEqual(AndroidDriver.monkeyFailureDetail("adb: device offline"), "adb: device offline")
    }
}

/// 「使用中」の断りの文言(到達不能の決まり文句を含まない完成文)
final class AndroidBridgeHeldByAnotherSessionMessageTests: XCTestCase {
    func testTheRefusalNamesTheFactAndDoesNotSuggestBridgeUp() {
        let text = AndroidBridgeHeldByAnotherSession(serial: "emulator-5556", runningVersion: nil).localizedDescription
        XCTAssertTrue(text.contains("emulator-5556"))
        XCTAssertTrue(text.contains("another session"))
        XCTAssertTrue(text.contains("did not answer as ready"))
        XCTAssertFalse(text.contains("bridge up"), "同じ門で断られる bridge up を勧めている")
        XCTAssertFalse(text.contains("Cannot reach the driver"), "到達不能の決まり文句で包まれている")
    }

    /// 端末が adb shell に答えないなら、別のセッションの話より先にそれを言う(探索 b F5)
    func testASilentAdbShellIsStatedBeforeTheOtherSession() {
        let text = AndroidBridgeHeldByAnotherSession(serial: "emulator-5562", runningVersion: nil, adbShellSilent: true).localizedDescription
        XCTAssertTrue(text.hasPrefix("the device emulator-5562 did not answer adb shell"), text)
        XCTAssertTrue(text.contains("another session"), text)
        let plain = AndroidBridgeHeldByAnotherSession(serial: "emulator-5562", runningVersion: nil).localizedDescription
        XCTAssertFalse(plain.contains("adb shell"), plain)
    }

    func testTheReasonComesFromTheProcessCheck() {
        func held(answered: Bool, _ process: Shell.Result?) -> AndroidBridgeHeldByAnotherSession {
            .init(serial: "s", answered: answered, runningVersion: nil, process: process)
        }
        let silent = held(answered: false, nil)
        XCTAssertTrue(silent.adbShellSilent); XCTAssertFalse(silent.processUnconfirmed)
        let unread = held(answered: false, Shell.Result(status: 1, output: "error: device 's' not found"))
        XCTAssertFalse(unread.adbShellSilent); XCTAssertTrue(unread.processUnconfirmed)
        for clear in [held(answered: false, Shell.Result(status: 0, output: "1234\n")), held(answered: true, nil)] {
            XCTAssertFalse(clear.adbShellSilent); XCTAssertFalse(clear.processUnconfirmed)
        }
    }

    /// adb が答えた(端末が見つからない等)回を「adb shell が答えない・凍結かも」と言わない
    func testAnUnreadableProcessCheckIsNotCalledFrozen() {
        let text = AndroidBridgeHeldByAnotherSession(serial: "emulator-5562", runningVersion: nil,
                                                     processUnconfirmed: true).localizedDescription
        XCTAssertFalse(text.contains("frozen"), text)
        XCTAssertFalse(text.contains("did not answer adb shell"), text)
        XCTAssertTrue(text.hasPrefix("whether the bridge process is running on emulator-5562 could not be confirmed"), text)
    }

    /// **答えた版違いを「応答しない」と言わない**(実機 Pixel 4a: 別のセッションの v109 が答えているのに "is not answering")
    func testARunningOlderBridgeIsNotCalledUnanswering() {
        let text = AndroidBridgeHeldByAnotherSession(serial: "14141JEC204922", runningVersion: 109).localizedDescription
        XCTAssertFalse(text.contains("not answering"), text)
        XCTAssertTrue(text.contains("is running another version (109; this build expects \(AndroidDriver.expectedBridgeVersionCode))"), text)
    }

    /// 前面化の monkey はシステムキーを 0% にする。既定(2%)のままだと物理キーの無い Emulator(Android 17 の Pixel 10 Pro)で
    /// 何も送らずに exit 251 になる。サンドボックスの子からも同じ形で撃てる(`AdbPolicy` が通す)こと
    func testActivateMonkeyDisablesSystemKeysAndIsAllowedFromTheSandbox() throws {
        let args = try AndroidDriver.activateMonkeyArguments(bundleID: "com.ftester.e2e")
        XCTAssertEqual(args, ["shell", "monkey", "--pct-syskeys", "0", "-p", "com.ftester.e2e",
                              "-c", "android.intent.category.LAUNCHER", "1"])
        let context = SimctlPolicy.Context(udid: nil, deviceName: nil, physical: false, toolRoots: [], childWritableRoots: [],
                                           serial: "emulator-5554", adbPath: "/parent/platform-tools/adb", bundletool: [])
        XCTAssertNil(AdbPolicy.check(["-s", "emulator-5554"] + args, context: context))
        // shell へ埋める前に検める(シェルの区切りを含む名前は組み立てずに断る)
        XCTAssertThrowsError(try AndroidDriver.activateMonkeyArguments(bundleID: "com.x; reboot"))
    }
}
