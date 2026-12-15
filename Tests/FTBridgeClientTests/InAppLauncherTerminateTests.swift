// 注入起動のアプリの terminate: simctl の非 0 は「動いていなかった」でも返るので、止まったかは生死の照会で決める。
// 居る・照会が答えない(nil)を成功に畳まない(terminateApp が止まっていないアプリのまま緑になる)。

import XCTest
@testable import FTBridgeClient

final class InAppLauncherTerminateTests: XCTestCase {
    func testZeroStatusIsStoppedWithoutAskingWhetherItRuns() {
        var asked = false
        XCTAssertNil(InAppLauncher.terminateFailure(status: 0, tail: "", stillRunning: { asked = true; return true }))
        XCTAssertFalse(asked)
    }

    func testFailureIsStoppedOnlyWhenTheAppIsConfirmedGone() {
        XCTAssertNil(InAppLauncher.terminateFailure(status: 3, tail: "found nothing to terminate", stillRunning: { false }))
    }

    func testFailureWithTheAppStillRunningIsReported() throws {
        let failure = try XCTUnwrap(InAppLauncher.terminateFailure(status: 1, tail: "boom", stillRunning: { true }))
        XCTAssertTrue(failure.contains("still running"), failure)
    }

    func testFailureThatCannotBeConfirmedIsReported() throws {
        let failure = try XCTUnwrap(InAppLauncher.terminateFailure(status: nil, tail: "simctl did not answer", stillRunning: { nil }))
        XCTAssertTrue(failure.contains("could not be confirmed"), failure)
    }
}
