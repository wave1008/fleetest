import XCTest
@testable import FTBridgeClient

/// 「CoreDevice がデバイスを知らない」(= 何も届いていないと確定)の判定と、`device info apps` の件数の読み
final class DevicectlUnknownDeviceTests: XCTestCase {
    func testRealUnknownDeviceMessageIsRecognised() {
        let output = "ERROR: The specified device was not found. (com.apple.dt.CoreDeviceError error 1000 (0x3E8))"
        XCTAssertTrue(DevicectlErrorDomains.indicatesUnknownDevice(output))
    }

    /// Xcode 27.2 の実物(前に `(Name: <udid>)` の括弧が付く)
    func testVerbatimXcode272MessageIsRecognised() {
        let output = "ERROR: The specified device was not found. (Name: 01F863E6-0F52-47EE-9BC0-23D414204179)"
            + " (com.apple.dt.CoreDeviceError error 1000 (0x3E8))\n       DeviceName = 01F863E6-0F52-47EE-9BC0-23D414204179"
        XCTAssertTrue(DevicectlErrorDomains.indicatesUnknownDevice(output))
    }

    func testJSONDomainAndCodeAreRecognised() {
        let json = #"{"error":{"domain":"com.apple.dt.CoreDeviceError","code":1000}}"#
        XCTAssertTrue(DevicectlErrorDomains.indicatesUnknownDevice(json))
    }

