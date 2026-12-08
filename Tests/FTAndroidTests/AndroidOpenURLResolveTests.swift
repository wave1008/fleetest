// openURL の事前の照会と、向きの戻しの読み直しの純粋部分。
// 破ると: 別のアプリのスキームの URL が対象アプリ宛に固定されて届かない / 照会の失敗で package を外してチューザへ流れる /
// OS に書き戻された向きの設定が戻ったと言う

import XCTest
@testable import FTAndroid
import FTCore

final class AndroidOpenURLResolveTests: XCTestCase {
    func testResolveArgsShape() throws {
        let args = try AndroidDriver.resolveURLArgs(url: "fte2e://screen/x?a=1&b=2", package: "com.ftester.e2e")
        XCTAssertEqual(args, ["shell", "cmd", "package", "resolve-activity", "--brief", "-a", "android.intent.action.VIEW",
                              "-d", "'fte2e://screen/x?a=1&b=2'", "com.ftester.e2e"])
        XCTAssertThrowsError(try AndroidDriver.resolveURLArgs(url: "fte2e://x", package: "com.x;reboot"))
    }

    func testResolvedComponentOnlyForTheTargetPackage() {
        let ok = "priority=0 preferredOrder=0 match=0x108000 specificIndex=-1 isDefault=true\ncom.ftester.e2e/.MainActivity\n"
        XCTAssertEqual(AndroidDriver.resolvedComponent(ok, bundleID: "com.ftester.e2e"), "com.ftester.e2e/.MainActivity")
        XCTAssertNil(AndroidDriver.resolvedComponent("No activity found\n", bundleID: "com.ftester.e2e"))
        XCTAssertNil(AndroidDriver.resolvedComponent("android/com.android.internal.app.ResolverActivity\n", bundleID: "com.ftester.e2e"))
        XCTAssertNil(AndroidDriver.resolvedComponent("com.ftester.e2e.flutter/.MainActivity\n", bundleID: "com.ftester.e2e"))
    }

    /// 対象のパッケージで始まっても、起動口の形(`<pkg>/<class>`・class は英数字 / `_` / `.`)でない行は口に数えない
    func testALineWithTheTargetPrefixButNotALauncherComponentIsNotTheComponent() {
        XCTAssertFalse(AndroidPackageNameGrammar.isLauncherComponent("com.ftester.e2e/Main$Activity"))
        XCTAssertNil(AndroidDriver.resolvedComponent("com.ftester.e2e/Main$Activity\n", bundleID: "com.ftester.e2e"))
        XCTAssertNil(AndroidDriver.resolvedComponent("com.ftester.e2e/ has no match\n", bundleID: "com.ftester.e2e"))
    }

    func testFailureTextFirstLineIsFact() {
        let tail = "Starting: Intent { dat=x }\nError: Activity not started"
        let plain = AndroidDriver.openURLFailureText(tail: tail, bundleID: nil)
        XCTAssertFalse(plain.contains("\n"))
        XCTAssertTrue(plain.hasPrefix("failed to open the URL via am start: "))
        let widened = AndroidDriver.openURLFailureText(tail: tail, bundleID: "com.a.b")
        let split = FailureTextLayout.splitRemedy(widened)
        XCTAssertTrue(split.fact.contains("com.a.b has no activity for it"), split.fact)
        XCTAssertTrue(split.remedyLines.contains("launchApp"), split.remedyLines)
    }

    func testRotationRestoreRewritesWhenTheOSRevertsIt() async throws {
        let want = AndroidRotationSettings(userRotation: 0, accelerometerRotation: 1)
        let reverted = AndroidRotationSettings(userRotation: 0, accelerometerRotation: 0)
        var writes = 0
        var reads = [reverted, want]
        try await AndroidDriver.writeVerifyingRotation(want, write: { _ in writes += 1 },
                                                       read: { reads.removeFirst() }, sleep: { _ in })
        XCTAssertEqual(writes, 2)
    }

    func testRotationRestoreGivesUpWithAFact() async {
        let want = AndroidRotationSettings(userRotation: 0, accelerometerRotation: 1)
        var writes = 0
        do {
            try await AndroidDriver.writeVerifyingRotation(
                want, write: { _ in writes += 1 },
                read: { AndroidRotationSettings(userRotation: 0, accelerometerRotation: 0) }, sleep: { _ in })
            XCTFail("expected a throw")
        } catch {
            XCTAssertEqual(writes, AndroidDriver.rotationRestoreVerifyRetries + 1)
            XCTAssertTrue(ErrorText.user(error).contains("device reads user_rotation=0, accelerometer_rotation=0"), "\(error)")
        }
    }

    func testRotationRestoreStopsAtOnceWhenItTook() async throws {
        let want = AndroidRotationSettings(userRotation: 1, accelerometerRotation: 0)
        var writes = 0
        try await AndroidDriver.writeVerifyingRotation(want, write: { _ in writes += 1 }, read: { want }, sleep: { _ in })
        XCTAssertEqual(writes, 1)
    }
}
