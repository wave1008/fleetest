// アプリが前面にいない間の rotateTo は門に断られず、ドライバが「アプリの窓で確かめていない」と答えたら、
// 木を読みに行かず(向きの確認・整定の待ちを飛ばす)、事実だけをステップの注記に残して緑にする。

import XCTest
@testable import FTCore

final class RotateToUnconfirmedNoteTests: XCTestCase {
    private func makeExecutor() -> (StepExecutor, FakeAppDriver, FakeAppDriver) {
        let log = CallLog()
        let primary = FakeAppDriver(name: "primary", log: log)
        let typeDriver = FakeAppDriver(name: "typedriver", log: log)
        let executor = StepExecutor(driver: primary, fallbackDriver: typeDriver, typeDriver: typeDriver,
                                    isAndroid: false, tunables: RunTunables())
        executor.noteAppLaunched(bundleID: "com.example.app")
        executor.noteAppMayHaveLeft(true)   // home() の後の形
        return (executor, primary, typeDriver)
    }

    func testRotateToIsNotRefusedAndCarriesTheUnconfirmedFactAsANote() async {
        let (executor, _, typeDriver) = makeExecutor()
        typeDriver.appForeground = false
        typeDriver.rotationUnconfirmed = RotateResponse.appNotInForegroundReason
        let outcome = await executor.execute(FlowStep(action: "rotateTo", direction: "portrait", timeout: 0.3))
        guard case .passed = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertNil(outcome.failureKind)
        XCTAssertEqual(typeDriver.rotateCallCount, 1, "回すところまで進む(撃ち直しも無い)")
        let note = outcome.driverFallback ?? ""
        XCTAssertTrue(note.contains("the device was rotated, but the app under test was not in the foreground"), note)
        XCTAssertTrue(note.contains("whether its UI followed the rotation was not checked"), note)
    }

    /// 対照: ドライバが確かめたと答えた(理由が無い)回は注記を足さない
    func testRotateToWithoutAReasonAddsNoNote() async {
        let (executor, primary, typeDriver) = makeExecutor()
        primary.screenOrientation = .portrait
        typeDriver.appForeground = true
        let outcome = await executor.execute(FlowStep(action: "rotateTo", direction: "portrait", timeout: 0.3))
        guard case .passed = outcome.status else { return XCTFail("\(outcome.status)") }
        XCTAssertNil(outcome.driverFallback)
    }

    /// 配線: rotateTo は「アプリを読まず触らない」ステップとして前面の門を通らない
    func testRotateToIsListedAsRunningWithoutTheApp() {
        XCTAssertTrue(StepExecutor.runsWithoutTheApp.contains("rotateTo"))
    }
}
