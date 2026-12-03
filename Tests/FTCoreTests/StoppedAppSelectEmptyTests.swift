// このセッションが止めたアプリの読みが `StoppedAppRefusal`(= failureKind app-stopped-by-session)で断られるとき、
// select は失敗させず空要素を返し(Android の止めた後と同じ)、次の検証がその素性で赤になる(driver-error に丸めない)。

import XCTest
@testable import FTCore

final class StoppedAppSelectEmptyTests: XCTestCase {
    private final class StoppedDriver: AppDriver, @unchecked Sendable {
        func status() async throws -> StatusResponse {
            StatusResponse(ready: true, device: "-", osVersion: "-", sessionBundleID: nil)
        }
        func install(packagePath: String) async throws -> String? { nil }
        func uninstall(bundleID: String) async throws {}
        func launch(bundleID: String) async throws {}
        func isAppForeground(bundleID: String) async throws -> Bool { true }
        func snapshot() async throws -> SnapshotResponse { throw StoppedAppRefusal(message: "stopped by this scenario") }
        func tap(ref: Int) async throws {}
        func tap(x: Double, y: Double) async throws {}
        func type(ref: Int?, text: String) async throws {}
        func swipe(_ direction: FTSwipeDirection) async throws {}
        func press(ref: Int, duration: Double) async throws {}
        func screenshot() async throws -> Data { Data() }
        func terminate() async throws {}
    }

    func testSelectReturnsEmptyAndTheNextVerificationFailsAsStoppedBySession() async {
        let executor = StepExecutor(driver: StoppedDriver(), isAndroid: false, tunables: RunTunables())
        let grabbed = await executor.execute(FlowStep(action: "select", locator: FlowLocator(id: "txt_title"), timeout: 0))
        guard case .skipped = grabbed.status else { return XCTFail("select は空要素 = skipped のはず: \(grabbed.status)") }

        let verified = await executor.execute(FlowStep(assert: "exists", locator: FlowLocator(id: "txt_title"), timeout: 0))
        guard case .failed = verified.status else { return XCTFail("\(verified.status)") }
        XCTAssertEqual(verified.failureKind, .appStoppedBySession)
    }

    /// 対照: 止めた素性でない読みの失敗は select でも失敗のまま(空要素に畳まない)
    func testOtherReadFailuresStayFailuresForSelect() async {
        final class Broken: AppDriver, @unchecked Sendable {
            func status() async throws -> StatusResponse { StatusResponse(ready: true, device: "-", osVersion: "-", sessionBundleID: nil) }
            func install(packagePath: String) async throws -> String? { nil }
            func uninstall(bundleID: String) async throws {}
            func launch(bundleID: String) async throws {}
            func isAppForeground(bundleID: String) async throws -> Bool { true }
            func snapshot() async throws -> SnapshotResponse { throw DriverError.badResponse(status: 409, body: "no session") }
            func tap(ref: Int) async throws {}
            func tap(x: Double, y: Double) async throws {}
            func type(ref: Int?, text: String) async throws {}
            func swipe(_ direction: FTSwipeDirection) async throws {}
            func press(ref: Int, duration: Double) async throws {}
            func screenshot() async throws -> Data { Data() }
            func terminate() async throws {}
        }
        let executor = StepExecutor(driver: Broken(), isAndroid: false, tunables: RunTunables())
        let grabbed = await executor.execute(FlowStep(action: "select", locator: FlowLocator(id: "txt_title"), timeout: 0))
        guard case .failed = grabbed.status else { return XCTFail("\(grabbed.status)") }
        XCTAssertEqual(grabbed.failureKind, .driverError)
    }
}
