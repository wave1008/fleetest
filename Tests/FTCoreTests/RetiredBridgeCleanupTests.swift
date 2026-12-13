// DR-323: 入口の status が通らず離脱したとき、XCUITest ブリッジが答えていれば in-app の台帳だけ止める
import XCTest
@testable import FTCore

final class RetiredBridgeCleanupTests: XCTestCase {

    func testAnsweringXCUITestBridgeNarrowsCleanupToInApp() {
        XCTAssertEqual(RetiredBridgeCleanup.scope(entryProbe: .ok), .inAppOnly)
    }

    /// 答えない(ウェッジ)・拒否・別デバイス・照会なしは従来どおり両方止める
    func testEverythingElseStopsBoth() {
        for probe: BridgeProbeOutcome? in [.silent, .refused, .hijacked(detail: "x"), nil] {
            XCTAssertEqual(RetiredBridgeCleanup.scope(entryProbe: probe), .both)
        }
    }

    func testMessageStatesOnlyProbedFacts() {
        XCTAssertEqual(RetiredBridgeCleanup.entryFailureMessage(xcuiProbe: nil),
                       "dropped out — cannot connect (no response to status)")
        XCTAssertTrue(RetiredBridgeCleanup.entryFailureMessage(xcuiProbe: .ok).contains("XCUITest bridge answered"))
        XCTAssertTrue(RetiredBridgeCleanup.entryFailureMessage(xcuiProbe: .silent).contains("did not answer"))
        XCTAssertTrue(RetiredBridgeCleanup.entryFailureMessage(xcuiProbe: .refused).contains("refused"))
        XCTAssertFalse(RetiredBridgeCleanup.entryFailureMessage(xcuiProbe: .ok).contains("exited"))
    }
}
