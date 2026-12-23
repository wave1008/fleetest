// 「回さない整定」が包みを通って in-app まで届くこと。既定が何もしないので、転送の漏れは黙って効かなくなる。

import XCTest

final class SettleAfterRotationForwardingTests: XCTestCase {
    private func source(_ relative: String) throws -> String {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent()
        return try String(contentsOf: root.appendingPathComponent(relative), encoding: .utf8)
    }

    func testEveryWrapperOfTheInAppDriverForwards() throws {
        let forwarding = [
            "Sources/FTCore/ActionCountingDriver.swift": "base.settleAfterRotation(to:",
            "Sources/FTBridgeClient/HybridFallbackDriver.swift": "primary.settleAfterRotation(to:",
            "Sources/FTBridgeClient/WebViewDelegatingDriver.swift": "primary.settleAfterRotation(to:",
            "Sources/FTBridgeClient/SessionRecoveryDriver.swift": "base.settleAfterRotation(to:",
            "Sources/FTBridgeClient/FastLaunchDriver.swift": "base.settleAfterRotation(to:",
            "Sources/FTBridgeClient/LaunchPreflightDriver.swift": "base.settleAfterRotation(to:",
            "Sources/FTBridgeClient/InAppDriver.swift": "client.requestRotationSettle(to:",
        ]
        for (file, call) in forwarding {
            XCTAssertTrue(try source(file).contains(call), "\(file): \(call) が無い")
        }
    }

    /// in-app は回さない経路を iPad の 501 と requestGeometryUpdate より前に持つ
    func testInAppBridgeSettlesWithoutRotating() throws {
        let bridge = try source("InAppBridge/Sources/InAppBridge.swift")
        let start = try XCTUnwrap(bridge.range(of: "private func handleRotate("))
        let rest = bridge[start.upperBound...]
        let early = try XCTUnwrap(rest.range(of: "if req.settleOnly == true"))
        let pad = try XCTUnwrap(rest.range(of: "userInterfaceIdiom == .pad"))
        let rotate = try XCTUnwrap(rest.range(of: "requestGeometryUpdate(.iOS"))
        XCTAssertLessThan(early.lowerBound, pad.lowerBound)
        XCTAssertLessThan(early.lowerBound, rotate.lowerBound)
    }
}
