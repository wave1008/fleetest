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
}