    /// 説明文だけでは決めない・別のコード/ドメインは別の失敗
    func testOtherFailuresAreNotUnknownDevice() {
        XCTAssertFalse(DevicectlErrorDomains.indicatesUnknownDevice("ERROR: x (com.apple.dt.CoreDeviceError error 1001 (0x3E9))"))
        XCTAssertFalse(DevicectlErrorDomains.indicatesUnknownDevice("ERROR: x (com.apple.dt.CoreDeviceError error 10001 (0x2711))"))
        XCTAssertFalse(DevicectlErrorDomains.indicatesUnknownDevice("The specified device was not found."))
        XCTAssertFalse(DevicectlErrorDomains.indicatesUnknownDevice(#"{"error":{"domain":"Other","code":1000}}"#))
        XCTAssertFalse(DevicectlErrorDomains.indicatesUnknownDevice("unrelated"))
    }

    /// 下位のエラーに 1000 が入れ子で出ただけでは「届いていない」と読まない(届いた起動の撃ち直しになる = DR-136)
    func testNestedUnknownDeviceUnderAnotherTopLevelErrorIsNot() {
        let stderr = "ERROR: Launch failed. (com.apple.dt.CoreDeviceError error 10002 (0x2712))\n"
            + "       Underlying error: The specified device was not found. (com.apple.dt.CoreDeviceError error 1000 (0x3E8))"
        XCTAssertFalse(DevicectlErrorDomains.indicatesUnknownDevice(stderr))
        let json = #"{"error":{"domain":"Other","code":1,"userInfo":{"NSUnderlyingError":{"error":{"domain":"com.apple.dt.CoreDeviceError","code":1000}}}}}"#
        XCTAssertFalse(DevicectlErrorDomains.indicatesUnknownDevice(json))
    }

    func testInfoAppsCount() {
        XCTAssertEqual(DevicectlErrorDomains.installedAppCount(fromInfoAppsJSON: #"{"result":{"apps":[{"bundleIdentifier":"a"}]}}"#, bundleID: "a"), true)
        XCTAssertEqual(DevicectlErrorDomains.installedAppCount(fromInfoAppsJSON: #"{"result":{"apps":[]}}"#, bundleID: "a"), false)
        XCTAssertNil(DevicectlErrorDomains.installedAppCount(fromInfoAppsJSON: "{broken", bundleID: "a"))
        XCTAssertNil(DevicectlErrorDomains.installedAppCount(fromInfoAppsJSON: #"{"result":{}}"#, bundleID: "a"))
        // 別の bundle だけが返った(前方一致等)なら入っているとは言わない
        XCTAssertNil(DevicectlErrorDomains.installedAppCount(fromInfoAppsJSON: #"{"result":{"apps":[{"bundleIdentifier":"a.b"}]}}"#, bundleID: "a"))
    }

    /// 10004(pid を取れなかった)は `.unconfirmed`(扱いは `unconfirmedLaunchFollowUp`。到達待ちで救わない = 残った前のインスタンスが
    /// ready を答えて緑になる)。入れ子の 10004 は数えない
    func testLaunchDispositionOf10004IsUnconfirmed() {
        let verbatim = "ERROR: The process identifier of the launched application could not be determined. It may have already terminated."
            + " (com.apple.dt.CoreDeviceError error 10004 (0x2714))"
        XCTAssertEqual(InAppLauncher.devicectlLaunchDisposition(status: 1, output: verbatim), .unconfirmed)
        XCTAssertEqual(InAppLauncher.devicectlLaunchDisposition(
            status: 1, output: #"{"error":{"domain":"com.apple.dt.CoreDeviceError","code":10004}}"#), .unconfirmed)
        let nested = "ERROR: Launch failed. (com.apple.dt.CoreDeviceError error 10002 (0x2712))\n"
            + "       Underlying error: x (com.apple.dt.CoreDeviceError error 10004 (0x2714))"
        XCTAssertEqual(InAppLauncher.devicectlLaunchDisposition(status: 1, output: nested), .failed)
    }

    func testLaunchDispositionOfTheOtherShapes() {
        XCTAssertEqual(InAppLauncher.devicectlLaunchDisposition(status: 0, output: ""), .launched)
        XCTAssertEqual(InAppLauncher.devicectlLaunchDisposition(
            status: 1, output: "ERROR: x (com.apple.dt.CoreDeviceError error 1000 (0x3E8))"), .unknownDevice)
        XCTAssertEqual(InAppLauncher.devicectlLaunchDisposition(
            status: 1, output: "ERROR: x (com.apple.dt.CoreDeviceError error 1001 (0x3E9))"), .failed)
        // 別のドメインの 10004 は CoreDevice の 10004 ではない
        XCTAssertEqual(InAppLauncher.devicectlLaunchDisposition(status: 1, output: "ERROR: x (Other error 10004 (0x2714))"), .failed)
    }

    /// 上限の既定はリテラルで固定する(InAppLauncher.simulatorDevicectlLaunchTimeoutSeconds の doc)
    func testSimulatorLaunchTimeoutIsPinned() {
        XCTAssertEqual(InAppLauncher.simulatorDevicectlLaunchTimeoutSeconds, 120)
    }

    /// 10004 の後に起こし直すのは、アプリが居ないと答え落ちた記録も無いときだけ(居る・答えが無い・落ちた記録 = 届いたか分からないか届いた)
    func testUnconfirmedLaunchRelaunchesOnlyWhenTheAppIsConfirmedAbsent() {
        XCTAssertEqual(InAppLauncher.unconfirmedLaunchFollowUp(running: false, crashed: false), .relaunch)
        for (running, crashed) in [(Bool?.some(true), false), (nil, false), (.some(false), true), (.some(true), true)] {
            guard case .fail = InAppLauncher.unconfirmedLaunchFollowUp(running: running, crashed: crashed) else {
                return XCTFail("running=\(String(describing: running)) crashed=\(crashed) は起こし直さない")
            }
        }
    }

    func testUnconfirmedLaunchCrashWindowIsPinned() {
        XCTAssertEqual(InAppLauncher.unconfirmedLaunchCrashWindowSeconds, 10)
    }

    /// 陽性対照の口: "1" のときだけ効き、作る出力は 10004(`.unconfirmed`)に分類される(別の分類になると起こし直しの経路を通らない)
    func testUnconfirmedLaunchInjectionTakesThe10004Path() {
        XCTAssertTrue(InAppLauncher.injectsUnconfirmedLaunch([InAppLauncher.unconfirmedLaunchInjectionKey: "1"]))
        XCTAssertFalse(InAppLauncher.injectsUnconfirmedLaunch([InAppLauncher.unconfirmedLaunchInjectionKey: "0"]))
        XCTAssertFalse(InAppLauncher.injectsUnconfirmedLaunch([:]))
        XCTAssertEqual(InAppLauncher.devicectlLaunchDisposition(status: 1, output: InAppLauncher.injectedUnconfirmedLaunchOutput),
                       .unconfirmed)
    }
}
