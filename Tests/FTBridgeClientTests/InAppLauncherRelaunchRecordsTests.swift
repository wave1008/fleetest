import XCTest
import FTCore
@testable import FTBridgeClient

/// 実機の起こし直しの記録欠けは、端末の不調・アプリの落ちと言わず、記録が無い事実を言う
final class InAppLauncherRelaunchRecordsTests: XCTestCase {
    func testMissingRecordsAreListedInFixedOrder() {
        let both = InAppLauncher.missingRelaunchRecords(port: 8125, signedDylibName: "x.dylib",
                                                        signedDylibExists: false, hasEndpointToken: false)
        XCTAssertEqual(both.count, 2)
        XCTAssertTrue(both[0].contains("x.dylib"))
        XCTAssertTrue(both[1].contains("bridge-8125.endpoint"))
        XCTAssertTrue(InAppLauncher.missingRelaunchRecords(port: 1, signedDylibName: "x", signedDylibExists: true,
                                                           hasEndpointToken: true).isEmpty)
    }

    func testMessageStatesTheRecordsAreGoneAndDoesNotBlameTheDevice() {
        let text = InAppLauncherError.relaunchRecordsMissing(port: 8125, missing: ["the signed dylib x"]).errorDescription ?? ""
        XCTAssertTrue(text.contains("bridge records for port 8125 are gone"), text)
        XCTAssertTrue(text.contains("bridge down"), text)
        XCTAssertFalse(text.contains("device trouble"), text)
        XCTAssertFalse(text.contains("app crash"), text)
    }

    func testRecordsMissingIsNotARetryableKind() {
        XCTAssertNil(StepFailureKind.of(thrown: InAppLauncherError.relaunchRecordsMissing(port: 1, missing: ["x"])))
    }
}
