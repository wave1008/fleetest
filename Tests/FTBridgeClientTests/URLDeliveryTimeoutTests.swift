import XCTest
import FTCore
@testable import FTBridgeClient

/// 時間切れの openURL は「届いたか分からない」で返す(「失敗した」と言うと、書き手が送り直して二重に開く)
final class URLDeliveryTimeoutTests: XCTestCase {
    func testATimeoutIsReportedAsUnknownDelivery() {
        let timedOut: () throws -> Shell.Result = { try Shell.run(["sleep", "5"], timeout: 0.1) }
        let broker: () throws -> Shell.Result = { .init(status: SandboxBroker.didNotCompleteStatus, output: "gave up") }
        for run in [timedOut, broker] {
            XCTAssertThrowsError(try BridgeClient.urlDelivery(command: "simctl openurl", physicalDevice: false, run)) {
                guard case DriverError.deliveryUnknown = $0 else { return XCTFail("\($0)") }
            }
        }
    }

    func testBothDeliveryPathsGoThroughTheMapping() throws {
        let source = try String(contentsOf: URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("../../Sources/FTBridgeClient/BridgeClient+AppLifecycle.swift"), encoding: .utf8)
        XCTAssertEqual(source.components(separatedBy: "try Self.urlDelivery(").count - 1, 2)
    }

    func testAnOrdinaryFailureIsPassedThrough() throws {
        let result = try BridgeClient.urlDelivery(command: "simctl openurl", physicalDevice: false) {
            .init(status: 1, output: "bad url")
        }
        XCTAssertEqual(result.status, 1)
    }
}
